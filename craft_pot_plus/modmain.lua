local require = GLOBAL.require
local TheInput = GLOBAL.TheInput
local TheNet = GLOBAL.TheNet
local json = GLOBAL.json
local pcall = GLOBAL.pcall
local type = GLOBAL.type
local pairs = GLOBAL.pairs
local ipairs = GLOBAL.ipairs
local table = GLOBAL.table
local string = GLOBAL.string
local tostring = GLOBAL.tostring
local print = GLOBAL.print

-- Public Modder APIs preserved from original Craft Pot
require "ingredienttags"
require "cookingpots"
require "foodatlas"

local Sync = require "utils/craftpot_sync"
local RPC_NS = Sync.RPC_NAMESPACE

Assets = {
    Asset("ATLAS", "images/food_tags.xml"),
    Asset("ATLAS", "images/recipe_hud.xml"),
}

-- ============================================================================
-- Dual-Side Network Bridge (Catalog Sync + Server-Authoritative Prediction)
-- ============================================================================
local _serverSyncCounter = 0
local _clientAssembler = Sync.CreateChunkAssembler()
local _pendingCatalog = nil

local function DeliverCatalogToLocalClient(catalog)
    local player = GLOBAL.ThePlayer
    if player ~= nil and player.components ~= nil and player.components.knownfoods ~= nil then
        local changed = player.components.knownfoods:MergeServerCatalog(catalog)
        if changed and player.HUD ~= nil and player.HUD.controls ~= nil and player.HUD.controls.foodcrafting ~= nil then
            player.HUD.controls.foodcrafting:OnCatalogUpdated()
        end
    else
        _pendingCatalog = catalog
    end
end

local function DeliverPredictionToLocalClient(req_id, cooker_name, results)
    local player = GLOBAL.ThePlayer
    if player ~= nil and player.HUD ~= nil and player.HUD.controls ~= nil and player.HUD.controls.foodcrafting ~= nil then
        player.HUD.controls.foodcrafting:OnServerPrediction(req_id, cooker_name, results)
    end
end

local function ExtractServerCookerItems(cooker_ent)
    local items = {}
    if cooker_ent ~= nil and cooker_ent:IsValid() and cooker_ent.components ~= nil and cooker_ent.components.container ~= nil then
        local slots = cooker_ent.components.container.slots
        if type(slots) == "table" then
            for _, item in pairs(slots) do
                if item ~= nil and item.prefab ~= nil then
                    table.insert(items, item.prefab)
                end
            end
        end
        return cooker_ent.prefab, items
    end
    return nil, nil
end

local function HandleServerRequestCatalog(player)
    if player == nil or not GLOBAL.TheWorld or not GLOBAL.TheWorld.ismastersim then
        return
    end
    local cooking = require("cooking")
    local catalog = Sync.CollectServerCatalog(cooking, GLOBAL.EXCLUDED_COOKINGPOTS)

    -- Fast local path when host player is on the same machine as MasterSim
    if player == GLOBAL.ThePlayer then
        DeliverCatalogToLocalClient(catalog)
        return
    end

    if player.userid == nil then
        return
    end

    local ok, encoded = pcall(json.encode, catalog)
    if not ok or type(encoded) ~= "string" then
        return
    end

    _serverSyncCounter = _serverSyncCounter + 1
    local syncId = _serverSyncCounter
    local chunks = Sync.ChunkString(encoded, Sync.CHUNK_SIZE)
    local total = #chunks
    local rpc = GetClientModRPC(RPC_NS, "CatalogChunk")

    for seq, chunk in ipairs(chunks) do
        SendModRPCToClient(rpc, player.userid, syncId, seq, total, chunk)
    end
end

