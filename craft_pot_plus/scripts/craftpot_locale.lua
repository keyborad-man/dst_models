local Locale = {}

function Locale.IsChinese()
    if LOC ~= nil and LOC.GetLocaleCode ~= nil then
        local code = LOC.GetLocaleCode()
        if code == "zh" or code == "zhr" or code == "zht" then
            return true
        end
    end
    if LanguageTranslator ~= nil and LanguageTranslator.defaultlang ~= nil then
        local lang = string.lower(tostring(LanguageTranslator.defaultlang))
        if string.find(lang, "zh", 1, true) ~= nil or string.find(lang, "chs", 1, true) ~= nil or string.find(lang, "cht", 1, true) ~= nil then
            return true
        end
    end
    if STRINGS ~= nil and STRINGS.UI ~= nil and STRINGS.UI.COOKBOOK ~= nil and STRINGS.UI.COOKBOOK.TAB_TITLE_COOKBOOK ~= nil then
        -- Fallback check for Chinese translation mods that override STRINGS directly
        if string.byte(STRINGS.UI.COOKBOOK.TAB_TITLE_COOKBOOK, 1) and string.byte(STRINGS.UI.COOKBOOK.TAB_TITLE_COOKBOOK, 1) > 127 then
            return true
        end
    end
    return false
end

local ZH_STRINGS = {
    LIMIT = "限制",
    SPECIAL_RECIPE = "特殊/动态配方",
    SPECIAL_RECIPE_DESC = "放满食材后精准预测",
    CHANCE_PREFIX = "概率: ",
    TAG_NAMES = {
        meat = "肉类",
        veggie = "蔬菜",
        fish = "鱼类",
        sweetener = "甜味剂",
        monster = "怪物食物",
        fruit = "水果",
        egg = "蛋类",
        inedible = "不可食用",
        frozen = "冰",
        magic = "魔法",
        decoration = "装饰",
        seed = "种子",
        dairy = "乳制品",
        fat = "油脂",
        precook = "熟食",
        dried = "风干",
        mushrooms = "蘑菇",
        cactus = "仙人掌",
        nut = "坚果",
        root = "根茎",
        seafood = "海鲜",
        shellfish = "贝类",
        spices = "香料",
        flora = "花卉",
        fungus = "菌类",
        poultry = "禽类",
        squash = "瓜类",
        starch = "淀粉",
        tuber = "块茎",
        alkaline = "碱性",
        citrus = "柑橘",
        leek = "葱蒜",
        pungent = "辛辣",
        grapes = "葡萄",
        wings = "翅膀",
    },
}

local EN_STRINGS = {
    LIMIT = "Limit",
    SPECIAL_RECIPE = "Special / Dynamic Recipe",
    SPECIAL_RECIPE_DESC = "Predicted when pot is full",
    CHANCE_PREFIX = "Chance: ",
    TAG_NAMES = {},
}

function Locale.Get(key)
    local tbl = Locale.IsChinese() and ZH_STRINGS or EN_STRINGS
    return tbl[key] or EN_STRINGS[key] or key
end

function Locale.GetTagName(tag, fallback)
    if Locale.IsChinese() then
        local zh = ZH_STRINGS.TAG_NAMES[tag]
        if zh ~= nil then
            return zh
        end
    end
    return fallback or tag
end

function Locale.FormatChance(chance)
    if type(chance) ~= "number" then
        return ""
    end
    local pct = chance * 100
    if pct >= 99.95 then
        return "100%"
    elseif pct < 1 then
        return string.format("%.1f%%", pct)
    else
        return string.format("%.0f%%", pct)
    end
end

return Locale
