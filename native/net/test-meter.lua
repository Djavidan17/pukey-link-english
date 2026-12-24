local source = ...
package.path = (source:match("^(.*[/\\])") or "./") .. "?.lua;" .. package.path
local meter = assert(loadfile(source))()

local players = {}
for id = 1, 4 do players[id] = { id = id, name = "Player " .. id, intox = id * 2, cap = 41 } end
local view = { selfId = 2, players = players, phase = "act", round = 1, kind = "normal" }
local seats = meter.seats(view)
assert(seats[1].heading == "Player 3" and seats[1].player.id == 3)
assert(seats[2].heading == "Player 4" and seats[2].player.id == 4)
assert(seats[3].heading == "Player 1" and seats[3].player.id == 1)
assert(seats[4].heading == "YOU" and seats[4].player.id == 2)
assert(meter.interval(23) < meter.interval(4))

local state = meter.new()
meter.sync(state, view)
view.phase, view.performanceVersion, view.resultRevealed = "result", 41, false
players[2].intox = 0 -- The engine has already spent a life and reset the counter.
view.last = { round = 1, kind = "normal", entries = {
    { id = 3, before = 6, value = 8, cap = 41, delta = 2 },
    { id = 2, before = 4, value = 44, cap = 41, delta = 40 },
    { id = 4, before = 8, value = 7, cap = 41, delta = -1 },
    { id = 1, before = 2, value = 2, cap = 41, delta = 0 }
} }
meter.sync(state, view)
local updates = {}
local time = 0
while meter.step(state, time) do
    if state.serial > #updates then
        local entry = state.queue[state.index]
        updates[#updates + 1] = { id = entry.id, score = state.values[entry.id],
            direction = state.lastDelta, pitch = state.soundIndex }
        assert(state.cueSerial == state.serial, "Each visible step plays one count cue")
        assert(meter.kick(state, time) ~= 0)
    end
    time = time + .005
    assert(time < 10)
