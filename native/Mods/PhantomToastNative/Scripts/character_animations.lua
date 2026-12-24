-- Only installed definitions belong here. Steam peer media stays on the room object.
local characters = { list = {}, byId = {} }
local slots = { "idle", "cheer", "drink", "strong", "drunk", "overkill", "eliminated" }
characters.slots = slots
local allowed = {}
for _, key in ipairs(slots) do allowed[key] = true end

function characters.register(id, name, paths)
    assert(type(id) == "string" and id:match("^[a-z][a-z0-9]*$") and #id <= 24 and id ~= "fam",
        "Invalid character ID")
    assert(not characters.byId[id] and type(name) == "string" and name ~= "", "Duplicate ID or missing name")
    assert(type(paths) == "table", "Expected seven animation sources")
    for key in pairs(paths) do assert(allowed[key], "Unknown animation slot: " .. tostring(key)) end
    local profile = { id = id, name = name, clips = {} }
    for _, key in ipairs(slots) do
        local path = paths[key]
        assert(type(path) == "string" and (path:match("^/Game/[%w_/-]+$") or path:match("^[%w_-]+%.mp4$")),
            "Missing or invalid animation: " .. key)
        profile.clips[key] = path
    end
    characters.list[#characters.list + 1] = profile
    characters.byId[id] = profile
    return profile
end

function characters.registerFiles(id, name)
    local paths = {}
    for _, key in ipairs(slots) do paths[key] = key .. ".mp4" end
    return characters.register(id, name, paths)
end

function characters.open(player, profile, key, readSource)
    local path = assert(profile.clips[key])
    if path:sub(1, 1) == "/" then return player:OpenSource(readSource(path)) end
    local root = assert(os.getenv("PHANTOM_NATIVE_PROFILE"), "Missing character directory")
    local file = root .. "\\Portraits\\" .. profile.id .. "\\" .. path
    local handle = assert(io.open(file, "rb"))
    handle:close()
    return player:OpenFile(file)
end

-- Example: Portraits\guest01.png and Portraits\guest01\{idle,cheer,...}.mp4
-- characters.registerFiles("guest01", "New Guest")
return characters
