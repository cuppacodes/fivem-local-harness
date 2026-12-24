-- Commands run in the player's game; each takes (args, raw line) and returns a reply string. server.lua sends them.
local C, USAGE = {}, {}
local spawned = {}            -- entities made here; `clear` deletes them
local clock, weather          -- the locks: { h, m } and a weather name
local viaLayer = false        -- they are held as a whip_core time/weather layer (else natives, re-applied below)
local cam, camMode, orbit     -- scripted camera: nil | 'fixed' | 'orbit'
local hudOff = false

local BONES = { lhand = 18905, rhand = 57005, head = 31086, chest = 24818, lfoot = 14201, rfoot = 52301 }

local function n(s, d) return tonumber(s) or d end
local function r2(x) return math.floor(x * 100 + 0.5) / 100 end
local function v3(v) return { r2(v.x), r2(v.y), r2(v.z) } end
local function on(s) return s ~= 'off' and s ~= '0' and s ~= 'false' end

local function def(name, usage, fn) C[name] = fn; USAGE[#USAGE + 1] = ('%-9s %s'):format(name, usage) end

local function loadModel(m)
    local hash = tonumber(m) or joaat(m)
    if not IsModelInCdimage(hash) then return nil end
    RequestModel(hash)
    local t = GetGameTimer() + 8000
    while not HasModelLoaded(hash) and GetGameTimer() < t do Wait(0) end
    return HasModelLoaded(hash) and hash or nil
end

local lastAnim = nil     -- { dict, name } of the last `anim`
local function keep(e) spawned[#spawned + 1] = e; return e end

-- a point in front of the player (local y), for spawns
local function ahead(d) return GetOffsetFromEntityInWorldCoords(PlayerPedId(), 0.0, d, 0.0) end

local function stopCam()
    if cam then RenderScriptCams(false, false, 0, true, false); DestroyCam(cam, false) end
    cam, camMode = nil, nil
end

def('help', '', function()
    table.sort(USAGE)
    return table.concat(USAGE, '\n') .. '\n-- run on the server:\n' ..
        'players  who is on\nbag      <key>: the player\'s state bag value\ndev      on|off: WHIP developer mode (needed by screen, press)\n' ..
        'me       the character: charId, name, cash, health, job\ngive     <item> [n]: WHIP AddItem\nrevive   WHIP RevivePlayer\n' ..
        'serrors  [n]: the server\'s error log (errors is the game\'s)\nexec     <console command>: as the server console (whip_giveitem, whip_players ...)\n' ..
        'snap     <name.jpg>: the game frame at 1080p from straye-capture (ctl.sh snap <out.jpg>)'
end)

def('where', 'position, heading, vehicle, interior, camera, clock, locks', function()
    local p = PlayerPedId()
    local veh = GetVehiclePedIsIn(p, false)
    return json.encode({
        pos = v3(GetEntityCoords(p)), heading = r2(GetEntityHeading(p)), speed = r2(GetEntitySpeed(p)),
        vehicle = veh ~= 0 and GetDisplayNameFromVehicleModel(GetEntityModel(veh)) or nil,
        interior = GetInteriorFromEntity(p), health = GetEntityHealth(p),
        cam = { pos = v3(GetFinalRenderedCamCoord()), rot = v3(GetFinalRenderedCamRot(2)), scripted = camMode },
        clock = { GetClockHours(), GetClockMinutes() }, clockLock = clock ~= nil, weatherLock = weather,
        frozen = IsEntityPositionFrozen(p), hud = not hudOff,
    })
end)

def('tp', 'x y z [heading]: teleport as is (a car comes along)', function(a)
    local x, y, z = n(a[1]), n(a[2]), n(a[3])
    if not (x and y and z) then return 'usage: tp x y z [heading]' end
    local p = PlayerPedId()
    local e = GetVehiclePedIsIn(p, false)
    if e == 0 then e = p end
    RequestCollisionAtCoord(x, y, z)
    SetEntityCoordsNoOffset(e, x, y, z, false, false, false)
    if a[4] then SetEntityHeading(e, n(a[4], 0.0) + 0.0) end
    return 'at ' .. json.encode(v3(GetEntityCoords(p)))
end)

def('tpg', 'x y [heading]: teleport onto the ground at x, y (waits for the map to load)', function(a)
    local x, y = n(a[1]), n(a[2])
    if not (x and y) then return 'usage: tpg x y [heading]' end
    local p = PlayerPedId()
    FreezeEntityPosition(p, true)   -- no falling while the ground streams in
    SetEntityCoordsNoOffset(p, x, y, 200.0, false, false, false)
    if a[3] then SetEntityHeading(p, n(a[3], 0.0) + 0.0) end
    local z
    for _ = 1, 60 do
        RequestCollisionAtCoord(x, y, 200.0)
        local found, gz = GetGroundZFor_3dCoord(x, y, 1000.0, false)
        if found then z = gz break end
        Wait(100)
    end
    if z then SetEntityCoordsNoOffset(p, x, y, z + 1.0, false, false, false) end
    FreezeEntityPosition(p, false)
    return z and ('on the ground at ' .. json.encode(v3(GetEntityCoords(p)))) or 'no ground found (map not loaded?): left at z=200'
end)

def('heading', 'deg: turn the player', function(a) SetEntityHeading(PlayerPedId(), n(a[1], 0.0) + 0.0); return 'ok' end)

def('face', 'x y: turn to look at a point', function(a)
    local c = GetEntityCoords(PlayerPedId())
    SetEntityHeading(PlayerPedId(), GetHeadingFromVector_2d(n(a[1], c.x) - c.x, n(a[2], c.y) - c.y))
    return 'ok'
end)

-- Time and weather. With whip_core running, its own clock re-applies the time every second, so a native override
-- fights it and the sky flashes between the two. Hold ours as a whip_core layer instead (it wins by priority and
-- nothing flickers); without whip_core, set the natives and re-apply them (the thread below).
local LAYER = 'harness_ctl'

-- push `clock` / `weather` to the world; returns true or false, why
local function applyWorld()
    local whip = GetResourceState('whip_core') == 'started'
    if clock or weather then
        if whip then
            local ok, why = exports.whip_core:SetWeatherLayer(LAYER, {
                priority = 1000, hour = clock and clock.h, minute = clock and clock.m, frozen = clock and true or nil, weather = weather })
            if not ok then return false, why end
            viaLayer = true
        else
            viaLayer = false
            if clock then NetworkOverrideClockTime(clock.h, clock.m, 0) end
            if weather then SetOverrideWeather(weather) end
        end
    else
        if viaLayer and whip then exports.whip_core:ClearWeatherLayer(LAYER) end
        if not viaLayer then NetworkClearClockTimeOverride(); ClearOverrideWeather(); ClearWeatherTypePersist() end
        viaLayer = false
    end
    return true
end

def('time', 'h [m] | off: lock the clock', function(a)
    local was = clock
    if a[1] == 'off' then clock = nil
    else clock = { h = math.floor(n(a[1], 12)) % 24, m = math.floor(n(a[2], 0)) % 60 } end
    local ok, why = applyWorld()
    if not ok then clock = was; return 'refused: ' .. tostring(why) end
    return clock and ('clock locked at %02d:%02d'):format(clock.h, clock.m) or 'clock: free'
end)

def('weather', 'NAME | off: lock the weather (CLEAR, EXTRASUNNY, RAIN, THUNDER, FOGGY, SNOW, XMAS ...)', function(a)
    local was = weather
    if not a[1] or a[1] == 'off' then weather = nil else weather = a[1]:upper() end
    local ok, why = applyWorld()
    if not ok then weather = was; return 'refused: ' .. tostring(why) end
    return weather and ('weather locked: ' .. weather) or 'weather: free'
end)

def('god', 'on|off: invincible', function(a)
    local p = PlayerPedId()
    SetEntityInvincible(p, on(a[1])); SetPlayerInvincible(PlayerId(), on(a[1]))
    return 'god ' .. (on(a[1]) and 'on' or 'off')
end)

def('freeze', 'on|off: hold the player still', function(a) FreezeEntityPosition(PlayerPedId(), on(a[1])); return 'ok' end)
def('invis', 'on|off: hide the player from the world', function(a) SetEntityVisible(PlayerPedId(), not on(a[1]), false); return 'ok' end)
def('heal', 'full health, clean', function() local p = PlayerPedId(); SetEntityHealth(p, GetEntityMaxHealth(p)); ClearPedBloodDamage(p); return 'ok' end)
def('hud', 'on|off: hide the HUD and radar (clean screenshots)', function(a) hudOff = not on(a[1]); DisplayRadar(not hudOff); return 'hud ' .. (hudOff and 'off' or 'on') end)
def('fade', 'out|in: screen fade', function(a) if a[1] == 'out' then DoScreenFadeOut(300) else DoScreenFadeIn(300) end; return 'ok' end)

def('veh', 'model [in]: spawn a car 4 m ahead; `in` sits you in it', function(a)
    local hash = a[1] and loadModel(a[1])
    if not hash then return 'unknown or unloadable model: ' .. tostring(a[1]) end
    local p, c = PlayerPedId(), ahead(4.0)
    local v = keep(CreateVehicle(hash, c.x, c.y, c.z, GetEntityHeading(p), true, false))
    SetVehicleOnGroundProperly(v)
    SetModelAsNoLongerNeeded(hash)
    if a[2] == 'in' then SetPedIntoVehicle(p, v, -1) end
    return 'spawned ' .. a[1]
end)

def('npc', 'model [x y z h] [freeze]: spawn a ped (default 2 m ahead, facing you)', function(a)
    local hash = a[1] and loadModel(a[1])
    if not hash then return 'unknown or unloadable model: ' .. tostring(a[1]) end
    local p = PlayerPedId()
    local c = ahead(2.0)
    local x, y, z = n(a[2], c.x), n(a[3], c.y), n(a[4], c.z)
    local ped = keep(CreatePed(4, hash, x, y, z - 1.0, n(a[5], GetEntityHeading(p) + 180.0) + 0.0, true, false))
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedKeepTask(ped, true)
    if a[6] == 'freeze' or a[2] == 'freeze' then FreezeEntityPosition(ped, true) end
    SetModelAsNoLongerNeeded(hash)
    return ('npc %d (net %d)'):format(ped, NetworkGetNetworkIdFromEntity(ped))
end)

def('obj', 'model [x y z]: spawn an object (default 2 m ahead)', function(a)
    local hash = a[1] and loadModel(a[1])
    if not hash then return 'unknown or unloadable model: ' .. tostring(a[1]) end
    local c = ahead(2.0)
    keep(CreateObject(hash, n(a[2], c.x), n(a[3], c.y), n(a[4], c.z), true, true, false))
    SetModelAsNoLongerNeeded(hash)
    return 'ok'
end)

def('clear', 'delete everything veh / npc / obj spawned here', function()
    local k = #spawned
    for _, e in ipairs(spawned) do
        if DoesEntityExist(e) then SetEntityAsMissionEntity(e, true, true); DeleteEntity(e) end
    end
    spawned = {}
    return ('deleted %d'):format(k)
end)

def('anim', 'dict name [flag=1] [ms=-1]: play an animation on the player', function(a)
    if not (a[1] and a[2]) then return 'usage: anim dict name [flag] [ms]' end
    RequestAnimDict(a[1])
    local t = GetGameTimer() + 5000
    while not HasAnimDictLoaded(a[1]) and GetGameTimer() < t do Wait(0) end
    if not HasAnimDictLoaded(a[1]) then return 'anim dict not found: ' .. a[1] end
    TaskPlayAnim(PlayerPedId(), a[1], a[2], 8.0, -8.0, math.floor(n(a[4], -1)), math.floor(n(a[3], 1)), 0.0, false, false, false)
    lastAnim = { a[1], a[2] }
    return 'playing'
end)

-- The clip to scrub: the one given as dict name, else the last one `anim` played.
local function target(a, i)
    if a[i] and a[i + 1] then return a[i], a[i + 1] end
    if lastAnim then return lastAnim[1], lastAnim[2] end
end

def('animt', 'phase [dict name]: freeze the clip at phase 0..1 (a scrub bar: step it, `shot` each step)', function(a)
    local dict, name = target(a, 2)
    if not (n(a[1]) and dict) then return 'usage: animt phase [dict name] (play one with `anim` first)' end
    local ped = PlayerPedId()
    if not IsEntityPlayingAnim(ped, dict, name, 3) then return dict .. ' / ' .. name .. ' is not playing' end
    SetEntityAnimSpeed(ped, dict, name, 0.0)
    SetEntityAnimCurrentTime(ped, dict, name, math.max(0.0, math.min(1.0, n(a[1]) + 0.0)))
    return ('frozen at %.3f'):format(GetEntityAnimCurrentTime(ped, dict, name))
end)

def('animspeed', 'x [dict name]: playback speed of the clip (1 normal, 0.2 slow, 0 frozen)', function(a)
    local dict, name = target(a, 2)
    if not (n(a[1]) and dict) then return 'usage: animspeed x [dict name]' end
    SetEntityAnimSpeed(PlayerPedId(), dict, name, n(a[1]) + 0.0)
    return 'speed ' .. a[1]
end)

def('animinfo', '[dict name]: is it playing, its phase and length', function(a)
    local dict, name = target(a, 1)
    if not dict then return 'usage: animinfo [dict name]' end
    local ped = PlayerPedId()
    local playing = IsEntityPlayingAnim(ped, dict, name, 3)
    return json.encode({ clip = dict .. ' / ' .. name, playing = playing,
        phase = playing and r2(GetEntityAnimCurrentTime(ped, dict, name)) or nil,
        ms = playing and math.floor(GetEntityAnimTotalTime(ped, dict, name)) or nil })
end)

def('walk', 'x y z [speed=1]: walk to a point (2 jog, 3 sprint)', function(a)
    if not (n(a[1]) and n(a[2]) and n(a[3])) then return 'usage: walk x y z [speed]' end
    TaskGoStraightToCoord(PlayerPedId(), n(a[1]) + 0.0, n(a[2]) + 0.0, n(a[3]) + 0.0, n(a[4], 1.0) + 0.0, -1, 0.0, 0.5)
    return 'walking'
end)

def('stop', 'clear the player\'s tasks and animation', function() ClearPedTasks(PlayerPedId()); return 'ok' end)

def('cam', 'off | pos x y z [pitch roll yaw] | point x y z | fov n | orbit dist angle height [look] [fov]  (angle 0 front, 90 right, 180 back; look = z offset or lhand rhand head chest)', function(a)
    local sub = a[1]
    if sub == 'off' or not sub then stopCam(); return 'camera: gameplay' end
    if not cam then
        cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
        local c = GetFinalRenderedCamCoord()
        SetCamCoord(cam, c.x, c.y, c.z)
        RenderScriptCams(true, false, 0, true, false)
    end
    if sub == 'pos' then
        camMode = 'fixed'
        SetCamCoord(cam, n(a[2], 0.0) + 0.0, n(a[3], 0.0) + 0.0, n(a[4], 0.0) + 0.0)
        if a[5] then SetCamRot(cam, n(a[5], 0.0) + 0.0, n(a[6], 0.0) + 0.0, n(a[7], 0.0) + 0.0, 2) end
    elseif sub == 'point' then
        camMode = 'fixed'
        PointCamAtCoord(cam, n(a[2], 0.0) + 0.0, n(a[3], 0.0) + 0.0, n(a[4], 0.0) + 0.0)
    elseif sub == 'fov' then
        SetCamFov(cam, n(a[2], 50.0) + 0.0)
    elseif sub == 'orbit' then
        orbit = { d = n(a[2], 2.5), a = n(a[3], 0.0), h = n(a[4], 0.5), bone = BONES[a[5] or ''], look = n(a[5], 0.2) }
        SetCamFov(cam, n(a[6], 50.0) + 0.0)
        camMode = 'orbit'
    else
        return 'usage: cam off | pos | point | fov | orbit'
    end
    return 'camera: ' .. tostring(camMode)
end)

def('lua', 'code: run Lua in the game (an expression returns its value); needs the whole rest of the line', function(_, raw)
    local code = raw:match('^%S+%s+(.*)$')
    if not code then return 'usage: lua <code>' end
    local fn, err = load('return ' .. code, 'ctl')
    if not fn then fn, err = load(code, 'ctl') end
    if not fn then return 'compile: ' .. tostring(err) end
    local ok, r = pcall(fn)
    if not ok then return 'error: ' .. tostring(r) end
    if type(r) == 'table' then local okj, s = pcall(json.encode, r); return okj and s or tostring(r) end
    return tostring(r)
end)

-- ---------------------------------------------------------------- WHIP's own client tools (the fivem-whip skill)
-- Each whip_core export answers `result` or `false, why`; ReadScreen / PressScreen need developer mode (`ctl.sh dev on`).
def('cmd', 'chat command: run it as the player, as if typed in chat (/car adder, /time 13, /tp 1 2 3, /e wave ...)', function(_, raw)
    local line = raw:match('^%S+%s+(.*)$')
    if not line then return 'usage: cmd <command without the slash>' end
    ExecuteCommand((line:gsub('^/', '')))
    return 'ran: ' .. line
end)

def('screen', '[controls]: what whip_core\'s screens and every page-tools page show: text lines (and clickable controls)', function(a)
    local r, why = exports.whip_core:ReadScreen({ text = true, controls = a[1] == 'controls' })
    if not r then return 'refused: ' .. tostring(why) end
    local out = { 'view: ' .. json.encode(r.view), 'focus: ' .. tostring(r.focus) }
    for _, t in ipairs(r.text or {}) do out[#out + 1] = tostring(t) end
    for _, c in ipairs(r.controls or {}) do
        out[#out + 1] = ('[%s] %s (%s)%s'):format(tostring(c.id), tostring(c.label or c.words), tostring(c.kind), c.near and (' near ' .. c.near) or '')
    end
    return table.concat(out, '\n')
end)

def('press', 'words [:: choice]: press the control with those words, as a mouse would (read `screen controls` first)', function(_, raw)
    local words = raw:match('^%S+%s+(.*)$')
    if not words then return 'usage: press <words> [:: choice]' end
    local target, choose = words:match('^(.-)%s*::%s*(.-)$')
    local r, why = exports.whip_core:PressScreen(target or words, choose and { choose = choose } or nil)
    if not r then return 'refused: ' .. tostring(why) end
    return json.encode(r)
end)

def('errors', '[n]: whip_core\'s client error log, the last n (default 10)', function(a)
    local log, why = exports.whip_core:GetErrorLog({ max = math.floor(n(a[1], 10)) })
    if not log then return 'refused: ' .. tostring(why) end
    local out = {}
    for _, e in ipairs(log.entries or {}) do out[#out + 1] = ('[%s] %s %s%s'):format(e.resource, e.kind, e.text, e.count > 1 and (' x' .. e.count) or '') end
    return #out > 0 and table.concat(out, '\n') or '(no client errors)'
end)

def('fps', '[seconds=3]: frame rate over a few seconds (whip_core MeasureFrames)', function(a)
    local r, why = exports.whip_core:MeasureFrames({ seconds = math.floor(n(a[1], 3)) })
    if not r then return 'refused: ' .. tostring(why) end
    return json.encode(r)
end)

-- snap (server.lua): straye-capture's page returns the frame here, scaled to 1080p; a latent event carries it back
-- (~180 KB as base64, ~1.5 s: latent events move only ~150 KB/s here, so a png, ~5 MB, would take ~40 s)
RegisterNetEvent('harness_ctl:snap', function(rid)
    local ok, err = pcall(function()
        exports['straye-capture']:requestScreenshot({ encoding = 'jpg', width = 1920, height = 1080 }, function(data)
            TriggerLatentServerEvent('harness_ctl:reply', 1000000, rid, tostring(data))
        end)
    end)
    if not ok then TriggerServerEvent('harness_ctl:reply', rid, 'error: straye-capture: ' .. tostring(err)) end
end)

RegisterNetEvent('harness_ctl:run', function(rid, line)
    local args = {}
    for w in line:gmatch('%S+') do args[#args + 1] = w end
    local name = table.remove(args, 1)
    local fn = C[name]
    local ok, out = true, 'unknown command: ' .. tostring(name) .. ' (help lists them)'
    if fn then ok, out = pcall(fn, args, line) end
    local text = ok and tostring(out or 'ok') or ('error: ' .. tostring(out))
    TriggerServerEvent('harness_ctl:reply', rid, #text > 12000 and (text:sub(1, 12000) .. '\n...cut') or text)
end)

-- per frame only while a camera orbit or the HUD hide needs it
CreateThread(function()
    local nextLock = 0
    while true do
        if camMode == 'orbit' and cam then
            local p = PlayerPedId()
            local centre = orbit.bone and GetPedBoneCoords(p, orbit.bone, 0.0, 0.0, 0.0)
                or (GetEntityCoords(p) + vector3(0.0, 0.0, orbit.look))
            local hd, an = math.rad(GetEntityHeading(p)), math.rad(orbit.a)
            local lx, ly = math.sin(an) * orbit.d, math.cos(an) * orbit.d   -- local x right, y forward
            SetCamCoord(cam, centre.x + math.cos(hd) * lx - math.sin(hd) * ly,
                centre.y + math.sin(hd) * lx + math.cos(hd) * ly, centre.z + orbit.h)
            PointCamAtCoord(cam, centre.x, centre.y, centre.z)
        end
        if hudOff then HideHudAndRadarThisFrame() end
        if not viaLayer and GetGameTimer() >= nextLock then   -- no whip_core: nothing else sets these, but the game drifts
            nextLock = GetGameTimer() + 500
            if clock then NetworkOverrideClockTime(clock.h, clock.m, 0) end
            if weather then SetOverrideWeather(weather) end
        end
        Wait((camMode == 'orbit' or hudOff) and 0 or 250)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    stopCam()
    clock, weather = nil, nil
    applyWorld()
    DisplayRadar(true)
    FreezeEntityPosition(PlayerPedId(), false)
    for _, e in ipairs(spawned) do if DoesEntityExist(e) then DeleteEntity(e) end end
end)

-- the game's idle camera takes over after a while without input, also from a scripted camera: it would spoil pictures and frame rates
CreateThread(function()
    while true do
        InvalidateIdleCam()
        InvalidateVehicleIdleCam()
        Wait(1000)
    end
end)

-- a server's away (AFK) script takes the camera after minutes without input: hold sprint for 1.5 s every 4 minutes, which counts as input
CreateThread(function()
    while true do
        Wait(240000)
        local stop = GetGameTimer() + 1500
        while GetGameTimer() < stop do
            SetControlNormal(0, 21, 1.0)
            Wait(0)
        end
    end
end)
