-- Safe wrapper for DST's global GetInventoryItemAtlas
return function(item)
    if GetInventoryItemAtlas ~= nil and type(item) == "string" then
        return GetInventoryItemAtlas(item, true) or GetInventoryItemAtlas(item)
    end
    return nil
end
