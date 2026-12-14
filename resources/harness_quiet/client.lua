-- Ambient traffic and peds are not created while this resource runs.
-- The multipliers and budgets are spawn controls: the game does not generate them.
-- Cars and peds already in the world are left alone. Script spawns (/car, test NPCs,
-- population type mission) are not population spawns, so they still appear.
CreateThread(function()
    while true do
        SetPedDensityMultiplierThisFrame(0.0)
        SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)
        SetVehicleDensityMultiplierThisFrame(0.0)
        SetRandomVehicleDensityMultiplierThisFrame(0.0)
        SetParkedVehicleDensityMultiplierThisFrame(0.0)
        SetVehiclePopulationBudget(0)
        SetPedPopulationBudget(0)
        Wait(0)
    end
end)
