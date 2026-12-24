local dll, protocol, rules, relayPort, route = ...
package.path = (protocol:match("^(.*[/\\])") or "./") .. "?.lua;" .. package.path
local rooms = assert(loadfile(protocol))()
local secret = "B0AB1234CCDD2233"
local specialNames = { '吧台 "甲" \\ 🍷', "酒客,二", "杯手:三", "Fourth Seat" }

local function roster(size)
    local names = {}
    for id = 1, size do names[id] = ('{"id":%d,"portrait":"fam"}'):format(id) end
    return "[" .. table.concat(names, ",") .. "]"
end

local function playThrough(mode, size,hostGuest)
    local host = assert(rooms.create(dll))
    local clients = { host }
    local function relayClient(room)
        local open=assert(room.relayOpen)
        room.relayOpen=function(address)
            assert(address=="127.0.0.1")
            return open(address,tonumber(relayPort))
        end
        room.steamFactory=function()
            assert(route~="server","server room must never use Steam")
            return {host=function() return false end,pollLobby=function() end,receive=function() end}
        end
    end
    if size == 4 then host.persona = function() return specialNames[1] end end
    local config = { address = "127.0.0.1", bind = "127.0.0.1", port = 0, key = secret }
    if mode=="duel" then config.transport="lan" end
    if relayPort then
        config.transport,config.directory=route or "steam","127.0.0.1"
        relayClient(host)
    end
    assert(rooms.start(host, "host", config, mode, "b01",nil,hostGuest and {roomType="private",hostGuest=true,name="Duel test"} or nil))
    if relayPort then
        local deadline=os.clock()+5
        repeat rooms.step(host); assert(host.mode~="idle" and os.clock()<deadline,host.status) until host.seat
        assert(host.relayCode and not host.code and config.transport==(route or "steam"))
    else config = { address = config.address, bind = config.bind, port = host.port, key = secret } end
    assert(rooms.role(host) == (mode == "duel" and not hostGuest and "fam" or "patron"))
    for index = 2, size do
        local guest = assert(rooms.create(dll))
        if size == 4 then guest.persona = function() return specialNames[index] end end
        if relayPort then relayClient(guest) end
        assert(rooms.start(guest, "join", config, nil, "a08", host.relayCode))
        clients[#clients + 1] = guest
    end

    local function pump(predicate)
        local deadline=os.clock()+5
        for _ = 1, relayPort and 2000000 or 35000 do
            for _, client in ipairs(clients) do rooms.step(client) end
            if predicate() then return end
            if relayPort then
                for _,client in ipairs(clients) do assert(client.mode~="idle",client.status) end
                if os.clock()>deadline then break end
            end
        end
        for _,c in ipairs(clients) do print(c.mode,c.status,c.matchError,c.view and c.view.version) end
        error("Connection did not reach the expected state for " .. mode)
    end

    pump(function() return rooms.playerCount(host) == size and clients[size].gameMode == mode end)
    if rooms.role(clients[size]) == "fam" then
        assert(not rooms.setPortrait(clients[size], "b12"))
    else
        assert(rooms.setPortrait(clients[size], "b12"))
        pump(function() return host.portraits[clients[size].seat] == "b12" end)
    end
    assert(not rooms.setPortrait(clients[size], "b99"))
    assert(not rooms.setPortrait(clients[size], "a07"))
    assert(not rooms.setPortrait(clients[size], "b01"))
    if mode == "duel" then
        local rejected = assert(rooms.create(dll))
        assert(rooms.start(rejected, "join", config))
        clients[#clients + 1] = rejected
        pump(function() return rejected.mode == "idle" end)
        assert(rooms.playerCount(host) == size)
        clients[#clients] = nil
    end
    local blind=mode=="drunk" or mode=="drunkfast"
    assert(rooms.beginMatch(host, rules, {}))

    local function synced()
        for _, client in ipairs(clients) do
            if not client.view or client.view.version ~= host.view.version then return false end
        end
        return true
    end
    local function clientAt(seat)
        for _, client in ipairs(clients) do
            if client.seat == seat then return client end
        end
        error("No client for seat " .. tostring(seat))
    end
    local function act(client, kind, subject)
        local previous = host.view.version
        if relayPort then local untilTime=os.clock()+(route=="steam" and .20 or .115);repeat until os.clock()>untilTime end
        assert(rooms.play(client, kind, subject))
        pump(function() return (host.view.version > previous and synced()) or client.matchError ~= nil end)
        assert(not client.matchError, client.matchError)
    end

    pump(synced)
    if route=="server" then for _,c in ipairs(clients) do assert(c.authority and not c.match and c.view.selfId==c.seat and #c.playerId==32 and c.playerId:sub(1,8)==host.relayCode:sub(5,12)) end end
    for _, client in ipairs(clients) do
        assert(client.view.settings.speed == ((mode == "fast" or mode=="drunkfast") and "fast" or "normal"))
        for _, player in ipairs(client.view.players) do
            if mode == "fast" or mode=="drunkfast" then assert(player.lives == 1) end
            if mode=="duel" then assert(player.portrait==(player.role=="femme" and "fam" or "lust"))
            else assert(player.portrait == host.portraits[player.id], "Portrait roster out of sync") end
            if size == 4 then
                assert(player.name == clientAt(player.id).persona(), "Steam persona out of sync")
            end
        end
    end
    assert(not rooms.setPortrait(host, "a05"))
    if mode == "duel" then
        local guest=hostGuest and host or clients[2]
        local fam=hostGuest and clients[2] or host
        assert(rooms.role(guest)=="patron" and rooms.role(fam)=="fam")
        assert(guest.view.coins==0 and fam.view.coins==0)
        assert(host.view.phase=="souls" and not fam.view["local"].soulOptions and #guest.view["local"].soulOptions==5)
        assert(host.view.players[2].cap==168)
        act(guest,"duel-souls",7)
        assert(#host.view.activeSouls==3 and host.view.phase=="choose-menu")
        assert(#fam.view["local"].duelMenus==2 and not guest.view["local"].duelMenus)
        act(fam,"choose-menu",1)
        assert(host.view.phase=="review-menu")
        local bonus=assert(guest.view.menuBreakdown)
        assert(math.type(bonus.sameCount)=="integer" and bonus.sameCount>=1 and bonus.sameCount<=3)
        assert(bonus.reward==guest.view.menuReward)
        assert(host.match:decode('{"menuBreakdown":{"base":11,"special":5,"sameCount":2,"reward":24}}'))
        assert(guest.view.rerollCost==50)
        act(guest,"lock-in")
        assert(host.view.active == guest.seat and host.view.hostId == 1 and host.view.phase == "act")
        assert(#host.view.cups == 3 and #host.view.offer == 3)
        for _, drink in ipairs(host.view.offer) do assert(drink.id == nil and drink.name and drink.abv) end
        for _, cup in ipairs(host.view.cups) do assert(not cup.visible) end
        assert(host.view.players[2].id == fam.seat and host.view.players[2].role == "femme")
        assert(#fam.view["local"].cards == 0 and #guest.view["local"].cards >= 2)
        assert(not rooms.play(host, "select", 1))
        assert(not rooms.play(host, "lock-in"))
    end

    local combos,previousCombo=0,nil
    for roundStep = 1, 1800 do
        local view = host.view
        if mode=="duel" and view.phase=="act" then
            assert(view.order[1]==(hostGuest and 1 or 2))
            if view.players[1].selected==0 then assert(view.active==view.order[1]) end
            assert(view.coinBalances and clients[2].view.coinBalances)
            assert(view.coinBalances.guest==clients[2].view.coinBalances.guest and
                view.coinBalances.femme==clients[2].view.coinBalances.femme)
            assert(view.coins>=0 and view.coins<=999 and clients[2].view.coins>=0 and clients[2].view.coins<=999)
        end
        if blind then
            for _,c in ipairs(clients) do
                local v=c.view
                assert(v.settings.mode=="drunk" and v.direction==1 and not v.dice)
                assert(v.phase=="act" or v.phase=="result" or v.phase=="ended")
                assert((#v.offer==#v.cups or v.phase=="ended") and #v.rules==0 and #v.activeSouls==0 and #v["local"].cards==0)
                assert(not v["local"].soulOptions and not v["local"].canSwap)
                for _,cup in ipairs(v.cups) do assert(not cup.visible) end
            end
        elseif view.phase=="act" and mode~="duel" then
            if view.kind=="penalty" then assert(#view.rules==0)
            elseif #view.rules==2 then
                assert(size>2 and view.round>=6 and view.rules[1].key~=view.rules[2].key)
                if previousCombo~=view.round then combos=combos+1; previousCombo=view.round end
                for _,p in ipairs(clients) do
                    assert(#p.view.rules==2 and p.view.rules[1].key==view.rules[1].key and p.view.rules[2].key==view.rules[2].key)
                end
            else assert(#view.rules==1) end
        end
        if view.phase == "ended" then
            print(mode, size, "double Fam rounds",combos)
            assert(view.round > 0 and view.winner)
            assert(view.summary.winner.id == view.winner and view.summary.leaders.drinks.count > 0)
            assert(view.summary.leaders.ruleTarget.count >= 0)
            for _, client in ipairs(clients) do
                if mode=="duel" then
                    local role
                    for _,p in ipairs(client.view.players) do
                        if p.id==client.view.winner then role=p.role end
                    end
                    assert(role=="guest" or role=="femme")
                    assert(role==view.players[1].role and view.players[1].id==view.winner or
                        role==view.players[2].role and view.players[2].id==view.winner)
                end
                local summary = assert(client.view.summary)
                assert(summary.winner.id == view.winner and summary.winner.name == view.summary.winner.name)
                for stat, leaders in pairs(view.summary.leaders) do
                    local synced = summary.leaders[stat]
                    assert(synced.count == leaders.count and #synced.players == #leaders.players)
                    for index, player in ipairs(leaders.players) do
                        assert(synced.players[index].id == player.id and synced.players[index].name == player.name)
                    end
                end
            end
            print(("%s %d seats: %d synced actions, %d rounds, seat %d won"):format(
                mode, size, roundStep - 1, view.round, view.winner))
            rooms.returnToLobby(host)
            pump(function()
                for _, client in ipairs(clients) do if client.view then return false end end
                return true
            end)
            assert(rooms.playerCount(host) == size)
            for _, client in ipairs(clients) do rooms.leave(client) end
            return
        elseif view.phase=="choose-menu" and not clientAt(view.active).view["local"].duelMenus then
            local fam=clientAt(view.active)
            local choice=0
            for i,c in ipairs(fam.view["local"].candidates) do if c.target~="passive" then choice=i;break end end
            act(fam,"designate-card",choice)
        elseif view.phase=="choose-rule" or view.phase=="choose-menu" then
            act(clientAt(view.active),view.phase,1)
        elseif view.phase=="review-menu" or view.phase=="review-rule" then
            act(clientAt(view.active),"lock-in")
        elseif view.phase == "dice" then
            for _, seat in ipairs(view.dice.candidates) do
                if view.dice.results[tostring(seat)] == nil then
                    local client = clientAt(seat)
                    assert(not client.view["local"].soulOptions)
                    act(client, "roll")
                    local rolled = host.view.lastRolls[tostring(seat)]
                    assert(rolled.point >= 1 and rolled.point <= 6 and rolled.revision == host.view.version)
                    break
                end
            end
        elseif view.phase == "souls" and mode=="duel" then
            local client=clientAt(view.active)
            assert(#client.view["local"].soulOptions<=3)
            act(client,"duel-souls",1)
        elseif view.phase == "souls" then
            for seat = 1, size do
                local client = clientAt(seat)
                assert(#client.view["local"].soulOptions == 3)
                act(client, "choose-soul", seat == 1 and 1 or 0)
            end
            assert(#host.view.activeSouls == 1 and host.view.players[1].soulKey and not host.view.players[2].soulKey)
        elseif view.phase == "direction" then
            act(clientAt(view.active), "direction", 1)
        elseif view.phase == "act" then
            local client = clientAt(view.active)
            local personal = client.view["local"]
            if personal.overflow then act(client, "discard-cards", (1 << personal.discardNeed) - 1)
            else
                local mask, chosen = 0, 0
                for k=1,#view.cups do
                    -- Exercise the eighth bit on four-seat drunk bonus rounds.
                    local cup=view.cups[blind and (#view.cups+1-k) or k]
                    if not cup.selectedBy and not cup.broken then
                        mask = mask | (1 << (cup.id - 1))
                        chosen = chosen + 1
                        if chosen == personal.need - personal.selected then break end
                    end
                end
                assert(mask > 0, "No usable glass")
                act(client, "confirm-cups", mask)
            end
        elseif view.phase == "result" then
            if relayPort then local untilTime=os.clock()+(route=="steam" and .22 or .145);repeat until os.clock()>untilTime end
            -- A winner tiebreak is shown as "result" until the last animation ACK arrives.
            if view.performanceVersion and not view.resultRevealed then
                for _, client in ipairs(clients) do
                    assert(rooms.play(client, "performance-ready", view.performanceVersion))
                end
                pump(function() return host.view.resultRevealed and synced() end)
            elseif route=="server" then
                local prev=view.version
                for _,c in ipairs(clients) do assert(rooms.play(c,"result-ready",view.resultVersion)) end
                pump(function() return synced() and host.view.version>prev end)
            else act(host, "continue") end
        else error("Unexpected match phase " .. view.phase) end
    end
    error("No winner before the test limit for " .. mode)
end

if relayPort and os.getenv("JIUGUI_TEST_DRUNK")=="1" then
    playThrough("drunkfast",4)
    return
end
if relayPort then
    playThrough("party",2)
    playThrough("party",3)
    playThrough("party",4)
    playThrough("fast",4)
    return
end
playThrough("duel", 2)
playThrough("duel",2,true)
playThrough("party", 2)
playThrough("party", 3)
playThrough("party", 4)
playThrough("fast", 4)
playThrough("drunk", 2)
playThrough("drunk", 3)
playThrough("drunkfast", 4)

local net = assert(package.loadlib(dll, "luaopen_phantomnet"))()
local file = assert(io.open(rules, "rb"))
local bundle = file:read("*a")
file:close()

local function verifyVotes()
    local source = bundle:gsub("nextTrick = 0;", "nextTrick = 0; showTrick({ kind: 'check', player: 1 });", 1)
    local session = assert(net.rules(source))
    local base = assert(session:call("start", "party", roster(4), 34, 1, 1))
    local function vote(seat)
        assert(session:call("act", seat, base, "skip-trick", 1, 0))
        return assert(session:decode(assert(session:call("view", 1)))).trickQueue[1]
    end
    assert(#vote(1).votes == 1 and #vote(1).votes == 1)
    assert(not vote(2).skipped and vote(3).skipped)
    assert(#vote(4).votes == 3)
    for size = 2, 4 do
        session = assert(net.rules(source))
        base = assert(session:call("start", "party", roster(size), 34, 1, 1))
        for i = 1, size - 1 do assert(vote(i).skipped == (i == size - 1)) end
    end
    local watching = source:gsub("nativeMatch = match;", "nativeMatch = match; match.player(4).lives=0;", 1)
    session = assert(net.rules(watching))
    base = assert(session:call("start", "party", roster(4), 34, 1, 1))
    assert(#vote(4).votes == 0 and not vote(1).skipped and vote(2).skipped)
    print("Trick skip requires living players minus one, excluding duplicate votes and spectators.")
end

verifyVotes()

local function verifyPartyTax()
    local source, substitutions = bundle:gsub("nativeMatch = match;", [[
      match.beginRound(players.map((seat) => seat.id));
      match.rules = ['tax'];
      match.limitedCard = null;
      const player = match.player(players[0].id);
      player.hand = [match.card('check')];
      player.intox = 13;
      nativeMatch = match;
    ]], 1)
    assert(substitutions == 1)
    local session = assert(net.rules(source))
    assert(session:call("start", "party", roster(2), 34, 1, 1))
    local function view(seat)
        return assert(session:decode(assert(session:call("view", seat))))
    end
    local initial = view(1)
    local hand = initial["local"].cards
    assert(hand[1].level == 1 and hand[1].details:find("intoxication +3", 1, true))
    assert(session:call("act", 1, initial.version, "play", hand[1].uid, 1))
    assert(view(2).players[1].intox == 16 and view(2).cups[1].visible == nil)
    local inspected = assert(view(1).cups[1].visible)
    assert(type(inspected.name) == "string" and inspected.name ~= "" and type(inspected.abv) == "number")
    assert(view(1).trickQueue[1].cups[1] == 1 and view(2).trickQueue[1].cups == nil)
    assert(view(1).trickQueue[1].level == 1 and view(1).rules[1].description:find("Lv.MAX +1", 1, true))
    print("Party trick tax broadcasts the intoxication increase while cup inspection stays private.")
end

verifyPartyTax()

local function verifyHangover()
    local source = bundle:gsub("nativeMatch = match;", [[
      match.order = [1,2];
      match.chooseRules = () => ['hangover'];
      match.player(2).hand = [];
      match.beginRound();
      for (const cup of match.cups) cup.abv = 2;
      nativeMatch = match;
    ]], 1)
    local session = assert(net.rules(source))
    assert(session:call("start", "party", roster(2), 34, 1, 1))
    local function view(seat)
        return assert(session:decode(assert(session:call("view", seat))))
    end
    local first, second = view(1), view(2)
    local cards = first["local"].cards
    local bad = cards[1].id == "badDrunk" and cards[1] or cards[2]
    assert(#cards == 2 and bad.name == "Bad Buzz" and bad.turns == 2 and bad.level == 0 and bad.disabled ~= "")
    assert(#second["local"].cards == 0 and not second.players[2].meterStatuses)
    local badge = second.players[1].meterStatuses[1]
    assert(badge.key == "hangover" and badge.short == "Bad Buzz" and badge.detail:find("+1", 1, true))
    assert(not session:call("act", 1, first.version, "play", bad.uid, 0))
    assert(session:call("act", 1, first.version, "confirm-cups", 1, 0))
    assert(session:call("act", 2, view(2).version, "confirm-cups", 2, 0))
    local result = view(1)
    assert(result.last.entries[1].delta == 3 and result.last.entries[2].delta == 2)
    assert(result.players[1].meterStatuses[1].detail:find("expires: 1", 1, true))
    print("Hangover: hand replacement, passive badge, empty hand, blocked play and settlement verified.")
end

verifyHangover()

local function verifyMeterStatuses()
    local source = bundle:gsub("nativeMatch = match;", [[
      match.order = players.map(seat => seat.id);
      match.chooseRules = () => ['last'];
      match.beginRound();
      match.anchor = 2;
      const first = match.player(1);
      first.hand.push({ ...match.card('liver'), level: 1, turns: 1 });
      first.intox = 10;
      first.overkill = 2;
      match.player(2).turn.forbidden = true;
      match.player(2).turn.need = 2;
      for (const cup of match.cups) cup.abv = 0;
      Object.assign(match.cups[0], { key: 'water', abv: config.drinks.water.abv });
      nativeMatch = match;
    ]], 1)
    local session = assert(net.rules(source))
    assert(session:call("start", "party", roster(2), 34, 1, 1))
    local function view()
        return assert(session:decode(assert(session:call("view", 1))))
    end
    local function effects(player)
        local list = {}
        for _, badge in ipairs(player.meterStatuses or {}) do list[badge.key] = badge.detail end
        return list
    end
    local first, second = table.unpack(view().players)
    assert(effects(first).liver:find("up to 2 intoxication per glass, down to 0", 1, true) and effects(first).overkill)
    assert(effects(second).protect and effects(second).blocked and effects(second).cups)
    assert(not effects(first).protect and not effects(second).liver)
    assert(session:call("act", 1, view().version, "confirm-cups", 1, 0))
    assert(session:call("act", 2, view().version, "confirm-cups", 6, 0))
    local result = view()
    assert(result.phase == "result")
    assert(result.last.entries[1].delta == -3 and result.last.entries[1].value == 7)
    assert(not effects(result.players[1]).liver and effects(result.players[1]).overkill)
    assert(not result.players[2].meterStatuses)
    assert(session:call("act", 1, result.version, "continue", 0, 0))
    assert(view().order[1] == 2 and view().order[2] == 1)
    print("Meter statuses reflect the targeted rule, actual card restrictions, expiry, and persistent penalties.")
end

verifyMeterStatuses()

local function verifyBlackoutBeforePenalty()
    local source = bundle:gsub("nativeMatch = match;", [[
      match.order = [1, 2, 3, 4];
      match.chooseRules = () => [];
      match.beginRound();
      match.player(1).intox = 33;
      for (const cup of match.cups) cup.abv = 1;
      nativeMatch = match;
    ]], 1)
    local session = assert(net.rules(source))
    assert(session:call("start", "party", roster(4), 34, 1, 1))
    local function view(seat)
        return assert(session:decode(assert(session:call("view", seat))))
    end
    local function action(seat, kind, subject)
        assert(session:call("act", seat, view(seat).version, kind, subject, 0))
    end
    for seat = 1, 4 do action(seat, "confirm-cups", 1 << (seat - 1)) end
    local result = view(1)
    for seat = 1, 4 do
        local client = view(seat)
        assert(client.last.entries[1].status == "Knocked Out" and client.last.entries[2].status == "")
        assert(client.performanceVersion == result.performanceVersion and not client.resultRevealed)
    end
    for seat = 1, 3 do action(seat, "performance-ready", result.performanceVersion) end
    action(4, "result-ready", result.resultVersion)
    assert(not view(4).resultRevealed and view(4).kind == "normal")
    action(4, "performance-ready", result.performanceVersion)
    for seat = 1, 4 do
        assert(view(seat).resultRevealed and view(seat).kind == "normal")
        action(seat, "result-ready", result.resultVersion)
    end
    assert(view(1).phase == "act" and view(1).kind == "penalty" and view(1).active == 1)
    print("All four seats finish the shared performance before advancing to the penalty turn.")
end

verifyBlackoutBeforePenalty()

local function verifyLastHammer()
    local source = bundle:gsub("nativeMatch = match;", [[
      match.order = [1, 2];
      match.beginRound();
      match.rules = [];
      match.limitedCard = null;
      const second = match.player(2);
      second.intox = 6;
      second.hand = [match.card('hammer')];
      nativeMatch = match;
    ]], 1)
    local session = assert(net.rules(source))
    assert(session:call("start", "party", roster(2), 34, 1, 1))
    local function view(seat)
        return assert(session:decode(assert(session:call("view", seat))))
    end
    assert(session:call("act", 1, view(1).version, "confirm-cups", 1, 0))
    local second = view(2)
    assert(session:call("act", 2, second.version, "play", second["local"].cards[1].uid, 2))
    for seat = 1, 2 do
        local result = view(seat)
        local cue = result.trickQueue[1]
        assert(result.phase == "result" and cue.kind == "hammer" and cue.cups[1] == 2)
        assert(result.cups[2].broken and result.last.entries[2].animationCups == 0)
        assert(result.performanceVersion and not result.resultRevealed)
    end
    local result = view(1)
    assert(session:call("act", 1, result.version, "performance-ready", result.performanceVersion, 0))
    assert(not view(1).resultRevealed)
    assert(session:call("act", 2, result.version, "result-ready", result.resultVersion, 0))
    assert(not view(2).resultRevealed)
    assert(session:call("act", 2, result.version, "performance-ready", result.performanceVersion, 0))
    assert(view(1).resultRevealed and view(2).resultRevealed and view(1).phase == "result")
    print("The last player's hammer keeps its cup effect and waits for both clients before revealing settlement.")
end

verifyLastHammer()

local function verifyPlayedCards()
    local source = bundle:gsub("nativeMatch = match;", [[
      match.order = players.map((seat) => seat.id);
      match.beginRound();
      match.rules = [];
      match.limitedCard = null;
      for (const player of match.players) {
        player.hand = ['check', 'cool', 'check', 'check', 'check'].map((id) => match.card(id));
        player.intox = 13;
      }
      nativeMatch = match;
    ]], 1)
    local session = assert(net.rules(source))
    assert(session:call("start", "party", roster(4), 94, 1, 1))
    local function view(seat)
        return assert(session:decode(assert(session:call("view", seat))))
    end
    for seat = 1, 3 do
        for _ = 1, 5 do
            local current = view(seat)
            assert(session:call("act", seat, current.version, "play", current["local"].cards[1].uid, seat))
        end
        assert(session:call("act", seat, view(seat).version, "confirm-cups", 1 << (seat - 1), 0))
    end
    local observer = view(4)
    assert(#observer.trickQueue == 12 and not observer.players[4].played)
    for seat = 1, 3 do
        local cards = observer.players[seat].played
        assert(#cards == 5 and cards[1].name == "Check" and cards[2].name == "Cool Off" and cards[3].name == "Check")
    end
    assert(session:call("act", 4, observer.version, "confirm-cups", 8, 0))
    assert(session:call("act", 1, view(1).version, "continue", 0, 0))
    assert(not view(4).players[1].played, "Played cards should reset for the next round")
    print("Played cards retain order and repeat copies after the animation queue rotates.")
end

verifyPlayedCards()

local function verifyDepartures()
    local host = assert(rooms.create(dll))
    local config = { address = "127.0.0.1", bind = "127.0.0.1", port = 0, key = secret }
    assert(rooms.start(host, "host", config, "party"))
    config.port = host.port
    local clients = { host }
    local function pump(check)
        for _ = 1, 35000 do
            for _, client in ipairs(clients) do rooms.step(client) end
            if check() then return end
        end
        error("Timed out waiting for four-seat departure test")
    end
    for seat = 2, 4 do
        local client = assert(rooms.create(dll))
        clients[seat] = client
        assert(rooms.start(client, "join", config))
        pump(function() return client.seat == seat end)
    end
    assert(rooms.beginMatch(host, rules, { cap = 94 }))
    local function synced()
        for _, client in ipairs(clients) do
            if client.mode ~= "idle" and (not client.view or client.view.version ~= host.view.version) then return false end
        end
        return true
    end
    local function act(seat, kind, subject)
        local before = host.view.version
        local client = clients[seat]
        assert(rooms.play(client, kind, subject))
        pump(function() return client.matchError or (host.view.version > before and synced()) end)
        assert(not client.matchError, client.matchError)
    end
    pump(synced)
    while host.view.phase == "dice" do
        for _, seat in ipairs(host.view.dice.candidates) do
            if not host.view.dice.results[tostring(seat)] then
                assert(not clients[seat].view["local"].soulOptions)
                act(seat, "roll")
                break
            end
        end
    end
    assert(host.view.phase == "souls")
    for seat = 1, #clients do act(seat, "choose-soul", 0) end
    assert(host.view.phase == "direction")
    act(host.view.active, "direction", 1)
    local quitter = host.view.active == 1 and host.view.order[2] or host.view.active
    local function chooseCup()
        for _, cup in ipairs(host.view.cups) do
            if not cup.selectedBy and not cup.broken then act(host.view.active, "confirm-cups", 1 << (cup.id - 1)); return end
        end
        error("No usable cup")
    end
    if host.view.active ~= quitter then chooseCup() end
    assert(host.view.active == quitter)
    rooms.leave(clients[quitter])
    pump(function() return rooms.playerCount(host) == 3 and synced() end)
    assert(host.view.active ~= quitter and #host.view.players == 4 and #host.view.cups == 7)
    assert(host.view.players[quitter].departed)
    while host.view.phase == "act" do chooseCup() end
    local token = host.view.resultVersion
    assert(token and #host.view.last.entries == 3)
    assert(not host.resultDeadline, "The result timeout waits for the host's presentation")
    local guests = {}
    for seat = 2, 4 do if seat ~= quitter then guests[#guests + 1] = seat end end
    local ready = host.view.performanceVersion
    assert(rooms.play(host, "performance-ready", ready))
    assert(rooms.play(clients[guests[1]], "performance-ready", ready))
    for _ = 1, 200 do rooms.step(host) end
    assert(not host.view.resultRevealed)
    act(guests[2], "performance-ready", ready)
    assert(host.view.resultRevealed)
    assert(rooms.play(host, "result-ready", token))
    assert(host.resultDeadline)
    assert(rooms.play(clients[guests[1]], "result-ready", token))
    for _ = 1, 200 do rooms.step(host) end
    assert(host.view.phase == "result", "Wait for every current participant")
    act(guests[2], "result-ready", token)
    assert(host.view.round == 2 and #host.view.players == 3 and #host.view.cups == 5)
    while host.view.phase == "act" do chooseCup() end
    token = host.view.resultVersion
    ready = host.view.performanceVersion
    for _, seat in ipairs({ 1, guests[1], guests[2] }) do assert(rooms.play(clients[seat], "performance-ready", ready)) end
    pump(function() return host.view.resultRevealed and synced() end)
    assert(rooms.play(host, "result-ready", token))
    assert(rooms.play(clients[guests[1]], "result-ready", token))
    rooms.leave(clients[guests[2]])
    pump(function() return host.view.round == 3 and synced() end)
    assert(#host.view.players == 2 and #host.view.cups == 3)
    rooms.leave(host)
    local guest = clients[guests[1]]
    pump(function() return guest.mode == "idle" end)
    assert(not guest.view and guest.status:find("the room was closed", 1, true))
    print("Four-seat room: active guest skip, automatic result, 4 → 3 → 2 tables, host disband.")
end

verifyDepartures()

-- Real loopback transport with a controllable turn clock. No real-time sleeps.
local function verifyTurnClock()
    local host, guest = assert(rooms.create(dll)), assert(rooms.create(dll))
    local config = { address = "127.0.0.1", bind = "127.0.0.1", port = 0, key = secret }
    assert(rooms.start(host, "host", config, "party"))
    config.port = host.port
    assert(rooms.start(guest, "join", config))
    local function pump(untilReady)
        for _ = 1, 35000 do
            rooms.step(host)
            rooms.step(guest)
            if untilReady() then return end
        end
        error("Clock test did not synchronize")
    end
    pump(function() return guest.seat == 2 end)
    local runtime = host.runtime
    host.runtime = function(source)
        local fixed = source:gsub("nativeMatch = match;", [[
            match.order = [2, 1];
            match.player(2).soulChoice = 'cursed1';
            match.chooseRules = () => ['ban'];
            match.randomCard = () => match.card('cool');
            match.beginRound();
            match.player(2).intox = 38;
            match.player(2).hand = ['check', 'reset', 'cool', 'cool', 'cool', 'cool', 'bell'].map(id => match.card(id));
            match.player(1).turn.need = 2;
            nativeMatch = match;
        ]], 1)
        return runtime(fixed)
    end
    local realClock, now = os.clock, 100
    os.clock = function() return now end
    assert(rooms.beginMatch(host, rules, { cap = 94 }))
    pump(function() return guest.view ~= nil end)
    local key = assert(guest.view.shuffleId)
    assert(guest.view["local"].bannedCard.id == "cool" and host.view["local"].bannedCard.id == "cool")
    assert(guest.view["local"].bannedCard.level == 3 and host.view["local"].bannedCard.level == -1)
    assert(guest.view.rules[1].description:find("Cool Off", 1, true))
    assert(guest.view["local"].cards[3].disabled:find("banned for everyone", 1, true))
    assert(not rooms.cupsReady(host, key))
    assert(not rooms.cupsReady(guest, "2:normal:2"))
    now = now + 80
    rooms.step(host)
    assert(not rooms.turnRemaining(host) and not rooms.turnRemaining(guest))
    assert(rooms.cupsReady(guest, key))
    pump(function() return rooms.turnRemaining(guest) == 80 end)
    assert(rooms.turnRemaining(host) == 80)
    local original = guest.view
    now = now + 13
    assert(guest.socket:send(guest.hostPeer, "LANDED " .. key))
    rooms.step(host)
    rooms.step(guest)
    assert(guest.view == original and rooms.turnRemaining(guest) == 67)
    assert(guest.view["local"].canSwap and not host.view["local"].canSwap)
    local removed = guest.view["local"].cards[7].uid
    assert(rooms.play(guest, "swap-card", removed))
    pump(function() return not guest.view["local"].canSwap end)
    local replacement = guest.view["local"].cards[7]
    assert(replacement.uid ~= removed and replacement.id == "cool" and replacement.disabled:find("banned for everyone", 1, true))
    assert(guest.view.shuffleId == key and rooms.turnRemaining(host) == 67 and rooms.turnRemaining(guest) == 67)
    assert(rooms.play(guest, "swap-card", replacement.uid))
    pump(function() return guest.matchError end)
    assert(guest.matchError:find("can't use a free swap", 1, true))
    assert(rooms.play(guest, "play", guest.view["local"].cards[1].uid, 1))
    pump(function() return guest.view.cups[1].visible end)
    assert(rooms.turnRemaining(host) == 67 and rooms.turnRemaining(guest) == 67)
    local uid = guest.view["local"].cards[2].uid
    assert(rooms.play(guest, "play", guest.view["local"].cards[1].uid))
    pump(function() return guest.view["local"].overflow end)
    local cards = guest.view["local"].cards
    assert(#cards == 9 and guest.view["local"].discardNeed == 2 and cards[2].uid == uid)
    assert(cards[1].id == "cool" and cards[1].disabled:find("banned for everyone", 1, true))
    assert(cards[7].id == "check" and cards[9].id == "check")
    assert(rooms.turnRemaining(host) == 67 and rooms.turnRemaining(guest) == 67)
    now = 240
    rooms.step(host)
    assert(rooms.turnRemaining(host) == 20 and host.view.active == 2)
    now = now + 19.99
    rooms.step(host)
    assert(rooms.turnRemaining(host) == 1 and host.view.active == 2)
    now = 260
    pump(function() return guest.view.active == 1 end)
    assert(host.view.players[2].selected == 1 and not rooms.turnRemaining(host))
    assert(#guest.view["local"].cards == 7 and not guest.view["local"].overflow)
    assert(guest.view["local"].cards[2].uid == uid and guest.view["local"].cards[7].id == "check")
    assert(not rooms.play(guest, "timeout"))
    assert(guest.socket:send(guest.hostPeer, "LANDED " .. host.view.shuffleId))
    assert(guest.socket:send(guest.hostPeer, "LANDED " .. key))
    for _ = 1, 100 do rooms.step(host) end
    assert(not rooms.turnRemaining(host))
    -- Crossing a floating-point boundary used to round the initial time up by one second.
    now = 260.004
    assert(rooms.cupsReady(host, host.view.shuffleId))
    assert(rooms.turnRemaining(host) == 80)
    pump(function() return rooms.turnRemaining(guest) == 80 end)
    now = now + 80
    assert(not rooms.play(host, "confirm-cups", 1))
    pump(function() return guest.view.phase == "result" end)
    assert(guest.view.performanceVersion and guest.view.resultVersion and not guest.view.resultRevealed)
    assert(not rooms.turnRemaining(guest) and not rooms.turnRemaining(host))
    assert(host.view.players[1].selected == 2 and guest.view.players[2].selected == 1)
    os.clock = realClock
    rooms.leave(guest)
    rooms.leave(host)
    print("LAN 80s countdown: landing, resends, cards, deadlines, forced cups and result barrier verified.")
end

verifyTurnClock()
