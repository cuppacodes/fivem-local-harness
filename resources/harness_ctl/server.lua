-- ctl.sh talks to this over http://127.0.0.1:30120/harness_ctl/do?token=..&id=..&cmd=.. . Localhost and the token only.
-- Client commands are sent to the player's game and the reply comes back in the HTTP body; SERVER commands run here.
local RES = GetCurrentResourceName()
local TIMEOUT_MS = 15000

math.randomseed(os.time() + GetGameTimer())
local TOKEN = ('%08x%08x%08x'):format(math.random(0, 0x7fffffff), math.random(0, 0x7fffffff), math.random(0, 0x7fffffff))
SaveResourceFile(RES, '.token', TOKEN, -1)

local pending = {}   -- request id -> { p = promise, target = player id }
local nextId = 0

local function unescape(s)
    return (s:gsub('+', ' '):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end))
end

local function target(id)
    if id and id ~= '' and id ~= 'me' then return tostring(tonumber(id) or '') end
    return GetPlayers()[1]   -- one dev player on the local server
end

-- the one reply a request waits for; ignore anyone but the player it was sent to
RegisterNetEvent('harness_ctl:reply', function(rid, text)
    local w = pending[rid]
    if w and w.target == tostring(source) then pending[rid] = nil; w.p:resolve(tostring(text)) end
end)

-- WHIP's own server exports (references: the fivem-whip skill). Each answers `result` or `false, why`.
local function whip() return exports.whip_core end
local function say(ok, why) if ok then return type(ok) == 'string' and ok or 'ok' end return 'refused: ' .. tostring(why) end

