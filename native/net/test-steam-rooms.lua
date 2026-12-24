local dll, scriptDir, rules, option = ...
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
    room.persona = function() return "Steam Guest " .. id end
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
assert(rooms.start(host, "host", config, "party", "fam",nil,{name="Friends only",roomType="private"}))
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
assert(first.status:find("password", 1, true) and rooms.playerCount(host) == 1)
-- Wait until the lobby leave and rejoin are observed between attempts.
now = now + 1
step()
local count=option=="media2" and 2 or 4
for index = 2, count do
    local code = index == 2 and rooms.invitationCode(invitation) or host.code
    assert(rooms.start(occupants[index], "join", config, nil, "a01", code))
    pump(function() return occupants[index].seat == index end)
end
assert(rooms.playerCount(host) == count)
if option=="media" or option=="media2" then
    if count==2 then occupants={host,first} end
    return assert(loadfile("native/net/test-peer-portraits.lua"))()(rooms,occupants,step,rules)
end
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
for _, player in ipairs(host.view.players) do assert(player.name == "Steam Guest " .. player.id) end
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
    assert(not host.holds[id] and not view.players[id].departed and view.players[id].portrait == previous.players[id].portrait)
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
assert(not stranger.view and not stranger.seat and stranger.status:find("original Steam") and host.holds[actor])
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
assert(second.status:find("the room was closed", 1, true) and not second.view)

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

os.time = function() return now end
-- Simulated Steam plus the real listing publisher and list parser.
do
    local published
    local net={directoryPoll=function() end,randomToken=host.random}
    local dir=require("directory").new(net,"example.invalid")
    dir:switch()
    local function publish()
        dir:publish(host,now)
        return published
    end
    local private={roomType="private",name="Private"}
    assert(not rooms.start(host,"host",{transport="server"},"duel","fam",nil,{roomType="public"}))
    assert(not rooms.start(host,"host",{transport="relay"},"duel","fam",nil,private))
    assert(rooms.start(host,"host",config,"duel","fam",nil,private))
    pump(function() return host.code end)
    assert(not publish() and not host.public and not host.listing)
    rooms.leave(host)
    for _,hostGuest in ipairs({false,true}) do
        host,first=create(51),create(52)
        occupants={host,first}
        assert(rooms.start(host,"host",config,"duel","fam",nil,{roomType="casual",name="Duel room",hostGuest=hostGuest}))
        pump(function() return host.code end)
        assert(host.public and host.wantPublic and not host.quick)
        host.listing={ready=true,poll=function() end,close=function() end,
            publish=function(_,cmd) published=cmd;return true end}
        local publicCode=assert(publish():match("^PUT 1 (.+)$"))
        assert(publicCode~=host.code and lobbies[transport.parseCode(host.code)].capacity==2)
        local function listed(count,route)
            return ("a"):rep(24).."\t0\t1\n12345678\tduel\t"..count.."\tDuel room\t"..route
        end
        local item={op="LIST",pool="S"}
        dir:complete(item,200,listed(1,"S"),now)
        assert(dir.rows[1].mode=="duel" and dir.rows[1].count==1 and not dir.rows[1].playing)
        assert(dir:request("OPEN",dir.rows[1].id))
        dir:complete(dir.wanted,200,publicCode,now)
        assert(rooms.start(first,"join",config,nil,"a01",assert(dir.joinCode)))
        dir:cancel()
        pump(function()return host.duelReady and first.seat==2 end)
        assert(first.gameMode=="duel" and first.hostGuest==hostGuest and rooms.role(host)~=rooms.role(first))
        assert(publish()=="DROP" and not host.publicPass)
        host.duelCoins={guest=99,femme=47}
        assert(rooms.swapRole(first))
        pump(function() return host.duelReady and first.hostGuest~=hostGuest end)
        assert(host.hostGuest==first.hostGuest and host.duelCoins.guest==47 and host.duelCoins.femme==99)
        assert(rooms.beginMatch(host,rules,{}))
        pump(function()return first.view and first.view.phase=="souls" end)
        assert(not rooms.swapRole(first) and not rooms.swapRole(host))
        assert((host.view["local"].soulOptions~=nil)==(not hostGuest))
        assert(publish()=="PLAY 2")
        dir:complete(item,200,listed(2,"S!"),now)
        assert(dir.rows[1].playing and not dir:request("OPEN",dir.rows[1].id))
        rooms.leave(first);rooms.leave(host)
    end
    print("Steam duel: private isolation, directory join, host roles, full delisting and playing lock passed.")
end

