local rooms = {}
local peerArt = require("peer_portraits")
local chat = require("chat")
local maxSlot = 32
local maxTurn = 2147483647
local protocolVersion = "20"
local bar = require("tavern")
local cloud = require("cloud")
local resultTimeout = 36
local turnSeconds = 80
local reconnectSeconds = 180
local actionTypes = {
    ["duel-souls"]=true, ["designate-card"]=true, ["choose-rule"]=true, ["choose-menu"]=true,
    ["lock-in"]=true, ["change-rule"]=true, ["refresh-options"]=true, reroll=true,
    roll = true, direction = true, ["choose-soul"] = true, play = true, ["confirm-cups"] = true, ["skip-trick"] = true,
    ["swap-card"] = true, discard = true, ["discard-cards"] = true, continue = true, ["result-ready"] = true,
    ["performance-ready"] = true
}
local gameModes = {
    party = { label = "酒客 · 常规模式", capacity = 4 },
    fast = { label = "酒客 · 快速模式", capacity = 4 },
    drunk = { label = "酒鬼 · 常规模式", capacity = 4 },
    drunkfast = { label = "酒鬼 · 快速模式", capacity = 4 },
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

function rooms.casual(room)
    local route=room.config and room.config.transport
    return not room.authority and (route=="steam" or route=="relay")
end
function rooms.displayPortrait(room,id)
    if not validPortrait(id) or (portraitIds[id].imported and not rooms.casual(room)) then return "fam" end
    return id
end

-- Remote IDs are opaque. A missing local character pack must not block the roster.
local function validRemotePortrait(id)
    if type(id) ~= "string" or #id > 24 or not id:match("^[a-z][a-z0-9]*$") then return false end
    if id:match("^[ab]%d%d$") then return validPortrait(id) end
    return true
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

-- A local display preference. An empty file always means the live Steam persona.
local function normalizedNickname(text)
    return text:gsub("　", " "):match("^%s*(.-)%s*$")
end

local function nickname(text)
    if type(text)~="string" or not utf8.len(text) or text:find("[%c<>]") then return nil end
    text=normalizedNickname(text)
    if utf8.len(text)<=16 then return text end
end

function rooms.readNickname(root)
    local file=io.open(root.."\\Nickname.txt","rb")
    if not file then return "" end
    local value=file:read(65)
    file:close()
    return nickname(value) or ""
end

function rooms.saveNickname(root,text)
    local value=nickname(text)
    if text == nil then return nil,"昵称保存失败，请检查联机配置目录。" end
    if value == nil and normalizedNickname(text) ~= "" then
        return nil,"昵称最多 16 个字，不能包含换行或尖括号。"
    end
    value=value or ""
    local file=io.open(root.."\\Nickname.txt","wb")
    if file then
        local ok=file:write(value)
        if file:close() and ok then return value end
    end
    return nil,"昵称保存失败，请检查联机配置目录。"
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
    config.transport = config.transport=="lan" and "lan" or "server"
    if config.transport=="lan" and config.address~="127.0.0.1" then
        return nil,"仅允许本机隔离测试。"
    end
    if config.transport=="lan" then config.bind="127.0.0.1" end
    config.scene = config.scene or "original"
    if config.transport ~= "lan" then config.directory = cloud.host end
    for _, key in ipairs({ "cap", "stage", "bout" }) do
        if config[key] then
            config[key] = tonumber(config[key])
            if not positiveInteger(config[key], 500) then return nil, "请检查房间参数 " .. key end
        end
    end
    return config
end

function rooms.create(binary, timingLog)
    if not binary or binary == "" then return nil, "未配置游戏内网络模块" end
    local load, errorMessage = package.loadlib(binary, "luaopen_phantomnet")
    if not load then return nil, tostring(errorMessage) end
    local net = load()
    local socket, socketError = net.new()
    if not socket then return nil, socketError end
    return { mediaNet=net, mediaRoot=os.getenv("PHANTOM_NATIVE_PROFILE"),
        socket = socket, lanSocket = socket, steamFactory = net.steamTransport, runtime = net.rules, persona = net.steamPersona, random = net.randomToken,
        mode = "idle", status = "创建房间，或加入同一网络的房主。", seats = {},
        relayOpen = net.relayOpen, wire=net.wire, protect=net.protect, copyRoomCode = net.copyRoomCode,
        selectionCounter = 0, timingLog = timingLog }
end

local function clearReconnect(room)
    room.turnClock, room.pendingTiming = nil, nil
    for _, hold in pairs(room.holds or {}) do
        room.names[hold.seat], room.portraits[hold.seat] = nil, nil
    end
    room.holds, room.resuming, room.missing = {}, {}, {}
    room.resume, room.leavingUntil, room.joinableRetry = nil, nil, nil
end

function rooms.leave(room)
    peerArt.clear(room)
    room.chat,room.chatReady=nil,nil
    if room.listing then room.listing:close();room.listing=nil end
    room.socket:close()
    room.authority,room.playerId,room.reconnecting,room.beginPending,room.posted,room.listRetry=nil,nil,nil,nil,nil,nil
    room.listLimited=nil
    room.awaitRoster,room.syncAt=nil,nil
    room.quick,room.redirect=nil,nil
    clearReconnect(room)
    bar.reset(room)
    room.mode = "idle"
    room.seats = {}
    room.portraits = {}
    room.names = {}
    room.seat = nil
    room.gameMode = nil
    room.hostPeer = nil
    room.port = nil
    room.code = nil
    room.relayCode,room.encrypted = nil,nil
    room.secret = nil
    room.handshakeDeadline = nil
    room.selectionCounter = 0
    room.selection = nil
    room.offer = nil
    room.peerViews,room.wireView={},nil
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
    return room.gameMode == "duel" and room.seat == (room.hostGuest and 2 or 1) and "fam" or "patron"
end

local function nextSeat(room)
    local occupied = {}
    for _, seat in pairs(room.seats) do occupied[seat] = true end
    for seat = 2, gameModes[room.gameMode].capacity do
        if not occupied[seat] then return seat end
    end
end

-- The authority sends an absolute vote mask with each roster. Never accept a peer's
-- claimed seat or a vote count from the wire. A vacant seat cannot retain a vote.
local function quickRoster(room,count,mask)
    local q=room.quick or {}
    q.count,q.mask,q.votes=count,mask,0
    for i=0,3 do q.votes=q.votes+((mask>>i)&1) end
    q.voted=(mask & (1 << (room.seat-1)))~=0
    room.quick=q
end

local function announce(room)
    local number = rooms.playerCount(room)
    local suffix=room.gameMode=="duel" and (room.hostGuest and " D2" or " D1") or ""
    if room.quick and not room.match then
        quickRoster(room,number,number>1 and room.quick.mask or 0)
        suffix=" Q"..room.quick.mask
    end
    local rules = gameModes[room.gameMode]
    for peer, seat in pairs(room.seats) do
        -- publishMatch sends READY together with the private resume snapshot.
        if not room.resuming[peer] then
            room.socket:send(peer, ("READY %s %s %d %d%s"):format(protocolVersion, room.gameMode, number, seat, suffix))
        end
    end
    room.status = (room.code or room.relayCode) and ("%s\n%d/%d 在席 · %s"):format(
        rules.label, number, rules.capacity, room.relayCode and "云中继" or "Steam") or
        ("%s\n%d/%d 在席 · 端口 %d"):format(rules.label, number, rules.capacity, room.port)
end

local function updateAdmission(room)
    if room.mode ~= "host" or not (room.code or room.relayCode) then return end
    local open = not room.match or next(room.holds) ~= nil
    room.joinableRetry = nil
    if not room.socket:joinable(open) then room.joinableRetry = os.time() + 2 end
end

function rooms.reconnectNotice(room)
    local seats, now = {}, os.time()
    if room.reconnecting then return "正在自动重连…" end
    for seat = 1, 4 do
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

local function beginRelay(room, mode, gameMode, key, reason,cipher)
    local cfg = room.config
    if not cfg.directory or not room.relayOpen then
        return nil, reason or "云中继不可用。"
    end
    if reason and room.timingLog then room.timingLog("Steam creation failed, trying relay: "..reason) end
    local socket, problem = cloud.open(room,"C",key and ("C20-"..key))
    if not socket then return nil,problem end
    socket.cipherKey=cipher
    -- Only the current attempt uses the relay. Leave the persistent preference untouched.
    local active = {}
    for k,v in pairs(cfg) do active[k]=v end
    active.transport = "relay"
    room.config, room.socket, room.mode, room.gameMode = active, socket, mode, gameMode
    room.secret, room.relayCode = key, key and (cipher and ("E20-"..key.."-"..cipher) or ("C20-"..key))
    room.status = key and "正在加入云中继房间……" or "Steam 建房失败，正在连接云中继……"
    return true
end

function rooms.start(room, mode, config, gameMode, portrait, code, creation)
    if mode == "host" then
        gameMode = gameMode or "party"
        if not gameModes[gameMode] then return nil, "无法识别房间玩法" end
    end
    if mode=="host" and gameMode=="duel" and config.transport~="steam" and config.transport~="lan" then
        return nil,"梵·醺儿模式请使用娱乐场 Steam 双人房。"
    end
    local previous = room.config
    if mode == "host" and room.mode == "host" and previous.transport == "relay" and
        config.transport == "steam" and room.gameMode == gameMode then
        return rooms.setPortrait(room, portrait or room.portrait)
    end
    if room.mode == mode and (mode ~= "host" or room.gameMode == gameMode) and
        previous.transport == config.transport and room.inputCode == code and
        previous.port == config.port and previous.key == config.key and
        previous.address == config.address and previous.bind == config.bind then
        return rooms.setPortrait(room, portrait or room.portrait)
    end
    rooms.leave(room)
    room.hostGuest=mode=="host" and gameMode=="duel" and creation and creation.hostGuest or false
    room.duelReady,room.duelCoins=nil,{ guest=0, femme=0 }
    if mode=="host" and creation then
        local kind=creation.roomType
        if not (kind=="public" and config.transport=="server" or
            (kind=="casual" or kind=="private") and config.transport=="steam" or kind=="private" and gameMode=="duel" and config.transport=="lan") then
            return nil,"房间类型与分区不匹配。"
        end
        if creation.quick then
            if kind=="private" or gameMode~="party" then return nil,"快速房间仅支持公开或休闲常规模式。" end
            room.quick={count=1,mask=0,votes=0}
        end
        room.roomType,room.roomName=kind,room.quick and "快速房间" or creation.name
        room.public,room.wantPublic=kind~="private",kind~="private"
    end
    room.portrait = (gameMode == "duel" and mode == "host" and not room.hostGuest) and "fam" or
        (validPortrait(portrait) and portrait or "fam")
    room.config, room.inputCode, room.secret = config, code, config.key
    if config.transport=="server" then
        local route,invite=cloud.parse(code)
        if mode=="host" or route=="A" then
            if gameMode=="duel" then return nil,"梵·醺儿模式请使用娱乐场 Steam 双人房。" end
            room.authority,room.mode,room.gameMode,room.awaitRoster=true,mode,gameMode,true
            room.portrait=rooms.displayPortrait(room,room.portrait)
            local socket,problem=cloud.open(room,"A",invite)
            if not socket then rooms.leave(room);return nil,problem end
            room.socket,room.hostPeer,room.relayCode=socket,1,invite
            room.status=mode=="host" and "正在创建公开房…" or "正在加入公开房…"
            return true
        end
        if mode=="join" and not require("steam_rooms").parseCode(code or "") and route~="C" then return nil,"请输入完整的房间码。" end
        local opt={}
        for k,v in pairs(config) do opt[k]=v end
        opt.transport="steam"
        config,room.config=opt,opt
    end
    if config.transport == "steam" then
        local steam = require("steam_rooms")
        if mode == "host" then
            room.secret = room.random()
            if not room.secret then return nil, "无法生成安全房间码" end
        end
        local lobby, key
        if mode == "join" then
            local route,relayKey,cipher = cloud.parse(code)
            if route=="C" then
                if not room.steamSocket and not (room.steamFactory and room.steamFactory()) then return nil,"休闲模式需登录 Steam。" end
                return beginRelay(room,mode,nil,relayKey:sub(5),nil,cipher)
            end
            lobby, key = steam.parseCode(code or "")
            if not lobby then return nil, "请输入完整的房间码。" end
            room.secret = key
        end
        if not room.steamSocket then
            room.steamAPI = room.steamFactory and room.steamFactory()
            if not room.steamAPI then
                local unavailable = "Steam 联机不可用，请确认 Steam 已在线。"
                return nil,unavailable
            end
            room.steamSocket = steam.create(room.steamAPI)
        end
        room.socket = room.steamSocket
        local ok, reason
        if mode == "host" then ok, reason = room.socket:host(gameModes[gameMode].capacity)
        else ok, reason = room.socket:join(lobby) end
        if not ok and mode == "host" and gameMode~="duel" then return beginRelay(room,mode,gameMode,nil,reason) end
        if not ok then return nil, reason end
        room.mode, room.gameMode = mode, gameMode
        room.status = mode == "host" and "正在创建 Steam 房间……" or "正在加入 Steam 房间……"
        return true
    end
    room.portrait=rooms.displayPortrait(room,room.portrait)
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
    return { copyCode = steam or room.relayCode ~= nil, invite = steam, outfit = true, leave = true, begin = true }
end

function rooms.invite(room)
    local code = room and (room.code or room.share)
    if not code or not room.seat or room.match or room.view then return false end
    if room.mode == "host" and rooms.playerCount(room) >= gameModes[room.gameMode].capacity then return false, "房间已满。" end
    if room.steamAPI and room.steamAPI.invite and room.steamAPI.invite("+phantom_join " .. code) then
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
    if room and room.relayCode and room.seat then
        return room.copyRoomCode and room.copyRoomCode(room.relayCode)
    end
    local code = room and (room.code or room.share)
    return room and room.seat and code and room.steamAPI and room.steamAPI.copyCode(code)
end

local function canSwapRole(room)
    return room.gameMode=="duel" and room.seat and not room.authority and not room.match
        and not room.view and not room.beginPending and not room.reconnecting
end

local function assignDuelRole(room,hostGuest)
    if room.hostGuest==hostGuest then return end
    room.hostGuest=hostGuest
    -- Balances are stored by role between games, but belong to the same players.
    local coins=room.duelCoins
    if coins then coins.guest,coins.femme=coins.femme,coins.guest end
    room.duelReady=nil
    announce(room)
end

function rooms.swapRole(room)
    if not canSwapRole(room) then return nil,"仅可在酒馆等待时切换身份。" end
    if room.mode=="host" then
        assignDuelRole(room,not room.hostGuest)
        return true
    elseif room.mode=="join" and room.hostPeer then
        -- Absolute assignment keeps simultaneous clicks from undoing one another.
        return room.socket:send(room.hostPeer,room.hostGuest and "DUEL_ROLE D1" or "DUEL_ROLE D2")
    end
    return nil,"请等待房间连接。"
end

function rooms.setPortrait(room, id)
    if room.gameMode == "duel" and rooms.role(room) == "fam" then
        room.portrait = "fam"
        room.portraits[room.seat or 1] = "fam"
        if id == "fam" then return true end
        return nil, "梵·醺儿模式固定使用梵·醺儿立绘。"
    end
    if room.view or room.match or rooms.displayPortrait(room,id)~=id then return nil, "当前无法更换立绘" end
    if room.portrait == id then return true end
    if (room.authority or room.mode == "join") and room.hostPeer then
        local ok, reason = room.socket:send(room.hostPeer, "PORTRAIT " .. id)
        if not ok then return nil, reason end
    elseif room.mode == "host" then
        room.portraits[1] = id
    end
    room.portrait = id
    return true
end

local function closeMatch(room, message)
    if room.mode == "host" and not room.authority then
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
    room.duelCoins=nil
    if room.quick then room.quick.mask=room.quick.mask & ~(1 << (seat-1)) end
    bar.depart(room,seat)
    room.lastRoster, room.lastPositions = nil, nil
    room.walkers[seat], room.walkRate[seat] = nil, nil
    room.names[seat], room.portraits[seat], room.missing[seat] = nil, nil, nil
    if room.match then
        local version, reason = room.match:call("disconnect", seat)
        if not version then closeMatch(room, reason); return nil, reason end
    end
    return true
end

local function removePeer(room, peer, steamId)
    local seat = room.seats[peer]
    room.peerViews[peer]=nil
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
-- can all change a snapshot without resetting the turn deadline.
local function syncTurn(room, view)
    local key = view.shuffleId
    if not key then
        room.turnClock = nil
    elseif not room.turnClock or room.turnClock.key ~= key then
        room.turnClock = { key = key, seat = view.active }
    end
end

-- Integer milliseconds avoid rounding the initial count up by one.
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
    clock.nextSync = now + (remainingMs(clock,now)<=10000 and 1000 or 5000)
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
    if room.mode == "host" and not room.authority then return startClock(room, room.seat, key) end
    local now = os.clock()
    if clock.nextReport and now < clock.nextReport then return end
    clock.reportDelay=math.min(8,(clock.reportDelay or .5)*2)
    clock.nextReport = now + clock.reportDelay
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
    local compact=room.config.transport=="relay" or room.config.transport=="steam"
    for peer, seat in pairs(room.seats) do
        local view, errorMessage = room.match:call("view", seat)
        if not view then closeMatch(room, errorMessage); return nil, errorMessage end
        if extra ~= "" then view = "{" .. extra .. view:sub(2) end
        local resume = room.resuming[peer]
        local ready = not resume or room.socket:send(peer, ("READY %s %s %d %d%s"):format(
            protocolVersion, room.gameMode, rooms.playerCount(room), seat,room.gameMode=="duel" and (room.hostGuest and " D2" or " D1") or ""))
        local payload=view
        if compact then
            payload=room.wire(resume and 4 or 3,room.peerViews[peer] or "",view)
                or room.wire(3,"",view)
            if not payload then
                local reason = #view > 16384 and "对局消息超出限制。" or "对局数据编码失败，请确认双方使用同一开发版。"
                closeMatch(room, reason)
                return nil, reason
            end
        end
        if ready and room.socket:send(peer, (resume and "RESUME " or "MATCH ") .. payload) then
            if compact then room.peerViews[peer]=view end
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

function rooms.quickReady(room)
    local q=room.quick
    return q and q.count>=2 and (q.count==4 or q.votes==q.count)
end

local function vote(room,seat)
    local q=room.quick
    if not q or q.count<2 or room.match or room.view then return end
    local mask=q.mask | (1 << (seat-1))
    if mask~=q.mask then q.mask=mask;announce(room) end
    return true
end

function rooms.voteQuick(room)
    local q=room.quick
    if not q or not room.seat or q.count<2 or room.view or q.voted or rooms.quickReady(room) then return end
    if room.authority or room.mode=="join" then
        return room.socket:send(room.hostPeer,"VOTE")
    end
    return vote(room,room.seat)
end

function rooms.beginMatch(room, rulesPath, settings)
    if room.quick and (room.authority or not rooms.quickReady(room)) then
        return nil,"正在等待其他玩家。"
    end
    if room.mode ~= "host" or room.match or rooms.playerCount(room) < 2 then
        return nil, "需要至少两名玩家才能开始对局"
    end
    if room.authority then
        if room.view or room.beginPending then return nil,"正在等待服务器开局。" end
        local ok,reason=room.socket:send(1,"BEGIN")
        room.beginPending=ok
        return ok,reason
    end
    if room.gameMode=="duel" and not room.seats[room.duelReady] then return nil,"等待对方确认梵·醺儿模式，请确保双方使用同一开发版。" end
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
        local duel=""
        if room.gameMode=="duel" then
            local isGuest = (seat==1 and room.hostGuest==true) or (seat~=1 and room.hostGuest~=true)
            local balance = room.duelCoins and (isGuest and room.duelCoins.guest or room.duelCoins.femme) or 0
            duel = ('"guest":%s,"coins":%d,'):format(tostring(isGuest), balance)
        end
        roster[index] = ('{"id":%d,%s"portrait":"%s","name":%s}'):format(seat,duel,room.portraits[seat] or "fam",jsonName)
    end
    local started, startError = runtime:call("start", room.gameMode, "[" .. table.concat(roster, ",") .. "]",
        settings.cap, settings.stage, settings.bout)
    if not started then return nil, startError end
    room.peerViews={}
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

local measured = { play = true, ["swap-card"] = true, ["confirm-cups"] = true }

-- Starts at dispatch, after the local glove delay. A newer snapshot is an
-- observation of progress, not an acknowledgement or a raw network ping.
local function finishTiming(room, result)
    local pending = room.pendingTiming
    if not pending then return end
    room.pendingTiming = nil
    room.timingLog(("Input timing guest %s rev=%d %s=%dms"):format(
        pending.kind, pending.revision, result, turnTimeMs() - pending.sent))
end

local function applyAction(room, seat, revision, kind, subject, target)
    if room.match and expireTurn(room) then return nil, "行动超时，已自动选杯。" end
    if not room.match or not actionTypes[kind] then return nil, "当前无法执行该操作" end
    local start = room.timingLog and measured[kind] and turnTimeMs()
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
    local ok, reason = publishMatch(room)
    if start and ok then
        room.timingLog(("Input timing host %s seat=%d rev=%d process=%dms"):format(
            kind, seat, revision, turnTimeMs() - start))
    end
    return ok, reason
end

function rooms.play(room, kind, subject, target)
    if not room.view or not actionTypes[kind] or
        (subject ~= nil and math.type(subject) ~= "integer") or (target ~= nil and math.type(target) ~= "integer") then
        return nil, "当前无法执行该操作"
    end
    local revision = room.view.version
    room.matchError = nil
    if room.mode == "host" and not room.authority then return applyAction(room, room.seat, revision, kind, subject, target) end
    local start = room.timingLog and measured[kind] and turnTimeMs()
    local ok, reason = room.socket:send(room.hostPeer,
        ("ACT %d %s %d %d"):format(revision, kind, subject or 0, target or 0))
    if ok and start then room.pendingTiming = { kind = kind, revision = revision, sent = start } end
    return ok, reason
end

function rooms.returnToLobby(room)
    if room.quick and room.view and room.view.phase=="ended" then
        rooms.leave(room)
        return
    end
    if room.authority then
        if room.mode=="host" and room.view and room.view.phase=="ended" then
            room.socket:send(1,"FINISH")
        else rooms.leave(room) end
        return
    end
    if room.mode == "host" and room.view and room.view.phase == "ended" then
        if room.gameMode=="duel" and rooms.playerCount(room)==2 and room.view.coinBalances then
            room.duelCoins = {
                guest = room.view.coinBalances.guest or 0,
                femme = room.view.coinBalances.femme or 0
            }
        end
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
        if not room.authority and (room.config.transport=="relay" or room.config.transport=="steam") then
            payload=room.wire(1,room.wireView or "",payload)
            if not payload then
                if not room.syncAt or room.syncAt<os.time() then room.socket:send(1,"SYNC");room.syncAt=os.time()+2 end
                return
            end
            room.wireView=payload
        end
        if not room.decoder then room.decoder = room.runtime() end
        local view = room.decoder and room.decoder:decode(payload)
        if type(view) == "table" and view.selfId == room.seat and positiveInteger(view.version, maxTurn) then
            if room.view and view.version < room.view.version then return end
            -- Server rooms update disconnects separately via WAIT. A normal
            -- MATCH patch must not clear another player's pending reconnect.
            if not room.authority then
                room.missing = {}
                for seat, seconds in pairs(view.waitingSeats or {}) do
                    local id = tonumber(seat)
                    if positiveInteger(id, 4) and positiveInteger(seconds, reconnectSeconds) then
                        room.missing[id] = os.time() + seconds
                    end
                end
            end
            if resume then
                local queue = view.trickQueue or {}
                room.resume = { lastTrick = queue[#queue] and queue[#queue].sequence or 0,
                    performance = view.performanceVersion, round = view.round, kind = view.kind }
            end
            if resume then room.pendingTiming = nil
            elseif room.pendingTiming and view.version > room.pendingTiming.revision then
                finishTiming(room, "nextView")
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
        if reason then finishTiming(room, "error"); room.matchError = reason end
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
    if #data > 370 then return end
    local key, portrait, name = data:match("^HELLO " .. protocolVersion .. " (%x+) ([a-z%d]+) ([%x%-]+)$")
    local steamId = room.code and room.socket:identity(peer)
    local hold = steamId and room.holds[steamId]
    local existing = room.seats[peer]
    local publicEntry = not room.match and room.public and room.roomType~="private" and
        ((room.publicPass and key == room.publicPass) or (room.config.transport=="relay" and key and #key==40))
    if (key ~= room.secret and not publicEntry) or not validRemotePortrait(portrait) then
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
        room.socket:send(peer,"CHAT1")
        return
    elseif existing then return
    else
        local seat = not room.match and nextSeat(room)
        if seat then
            room.seats[peer], room.portraits[seat] = seat, portrait
            room.names[seat] = decodePersona(name)
            room.lastRoster = nil
            if room.code then room.socket:send(peer, "SHARE " .. room.code) end
            announce(room)
            room.socket:send(peer,"CHAT1")
            return
        end
        room.socket:send(peer, room.match and "BUSY" or "FULL")
    end
    room.socket:drop(peer)
end

local function readyFrame(data,peer)
    local mode,count,seat,suffix=data:match("^READY "..protocolVersion.." (%a+) ([1-4]) ([1-4])(.*)$")
    if not mode or peer and (count=="1" or seat=="1") then return end
    if mode=="duel" and (suffix==" D1" or suffix==" D2") then return mode,count,seat,nil,suffix==" D2" end
    if suffix=="" then return mode,count,seat end
    local mask=tonumber((suffix:match("^ Q(%d%d?)$")))
    if mask and mask<=15 then return mode,count,seat,mask end
end

local function serverStep(room)
    for _=1,16 do
        local event,_,data=room.socket:poll()
        if not event then break end
        if event=="error" then
            rooms.leave(room);room.status=data;return
        end
        local mode,count,seat,mask=readyFrame(data)
        if chat.receive(room,data) then -- out-of-band, never clear beginPending
        elseif mode and gameModes[mode] and mode~="duel" then
            room.gameMode,room.seat,room.hostPeer=mode,tonumber(seat),1
            room.mode=seat=="1" and "host" or "join"
            if mask then quickRoster(room,tonumber(count),mask) end
            room.status="公开房 · "..count.."/4 在席"
        elseif data:sub(1,4)=="SIP " then
            bar.snapshot(room,data)
        elseif data:sub(1,4)=="BAR " or data:sub(1,2)=="W " then
            bar.receive(room,data,decodePersona,validRemotePortrait)
            if room.portraits[room.seat] then room.awaitRoster=nil end
            if room.mode=="host" and room.wantPublic~=nil then room.public=room.wantPublic end
            room.seats={}
            for i=2,4 do if room.portraits[i] then room.seats[i]=i end end
        elseif data:sub(1,4)=="WAIT" then
            room.missing={}
            for id,n in data:gmatch(" ([1-4]):(%d+)") do room.missing[tonumber(id)]=os.time()+tonumber(n) end
        else
            if data:sub(1,6)~="CLOCK " then room.beginPending=nil end
            receiveMatch(room,data)
            if room.view then room.awaitRoster=nil end
        end
    end
    if not room.awaitRoster then bar.tick(room,os.clock(),encodePersona) end
end

function rooms.step(room)
    if room.authority then return serverStep(room) end
    if room.steamSocket and room.socket ~= room.steamSocket then room.steamSocket:poll() end
    if room.mode == "host" and next(room.holds) then expireHolds(room) end
    if room.joinableRetry and os.time() >= room.joinableRetry then updateAdmission(room) end
    if room.leavingUntil and os.time() >= room.leavingUntil then rooms.leave(room) end
    for _ = 1, 12 do
        local event, peer, data = room.socket:poll()
        if not event then break end
        if event=="data" and data:sub(1,5)=="ART1 " then
            peerArt.receive(room,peer,data)
        elseif (event == "error" or event == "lost") and room.mode == "host" and
            room.config.transport == "steam" and room.gameMode~="duel" and not room.seat and not room.code then
            -- Steam may still complete a timed-out request. The abandoned lobby is
            -- drained by steamSocket:poll(), independently of the relay.
            room.socket:close()
            local ok,reason=beginRelay(room,"host",room.gameMode,nil,data or "Steam 建房失败。")
            if not ok then rooms.leave(room); room.status=reason end
        elseif event == "error" or event == "lost" then
            local notice = data or (room.mode == "join" and "房主已离开，房间已解散。" or "Steam 房间连接已断开。")
            rooms.leave(room)
            room.status = notice
        elseif room.mode == "host" then
            if event == "hosted" then
                if room.config.transport=="relay" then
                    room.secret,room.relayCode=data,room.encrypted and ("E20-"..data.."-"..room.socket.cipherKey) or ("C20-"..data)
                else room.code = tostring(data) .. "-" .. room.secret end
                registerHost(room)
            elseif event == "closed" and room.seats[peer] then
                if room.duelReady==peer then room.duelReady=nil end
                peerArt.drop(room,peer)
                local removed = removePeer(room, peer, room.code and data)
                announce(room)
                if removed and room.match then publishMatch(room) end
            elseif event == "data" then
                if not room.seats[peer] or data:sub(1, 6) == "HELLO " then
                    if room.duelReady==peer then room.duelReady=nil end
                    receiveHello(room, peer, data)
                elseif data=="DUEL_READY" and room.gameMode=="duel" then
                    room.duelReady=peer
                elseif (data=="DUEL_ROLE D1" or data=="DUEL_ROLE D2") and room.seats[peer]==2 and canSwapRole(room) then
                    assignDuelRole(room,data=="DUEL_ROLE D2")
                elseif data:sub(1,4)=="SAY " then
                    chat.forward(room,room.seats[peer],data:sub(5))
                elseif data=="VOTE" then
                    vote(room,room.seats[peer])
                elseif not room.match and data:sub(1,4)=="SIP " then
                    bar.service(room,peer,data)
                elseif not room.match and data:sub(1,2) == "W " then
                    bar.input(room,peer,data,os.clock())
                elseif room.match and data=="SYNC" and room.peerViews[peer] then
                    local full=room.wire(4,"",room.peerViews[peer])
                    if full then room.socket:send(peer,"RESUME "..full) end
                elseif data:sub(1, 7) == "LANDED " then
                    startClock(room, room.seats[peer], data:sub(8))
                elseif data == "LEAVE" and room.code then
                    peerArt.drop(room,peer)
                    room.socket:send(peer, "LEFT")
                    room.socket:drop(peer)
                    local removed = removePeer(room, peer)
                    announce(room)
                    if removed and room.match then publishMatch(room) end
                else
                    local id = data:match("^PORTRAIT ([a-z%d]+)$")
                    if id then
                        if not room.match and validRemotePortrait(id) then room.portraits[room.seats[peer]] = id end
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
                elseif room.config.transport == "steam" or room.config.transport == "relay" then
                    room.handshakeDeadline = os.time() + 22
                end
            elseif event == "data" then
                local gameMode, players, seat, mask, hostGuest = readyFrame(data,true)
                local rules = gameModes[gameMode]
                if peer==room.hostPeer and chat.receive(room,data) then
                elseif rules and tonumber(seat) <= rules.capacity and tonumber(players) <= rules.capacity then
                    if gameMode=="duel" and hostGuest~=nil then
                        room.hostGuest=hostGuest
                        room.socket:send(peer,"DUEL_READY")
                    end
                    room.gameMode = gameMode
                    room.seat = tonumber(seat)
                    if mask then quickRoster(room,tonumber(players),mask) end
                    room.handshakeDeadline = nil
                    room.status = ("%s\n席位 %s · %s/%d 在席"):format(
                        gameMode == "duel" and (room.hostGuest and "1v1 · 梵·醺儿" or "1v1 · 酒客") or rules.label, seat, players, rules.capacity)
                elseif data:sub(1,6) == "SHARE " and not room.view and room.config.transport == "steam" then
                    local code = data:sub(7)
                    if require("steam_rooms").parseCode(code) == room.socket.lobby then room.share = code end
                elseif data:sub(1,4)=="SIP " then
                    bar.snapshot(room,data)
                elseif data:sub(1,4) == "BAR " or data:sub(1,2) == "W " then
                    bar.receive(room,data,decodePersona,validRemotePortrait)
                elseif data == "REJECT" then
                    rooms.leave(room)
                    room.status = "房间口令或版本不匹配。"
                elseif data == "FULL" then
                    rooms.leave(room)
                    room.status = "房间已满。"
                elseif data == "BUSY" then
                    rooms.leave(room)
                    room.status = room.config.transport=="relay" and "该房间已开局。" or
                        "对局已开始，仅原 Steam 账号可在保留时间内重连。"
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
    bar.tick(room,os.clock(),encodePersona)
    peerArt.tick(room)
    if room.handshakeDeadline and os.time() >= room.handshakeDeadline then
        rooms.leave(room)
        room.status = room.config.transport=="relay" and "中继已连接，但房主没有响应。" or
            "房主没有响应。请检查房间码和双方的 Steam 连接。"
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