local function HandleServerRequestPredict(player, cooker_ent, req_id, cooker_name, items_json)
    if player == nil or not GLOBAL.TheWorld or not GLOBAL.TheWorld.ismastersim then
        return
    end

    local real_cooker, prefablist = ExtractServerCookerItems(cooker_ent)
    if real_cooker == nil or prefablist == nil then
        real_cooker = cooker_name
        prefablist = {}
        if type(items_json) == "string" and items_json ~= "" then
            local ok, decoded = pcall(json.decode, items_json)
            if ok and type(decoded) == "table" then
                prefablist = decoded
            end
        end
    end

    local cooking = require("cooking")
    local results = Sync.EvaluateCookerPrediction(real_cooker, prefablist, cooking)

    -- Fast local path for host player
    if player == GLOBAL.ThePlayer then
        DeliverPredictionToLocalClient(req_id, real_cooker, results)
        return
    end

    if player.userid == nil then
        return
    end

    local ok, encoded = pcall(json.encode, results)
    if ok and type(encoded) == "string" then
        SendModRPCToClient(GetClientModRPC(RPC_NS, "PredictResult"), player.userid, req_id, real_cooker, encoded)
    end
end

-- IMPORTANT: Always register both Server and Client ModRPCs unconditionally on both sides
-- so RPC ID tables stay synchronized between server and clients.
AddModRPCHandler(RPC_NS, "RequestCatalog", HandleServerRequestCatalog)
AddModRPCHandler(RPC_NS, "RequestPredict", HandleServerRequestPredict)

AddClientModRPCHandler(RPC_NS, "CatalogChunk", function(sync_id, seq, total, chunk)
    local assembled = _clientAssembler:Push(sync_id, seq, total, chunk)
    if assembled ~= nil then
        local ok, catalog = pcall(json.decode, assembled)
        if ok and type(catalog) == "table" then
            DeliverCatalogToLocalClient(catalog)
        end
    end
end)

AddClientModRPCHandler(RPC_NS, "PredictResult", function(req_id, cooker_name, result_json)
    if type(result_json) ~= "string" then
        return
    end
    local ok, results = pcall(json.decode, result_json)
    if ok and type(results) == "table" then
        DeliverPredictionToLocalClient(req_id, cooker_name, results)
    end
end)

GLOBAL.CraftPotNet = {
    RequestCatalog = function()
        local player = GLOBAL.ThePlayer
        if player == nil then
            return
        end
        if GLOBAL.TheWorld ~= nil and GLOBAL.TheWorld.ismastersim then
            HandleServerRequestCatalog(player)
        else
            SendModRPCToServer(GetModRPC(RPC_NS, "RequestCatalog"))
        end
    end,

    RequestPredict = function(cooker_ent, req_id, cooker_name, prefablist)
        local player = GLOBAL.ThePlayer
        if player == nil then
            return
        end
        local ok, items_json = pcall(json.encode, prefablist or {})
        items_json = ok and items_json or "[]"

        if GLOBAL.TheWorld ~= nil and GLOBAL.TheWorld.ismastersim then
            HandleServerRequestPredict(player, cooker_ent, req_id, cooker_name, items_json)
        else
            SendModRPCToServer(GetModRPC(RPC_NS, "RequestPredict"), cooker_ent, req_id, cooker_name, items_json)
        end
    end,
}

-- Dedicated server only needs the RPC handlers above; skip all UI/HUD hooks
if TheNet:IsDedicated() then
    return
end

-- ============================================================================
-- Client / Host HUD Integration
-- ============================================================================
local MouseFoodCrafting = require "widgets/mousefoodcrafting"

local _SimLoaded = false
local _GameLoaded = false
local _ControlsLoaded = false
local _PlayerLoaded = false

local function GetModConfig()
    return {
        lock_uncooked = GetModConfigData("lock_uncooked"),
        invert_controller = GetModConfigData("invert_controller"),
        has_popup = GetModConfigData("has_popup"),
        show_chance = GetModConfigData("show_chance"),
    }
end

