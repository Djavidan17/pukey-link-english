local portraits = {}
local sets = {
    { "海鹿", "花枝", "叶冠", "闪电", "木角", "紫焰", false, "青晶", "云翼", "白羽", "赤甲", "棕辫", "长角" },
    { false, "紫卷角", "水绿", "橙发", "金卷角", "绯红", "深绿", "灰青", "鹿角", "鼠耳", "深蓝", "靛蓝" }
}

portraits.options = { { id = "fam", name = "原版梵·醺儿" } }
portraits.byId = { fam = portraits.options[1] }
for group, names in ipairs(sets) do
    for index, name in ipairs(names) do
        if name then
            local id = ("%s%02d"):format(group == 1 and "a" or "b", index)
            local option = { id = id, name = name }
            portraits.byId[id] = option
            portraits.options[#portraits.options + 1] = option
        end
    end
end

-- An existing PNG slot may gain animation without changing its network ID.
for _, profile in ipairs(require("character_animations").list) do
    local option = portraits.byId[profile.id]
    if option then option.name = profile.name
    else
        option = { id = profile.id, name = profile.name }
        portraits.byId[profile.id] = option
        portraits.options[#portraits.options + 1] = option
    end
end

local function portraitPath(profile, id)
    return profile .. "\\Portraits\\" .. id .. ".png"
end

local function isInstalled(profile, id)
    if not portraits.byId[id] then return false end
    if id == "fam" then return true end
    local file = io.open(portraitPath(profile, id), "rb")
    if not file then return false end
    file:close()
    return true
end

function portraits.available(profile)
    local installed = {}
    for _, option in ipairs(portraits.options) do
        if isInstalled(profile, option.id) then installed[#installed + 1] = option end
    end
    return installed
end

function portraits.readChoice(profile)
    local file = io.open(profile .. "\\Portrait.txt", "r")
    if not file then return "fam" end
    local id = file:read("*l")
    file:close()
    return isInstalled(profile, id) and id or "fam"
end

function portraits.writeChoice(profile, id)
    local file = io.open(profile .. "\\Portrait.txt", "w")
    if not file then return false end
    local ok = file:write(id, "\n")
    return file:close() and ok ~= nil
end

function portraits.load(cache, profile, id, context, valid)
    local existing = cache[id]
    if not portraits.byId[id] then return nil end

    local path = portraitPath(profile, id)
    local file = id ~= "fam" and io.open(path, "rb")
    if file then
        local data = file:read("*a")
        file:close()
        if existing and data == existing.data and valid(existing.texture) then return existing end
        if data and #data >= 45 and data:sub(1, 8) == "\137PNG\r\n\26\n" and data:sub(-8, -5) == "IEND" then
            local width, height = string.unpack(">I4I4", data, 17)
            if width > 0 and height > 0 then
                local ok, texture = pcall(function()
                    local library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
                    return library:ImportFileAsTexture2D(context, path)
                end)
                if ok and valid(texture) then
                    cache[id] = { data = data, texture = texture, aspect = width / height }
                    return cache[id]
                end
            end
        end
    end
    if id == "fam" and not existing then
        local stock = "/Game/Bacchus/Art/Character/Fam/Texture/T_FAM_STAND/T_FAM_STAND1_I_TYPEA.T_FAM_STAND1_I_TYPEA"
        local texture = StaticFindObject(stock)
        if not valid(texture) then LoadAsset(stock); texture = StaticFindObject(stock) end
        if valid(texture) then
            cache[id] = { texture = texture, aspect = 0.57, native = true }
            return cache[id]
        end
    end
    return existing and valid(existing.texture) and existing or nil
end

return portraits
