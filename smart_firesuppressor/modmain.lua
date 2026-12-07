GLOBAL.setmetatable(env, {
    __index = function(t, k)
        return GLOBAL.rawget(GLOBAL, k)
    end,
})

local Config = require("smart_firesuppressor/config")
local SmartController = require("smart_firesuppressor/smart_controller")

local cfg = Config.Load(GetModConfigData)

AddStategraphPostInit("firesuppressor", function(sg)
    SmartController.PatchStateGraph(sg)
end)

AddPrefabPostInit("firesuppressor", function(inst)
    SmartController.AttachClientVisuals(inst, cfg)
    SmartController.Attach(inst, cfg)
end)

AddPrefabPostInit("firesuppressor_placer", function(inst)
    SmartController.PatchPlacer(inst, cfg)
end)

if cfg.ignore_campfires then
    AddPrefabPostInit("snowball", function(inst)
        if not TheWorld.ismastersim then
            return
        end
        if inst.components.wateryprotection ~= nil then
            inst.components.wateryprotection:AddIgnoreTag("campfire")
        end
    end)
end
