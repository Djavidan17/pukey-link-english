local rooms = {}
local maxSlot = 32
local maxTurn = 2147483647
local protocolVersion = "18"
local resultTimeout = 36
local turnSeconds = 60
local reconnectSeconds = 180
local actionTypes = {
    roll = true, direction = true, ["choose-soul"] = true, play = true, ["confirm-cups"] = true, ["skip-trick"] = true,
    discard = true, ["discard-cards"] = true, continue = true, ["result-ready"] = true,
    ["performance-ready"] = true
}
local gameModes = {
    party = { label = "酒客 · 普通模式", capacity = 4 },
    fast = { label = "酒客 · 极速模式", capacity = 4 },
    duel = { label = "梵·醺儿 · 1v1", capacity = 2 }
}

local function cleanPersona(name)
    if type(name) ~= "string" or #name > 128 or not utf8.len(name) then return nil end
    name = name:gsub("[%z\1-\31\127]", " "):match("^%s*(.-)%s*$")
    return name ~= "" and name or nil
end

local function encodePersona(name)
    if not name then return "-" end
    return (name:gsub(".", function(byte) return ("%02X"):format(byte:byte()) end))
end

local function decodePersona(wire)
    if wire == "-" then return nil end
    if #wire > 256 or #wire % 2 ~= 0 or wire:find("[^%x]") then return nil end
    return cleanPersona((wire:gsub("%x%x", function(byte) return string.char(tonumber(byte, 16)) end)))
end

local function positiveInteger(value, limit)
    return math.type(value) == "integer" and value >= 1 and value <= limit
end

local portraitIds = require("portraits").byId
local function validPortrait(id)
    return type(id) == "string" and portraitIds[id] ~= nil
end

