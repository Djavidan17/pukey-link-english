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
    function api.send(destination, payload, flush)
        local tag = payload:match("^%d+:([%u_]+) ")
        assert(flush == (tag == "ACT" or tag == "MATCH" or tag == "RULE_ERROR"), payload:sub(1, 36))
        if api.failMatchTarget == destination and (payload:find(":MATCH ", 1, true) or payload:find(":RESUME ", 1, true)) then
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
local function checkActions(room, expected)
    local actual = {}
    for key, enabled in pairs(rooms.lobbyActions(room)) do if enabled then actual[#actual + 1] = key end end
    table.sort(actual)
    assert(table.concat(actual, " ") == expected)
end
checkActions(host, "host join")
assert(not rooms.invite(host))
assert(rooms.start(host, "host", config, "party", "fam",nil,{name="仅限好友",roomType="private"}))
checkActions(host, "leave")
pump(function() return host.code end)
assert(host.roomType=="private" and not host.public and not host.wantPublic)
local directory=require("directory").new({directoryPoll=function() end},"example.invalid")
assert(not require("tavern").visibility(host,true))
directory:tick(host,false,now)
assert(not host.listing and not host.posted and not host.publicPass)
checkActions(host, "begin copyCode invite leave outfit")
local invitation
host.steamAPI.invite = function(message) invitation = message; return true end
assert(rooms.invite(host) and rooms.invitationCode(invitation) == host.code)
assert(not rooms.invitationCode(invitation .. " extra"))
assert(not rooms.invitationCode("+phantom_join 2-F00") and not rooms.invitationCode(host.code))
local lobby = assert(transport.parseCode(host.code))
host.steamAPI.expectedCode = host.code
assert(rooms.copyCode(host))

-- Unknown Steam users and packets for a different lobby cannot claim a seat.
clients[1][1] = { 999, lobby .. ":HELLO 20 " .. codeKey .. " fam -" }
clients[1][2] = { 2, (lobby + 1) .. ":HELLO 20 " .. codeKey .. " fam -" }
step()
assert(rooms.playerCount(host) == 1)

assert(rooms.start(first, "join", config, nil, "a01", lobby .. "-112233445566"))
pump(function() return first.mode == "idle" end)
assert(first.status:find("口令", 1, true) and rooms.playerCount(host) == 1)
-- Wait until the lobby leave and rejoin are observed between attempts.
now = now + 1
step()
for index = 2, 4 do
    local code = index == 2 and rooms.invitationCode(invitation) or host.code
    assert(rooms.start(occupants[index], "join", config, nil, "a01", code))
    pump(function() return occupants[index].seat == index end)
end
assert(rooms.playerCount(host) == 4)
checkActions(first, "leave outfit")
assert(not rooms.invite(first) and not rooms.invite(host))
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
local function crash(seat)
    local previous = occupants[seat].view
    rooms.leave(occupants[seat]) -- Process disappeared without sending LEAVE.
    pump(function() return host.holds[seat] and rooms.reconnectNotice(host) end)
    assert(lobbies[lobby].open and not host.view.players[seat].departed)
    assert(host.holds[seat].deadline == now + 180)
    return previous
end
local function restart(id, previous)
    local client = create(id)
    client.persona = function() return "New display name" end
    occupants[id] = client
    if id == 2 then first = client elseif id == 3 then second = client else third = client end
    assert(rooms.start(client, "join", config, nil, "fam", host.code))
    pump(function() return client.view and client.resume and synced() end)
    local view = client.view
    assert(client.seat == id and view.selfId == id and view.version == previous.version)
    assert(not host.holds[id] and not view.players[id].departed and view.players[id].portrait == "a01")
    assert(view.players[id].name == previous.players[id].name and view.players[id].lives == previous.players[id].lives)
    assert(view.players[id].intox == previous.players[id].intox and view.players[id].soulKey == previous.players[id].soulKey)
    assert(#view["local"].cards == #previous["local"].cards)
    for k, card in ipairs(view["local"].cards) do
        assert(card.uid == previous["local"].cards[k].uid and card.id == previous["local"].cards[k].id)
    end
    return client
end
if host.view.active == 1 then action(1, "confirm-cups", 1) end
local actor = host.view.active
local realClock, elapsed = os.clock, 200
os.clock = function() return elapsed end
assert(rooms.cupsReady(occupants[actor], host.view.shuffleId))
pump(function() return rooms.turnRemaining(occupants[actor]) == 80 end)
elapsed = elapsed + 11
local before = crash(actor)
elapsed = elapsed + 16
assert(rooms.reconnectNotice(host):find("180", 1, true))
local stranger = create(99)
occupants[5] = stranger
assert(rooms.start(stranger, "join", config, nil, "a01", host.code))
pump(function() return stranger.mode == "idle" end)
assert(not stranger.view and not stranger.seat and stranger.status:find("原 Steam") and host.holds[actor])
occupants[5] = nil
now = now + 1
step()
host.steamAPI.failMatchTarget = actor
local restored = restart(actor, before)
assert(rooms.turnRemaining(restored) == 53 and rooms.turnRemaining(host) == 53)
assert(not rooms.cupsReady(restored, restored.view.shuffleId))
assert(restored.view.active == actor and not lobbies[lobby].open and not rooms.reconnectNotice(host))
assert(not host.steamAPI.failMatchTarget and not host.retryMatchAt)
for k, cup in ipairs(before.cups) do assert(cup.selectedBy == restored.view.cups[k].selectedBy) end
while host.view.phase == "act" do
    for _, cup in ipairs(host.view.cups) do
        if not cup.selectedBy then action(host.view.active, "confirm-cups", 1 << (cup.id - 1)); break end
    end
end
assert(not rooms.turnRemaining(host))
os.clock = realClock
local result = assert(host.view.resultVersion)
local ready = assert(host.view.performanceVersion)
for _, room in ipairs(occupants) do assert(rooms.play(room, "performance-ready", ready)) end
pump(function() return host.view.resultRevealed and synced() end)
local settlement = crash(3)
for seat, room in ipairs(occupants) do
    if seat ~= 3 then assert(rooms.play(room, "result-ready", result)) end
end
step()
now = now + 45
step()
assert(host.view.phase == "result" and host.view.resultVersion == result)
assert(rooms.reconnectNotice(first) and rooms.reconnectNotice(third))
local late = restart(3, settlement)
assert(late.resume.performance == ready and late.view.resultRevealed)
assert(rooms.play(late, "result-ready", result))
pump(function() return host.view.round == 2 and synced() end)
rooms.returnToLobby(third)
pump(function() return third.mode == "idle" and rooms.playerCount(host) == 3 and synced() end)
assert(host.view.players[4].departed and not host.holds[4])
crash(2)
local lostSecond = crash(3)
assert(rooms.playerCount(host) == 1 and not host.view.winner)
now = now + 133
step()
restart(3, lostSecond)
assert(lobbies[lobby].open and host.holds[2])
now = host.holds[2].deadline - 1
step()
assert(not host.view.players[2].departed)
now = now + 1
step()
assert(host.view.players[2].departed and not next(host.holds) and not lobbies[lobby].open)
assert(not rooms.reconnectNotice(host))
rooms.leave(host)
pump(function() return second.mode == "idle" end)
assert(second.status:find("解散", 1, true) and not second.view)

-- Two-person fast game: reconnect exactly where a private inspection finished,
-- then lose the guest before its animation ACK. A fresh process must still
-- be able to finish settlement and start the next round.
assert(rooms.start(host, "host", config, "fast", "fam"))
pump(function() return host.code end)
lobby = assert(transport.parseCode(host.code))
first = create(2)
occupants = { host, first }
assert(rooms.start(first, "join", config, nil, "a01", host.code))
pump(function() return first.seat == 2 end)
local runtime = host.runtime
host.runtime = function(source)
    local fixed = source:gsub("nativeMatch = match;", [[
        match.phase = 'souls';
        match.dice.leader = 2;
        match.player(2).soulOptions = ['cursed3', 'blessed', 'drunkard'];
        match.chooseSoul(match.player(1), 0);
        match.chooseSoul(match.player(2), 1);
        match.order = [2, 1];
        match.chooseRules = () => [];
        match.beginRound();
        match.player(2).intox = 13;
        match.player(2).hand = [match.card('cool'), match.card('doping')];
        const previousRng = match.rng;
        match.rng = () => { match.rng = previousRng; return 0; };
        for (const cup of match.cups) { cup.abv = 1; cup.key = 'water'; }
        nativeMatch = match;
    ]], 1)
    return runtime(fixed)
end
assert(rooms.beginMatch(host, rules, { cap = 94 }))
host.runtime = runtime
pump(synced)
assert(first.view["local"].canSwap and not host.view["local"].canSwap)
assert(host.view.players[2].cap == 106 and host.view.activeSouls[1].key == "cursed3")
local timings = {}
host.timingLog = function(message) timings[#timings + 1] = message end
first.timingLog = host.timingLog
local initialUid = first.view["local"].cards[1].uid
action(2, "swap-card", initialUid)
assert(timings[1]:find("host swap%-card seat=2") and timings[2]:find("guest swap%-card") and not first.pendingTiming)
assert(first.view["local"].cards[1].uid ~= initialUid and first.view["local"].cards[1].id == "check")
assert(not first.view["local"].canSwap and not host.view.players[2].played and #host.view.trickQueue == 0)
local savedClock = os.clock
local simulated = 2
os.clock = function() return simulated end
assert(rooms.play(first, "play", first.view["local"].cards[1].uid, 1))
assert(first.pendingTiming)
simulated = 2.125
rooms.step(host)
simulated = 2.375
pump(function() return synced() and first.view.cups[1].visible end)
os.clock = savedClock
assert(not first.pendingTiming and timings[3]:find("process=0ms") and timings[4]:find("nextView=375ms"))
assert(not host.view.cups[1].visible and not host.view.trickQueue[1].cups)
local inspected = crash(2)
now = now + 179
restart(2, inspected)
assert(not first.view["local"].canSwap and first.view.players[2].cap == 106)
assert(first.resume.lastTrick == 1 and first.view.cups[1].visible.name == inspected.cups[1].visible.name)
assert(first.view.players[2].lives == 1 and not host.view.cups[1].visible)
action(2, "play", first.view["local"].cards[1].uid)
action(2, "confirm-cups", 1)
action(1, "confirm-cups", 2)
local unfinished = crash(2)
assert(rooms.play(host, "performance-ready", unfinished.performanceVersion))
assert(not host.view.resultRevealed)
restart(2, unfinished)
assert(first.resume.lastTrick == 2 and first.resume.performance == unfinished.performanceVersion)
local liver = first.view["local"].cards[2]
assert(liver.id == "liver" and liver.level == 1 and liver.turns == 2)
assert(rooms.play(first, "performance-ready", first.resume.performance))
pump(function() return host.view.resultRevealed and synced() end)
assert(rooms.play(host, "result-ready", host.view.resultVersion))
assert(rooms.play(first, "result-ready", first.view.resultVersion))
pump(function() return host.view.round == 2 and synced() end)
assert(first.view["local"].cards[2].uid == liver.uid)
rooms.leave(host)
pump(function() return first.mode == "idle" end)
os.time = realTime

assert(rooms.start(host, "host", config, "party"))
rooms.leave(host)
local cancel = nextLobby
pump(function() return not lobbies[cancel] end)
print("Steam: idle, same-account rejoin, stranger rejected, resume retry, result wait, multiple outages, timeout, leave and disband.")

-- The READY frame carries the flag even for list/code joins; no title matching.
host,first,second,third=create(11),create(12),create(13),create(14)
occupants={host,first,second,third}
assert(rooms.start(host,"host",config,"party","fam",nil,{roomType="casual",quick=true}))
pump(function()return host.code end)
for i=2,4 do
    assert(rooms.start(occupants[i],"join",config,nil,"fam",host.code))
    pump(function()return occupants[i].quick and occupants[i].quick.count==i end)
    if i==2 then
        assert(rooms.voteQuick(first))
        pump(function()return host.quick.votes==1 and first.quick.voted end)
        assert(not rooms.beginMatch(host,rules))
    end
end
assert(rooms.quickReady(host) and rooms.beginMatch(host,rules))
pump(function()return first.view and second.view and third.view end)
for _,r in ipairs(occupants) do assert(r.quick and #r.view.players==4);rooms.leave(r) end
print("Steam stand-ins: Quick roster, votes and four-seat start passed.")
