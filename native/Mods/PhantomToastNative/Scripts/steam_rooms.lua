local steamRooms = {}
local heartbeat = 3
local requestTimeout = 22
local membershipGrace = 90

function steamRooms.parseCode(text)
    local lobby, key = text:match("^%s*(%d+)%s*%-%s*(%x+)%s*$")
    local id = lobby and #lobby <= 19 and math.tointeger(lobby)
    if not id or id < 1 or #key < 12 or #key > 64 then return nil end
    return id, key:upper()
end

-- Translate a Steam lobby and its reliable messages into the existing room transport events.
function steamRooms.create(api, clock)
    local socket = {}
    local abandoned = {}
    clock = clock or os.time

    function socket:close()
        if self.pending then
            abandoned[#abandoned + 1] = self.pending
            self.pending = nil
        end
        for id in pairs(self.members or {}) do api.close(id) end
        if self.lobby then api.leave(self.lobby) end
        self.lobby, self.owner, self.mode, self.prefix, self.waitForHost = nil, nil, nil, nil, nil
        self.peers, self.members, self.ignored = {}, {}, {}
        self.scanned, self.beat, self.missingSince = nil, nil, nil
    end

    local function start(self, mode, value)
        if self.pending or #abandoned > 0 then return nil, "Waiting for the previous Steam room request to finish" end
        self:close()
        local create = mode == "host"
        local call = create and api.host(value) or (not create and api.join(value))
        if not call then return nil, "Steam couldn't send the room request. Check that Steam is online." end
        local now = clock()
        self.mode = mode
        self.pending = { call = call, creating = create, deadline = now + requestTimeout }
        return true
    end

    function socket:host(size) return start(self, "host", size) end
    function socket:join(id) return start(self, "join", id) end
    function socket:joinable(open)
        if self.lobby and self.mode == "host" then return api.joinable(self.lobby, open) end
    end

    -- Only trust the sender identified by Steam. Slot numbers are reused.
    function socket:identity(slot)
        return self.peers[slot] and self.peers[slot].id
    end

    local function closePeer(self, slot)
        local peer = self.peers[slot]
        if not peer then return end
        api.close(peer.id)
        self.peers[slot] = nil
    end

    function socket:drop(slot)
        local peer = self.peers[slot]
        if not peer then return end
        -- Let an already queued rejection reach the guest before closing its channel.
        self.ignored[peer.id] = clock() + heartbeat
        self.peers[slot] = nil
    end

    function socket:send(slot, payload)
        local peer = self.peers[slot]
        if not peer or not self.members[peer.id] then return nil, "The Steam player disconnected" end
        -- Flush sparse turn actions and their results. Keep batching movement and heartbeats.
        local flush = payload:sub(1, 4) == "ACT " or payload:sub(1, 6) == "MATCH " or
            payload:sub(1, 11) == "RULE_ERROR "
        if not api.send(peer.id, self.prefix .. payload, flush) then return nil, "Steam peer-to-peer send failed" end
        return true
    end

    local function refreshMembers(self, now)
        local owner, list = api.members(self.lobby)
        if not owner then
            if not self.owner then return now >= self.waitForHost and "lost" or nil end
            self.missingSince = self.missingSince or now
            return now - self.missingSince >= membershipGrace and "lost" or nil
        end
        self.missingSince = nil
        if self.owner and self.owner ~= owner then return "lost" end
        self.members = {}
        for _, id in ipairs(list) do self.members[id] = true end
        if self.mode == "join" then
            if not self.owner then
                self.owner = owner
                self.peers[1] = { id = owner }
                self.scanned = nil
                return "connected", 1
            end
        else
            self.owner = owner
            for id in pairs(self.members) do
                if id ~= owner and not self.ignored[id] then api.accept(id) end
            end
        end
        for id, untilTime in pairs(self.ignored) do
            if not self.members[id] then self.ignored[id] = nil; api.close(id)
            elseif now >= untilTime then self.ignored[id] = nil end
        end
    end

    function socket:poll()
        local now = clock()
        for index = #abandoned, 1, -1 do
            local entry = abandoned[index]
            local lobby = api.pollLobby(entry.call, entry.creating)
            if lobby ~= nil or now >= entry.deadline + 20 then
                if lobby then api.leave(lobby) end
                table.remove(abandoned, index)
            end
        end

        if self.pending then
            local pending = self.pending
            local lobby, status = api.pollLobby(pending.call, pending.creating)
            if lobby == nil and now < pending.deadline then return end
            if lobby == nil then self:close(); return "error", 0, "The Steam room request timed out" end
            self.pending = nil
            if not lobby then
                self:close()
                return "error", 0, (pending.creating and "Steam couldn't create the room (%d)" or
                    "Steam couldn't join. The room may be closed or already started (%d)"):format(status or 0)
            end
            self.lobby, self.prefix, self.waitForHost = lobby, tostring(lobby) .. ":", now + requestTimeout
            if pending.creating then return "hosted", 0, lobby end
        end
        if not self.lobby then return end

        if self.scanned ~= now then
            self.scanned = now
            local event, slot = refreshMembers(self, now)
            if event == "lost" then self:close(); return "lost", 0 end
            if event then return event, slot end
        end
        for slot, peer in pairs(self.peers) do
            if not self.members[peer.id] then
                closePeer(self, slot)
                return "closed", slot, peer.id
            end
        end
        if not self.beat or now - self.beat >= heartbeat then
            self.beat = now
            for slot in pairs(self.peers) do self:send(slot, "~") end
        end
        local checkedMembership = false
        for _ = 1, 12 do
            local id, frame = api.receive()
            if not id then return end
            if self.mode == "host" and not self.members[id] and not checkedMembership and
                frame:sub(1, #self.prefix) == self.prefix then
                checkedMembership = true
                if refreshMembers(self, now) == "lost" then self:close(); return "lost", 0 end
            end
            if self.members[id] and not self.ignored[id] and id ~= (self.mode == "host" and self.owner or 0)
                and (self.mode == "host" or id == self.owner) and frame:sub(1, #self.prefix) == self.prefix then
                local data = frame:sub(#self.prefix + 1)
                local slot
                for number, peer in pairs(self.peers) do if peer.id == id then slot = number; break end end
                if not slot and data:sub(1, 6) == "HELLO " then
                    for number = 1, 3 do
                        if not self.peers[number] then
                            slot = number
                            self.peers[slot] = { id = id }
                            break
                        end
                    end
                end
                if slot and data ~= "~" then return "data", slot, data end
            end
        end
    end

    socket:close()
    return socket
end

return steamRooms