local function selectionSlots(slots)
    local allowed = {}
    local sorted = {}
    for _, slot in ipairs(slots) do
        if not positiveInteger(slot, maxSlot) or allowed[slot] then return nil end
        allowed[slot] = true
        sorted[#sorted + 1] = slot
    end
    if #sorted == 0 then return nil end
    table.sort(sorted)
    return allowed, sorted
end

function rooms.offerSelection(room, seat, slots)
    if room.mode ~= "host" or room.selection then return nil, "当前无法发起选杯" end
    local peer
    for index, assigned in pairs(room.seats) do
        if assigned == seat then peer = index; break end
    end
    if not peer then return nil, "该席位未连接" end
    local allowed, sorted = selectionSlots(slots)
    if not allowed then return nil, "没有有效的可选杯位" end
    local id = room.selectionCounter + 1
    if id > maxTurn then return nil, "房间选杯编号已用完" end
    local ok, reason = room.socket:send(peer, ("OFFER %d %s"):format(id, table.concat(sorted, ",")))
    if not ok then return nil, reason end
    room.selectionCounter = id
    room.selection = { id = id, peer = peer, allowed = allowed }
    return id
end

function rooms.submitSelection(room, slot)
    local offer = room.offer
    if room.mode ~= "join" or not offer or offer.sent or not offer.allowed[slot] then
        return nil, "该杯位当前不可选"
    end
    local ok, reason = room.socket:send(room.hostPeer, ("PICK %d %d"):format(offer.id, slot))
    if not ok then return nil, reason end
    offer.sent = true
    return true
end

function rooms.selectedSlot(room, id)
    local selection = room.selection
    if selection and selection.id == id then return selection.slot end
end

function rooms.finishSelection(room, id)
    local selection = room.selection
    if not selection or selection.id ~= id then return end
    room.selection = nil
    return room.socket:send(selection.peer, ("END %d"):format(id))
end

local function receivePick(room, peer, data)
    local selection = room.selection
    if not selection or selection.peer ~= peer or selection.slot ~= nil then return end
    local id, slot = data:match("^PICK (%d+) (%d+)$")
    id, slot = tonumber(id), tonumber(slot)
    if id == selection.id and selection.allowed[slot] then selection.slot = slot end
end

local function receiveOffer(room, data)
    if not room.seat then return end
    local id, wire = data:match("^OFFER (%d+) ([%d,]+)$")
    id = tonumber(id)
    if not positiveInteger(id, maxTurn) or id <= room.selectionCounter then return end
    local slots = {}
    for slot in wire:gmatch("%d+") do slots[#slots + 1] = tonumber(slot) end
    local allowed, sorted = selectionSlots(slots)
    if not allowed or table.concat(sorted, ",") ~= wire then return end
    room.selectionCounter = id
    room.offer = { id = id, slots = sorted, allowed = allowed }
end

function rooms.readConfig(root)
    local file = io.open(root .. "\\Room.ini", "r")
    if not file then return nil, "缺少 Room.ini" end
    local config = {}
    for line in file:lines() do
        local key, value = line:match("^([%a_]+)%s*=%s*(%S+)%s*$")
        if key then config[key] = value end
    end
    file:close()
    config.port = tonumber(config.port)
    if not config.key or #config.key < 12 or #config.key > 64 or not config.key:match("^%x+$") or
        not config.address or not config.bind or not positiveInteger(config.port, 65535) or config.port < 1024 then
        return nil, "请检查 Room.ini\n地址、端口或口令格式有误"
    end
    config.key = config.key:upper()
    config.transport = config.transport == "lan" and "lan" or "steam"
    config.scene = config.scene or "original"
    for _, key in ipairs({ "cap", "stage", "bout" }) do
        if config[key] then
            config[key] = tonumber(config[key])
            if not positiveInteger(config[key], 500) then return nil, "请检查房间参数 " .. key end
        end
    end
    return config
end

function rooms.create(binary)
    if not binary or binary == "" then return nil, "未配置游戏内网络模块" end
    local load, errorMessage = package.loadlib(binary, "luaopen_phantomnet")
    if not load then return nil, tostring(errorMessage) end
    local net = load()
    local socket, socketError = net.new()
    if not socket then return nil, socketError end
    return { socket = socket, lanSocket = socket, steamFactory = net.steamTransport, runtime = net.rules, persona = net.steamPersona,
        mode = "idle", status = "创建房间，或加入同一网络的房主。", seats = {},
        selectionCounter = 0 }
end

local function clearReconnect(room)
    room.turnClock = nil
    for _, hold in pairs(room.holds or {}) do
        room.names[hold.seat], room.portraits[hold.seat] = nil, nil
    end
    room.holds, room.resuming, room.missing = {}, {}, {}
    room.resume, room.leavingUntil, room.joinableRetry = nil, nil, nil
end

function rooms.leave(room)
    room.socket:close()
    clearReconnect(room)
    room.mode = "idle"
    room.seats = {}
    room.portraits = {}
    room.names = {}
    room.seat = nil
    room.gameMode = nil
    room.hostPeer = nil
    room.port = nil
    room.code = nil
    room.secret = nil
    room.handshakeDeadline = nil
    room.selectionCounter = 0
    room.selection = nil
    room.offer = nil
    room.match = nil
    room.view = nil
    room.decoder = nil
    room.resultDeadline = nil
    room.retryMatchAt = nil
    room.matchError = nil
    room.status = "已离开联机房间。"
end

function rooms.playerCount(room)
    local number = 1
    for _ in pairs(room.seats) do number = number + 1 end
    return number
end

function rooms.role(room)
    if not room.seat then return end
    return room.gameMode == "duel" and room.seat == 1 and "fam" or "patron"
end

local function nextSeat(room)
    local occupied = {}
    for _, seat in pairs(room.seats) do occupied[seat] = true end
    for seat = 2, gameModes[room.gameMode].capacity do
        if not occupied[seat] then return seat end
    end
end

local function announce(room)
    local number = rooms.playerCount(room)
    local rules = gameModes[room.gameMode]
    for peer, seat in pairs(room.seats) do
        -- publishMatch sends READY together with the private resume snapshot.
        if not room.resuming[peer] then
            room.socket:send(peer, ("READY %s %s %d %d"):format(protocolVersion, room.gameMode, number, seat))
        end
    end
    room.status = room.code and ("%s\n%d/%d 在席 · Steam"):format(rules.label, number, rules.capacity) or
        ("%s\n%d/%d 在席 · 端口 %d"):format(rules.label, number, rules.capacity, room.port)
end

local function updateAdmission(room)
    if room.mode ~= "host" or not room.code then return end
    local open = not room.match or next(room.holds) ~= nil
    room.joinableRetry = nil
    if not room.socket:joinable(open) then room.joinableRetry = os.time() + 2 end
end

function rooms.reconnectNotice(room)
    local seats, now = {}, os.time()
    for seat = 2, 4 do
        local deadline = room.missing[seat]
        if deadline then
            seats[#seats + 1] = ("%d 号席 · %d 秒"):format(seat, math.max(0, deadline - now))
        end
    end
    if #seats > 0 then return "等待重连　" .. table.concat(seats, "　") end
end

local function registerHost(room)
    room.seat = 1
    room.portraits[1] = room.portrait
    room.names[1] = room.persona and cleanPersona(room.persona())
    announce(room)
end

function rooms.start(room, mode, config, gameMode, portrait, code)
    if mode == "host" then
        gameMode = gameMode or "party"
        if not gameModes[gameMode] then return nil, "无法识别房间玩法" end
    end
    local previous = room.config
    if room.mode == mode and (mode ~= "host" or room.gameMode == gameMode) and
        previous.transport == config.transport and room.inputCode == code and
        previous.port == config.port and previous.key == config.key and
        previous.address == config.address and previous.bind == config.bind then
        return rooms.setPortrait(room, portrait or room.portrait)
    end
    rooms.leave(room)
    room.portrait = validPortrait(portrait) and portrait or "fam"
    room.config, room.inputCode, room.secret = config, code, config.key
    if config.transport == "steam" then
        local steam = require("steam_rooms")
        local lobby, key
        if mode == "join" then
            lobby, key = steam.parseCode(code or "")
            if not lobby then return nil, "请输入完整的 Steam 房间码。" end
            room.secret = key
        end
        if not room.steamSocket then
            room.steamAPI = room.steamFactory and room.steamFactory()
            if not room.steamAPI then return nil, "Steam 联机不可用，请确认 Steam 已在线。" end
            room.steamSocket = steam.create(room.steamAPI)
        end
        room.socket = room.steamSocket
        local ok, reason
        if mode == "host" then ok, reason = room.socket:host(gameModes[gameMode].capacity)
        else ok, reason = room.socket:join(lobby) end
        if not ok then return nil, reason end
        room.mode, room.gameMode = mode, gameMode
        room.status = mode == "host" and "正在创建 Steam 房间……" or "正在加入 Steam 房间……"
        return true
    end
    room.socket = room.lanSocket
    if mode == "host" then
        local port, reason, code = room.socket:host(config.bind, config.port)
        if not port and (code == 10048 or code == 10013) then
            port, reason, code = room.socket:host(config.bind, 0)
        end
        if not port then
            room.status = "无法创建房间\n" .. (code and ("错误 " .. code) or "请检查监听地址")
            return nil, reason
        end
        room.port = port
        room.gameMode = gameMode
    else
        local ok, reason = room.socket:join(config.address, config.port)
        if not ok then room.status = "无法连接房主\n请检查地址和端口"; return nil, reason end
    end
    room.mode = mode
    if mode == "host" then registerHost(room)
    else room.status = "正在连接房主\n" .. config.address .. ":" .. config.port end
    return true
end

function rooms.lobbyActions(room)
    if not room or room.mode == "idle" then return { host = true, join = true } end
    if not room.seat then return { leave = true } end
    if room.mode == "join" then return { outfit = true, leave = true } end
    local steam = room.code ~= nil
    return { copyCode = steam, invite = steam, outfit = true, leave = true, begin = true }
end

function rooms.invite(room)
    if not room or room.mode ~= "host" or not room.code or room.match then return false end
    if rooms.playerCount(room) >= gameModes[room.gameMode].capacity then return false, "房间已满。" end
    if room.steamAPI and room.steamAPI.invite and room.steamAPI.invite("+phantom_join " .. room.code) then
        return true
    end
    return false, "请启用 Steam 游戏内界面，或复制房间码。"
end

function rooms.invitationCode(value)
    if type(value) ~= "string" then return end
    local code = value:match("^%+phantom_join (%d+%-%x+)$")
    if code and require("steam_rooms").parseCode(code) then return code end
end

function rooms.copyCode(room)
    return room and room.code and room.steamAPI and room.steamAPI.copyCode(room.code)
end

function rooms.setPortrait(room, id)
    if room.view or room.match or not validPortrait(id) then return nil, "当前无法更换立绘" end
    if room.portrait == id then return true end
    if room.mode == "join" and room.hostPeer then
        local ok, reason = room.socket:send(room.hostPeer, "PORTRAIT " .. id)
        if not ok then return nil, reason end
    elseif room.mode == "host" then
        room.portraits[1] = id
    end
    room.portrait = id
    return true
end

local function closeMatch(room, message)
    if room.mode == "host" then
        for peer in pairs(room.seats) do room.socket:send(peer, "ABORT") end
    end
    room.match = nil
    room.view = nil
    room.resultDeadline = nil
    room.matchError = message
    clearReconnect(room)
    updateAdmission(room)
end

local function releaseSeat(room, seat)
    room.names[seat], room.portraits[seat], room.missing[seat] = nil, nil, nil
    if room.match then
        local version, reason = room.match:call("disconnect", seat)
        if not version then closeMatch(room, reason); return nil, reason end
    end
    return true
end

local function removePeer(room, peer, steamId)
    local seat = room.seats[peer]
    room.seats[peer], room.resuming[peer] = nil, nil
    if room.selection and room.selection.peer == peer then room.selection = nil end
    if room.match and room.code and steamId then
        local deadline = os.time() + reconnectSeconds
        room.holds[steamId] = { seat = seat, deadline = deadline }
        room.missing[seat] = deadline
        -- Keep the authority's player, turn and private hand intact until expiry.
        if room.resultDeadline then room.resultDeadline = deadline + resultTimeout end
        updateAdmission(room)
        return true
    end
    return releaseSeat(room, seat)
end

-- A handoff changes shuffleId. Card use, skip votes, reconnects and resends
-- can all change a snapshot without giving the player another minute.
local function syncTurn(room, view)
    local key = view.shuffleId
    if not key then
        room.turnClock = nil
    elseif not room.turnClock or room.turnClock.key ~= key then
        room.turnClock = { key = key, seat = view.active }
    end
end

-- Integer milliseconds avoid showing 61 at a fractional start time.
local function turnTimeMs()
    return math.floor(os.clock() * 1000 + 0.5)
end

local function remainingMs(clock, now)
    return math.max(0, clock.deadline - now)
end

function rooms.turnRemaining(room)
    local clock = room.turnClock
    if clock and clock.deadline and room.view and room.view.shuffleId == clock.key then
        return math.ceil(remainingMs(clock, turnTimeMs()) / 1000)
    end
end

local function broadcastClock(room, clock, now)
    local packet = ("CLOCK %s %d"):format(clock.key, remainingMs(clock, now))
    for peer in pairs(room.seats) do room.socket:send(peer, packet) end
    clock.nextSync = now + 2000
end

local function startClock(room, seat, key)
    local clock = room.turnClock
    if not clock or clock.deadline or clock.key ~= key or seat ~= clock.seat or room.view.awaitingDiscard then return end
    local now = turnTimeMs()
    clock.deadline = now + turnSeconds * 1000
    broadcastClock(room, clock, now)
    return true
end

-- Only the acting seat reports its actual landing. Retry until acknowledged.
function rooms.cupsReady(room, key)
    local clock = room.turnClock
    if not clock or clock.key ~= key or clock.deadline or clock.seat ~= room.seat or
        room.view["local"].overflow then return end
    if room.mode == "host" then return startClock(room, room.seat, key) end
    local now = os.clock()
    if clock.nextReport and now < clock.nextReport then return end
    clock.nextReport = now + 1
    return room.socket:send(room.hostPeer, "LANDED " .. key)
end

local function receiveClock(room, key, ms)
    local clock = room.turnClock
    if not clock or clock.key ~= key or math.type(ms) ~= "integer" or ms < 0 or ms > turnSeconds * 1000 then return end
    local limit = turnTimeMs() + ms
    -- A delayed snapshot must never extend a countdown already on screen.
    clock.deadline = math.min(clock.deadline or limit, limit)
end

local function publishMatch(room)
    room.retryMatchAt = nil
    local own, reason = room.match:call("view", room.seat)
    if not own then closeMatch(room, reason); return nil, reason end
    local previousResult = room.view and room.view.resultVersion
    room.view, reason = room.match:decode(own)
    if not room.view then closeMatch(room, reason); return nil, reason end
    if room.view.phase ~= "result" or room.view.resultVersion ~= previousResult then room.resultDeadline = nil end
    syncTurn(room, room.view)
    local disconnected = {}
    local now = os.time()
    local waits = {}
    for seat, deadline in pairs(room.missing) do
        waits[#waits + 1] = ('"%d":%d'):format(seat, math.max(0, deadline - now))
    end
    local extra = #waits > 0 and ('"waitingSeats":{' .. table.concat(waits, ",") .. '},') or ""
    local clock = room.turnClock
    if clock and clock.deadline then
        extra = extra .. ('"turnMs":%d,'):format(remainingMs(clock, turnTimeMs()))
    end
    for peer, seat in pairs(room.seats) do
        local view, errorMessage = room.match:call("view", seat)
        if not view then closeMatch(room, errorMessage); return nil, errorMessage end
        if extra ~= "" then view = "{" .. extra .. view:sub(2) end
        local resume = room.resuming[peer]
        local ready = not resume or room.socket:send(peer, ("READY %s %s %d %d"):format(
            protocolVersion, room.gameMode, rooms.playerCount(room), seat))
        if ready and room.socket:send(peer, (resume and "RESUME " or "MATCH ") .. view) then
            room.resuming[peer] = nil
        else
            if room.config.transport == "steam" then room.retryMatchAt = os.time() + 1
            else disconnected[#disconnected + 1] = peer end
        end
    end
    if #disconnected > 0 then
        for _, peer in ipairs(disconnected) do
            room.socket:drop(peer)
            local ok, removeError = removePeer(room, peer)
            if not ok then return nil, removeError end
        end
        announce(room)
        return publishMatch(room)
    end
    return true
end

function rooms.beginMatch(room, rulesPath, settings)
    if room.mode ~= "host" or room.match or rooms.playerCount(room) < 2 then
        return nil, "需要至少两名玩家才能开始对局"
    end
    settings = settings or {}
    local file = io.open(rulesPath, "rb")
    if not file then return nil, "缺少联机对局规则文件" end
    local source = file:read("*a")
    file:close()
    local runtime, reason = room.runtime(source)
    if not runtime then return nil, reason end
    local seats = { 1 }
    for _, seat in pairs(room.seats) do seats[#seats + 1] = seat end
    table.sort(seats)
    local roster = {}
    for index, seat in ipairs(seats) do
        local name = room.names[seat]
        local jsonName = name and ('"' .. name:gsub('[\\"]', '\\%0') .. '"') or "null"
        roster[index] = ('{"id":%d,"portrait":"%s","name":%s}'):format(seat, room.portraits[seat] or "fam", jsonName)
    end
    local started, startError = runtime:call("start", room.gameMode, "[" .. table.concat(roster, ",") .. "]",
        settings.cap, settings.stage, settings.bout)
    if not started then return nil, startError end
    room.match = runtime
    room.matchError = nil
    updateAdmission(room)
    return publishMatch(room)
end

local function expireTurn(room)
    local clock = room.turnClock
    if not clock or not clock.deadline then return end
    local now = turnTimeMs()
    if now >= clock.deadline then
        local applied, reason = room.match:call("timeout", clock.seat, room.view.version)
        if not applied then closeMatch(room, reason); return true end
        room.matchError = nil
        publishMatch(room)
        return true
    end
    if now >= clock.nextSync then broadcastClock(room, clock, now) end
end

local function applyAction(room, seat, revision, kind, subject, target)
    if room.match and expireTurn(room) then return nil, "行动超时，已自动选杯。" end
    if not room.match or not actionTypes[kind] then return nil, "当前无法执行该操作" end
    local applied, errorMessage = room.match:call("act", seat, revision, kind, subject, target)
    if not applied then return nil, errorMessage end
    room.matchError = nil
    if room.view and tonumber(applied) == room.view.version then
        if kind == "result-ready" and seat == room.seat and room.view.phase == "result" and room.view.resultRevealed and
            subject == room.view.resultVersion and not room.resultDeadline then
            room.resultDeadline = os.time() + resultTimeout
        end
        return true
    end
    return publishMatch(room)
end

function rooms.play(room, kind, subject, target)
    if not room.view or not actionTypes[kind] or
        (subject ~= nil and math.type(subject) ~= "integer") or (target ~= nil and math.type(target) ~= "integer") then
        return nil, "当前无法执行该操作"
    end
    local revision = room.view.version
    room.matchError = nil
    if room.mode == "host" then return applyAction(room, room.seat, revision, kind, subject, target) end
    return room.socket:send(room.hostPeer,
        ("ACT %d %s %d %d"):format(revision, kind, subject or 0, target or 0))
end

function rooms.returnToLobby(room)
    if room.mode == "host" and room.view and room.view.phase == "ended" then
        for peer in pairs(room.seats) do room.socket:send(peer, "FINISH") end
        room.match = nil
        room.view = nil
        room.resultDeadline = nil
        room.matchError = nil
        clearReconnect(room)
        updateAdmission(room)
        announce(room)
    elseif room.mode == "join" and room.config.transport == "steam" and room.view and
        room.socket:send(room.hostPeer, "LEAVE") then
        -- Let the host acknowledge voluntary departure before leaving the Steam lobby.
        room.turnClock = nil
        room.view, room.leavingUntil = nil, os.time() + 3
        room.status = "正在离开对局……"
    else
        rooms.leave(room)
    end
end

local function receiveAction(room, peer, data)
    if #data > 96 then return end
    local revision, kind, subject, target = data:match("^ACT (%d+) ([%l-]+) (%-?%d+) (%-?%d+)$")
    if not revision then return end
    revision, subject, target = tonumber(revision), tonumber(subject), tonumber(target)
    if not positiveInteger(revision, maxTurn) or math.type(subject) ~= "integer" or math.type(target) ~= "integer" then return end
    local ok, reason = applyAction(room, room.seats[peer], revision, kind, subject, target)
    if not ok then room.socket:send(peer, "RULE_ERROR " .. reason) end
end

local function receiveMatch(room, data)
    if not room.seat then return end
    local resume = data:match("^RESUME (.+)$")
    local payload = resume or data:match("^MATCH (.+)$")
    if payload then
        if not room.decoder then room.decoder = room.runtime() end
        local view = room.decoder and room.decoder:decode(payload)
        if type(view) == "table" and view.selfId == room.seat and positiveInteger(view.version, maxTurn) then
            if room.view and view.version < room.view.version then return end
            room.missing = {}
            for seat, seconds in pairs(view.waitingSeats or {}) do
                local id = tonumber(seat)
                if positiveInteger(id, 4) and positiveInteger(seconds, reconnectSeconds) then
                    room.missing[id] = os.time() + seconds
                end
            end
            if resume then
                local queue = view.trickQueue or {}
                room.resume = { lastTrick = queue[#queue] and queue[#queue].sequence or 0,
                    performance = view.performanceVersion, round = view.round, kind = view.kind }
            end
            room.view = view
            syncTurn(room, view)
            if view.turnMs then receiveClock(room, view.shuffleId, view.turnMs) end
            room.matchError = nil
        end
    elseif data == "ABORT" then
        closeMatch(room, "对局状态发生错误，已返回房间。")
    elseif data == "FINISH" then
        clearReconnect(room)
        room.view = nil
        room.matchError = nil
    else
        local key, ms = data:match("^CLOCK (%d+:%a+:%d+) (%d+)$")
        if key then receiveClock(room, key, tonumber(ms)); return end
        local reason = data:match("^RULE_ERROR (.+)$")
        if reason then room.matchError = reason end
    end
end

local function expireHolds(room)
    local now, expired = os.time(), false
    for id, hold in pairs(room.holds) do
        if now >= hold.deadline then
            room.holds[id] = nil
            if not releaseSeat(room, hold.seat) then return end
            expired = true
        end
    end
    if expired then
        updateAdmission(room)
        announce(room)
        if room.match then publishMatch(room) end
    end
end

local function receiveHello(room, peer, data)
    local key, portrait, name = data:match("^HELLO " .. protocolVersion .. " (%x+) ([a-z%d]+) ([%x%-]+)$")
    local steamId = room.code and room.socket:identity(peer)
    local hold = steamId and room.holds[steamId]
    local existing = room.seats[peer]
    if key ~= room.secret or not validPortrait(portrait) then
        if existing then return end
        room.socket:send(peer, "REJECT")
    elseif room.match and steamId and (hold or existing) then
        -- A fast restart can send HELLO before Steam reports the old session missing.
        local seat = existing or hold.seat
        room.holds[steamId], room.missing[seat] = nil, nil
        room.seats[peer], room.resuming[peer] = seat, true
        if room.resultDeadline then room.resultDeadline = os.time() + resultTimeout end
        updateAdmission(room)
        announce(room)
        publishMatch(room)
        return
    elseif existing then return
    else
        local seat = not room.match and nextSeat(room)
        if seat then
            room.seats[peer], room.portraits[seat] = seat, portrait
            room.names[seat] = decodePersona(name)
            announce(room)
            return
        end
        room.socket:send(peer, room.match and "BUSY" or "FULL")
    end
    room.socket:drop(peer)
end

function rooms.step(room)
    if room.steamSocket and room.socket ~= room.steamSocket then room.steamSocket:poll() end
    if room.mode == "host" and next(room.holds) then expireHolds(room) end
    if room.joinableRetry and os.time() >= room.joinableRetry then updateAdmission(room) end
    if room.leavingUntil and os.time() >= room.leavingUntil then rooms.leave(room) end
    for _ = 1, 12 do
        local event, peer, data = room.socket:poll()
        if not event then break end
        if event == "error" or event == "lost" then
            local notice = data or (room.mode == "join" and "房主已离开，房间已解散。" or "Steam 房间连接已断开。")
            rooms.leave(room)
            room.status = notice
        elseif room.mode == "host" then
            if event == "hosted" then
                room.code = tostring(data) .. "-" .. room.secret
                registerHost(room)
            elseif event == "closed" and room.seats[peer] then
                local removed = removePeer(room, peer, room.code and data)
                announce(room)
                if removed and room.match then publishMatch(room) end
            elseif event == "data" then
                if not room.seats[peer] or data:sub(1, 6) == "HELLO " then
                    receiveHello(room, peer, data)
                elseif data:sub(1, 7) == "LANDED " then
                    startClock(room, room.seats[peer], data:sub(8))
                elseif data == "LEAVE" and room.code then
                    room.socket:send(peer, "LEFT")
                    room.socket:drop(peer)
                    local removed = removePeer(room, peer)
                    announce(room)
                    if removed and room.match then publishMatch(room) end
                else
                    local id = data:match("^PORTRAIT ([a-z%d]+)$")
                    if id then
                        if not room.match and validPortrait(id) then room.portraits[room.seats[peer]] = id end
                    else
                        receivePick(room, peer, data)
                        receiveAction(room, peer, data)
                    end
                end
            end
        elseif room.mode == "join" then
            if room.leavingUntil then
                if event == "closed" or data == "LEFT" then rooms.leave(room) end
            elseif event == "connected" then
                room.hostPeer = peer
                local name = room.persona and cleanPersona(room.persona())
                local ok = room.socket:send(peer, ("HELLO %s %s %s %s"):format(
                    protocolVersion, room.secret, room.portrait, encodePersona(name)))
                if not ok then rooms.leave(room); room.status = "无法联系房主。"
                elseif room.config.transport == "steam" then room.handshakeDeadline = os.time() + 22 end
            elseif event == "data" then
                local gameMode, players, seat = data:match("^READY " .. protocolVersion .. " (%a+) ([2-4]) ([2-4])$")
                local rules = gameModes[gameMode]
                if rules and tonumber(seat) <= rules.capacity and tonumber(players) <= rules.capacity then
                    room.gameMode = gameMode
                    room.seat = tonumber(seat)
                    room.handshakeDeadline = nil
                    room.status = ("%s\n席位 %s · %s/%d 在席"):format(
                        gameMode == "duel" and "1v1 · 酒客" or rules.label, seat, players, rules.capacity)
                elseif data == "REJECT" then
                    rooms.leave(room)
                    room.status = "房间口令或版本不匹配。"
                elseif data == "FULL" then
                    rooms.leave(room)
                    room.status = "房间已满。"
                elseif data == "BUSY" then
                    rooms.leave(room)
                    room.status = "对局已开始，仅原 Steam 账号可在保留时间内重连。"
                elseif room.offer and data == ("END %d"):format(room.offer.id) then
                    room.offer = nil
                else
                    receiveOffer(room, data)
                    receiveMatch(room, data)
                end
            elseif event == "closed" then
                local joined = room.seat ~= nil
                rooms.leave(room)
                room.status = joined and "房主已离开，房间已解散。" or "连接已断开。"
            end
        end
    end
    if room.handshakeDeadline and os.time() >= room.handshakeDeadline then
        rooms.leave(room)
        room.status = "房主没有响应。请检查房间码和双方的 Steam 连接。"
    end
    if room.mode == "host" and room.match then expireTurn(room) end
    if room.mode == "host" and room.match and room.retryMatchAt and os.time() >= room.retryMatchAt then
        publishMatch(room)
    end
    if room.mode == "host" and room.resultDeadline and not next(room.holds) and os.time() >= room.resultDeadline then
        room.resultDeadline = nil
        local ok, reason = rooms.play(room, "continue")
        if not ok then closeMatch(room, reason) end
    end
end

return rooms
