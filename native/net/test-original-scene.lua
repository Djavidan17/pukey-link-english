local source = ...
package.path = (source:match("^(.*[/\\])") or "./") .. "?.lua;" .. package.path
local module = assert(loadfile(source))()
local sequence = 10
local function object(fields)
    sequence = sequence + 1
    fields.address = sequence
    fields.GetAddress = function(self) return self.address end
    return fields
end

local function log(message)
    assert(not message:find("decoration placement incomplete", 1, true), message)
end
local function valid(object) return object ~= nil and object ~= false end
local cameraHook, unregistered
local nativeProjection
local hidden = object({ visibility = 0 })
function hidden:GetVisibility() return self.visibility end
function hidden:SetVisibility(value) self.visibility = value end
local root = object({})
local parent = object({})
function parent:GetParent() return nil end
function parent:GetChildrenCount() return 2 end
function parent:GetChildAt(index) return index == 0 and hidden or root end
function root:GetParent() return parent end

local world = object({ GetFullName = function() return "World LV_Sandbox_MainGame" end })
local title = { GetWorld = function() return world end }
local spawned = {}
local meshSectionFails
function world:SpawnActor(_, position, rotation)
    local component = object({
        SetMaterial = function() end, SetFlipbook = function(self, asset) self.asset = asset end,
        SetLooping = function(self, looping) self.loop = looping end,
        PlayFromStart = function(self) self.running = true end,
        visible = true, IsVisible = function(self) return self.visible end,
        SetVisibility = function(self, visible) self.visible = visible end
    })
    local actor = {
        position = position,
        rotation = rotation,
        RenderComponent = component,
        SetActorScale3D = function(self, scale) self.scale = scale end,
        SetActorHiddenInGame = function(self, value) self.hidden = value end,
        SetActorEnableCollision = function() end,
        StaticMeshComponent = { SetMobility = function() end, SetStaticMesh = function() end,
            CreateDynamicMaterialInstance = function()
                return { SetScalarParameterValue = function() end, SetTextureParameterValue = function() end }
            end },
        AddComponentByClass = function(self)
            self.components = self.components or {}
            local mesh = {
                SetMobility = function() end, SetCollisionEnabled = function() end,
                SetCastShadow = function() end, SetMaterial = function() end,
                SetStaticMesh = function() end, SetRelativeScale3D = function() end,
                CreateMeshSection_LinearColor = function()
                    if meshSectionFails then error("Mesh section unavailable") end
                end,
                GetNumSections = function() return 1 end,
                CreateDynamicMaterialInstance = self.StaticMeshComponent.CreateDynamicMaterialInstance
            }
            table.insert(self.components, mesh)
            return mesh
        end,
        K2_GetActorLocation = function(self) return self.position end,
        K2_SetActorLocation = function(self, newPosition) self.position = newPosition end,
        K2_DestroyActor = function(self) self.deleted = true end
    }
    spawned[#spawned + 1] = actor
    return actor
end
local idle = object({ GetFullName = function() return "PF_FAM_STANDBY_VARIANT" end })
local layer = object({
    K2_GetComponentLocation = function() return { X = 10, Y = 0, Z = 100 } end,
    K2_GetComponentScale = function() return { X = 1, Y = 1, Z = 1 } end,
    K2_GetComponentRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    GetMaterial = function() return nil end,
    GetFlipbook = function() return idle end,
    visible = true, IsVisible = function(self) return self.visible end,
    SetVisibility = function(self, visible) self.visible = visible end
})
local function actor(fields)
    fields.GetWorld = function() return world end
    fields.GetFullName = function(self) return self.addressName end
    return fields
end
local classes = {
    BP_BT0000_C = actor({ addressName = "Original Fam", PaperFlipbook_Front = layer, PaperFlipbook_Back = layer,
        PlaneMovie = layer, bHidden = false, SetActorHiddenInGame = function(self, value) self.bHidden = value end }),
    BP_GameplayCameraPlayerCameraManager_C = actor({ addressName = "Original camera",
        CameraPositionOffset = { X = 2, Y = 3, Z = 4 },
        GetCameraRotation = function() return { Yaw = 0, Pitch = 0 } end,
        GetFOVAngle = function() return 90 end,
        GetCameraLocation = function(self) return { X = -288 + self.CameraPositionOffset.X, Y = 0, Z = 100 } end }),
    BP_Board_C = object(actor({ addressName = "Original board", bHidden = false,
        SetActorHiddenInGame = function(self, hide) self.bHidden = hide end }))
}
classes.WB_MainGame_BeforeStart_V2_C = object(actor({ visibility = 0,
    addressName = "Solo confirmation",
    IsVisible = function(self) return self.visibility == 0 end,
    GetVisibility = hidden.GetVisibility, SetVisibility = hidden.SetVisibility }))
classes.BP_DrinkBoard_C = object(actor({ addressName = "Solo drink offer board", bHidden = false,
    SetActorHiddenInGame = function(self, hide) self.bHidden = hide end }))
classes.BP_Glass_C = object(actor({ addressName = "Native glass", bHidden = false,
    PaperFlipbook_Glass = { K2_GetComponentLocation = function() return { X = 20, Y = 0, Z = 49 } end,
        K2_GetComponentScale = layer.K2_GetComponentScale, K2_GetComponentRotation = layer.K2_GetComponentRotation,
        GetMaterial = layer.GetMaterial },
    SetActorHiddenInGame = classes.BP_DrinkBoard_C.SetActorHiddenInGame }))
classes.BP_BT0000_C.RootComponent = { Mobility = 2 }
classes.BP_BT0000_C.K2_GetActorLocation = function(self) return self.position or { X = 10, Y = 0, Z = 100 } end
classes.BP_BT0000_C.K2_SetActorLocation = function(self, point) self.position = point end
local soloHand = object(actor({ visibility = 0, addressName = "Solo hand button",
    IsVisible = classes.WB_MainGame_BeforeStart_V2_C.IsVisible,
    GetVisibility = hidden.GetVisibility, SetVisibility = hidden.SetVisibility }))
local matchHand = object(actor({ visibility = 0, addressName = "Multiplayer hand button",
    IsVisible = soloHand.IsVisible, GetVisibility = hidden.GetVisibility, SetVisibility = hidden.SetVisibility }))
function FindAllOf(name)
    if name == "WB_ChoiseHandItem_Right_C" then return { soloHand, matchHand } end
    if name == "StaticMeshActor" and classes.BarTable then
        return { classes.StaticMeshActor, classes.BarTable, table.unpack(classes.TableProps) }
    end
    if name == "PaperFlipbookActor" and classes.CandleFire then return { classes.CandleFire } end
    return classes[name] and { classes[name] } or {}
end
function StaticFindObject(name)
    if name:find("BaseM_UnLitMasked_RemovePostProcess",1,true) then
        return { IsA = function(_,kind) return kind == "/Script/Engine.MaterialInterface" end }
    end
    if nativeProjection and name == "/Script/Engine.Default__GameplayStatics" then
        return { ProjectWorldToScreen = function(_, controller, position, destination, relative)
            assert(controller == nativeProjection and relative == false)
            destination.X, destination.Y = 600 + position.Y * 2, controller.center - position.Z * 2
            return true
        end }
    end
    if nativeProjection and name == "/Script/UMG.Default__WidgetLayoutLibrary" then
        return { GetViewportSize = function() return { X = 1200, Y = 540 } end }
    end
    if name:find("EBCS_MainGameCameraMode", 1, true) then
        return { ForEachName = function(_, callback)
            callback({ ToString = function() return "EBCS_MainGameCameraMode::Far" end }, 3)
            callback({ ToString = function() return "EBCS_MainGameCameraMode::BeforeStart" end }, 4)
            callback({ ToString = function() return "EBCS_MainGameCameraMode::WatchBoard" end }, 5)
        end }
    end
    if name:find("/MP_", 1, true) then
        return {
            IsLooping = function(self) return self.looping == true end,
            SetLooping = function(self, value) self.looping = value end,
            IsPlaying = function(self) return self.playing == true end,
            OpenSource = function(self, source) self.playing, self.source = true, source; return true end,
            Close = function(self) self.playing = false end
        }
    end
    return { name = name }
end
function RegisterHook(_, _, post) cameraHook = post; return 24, 25 end
function UnregisterHook(_, pre, post) assert(pre == 24 and post == 25); unregistered = true end
function FText(value) return value end
function FName(value) return value end

local view = { selfId = 2, settings = { mode = "party" }, players = {
    { id = 1, intox = 8, cap = 16 }, { id = 2, intox = 2, cap = 34 },
    { id = 3, intox = 1, cap = 25 }, { id = 4, intox = 9, cap = 35 }
} }
local scene = assert(module.open(title, root, view, valid, log, matchHand))
assert(hidden.visibility == 2)
assert(classes.WB_MainGame_BeforeStart_V2_C.visibility == 1)
assert(soloHand.visibility == 1 and matchHand.visibility == 0)
assert(classes.BP_DrinkBoard_C.bHidden)
assert(#spawned == 4 and spawned[1].position.Y == -132 and spawned[4].position.Y == 132)
assert(spawned[1].position.X == -24 and spawned[1].position.Z == 71)
assert(spawned[1].rotation.Yaw < -45 and spawned[4].rotation.Yaw == -spawned[1].rotation.Yaw)
for _, layer in ipairs(spawned) do assert(not layer.RenderComponent.asset and not layer.RenderComponent.running) end
assert(cameraHook({ get = function() return classes.BP_Board_C end }) == 3)
assert(module.setCardView(scene, true) and cameraHook({ get = function() return classes.BP_Board_C end }) == 4)
assert(not module.setCardView(scene, true))
assert(module.setMeterView(scene, true) and cameraHook({ get = function() return classes.BP_Board_C end }) == 5)
assert(module.setMeterView(scene, false) and cameraHook({ get = function() return classes.BP_Board_C end }) == 4)
assert(module.setCardView(scene, false) and cameraHook({ get = function() return classes.BP_Board_C end }) == 3)
module.tick(scene, 12)
module.tick(scene, 36)
module.tick(scene, 48)
for _, layer in ipairs(spawned) do
    assert(not layer.RenderComponent.asset and
        layer.scale.X == 0.9 and layer.scale.Z == 0.81)
end
assert(classes.BP_GameplayCameraPlayerCameraManager_C.CameraPositionOffset.X == -78)
assert(classes.BP_Board_C.bHidden)
module.setPortraits(scene, { left = true, far = true })
assert(classes.BP_BT0000_C.bHidden and not spawned[1].RenderComponent.visible and not spawned[4].RenderComponent.visible)
module.setPortraits(scene, { right = true })
assert(not classes.BP_BT0000_C.bHidden and not spawned[1].RenderComponent.visible and not spawned[4].RenderComponent.visible)
module.setPortraits(scene, {}, { [1] = "far" })
assert(not spawned[1].RenderComponent.visible and not spawned[4].RenderComponent.visible)
local tableView = { phase = "act", players = view.players, selfId = 2, cups = { { id = 1 }, { id = 2 }, { id = 3, broken = true } } }
local points = assert(module.tableGlasses(scene, tableView))
assert(points[1].x < points[2].x and points[2].y > 540 and not points[3])
assert(#spawned == 4, "Cups belong to the UI and must not spawn extra world actors")
do
    local created, active = 0, 0
    local test = { world = {}, valid = valid, log = function(reason) error(reason) end }
    function test.world:SpawnActor(class, pos)
        assert(class.name == "/Script/Niagara.NiagaraActor")
        created = created + 1
        local fx = {}
        function fx:SetAsset(asset) assert(asset.name:find("/NS_Glass.NS_Glass", 1, true)) end
        function fx:Activate() active = active + 1 end
        return { pos = pos, NiagaraComponent = fx, K2_DestroyActor = function() active = active - 1 end }
    end
    local display = { IsVisible = function(self) return not self.hidden end }
    local a, b = { id = 8 }, { id = 3 }
    local hand = { phase = "act", cups = {a, b}, trickQueue = {{ cups = {8} }} }
    local ui = { nativeCupPoints = { [8] = points[1], [3] = points[2] },
        cups = { {cupId=8, display=display}, {cupId=3, display=display, drinkName="Water"} } }
    local function expect(n)
        module.syncGlassRings(test, hand, ui)
        assert(active == n)
    end
    expect(0) -- Another player's check is not a reveal.
    a.visible = {name="Water"}
    expect(0) -- Still playing the card animation.
    ui.cups[1].drinkName = "Water"
    expect(1)
    expect(1)
    assert(created == 1)
    b.visible = a.visible
    expect(2)
    ui.shuffle = true
    expect(0)
    ui.shuffle = nil
    expect(2)
    ui.nativeCupPoints[8], ui.nativeCupPoints[3] = points[2], points[1]
    expect(2)
    assert(test.glassRings[8].base == points[2].base)
    for _, key in ipairs({"statusView", "movie", "meterCloseup"}) do
        ui[key] = true
        expect(0)
        ui[key] = nil
        expect(2)
    end
    display.hidden = true
    expect(0)
    display.hidden = false
    expect(2)
    a.selectedBy, b.broken = 1, true
    expect(0)
    a.selectedBy, b.broken = nil, nil
    expect(2)
    hand.phase = "result"
    expect(0)
    hand.phase, a.visible, b.visible = "act", nil, nil
    expect(0)
    b.visible = {name="Water"}
    expect(1)
    module.syncGlassRings(test)
    assert(active == 0)
end
tableView.cups[1].selectedBy = 1
local claimed = assert(module.tableGlasses(scene, tableView))
assert(not claimed[1] and claimed[2].x == points[2].x)
tableView.phase = "result"
assert(not module.tableGlasses(scene, tableView))
local effectPoints, tableAnchor = module.tableGlasses(scene, tableView, true)
assert(effectPoints[1] and effectPoints[3] and tableAnchor)
local famSeats = { [1] = "far", [3] = "right", [4] = "left" }
module.setPortraits(scene, {}, famSeats)
module.tick(scene, 60)
module.tick(scene, 72)
for seat, index in pairs({ left = 2, right = 4 }) do
    local movie, flipbook = scene.seatMovies[seat], spawned[index]
    assert(movie.player:IsPlaying() and movie.player.source.name:find("T_FAM_STANDBY_A_TYPEA_01", 1, true))
    assert(movie.actor.rotation.Yaw == flipbook.rotation.Yaw and movie.actor.position.Y == flipbook.position.Y)
    assert(movie.actor.position.Z == flipbook.position.Z and not movie.actor.hidden and not flipbook.RenderComponent.visible)
    local baseScale, baseZ = movie.actor.scale, movie.actor.position.Z
    module.focusPortrait(scene, seat, 1)
    assert(movie.actor.position.Z == baseZ + 2.5)
    assert(movie.actor.scale.X > baseScale.X and movie.actor.scale.Z > baseScale.Z)
    module.focusPortrait(scene, seat, 1)
    assert(movie.actor.scale.X == baseScale.X * 1.065)
    module.focusPortrait(scene, seat, 0)
    assert(movie.actor.scale == baseScale and movie.actor.position.Z == baseZ)
end
tableView.last = { round = 1, kind = "normal", entries = {
    { id = 4, animationCups = 1, cups = { { abv = 3 } }, status = "" }
} }
local idleMovie = scene.seatMovies.left
assert(module.updateSeatActions(scene, tableView, famSeats, 10))
assert(scene.seatActions.left.movie == idleMovie and scene.seatMovies.left.player.source.name:find("T_FAM_CHEERS"))
assert(idleMovie.actor.rotation.Yaw == spawned[2].rotation.Yaw)
tableView.phase = "dice"
assert(not module.updateSeatActions(scene, tableView, famSeats, 11))
tableView.phase = "ended"
assert(not module.updateSeatActions(scene, tableView, famSeats, 12), "A final tiebreak cannot replay the last drink")
tableView.last = { round = 2, kind = "normal", entries = {
    { id = 4, animationCups = 0, status = "Knocked Out" },
    { id = 3, animationCups = 0, status = "Overkill", overkill = true }
} }
assert(module.updateSeatActions(scene, tableView, famSeats, 13))
assert(scene.seatMovies.left.player.source.name:find("T_FAM_PUKE_A_04", 1, true))
assert(scene.seatMovies.right.player.source.name:find("T_FAM_PUKE_A_06", 1, true))
assert(module.updateSeatActions(scene, tableView, famSeats, 13.1))
assert(module.updateSeatActions(scene, tableView, famSeats, 13.2))
assert(not scene.seatMovies.left.actor.hidden and not scene.seatMovies.right.actor.hidden)
local eliminated = { phase = "act", players = {
    { id = 1, lives = 0 }, { id = 2, lives = 1 }, { id = 3, lives = 1 }, { id = 4, lives = 0 }
} }
assert(not module.updateSeatActions(scene, eliminated, famSeats, 23))
module.tick(scene, 84)
module.tick(scene, 96)
for _, seat in ipairs({ "far", "left" }) do
    local movie = scene.seatMovies[seat]
    assert(movie.player.source.name:find("T_FAM_STANDBY_A_TYPEC_07", 1, true))
    assert(movie.player:IsLooping() and movie.player:IsPlaying() and not movie.actor.hidden)
end
assert(classes.BP_BT0000_C.bHidden and not spawned[1].RenderComponent.visible)
assert(scene.seatMovies.right.player.source.name:find("TYPEA_01", 1, true))
local loop = scene.sideIdle.far
module.tick(scene, 108)
assert(scene.sideIdle.far == loop and not scene.seatActions.far)
assert(not module.updateSeatActions(scene, { phase = "act", players = { { id = 1, departed = true, lives = 0 } } }, famSeats, 24))
module.tick(scene, 120)
assert(not scene.sideIdle.far and not scene.seatMovies.far.player:IsPlaying())
local fam = require("fam_animations")
local characters = require("character_animations")
local function context(level, amount, round)
    return fam.context({ settings = { mode = level == 5 and "party" or "duel", stage = level }, round = round or 1 }, amount)
end
local function choose(level, amount, round, event) return fam.select(event, context(level, amount, round)) end
assert(choose(1, 9, 1, "Idle") == "I03" and choose(2, 26, 1, "Cheers") == "C01")
assert(choose(2, 27, 1, "Drink.Strong") == "D07" and choose(3, 41, 2, "Result.Weak") == "R06")
assert(choose(4, 25, 1, "Suggest.Yes") == "I24" and choose(4, 36, 1, "Idle") == "I20")
assert(choose(5, 18, 1, "Idle") == "I01" and choose(5, 19, 1, "Idle") == "I03")
assert(choose(5, 35, 2, "Drink.Weak") == "D02" and choose(5, 36, 2, "Drink.Weak") == "D06")
assert(choose(5, 54, 2, "Result.Strong") == "R02" and choose(5, 55, 2, "Result.Strong") == "R03")
assert(choose(5, 55, 2, "Drink.Strong") == "D07" and choose(5, 0, 10, "Drink.Strong") == "D05")
assert(choose(5, 0, 10, "Cheers") == "C04" and choose(5, 0, 10, "Puke") == "I22")
assert(choose(5, 20, 11, "Idle.Shy") == "I12" and choose(5, 0, 1, "Win.B") == "W01")
assert(choose(5, 0, 1, "FinalCheers") == "C05" and choose(5, 0, 1, "FinalResult") == "I25")
local count = 0
for _ in pairs(fam.movies) do count = count + 1 end
assert(count == 54)
assert(choose(5, 34, 10, "Result.Weak") == "R06")
for _, path in pairs(fam.layers) do assert(not path:find("STANDBY_A_TYPEC_02", 1, true)) end
local path, at = fam.sound("Drink.Strong", "D03", context(5, 0))
assert(path == "Voice/BATTLE_D-HIGH_PHASE000_000" and at == 2.2)
assert(fam.sound("Cheers", "C04", context(5, 0, 10)):find("PHASE040"))
local sources = {}
for _, slot in ipairs({ "idle", "cheer", "drink", "strong", "drunk", "overkill", "eliminated" }) do
    sources[slot] = "/Game/Characters/Demo/" .. slot
end
assert(not pcall(characters.register, "fam", "bad", sources))
assert(not pcall(characters.register, "guest", "test", {}))
sources.win = "/Game/Characters/Demo/win"
assert(not pcall(characters.register, "guest", "bad", sources))
sources.win = nil
sources.drink = "../drink.mp4"
assert(not pcall(characters.register, "guest", "bad", sources))
sources.drink = "/Game/Characters/Demo/drink"
characters.register("guest", "test", sources)
assert(require("portraits").byId.guest and not require("portraits").byId.b01)
local voices = {}
local findObject = StaticFindObject
function StaticFindObject(name)
    if name == "/Script/Engine.Default__GameplayStatics" then
        return { SpawnSound2D = function(_, _, sound)
            assert(not voices[#voices] or voices[#voices].stopped)
            local handle = { name = sound.name, Stop = function(self) self.stopped = true end }
            voices[#voices + 1] = handle
            return handle
        end }
    end
    return findObject(name)
end
local mixed = { phase = "act", round = 1, settings = { mode = "party" }, players = {
    { id = 1, lives = 1, portrait = "guest" }, { id = 3, lives = 3, portrait = "fam" },
    { id = 4, lives = 1, portrait = "fam" } } }
local stock = { [3] = "right", [4] = "left" }
scene.customSeats = { [1] = "far" }
module.setPortraits(scene, { far = true }, stock)
assert(not module.updateSeatActions(scene, mixed, stock, 30))
module.tick(scene, 132)
module.tick(scene, 144)
assert(scene.seatMovies.far.player.source.name:find("Demo/idle") and scene.seatMovies.far.player:IsLooping())
assert(not module.playFamEvent(scene, "far", "Win.B"))
mixed.rules = { { key = "water" } }
module.ruleMotion(scene, mixed, "Suggest")
assert(scene.seatActions.right.clips[1].code == "S01" and scene.seatActions.left.clips[1].code == "S01")
assert(not scene.seatActions.far)
assert(module.playFamEvent(scene, "left", "Idle.Smile").code == "I02")
assert(not module.updateSeatActions(scene, mixed, stock, 30.5), "Background clips cannot block a turn")
mixed.phase, mixed.performanceVersion = "result", 50
mixed.last = { kind = "normal", round = 1, entries = {
    { id = 1, animationCups = 2, cups = { { abv = 4 }, { abv = 5 } }, overkill = true, status = "Eliminated" },
    { id = 3, animationCups = 1, cups = { { abv = 5 } }, status = "" },
    { id = 4, animationCups = 1, cups = { { abv = 4 } }, status = "Knocked Out" } } }
local function play(t) return module.updateSeatActions(scene, mixed, stock, t) end
assert(play(31) and scene.seatMovies.far.player.source.name:find("Demo/cheer"))
assert(not scene.seatMovies.far.player:IsLooping())
assert(play(31.1) and play(31.3) and #voices == 1 and voices[1].name:find("BATTLE_CHEERS"))
local function advance(time)
    for _, act in pairs(scene.seatActions) do
        if act.movie then act.movie.player:Close() end
    end
    play(time)
    play(time + 0.3)
    play(time + 0.4)
    play(time + 0.6)
end
advance(32)
assert(scene.seatMovies.far.player.source.name:find("Demo/drink"))
assert(#voices == 1)
play(34.3)
play(34.7)
assert(#voices == 2 and voices[2].name:find("BATTLE_D%-LOW"))
advance(35)
assert(scene.seatMovies.far.player.source.name:find("Demo/strong"))
assert(voices[3].name:find("BATTLE_WIN") and #voices == 3)
advance(36)
assert(scene.seatMovies.far.player.source.name:find("Demo/overkill"))
advance(37)
assert(not play(38) and #voices == 3)
mixed = { phase = "act", players = { { id = 1, lives = 0, portrait = "guest" } } }
assert(not play(39) and voices[3].stopped)
module.tick(scene, 156)
module.tick(scene, 168)
assert(scene.seatMovies.far.player.source.name:find("Demo/eliminated") and scene.seatMovies.far.player:IsLooping())
mixed = { phase = "ended", players = { { id = 3, lives = 1, portrait = "fam" } }, winner = 3 }
assert(play(40) and scene.seatMovies.right.player.source.name:find("T_FAM_WIN_A_TYPEB"))
assert(play(40.1) and play(40.3))
advance(41)
assert(not play(42))
StaticFindObject = findObject
print("Character slots, Fam chooser, mixed table, synchronized voice cues, loops and victory verified.")

module.close(scene)
assert(hidden.visibility == 0 and unregistered)
assert(not classes.BP_Board_C.bHidden)
assert(classes.WB_MainGame_BeforeStart_V2_C.visibility == 0)
assert(not classes.BP_DrinkBoard_C.bHidden)
assert(not classes.BP_Glass_C.bHidden)
assert(classes.BP_GameplayCameraPlayerCameraManager_C.CameraPositionOffset.X == 2)
for _, layer in ipairs(spawned) do assert(layer.deleted) end
classes.StaticMeshActor = actor({
    addressName = "Original cup mat",
    StaticMeshComponent = { StaticMesh = {
        GetFullName = function() return "StaticMesh /Game/Bacchus/Art/Enviroment/Prop/Mesh/SM_TableMat.SM_TableMat" end
    } },
    GetActorBounds = function(_, _, origin, extent)
        origin.X, origin.Y, origin.Z = -20, 0, 42
        extent.X, extent.Y, extent.Z = 11, 38, 2
    end
})
local two = { settings = { mode = "party" }, phase = "act", players = { view.players[1], view.players[2] },
    cups = { { id = 1 }, { id = 2 }, { id = 3 } } }
local twoScene = assert(module.open(title, root, two, valid, log, matchHand))
module.tick(twoScene, 24)
module.tick(twoScene, 60)
assert(classes.BP_GameplayCameraPlayerCameraManager_C.CameraPositionOffset.X == 2)
local matPoints, pad, frontEdge = module.tableGlasses(twoScene, two)
assert(twoScene.mat.Z == 44 and matPoints[2].footY == pad.y)
assert(frontEdge.y > pad.y and twoScene.mat.halfDepth == 11)
assert(matPoints[2].question.y < matPoints[2].y and matPoints[2].question.height > 0)
assert(matPoints[1].x < pad.x and matPoints[3].x > pad.x)
assert(math.abs(matPoints[2].y + matPoints[2].height / 2 - pad.y) < 0.001)
module.close(twoScene)
nativeProjection = { center = 524, GetWorld = function() return world end }
title.GetOwningPlayer = function() return nativeProjection end
local projectedScene = assert(module.open(title, root, two, valid, log, matchHand))
cameraHook({ get = function() return classes.BP_Board_C end })
local facing = assert(module.tableGlasses(projectedScene, two))
local head = assert(module.portraitHeads(projectedScene, true).far)
assert(head.height == 118 * 4 and head.width == head.height * 0.76)
assert(head.x == 960 and head.y == 372)
assert(facing[2].footY == 872 and facing[2].x == 960)
module.setCardView(projectedScene, true)
nativeProjection.center = 362
local leaning = assert(module.tableGlasses(projectedScene, two))
local movedHead = assert(module.portraitHeads(projectedScene).far)
assert(movedHead.x == head.x and movedHead.y - head.y == leaning[2].footY - facing[2].footY)
assert(leaning[2].footY == 548 and leaning[2].x == facing[2].x)
assert(leaning[2].height == facing[2].height and projectedScene.mat.Z == 44)
module.close(projectedScene)
title.GetOwningPlayer, nativeProjection = nil, nil

local stockMat = classes.StaticMeshActor
stockMat.SetActorHiddenInGame = classes.BP_Glass_C.SetActorHiddenInGame
stockMat.bHidden = false
local surfaceMaterial = { GetFullName = function() return "Original surface material" end }
stockMat.StaticMeshComponent.GetMaterial = function() return surfaceMaterial end
local squareScene = assert(module.open(title, root, view, valid, log, matchHand))
cameraHook({ get = function() return classes.BP_Board_C end })
local clock, time = os.clock, 1
os.clock = function() return time end
module.tick(squareScene, 12, view)
assert(not squareScene.squareTable and squareScene.mat.actor == stockMat and not stockMat.bHidden)
local bar = actor({
    addressName = "Original bar table",
    bHidden = true,
    SetActorHiddenInGame = stockMat.SetActorHiddenInGame,
    K2_GetActorLocation = function() return { X = -20, Y = 0, Z = 0 } end,
    StaticMeshComponent = {
        StaticMesh = {
            GetFullName = function() return "StaticMesh /Game/Bacchus/Art/Enviroment/Prop/Mesh/SM_Table01.SM_Table01" end
        },
        GetMaterial = function() return surfaceMaterial end
    }
})
classes.BarTable = bar
local function tabletopProp(mesh, lateral)
    return object(actor({
        addressName = mesh .. lateral, position = { X = -20, Y = lateral, Z = 46 },
        RootComponent = { Mobility = 0, SetMobility = function(self, value) self.Mobility = value end },
        SetActorHiddenInGame = stockMat.SetActorHiddenInGame,
        StaticMeshComponent = {
            StaticMesh = { GetFullName = function() return "/Game/Props/" .. mesh .. "." .. mesh end }
        },
        GetActorBounds = function(self, _, center, extent)
            center.X, center.Y, center.Z, extent.Z = self.position.X, self.position.Y, self.position.Z, 2
        end,
        K2_GetActorLocation = function(self) return self.position end,
        K2_SetActorLocation = classes.BP_BT0000_C.K2_SetActorLocation
    }))
end
classes.TableProps = {
    tabletopProp("SM_cakestand_object", -38), tabletopProp("SM_cakestand_object", 38),
    tabletopProp("SM_Dice", -54), tabletopProp("SM_Candle1", 54)
}
classes.CandleFire = tabletopProp("PF_FIRE_A_TYPEA_LOOP", 54)
classes.CandleFire.position.Z = 56
classes.CandleFire.RenderComponent = {
    GetFlipbook = function() return { GetFullName = function() return "PF_FIRE_A_TYPEA_LOOP" end } end
}
meshSectionFails, time = true, 2
module.tick(squareScene, 24, view)
assert(not squareScene.squareTable and not stockMat.bHidden and bar.bHidden and spawned[#spawned].deleted)
meshSectionFails, time = false, 3
module.tick(squareScene, 36, view)
local square = assert(squareScene.squareTable)
assert(stockMat.bHidden and bar.bHidden and #square.actor.components == 2)
assert(square.row.X == -44 and classes.BP_BT0000_C.position.X == 18)
assert(classes.TableProps[1].bHidden and classes.TableProps[1].position.X == -20)
for index = 2, #classes.TableProps do
    local prop = classes.TableProps[index]
    assert(prop.position.X == (index == 2 and 8 or -96))
    assert(prop.position.Y == (index % 2 == 1 and -51 or 51))
end
assert(classes.CandleFire.position.X == -96 and classes.CandleFire.position.Y == 51 and classes.CandleFire.position.Z == 56)
local four = { phase = "act", players = view.players, cups = two.cups }
local cupPoints, middle, squareEdge = module.tableGlasses(squareScene, four, true)
assert(cupPoints[2].footY == middle.y and cupPoints[1].x < middle.x and cupPoints[3].x > middle.x)
assert(square.row.halfDepth == 21 and squareEdge.y > middle.y)
local custom = { texture = {}, aspect = 0.85 }
assert(module.mountPortraits(squareScene, { left = custom }).left)
local plane = squareScene.portraitPlanes.left.actor
local customHead = assert(squareScene.portraitPlanes.left.head)
assert(customHead.Z > plane.position.Z and customHead.X == plane.position.X and customHead.Y == plane.position.Y)
module.focusPortrait(squareScene, "left", 1)
assert(plane.scale.Z == 1.065)
local oldIdle = squareScene.sideIdle.left
local imported = world:SpawnActor(nil, { X = 1, Y = 2, Z = 3 }, {})
squareScene.sideIdle.left = { visible = true, mediaPlane = imported, mediaHead = customHead }
module.focusPortrait(squareScene, "left", 1)
assert(plane.scale.Z == 1 and imported.scale.Z == 1.065 and imported.position.Z == 5.5)
module.focusPortrait(squareScene, "left", 0)
assert(imported.scale.Z == 1 and imported.position.Z == 3)
squareScene.sideIdle.left = oldIdle
assert(module.mountPortraits(squareScene, { left = custom }).left and squareScene.portraitPlanes.left.actor == plane)
module.tick(squareScene, 48, { players = { 1, 2, 3 } })
assert(squareScene.squareTable == square and stockMat.bHidden)
module.tick(squareScene, 60, two)
assert(square.actor.deleted and not stockMat.bHidden and bar.bHidden)
assert(classes.BP_BT0000_C.position.X == 10)
for _, prop in ipairs(classes.TableProps) do assert(prop.position.X == -20 and prop.RootComponent.Mobility == 0) end
assert(not classes.TableProps[1].bHidden)
assert(classes.CandleFire.position.X == -20 and classes.CandleFire.position.Y == 54)
module.close(squareScene)
assert(plane.deleted)
os.clock = clock

world.GetFullName = function() return "World Boot" end
assert(not module.open(title, root, view, valid, log))

local overlay = { opacity = 0, SetRenderOpacity = function(self, opacity) self.opacity = opacity end,
    IsA = function(_, kind) return kind == "/Script/UMG.Overlay" end,
    GetChildrenCount = function() return 1 end, GetChildAt = function() return hidden end,
    SetVisibility = hidden.SetVisibility,
    AddChildToOverlay = function(self, child)
        self.child = child
        return { SetHorizontalAlignment = function() end, SetVerticalAlignment = function() end }
    end }
local surface = { WidgetTree = { RootWidget = overlay }, TextBlock_Guide = hidden, opacity = 0,
    SetVisibility = hidden.SetVisibility, SetRenderOpacity = overlay.SetRenderOpacity,
    AddToViewport = function(self, z) self.z = z; overlay.opacity = 0 end,
    StopAllAnimations = function(self) self.stopped = true end }
local constructedClass
function StaticFindObject(name)
    if name == "/Script/UMG.Default__WidgetBlueprintLibrary" then
        return { Create = function(_, _, widgetClass)
            if widgetClass:find("SelectGlassGuide", 1, true) then return surface end
            constructedClass = widgetClass
            return { NavButton = { SetStyle = function(self, style) self.style = style end },
                NavText = { SetFont = function(self, font) self.font = font end },
                SizeBox = { SetWidthOverride = function(self, value) self.width = value end,
                    SetHeightOverride = function(self, value) self.height = value end } }
        end, SetInputMode_UIOnlyEx = function() end }
    end
    return name
end
local function construct(name)
    return { name = name, SetContent = function(self, child) self.content = child end,
        SetWidthOverride = function(self, width) self.width = width end,
        SetHeightOverride = function(self, height) self.height = height end,
        SetStretch = function(self, mode) self.stretch = mode end,
        SetBackgroundColor = function() end,
        AddChildToCanvas = function(self, child)
            self.shield = child
            return { SetAnchors = function() end, SetOffsets = function() end, SetZOrder = function() end }
        end }
end
local mounted = module.mount({ bEnableClickEvents = true, bEnableMouseOverEvents = true }, construct, valid)
assert(surface.z == 90 and surface.stopped and surface.opacity == 1 and overlay.opacity == 1)
assert(overlay.child.stretch == 2 and overlay.child.content.width == 1920 and overlay.child.content.height == 1080)
assert(overlay.child.content.content == mounted.canvas and mounted.controller.bShowMouseCursor)
assert(mounted.focusTarget == mounted.canvas.shield and not mounted.controller.bEnableClickEvents)
module.releaseInput(mounted, valid)
assert(mounted.controller.bEnableClickEvents and mounted.controller.bEnableMouseOverEvents)
local choice = module.choiceTemplate({}, valid)
assert(constructedClass:find("WB_ChoiseSimpleButton", 1, true) and choice.NavButton and choice.NavText)

local ruleFields = { "Text_Type", "Text_Heading", "00_Text_Main", "00_Text_NeedValue_00", "00_Text_NeedValue_01" }
local ruleText = { SetVisibility = hidden.SetVisibility }
for _, field in ipairs(ruleFields) do
    ruleText[field] = { SetJustification = function(self, value) self.justification = value end }
end
ruleText["Change Manual"] = function(_, _, two, category, title, description, extra)
    assert(not two and category == "Femme's Deception" and title == "Double  Brain Fog")
    assert(description == "Double: ABV is doubled.\nBrain Fog: Cards need more intoxication." and extra == "")
end
ruleText["Request In"] = function(self)
    for _, field in ipairs(ruleFields) do assert(self[field].justification == 1) end
end
local nativeOk = { SetVisibility = hidden.SetVisibility, NavButton = { WidgetStyle = {} }, NavText = { Font = {} },
    Slot = { GetAnchors = function() return { Minimum = { X = .5, Y = .5 } } end,
        GetAlignment = function() return { X = .5, Y = 0 } end,
        GetPosition = function() return { X = 0, Y = -6 } end } }
local ruleDialog = { SetVisibility = hidden.SetVisibility, OkButton = nativeOk,
    SuggestFamRule = { SetVisibility = hidden.SetVisibility, Dialogue = ruleText } }
function StaticFindObject(name)
    if name == "/Script/UMG.Default__WidgetBlueprintLibrary" then
        return { Create = function(_, _, class)
            assert(class:find("WB_MainGame_FamTrickHelpDialog", 1, true))
            return ruleDialog
        end }
    end
    return name
end
local nativeRule = module.ruleVisual({}, valid)
assert(nativeRule.buttonStyle == nativeOk.NavButton.WidgetStyle and nativeRule.buttonFont == nativeOk.NavText.Font)
assert(nativeRule.closeBounds.x == 770 and nativeRule.closeBounds.y == 534 and nativeRule.closeBounds.width == 380)
nativeRule.reveal({ { name = "Double", description = "ABV is doubled." }, { name = "Brain Fog", description = "Cards need more intoxication." } })
assert(nativeOk.visibility == 2, "Only the replacement hit area below the dialogue should be visible")

local function originalPart(name)
    return {
        GetFullName = function() return "Widget /Game/Template:WidgetTree." .. name end,
        IsA = function() return false end,
        RemoveFromParent = function(self) self.detached = true end,
        SetVisibility = hidden.SetVisibility,
        SetRenderOpacity = function(self, value) self.opacity = value end
    }
end
local function panel(children)
    return {
        GetFullName = function() return "Widget /Game/Template:WidgetTree.Overlay" end,
        IsA = function(_, kind) return kind == "/Script/UMG.PanelWidget" end,
        GetChildrenCount = function() return #children end,
        GetChildAt = function(_, index) return children[index + 1] end,
        SetVisibility = hidden.SetVisibility,
        SetRenderOpacity = function(self, value) self.opacity = value end
    }
end
do
    local function part(name)
        local w = object(originalPart(name))
        function w:SetText(text) self.text = text end
        return w
    end
    local menuButton, glyph = part("OpenButton"), part("KeyGlyph")
    local key = panel({menuButton, glyph})
    local statusList, solo, band = part("StatusList"), part("MenuButtons"), part("RoundBox")
    local content = panel({solo, statusList, band})
    content.GetFullName = function() return "Widget /Template:WidgetTree.Content" end
    function content:AddChildToCanvas(child)
        assert(child == band and child.detached)
        return { SetPosition = function() end, SetSize = function() end }
    end
    local children = {content, part("WB_Common_Frame"), part("GameLevelRoundText"), part("ExitFade")}
    for _, name in ipairs({"Label_Alcohol","Label_LP","Label_InitialHand","Label_HandLimit",
        "AlcoholMaxValueText","LPValueText","InitialHandValueText","HandLimitValueText","LPBonusText"}) do
        children[#children+1] = part(name)
    end
    local menu = panel(children)
    local find = StaticFindObject
    function StaticFindObject(path)
        if path ~= "/Script/UMG.Default__WidgetBlueprintLibrary" then return find(path) end
        return { Create = function(_, _, cls)
            local roots = {WB_GameMenu_OpenButton_C=key, WB_GameMenu_C=menu}
            return {WidgetTree={RootWidget=assert(roots[cls:match("[^.]+$")])}}
        end }
    end
    local button = module.menuButton({}, valid)
    assert(button.display == key and button.button == menuButton and button.label == glyph and glyph.text == "Esc")
    local frame = module.matchMenu({}, valid)
    assert(frame.layout == menu and frame.title == children[3] and frame.values.cap == children[12])
    assert(solo.visibility == 1 and statusList.visibility ~= 1 and band.visibility == 3 and children[13].visibility == 1)
    StaticFindObject = find
end

local currentParts = {}
for _, name in ipairs({ "TextBlock_Round_1", "ImageBar", "TextBlock_SkillName", "ImageBar2", "TextBlock_SkillName2" }) do
    currentParts[#currentParts + 1] = originalPart(name)
end
local guide = originalPart("WB_Guide_Button")
guide.OpenButton = { WidgetStyle = {} }
local current = { WidgetTree = { RootWidget = panel({ currentParts[1],
    panel({ currentParts[2], currentParts[3], guide }), panel({ currentParts[4], currentParts[5] }) }) } }
local scoreText, limitText, headingText, line = originalPart("TextBlock_Score"), originalPart("TextBlock_MAX"),
    originalPart("TextBlock_Name"), originalPart("Image_135")
local scorePanel = panel({ headingText, scoreText, line, limitText })
local scoreTemplate = { WidgetTree = { RootWidget = scorePanel } }
local category, oldValue = originalPart("Text_Category"), originalPart("Text_Old")
local status = { Text_Category = category, Text_Old = oldValue }
function StaticFindObject(name)
    if name == "/Script/UMG.Default__WidgetBlueprintLibrary" then
        return { Create = function(_, _, class)
            if class:find("CurrentFamRule", 1, true) then return current end
            if class:find("StatusUp", 1, true) then return status end
            if class:find("WB_MainGame_Board_Score", 1, true) then return scoreTemplate end
            return { OkButton = nativeOk }
        end }
    end
    return name
end
local ruleParts = { module.currentRules({}, valid) }
for index, expected in ipairs(currentParts) do
    assert(ruleParts[index] == expected and expected.detached and expected.opacity == 1)
end
assert(ruleParts[6] == guide.OpenButton.WidgetStyle and not guide.detached)
local score = module.scoreVisual({}, valid)
assert(score.layout == scorePanel and score.current == scoreText and score.limit == limitText and
    score.heading == headingText and not scoreText.detached and not line.detached)
local categoryText, countText = module.resultRow({}, valid)
assert(categoryText == category and countText == oldValue and oldValue.detached)
assert(module.resultButton({}, valid).style == nativeOk.NavButton.WidgetStyle)

local playerGlove = {
    SetVisibility = hidden.SetVisibility,
    SetRenderTransformPivot = function(self, value) self.pivot = value end,
    SetRenderScale = function(self, value) self.scale = value end,
    SetRenderTranslation = function(self, value) self.translation = value end,
    AddToViewport = function(self, order) self.stack = order end
}
function StaticFindObject(name)
    if name == "/Script/UMG.Default__WidgetBlueprintLibrary" then
        return { Create = function() return playerGlove end }
    end
    if name == "/Script/UMG.Default__WidgetLayoutLibrary" then
        return {
            GetViewportSize = function() return { X = 1152, Y = 648 } end,
            GetViewportScale = function() return 0.8 end
        }
    end
    return name
end
local cheer = assert(module.startPlayerClip({}, "cheer", valid, 0))
assert(cheer.widget.pivot.X == 1 and not cheer.widget.translation)
local drink = assert(module.startPlayerClip({}, "drink", valid, 0))
assert(drink.widget.pivot.X == 1 and math.abs(drink.widget.translation.X - 326.4) < 0.01 and drink.widget.translation.Y == 0)
assert(drink.widget.Texture2DArray:find("T2DArray_Player_Drink", 1, true))

do
    local savedFind, latest, mode, nextEffect = StaticFindObject
    local closed = 0
    local player = { Close = function() closed = closed + 1 end, IsPlaying = function() return false end }
    local library = { Create = function()
        latest = {
            AddToViewport = function(self)
                self.visible = true
                if mode ~= "late" then self["Spawned PPVolume"] = { PostProcess = nextEffect } end
                if mode == "failure" then error("forced widget setup failure") end
            end,
            IsInViewport = function(self) return self.visible end,
            RemoveFromParent = function(self)
                self.visible = false
                self["Spawned PPVolume"] = nil
            end
        }
        return latest
    end }
    StaticFindObject = function(name)
        if name == "/Script/UMG.Default__WidgetBlueprintLibrary" then return library end
        if name:find("MP_MainGame_Runskill",1,true) then return player end
        return savedFind(name)
    end
    local function start(kind, how)
        mode, nextEffect = how, { bEnabled = true, BlendWeight = 1 }
        return module.startTrick({}, {kind = kind}, valid, log), nextEffect
    end
    local skip, first = start("doping")
    assert(first.bEnabled and first.BlendWeight == 1 and latest.visible)
    module.stopTrick(skip,valid)
    assert(not first.bEnabled and first.BlendWeight == 0 and not latest.visible and closed == 1)
    local follow, second = start("check")
    module.stopTrick(skip,valid)
    assert(second.bEnabled and second.BlendWeight == 1 and latest.visible and closed == 1)
    latest:RemoveFromParent()
    assert(module.trickFinished(follow,valid,follow.since+5))
    module.stopTrick(follow,valid)
    assert(not second.bEnabled and second.BlendWeight == 0 and closed == 2)
    local timeout, late = start("double","late")
    latest["Spawned PPVolume"] = { PostProcess = late }
    assert(module.trickFinished(timeout,valid,timeout.since+5))
    module.stopTrick(timeout,valid)
    assert(not late.bEnabled and late.BlendWeight == 0 and closed == 3)
    assert(not pcall(start,"ruleFallback","failure"))
    assert(not nextEffect.bEnabled and nextEffect.BlendWeight == 0 and not latest.visible and closed == 4)
    StaticFindObject = savedFind
end

local viewOfRound = { selfId = 1, last = { entries = { { id = 1, status = "" }, { id = 2, status = "" } } } }
local effect = {
    ChobiSetDrunkEnabled = function(self, enabled) self.enabled = enabled end,
    ChobiSetDrunkLevel = function(self, level) self.level = level end,
    K2_DestroyActor = function(self) self.deleted = true end
}
local fades, stopped, spawnedEffects = {}, 0, 0
local blackoutScene = { valid = valid, log = log, controller = {},
    world = { SpawnActor = function()
        spawnedEffects = spawnedEffects + 1
        return effect
    end },
    camera = {
        StartCameraFade = function(_, from, to, _, color, _, hold)
            assert(color.R == 0 and color.G == 0 and color.B == 0)
            fades[#fades + 1] = { from = from, to = to, hold = hold }
        end,
        StopCameraFade = function() stopped = stopped + 1 end
    } }
assert(not module.startDrunkPlayback(blackoutScene, viewOfRound, 0) and not module.tickDrunkPlayback(blackoutScene, 1))
viewOfRound.last.entries[2].status = "Knocked Out"
assert(module.startDrunkPlayback(blackoutScene, viewOfRound, 0) == "Someone got knocked out" and spawnedEffects == 0)
assert(module.tickDrunkPlayback(blackoutScene, 1) and fades[1].to == 1 and fades[1].hold)
local active, sway, fade = module.tickDrunkPlayback(blackoutScene, 1.275)
assert(active and not sway and math.abs(fade - 0.5) < 0.01)
assert(module.tickDrunkPlayback(blackoutScene, 2) and fades[2].from == 1 and fades[2].to == 0)
assert(not module.tickDrunkPlayback(blackoutScene, 3) and stopped == 1 and #fades == 2)
viewOfRound.selfId = 2
assert(module.startDrunkPlayback(blackoutScene, viewOfRound, 4) == "You got knocked out")
assert(spawnedEffects == 1 and effect.enabled and effect.level == 4)
active, sway, fade = module.tickDrunkPlayback(blackoutScene, 4.5)
assert(active and sway == 0.5 and fade == 0)
assert(module.tickDrunkPlayback(blackoutScene, 5) and not fades[3])
assert(module.tickDrunkPlayback(blackoutScene, 5.5) and fades[3].to == 1)
active, sway, fade = module.tickDrunkPlayback(blackoutScene, 6.2)
assert(active and sway > 0.9 and fade == 1)
assert(module.tickDrunkPlayback(blackoutScene, 6.5) and effect.deleted and fades[4].to == 0)
active, sway, fade = module.tickDrunkPlayback(blackoutScene, 6.825)
assert(active and not sway and math.abs(fade - 0.5) < 0.01)
assert(not module.tickDrunkPlayback(blackoutScene, 7.5) and stopped == 2 and #fades == 4)

local me = { id = 2, intox = 2, cap = 10 }
local selfView = { selfId = 2, players = { { id = 1, intox = 9, cap = 10 }, me } }
module.syncAlcohol(blackoutScene, selfView)
assert(not blackoutScene.drunkActor)
for _, v in ipairs({{3,1},{6,1},{7,2},{5,1},{0,0}}) do
    me.intox = v[1]
    module.syncAlcohol(blackoutScene, selfView)
    assert(blackoutScene.drunkLevel == v[2])
end
assert(spawnedEffects == 2 and not blackoutScene.drunkActor)
do
    local before = FindAllOf
    local pulse = {
        GetFullName = function() return "BCS_NegaPulseSubsystem test" end,
        GetWorld = function() return world end,
        ArmForDrinkAnimation = function(self, amount, bust)
            assert(amount == 6 and not bust)
            self.pending = true
            return true
        end,
        NotifyDrinkAnimationFinished = function(self) self.pending, self.playing = false, true end,
        IsPendingForResult = function(self) return self.pending end,
        IsPlaying = function(self) return self.playing end,
        Stop = function(self) self.pending, self.playing = false, false end
    }
    FindAllOf = function(name) assert(name == "BCS_NegaPulseSubsystem"); return {pulse} end
    local scene = { world = world, valid = valid, log = log }
    local entry = { cups = {{abv=3},{abv=3}}, status = "" }
    module.armDrinkPulse(scene,entry,1)
    assert(module.drinkPulsePlaying(scene,2,true) and pulse.playing)
    pulse.playing = false
    assert(not module.drinkPulsePlaying(scene,3) and not scene.drinkPulse)
    module.armDrinkPulse(scene,entry,4)
    assert(not module.drinkPulsePlaying(scene,11) and not pulse.pending)
    FindAllOf = before
end

local dialogueWorld = { GetAddress = function() return 42 end }
local dialogueWidget = {
    GetFullName = function() return "WB_MainGame_DialogueText_C Dialogue" end,
    GetWorld = function() return dialogueWorld end,
    GetRenderOpacity = function() return 0.8 end,
    RenderTransform = { Translation = { X = 8, Y = 12 }, Scale = { X = 1, Y = 1 },
        Shear = { X = 0, Y = 0 }, Angle = 2 },
    SetRenderTransform = function(self, transform) self.shownTransform = transform end,
    SetRenderOpacity = function(self, opacity) self.shownOpacity = opacity end
}
function FindAllOf(class)
    assert(class == "WB_MainGame_DialogueText_C")
    return { dialogueWidget }
end
blackoutScene.world = dialogueWorld
module.setDrunkDialogue(blackoutScene, { X = 5, Y = -5, shear = 0.08, angle = -1 }, 0.5)
assert(dialogueWidget.shownTransform.Translation.X == 13 and dialogueWidget.shownTransform.Angle == 1)
assert(dialogueWidget.shownOpacity == 0.4)
module.setDrunkDialogue(blackoutScene, nil, 1)
assert(dialogueWidget.shownTransform.Translation.X == 8 and dialogueWidget.shownOpacity == 0)
module.setDrunkDialogue(blackoutScene)
assert(dialogueWidget.shownOpacity == 0.8 and not blackoutScene.drunkDialogue)
print("Original-scene adapter: mirror turns and shared idle/action pose, rule dialogue, camera, and drinking glove verified.")
