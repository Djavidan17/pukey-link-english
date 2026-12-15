local dll, protocol = ...
package.path = (protocol:match("^(.*[/\\])") or "./") .. "?.lua;" .. package.path
local rooms = assert(loadfile(protocol))()
-- The standalone runner has no game window. The native room-name filter must stay idle.
local native = assert(package.loadlib(dll, "luaopen_phantomnet"))()
assert(native.roomNameDigits(true) == nil and native.roomNameDigits(false) == nil)
assert(not native.pollEscape())
native.captureBack(true)
assert(not native.pollEscape())
native.captureBack(false)
local host = assert(rooms.create(dll))
local guest = assert(rooms.create(dll))
local guest2 = assert(rooms.create(dll))
local guest3 = assert(rooms.create(dll))
local bad = assert(rooms.create(dll))
local blocker = assert(rooms.create(dll))
local occupiedPort = assert(blocker.socket:host("127.0.0.1", 0))
local config = { address = "127.0.0.1", bind = "127.0.0.1", port = occupiedPort, key = "AB00112233445566778899CD" }

assert(rooms.start(host, "host", config))
assert(host.mode == "host", host.status)
assert(host.port ~= occupiedPort, "Host did not switch away from the occupied port")
local guestConfig = { address = config.address, bind = config.bind, port = host.port, key = config.key }
assert(host.status:find(tostring(host.port), 1, true))
local function pump(predicate)
    for _ = 1, 3000 do
        for _, room in ipairs({ host, guest, guest2, guest3, bad }) do rooms.step(room) end
        if predicate() then return end
    end
    error("timed out: " .. host.status .. " | " .. guest.status)
end
rooms.start(bad, "join", { address = config.address, port = guestConfig.port, key = "AAAAAAAABBBBCCCC" })
pump(function() return bad.mode == "idle" end)
assert(host.status:match("1/4"))

for _, room in ipairs({ guest, guest2, guest3 }) do rooms.start(room, "join", guestConfig) end
pump(function() return guest.status:match("4/4") and guest2.status:match("4/4") and guest3.status:match("4/4") end)
assert(host.status:match("4/4"))
assert(rooms.start(host, "host", config))
assert(host.port == guestConfig.port and host.status:match("4/4"))

assert(not rooms.offerSelection(host, 1, { 1, 3 }))
assert(not rooms.offerSelection(host, guest.seat, { 1, 1 }))
local turn = assert(rooms.offerSelection(host, guest.seat, { 3, 1 }))
assert(not rooms.offerSelection(host, guest2.seat, { 1, 2 }))
pump(function() return guest.offer and guest.offer.id == turn end)
assert(table.concat(guest.offer.slots, ",") == "1,3")
assert(not guest2.offer and not guest3.offer)
assert(not rooms.submitSelection(guest, 2))

local function receiveTestFrame(sender, frame)
    local socket = host.socket
    local seen = false
    local senderPeer
    for peer, seat in pairs(host.seats) do if seat == sender.seat then senderPeer = peer; break end end
    assert(senderPeer)
    host.socket = {
        poll = function()
            local event, peer, data = socket:poll()
            if event == "data" and peer == senderPeer and data == frame then seen = true end
            return event, peer, data
        end
    }
    assert(sender.socket:send(sender.hostPeer, frame))
    pump(function() return seen end)
    host.socket = socket
end

receiveTestFrame(guest2, ("PICK %d 1"):format(turn))
assert(not rooms.selectedSlot(host, turn))
receiveTestFrame(guest, ("PICK %d 1"):format(turn - 1))
assert(not rooms.selectedSlot(host, turn))
receiveTestFrame(guest, ("PICK %d 2"):format(turn))
assert(not rooms.selectedSlot(host, turn))
assert(rooms.submitSelection(guest, 3))
assert(not rooms.submitSelection(guest, 1))
receiveTestFrame(guest, ("PICK %d 1"):format(turn))
assert(rooms.selectedSlot(host, turn) == 3)
assert(rooms.finishSelection(host, turn))
pump(function() return guest.offer == nil end)
assert(not rooms.selectedSlot(host, turn))

local nextTurn = assert(rooms.offerSelection(host, guest.seat, { 1 }))
assert(nextTurn > turn)
pump(function() return guest.offer and guest.offer.id == nextTurn end)
receiveTestFrame(guest, ("PICK %d 3"):format(turn))
assert(not rooms.selectedSlot(host, nextTurn))
assert(rooms.submitSelection(guest, 1))
pump(function() return rooms.selectedSlot(host, nextTurn) ~= nil end)
assert(rooms.selectedSlot(host, nextTurn) == 1)
assert(rooms.finishSelection(host, nextTurn))

local departingSeat = guest2.seat
local outstanding = assert(rooms.offerSelection(host, departingSeat, { 1, 2 }))
pump(function() return guest2.offer and guest2.offer.id == outstanding end)
rooms.leave(guest2)
pump(function() return guest.status:match("3/4") and host.status:match("3/4") end)
assert(not host.selection and not rooms.selectedSlot(host, outstanding))
assert(not rooms.offerSelection(host, departingSeat, { 1 }))
local lastTurn = assert(rooms.offerSelection(host, guest3.seat, { 3 }))
pump(function() return guest3.offer and guest3.offer.id == lastTurn end)
rooms.leave(host)
pump(function() return guest.mode == "idle" and guest3.mode == "idle" end)
assert(not guest3.offer)
rooms.leave(blocker)
print("Native sockets: occupied port fallback, four-seat authentication, repeated Host click, pick validation, disconnect cleanup.")
