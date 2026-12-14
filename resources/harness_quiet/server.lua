-- While this resource runs, ambient (random) peds and vehicles are deleted as they are created. Players and anything
-- a script spawns (POPTYPE_MISSION) are kept, so a test can still spawn the vehicles and NPCs it is about.
-- ePopulationType: 1 random permanent, 2 parked, 3 patrol, 4 scenario, 5 ambient (citizenfx native-decls).
local AMBIENT = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true }

local function isAmbient(entity)
    return AMBIENT[GetEntityPopulationType(entity)] == true
end

-- cancelling entityCreating deletes the entity at once (citizen-server-impl ServerGameState.cpp)
AddEventHandler('entityCreating', function(entity)
    if isAmbient(entity) then CancelEvent() end
end)

-- clear what already exists, sparing players and anything a player is driving
local function hasPlayerDriver(vehicle)
    local driver = GetPedInVehicleSeat(vehicle, -1)
    return driver ~= 0 and IsPedAPlayer(driver)
end

CreateThread(function()
    local removed = 0
    for _, ped in ipairs(GetAllPeds()) do
        if isAmbient(ped) and not IsPedAPlayer(ped) then DeleteEntity(ped); removed = removed + 1 end
    end
    for _, vehicle in ipairs(GetAllVehicles()) do
        if isAmbient(vehicle) and not hasPlayerDriver(vehicle) then DeleteEntity(vehicle); removed = removed + 1 end
    end
    print(('harness_quiet: ambient traffic and peds off (%d removed)'):format(removed))
end)
