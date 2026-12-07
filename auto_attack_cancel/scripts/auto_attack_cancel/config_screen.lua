-- In-game settings panel for Auto Attack Cancel (toggled with the configurable panel hotkey).
-- Option lists come straight from modinfo configuration_options so both UIs stay in sync.
-- Changes apply immediately; they are saved to the mod config file when the panel closes.

local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Image = require("widgets/image")
local Text = require("widgets/text")
local TEMPLATES = require("widgets/redux/templates")

local SCREEN_NAME = "AACConfigScreen"

-- Rows shown in the panel (names match modinfo configuration_options)
local ROWS = {
    { name = "trigger_key", zh = "走A 触发按键", en = "Auto Attack Hotkey" },
    { name = "cancel_delay_ms", zh = "防吞刀延迟", en = "Anti-Miss Delay" },
    { name = "cancel_dir", zh = "取消后摇方向", en = "Cancel Direction" },
    { name = "prevent_drift", zh = "原地防漂移", en = "Prevent Drift" },
    { name = "config_key", zh = "设置面板按键", en = "Settings Panel Key" },
}

local ROW_SPACING = 44
local ROW_HEIGHT = 40
local LABEL_WIDTH = 190
local SPINNER_WIDTH = 340
local FONT_SIZE = 22
local TOP_PADDING = 35
local STATUS_HEIGHT = 34
local BUTTON_AREA = 60 -- bottom crown buttons overlap the lower edge of the window
local WINDOW_SCALE = 0.7 -- TEMPLATES.CurlyWindow scales itself by 0.7 (and clamps height to 500)

local function FindOption(config_options, name)
    for _, opt in ipairs(config_options or {}) do
        if opt.name == name then
            return opt
        end
    end
    return nil
end

local ConfigScreen = Class(Screen, function(self, ctx)
    Screen._ctor(self, SCREEN_NAME)
    self.ctx = ctx
    self.dirty = false

    local is_zh = ctx.is_zh

    self.black = self:AddChild(Image("images/global.xml", "square.tex"))
    self.black:SetVRegPoint(ANCHOR_MIDDLE)
    self.black:SetHRegPoint(ANCHOR_MIDDLE)
    self.black:SetVAnchor(ANCHOR_MIDDLE)
    self.black:SetHAnchor(ANCHOR_MIDDLE)
    self.black:SetScaleMode(SCALEMODE_FILLSCREEN)
    self.black:SetTint(0, 0, 0, 0.5)

    self.root = self:AddChild(Widget("aac_config_root"))
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)

    local content_h = TOP_PADDING + #ROWS * ROW_SPACING + STATUS_HEIGHT + BUTTON_AREA
    local buttons = {
        { text = "", cb = function() self:OnBagButton() end },
        { text = is_zh and "关闭" or "Close", cb = function() self:Close() end },
    }
    self.bg = self.root:AddChild(TEMPLATES.CurlyWindow(
        (LABEL_WIDTH + SPINNER_WIDTH + 40) / WINDOW_SCALE,
        content_h / WINDOW_SCALE,
        is_zh and "自动走A 设置" or "Auto Attack Cancel Settings",
        buttons))

    self.rows = {}
    local y = content_h / 2 - TOP_PADDING - ROW_HEIGHT / 2
    for _, row in ipairs(ROWS) do
        local opt = FindOption(ctx.config_options, row.name)
        if opt ~= nil and opt.options ~= nil then
            local spinner_data = {}
            for _, o in ipairs(opt.options) do
                spinner_data[#spinner_data + 1] = { text = o.description, data = o.data }
            end
            local name = row.name
            local wdg = self.root:AddChild(TEMPLATES.LabelSpinner(is_zh and row.zh or row.en, spinner_data,
                LABEL_WIDTH, SPINNER_WIDTH, ROW_HEIGHT, 10, CHATFONT, FONT_SIZE))
            wdg:SetPosition(0, y)
            wdg.spinner:SetSelected(ctx.get(name))
            -- Attach after the initial SetSelected so it doesn't count as a change
            wdg.spinner:SetOnChangedFn(function(data)
                ctx.set(name, data)
                self.dirty = true
                self:RefreshStatus()
            end)
            self.rows[#self.rows + 1] = wdg
        end
        y = y - ROW_SPACING
    end

    self.status = self.root:AddChild(Text(CHATFONT, 20, ""))
    self.status:SetPosition(0, y + ROW_SPACING - ROW_HEIGHT / 2 - STATUS_HEIGHT / 2 - 4)
    self.status:SetRegionSize(LABEL_WIDTH + SPINNER_WIDTH, STATUS_HEIGHT)

    -- Gamepad focus chain: rows top-to-bottom, then the bottom buttons
    local actions = self.bg.actions
    for i, wdg in ipairs(self.rows) do
        if i > 1 then
            wdg:SetFocusChangeDir(MOVE_UP, self.rows[i - 1])
        end
        if i < #self.rows then
            wdg:SetFocusChangeDir(MOVE_DOWN, self.rows[i + 1])
        elseif actions ~= nil then
            wdg:SetFocusChangeDir(MOVE_DOWN, actions)
            actions:SetFocusChangeDir(MOVE_UP, wdg)
        end
    end
    self.default_focus = self.rows[1] or actions

    self:RefreshBagButton()
    self:RefreshStatus()
end)

ConfigScreen.SCREEN_NAME = SCREEN_NAME

function ConfigScreen:RefreshBagButton()
    local btn = self.bg.actions ~= nil and self.bg.actions.items[1] or nil
    if btn == nil then
        return
    end
    local is_zh = self.ctx.is_zh
    local mode = self.ctx.get_bag_mode()
    if mode == "remove" then
        btn:SetText(is_zh and "移除测试拳击桩" or "Remove Punching Bag")
    elseif mode == "toggle" then
        btn:SetText(is_zh and "生成/移除拳击桩" or "Toggle Punching Bag")
    else
        btn:SetText(is_zh and "生成测试拳击桩" or "Spawn Punching Bag")
    end
    if mode ~= nil then
        btn:Enable()
    else
        btn:Disable()
    end
end

function ConfigScreen:RefreshStatus()
    local is_zh = self.ctx.is_zh
    if self.ctx.get("trigger_key") == self.ctx.get("config_key") then
        self.status:SetColour(1, 0.45, 0.35, 1)
        self.status:SetString(is_zh and "触发键与面板键相同，走A 将无法使用"
            or "Hotkey equals panel key: auto attack disabled")
    elseif self.ctx.get_bag_mode() == nil then
        self.status:SetColour(0.78, 0.78, 0.74, 1)
        self.status:SetString(is_zh and "修改即时生效，关闭时保存；拳击桩仅限房主/管理员"
            or "Saved on close. Punching Bag: host/admin only")
    else
        self.status:SetColour(0.78, 0.78, 0.74, 1)
        self.status:SetString(is_zh and "修改即时生效，关闭面板时自动保存"
            or "Changes apply instantly and are saved on close")
    end
end

function ConfigScreen:OnBagButton()
    self.ctx.toggle_bag()
    self:RefreshBagButton()
end

function ConfigScreen:Close()
    if self.dirty then
        self.dirty = false
        self.ctx.save()
    end
    TheFrontEnd:PopScreen(self)
end

function ConfigScreen:OnControl(control, down)
    if ConfigScreen._base.OnControl(self, control, down) then
        return true
    end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        self:Close()
        return true
    end
    return false
end

return ConfigScreen