-- Exercise the real DLL codec for both remote perspectives, including lost delta recovery.
for _, hostGuest in ipairs({false, true}) do
    host, first = create(1), create(2)
    occupants = {host, first}
    assert(rooms.start(host, "host", config, "duel", "fam", nil, {roomType="private", hostGuest=hostGuest}))
    pump(function() return host.code end)
    lobby = assert(transport.parseCode(host.code))
    assert(rooms.start(first, "join", config, nil, "a01", host.code))
    pump(function() return first.seat == 2 and host.duelReady end)
    assert(rooms.swapRole(first) and rooms.swapRole(host))
    assert(not host.duelReady and not rooms.beginMatch(host,rules,{}))
    pump(function() return host.duelReady and first.hostGuest~=hostGuest end)
    assert(rooms.swapRole(host))
    pump(function() return host.duelReady and first.hostGuest==hostGuest end)
    -- Carry a prior game's wallets so both roles can exercise paid actions from round one.
    host.duelCoins = {guest=850, femme=400}
    assert(rooms.beginMatch(host, rules, {}))
    pump(synced)
    local guest, fam = hostGuest and 1 or 2, hostGuest and 2 or 1
    assert(#occupants[guest].view["local"].soulOptions == 5 and not occupants[fam].view["local"].soulOptions)
    assert(first.view.coinBalances.guest == 850 and first.view.coinBalances.femme == 400)
    action(guest, "duel-souls", 7)
    assert(host.view.phase == "choose-menu")
    restart(2, crash(2))
    assert(#occupants[fam].view["local"].duelMenus == 2 and not occupants[guest].view["local"].duelMenus)
    local recovered, refreshed, changed, soulResume = false, {}, false, false
    assert(host.view.players[1].lives==1 and host.view.players[2].lives==1)
    for i = 1, 1800 do
        local v = host.view
        assert(first.view.coinBalances.guest == v.coinBalances.guest and first.view.coinBalances.femme == v.coinBalances.femme)
        if v.phase == "ended" then
            assert(recovered and first.view.summary.winner.id == v.winner)
            print("Steam duel hostGuest", hostGuest, "rounds", v.round, "synced winner", v.winner, "soul reconnect", soulResume)
            break
        elseif v.phase == "souls" then
            local options=occupants[guest].view["local"].soulOptions
            assert(v.active==guest and #options>=1 and #options<=3 and not occupants[fam].view["local"].soulOptions)
            if not soulResume then
                restart(2,crash(2))
                for i,o in ipairs(options) do assert(occupants[guest].view["local"].soulOptions[i].key==o.key) end
                soulResume=true
            end
            action(guest,"duel-souls",1)
            assert(#host.view.activeSouls==#v.activeSouls+1)
        elseif v.phase=="choose-menu" and not occupants[fam].view["local"].duelMenus then
            local cards=occupants[fam].view["local"].candidates
            assert(#cards==#occupants[guest].view["local"].cards and #occupants[guest].view["local"].candidates==0)
            local choice=0
            restart(2,crash(2))
            for i,c in ipairs(cards) do
                assert(c.id==occupants[guest].view["local"].cards[i].id and c.id==occupants[fam].view["local"].candidates[i].id)
                if c.target~="passive" then choice=i end
            end
            action(fam,"designate-card",choice)
            assert(occupants[fam].view["local"].duelMenus)
            print("Steam designation and reconnect",hostGuest,v.rules[1].key,#cards)
        elseif v.phase == "choose-menu" or v.phase == "choose-rule" then
            if not refreshed[v.phase] then
                local price = v.phase == "choose-rule" and 100 or 50
                for i=1,2 do
                    local before=occupants[fam].view.coins
                    assert(host.view.rerollCost==price)
                    action(fam, "refresh-options")
                    assert(occupants[fam].view.coins==before-price and host.view.phase==v.phase)
                end
                refreshed[v.phase]=true
            end
            local isRule=v.phase=="choose-rule"
            local function keys()
                local p=occupants[fam].view["local"]
                if isRule then
                    local a=p.duelRules
                    return {a[1].key,a[2].key,a[3].key}
                end
                local function signature(a) return a[1].key..":"..a[2].key..":"..a[3].key end
                return {signature(p.duelMenus[1]),signature(p.duelMenus[2])}
            end
            if isRule and not changed or not isRule and v.round==1 then
                for i=1,isRule and 1 or 2 do
                    local before=keys()
                    action(fam,v.phase,i)
                    local price,balance=host.view.rerollCost,occupants[guest].view.coins
                    local famBalance=occupants[fam].view.coins
                    action(guest,isRule and "change-rule" or "reroll")
                    assert(host.view.phase==v.phase and host.view.active==fam)
                    assert(occupants[guest].view.coins==balance-price and occupants[fam].view.coins==famBalance)
                    local after=keys()
                    assert(not occupants[guest].view["local"].duelRules and not occupants[guest].view["local"].duelMenus)
                    restart(2,crash(2))
                    local restored=keys()
                    for j,old in ipairs(before) do
                        assert(after[i]~=old and (j==i or after[j]==old) and restored[j]==after[j])
                    end
                end
                if isRule then changed=true end
            end
            local choice=1
            if isRule then
                for i,key in ipairs(keys()) do if key=="limit" or key=="ban" then choice=i;break end end
            end
            action(fam,v.phase,choice)
        elseif v.phase == "review-menu" or v.phase == "review-rule" then
            if v.phase == "review-menu" then assert(first.view.menuBreakdown.reward == v.menuReward) end
            action(guest, "lock-in")
            if v.phase == "review-menu" then
                for _, seat in ipairs({guest, fam}) do
                    local wallet = seat == guest and "guest" or "femme"
                    assert(occupants[seat].view.coins == math.min(999, v.coinBalances[wallet] + v.menuReward))
                end
            end
        elseif v.phase == "act" then
            local p = occupants[v.active].view["local"]
            if p.overflow then
                action(v.active, "discard-cards", (1 << p.discardNeed) - 1)
            else
                local mask, need = 0, p.need - p.selected
                for _, cup in ipairs(v.cups) do
                    if need > 0 and not cup.selectedBy and not cup.broken then
                        mask, need = mask | (1 << (cup.id - 1)), need - 1
                    end
                end
                if not recovered then first.wireView, first.resume = nil, nil end
                action(v.active, "confirm-cups", mask)
                if not recovered then
                    assert(first.resume, "missing RESUME after losing the delta base")
                    recovered = true
                end
            end
        elseif v.phase == "result" then
            if v.performanceVersion and not v.resultRevealed then
                for _, r in ipairs(occupants) do assert(rooms.play(r, "performance-ready", v.performanceVersion)) end
                pump(function() return host.view.resultRevealed and synced() end)
            else action(1, "continue") end
        else error(v.phase) end
    end
    assert(host.view.phase == "ended" and changed and refreshed["choose-rule"])
    rooms.leave(first)
    rooms.leave(host)
end
os.time = realTime
