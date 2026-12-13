local source = ...
package.path = (source:match("^(.*[/\\])") or "./") .. "?.lua;" .. package.path
local module = assert(loadfile(source))()

-- Exercise the renderer's seat binding without relying on screen coordinates from a live game window.
local methods = {}
local function create(kind)
    return setmetatable({ kind = kind, children = {}, visible = true, Font = {} }, { __index = methods })
end
local function addChild(self, child)
    self.children[#self.children + 1] = child
    local slot = create()
    slot.Padding, slot.Size = { Left = 0, Top = 0, Right = 0, Bottom = 0 }, { Value = 1, SizeRule = 0 }
    slot.HorizontalAlignment, slot.VerticalAlignment = 0, 0
    child.parent, child.Slot = self, slot
    return slot
end
methods.AddChildToCanvas = addChild
methods.AddChildToVerticalBox, methods.AddChildToHorizontalBox, methods.AddChildToOverlay = addChild, addChild, addChild
function methods:IsA(kind) return self.kind == kind end
function methods:GetAddress() return self.address or self end
function methods:GetParent() return self.parent end
function methods:GetChildrenCount() return #self.children end
function methods:GetChildAt(index) return self.children[index + 1] end
function methods:RemoveFromParent() end
function methods:ClearChildren() self.children = {} end
function methods:SetContent(value) self.content = value end
function methods:SetFont() end
function methods:SetJustification(value) self.justification = value end
function methods:SetRenderTransformPivot(value) self.pivot = value end
function methods:SetRenderTransformAngle(value) self.angle = value end
function methods:SetRenderScale(value) self.scale = value end
function methods:SetRenderShear(value) self.shear = value end
function methods:SetRenderTranslation(value) self.translation = value end
function methods:SetRenderOpacity(value) self.opacity = value end
function methods:SetAnchors() end
function methods:SetOffsets() end
function methods:SetZOrder(value) self.zOrder = value end
function methods:SetWidthOverride(value) self.widthOverride = value end
function methods:SetHeightOverride(value) self.heightOverride = value end
function methods:ClearWidthOverride() self.widthOverride = nil end
function methods:ClearHeightOverride() self.heightOverride = nil end
function methods:SetDesiredSizeOverride(value) self.artSize = value end
function methods:SetMinDesiredHeight() end
function methods:SetAlignment(value) self.alignment = value end
function methods:SetAutoSize(value) self.autoSize = value end
function methods:SetClipping(value) self.clipping = value end
function methods:SetStretch(value) self.stretch = value end
function methods:SetStretchDirection(value) self.stretchDirection = value end
function methods:SetHorizontalAlignment(value) self.HorizontalAlignment = value end
function methods:SetVerticalAlignment(value) self.VerticalAlignment = value end
function methods:SetPadding(value) self.Padding = value end
function methods:SetBrushColor(value) self.color = value end
function methods:SetBrushTintColor(value) self.tint = value end
function methods:SetBackgroundColor() end
function methods:SetColorAndOpacity(color) self.color = color end
function methods:SetText(text) self.text = text end
function methods:SetToolTipText(text) self.tooltip = text end
function methods:SetVisibility(value) self.visibility = value end
function methods:IsVisible() return self.visibility ~= 1 and self.visibility ~= 2 end
function methods:SetIsEnabled(value) self.enabled = value end
function methods:SetStyle(value) self.style = value end
function methods:SetFocused(value) self.focused = value end
function methods:IsHovered() return self.hovered == true end
function methods:SetBrushFromTexture(value, matchSize) self.texture, self.matchSize = value, matchSize end
function methods:SetBrushFromMaterial(value) self.material = value end
function methods:SetPosition(value) self.position = value end
function methods:SetSize(value) self.size = value end

function FText(text) return text end
function StaticFindObject() return nil end
function LoadAsset() end
local function createButton()
    local label = create()
    label.Slot = create()
    return { widget = create(), button = create(), label = label, resize = function() end }
end

local function makeView(count, self)
    local view = { settings = { mode = "party" }, phase = "act", active = self, selfId = self, round = 1,
        order = {}, players = {}, rules = {}, log = {}, cups = {},
        ["local"] = { need = 1, selected = 0, cards = {} } }
    for index = 1, count do
        view.players[index] = { id = index, name = "酒客 " .. index, lives = 3, intox = index, cap = 34 }
        view.order[index] = index
    end
    for index = 1, count * 2 - 1 do view.cups[index] = { id = index } end
    return view
end

local screen = module.attach(create(), create(), { NavText = {} }, create, createButton, function(value) return value ~= nil end,
    function() return false end, function() end)
local originalHeading, originalBar, originalName = create(), create(), create()
local nativeScreen = module.attach(create(), create(), { NavText = {} }, create, createButton,
    function(value) return value ~= nil end, function() return false end, function() end,
    { duelHand = create, scoreVisual = function()
        local layout = create("/Script/UMG.VerticalBox")
        local heading, current, limit = create(), create(), create()
        layout:AddChildToVerticalBox(heading):SetPadding({ Left = 0, Top = 11, Right = 0, Bottom = 3 })
        layout:AddChildToVerticalBox(current)
        layout:AddChildToVerticalBox(limit)
        function layout:GetChildAt(index)
            local child = self.children[index + 1]
            if child == heading then
                return setmetatable({ address = child, Slot = child.Slot }, { __index = methods })
            end
            return child
        end
        return { layout = layout, heading = heading, current = current, limit = limit }
    end,
        glassLabel = create,
        currentRules = function() return originalHeading, originalBar, originalName, create(), create() end })
nativeScreen.originalScene = true
assert(nativeScreen.ruleRail.heading == originalHeading and nativeScreen.ruleRail.entries[1].bar == originalBar)
assert(nativeScreen.ruleRail.entries[1].name == originalName and originalHeading.text == "梵诡")
local belowFrame, aboveFrame = table.unpack(nativeScreen.drunkLayers)
do
    local copied, clicked = false, nativeScreen.clicked
    nativeScreen.clicked = function(item) return item == nativeScreen.reconnectCopy end
    module.reconnect(nativeScreen, "等待重连　2 号席 · 178 秒", true, function() copied = true; return true end)
    assert(nativeScreen.reconnectText:IsVisible() and nativeScreen.reconnectCopy.display:IsVisible() and copied)
    module.reconnect(nativeScreen, nil, false)
    assert(not nativeScreen.reconnectText:IsVisible() and not nativeScreen.reconnectCopy.display:IsVisible())
    module.reconnect(nativeScreen, "等待重连　3 号席 · 170 秒", false)
    assert(nativeScreen.reconnectText:IsVisible() and not nativeScreen.reconnectCopy.display:IsVisible())
    module.reconnect(nativeScreen, nil, false)
    nativeScreen.clicked = clicked
end
assert(nativeScreen.drunkBoard.layer:GetParent() == belowFrame and nativeScreen.state:GetParent() == aboveFrame)
assert(belowFrame.Slot.zOrder < nativeScreen.cardFrameSlot.zOrder and aboveFrame.Slot.zOrder > nativeScreen.cardFrameSlot.zOrder)
assert(nativeScreen.cardFrame:GetParent() == nativeScreen.root and nativeScreen.leave.display:GetParent() == nativeScreen.root)
do
    local timer, finder = nativeScreen.timer, StaticFindObject
    local x, y, w, h = timer.slot.position.X, timer.slot.position.Y, timer.slot.size.X, timer.slot.size.Y
    assert(x > 1500 and y > 145 and x + w < 1780 and y + h < 935)
    for _, control in ipairs({ nativeScreen.leave, nativeScreen.status, nativeScreen.reconnectCopy }) do
        assert(x + w < control.x or control.x + control.width < x or y + h < control.y or control.y + control.height < y)
    end
    assert(timer.layer:GetParent() == nativeScreen.movieVote.display:GetParent() and not timer.layer:IsVisible())
    StaticFindObject = function(path) if path:find("_Number_blackborder") then return path end end
    module.turnTimer(nativeScreen, 60)
    assert(timer.layer:IsVisible() and not timer.text:IsVisible() and timer.digits[1].cell.heightOverride == 73)
    assert(timer.digits[1].key == "N2_6_Number_blackborder" and timer.digits[2].key == "N2_0_Number_blackborder")
    assert(timer.digits[1].image.color.G > .8)
    module.turnTimer(nativeScreen, 10)
    assert(timer.digits[1].image.color.G < .2)
    module.turnTimer(nativeScreen, 1)
    assert(not timer.digits[2].cell:IsVisible())
    StaticFindObject = finder
    module.turnTimer(nativeScreen, 8)
    assert(timer.text:IsVisible() and timer.text.text == "8")
    module.turnTimer(nativeScreen, nil)
    assert(not timer.layer:IsVisible())
end
nativeScreen.cardFrameReady = true
local oldFinder = StaticFindObject
function StaticFindObject(path)
    if path:find("/EVENT_020/T_EVENT_020_00", 1, true) then return { name = path } end
    return oldFinder(path)
end
module.setDrunkPresentation(nativeScreen, 0.4, 0.5)
assert(nativeScreen.drunkIndex == 1 and nativeScreen.drunkFrames[1]:IsVisible())
module.setDrunkPresentation(nativeScreen, 0.65, 0.5)
assert(nativeScreen.drunkIndex == 2 and not nativeScreen.drunkFrames[1]:IsVisible())
module.setDrunkPresentation(nativeScreen, 1.25, 0.5)
assert(nativeScreen.drunkIndex == 3 and nativeScreen.drunkFrames[3]:IsVisible())
StaticFindObject = oldFinder
assert(belowFrame.translation.X ~= 0 and belowFrame.translation.X == aboveFrame.translation.X)
assert(belowFrame.angle == aboveFrame.angle and belowFrame.shear.X == aboveFrame.shear.X)
assert(belowFrame.opacity == 0.5 and aboveFrame.opacity == 0.5)
assert(nativeScreen.cardFrame:IsVisible() and not nativeScreen.cardFrame.opacity and not nativeScreen.leave.display.opacity)
assert(not nativeScreen.cardFrame.translation and not nativeScreen.leave.display.translation)
module.setDrunkPresentation(nativeScreen, nil, 0.25)
assert(not nativeScreen.drunkIndex and not nativeScreen.drunkFrames[3]:IsVisible())
assert(belowFrame.translation.X == 0 and aboveFrame.shear.X == 0 and aboveFrame.opacity == 0.75)
assert(nativeScreen.cardFrame:IsVisible())
module.setDrunkPresentation(nativeScreen)
assert(belowFrame.opacity == 1 and aboveFrame.opacity == 1 and not nativeScreen.cardFrame:IsVisible())
assert(nativeScreen.cards[1].placement.zOrder > nativeScreen.cups[1].placement.zOrder)
local ribbonClick = module.clickPoint(806, 344, 923, 520)
assert(module.hit(nativeScreen.confirm, ribbonClick), "The visible 对决 ribbon must accept clicks")
assert(not module.hit(nativeScreen.confirm, module.clickPoint(806, 425, 923, 520)),
    "The empty area below 对决 must not submit a selection")
local normalRibbon, readyRibbon = {}, {}
nativeScreen.confirm.idleTexture, nativeScreen.confirm.readyTexture = normalRibbon, readyRibbon
do
    local shuffle = require("glass_shuffle")
    local function sample(tick, from, to, rank)
        return shuffle.sample(tick / 24000, from, to, rank)
    end
    local x, h, b = sample(4000, -26, 26, 1)
    assert(x == -26 and h == 0 and b < 1)
    x, h, b = sample(8800, -26, 26, 1)
    assert(x == 0 and h == 1 and b == 0)
    x, h = sample(12800, 26, -26, 0)
    assert(x == 3 and h == 1)
    x, h = sample(16800, 26, -26, 0)
    assert(x == -26 and h == 0)
    x, h, b = sample(28000, -26, 26, 1)
    assert(x == 26 and h == 0 and b == 1)
    local sampleView = makeView(4, 1)
    sampleView.shuffleId = "1:normal:1"
    nativeScreen.glass = true
    module.refresh(nativeScreen, sampleView, function() end, function() end)
    assert(nativeScreen.shuffle and not nativeScreen.cups[1].run and not nativeScreen.cups[1].question.size:IsVisible())
    local first = nativeScreen.shuffle
    shuffle.update(nativeScreen, first.started + first.intro + 0.4)
    assert(nativeScreen.cups[1].display.translation.Y < 0)
    module.refresh(nativeScreen, sampleView, function() end, function() end)
    assert(nativeScreen.shuffle == first)
    shuffle.update(nativeScreen, first.started + first.intro + 1.2)
    module.refresh(nativeScreen, sampleView, function() end, function() end)
    assert(not nativeScreen.shuffle and nativeScreen.cups[1].run and nativeScreen.cups[1].question.size:IsVisible())
    sampleView.active, sampleView.shuffleId = 2, "1:normal:2"
    sampleView.cups[1].selectedBy = 1
    sampleView.cups[2].slot, sampleView.cups[5].slot = 5, 2
    module.refresh(nativeScreen, sampleView, function() end, function() end)
    local turn = nativeScreen.shuffle
    assert(turn and turn.intro == 0 and not turn.order[1] and turn.order[2].from == 2 and turn.order[2].to == 5)
    shuffle.update(nativeScreen, turn.started + 2)
    assert(not nativeScreen.shuffle and nativeScreen.cups[2].display.translation.X == 0)
    nativeScreen.glass = nil
end
local nativeView = makeView(4, 1)
nativeScreen.nativeMatEdge = { x = 940, y = 580 }
nativeScreen.nativeCupPoints = { [1] = { x = 680, y = 470, height = 110, question = { x = 680, y = 390, height = 100 } } }
module.refresh(nativeScreen, nativeView, function() end, function() end)
assert(nativeScreen.cups[1].y + nativeScreen.cups[1].height == 525)
local vessel = nativeScreen.cups[1]
local labelPosition = vessel.question.slot.position
assert(vessel.label.text == "" and vessel.question.size:IsVisible())
assert(vessel.x + labelPosition.X + 100 == 680 and vessel.y + labelPosition.Y + 50 == 390)
assert(nativeScreen.stateSlot.position.X == 484 and nativeScreen.stateSlot.position.Y == 588)
nativeScreen.nativeMatEdge = { x = 940, y = 618 }
module.syncTable(nativeScreen, nativeView)
assert(nativeScreen.stateSlot.position.Y == 626)
module.setMeterCloseup(nativeScreen, true)
module.syncTable(nativeScreen, nativeView)
assert(nativeScreen.stateSlot.position.Y == 958)
module.setMeterCloseup(nativeScreen, false)
nativeScreen.nativeCupPoints = { [1] = { x = 690, y = 695, height = 110 } }
nativeScreen.cupProjection = true
module.syncTable(nativeScreen, nativeView)
assert(nativeScreen.cups[1].y + nativeScreen.cups[1].height == 750)
assert(not nativeScreen.cups[2].display:IsVisible())
nativeScreen.cupProjection = nil
assert(nativeScreen.duelHand:IsVisible() and nativeScreen.confirm.ribbon.texture == normalRibbon)
assert(not nativeScreen.confirm.button.enabled)
nativeScreen.cups[1].run()
module.refresh(nativeScreen, nativeView, function() end, function() end)
assert(nativeScreen.confirm.button.enabled and nativeScreen.confirm.ribbon.texture == readyRibbon)
module.hideDuel(nativeScreen)
assert(not nativeScreen.confirm.display:IsVisible() and not nativeScreen.duelHand:IsVisible())

nativeScreen.statusAvailable = true
nativeScreen.pendingCups = {}
local checkView = makeView(2, 1)
checkView.cups[1].visible = { name = "地狱生命之水", abv = 9 }
checkView.cups[2].visible = { name = "别西卜波本", abv = 5 }
local function refreshCheckView()
    module.refresh(nativeScreen, checkView, function() end, function() end)
end
refreshCheckView()
module.tick(nativeScreen)
assert(nativeScreen.inspection:IsVisible() and nativeScreen.inspection.text == "地狱生命之水")
assert(nativeScreen.cups[1].label.text == "9" and nativeScreen.cups[3].question.size:IsVisible())
nativeScreen.cups[2].button.hovered = true
module.tick(nativeScreen)
assert(nativeScreen.inspection.text == "别西卜波本")
nativeScreen.cups[2].button.hovered = false
do
    local finder = StaticFindObject
    local texture = {}
    StaticFindObject = function(path)
        if path:find("T_CARD_I_02_Baddrunk_510_LEVEL1.T_CARD_I_02_Baddrunk_510_LEVEL1", 1, true) then return texture end
        return finder(path)
    end
    checkView["local"].cards = { { uid = 32, id = "badDrunk", name = "烂醉", level = 0, target = "passive",
        details = "每杯醉酒值 +1，剩余 2 回合。", disabled = "被动牌，无需使用。" } }
    refreshCheckView()
    local card = nativeScreen.cards[1]
    assert(card.face.texture == texture and not card.run and card.display:IsVisible())
    card.button.hovered = true
    module.tick(nativeScreen)
    assert(nativeScreen.cardInfo.title.text == "烂醉 Lv.1" and nativeScreen.cardInfo.detail.text:find("+1", 1, true))
    assert(nativeScreen.cardInfo.gate.text:find("被动牌", 1, true))
    card.button.hovered = false
    checkView["local"].cards = {}
    StaticFindObject = finder
    refreshCheckView()
    module.tick(nativeScreen)
end
do
    for count = 2, 4 do
        for own = 1, count do
            local game = makeView(count, own)
            local kiss = { uid = 31, id = "kiss", name = "呕吐之吻", target = "player", level = 3, disabled = "" }
            game["local"].cards = {kiss}
            nativeScreen.targetCard = kiss
            local picked
            module.refresh(nativeScreen, game, function(kind, uid, id)
                assert(kind == "play" and uid == 31)
                picked = id
            end, function() end)
            assert(#nativeScreen.targets == count - 1)
            for index = 1, count do
                local btn = nativeScreen.seats[index].target
                if index == own then assert(not btn.run)
                else
                    assert(btn.x > 92 and btn.x + btn.width < 1828 and btn.height >= 56)
                    assert(btn.y + btn.height < 375 or btn.x + btn.width < 520 or btn.x > 1400)
                    btn.run()
                    assert(picked == index)
                end
            end
        end
    end
    nativeScreen.targetCard = nil
    local full = makeView(4, 1)
    for i=1,7 do full["local"].cards[i] = { uid=i, id="check", name="查验", level=0, target="glass", disabled="" } end
    module.refresh(nativeScreen, full, function() end, function() end)
    for i=1,7 do
        local c = nativeScreen.cards[i]
        local radians = math.abs(math.rad(c.angle))
        assert(c.y + (c.height * (1 + math.cos(radians)) + c.width * math.sin(radians)) / 2 < 1080)
    end
    refreshCheckView()
end
local aimed = { uid = 12, name = "查验", target = "glass", level = 0 }
nativeScreen.targetCard = aimed
refreshCheckView()
assert(nativeScreen.status.label.text == "查看状态" and nativeScreen.status.run)
nativeScreen.status.run()
module.setMeterCloseup(nativeScreen, true)
refreshCheckView()
module.tick(nativeScreen)
assert(nativeScreen.status.label.text == "返回" and #nativeScreen.controls == 1)
assert(not nativeScreen.cups[1].display:IsVisible() and not nativeScreen.inspection:IsVisible() and
    not nativeScreen.cardInfo.panel:IsVisible())
nativeScreen.status.run()
module.setMeterCloseup(nativeScreen, false)
refreshCheckView()
assert(nativeScreen.targetCard == aimed and nativeScreen.cups[1].run and nativeScreen.status.label.text == "查看状态")
nativeScreen.targetCard = nil
checkView.active = 2
refreshCheckView()
assert(not nativeScreen.status.run and not nativeScreen.status.display:IsVisible())
checkView["local"].cards = { { uid = 12, id = "check", name = "查验", target = "glass", level = 0, disabled = "" } }
checkView["local"].selected = 1
checkView.cups[1].selectedBy = 1
refreshCheckView()
local waitingCard = nativeScreen.cards[1]
assert(waitingCard.display:IsVisible() and not waitingCard.run and not nativeScreen.cups[1].display:IsVisible())
assert(waitingCard.x == 152 and waitingCard.y == 836 and waitingCard.height == 85 and waitingCard.angle == 0)

local action
local function refresh(view)
    action = nil
    module.refresh(screen, view, function(kind, subject) action = { kind, subject }; return true end, function() end)
end

local view = makeView(4, 3)
view.cups[3].selectedBy = 2
view.cups[4].broken = true
local detailBackground, detailRibbon = {}, {}
local greedSoulArt, gluttonySoulArt = {}, {}
local cardFrame = {}
local glassTexture = {}
local diceFive, diceSix = {}, {}
function StaticFindObject(path)
    if path:find("/daialgue_0316.daialgue_0316", 1, true) then return detailBackground end
    if path:find("/T_MainGame_BeforeStart_V2_Obi.T_MainGame_BeforeStart_V2_Obi", 1, true) then return detailRibbon end
    if path:find("T_GHOST_A_01_SpecialTrick_090_Menu_0001.", 1, true) then return greedSoulArt end
    if path:find("/T_MainGame_RunSkillFrame.T_MainGame_RunSkillFrame", 1, true) then return cardFrame end
    if path:find("/T_GLASS_A_TYPEA_LOOP_0001.T_GLASS_A_TYPEA_LOOP_0001", 1, true) then return glassTexture end
    if path:find("/N2_5_Number_blackborder.", 1, true) then return diceFive end
    if path:find("/N2_6_Number_blackborder.", 1, true) then return diceSix end
    assert(path ~= "/Script/Engine.Default__KismetRenderingLibrary", "Table artwork must not be imported")
end
local duel = makeView(2, 1)
duel.settings.mode = "duel"
module.loadArt(screen)
refresh(view)
local self, left, far, right = screen.seats[3], screen.seats[4], screen.seats[1], screen.seats[2]
assert(screen.cups[1].placement.zOrder > far.artSlot.zOrder and
    screen.cups[1].placement.zOrder > far.motionSlot.zOrder)
assert(left.art.shear.Y * right.art.shear.Y < 0)
assert(left.art.scale.X < 1 and right.art.scale.X < 1)
assert(left.motion.shear.Y == left.art.shear.Y and right.motion.shear.Y == right.art.shear.Y)
assert(far.art.shear.Y == 0 and self.art.shear.Y == 0)
assert(self.artSlot.position.Y > left.artSlot.position.Y and self.artSlot.position.Y > right.artSlot.position.Y)
assert(left.artSlot.position.X < far.artSlot.position.X and far.artSlot.position.X < right.artSlot.position.X)
assert(far.artSlot.position.Y < left.artSlot.position.Y and far.artSlot.position.Y < right.artSlot.position.Y)
view.order = { 3, 1, 4, 2 }
local beforeOrderChange = screen.seats[1].scoreX
refresh(view)
assert(screen.seats[1].scoreX == beforeOrderChange)
assert(screen.cups[1].placement.position.Y == screen.cups[7].placement.position.Y)
assert(module.hit(screen.cups[1], module.clickPoint(screen.cups[1].x / 2 + 140,
    screen.cups[1].y / 2 + 1, 1240, 540)))
assert(not screen.cups[3].display:IsVisible() and not screen.cups[4].button.enabled)
assert(not screen.dice.backdrop:IsVisible())
screen.cups[1].run()
assert(action == nil)
refresh(view)
assert(screen.confirm.button.enabled and screen.confirm.label.text == "对决")
assert(screen.cups[1].image:IsVisible() and screen.pendingCups[1])
screen.cups[1].run()
refresh(view)
assert(not screen.confirm.button.enabled and not screen.pendingCups[1] and not action)
screen.cups[1].run()
refresh(view)
screen.confirm.run()
assert(action[1] == "confirm-cups" and action[2] == 1)
screen.cupConfirmation = { at = 7.5, round = view.round, kind = view.kind, mask = 1 }
refresh(view)
assert(not screen.confirm.display:IsVisible() and screen.cups[1].run == nil)
assert(module.takeCupConfirmation(screen, view, 7.499) == nil and screen.cupConfirmation)
assert(module.takeCupConfirmation(screen, view, 7.5) == 1 and not screen.cupConfirmation)
screen.cupConfirmation = { at = 8.5, round = view.round, kind = view.kind, mask = 1 }
view.active = 2
assert(module.takeCupConfirmation(screen, view, 8.5) == nil and not screen.cupConfirmation)
view.active = view.selfId

local perspective = makeView(4, 1)
local texture = {}
for seat = 2, 4 do nativeScreen.faces[seat] = { texture = texture, aspect = 1.2 } end
module.loadArt(nativeScreen)
nativeScreen.cardView = true
module.refresh(nativeScreen, perspective, function() end, function() end)
assert(nativeScreen.cardFrame:IsVisible() and nativeScreen.cardFrame.texture == cardFrame)
nativeScreen.cardView = false
local nativeLeft, nativeFar, nativeRight = nativeScreen.seats[2], nativeScreen.seats[3], nativeScreen.seats[4]
assert(nativeLeft.art:IsVisible() and nativeRight.art:IsVisible() and nativeLeft.art.texture == texture)
assert(nativeLeft.art.pivot.Y == 1 and nativeRight.art.pivot.Y == 1)
assert(nativeLeft.nameSlot.position.Y >= 328, "The left name stays below the bottle rail")
assert(math.abs(nativeLeft.art.shear.Y + nativeRight.art.shear.Y) < 0.0001)
assert(math.abs(nativeLeft.art.scale.X - nativeRight.art.scale.X) < 0.0001)
local function bottom(seat) return seat.artSlot.position.Y + seat.artSlot.size.Y end
assert(bottom(nativeLeft) == bottom(nativeRight) and bottom(nativeLeft) > bottom(nativeFar))
module.refresh(nativeScreen, makeView(3, 1), function() end, function() end)
assert(not nativeScreen.cardFrame:IsVisible())
assert(nativeLeft.position == "far" and nativeLeft.art.shear.Y == 0 and nativeLeft.art.scale.X == 1)
assert(nativeFar.position == "right" and nativeFar.art.shear.Y > 0 and not nativeRight.art:IsVisible())
local twoSeats = makeView(2, 1)
nativeScreen.faces[2] = nil
module.refresh(nativeScreen, twoSeats, function() end, function() end)
assert(nativeLeft.scoreX == module.barPositions.far.scoreX and nativeLeft.nameSlot.size.Y == 42)

view["local"].need = 2
refresh(view)
assert(not screen.confirm.button.enabled)
screen.cups[2].run()
refresh(view)
assert(screen.confirm.button.enabled)
screen.confirm.run()
assert(action[1] == "confirm-cups" and action[2] == 3)

view.phase, view.active = "dice", nil
view.dice = { kind = "normal", candidates = { 1, 2, 3, 4 }, results = {}, history = {} }
view.round = 0
refresh(view)
local soulUI = screen.dice.souls
assert(not soulUI.layer:IsVisible() and not soulUI.skip.run)
assert(screen.dice.backdrop:IsVisible() and screen.dice.primary.button.enabled)
assert(screen.dice.background:IsVisible() and screen.dice.background.texture == detailBackground)
assert(screen.dice.title.color.SpecifiedColor.R == 1 and screen.dice.title.color.SpecifiedColor.G == 1)
assert(screen.dice.primary.label.Font.Size == 22)
for _, other in ipairs(screen.dice.others) do assert(other.name.text ~= "你" and other.score.text == "待掷") end
assert(not screen.cups[1].display:IsVisible())
screen.dice.primary.run()
assert(action[1] == "roll")
local time = os.clock
local rollStart = screen.dice.roll.since
os.clock = function() return rollStart + 0.10 end
refresh(view)
module.tick(screen)
local firstFace = screen.dice.face.text
os.clock = function() return rollStart + 0.25 end
module.tick(screen)
assert(screen.dice.face.text ~= firstFace)
view.dice.results["3"] = 5
view.dice.results["2"] = 6
view.lastRolls = { ["3"] = { point = 5, revision = 2 } }
refresh(view)
os.clock = function() return rollStart + 0.75 end
module.tick(screen)
assert(screen.dice.face.text == "5" and screen.dice.faceDigits:IsVisible())
assert(screen.dice.digits[1].image.texture == diceFive)
os.clock = function() return rollStart + 1.3 end
module.tick(screen)
os.clock = time
refresh(view)
assert(not screen.dice.primary.display:IsVisible() and screen.dice.status.text == "等待其他玩家掷骰")
assert(screen.dice.others[2].name.text == "右席" and screen.dice.others[2].digits[1].image.texture == diceSix)
assert(screen.dice.others[2].digitSlot.position.Y - screen.dice.others[2].nameSlot.position.Y == 8)

view.phase = "souls"
view.dice.results["1"], view.dice.results["4"] = 3, 4
view.dice.history = { view.dice.results }
view.dice.leader = 2
view["local"].soulOptions = {
    { key = "mammotreau", name = "贪婪之魂Ⅴ", drink = "玛门君度", multiplier = 2 },
    { key = "lucifabsinthe", name = "傲慢之魂Ⅴ", drink = "路西法苦艾酒", multiplier = 2 },
    { key = "beelzebourbon", name = "暴食之魂Ⅴ", drink = "别西卜波本", multiplier = 2 }
}
screen.dice.roll = { since = os.clock(), revision = 1, sides = 6 }
refresh(view)
assert(not soulUI.layer:IsVisible() and not soulUI.skip.run)
screen.dice.roll = nil
refresh(view)
assert(soulUI.layer:IsVisible() and soulUI.background.texture == detailBackground)
assert(soulUI.icons[1].widget.texture == greedSoulArt and soulUI.icons[1].widget.visibility == 3)
assert(soulUI.choices[1].width >= 200 and soulUI.choices[1].y > screen.dice.primary.y)
assert(soulUI.choices[1].label.text == "" and screen.dice.title.text == "掷骰结果")
assert(not screen.dice.primary.run and soulUI.skip.y > soulUI.choices[1].y + soulUI.choices[1].height)
assert(soulUI.skip.label.text == "跳过" and not screen.drinkInfo.panel:IsVisible())
soulUI.choices[1].button.hovered = true
module.tick(screen)
assert(screen.drinkInfo.panel:IsVisible() and screen.drinkInfo.name.text == "贪婪之魂Ⅴ")
assert(screen.drinkInfo.degree.text == "玛门君度抽取权重 ×2")
assert(screen.drinkInfo.reward.text == "整局全桌生效，同魂只计一次")
soulUI.choices[1].button.hovered = false
module.tick(screen)
assert(not screen.drinkInfo.panel:IsVisible())
soulUI.choices[1].run()
assert(action[1] == "choose-soul" and action[2] == 1)
soulUI.skip.run()
assert(action[1] == "choose-soul" and action[2] == 0)
view["local"].soulOptions = nil
refresh(view)
assert(not soulUI.layer:IsVisible() and not soulUI.skip.run and screen.dice.status.text == "等待其他玩家")

view.phase, view.active = "direction", 3
refresh(view)
assert(screen.dice.primary.width == screen.dice.secondary.width)
assert(screen.dice.primary.height == screen.dice.secondary.height)
screen.dice.secondary.run()
assert(action[1] == "direction" and action[2] == -1)

refresh(makeView(2, 2))
assert(not screen.dice.background:IsVisible())
assert(screen.seats[2].artSlot.position.Y > screen.seats[1].artSlot.position.Y)
assert(screen.seats[2].artSlot.position.X == screen.seats[1].artSlot.position.X + 1)
assert(not screen.seats[3].nameFit:IsVisible() and not screen.cups[4].display:IsVisible())
local customScreen = module.attach(create(), create(), { NavText = {} }, create, createButton, function() return true end,
    function() return false end, function() end)
customScreen.originalScene = true
customScreen.faces = { [1] = { texture = "b12", aspect = 1.05 }, [2] = { texture = "a08", aspect = 0.9 },
    [4] = { texture = "a06", aspect = 1.1 } }
local customView = makeView(4, 2)
module.refresh(customScreen, customView, function() end, function() end)
assert(customScreen.seats[1].art.texture == "b12" and customScreen.seats[1].art:IsVisible())
local illustrated = customScreen.seats[1]
assert(illustrated.scoreX ==
    math.min(1774, illustrated.artSlot.position.X + illustrated.artSlot.size.X + 10))
assert(illustrated.scoreY == math.max(82, illustrated.artSlot.position.Y + 10))
customView.players[1].portrait, customView.players[2].portrait, customView.players[4].portrait = "fam", "fam", "a06"
local actorSeats = module.famSeats(customScreen, customView)
assert(actorSeats[1] == "right" and actorSeats[3] == "left" and not actorSeats[2] and not actorSeats[4])
customScreen.faces[1] = { texture = "stock", native = true }
module.refresh(customScreen, customView, function() end, function() end)
assert(not customScreen.seats[1].art:IsVisible())
customScreen.faces[1] = { texture = "b12", aspect = 1.05 }
customView.phase = "result"
module.refresh(customScreen, customView, function() end, function() end)
assert(customScreen.seats[1].art:IsVisible())
module.movieVote(customScreen, { votes = { 1 } }, 2, 4, function() end)
assert(customScreen.movieVote.button.enabled and customScreen.movieVote.label.text == "跳过  1/4")
module.movieVote(customScreen, { votes = { 1, 2 } }, 2, 4, function() end)
assert(not customScreen.movieVote.button.enabled and customScreen.movieVote.label.text == "已投跳过  2/4")
local played, secondPlayed, astaMark = {}, {}, {}
function StaticFindObject(path)
    if path:find("T_CARD_I_00_Check_010_LEVEL2", 1, true) then return played end
    if path:find("T_CARD_I_01_Cooldown_030_LEVEL1", 1, true) then return secondPlayed end
end
local markLoadAttempts = 0
function LoadAsset(path)
    if path:find("RuleIcon_06.RuleIcon_06", 1, true) then
        markLoadAttempts = markLoadAttempts + 1
        if markLoadAttempts > 1 then return astaMark end
    end
end
local shown = makeView(2, 1)
shown.kind = "normal"
shown.players[2].name, shown.players[2].intox, shown.players[2].cap = '酒客 "☕"', 17, 34
shown.players[2].played = {
    { kind = "check", level = 1, name = "查验", description = "查看一个酒杯", details = "额外查验 20%" },
    { kind = "cool", level = 0, name = "冷静" },
    { kind = "check", level = 1, name = "查验" }
}
refresh(shown)
local opponent = screen.seats[2]
assert(opponent.nameFit:IsVisible() and opponent.name.text == '酒客 "☕"' and not screen.seats[1].nameFit:IsVisible())
shown.ruleTarget = 2
local markClock, markTime = os.clock, 10
os.clock = function() return markTime end
module.syncTable(screen, shown)
assert(not opponent.ruleMark.box:IsVisible() and markLoadAttempts == 1)
markTime = 11.1
module.syncTable(screen, shown)
assert(opponent.ruleMark.box:IsVisible() and opponent.ruleMark.art.texture == astaMark)
assert(opponent.ruleMark.box.heightOverride == opponent.name.Font.Size)
assert(opponent.ruleMark.row.children[1] == opponent.ruleMark.box and opponent.ruleMark.row.children[2] == opponent.name)
shown.ruleTarget = nil
module.syncTable(screen, shown)
assert(not opponent.ruleMark.box:IsVisible())
local originalSlot, originalValid = opponent.ruleMark.slot, screen.valid
local expiredSlot = { SetPadding = function() error("An expired rule mark slot was accessed") end }
opponent.ruleMark.slot = expiredSlot
screen.valid = function(value) return value ~= expiredSlot and originalValid(value) end
shown.ruleTarget = 2
module.syncTable(screen, shown)
assert(not opponent.ruleMark.box:IsVisible())
opponent.ruleMark.slot, screen.valid = originalSlot, originalValid
module.syncTable(screen, shown)
assert(opponent.ruleMark.box:IsVisible())
shown.ruleTarget = nil
module.syncTable(screen, shown)
os.clock = markClock
assert(opponent.nameSlot.position.Y < opponent.artSlot.position.Y)
assert(opponent.played:IsVisible() and opponent.playedCards[1].art.texture == played)
assert(opponent.playedCards[2].art.texture == secondPlayed and opponent.playedCards[2].hit.tooltip == "冷静 Lv.1")
assert(opponent.playedCards[1].hit.tooltip == "查验 Lv.2\n查看一个酒杯\n额外查验 20%" and
    opponent.playedCards[3].art.texture == played)
assert(opponent.playedSlot.position.Y == opponent.nameY - 22)
assert(opponent.playedSlot.position.X == opponent.nameX + 121)
assert(opponent.playedCards[1].artSlot.size.X == 76 * 0.9 and opponent.playedCards[1].artSlot.size.Y == 112 * 0.9)
assert(opponent.playedCards[1].artSlot.zOrder < opponent.playedCards[2].artSlot.zOrder)
assert(opponent.playedCards[1].hitSlot.position.X < opponent.playedCards[2].hitSlot.position.X)
assert(not screen.seats[1].played:IsVisible())
do
    local seat = opponent.position
    screen.headPoints = { [seat] = {x = 800, y = 388} }
    module.syncTable(screen, shown)
    assert(opponent.nameFit:IsVisible() and opponent.nameSlot.position.X + 172 == 800 and opponent.nameY == 340)
    assert(opponent.played:IsVisible() and opponent.playedSlot.position.X == 921)
    screen.headPoints[seat] = { x = 860, y = 240 }
    module.syncTable(screen, shown)
    assert(opponent.nameX == 860 and opponent.nameY == 192 and opponent.playedSlot.position.Y == 170)
    screen.headPoints[seat].y = -12
    module.syncTable(screen, shown)
    assert(not opponent.nameFit:IsVisible() and not opponent.played:IsVisible())
    screen.headPoints[seat].y = 400
    module.syncTable(screen, shown)
    assert(opponent.nameFit:IsVisible() and opponent.played:IsVisible() and not screen.seats[1].nameFit:IsVisible())
    screen.headPoints = nil
end
shown.round = 2
shown.players[2].meterStatuses = nil
shown.players[2].played = nil
shown.players[2].intox = 50
refresh(shown)
assert(not screen.seats[2].played:IsVisible())

local originalAssets = StaticFindObject
local bottleArt, rewardCard, originalSeparator, helpIcon = {}, {}, {}, {}
local bourbonArt = {}
function StaticFindObject(path)
    if path:find("T_BOTTLE_I_01_Water_030", 1, true) then return bottleArt end
    if path:find("T_GHOST_A_01_SpecialTrick_090_Menu_0001.", 1, true) then return greedSoulArt end
    if path:find("T_GHOST_A_01_SpecialTrick_110_Menu_0001.", 1, true) then return gluttonySoulArt end
    if path:find("T_BOTTLE_I_01_Beelzebourbon_110", 1, true) then return bourbonArt end
    if path:find("T_CARD_I_00_Check_010_LEVEL1", 1, true) then return rewardCard end
    if path:find("Bacchus_GUI_09_BOARDlayout_02_shikiri", 1, true) then return originalSeparator end
    if path:find("/HELP_ICON.HELP_ICON", 1, true) then return helpIcon end
    return originalAssets(path)
end
local rewardView = makeView(2, 1)
rewardView.kind = "normal"
rewardView.offer = { { key = "water", name = "水", abv = -3, reward = "额外抽牌" } }
local bounds = { x = 700, y = 200, width = 300, height = 140 }
module.loadArt(nativeScreen)
assert(nativeScreen.ruleRail.entries[1].icon.texture == helpIcon and nativeScreen.ruleRail.entries[1].icon:IsVisible())
local lane1 = { x = 720, y = 200, width = 110, height = 140 }
local lane2 = { x = 865, y = 188, width = 120, height = 152 }
local soul1 = { x = 743, y = 342, width = 64, height = 64 }
local soul2 = { x = 893, y = 347, width = 64, height = 64 }
rewardView.players[1].soulKey = "mammotreau"
rewardView.players[2].soulKey = "mammotreau"
rewardView.activeSouls = {
    { key = "mammotreau", name = "贪婪之魂Ⅴ", drink = "玛门君度", multiplier = 2 },
    { key = "beelzebourbon", name = "暴食之魂Ⅴ", drink = "别西卜波本", multiplier = 2 }
}
local meterFrame = { hit = bounds, lanes = {
    { area = lane1, soul = soul1, heading = "酒客 2", player = rewardView.players[2] },
    { area = lane2, soul = soul2, heading = "YOU", player = rewardView.players[1] }
} }
local meterReading = { values = { [2] = 17 }, caps = { [2] = 41 } }
os.clock = function() return 0 end
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
local nativeLane = nativeScreen.drunkBoard.lanes[1]
assert(nativeLane.visual.widget.content == nativeLane.size and nativeLane.size.content == nativeLane.layout)
assert(nativeLane.heading.text == "酒客 2")
assert(nativeLane.current.text == "17" and nativeLane.limit.text == "41")
local ownLane = nativeScreen.drunkBoard.lanes[2]
assert(ownLane.layout.children[1].Slot.Padding.Top == 11)
assert(ownLane.layout.children[2] == ownLane.current and ownLane.layout.children[3] == ownLane.limit)
rewardView.ruleTarget = 1
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(ownLane.ruleMark.box:IsVisible() and ownLane.ruleMark.art.texture == astaMark and not nativeLane.ruleMark.box:IsVisible())
assert(ownLane.ruleMark.box.heightOverride == ownLane.heading.Font.Size and ownLane.heading.text == "YOU")
module.paintBoard(nativeScreen, { hit = bounds, lanes = {}, menu = bounds }, rewardView, {})
assert(not ownLane.ruleMark.box:IsVisible())
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(ownLane.ruleMark.box:IsVisible())
rewardView.ruleTarget = nil
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(not ownLane.ruleMark.box:IsVisible())
assert(nativeLane.visual.h == ownLane.visual.h and nativeLane.visual.h == 140)
assert(nativeLane.visual.w == ownLane.visual.w and nativeLane.visual.w == 110)
assert(nativeLane.size.widthOverride == ownLane.size.widthOverride and nativeLane.size.heightOverride == ownLane.size.heightOverride)
assert(math.abs(ownLane.visual.x + ownLane.visual.w / 2 - (lane2.x + lane2.width / 2)) < 0.001)
assert(math.abs(ownLane.visual.y + ownLane.visual.h / 2 - (lane2.y + lane2.height / 2)) < 0.001)
assert(nativeLane.soul.widget:IsVisible() and ownLane.soul.widget:IsVisible())
assert(nativeLane.soul.content.texture == greedSoulArt and ownLane.soul.content.texture == greedSoulArt)
assert(nativeLane.soul.slot.position.Y > lane1.y + lane1.height and ownLane.soul.slot.position.X == soul2.x)
local boardSeparator = nativeScreen.drunkBoard.separators[1]
assert(boardSeparator.widget:IsVisible() and boardSeparator.widget.texture == originalSeparator)
assert(math.abs(boardSeparator.slot.position.X + boardSeparator.slot.size.X / 2 - 850) < 0.001)
assert(not nativeScreen.drunkBoard.fills, "No screen-space fill should cover the 3D glass")
local originalX, originalY = ownLane.visual.x, ownLane.visual.y
meterReading.values[1] = 100
lane2.x, lane2.y = lane2.x + 0.25, lane2.y - 0.25
lane1.width, lane1.height = lane1.width + 0.25, lane1.height + 0.25
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(ownLane.visual.x == originalX and ownLane.visual.y == originalY and ownLane.visual.w == 110 and ownLane.visual.h == 140)
assert(ownLane.current.text == "100")
for _, count in ipairs({ 3, 4 }) do
    local group = makeView(count, 1)
    local frame = { hit = bounds, lanes = {} }
    for index, player in ipairs(group.players) do
        frame.lanes[index] = { player = player, heading = "测试玩家 " .. index,
            area = { x = 480 + index * 140, y = 200, width = 98 + index, height = 184 + index } }
    end
    for _, value in ipairs({ 9, 10, 99, 100, 0 }) do
        meterReading.values[1] = value
        meterReading.caps[1] = value + 1
        frame.lanes[1].heading = value == 9 and "YOU" or "长昵称不应改变数字大小"
        module.paintBoard(nativeScreen, frame, group, meterReading)
        for index, part in ipairs(nativeScreen.drunkBoard.separators) do
            assert(part.widget:IsVisible() == (index == count / 2), "Dividers must not cover glass tubes")
        end
        for index = 1, count do
            local lane = nativeScreen.drunkBoard.lanes[index]
            assert(lane.visual.w == 99 and lane.visual.h == 185)
            assert(lane.size.widthOverride == 194 and lane.size.heightOverride == 240)
        end
        assert(nativeLane.current.text == tostring(value) and nativeLane.limit.text == tostring(value+1))
    end
end
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
os.clock = time
local boardInfo = nativeScreen.drinkInfo
nativeScreen.drunkBoard.hit.hovered = true
for _, soul in ipairs({ soul1, soul2 }) do
    nativeScreen.pointer = { x = soul.x + 1, y = soul.y + 1 }
    assert(not module.boardHovered(nativeScreen), "Soul hover keeps the board on its front")
    module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
    module.tick(nativeScreen)
    assert(boardInfo.panel:IsVisible() and boardInfo.panel.visibility == 3 and boardInfo.name.text == "贪婪之魂Ⅴ")
    assert(boardInfo.degree.text == "玛门君度抽取权重 ×2" and boardInfo.reward.text == "整局全桌生效，同魂只计一次")
end
rewardView.players[1].soulKey = "beelzebourbon"
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(boardInfo.panel:IsVisible() and boardInfo.name.text == "暴食之魂Ⅴ" and boardInfo.degree.text == "别西卜波本抽取权重 ×2")
nativeScreen.pointer = { x = bounds.x + 1, y = bounds.y + 1 }
assert(module.boardHovered(nativeScreen), "The rest of the board still flips")
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(not boardInfo.panel:IsVisible())
nativeScreen.pointer = { x = soul2.x + 1, y = soul2.y + 1 }
rewardView.players[1].soulKey = nil
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(not ownLane.soul.widget:IsVisible() and not boardInfo.panel:IsVisible() and module.boardHovered(nativeScreen))
nativeScreen.pointer = { x = soul1.x + 1, y = soul1.y + 1 }
module.paintBoard(nativeScreen, meterFrame, rewardView, meterReading)
assert(boardInfo.panel:IsVisible())
module.paintBoard(nativeScreen, { hit = bounds, lanes = {}, menu = bounds }, rewardView, {})
assert(not nativeLane.soul.widget:IsVisible() and not ownLane.soul.widget:IsVisible())
assert(not boardInfo.panel:IsVisible() and module.boardHovered(nativeScreen))
nativeScreen.pointer, nativeScreen.drunkBoard.hit.hovered = nil, false
module.paintBoard(screen, { hit = bounds, lanes = {}, menu = bounds }, rewardView, {})
local menu = screen.drunkBoard.bottles[1]
assert(menu.art.content.texture == bottleArt and menu.art.slot.size.Y > 0.9 * bounds.height)
menu.hit.hovered = true
assert(module.boardHovered(screen))
module.paintBoard(screen, { hit = bounds, lanes = {}, menu = bounds }, rewardView, {})
local drinkInfo = screen.drinkInfo
assert(drinkInfo.panel.visibility == 3 and drinkInfo.background.texture == detailBackground and
    drinkInfo.ribbon.texture == detailRibbon)
assert(drinkInfo.name.text == "水" and drinkInfo.name.Font.Size == 36 and drinkInfo.degree.Font.Size == 32 and
    drinkInfo.reward.Font.Size == 32)
assert(drinkInfo.degree.text == "度数 -3°" and drinkInfo.reward.text == "酒诡　额外抽牌" and not menu.hit.tooltip)
assert(drinkInfo.slot.position.X >= bounds.x + bounds.width)
local rightMenu = { x = 1410, y = 200, width = 300, height = 140 }
module.paintBoard(screen, { hit = rightMenu, lanes = {}, menu = rightMenu }, rewardView, {})
assert(drinkInfo.slot.position.X + drinkInfo.slot.size.X < rightMenu.x)
menu.hit.hovered = false
module.paintBoard(screen, { hit = bounds, lanes = {}, menu = bounds }, rewardView, {})
assert(not drinkInfo.panel:IsVisible(), "Moving off a bottle hides the original-style drink detail")

do
    local faces = { front = create(), back = create() }
    local board = screen.drunkBoard
    local list = rewardView.offer
    for _, count in ipairs({ 3, 5, 7 }) do
        local menuArea = { x = 50, y = 100, width = ({[3]=547,[5]=1084,[7]=1388})[count], height = 662 }
        local world = { faces = faces, hit = bounds, lanes = meterFrame.lanes, menu = menuArea }
        rewardView.offer = {}
        for i = 1, count do rewardView.offer[i] = {key = i % 2 == 1 and "water" or "beelzebourbon"} end
        module.paintBoard(screen, world, rewardView, meterReading)
        assert(board.lanes[1].visual.widget.parent == faces.front)
        local size = board.bottles[1].art.w
        for i = 1, count do
            local item = board.bottles[i]
            local art = item.art
            assert(art.widget.parent == faces.back and art.widget:IsVisible() and not item.hit:IsVisible())
            assert(art.w == size and art.h == size)
            local scale = size / 1500
            local top = i % 2 == 1 and 732 or 412
            assert(art.x + 616*scale > menuArea.x and art.x + 884*scale < menuArea.x + menuArea.width)
            assert(art.y + top*scale > menuArea.y and art.y + 1484*scale < menuArea.y + menuArea.height)
        end
        world.projectBottle = function() return {x = 800, y = 241, width = 40, height = 65} end
        module.paintBoard(screen, world, rewardView, meterReading)
        assert(menu.hit:IsVisible() and menu.hitSlot.position.X == 800 and menu.hitSlot.size.Y == 65)
    end
    rewardView.offer = list
    module.paintBoard(screen, { hit = bounds, lanes = {}, menu = bounds }, rewardView, {})
    assert(menu.art.widget.parent == board.layer)
end

rewardView.phase, rewardView.resultRevealed = "result", false
rewardView["local"].rewards = { bottles = { "beelzebourbon" },
    cards = { { drink = "beelzebourbon", id = "check", level = 0 } } }
rewardView.last = { kind = "normal", round = 1, entries = {
    { id = 1, cups = { { key = "beelzebourbon", name = "别西卜波本", abv = 20 } }, status = "", animationCups = 1 },
    { id = 2, cups = { { key = "hellmouth", name = "地狱味美思", abv = 1 } }, status = "", animationCups = 1 }
} }
assert(not module.showRoundRewards(screen, rewardView, 0))
rewardView.resultRevealed = true
assert(module.showRoundRewards(screen, rewardView, 0))
local actualDrink, award = table.unpack(screen.roundRewards.items)
assert(#screen.roundRewards.items == 2 and actualDrink.caption.text == "别西卜波本　20°")
assert(not actualDrink.cell:IsVisible() and not award.cell:IsVisible() and not screen.roundResult.panel:IsVisible())
assert(module.showRoundRewards(screen, rewardView, 0.7))
assert(actualDrink.cell:IsVisible() and actualDrink.image.texture == bourbonArt and actualDrink.image.artSize.X == 400)
assert(module.showRoundRewards(screen, rewardView, 1.5) and actualDrink.cell:IsVisible())
assert(module.showRoundRewards(screen, rewardView, 2.4) and not actualDrink.cell:IsVisible())
assert(award.cell:IsVisible() and award.image.texture == rewardCard and award.image.artSize.X == 225)
assert(module.showRoundRewards(screen, rewardView, 4) and screen.roundRewards.stage == "finish")
assert(not module.showRoundRewards(screen, rewardView, 4.8))
rewardView.phase = "act"
assert(not module.showRoundRewards(screen, rewardView, 5) and #screen.roundRewards.items == 0)

local pressed, returned
local resultScreen = module.attach(create(), create(), { NavText = {} }, create, createButton,
    function(value) return value ~= nil end, function(item) return pressed == item end, function() end)
local result = resultScreen.roundResult
rewardView.phase, rewardView.winner, rewardView.resultRevealed = "ended", 2, false
local first = { id = 1, name = "酒客 1" }
local second = { id = 2, name = "酒客 2" }
rewardView.summary = { winner = second, leaders = {
    drinks = { count = 2, players = { first, second } }, tricks = { count = 0, players = {} },
    degrees = { count = 11, players = { second } }, water = { count = 1, players = { first } }
} }
module.refresh(resultScreen, rewardView, function() end, function() returned = true end)
pressed = result.ok
module.updateMatchResult(resultScreen, rewardView, false)
module.tick(resultScreen)
assert(not result.panel:IsVisible() and not returned)
rewardView.resultRevealed = true
module.updateMatchResult(resultScreen, rewardView, module.showRoundRewards(resultScreen, rewardView, 10))
module.tick(resultScreen)
assert(not result.panel:IsVisible() and not returned)
for _, time in ipairs({ 10.7, 11.5, 12.4, 14, 14.8 }) do
    module.updateMatchResult(resultScreen, rewardView, module.showRoundRewards(resultScreen, rewardView, time))
end
assert(result.panel:IsVisible() and result.ok.label.text == "OK")
assert(result.winner.text == "胜者：酒客 2 #2")
assert(result.rows[1].players.text == "酒客 1 #1、酒客 2 #2" and result.rows[1].count.text == "2 杯")
assert(result.rows[2].players.text == "—" and result.rows[2].count.text == "0 张")
assert(result.rows[3].count.text == "11 度" and result.rows[4].count.text == "1 杯")
module.tick(resultScreen)
assert(returned, "The terminal OK button must use the multiplayer return action")
rewardView.phase = "result"
module.updateMatchResult(resultScreen, rewardView, false)
assert(not result.panel:IsVisible())
StaticFindObject = originalAssets

local effectTexture = { Blueprint_GetSizeX = function() return 500 end, Blueprint_GetSizeY = function() return 700 end }
local effectFrameReads = 0
local effect = { GetTotalDuration = function() return 1 end,
    GetNumFrames = function() return 3 end,
    GetKeyFrameIndexAtTime = function() return 0 end,
    GetSpriteAtFrame = function()
        effectFrameReads = effectFrameReads + 1
        return { BakedSourceTexture = effectTexture }
    end }
local normalAssets = StaticFindObject
function StaticFindObject(path)
    if path:find("PF_TRICKEFFECT_FIRE_A", 1, true) or path:find("PF_TRICKEFFECT_HAMMER_A", 1, true) then return effect end
    return normalAssets(path)
end
module.playCupEffect(screen, { kind = "check", cups = { 2 } }, { [2] = { x = 840, y = 630 } })
module.tick(screen)
assert(not screen.cupEffects[1].art:IsVisible() and screen.cupEffects[2].art:IsVisible())
assert(screen.cupEffects[2].art.texture == effectTexture)
assert(effectFrameReads == 1 and screen.cupEffectAssets.children[1].texture == effectTexture)
local clock = os.clock
os.clock = function() return clock() + 2 end
module.tick(screen)
os.clock = clock
assert(not screen.cupEffects[2].art:IsVisible())
assert(module.playCupEffect(screen, { kind = "hammer", cups = { 2 } }, { [2] = { x = 840, y = 630, height = 111 } }))
local layer = screen.cupEffects[2]
assert(module.updateCupEffects(screen, layer.start + 0.25))
assert(layer.slot.size.X == 400 and layer.slot.size.Y == 300)
assert(math.abs(layer.slot.position.Y - (630 - 150 - 30.1)) < 0.001)
assert(module.updateCupEffects(screen, layer.start + 0.5, { [2] = { x = 800, y = 490, height = 55.5 } }))
assert(layer.art:IsVisible() and layer.x == 800 and layer.y == 490)
assert(layer.slot.size.X == 200 and layer.slot.size.Y == 150)
assert(not module.updateCupEffects(screen, layer.ends) and not layer.art:IsVisible())
assert(effectFrameReads == 2, "Read each effect frame only once before playback")
StaticFindObject = normalAssets

do
    local texture = { Blueprint_GetSizeX = function() return 225 end, Blueprint_GetSizeY = function() return 400 end }
    local assetLookup = StaticFindObject
    StaticFindObject = function(path)
        if path:find("T_CARD_I_00_Check_010_LEVEL1", 1, true) then return texture end
        return assetLookup(path)
    end
    function FName(name) return name end
    local function material()
        return { SetTextureParameterValue = function(self, _, value) self.texture = value end }
    end
    local idle, use = material(), material()
    local cards = module.attach(create(), create(), { NavText = {} }, create, createButton,
        function(value) return value ~= nil end, function() return false end, function() end, {
            cardMaterial = function(_, active) return active and use or idle end,
            cardVisual = function()
                local image = create()
                return { widget = image, image = image }
            end
        })
    local view = makeView(2, 1)
    view["local"].cards[1] = { id = "check", uid = 1, name = "查验", level = 0 }
    module.refresh(cards, view, function() end, function() end)
    local card = cards.cards[1]
    local playing = assert(module.beginCardUse(cards, { uid = 1, player = 1 }, 1, 0))
    assert(card.face.image.material == use)
    assert(card.display.children[3].material == idle and not card.display.children[3]:IsVisible())
    assert(card.display.children[4].material == use and not card.display.children[4]:IsVisible())
    assert(not module.tickCardUse(playing, 1) and card.face.image.material == idle)
    assert(module.beginCardUse(cards, { uid = 1, player = 1 }, 1, 2) and #card.display.children == 4)
    StaticFindObject = assetLookup
end

shown.offer = { { key = 'water', name = 'Water', abv = -3 }, { key = 'water', name = 'Water', abv = -3 },
    { key = 'hellquila', name = 'Hellquila', abv = 5 } }
refresh(shown)
assert(screen.offer.open and screen.offer.entries[1].drink.abv == -3)
assert(screen.offer.entries[2].drink.name == 'Water')
screen.offer.placed = true
screen.offer.entries[3].hit.hovered = true
module.tick(screen)
assert(screen.drinkInfo.name.text == 'Hellquila' and screen.drinkInfo.degree.text == '度数 5°')
assert(screen.drinkInfo.name.justification == 1 and screen.drinkInfo.degree.justification == 1)
assert(screen.cups[1].label.text == '?')
shown.cups[1].visible = { name = 'Water', abv = -3 }
refresh(shown)
assert(screen.cups[1].label.text == '-3')

shown.rules = {
    { key = "double", name = "双倍", description = "本轮酒的度数翻倍。" },
    { key = "fog", name = "脑雾", description = "出牌门槛提高20。" }
}
shown["local"].cards = { { uid = 1, id = "check", name = "查验", level = 0, target = "glass", disabled = "" } }
refresh(shown)
local rule = screen.ruleReveal
assert(module.hit(rule.accept, { x = 960, y = 850 }))
assert(not module.hit(rule.accept, { x = 960, y = 125 }), "The previous top button cannot receive clicks")
assert(rule.panel:IsVisible() and rule.accept.run and #screen.controls == 2)
assert(not screen.ruleRail.entries[1].rail:IsVisible())
assert(rule.title.text == "梵诡　双倍　脑雾" and rule.effect.text:find("出牌门槛提高20。", 1, true))
assert(not screen.confirm.display:IsVisible() and not screen.cards[1].display:IsVisible())
rule.accept.run()
assert(action == nil, "Accepting an announcement must not send a game action")
refresh(shown)
assert(not rule.panel:IsVisible() and screen.cards[1].display:IsVisible())
local rail = screen.ruleRail
assert(rail.entries[1].rail:IsVisible() and rail.entries[1].name.text == "双倍")
assert(rail.entries[2].rail:IsVisible() and rail.entries[2].name.text == "脑雾")
shown.rules[1].name = "地狱生命之水"
refresh(shown)
assert(rail.entries[1].name.text == "地狱生命之水")
local help = rail.entries[2].help
assert(rail.entries[1].help.hitArea.y == 187 + 28)
assert(help.hitArea.y == rail.entries[1].help.hitArea.y + 46)
assert(module.hit(help, { x = 488, y = 282 }) and not module.hit(help, { x = 310, y = 282 }))
assert(screen.controls[2] == help)
screen.pointer = { x = 488, y = 282 }
module.tick(screen)
assert(not rule.panel:IsVisible(), "Hovering the question mark must not open the guide")
local clickHandler = screen.clicked
screen.clicked = function(item) return module.hit(item, screen.pointer) end
module.tick(screen)
screen.clicked = clickHandler
refresh(shown)
assert(rule.panel:IsVisible() and rule.title.text == "梵诡　脑雾" and rule.effect.text == shown.rules[2].description)
assert(#screen.controls == 1 and screen.controls[1] == rule.accept and rule.accept.label.text == "OK")
rule.accept.run()
refresh(shown)
assert(not rule.panel:IsVisible() and action == nil and rule.acceptedRound == shown.round)
screen.pointer = nil
local cardAt, cupAt
for index, control in ipairs(screen.controls) do
    if control == screen.cards[1] then cardAt = index end
    if control == screen.cups[1] then cupAt = index end
end
assert(cardAt and cupAt and cardAt < cupAt, "Cards must take clicks before the glasses behind them")
refresh(shown)
assert(not rule.panel:IsVisible(), "Network revisions must not repeat the same rule reveal")
shown.kind = "penalty"
rail.entries[1].help.run()
refresh(shown)
assert(not rule.panel:IsVisible() and not rail.entries[1].rail:IsVisible(),
    "Penalty rounds must not show a refresh or keep a previous rule visible")
shown.round, shown.kind = shown.round + 1, "normal"
shown.rules = { { key = "water", name = "酒后水", description = "出现一杯水。" } }
refresh(shown)
assert(rule.panel:IsVisible() and rule.accept.run, "A new normal round must reveal its rules")
rule.accept.run()
local card = shown["local"].cards[1]
card.description = ("这是保留完整效果的长说明。"):rep(4)
card.details = "额外查验另一杯的概率 90%。"
card.gate = 37
refresh(shown)
local control = screen.cards[1]
local animationWidget = { StopAllAnimations = function() end,
    PlayAnimation = function(self, animation)
        self.animation, self.plays = animation, (self.plays or 0) + 1
    end }
control.face = { widget = animationWidget, draw = true,
    clips = { focused = "Focus", idle = "UnFocus", draw = "Start" } }
screen.pointer = { x = control.x + control.width / 2, y = control.y + control.height / 2 }
module.tick(screen)
assert(animationWidget.animation == "Focus" and control.face.animationState == "hover")
assert(screen.cardInfo.effect.AutoWrapText and screen.cardInfo.effect.WrapTextAt == 964)
assert(screen.cardInfo.effect.text == card.description and screen.cardInfo.detail.text == card.details)
assert(screen.cardInfo.gate.text == "醉酒度要求 37")
for _, name in ipairs({ "title", "effect", "detail", "gate" }) do assert(screen.cardInfo[name].justification == 1) end

screen.cards[1].run()
assert(action == nil and screen.targetCard == card)
refresh(shown)
screen.pointer = nil
module.tick(screen)
assert(animationWidget.animation == "Focus" and animationWidget.plays == 2 and control.face.animationState == "selected")
assert(screen.cancel.label.text == "返回" and screen.cancel.run and not screen.useCard.run)
screen.cancel.run()
assert(action == nil and not screen.targetCard)
module.tick(screen)
assert(animationWidget.animation == "UnFocus" and control.face.animationState == "idle")
card.target = "none"
refresh(shown)
screen.cards[1].run()
assert(action == nil)
refresh(shown)
assert(screen.cancel.run and screen.useCard.run)
screen.useCard.run()
assert(action[1] == "play" and action[2] == card.uid)
screen.cancel.run()

shown["local"].cards = {}
for index = 1, 9 do
    shown["local"].cards[index] = { uid = index + 50, id = "check", name = "查验", level = 0, gate = 1, disabled = "" }
end
shown["local"].overflow, shown["local"].discardNeed = true, 2
refresh(shown)
assert(screen.discard.banner:IsVisible() and not screen.cups[1].display:IsVisible())
assert(screen.confirm.label.text == "弃牌" and not screen.confirm.run)
screen.cards[1].run()
assert(action == nil, "Marking a card must not discard it immediately")
refresh(shown)
screen.discard.next.run()
refresh(shown)
assert(screen.cards[1].uid == 58 and not screen.confirm.run)
screen.cards[1].run()
refresh(shown)
screen.confirm.run()
assert(action[1] == "discard-cards" and action[2] == 129)

local sourceTexture = {}
local flipbook = {
    GetTotalDuration = function() return 1.8 end,
    GetNumFrames = function() return 18 end,
    GetKeyFrameIndexAtTime = function(_, time) return time >= 0.9 and 1 or 0 end,
    GetSpriteAtFrame = function(_, key) return { BakedSourceTexture = key == 1 and sourceTexture or {} } end
}
function StaticFindObject(path)
    if path:find("PF_FAM_TRICK_TYPE-BOTTLE-CARD", 1, true) then return flipbook end
end
local displayed
local originalButtonStyle = {}
local overlay = module.attach(create(), create(), { NavText = {} }, create, createButton,
    function(value) return value ~= nil end, function() return false end, function() end, {
        ruleVisual = function()
            return { widget = create(), buttonStyle = originalButtonStyle, buttonFont = {},
                reveal = function(rules) displayed = rules end }
        end
    })
local announcement = makeView(2, 1)
announcement.rules = {
    { key = "water", name = "酒后水", description = "本轮出现一杯水。" },
    { key = "fog", name = "脑雾", description = "出牌门槛提高20。" }
}
local function announce()
    module.refresh(overlay, announcement, function() error("Rule presentation sent a turn action") end, function() end)
end
local playbackNow = 10
os.clock = function() return playbackNow end
announce()
assert(#overlay.ruleReveal.frames == 18 and not overlay.ruleReveal.accept.run)
assert(overlay.ruleReveal.frames[1] == overlay.ruleReveal.frames[9] and
    overlay.ruleReveal.frames[1] ~= overlay.ruleReveal.frames[10])
playbackNow = 11.2
module.tick(overlay)
local frame = overlay.ruleReveal.frame
assert(frame.stretch == 2 and frame:IsVisible() and frame.content.texture == sourceTexture and frame.content.matchSize)
playbackNow = 12
overlay.redraw = false
module.tick(overlay)
assert(overlay.redraw and not overlay.ruleReveal.frames, "The cut-in must finish without an input")
announce()
assert(overlay.ruleReveal.native and overlay.ruleReveal.accept.run)
assert(overlay.ruleReveal.accept.button.style == originalButtonStyle)
assert(displayed[1].name == "酒后水" and displayed[2].description == "出牌门槛提高20。")
overlay.ruleReveal.accept.run()
assert(not overlay.ruleReveal.panel:IsVisible() and not overlay.ruleReveal.accept.run)
announce()
assert(not overlay.ruleReveal.panel:IsVisible() and overlay.cups[1].run)
announcement.round = announcement.round + 1
announce()
assert(overlay.ruleReveal.frames[10] == frame and not frame:IsVisible())
os.clock = time

local allowedTexture = {}
function StaticFindObject(path)
    if path:find("T_CARD_I_01_Madnessbell_060_LEVEL2", 1, true) then return allowedTexture end
end
announcement.round = announcement.round + 1
announcement.rules = { { key = "limit", name = "限制", description = "本轮只允许使用一种随机酒诡。" } }
announcement["local"].limitedCard = {
    id = "bell", name = "错乱之钟", level = 1, required = 22, description = "判定后手并多罚一杯。",
    details = "命中概率 40%。"
}
announce()
assert(not overlay.ruleRail.limited.display:IsVisible(), "The rule announcement covers the restriction card")
overlay.ruleReveal.accept.run()
announce()
local limited = overlay.ruleRail.limited
assert(#announcement["local"].cards == 0 and limited.display:IsVisible() and limited.image.texture == allowedTexture)
assert(limited.placement.position.Y > 187 + 67 and limited.height < 112)
overlay.pointer = { x = limited.x + 5, y = limited.y + 5 }
module.tick(overlay)
assert(overlay.cardInfo.panel:IsVisible() and overlay.cardInfo.title.text == "错乱之钟 Lv.2")
assert(overlay.cardInfo.detail.text:find("40%%") and overlay.cardInfo.gate.text == "醉酒度要求 22")
assert(not limited.banMark:IsVisible())
announcement.round = announcement.round + 1
announcement.rules = { { key = "ban", name = "禁止", description = "本轮全桌禁止使用「错乱之钟」。" } }
local banned = {}
for k, v in pairs(announcement["local"].limitedCard) do banned[k] = v end
banned.disabled = "本轮全桌禁用该酒诡。"
announcement["local"].limitedCard, announcement["local"].bannedCard = nil, banned
announce()
assert(not limited.display:IsVisible())
overlay.ruleReveal.accept.run()
announce()
module.tick(overlay)
assert(limited.display:IsVisible() and limited.banMark:IsVisible() and limited.image.texture == allowedTexture)
assert(overlay.cardInfo.panel:IsVisible() and overlay.cardInfo.gate.text:find("全桌禁用",1,true))
assert(require("fam_animations").ruleVoice(announcement.rules, 1) == "Voice/BATTLE_F-TRICK_NG_000")
overlay.pointer = nil
module.tick(overlay)
assert(not overlay.cardInfo.panel:IsVisible())
announcement.kind = "penalty"
announce()
assert(not limited.display:IsVisible())

print("Mirrored portrait perspective, seat transitions, score plaques, rule details, and card discards verified.")
