local dll, scriptDir, rules = ...
package.path = scriptDir .. "/?.lua;" .. package.path
local rooms = require("rooms")
local transport = require("steam_rooms")
local codeKey = "AABBCCDDEEFF001122334455"
local config = { transport = "steam", key = codeKey }

local now, nextLobby = 100, 109775241234567000
local lobbies, clients = {}, {}

local function steam(user)
    local inbox, api = {}, {}
    clients[user] = inbox
    function api.host(cap)
        nextLobby = nextLobby + 1
        lobbies[nextLobby] = { owner = user, players = { user }, open = true, capacity = cap }
        return { lobby = nextLobby }
    end
    function api.join(id)
        local lobby = lobbies[id]
        if not lobby or not lobby.open or #lobby.players >= lobby.capacity then return { failure = 4 } end
        lobby.players[#lobby.players + 1] = user
        return { lobby = id }
    end
    function api.pollLobby(call) return call.lobby or false, call.failure end
    function api.leave(id)
        local lobby = lobbies[id]
        if not lobby then return end
        for index, member in ipairs(lobby.players) do
            if member == user then table.remove(lobby.players, index); break end
        end
        if lobby.owner == user then lobby.owner = lobby.players[1] end
        if #lobby.players == 0 then lobbies[id] = nil end
    end
    function api.members(id)
        if api.membersUnavailable then return end
        local lobby = lobbies[id]
        if lobby then return lobby.owner, lobby.players end
    end
    function api.joinable(id, open) lobbies[id].open = open; return true end
    function api.copyCode(code) return code == api.expectedCode end
    function api.accept() end
    function api.close() end
    function api.send(destination, payload)
        if api.failMatchTarget == destination and payload:find(":MATCH ", 1, true) then
            api.failMatchTarget = nil
            return false
        end
        local target = clients[destination]
        target[#target + 1] = { user, payload }
        return true
    end
    function api.receive()
        local message = table.remove(inbox, 1)
        if message then return table.unpack(message) end
    end
    return api
end

local function create(id)
    local room = assert(rooms.create(dll))
    room.steamAPI = steam(id)
    room.steamSocket = transport.create(room.steamAPI, function() return now end)
    room.persona = function() return "Steam 酒客 " .. id end
    return room
end

local host, first, second, third = create(1), create(2), create(3), create(4)
local occupants = { host, first, second, third }
local function step()
    for _, room in ipairs(occupants) do rooms.step(room) end
end
local function pump(check)
    for _ = 1, 60 do
        for _ = 1, 4 do step(); if check() then return end end
        now = now + 1
    end
    error("Did not reach expected state")
end

assert(not transport.parseCode("9223372036854775808-AABBCCDDEEFF"))
assert(not transport.parseCode("1-not-hex"))
assert(rooms.start(host, "host", config, "party", "fam"))
pump(function() return host.code end)
local lobby = assert(transport.parseCode(host.code))
host.steamAPI.expectedCode = host.code
assert(rooms.copyCode(host))

-- Unknown Steam users and packets for a different lobby cannot claim a seat.
clients[1][1] = { 999, lobby .. ":HELLO 17 " .. codeKey .. " fam -" }
clients[1][2] = { 2, (lobby + 1) .. ":HELLO 17 " .. codeKey .. " fam -" }
step()
assert(rooms.playerCount(host) == 1)

assert(rooms.start(first, "join", config, nil, "a01", lobby .. "-112233445566"))
pump(function() return first.mode == "idle" end)
assert(first.status:find("口令", 1, true) and rooms.playerCount(host) == 1)
-- Wait until the lobby leave and rejoin are observed between attempts.
now = now + 1
step()
for index = 2, 4 do
    assert(rooms.start(occupants[index], "join", config, nil, "a01", host.code))
    pump(function() return occupants[index].seat == index end)
end
assert(rooms.playerCount(host) == 4)
now = now + 3 * 60 * 60
step()
assert(rooms.playerCount(host) == 4 and first.code == nil and first.seat == 2)
host.steamAPI.membersUnavailable, first.steamAPI.membersUnavailable = true, true
now = now + 1
step()
now = now + 45
step()
assert(host.code and first.seat == 2 and rooms.playerCount(host) == 4)
host.steamAPI.membersUnavailable, first.steamAPI.membersUnavailable = false, false
now = now + 1
step()
local realTime = os.time
os.time = function() return now end
host.steamAPI.failMatchTarget = 2
assert(rooms.beginMatch(host, rules, { cap = 94 }))
assert(rooms.playerCount(host) == 4 and host.retryMatchAt == now + 1)
assert(not lobbies[lobby].open)

local function synced()
    for _, room in ipairs(occupants) do
        if room.mode ~= "idle" and (not room.view or room.view.version ~= host.view.version) then return false end
    end
    return true
end
local function clientAt(seat)
    return occupants[seat]
end
local function action(seat, kind, value)
    local before = host.view.version
    local room = clientAt(seat)
    assert(rooms.play(room, kind, value))
    pump(function() return room.matchError or (host.view.version > before and synced()) end)
    assert(not room.matchError, room.matchError)
end
pump(synced)
assert(not host.retryMatchAt and first.view and first.seat == 2)
for _, player in ipairs(host.view.players) do assert(player.name == "Steam 酒客 " .. player.id) end
for _, room in ipairs(occupants) do assert(not room.view["local"].soulOptions) end
for iteration = 1, 100 do
    if host.view.phase ~= "dice" then break end
    for _, seat in ipairs(host.view.dice.candidates) do
        if not host.view.dice.results[tostring(seat)] then action(seat, "roll"); break end
    end
end
assert(host.view.phase == "souls")
local souls = {}
for seat, room in ipairs(occupants) do
    local options = assert(room.view["local"].soulOptions)
    assert(#options == 3)
    if seat ~= 1 then souls[options[1].key] = true end
end
for seat, room in ipairs(occupants) do assert(rooms.play(room, "choose-soul", seat == 1 and 0 or 1)) end
pump(function() return host.view.phase == "direction" and synced() end)
for _, room in ipairs(occupants) do
    assert(not room.view["local"].soulOptions and not room.view.players[1].soulKey)
    local seen = {}
    for _, soul in ipairs(room.view.activeSouls) do
        assert(souls[soul.key] and not seen[soul.key])
        seen[soul.key] = true
    end
    for key in pairs(souls) do assert(seen[key]) end
end
action(host.view.active, "direction", 1)
while host.view.phase == "act" do
    for _, cup in ipairs(host.view.cups) do
        if not cup.selectedBy then action(host.view.active, "confirm-cups", 1 << (cup.id - 1)); break end
    end
end
local result = assert(host.view.resultVersion)
local ready = assert(host.view.performanceVersion)
for _, room in ipairs(occupants) do assert(rooms.play(room, "performance-ready", ready)) end
pump(function() return host.view.resultRevealed and synced() end)
for _, room in ipairs(occupants) do assert(rooms.play(room, "result-ready", result)) end
pump(function() return host.view.round == 2 and synced() end)
rooms.leave(third)
pump(function() return rooms.playerCount(host) == 3 and synced() end)
assert(host.view.players[4].departed)
rooms.leave(host)
pump(function() return first.mode == "idle" and second.mode == "idle" end)
assert(first.status:find("解散", 1, true) and not first.view)
os.time = realTime

assert(rooms.start(host, "host", config, "party"))
rooms.leave(host)
local cancel = nextLobby
pump(function() return not lobbies[cancel] end)
print("Steam room transport: room codes, prolonged idle, membership recovery, four-seat result, guest departure, and host disband.")