local function OnAfterLoad(controls)
    if _GameLoaded ~= true or _SimLoaded ~= true or _PlayerLoaded ~= true or _ControlsLoaded ~= true then
        return false
    end

    -- Reset per-character flags so repicking via Celestial Portal cleanly re-initializes
    _PlayerLoaded = false
    _ControlsLoaded = false

    local player = GLOBAL.ThePlayer
    local foodcrafting = (controls and controls.foodcrafting)
        or (player and player.HUD and player.HUD.controls and player.HUD.controls.foodcrafting)

    if player and player.components and player.components.knownfoods and foodcrafting then
        local config = GetModConfig()
        player.components.knownfoods:OnAfterLoad(config)
        foodcrafting:OnAfterLoad(config, player)

        if _pendingCatalog ~= nil then
            local pending = _pendingCatalog
            _pendingCatalog = nil
            DeliverCatalogToLocalClient(pending)
        end

        -- Request authoritative catalog from server (immediate on host, chunked RPC on remote client)
        GLOBAL.CraftPotNet.RequestCatalog()
    end
end

local function OnPlayerLoad(player)
    _PlayerLoaded = true
    OnAfterLoad()
end

local function OnSimLoad()
    _SimLoaded = true
    OnAfterLoad()
end

local function OnGameLoad()
    _GameLoaded = true
    OnAfterLoad()
end

local function ControlsPostInit(self)
    _ControlsLoaded = true
    local player = GLOBAL.ThePlayer
    if player ~= nil and player.components.knownfoods == nil then
        player:AddComponent("knownfoods")
    end
    self.foodcrafting = self.containerroot:AddChild(MouseFoodCrafting())
    self.foodcrafting:Hide()
    OnAfterLoad(self)
end

-- Bind dynamic cookpot listeners lazily on first Open to avoid OnEntityReplicated race/global bugs
local function EnsureCookerListeners(container_inst)
    if container_inst == nil or container_inst.__craftpot_listening then
        return
    end
    container_inst.__craftpot_listening = true

    local function on_cooker_change()
        local player = GLOBAL.ThePlayer
        if player and player.HUD and player.HUD.controls and player.HUD.controls.foodcrafting then
            local fc = player.HUD.controls.foodcrafting
            if fc:IsOpen() and fc:IsViewingCooker(container_inst) then
                fc:SortFoods()
            end
        end
    end

    container_inst:ListenForEvent("itemget", on_cooker_change)
    container_inst:ListenForEvent("itemlose", on_cooker_change)

    -- Track cooked counts on host/server stewer completion
    if container_inst.components ~= nil and container_inst.components.stewer ~= nil then
        local stewer = container_inst.components.stewer
        local old_ondone = stewer.ondonecooking
        stewer.ondonecooking = function(inst, ...)
            if old_ondone ~= nil then
                old_ondone(inst, ...)
            end
            local player = GLOBAL.ThePlayer
            local product = inst.components.stewer and inst.components.stewer.product
            if product and player and player.components and player.components.knownfoods then
                player.components.knownfoods:IncrementCookCounter(product)
            end
        end
    end
end

local function PatchContainerLike(self)
    if self.__craftpot_hooked then
        return
    end
    self.__craftpot_hooked = true

    local old_open = self.Open
    local old_close = self.Close

    if type(old_open) == "function" then
        self.Open = function(inst, doer, ...)
            old_open(inst, doer, ...)
            if doer == GLOBAL.ThePlayer and GLOBAL.IsSupportedCookingPot(inst) then
                EnsureCookerListeners(inst.inst)
                local fc = doer.HUD and doer.HUD.controls and doer.HUD.controls.foodcrafting
                if fc ~= nil then
                    fc:Open(inst)
                end
            end
        end
    end

    if type(old_close) == "function" then
        self.Close = function(inst, doer, ...)
            old_close(inst, doer, ...)
            if doer ~= nil and doer ~= GLOBAL.ThePlayer then
                return
            end
            local player = GLOBAL.ThePlayer
            if player and player.HUD and player.HUD.controls and player.HUD.controls.foodcrafting then
                local fc = player.HUD.controls.foodcrafting
                if fc:IsOpen() and fc:IsViewingCooker(inst.inst) then
                    fc:Close(inst.inst)
                end
            end
        end
    end
