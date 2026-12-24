local fam = { id = "fam", name = "Femme" }
local portraits = { options = {fam}, byId = {fam=fam} }
-- Accept the exact old wire IDs, but don't offer retired portraits in the picker.
for id in ("a01 a02 a03 a04 a05 a06 a08 a09 a10 a11 a12 a13 b02 b03 b04 b05 b06 b07 b08 b09 b10 b11 b12"):gmatch("%S+") do
    portraits.byId[id] = { id=id }
end

-- An existing PNG slot may gain animation without changing its network ID.
function portraits.register(profile)
    local option = portraits.byId[profile.id] or { id=profile.id }
    if profile.imported and not option.imported then portraits.options[#portraits.options + 1] = option end
    option.name, option.imported = profile.name, profile.imported
    portraits.byId[profile.id] = option
end
for _, profile in ipairs(require("character_animations").list) do portraits.register(profile) end

local function portraitPath(profile, id)
    if portraits.byId[id].imported then
        local item = require("character_animations").byId[id].clips.idle[1]
        return require("character_library").path(profile,item)
    end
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

function portraits.available(profile,casual)
    local installed = {}
    for _, option in ipairs(portraits.options) do
        if (casual or not option.imported) and isInstalled(profile, option.id) then installed[#installed + 1] = option end
    end
    return installed
end

function portraits.readChoice(profile)
    local file = io.open(profile .. "\\Portrait.txt", "r")
    if not file then return "fam" end
    local id = file:read("*l")
    file:close()
    return portraits.byId[id] and portraits.byId[id].imported and isInstalled(profile, id) and id or "fam"
end

function portraits.writeChoice(profile, id)
    local file = io.open(profile .. "\\Portrait.txt", "w")
    if not file then return false end
    local ok = file:write(id, "\n")
    return file:close() and ok ~= nil
end

local function image(cache,id,path,context,valid,immutable)
    local existing = cache[id]
    if immutable and existing and valid(existing.texture) then return existing end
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
                    cache[id] = { data = not immutable and data or nil, texture = texture, aspect = width / height }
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

function portraits.load(cache, profile, id, context, valid)
    if not portraits.byId[id] then return end
    local imported=portraits.byId[id].imported
    local face=image(cache,id,portraitPath(profile,id),context,valid,imported)
    if not face and id ~= "fam" then return portraits.load(cache,profile,"fam",context,valid) end
    if face and imported then
        local item=require("character_animations").byId[id].clips.idle[1]
        face.bounds=require("character_library").bounds(item.fit)
    end
    return face
end
function portraits.preview(cache,root,item,context,valid)
    local lib=require("character_library")
    local face=image(cache,item.hash,lib.path(root,item),context,valid,true)
    if face then face.bounds=lib.bounds(item.fit) end
    return face
end

return portraits
