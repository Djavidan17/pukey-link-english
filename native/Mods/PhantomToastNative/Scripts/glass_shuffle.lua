-- LS_GlassShuffle uses 24,000 ticks per second. Sample the original three
-- tracks in the table's projected coordinates, interpolating extra landings.
local shuffle = { duration = 28000 / 24000 }
local function ease(x)
    x = math.min(1, math.max(0, x))
    return x * x * (3 - 2 * x)
end
local function hermite(a, b, speedA, speedB, time, duration)
    local t = time / duration
    return a + (b - a) * ease(t) + duration * t * (t - 1) * ((t - 1) * speedA + t * speedB)
end

function shuffle.sample(seconds, from, to, rank)
    local tick = math.min(28000, math.max(0, seconds * 24000))
    -- Left, center and right touch down at ticks 16800, 18300, 20800.
    local drop = 14300 + 3000 * math.min(rank, 0.5) + 5000 * math.max(0, rank - 0.5)
    local lift = ease((tick - 4000) / 4800) - ease((tick - drop) / 2500)
    local brightness = 1 - ease(tick / 8800) + ease((tick - 11200) / 16800)
    local x = from
    if tick > 4000 and tick < 8800 then
        x = hermite(from, 0, 0, -from * 0.001125 / 26, tick - 4000, 4800)
    elseif tick >= 8800 and tick < 12800 then
        x = hermite(0, -to * 3 / 26, -from * 0.001125 / 26, 0, tick - 8800, 4000)
    elseif tick >= 12800 and tick < drop then
        x = hermite(-to * 3 / 26, 0, 0, to * 4.5 / 26 / (drop - 12800), tick - 12800, drop - 12800)
    elseif tick >= drop and tick < drop + 2500 then
        x = hermite(0, to, to * 4.5 / 26 / (drop - 12800), 0, tick - drop, 2500)
    elseif tick >= drop + 2500 then x = to end
    return x, lift, brightness
end

local function reset(screen)
    if not screen.shuffle then return end
    for _, button in ipairs(screen.cups) do
        button.display:SetRenderTranslation({ X = 0, Y = 0 })
        button.image:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = 1 })
    end
    screen.shuffle, screen.redraw, screen.nextCupFrame = nil, true, nil
end

function shuffle.prepare(screen, view, ready, loadStart)
    local key = view.shuffleId
    if screen.shuffle and key ~= screen.shuffled then reset(screen) end
    if not ready or not key or not screen.originalScene or not screen.glass or key == screen.shuffled then return end
    local deal = screen.dealtRound ~= view.round or screen.dealtKind ~= view.kind
    local slots, active = {}, {}
    for index, cup in ipairs(view.cups) do
        slots[cup.id] = cup.slot or index
        if not cup.selectedBy and not cup.broken then active[#active + 1] = cup.id end
    end
    table.sort(active, function(a, b) return slots[a] < slots[b] end)
    local previous = not deal and screen.cupSlots or slots
    screen.cupSlots, screen.dealtRound, screen.dealtKind = slots, view.round, view.kind
    screen.shuffled, screen.hoverGlass, screen.pendingCups = key, nil, {}
    if #active == 0 then return end
    local start, duration
    if deal then
        local ok, asset, length = pcall(loadStart)
        if ok and asset and length and length > 0 then start, duration = asset, length end
    end
    local order = {}
    for i, id in ipairs(active) do
        order[id] = { from = previous[id] or slots[id], to = slots[id],
            rank = #active > 1 and (i - 1) / (#active - 1) or 0.5 }
    end
    screen.shuffle = { started = os.clock(), order = order, count = #view.cups, start = start, intro = duration or 0 }
    screen.log(("Glass shuffle %s · %d available · start %.2fs"):format(key, #active, duration or 0))
end

function shuffle.update(screen, now)
    local state = screen.shuffle
    if not state then return end
    local elapsed = math.max(0, now - state.started)
    local t = elapsed - state.intro
    local beat = t >= 18300 / 24000 and 3 or t >= 16800 / 24000 and 2 or t >= 12800 / 24000 and 1 or 0
    if beat > (state.beat or 0) and t < shuffle.duration then
        state.beat = beat
        local play = screen.originalWidgets and screen.originalWidgets.rewardSound
        if play then pcall(play, "PutGlass") end
    end
    if t >= shuffle.duration then
        screen.log("Glass shuffle ready " .. screen.shuffled)
        reset(screen)
        return
    end
    local center = (state.count + 1) / 2
    for _, button in ipairs(screen.cups) do
        local step = state.order[button.cupId]
        if step and button.display:IsVisible() then
            local point = screen.nativeCupPoints and screen.nativeCupPoints[button.cupId]
            local spacing = point and point.spacing or 112
            local lift = point and point.lift or (button.cupArtHeight or 91) * 1.25
            local x, height, brightness = shuffle.sample(t, step.from - center, step.to - center, step.rank)
            button.display:SetRenderTranslation({ X = (x - step.to + center) * spacing, Y = -height * lift })
            button.image:SetColorAndOpacity({ R = brightness, G = brightness, B = brightness, A = 1 })
        end
    end
end

return shuffle