end

-- Hook both container (host/mastersim) and container_replica (remote clients)
AddComponentPostInit("container", PatchContainerLike)
AddClassPostConstruct("components/container_replica", PatchContainerLike)

-- Track cook button clicks on client-side container widget as well for lock_uncooked counter
AddClassPostConstruct("widgets/containerwidget", function(self)
    local old_open = self.Open
    self.Open = function(widget, container, doer, ...)
        old_open(widget, container, doer, ...)
        if widget.button ~= nil and GLOBAL.IsSupportedCookingPot(container) then
            local old_onclick = widget.button.onclick
            widget.button:SetOnClick(function(...)
                local player = GLOBAL.ThePlayer
                if player and player.HUD and player.HUD.controls and player.HUD.controls.foodcrafting then
                    local recipe = player.HUD.controls.foodcrafting:GetProduct()
                    if recipe ~= nil and recipe.name and player.components.knownfoods then
                        player.components.knownfoods:IncrementCookCounter(recipe.name)
                    end
                end
                if old_onclick ~= nil then
                    return old_onclick(...)
                end
            end)
        end
    end
end)

-- Cancel camera zoom when mouse is focused on FoodCrafting panel
AddClassPostConstruct("cameras/followcamera", function(inst)
    local old_can_control = inst.CanControl
    inst.CanControl = function(cam, ...)
        local player = GLOBAL.ThePlayer
        local fc = player and player.HUD and player.HUD.controls and player.HUD.controls.foodcrafting
        return old_can_control(cam, ...) and not (fc and fc:IsFocused())
    end
end)

-- Controller support
AddClassPostConstruct("screens/playerhud", function(inst)
    if TheInput:ControllerAttached() then
        local old_on_control = inst.OnControl
        inst.OnControl = function(self, control, down, ...)
            old_on_control(self, control, down, ...)
            if inst.controls and inst.controls.foodcrafting and inst.controls.foodcrafting:IsOpen() then
                inst.controls.foodcrafting:OnControl(control, down)
            end
        end
    end
end)

AddClassPostConstruct("widgets/inventorybar", function(inst)
    if TheInput:ControllerAttached() then
        local actions = {
            CursorUp = { GLOBAL.CONTROL_INVENTORY_UP, GLOBAL.CONTROL_MOVE_UP },
            CursorDown = { GLOBAL.CONTROL_INVENTORY_DOWN, GLOBAL.CONTROL_MOVE_DOWN },
            CursorLeft = { GLOBAL.CONTROL_INVENTORY_LEFT, GLOBAL.CONTROL_MOVE_LEFT },
            CursorRight = { GLOBAL.CONTROL_INVENTORY_RIGHT, GLOBAL.CONTROL_MOVE_RIGHT },
        }
        for action, controls in pairs(actions) do
            local old_cursor_action = inst[action]
            inst[action] = function(self, ...)
                local fc = inst.owner and inst.owner.HUD and inst.owner.HUD.controls and inst.owner.HUD.controls.foodcrafting
                local inv = GetModConfigData("invert_controller")
                if not (fc and fc:IsFocused())
                    or TheInput:IsControlPressed(controls[inv and 2 or 1])
                then
                    old_cursor_action(self, ...)
                else
                    fc:DoControl(controls[inv and 1 or 2])
                end
            end
        end
    end
end)

AddPrefabPostInit("world", function(wrld)
    wrld:ListenForEvent("playeractivated", function(_, player)
        if player == GLOBAL.ThePlayer then
            OnPlayerLoad(player)
        end
    end)
end)

AddSimPostInit(OnSimLoad)
AddGamePostInit(OnGameLoad)
AddClassPostConstruct("widgets/controls", ControlsPostInit)
