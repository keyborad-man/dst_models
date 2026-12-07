-- Clean up and validate atlas/tex to prevent assertion failure
return function(item_tex, atlas, localized_name)
    if type(atlas) == "string" and atlas ~= "" and type(item_tex) == "string" and item_tex ~= "" then
        local resolved = resolvefilepath(atlas)
        if resolved and TheSim ~= nil and TheSim:AtlasContains(resolved, item_tex) then
            return item_tex, resolved, localized_name
        end
    end
    return nil, nil, localized_name
end