end
assert(#updates == 43)
assert(updates[1].id == 3 and updates[1].score == 7 and updates[1].direction == 1)
assert(updates[2].id == 3 and updates[2].score == 8)
assert(updates[3].id == 2 and updates[3].score == 5)
assert(updates[42].id == 2 and updates[42].score == 44)
assert(updates[43].id == 4 and updates[43].score == 7 and updates[43].direction == -1)
assert(updates[1].pitch == 0 and updates[2].pitch == 1 and updates[3].pitch == 0)
assert(updates[42].pitch == 9 and updates[43].pitch == 0)
assert(state.values[2] == 44)
players[1].cap, players[2].cap = 45, 38
view.resultRevealed = true
meter.sync(state, view)
assert(state.caps[1] == 45 and state.caps[2] == 38 and state.values[2] == 44)
view.phase, view.round = "act", 2
meter.sync(state, view)
assert(state.values[2] == 0)

view.phase, view.round, view.resultRevealed = "result", 1, true
meter.sync(state, view)
assert(state.values[2] == 44 and not meter.step(state, time))

local board = require("world_meter")
local swatches={}
for id=1,4 do
    local color=board.nameColor(4,id,false)
    assert(color.A==1 and color==board.nameColor(3,id,true))
    for _,old in ipairs(swatches) do
        assert(color.R~=old.R or color.G~=old.G or color.B~=old.B)
    end
    swatches[id]=color
end
for id=1,4 do
    assert(board.nameColor(2,id,true)==swatches[1])
    assert(board.nameColor(2,id,false)==swatches[2])
end
local models = require("meter_meshes")
for _, count in ipairs({ 3, 4 }) do
    local model = models[count]
    local left, right = (model.menuCenter or 0) - model.menuHalf, (model.menuCenter or 0) + model.menuHalf
    assert(#model.lanes == count)
    local leftHalf, rightHalf = false, false
    for offset = 1, #model.indices, 3 do
        local a, b, c = model.verts[model.indices[offset]+1], model.verts[model.indices[offset+1]+1],
            model.verts[model.indices[offset+2]+1]
        if math.max(a[2],b[2],c[2]) < -0.5 then
            local lo, hi = math.min(a[1],b[1],c[1]), math.max(a[1],b[1],c[1])
            local center = model.menuCenter or 0
            if lo < left and math.abs(hi-center) < 0.001 then leftHalf = true end
            if hi > right and math.abs(lo-center) < 0.001 then rightHalf = true end
            for _, v in ipairs({ a,b,c }) do
                if v[1] > left and v[1] < right and math.abs(v[3]) < 18 then
                    assert(v[2] >= -2.05, "An interior rail protrudes through the drink menu")
                end
            end
        end
    end
    assert(leftHalf and rightHalf, "Both halves of the original rear panel must meet at the menu center")
end
function FName(value) return value end
local component = {
    SetMaterial = function(self, slot, material) assert(slot == 0); self.material = material end,
    SetCustomPrimitiveDataFloat = function(self, slot, height) assert(slot == 0); self.height = height end,
    SetVisibility = function(self, visible) self.visible = visible end
}
local bubbles = {
    SetVariableFloat = function(self, name, value) self[name] = value end,
    SetVisibility = component.SetVisibility,
    Activate = function(self) self.active = true end,
    Deactivate = function(self) self.active = false end
}
local actor = { K2_SetActorLocationAndRotation = function() end, SetActorHiddenInGame = function() end }
local object = { actor = actor, amount = 0, location = { X = 0, Y = 0, Z = 0 },
    rotation = { Pitch = 0, Yaw = 0, Roll = 0 }, scale = { X = 1, Y = 1, Z = 1 },
    count = 2, materials = { liquidOffset = { X = -20, Y = 1, Z = -19.5 }, playerLiquid = {} },
    model = { edge = 24, lanes = { { -8.4, -20 } }, menuHalf = 15 },
    gauges = { { component = component, bubbles = bubbles, bubbleBase = 0 } } }
local camera = { GetCameraLocation = function() return { X = 0, Y = 150, Z = 30 } end }
local function project(point) return { x = 960 + 5 * point.X, y = 540 - 5 * point.Z } end
local function render(now, cap, value, kick)
    return board.frame(object, camera, project, function(value) return value ~= nil end,
        { { player = { id = 1 }, own = true, heading = "YOU" } }, { values = { value }, caps = { cap } }, false, false, kick or 0, now)
end
assert(not render(0, 40, 0).gauges and not component.visible and not bubbles.visible)
render(1, 40, 20)
render(1.07, 40, 20)
assert(component.height > 0 and component.height < 39.47 * .5)
render(1.2, 40, 20)
assert(component.visible and component.material == object.materials.playerLiquid and component.height == 39.47 * .5)
assert(bubbles.visible and bubbles.active and bubbles["User.SurfaceHeight"] == 39.47 * .5)
for _, count in ipairs({2, 3, 4}) do
    object.count = count
    local idle = render(1.3, 40, 20).lanes[1].area
    local kick = render(1.4, 40, 20, .85).lanes[1].area
    assert(kick.width == idle.width and kick.height == idle.height and kick.x == idle.x and kick.y == idle.y)
end
render(2, 50, 20)
render(2.2, 50, 20)
assert(component.visible and component.height == 39.47 * .4)
render(3, 40, 100)
render(3.2, 40, 100)
assert(component.height == 39.47 and bubbles["User.SurfaceHeight"] == 39.47)
render(4, 40, 0)
render(4.2, 40, 0)
assert(component.height == 0 and not component.visible and not bubbles.visible and not bubbles.active)
local idle = render(5, 40, 0).lanes[1].area
local function flip(now)
    return board.frame(object, camera, project, function(v) return v ~= nil end,
        { { player = { id = 1 }, own = true, heading = "YOU" } }, { values = { 20 }, caps = { 40 } }, true, true, 0, now)
end
local start = flip(5.04)
assert(start.lanes[1].area.width == idle.width and start.scoreOpacity < 1)
local side = flip(5.09)
assert(not next(side.lanes) and not side.gauges)
for i = 1, 6 do flip(5.09 + i * .05) end
assert(flip(5.5).menu and component.height == 39.47 * .5)
-- Shift each client's perspective. Room seats keep their tint even if a player
-- uses "YOU" as their nickname. Two-player games keep the original palette.
players[1].name = "YOU"
-- Artwork coordinates are board-local. Hover bounds alone are projected.
object.faces = { front = {}, back = {}, cx = 450, cy = 468 }
local back = flip(5.6)
assert(back.projectBottle and back.menuHit and back.lanes[1] and back.menu)
local left = back.projectBottle(back.menu.x, back.menu.y, back.menu.width / 2, back.menu.height)
local right = back.projectBottle(back.menu.x + back.menu.width / 2, back.menu.y,
    back.menu.width / 2, back.menu.height)
assert(left.x < right.x and left.x == back.menuHit.x)
local half
for i = 1, 7 do
    local frame = render(5.6 + i * .04, 40, 20, .7)
    if i == 3 then half = frame end
    assert(frame.menu.width == back.menu.width and frame.menu.x == back.menu.x)
    for key, value in pairs(frame.lanes[1].area) do assert(value == back.lanes[1].area[key]) end
end
assert(half.amount > .25 and half.amount < .75 and not half.projectBottle and not half.scoreOpacity)
local playerStock, opponentStock = {}, {}
local function paletteFor(roster, selfId)
    local seats = meter.seats({ players = roster, selfId = selfId })
    local gauges = {}
    for i = 1, #roster do
        local liquid = setmetatable({}, { __index = component })
        function liquid:CreateDynamicMaterialInstance(slot, stock)
            assert(slot == 0 and stock == opponentStock)
            self.material = { SetVectorParameterValue = function(self, name, color) self[name] = color end }
            return self.material
        end
        local fx = setmetatable({
            SetVariableLinearColor = function(self, key, color) self[key] = color end,
            SetVariableVec3 = function(self, key, direction) self[key] = direction end
        }, { __index = bubbles })
        gauges[i] = { component = liquid, bubbles = fx, bubbleBase = 0, bubbleX = i * 2 }
    end
    local game = { actor = actor, location = object.location, scale = object.scale, rotation = object.rotation,
        model = models[#roster], amount = 0, count = #roster, gauges = gauges,
        materials = { playerLiquid = playerStock, opponentLiquid = opponentStock, bubbleOffset = { Y = 1 } } }
    local reading = { values = { 1, 2, 3, 4 }, caps = {} }
    board.frame(game, camera, project, function(v) return v ~= nil end, seats, reading, false, false, 0, 0)
    local tints, bubbleColors = {}, {}
    for i, entry in ipairs(seats) do
        local g = gauges[i]
        assert(g.bubbles["User.ViewDirLocal"].Y > 0.9)
        local id, material = entry.player.id, g.component.material
        if #seats == 2 then
            assert(material == (id == selfId and playerStock or opponentStock))
        elseif id > 2 then
            assert(material.Color and material.GlowColor and material.VeinColor)
        end
        tints[id], bubbleColors[id] = material.Color or material, g.bubbles["User.BubbleColor"]
        assert(board.nameColor(#seats,id,id==selfId)==bubbleColors[id], "Chat and meter colors differ")
    end
    return tints, bubbleColors
end
paletteFor({ players[1], players[3] }, 3)
paletteFor({ players[1], players[3] }, 1)
local expectedTints, expectedBubbles = paletteFor(players, 1)
for _, group in ipairs({ players, { players[1], players[2], players[3] }, { players[1], players[3], players[4] } }) do
    for _, viewer in ipairs(group) do
        local tints, colors = paletteFor(group, viewer.id)
        for id, color in pairs(tints) do
            assert(color == expectedTints[id] and colors[id] == expectedBubbles[id])
            for other, otherColor in pairs(tints) do
                if id ~= other then assert(color ~= otherColor and colors[id] ~= colors[other]) end
            end
        end
    end
end
print("Meter: caps, liquid height, bubbles, seat colors, flip, score stability and life reset verified.")
