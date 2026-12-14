-- ctl.sh talks to this over http://127.0.0.1:30120/harness_ctl/do?token=..&id=..&cmd=.. . Localhost and the token only.
-- Client commands are sent to the player's game and the reply comes back in the HTTP body; `players` and `bag` run here.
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

local function serverCommand(args)
    if args[1] == 'players' then
        local out = {}
        for _, id in ipairs(GetPlayers()) do out[#out + 1] = ('%s %s ping=%s'):format(id, GetPlayerName(id), GetPlayerPing(id)) end
        return #out > 0 and table.concat(out, '\n') or '(no players)'
    elseif args[1] == 'bag' and args[3] then   -- bag <id> <key>: a player's state bag value as json
        return json.encode(Player(tonumber(args[2])).state[args[3]])
    end
end

SetHttpHandler(function(req, res)
    local path, query = (req.path or ''):match('^([^?]*)%??(.*)$')
    local ip = (req.address or ''):match('^%[?([%d%.]+)')
    local q = {}
    for k, v in query:gmatch('([^&=]+)=([^&]*)') do q[k] = unescape(v) end
    if path ~= '/do' or ip ~= '127.0.0.1' or q.token ~= TOKEN or not q.cmd then
        res.writeHead(404)
        return res.send('')
    end
    local reply
    local args = {}
    for w in q.cmd:gmatch('%S+') do args[#args + 1] = w end
    reply = serverCommand(args)
    if not reply then
        local id = target(q.id)
        if not id or id == '' or GetPlayerName(id) == nil then
            reply = 'no such player: ' .. tostring(q.id) .. ' (players: ' .. table.concat(GetPlayers(), ',') .. ')'
        else
            nextId = nextId + 1
            local rid, p = nextId, promise.new()
            pending[rid] = { p = p, target = id }
            SetTimeout(TIMEOUT_MS, function()
                if pending[rid] then pending[rid] = nil; p:resolve('timeout: the game did not answer') end
            end)
            TriggerClientEvent('harness_ctl:run', tonumber(id), rid, q.cmd)
            reply = Citizen.Await(p)
        end
    end
    res.writeHead(200, { ['Content-Type'] = 'text/plain' })
    res.send(reply)
end)

print('[harness_ctl] ready')
