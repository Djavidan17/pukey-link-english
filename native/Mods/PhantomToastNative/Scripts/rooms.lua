local rooms = {}
local maxSlot = 32
local maxTurn = 2147483647
local protocolVersion = "17"
local resultTimeout = 36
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

local function validPortrait(id)
    if id == "fam" then return true end
    if type(id) ~= "string" or id == "a07" or id == "b01" then return false end
    local sheet, index = id:match("^([ab])(%d%d)$")
    return sheet ~= nil and positiveInteger(tonumber(index), sheet == "a" and 13 or 12)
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

function rooms.leave(room)
    room.socket:close()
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
        room.socket:send(peer, ("READY %s %s %d %d"):format(protocolVersion, room.gameMode, number, seat))
    end
    room.status = room.code and ("%s\n%d/%d 在席 · Steam"):format(rules.label, number, rules.capacity) or
        ("%s\n%d/%d 在席 · 端口 %d"):format(rules.label, number, rules.capacity, room.port)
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
    if room.mode == "host" and room.code then room.socket:joinable(true) end
end

local function removePeer(room, peer)
    local seat = room.seats[peer]
    room.seats[peer], room.portraits[seat] = nil, nil
    room.names[seat] = nil
    if room.selection and room.selection.peer == peer then room.selection = nil end
    if room.match then
        local version, reason = room.match:call("disconnect", seat)
        if not version then closeMatch(room, reason); return nil, reason end
    end
    return true
end

local function publishMatch(room)
    room.retryMatchAt = nil
    local own, reason = room.match:call("view", room.seat)
    if not own then closeMatch(room, reason); return nil, reason end
    local previousResult = room.view and room.view.resultVersion
    room.view, reason = room.match:decode(own)
    if not room.view then closeMatch(room, reason); return nil, reason end
    if room.view.phase ~= "result" or room.view.resultVersion ~= previousResult then room.resultDeadline = nil end
    local disconnected = {}
    for peer, seat in pairs(room.seats) do
        local view, errorMessage = room.match:call("view", seat)
        if not view then closeMatch(room, errorMessage); return nil, errorMessage end
        if not room.socket:send(peer, "MATCH " .. view) then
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
    if room.code then room.socket:joinable(false) end
    return publishMatch(room)
end

local function applyAction(room, seat, revision, kind, subject, target)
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
        if room.code then room.socket:joinable(true) end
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
    local payload = data:match("^MATCH (.+)$")
    if payload then
        if not room.decoder then room.decoder = room.runtime() end
        local view = room.decoder and room.decoder:decode(payload)
        if type(view) == "table" and view.selfId == room.seat and positiveInteger(view.version, maxTurn) then
            room.view = view
            room.matchError = nil
        end
    elseif data == "ABORT" then
        closeMatch(room, "对局状态发生错误，已返回房间。")
    elseif data == "FINISH" then
        room.view = nil
        room.matchError = nil
    else
        local reason = data:match("^RULE_ERROR (.+)$")
        if reason then room.matchError = reason end
    end
end

function rooms.step(room)
    if room.steamSocket and room.socket ~= room.steamSocket then room.steamSocket:poll() end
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
                local removed = removePeer(room, peer)
                announce(room)
                if removed and room.match then publishMatch(room) end
            elseif event == "data" then
                if room.seats[peer] then
                    local id = data:match("^PORTRAIT ([a-z%d]+)$")
                    if id then
                        if not room.match and validPortrait(id) then room.portraits[room.seats[peer]] = id end
                    else
                        receivePick(room, peer, data)
                        receiveAction(room, peer, data)
                    end
                else
                    local key, id, name = data:match("^HELLO " .. protocolVersion .. " (%x+) ([a-z%d]+) ([%x%-]+)$")
                    if key == room.secret and validPortrait(id) then
                        local seat = not room.match and nextSeat(room)
                        if seat then
                            room.seats[peer], room.portraits[seat] = seat, id
                            room.names[seat] = decodePersona(name)
                            announce(room)
                        else
                            room.socket:send(peer, room.match and "BUSY" or "FULL")
                            room.socket:drop(peer)
                        end
                    else
                        room.socket:send(peer, "REJECT")
                        room.socket:drop(peer)
                    end
                end
            end
        elseif room.mode == "join" then
            if event == "connected" then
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
                    room.status = "房间已开始对局。"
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
    if room.mode == "host" and room.match and room.retryMatchAt and os.time() >= room.retryMatchAt then
        publishMatch(room)
    end
    if room.mode == "host" and room.resultDeadline and os.time() >= room.resultDeadline then
        room.resultDeadline = nil
        local ok, reason = rooms.play(room, "continue")
        if not ok then closeMatch(room, reason) end
    end
end

return rooms
