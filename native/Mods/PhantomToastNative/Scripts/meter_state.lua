local meter = {}

local rolesByCount = {
    [2] = { "near", "far" },
    [3] = { "near", "far", "right" },
    [4] = { "near", "left", "far", "right" }
}
local displayOrder = { "left", "far", "right", "near" }

function meter.seats(view)
    local roles = rolesByCount[#view.players]
    local selfIndex
    for index, player in ipairs(view.players) do
        if player.id == view.selfId then selfIndex = index; break end
    end
    if not roles or not selfIndex then return {} end
    local byRole = {}
    for index, player in ipairs(view.players) do
        local role = roles[(index - selfIndex) % #roles + 1]
        byRole[role] = player
    end
    local ordered = {}
    for _, role in ipairs(displayOrder) do
        local player = byRole[role]
        if player then
            ordered[#ordered + 1] = { player = player, own = player.id == view.selfId,
                heading = player.id == view.selfId and "YOU" or (player.name or ("Guest " .. player.id)) }
        end
    end
    return ordered
end

function meter.interval(gain)
    return math.max(0.026, 0.112 / (1 + gain * 0.043))
end

function meter.new()
    return { values = {}, caps = {}, eliminated = {}, serial = 0 }
end

local function resetFromView(state, view)
    for _, player in ipairs(view.players) do
        state.values[player.id], state.caps[player.id] = player.intox or 0, math.max(1, player.cap or 1)
    end
end

function meter.sync(state, view)
    local last = view.last
    local settling = last and last.round == view.round and last.kind == view.kind and
        (view.phase == "result" or view.phase == "ended")
    -- Keep previous eliminations, but never give away the current result during the count-up.
    for _, player in ipairs(view.players) do
        if player.lives ~= 0 then
            state.eliminated[player.id] = nil
        elseif not player.departed and (not settling or view.resultRevealed) then
            state.eliminated[player.id] = true
        end
    end
    if not settling then
        state.round, state.queue, state.index, state.nextAt, state.lastStep, state.finished = nil, nil, nil, nil, nil, nil
        state.cueSerial = nil
        resetFromView(state, view)
        return
    end
    local key = view.performanceVersion or (last.round .. ":" .. last.kind)
    if key ~= state.round then
        state.round, state.index, state.nextAt, state.lastStep, state.finished = key, 1, nil, nil, nil
        state.cueSerial = nil
        state.queue = {}
        local players = {}
        for _, player in ipairs(view.players) do
            if not player.departed then players[player.id] = true end
        end
        for _, entry in ipairs(last.entries) do
            if players[entry.id] then
                local from = entry.before or state.values[entry.id] or math.max(0, entry.value - entry.delta)
                local to = math.max(0, entry.value)
                state.values[entry.id] = from
                state.caps[entry.id] = math.max(1, state.caps[entry.id] or entry.cap)
                state.queue[#state.queue + 1] = {
                    id = entry.id, before = from, value = to, cap = math.max(1, entry.cap),
                    interval = meter.interval(math.abs(to - from))
                }
            end
        end
    end
    if view.resultRevealed then
        -- The round counts up to the value used for the bust. The next cap arrives after the reveal.
        for _, entry in ipairs(state.queue) do state.values[entry.id] = entry.value end
        for _, player in ipairs(view.players) do
            state.caps[player.id] = math.max(1, player.cap or state.caps[player.id] or 1)
        end
        state.finished = true
    end
    state.active = {}
    for _, player in ipairs(view.players) do
        if not player.departed then state.active[player.id] = true end
    end
end

function meter.step(state, now)
    if not state.queue or state.finished then return false end
    if state.nextAt and now < state.nextAt then return true end
    local entry = state.queue[state.index]
    while entry and not state.active[entry.id] do
        state.index = state.index + 1
        entry = state.queue[state.index]
    end
    if not entry then
        state.finished = true
        return false
    end
    local value = state.values[entry.id]
    state.caps[entry.id] = entry.cap
    if value == entry.value then
        state.index, state.nextAt = state.index + 1, now + 0.13
        return true
    end
    state.lastDelta = value < entry.value and 1 or -1
    state.values[entry.id] = value + state.lastDelta
    state.soundIndex = math.min(9, entry.soundIndex or 0)
    entry.soundIndex = state.soundIndex + 1
    state.serial, state.lastStep = state.serial + 1, now
    state.cueSerial = state.serial
    state.nextAt = now + entry.interval
    return true
end

function meter.kick(state, now)
    local time = state.lastStep and now - state.lastStep or 1
    if time >= 0.13 then return 0 end
    return (state.serial % 2 == 0 and 1 or -1) * (1 - time / 0.13)^2 * math.cos(time * 55)
end

return meter
