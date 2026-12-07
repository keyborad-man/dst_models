local SanitizeAssets = require "utils/sanitizeassets"
local Locale = require "craftpot_locale"

global("FOODTAGDEFINITIONS")

-- Resolve ingredient tag icon and localized display name.
return function(foodTag)
    local tagData = (FOODTAGDEFINITIONS and FOODTAGDEFINITIONS[foodTag]) or {}

    local item_tex = tagData.tex or (tostring(foodTag) .. ".tex")
    local atlas = tagData.atlas or "images/food_tags.xml"
    local base_name = (STRINGS and STRINGS.NAMES and STRINGS.NAMES[string.upper(foodTag)]) or tagData.name or foodTag
    local localized_name = Locale.GetTagName(foodTag, base_name)

    return SanitizeAssets(item_tex, atlas, localized_name)
end
