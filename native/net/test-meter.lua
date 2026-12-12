local source = ...
package.path = (source:match("^(.*[/\\])") or "./") .. "?.lua;" .. package.path
local meter = assert(loadfile(source))()

local players = {}
for id = 1, 4 do players[id] = { id = id, name = "玩家 " .. id, intox = id * 2, cap = 41 } end
local view = { selfId = 2, players = players, phase = "act", round = 1, kind = "normal" }
local seats = meter.seats(view)
assert(seats[1].heading == "玩家 3" and seats[1].player.id == 3)
assert(seats[2].heading == "玩家 4" and seats[2].player.id == 4)
assert(seats[3].heading == "玩家 1" and seats[3].player.id == 1)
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
function FName(value) return value end
local material = { SetScalarParameterValue = function(self, name, value) self[name] = value end }
local component = {
    CreateDynamicMaterialInstance = function() return material end,
    SetRelativeScale3D = function(self, scale) self.scale = scale end,
    SetVisibility = function(self, visible) self.visible = visible end
}
local actor = { K2_SetActorLocationAndRotation = function() end, SetActorHiddenInGame = function() end }
local object = { actor = actor, amount = 0, location = { X = 0, Y = 0, Z = 0 },
    rotation = { Pitch = 0, Yaw = 0, Roll = 0 }, scale = { X = 1, Y = 1, Z = 1 },
    materials = { liquidOffset = { X = -20, Y = 1, Z = -19.5 }, playerLiquid = {} },
    model = { edge = 24, lanes = { { -8.4, -20 } }, menuHalf = 15 },
    gauges = { { component = component, x = -20 } } }
local camera = { GetCameraLocation = function() return { X = 0, Y = 150, Z = 30 } end }
local function project(point) return { x = 960 + 5 * point.X, y = 540 - 5 * point.Z } end
local function render(now, cap, value)
    return board.frame(object, camera, project, function(value) return value ~= nil end,
        { { player = { id = 1 }, heading = "YOU" } }, { values = { value }, caps = { cap } }, false, false, 0, now)
end
assert(not render(0, 40, 0).gauges[1] and not component.visible)
render(1, 40, 20)
local half = render(1.2, 40, 20).gauges[1].area
assert(math.abs(half.height - 39.47 * 0.5 * 5) < 0.01 and material.Fill == 0.5)
render(2, 50, 20)
local revised = render(2.2, 50, 20).gauges[1].area
assert(revised.height < half.height and math.abs(revised.y + revised.height - half.y - half.height) < 0.01)
assert(component.visible and material.Fill == 0.4 and component.scale.Z == 0.4)
print("Meter: synchronized caps, fixed tube bottom, fill fraction, increases, decreases, and life reset verified.")
