-- Commands run in the player's game; each takes (args, raw line) and returns a reply string. server.lua sends them.
local C, USAGE = {}, {}
local spawned = {}            -- entities made here; `clear` deletes them
local clock, weather          -- locks, reapplied twice a second because other resources sync both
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

local function keep(e) spawned[#spawned + 1] = e; return e end

-- a point in front of the player (local y), for spawns
local function ahead(d) return GetOffsetFromEntityInWorldCoords(PlayerPedId(), 0.0, d, 0.0) end

local function stopCam()
    if cam then RenderScriptCams(false, false, 0, true, false); DestroyCam(cam, false) end
    cam, camMode = nil, nil
end

def('help', '', function() table.sort(USAGE); return table.concat(USAGE, '\n') end)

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

def('time', 'h [m] | off: lock the clock', function(a)
    if a[1] == 'off' then clock = nil; NetworkClearClockTimeOverride(); return 'clock: free' end
    clock = { h = math.floor(n(a[1], 12)) % 24, m = math.floor(n(a[2], 0)) % 60 }
    NetworkOverrideClockTime(clock.h, clock.m, 0)
    return ('clock locked at %02d:%02d'):format(clock.h, clock.m)
end)

def('weather', 'NAME | off: lock the weather (CLEAR, EXTRASUNNY, RAIN, THUNDER, FOGGY, SNOW, XMAS ...)', function(a)
    if not a[1] or a[1] == 'off' then weather = nil; ClearOverrideWeather(); ClearWeatherTypePersist(); return 'weather: free' end
    weather = a[1]:upper()
    SetOverrideWeather(weather)
    return 'weather locked: ' .. weather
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
    return 'playing'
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

RegisterNetEvent('harness_ctl:run', function(rid, line)
    local args = {}
    for w in line:gmatch('%S+') do args[#args + 1] = w end
    local name = table.remove(args, 1)
    local fn = C[name]
    local ok, out = true, 'unknown command: ' .. tostring(name) .. ' (help lists them)'
    if fn then ok, out = pcall(fn, args, line) end
    TriggerServerEvent('harness_ctl:reply', rid, ok and tostring(out or 'ok') or ('error: ' .. tostring(out)))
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
        if GetGameTimer() >= nextLock then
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
    if clock then NetworkClearClockTimeOverride() end
    if weather then ClearOverrideWeather(); ClearWeatherTypePersist() end
    DisplayRadar(true)
    FreezeEntityPosition(PlayerPedId(), false)
    for _, e in ipairs(spawned) do if DoesEntityExist(e) then DeleteEntity(e) end end
end)