-- Commands that run here, not in the game. `id` is the target player (the one dev player by default).
local SERVER = {
    players = function()
        local out = {}
        for _, id in ipairs(GetPlayers()) do out[#out + 1] = ('%s %s ping=%s'):format(id, GetPlayerName(id), GetPlayerPing(id)) end
        return #out > 0 and table.concat(out, '\n') or '(no players)'
    end,
    -- bag <key>: the player's state bag value as json
    bag = function(args, id) return json.encode(Player(tonumber(id)).state[args[2] or '']) end,
    -- dev on|off: WHIP's developer mode (off after every join and every whip_core restart); the account needs whip.devtools
    dev = function(args, id)
        local on = args[2] ~= 'off'
        local ok, why = whip():SetDeveloperMode(tonumber(id), on)
        return say(ok and ('developer mode ' .. (on and 'on' or 'off')), why)
    end,
    -- me: the character as WHIP sees it
    me = function(_, id)
        local p = whip():GetPlayer(tonumber(id))
        if not p then return 'no character loaded' end
        return json.encode({ charId = p.charId, name = p.fullName, cash = p.cash, health = p.health, isDead = p.isDead,
            hunger = whip():GetStat(tonumber(id), 'hunger'), thirst = whip():GetStat(tonumber(id), 'thirst'),
            devtools = whip():HasDevTools(tonumber(id)), job = p.job })
    end,
    -- feed: fill hunger and thirst. nerp_consumables writes those same whip stats when a meal is finished;
    -- this skips the bite animation so a test character is not left starving. `give nerp_consumables_<id>` is the item.
    feed = function(_, id)
        local src = tonumber(id)
        for _, name in ipairs({ 'hunger', 'thirst' }) do
            local ok, why = whip():SetStat(src, name, 100, 'harness')
            if not ok then return say(false, why) end
        end
        return 'hunger 100 thirst 100'
    end,
    -- give <item> [n] / revive: WHIP's item and revive exports
    give = function(args, id)
        if not args[2] then return 'usage: give <item> [amount]' end
        local where, why = whip():AddItem(tonumber(id), args[2], tonumber(args[3]) or 1)
        return say(where and ('given (' .. tostring(where) .. ')'), why)
    end,
    revive = function(_, id) return say(whip():RevivePlayer(tonumber(id), 'harness_ctl')) end,
    -- serrors [n]: whip_core's server error log (the last n, default 10); `errors` is the game's
    serrors = function(args)
        local log = whip():GetErrorLog({ max = tonumber(args[2]) or 10 })
        local out = {}
        for _, e in ipairs(log and log.entries or {}) do out[#out + 1] = ('[%s] %s %s%s'):format(e.resource, e.kind, e.text, e.count > 1 and (' x' .. e.count) or '') end
        return #out > 0 and table.concat(out, '\n') or '(no server errors)'
    end,
    -- exec <console command>: as the server console (WHIP's whip_giveitem, whip_players, ...); the output is in the server log
    exec = function(_, _, raw)
        local line = raw:match('^%S+%s+(.*)$')
        if not line then return 'usage: exec <console command>' end
        ExecuteCommand(line)
        return 'sent to the console: ' .. line
    end,
    -- snap <name.jpg>: the game frame at 1080p from straye-capture (ctl.sh capture on). Its page hands the image to the
    -- game, which sends it back as a latent event: this server build resets any HTTP request body over 8 KB, and HTTP is how
    -- straye-capture itself uploads. Saved base64 next to this resource; answers that file's path (ctl.sh decodes it).
    snap = function(args, id)
        local name = args[2]
        if not name or not name:match('^[%w_%-]+%.jpg$') then return 'usage: snap <name.jpg>' end
        if GetResourceState('straye-capture') ~= 'started' then return 'error: straye-capture is not started (ctl.sh capture on)' end
        nextId = nextId + 1
        local rid, p = nextId, promise.new()
        pending[rid] = { p = p, target = id }
        SetTimeout(20000, function()
            if pending[rid] then pending[rid] = nil; p:resolve('timeout: the game sent no screenshot') end
        end)
        TriggerClientEvent('harness_ctl:snap', tonumber(id), rid)
        local data = Citizen.Await(p)
        local b64 = data:match('^data:image/%a+;base64,(.+)$')
        if not b64 then return data:match('^%a+:') and data or ('error: not an image: ' .. data:sub(1, 80)) end
        SaveResourceFile(RES, name .. '.b64', b64, -1)
        return GetResourcePath(RES) .. '/' .. name .. '.b64'
    end,
}

local function serverCommand(args, id, raw)
    local fn = SERVER[args[1]]
    if not fn then return nil end
    local ok, out = pcall(fn, args, id, raw)
    return ok and tostring(out) or ('error: ' .. tostring(out))
end

-- One command, server-side or in the game. `qid` is the player id from the request (`me` = the one dev player).
local function runOne(cmd, qid)
    local args = {}
    for w in cmd:gmatch('%S+') do args[#args + 1] = w end
    if #args == 0 then return 'empty' end
    local id = target(qid)
    if args[1] == 'players' or args[1] == 'exec' then return serverCommand(args, id, cmd) end
    if not id or id == '' or GetPlayerName(id) == nil then
        return 'no such player: ' .. tostring(qid) .. ' (players: ' .. table.concat(GetPlayers(), ',') .. ')'
    end
    local reply = serverCommand(args, id, cmd)
    if reply then return reply end
    nextId = nextId + 1
    local rid, p = nextId, promise.new()
    pending[rid] = { p = p, target = id }
    SetTimeout(TIMEOUT_MS, function()
        if pending[rid] then pending[rid] = nil; p:resolve('timeout: the game did not answer') end
    end)
    TriggerClientEvent('harness_ctl:run', tonumber(id), rid, cmd)
    return Citizen.Await(p)
end

local MAX_STEPS = 40

local function scriptLines(script)
    local out = {}
    for line in (script .. '\n'):gmatch('([^\r\n]*)\r?\n') do
        local s = line:match('^%s*(.-)%s*$')
        if s ~= '' and not s:match('^#') then out[#out + 1] = s end
    end
    return out
end

do
    local t = scriptLines("a\n\n# c\r\n  b  \n")
    assert(t[1] == 'a' and t[2] == 'b' and #t == 2, 'scriptLines')
end

local function stopped(reply)
    return reply:match('^timeout:') or reply:match('^error:') or reply:match('^refused:') or reply:match('^no such player')
end

-- Run a list in order on this machine. One reply for the whole list. Stop at the first failure.
local function runScript(script, qid)
    local steps = scriptLines(script)
    if #steps == 0 then return 'nothing to run' end
    if #steps > MAX_STEPS then return ('too many steps: %d (max %d)'):format(#steps, MAX_STEPS) end
    local out = {}
    for i, cmd in ipairs(steps) do
        local reply = runOne(cmd, qid)
        out[#out + 1] = ('%d %s\n%s'):format(i, cmd, reply)
        if stopped(reply) then out[#out + 1] = 'stopped'; break end
    end
    return table.concat(out, '\n')
end

local function send(res, text)
    res.writeHead(200, { ['Content-Type'] = 'text/plain' })
    res.send(text)
end

local jobs = {}
local nextJob = 0
local JOB_TTL = 600

local function newJob()
    local now = os.time()
    for id, j in pairs(jobs) do
        if now - j.t > JOB_TTL then jobs[id] = nil end
    end
    nextJob = nextJob + 1
    local id = tostring(nextJob)
    jobs[id] = { done = false, t = now }
    return id
end

SetHttpHandler(function(req, res)
    local path, query = (req.path or ''):match('^([^?]*)%??(.*)$')
    local ip = (req.address or ''):match('^%[?([%d%.]+)')
    local q = {}
    for k, v in query:gmatch('([^&=]+)=([^&]*)') do q[k] = unescape(v) end
    if ip ~= '127.0.0.1' or q.token ~= TOKEN or (path ~= '/do' and path ~= '/batch' and path ~= '/result') then
        res.writeHead(404)
        return res.send('')
    end
    if path == '/result' then
        local job = jobs[q.job or '']
        if not job then return send(res, 'error: no such job ' .. tostring(q.job)) end
        if not job.done then return send(res, 'pending') end
        jobs[q.job] = nil
        return send(res, job.reply)
    end
    if path == '/batch' then
        req.setDataHandler(function(body)
            local id = newJob()
            local job = jobs[id]
            Citizen.CreateThread(function()
                job.reply = runScript(body or '', q.id)
                job.done = true
            end)
            send(res, 'job:' .. id)
        end)
        return
    end
    if not q.cmd then res.writeHead(404); return res.send('') end
    local id = newJob()
    local job = jobs[id]
    Citizen.CreateThread(function()
        job.reply = runOne(q.cmd, q.id)
        job.done = true
    end)
    send(res, 'job:' .. id)
end)

print('[harness_ctl] ready')
