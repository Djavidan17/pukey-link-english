local original = {}
local characters = require("character_animations")
local famArt = require("fam_animations")
local seatLayout = require("seat_layout")
local worldTable = require("world_table")
local worldMeter = require("world_meter")
local worldPortraits = require("world_portraits")
local meterState = require("meter_state")
local barMap = "/Game/Bacchus/Maps/Sandbox/MainGame/LV_Sandbox_MainGame"
local titleMap = "/Game/Bacchus/Maps/Boot"
local farModePath = "/Script/Bacchus.EBCS_MainGameCameraMode"
local cameraFunction = "/Script/Bacchus.BCS_MainGameSubsystem:GetCameraMode"
local guideClass = "/Game/Bacchus/Art/UI/MainGame/SelectGlass/WB_MainGame_SelectGlassGuide.WB_MainGame_SelectGlassGuide_C"
local choiceClass = "/Game/Bacchus/Art/UI/Choice/WB_ChoiseSimpleButton.WB_ChoiseSimpleButton_C"
local cardClass = "/Game/Bacchus/Art/UI/MainGame/BeforeStart/WB_MainGame_SkillCard.WB_MainGame_SkillCard_C"
local rewardClass = "/Game/Bacchus/Art/UI/MainGame/DrawCard/WB_MainGame_SkillCard_Draw.WB_MainGame_SkillCard_Draw_C"
local rewardPanelClass = "/Game/Bacchus/Art/UI/MainGame/DrawCard/WB_MainGame_DrawCard.WB_MainGame_DrawCard_C"
local duelButtonClass = "/Game/Bacchus/Art/UI/Choice/WB_ChoiseHandItem_Right.WB_ChoiseHandItem_Right_C"
local beforeStartClass = "/Game/Bacchus/Art/UI/MainGame/BeforeStart/WB_MainGame_BeforeStart_V2.WB_MainGame_BeforeStart_V2_C"
local singleScoreClass = "/Game/Bacchus/Art/UI/MainGame/Board/WB_MainGame_Board_Score.WB_MainGame_Board_Score_C"
local glassLabelClass = "/Game/Bacchus/Gameplay/Prop/Glass/WB_GlassLabel.WB_GlassLabel_C"
local tableMatPath = "/Game/Bacchus/Art/Enviroment/Prop/Mesh/SM_TableMat.SM_TableMat"
local barTablePath = "/Game/Bacchus/Art/Enviroment/Prop/Mesh/SM_Table01.SM_Table01"
local ruleDialogClass = "/Game/Bacchus/Art/UI/MainGame/FamRule/WB_MainGame_FamTrickHelpDialog.WB_MainGame_FamTrickHelpDialog_C"
local currentRuleClass = "/Game/Bacchus/Art/UI/MainGame/FamRule/WB_MainGame_CurrentFamRule.WB_MainGame_CurrentFamRule_C"
local gameMenuClass = "/Game/Bacchus/Art/UI/GameMenu/WB_GameMenu.WB_GameMenu_C"
local gameMenuButtonClass = "/Game/Bacchus/Art/UI/GameMenu/WB_GameMenu_OpenButton.WB_GameMenu_OpenButton_C"
local resultRowClass = "/Game/Bacchus/Art/UI/GameOver/WB_GameOver_StatusUp.WB_GameOver_StatusUp_C"
local resultOkClass = "/Game/Bacchus/Art/UI/GameOver/WB_LevelUpOk.WB_LevelUpOk_C"
local playerAnimationClass = "/Game/Bacchus/Art/UI/PlayerAnimation/WB_PlayerAnimation.WB_PlayerAnimation_C"
local drunkEffectClass = "/Game/Bacchus/Gameplay/MainGame/Other/BP_DrunkEffectPostProcess.BP_DrunkEffectPostProcess_C"
local blackoutColor = { R = 0, G = 0, B = 0, A = 1 }
local seatMedia = {
    far = { path = "/Game/Bacchus/Art/UI/Boot/", name = "Boot_Fam" },
    left = { path = "/Game/Bacchus/Art/UI/Comic/", name = "Comic_Movie" },
    right = { path = "/Game/Bacchus/Movie/Event/", name = "EventScript" }
}
local playerClips = {
    snap = { texture = "T2DArray_Choise_Yes", frames = 24, sound = "ClickRightHand2" },
    cheer = { texture = "T2DArray_Player_Cheer", frames = 24, sound = "CheersReaction", scale = 0.85, anchor = 1 },
    drink = { texture = "T2DArray_Player_Drink", frames = 35, sound = "Drinking", scale = 0.85, anchor = 1 }
}
local trickMovieClass = "/Game/Bacchus/Art/UI/MainGame/RunSkill/WB_MainGame_RunSkill.WB_MainGame_RunSkill_C"
local trickMedia = {
    check = "LIGHTER_A_", double = "TWOHAND_A", cool = "ICEPICK_A", bless = "PRAY_A", bell = "BELL_A",
    hammer = "HAMMER_A_", doping = "DOPING_A", heaven = "COINTOSS_A_01", kiss = "PUKEYKISS_A", reset = "RESETSHOT_A"
}
local glassEffectSounds = { check = "Trick_Check_Ignite", bless = "Trick_DemonBlessing_Effect",
    hammer = "Trick_Breakthrough_Shatter", heaven = "Cointoss_Decided" }
local soloPrompts = {
    "WB_MainGame_BeforeStart_C", "WB_MainGame_BeforeStart_V2_C",
    "WB_Choise_C", "WB_ChoiseSimple_C", "WB_ChoiseHandItem_Right_C",
    "WB_Coin_C", "WB_MainGame_RountTurnCount_C", "WB_MainGame_CurrentFamRule_C", "WB_GameMenu_OpenButton_C",
    "WB_MainGame_DrinkDeckBonus_C"
}
local soloActors = { "BP_Board_C", "BP_DrinkBoard_C", "BP_Drink_C", "BP_Glass_C" }

local function belongsToWorld(object, world, valid)
    if not valid(object) or object:GetFullName():find("Default__", 1, true) then return false end
    local ownerWorld = object:GetWorld()
    if valid(ownerWorld) and ownerWorld:GetAddress() == world:GetAddress() then return true end
    -- Some original props are owned by a streamed sublevel.
    return object:GetFullName():find(barMap, 1, true) ~= nil
end

local function inWorld(className, world, valid)
    for _, actor in ipairs(FindAllOf(className) or {}) do
        if belongsToWorld(actor, world, valid) then return actor end
    end
end

local function readAsset(path, valid)
    local name = path:match("([^/]+)$")
    local objectPath = path .. "." .. name
    local asset = StaticFindObject(objectPath)
    if not valid(asset) then
        LoadAsset(objectPath)
        asset = StaticFindObject(objectPath)
    end
    if not valid(asset) then error("Original asset unavailable: " .. path) end
    return asset
end

local function loadObject(path, valid)
    local asset = StaticFindObject(path)
    if valid(asset) then return asset end
    -- In cooked games the generated class is the asset we need, not the editor Blueprint.
    for _, candidate in ipairs({ path, path:match("^(.*)%.[^.]+$") }) do
        local loaded = LoadAsset(candidate)
        if valid(loaded) and loaded:IsClass() then return loaded end
        asset = StaticFindObject(path)
        if valid(asset) then return asset end
    end
    error("Original widget class unavailable: " .. path)
end

function original.playerWorld(anchor, valid)
    local controller
    if valid(anchor) then
        local ok, owner = pcall(function() return anchor:GetOwningPlayer() end)
        if ok and valid(owner) then controller = owner end
    end
    if not controller then
        local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        for _, viewport in ipairs(FindAllOf("GameViewportClient") or {}) do
            if valid(statics) and valid(viewport) and not viewport:GetFullName():find("Default__", 1, true) then
                local world = viewport:GetWorld()
                if valid(world) then
                    local candidate = statics:GetPlayerController(world, 0)
                    if valid(candidate) then return candidate, world end
                end
            end
        end
        for _, kind in ipairs({ "BP_PlayerController_MainGame_C", "BP_PlayerController_Boot_C", "PlayerController" }) do
            for _, candidate in ipairs(FindAllOf(kind) or {}) do
                if valid(candidate) and not candidate:GetFullName():find("Default__", 1, true) and
                    valid(candidate:GetWorld()) then
                    controller = candidate
                    break
                end
            end
            if controller then break end
        end
    end
    if controller then return controller, controller:GetWorld() end
    if valid(anchor) then return nil, anchor:GetWorld() end
end

function original.isBar(world, valid)
    return valid(world) and world:GetFullName():find("LV_Sandbox_MainGame", 1, true) ~= nil
end

function original.isTitle(world, valid)
    return valid(world) and world:GetFullName():find(titleMap .. ".", 1, true) ~= nil
end

function original.travel(controller, toBar, valid)
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not valid(statics) or not valid(controller) then return nil, "Original level travel unavailable" end
    local ok, reason = pcall(function()
        statics:OpenLevel(controller, FName(toBar and barMap or titleMap), true, "")
    end)
    if not ok then return nil, tostring(reason) end
    return true
end

local function createWidget(controller, widgetClass, valid)
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not valid(library) or not valid(controller) then error("Original widget has no owning controller") end
    return library:Create(controller, widgetClass, controller)
end

function original.choiceTemplate(controller, valid)
    local widgetClass = loadObject(choiceClass, valid)
    local widget = createWidget(controller, widgetClass, valid)
    if not valid(widget) or not valid(widget.NavButton) or not valid(widget.NavText) then
        error("Original button component unavailable: " .. widgetClass:GetFullName())
    end
    return widget
end

function original.createCardMaterial(context, valid, use)
    local library = StaticFindObject("/Script/Engine.Default__KismetMaterialLibrary")
    if not valid(library) then return nil end
    local material = readAsset("/Game/Bacchus/Art/Prop/Skill/Material/" ..
        (use and "M_SkillCardUse" or "M_SkillCard"), valid)
    return library:CreateDynamicMaterialInstance(context, material, FName("None"), 0)
end

function original.createCardVisual(controller, valid)
    local widget = createWidget(controller, loadObject(cardClass, valid), valid)
    local image = valid(widget) and widget.Image
    if not valid(image) or not valid(widget.Focus) or not valid(widget.UnFocus) or not valid(widget.Start) then
        error("Original card animation bindings unavailable")
    end
    -- The game widget contributes the original Image tracks. The multiplayer hit box handles input.
    for _, name in ipairs({ "NavButton", "DiscardShade", "DiscardCheck" }) do
        local child = widget[name]
        if valid(child) then child:SetVisibility(1) end
    end
    image.Slot:SetHorizontalAlignment(0)
    image.Slot:SetVerticalAlignment(0)
    image.Slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    return { widget = widget, image = image, discardShade = widget.DiscardShade, discardCheck = widget.DiscardCheck,
        clips = { focused = widget.Focus, idle = widget.UnFocus, draw = widget.Start } }
end

function original.createRewardVisual(controller, valid)
    local widget = createWidget(controller, loadObject(rewardClass, valid), valid)
    if not valid(widget) or not valid(widget.Image) or not valid(widget.Draw) or not valid(widget.ChangeToCard) then
        error("Original draw-card animation bindings unavailable")
    end
    return { widget = widget, image = widget.Image, draw = widget.Draw, change = widget.ChangeToCard }
end

function original.createRewardPanel(controller, valid)
    local widget = createWidget(controller, loadObject(rewardPanelClass, valid), valid)
    if not valid(widget) or not valid(widget.HorizontalBox_Card) or not valid(widget.FadeIn) or not valid(widget.FadeOut) then
        error("Original draw-card panel unavailable")
    end
    if valid(widget.DiscardCoin) then widget.DiscardCoin:SetVisibility(1) end
    local frame = widget.WB_Common_Frame
    return { widget = widget, row = widget.HorizontalBox_Card, fadeIn = widget.FadeIn, fadeOut = widget.FadeOut,
        frame = valid(frame) and frame or nil }
end

function original.duelHandLayout(controller, valid)
    local template = createWidget(controller, loadObject(beforeStartClass, valid), valid)
    local slot = template.WB_ChoiseHandItem_Right.Slot
    local a, o, p = slot:GetAnchors(), slot:GetOffsets(), slot:GetAlignment()
    return {
        anchors = { Minimum = { X = a.Minimum.X, Y = a.Minimum.Y }, Maximum = { X = a.Maximum.X, Y = a.Maximum.Y } },
        offsets = { Left = o.Left, Top = o.Top, Right = o.Right, Bottom = o.Bottom },
        alignment = { X = p.X, Y = p.Y },
        autoSize = slot:GetAutoSize()
    }
end

function original.glassQuestion(controller, valid)
    local library = StaticFindObject("/Script/Engine.Default__KismetMaterialLibrary")
    local base = readAsset("/Game/Bacchus/Art/Shared/BaseMaterial/BaseM_T2DArrayAnimation", valid)
    local digits = readAsset("/Game/Bacchus/Art/UI/Common/Number/T2DA_Number", valid)
    local material = library:CreateDynamicMaterialInstance(controller, base, FName("None"), 0)
    if not valid(material) then error("Glass question material unavailable") end
    material:SetTextureParameterValue(FName("TextureArray"), digits)
    material:SetScalarParameterValue(FName("UseChromaKey"), 0)
    material:SetScalarParameterValue(FName("Index"), 10)
    return material
end

function original.glassLabel(controller, valid)
    local template = createWidget(controller, loadObject(glassLabelClass, valid), valid)
    if not valid(template) or not valid(template.LabelText) then error("Original glass label unavailable") end
    template:SetLabel(FText("?"))
    return template
end

function original.createDuelHand(controller, valid, canvas, layout, zOrder, animation)
    local widget = createWidget(controller, loadObject(duelButtonClass, valid), valid)
    if not valid(widget) then return nil end
    for _, name in ipairs({ "NavButton", "Root_Hand_text_Right", "TextBox_Right", "Obi_Right_1W", "Obi_Right_2W" }) do
        local child = widget[name]
        if valid(child) then child:SetVisibility(1) end
    end
    if animation then
        local hand = widget.Hand_R
        if not valid(hand) then return nil end
        hand.Texture2DArray = animation.texture
        hand.MaxFrame = animation.frames
        hand.Loop = false
        hand.AutoStart = true
        hand["Auto Remove When Finished"] = false
        hand.UseChromaKey = true
    end
    local slot = canvas:AddChildToCanvas(widget)
    slot:SetAnchors(layout.anchors)
    slot:SetOffsets(layout.offsets)
    slot:SetAlignment(layout.alignment)
    slot:SetAutoSize(layout.autoSize)
    slot:SetZOrder(zOrder)
    widget:SetVisibility(animation and 3 or 2)
    return widget
end

function original.ruleVisual(controller, valid)
    local widget = createWidget(controller, loadObject(ruleDialogClass, valid), valid)
    local suggest = valid(widget) and widget.SuggestFamRule
    local dialogue = valid(suggest) and suggest.Dialogue
    if not valid(dialogue) then error("Original rule dialogue unavailable") end
    local accept = widget.OkButton
    if not valid(accept) or not valid(accept.NavButton) then error("Original rule button unavailable") end
    local ok, closeBounds = pcall(function()
        local slot = accept.Slot
        local anchors, align, pos = slot:GetAnchors().Minimum, slot:GetAlignment(), slot:GetPosition()
        local size = { X = 380, Y = 56 }
        return { x = 1920 * anchors.X + pos.X - size.X * align.X, y = 1080 * anchors.Y + pos.Y - size.Y * align.Y,
            width = size.X, height = size.Y }
    end)
    return {
        widget = widget,
        buttonStyle = accept.NavButton.WidgetStyle,
        buttonFont = accept.NavText.Font,
        closeBounds = ok and closeBounds or nil,
        reveal = function(rules)
            local first, second = rules[1], rules[2]
            local title = second and first.name .. "  " .. second.name or first.name
            -- The help dialog renders only its main body in manual mode.
            local description = second and (first.name .. ": " .. first.description .. "\n" ..
                second.name .. ": " .. second.description) or first.description
            widget:SetVisibility(4)
            accept:SetVisibility(2)
            suggest:SetVisibility(3)
            dialogue:SetVisibility(3)
            dialogue["Change Manual"](dialogue, true, false, FText("Femme's Deception"), FText(title),
                FText(description), FText(""))
            for _, field in ipairs({ "Text_Type", "Text_Heading", "00_Text_Main", "00_Text_NeedValue_00", "00_Text_NeedValue_01" }) do
                local text = dialogue[field]
                if valid(text) then text:SetJustification(1) end
            end
            dialogue["Request In"](dialogue)
        end
    }
end

local function widgetParts(controller, valid, widgetClass)
    local template = createWidget(controller, loadObject(widgetClass, valid), valid)
    if not valid(template) then error("Original widget unavailable: " .. widgetClass) end
    local tree = template.WidgetTree
    local named = {}
    local function visit(widget)
        if not valid(widget) then return end
        local name = widget:GetFullName():match("[^.: ]+$")
        if name then named[name] = widget end
        if widget:IsA("/Script/UMG.PanelWidget") then
            for index = 0, widget:GetChildrenCount() - 1 do visit(widget:GetChildAt(index)) end
        end
    end
    if valid(tree) then visit(tree.RootWidget) end
    return template, valid(tree) and tree.RootWidget or nil, named
end

local function detachParts(template, named, valid, fields)
    local parts = {}
    for index, field in ipairs(fields) do
        local part = template[field]
        if not valid(part) then part = named[field] end
        if not valid(part) then error("Missing original widget field: " .. field) end
        part:RemoveFromParent()
        part:SetRenderOpacity(1)
        parts[index] = part
    end
    return table.unpack(parts)
end

-- Reuse the stock widget trees without running the solo OpenMenu/quit handlers.
-- The native button keeps its image, keyboard glyph, padding and hover brushes.
function original.menuButton(controller, valid)
    local _, layout, named = widgetParts(controller, valid, gameMenuButtonClass)
    if not valid(layout) or not valid(named.OpenButton) or not valid(named.KeyGlyph) then
        error("Missing original Esc button")
    end
    named.KeyGlyph:SetText(FText("Esc"))
    return { display = layout, button = named.OpenButton, label = named.KeyGlyph }
end

function original.matchMenu(controller, valid)
    local _, layout, named = widgetParts(controller, valid, gameMenuClass)
    local content = named.Content
    if not valid(layout) or not valid(content) or not valid(named.WB_Common_Frame) or
        not valid(named.StatusList) or not valid(named.RoundBox) or not valid(named.GameLevelRoundText) then
        error("Missing original game menu layout")
    end
    -- Content includes solo progress, coins, navigation and action buttons.
    -- Retain the original frame, blur, round ribbon and four status rows.
    for i = 0, content:GetChildrenCount() - 1 do
        local child = content:GetChildAt(i)
        if valid(child) and child:GetAddress() ~= named.StatusList:GetAddress() then child:SetVisibility(1) end
    end
    if valid(named.ExitFade) then named.ExitFade:SetVisibility(1) end
    named.RoundBox:RemoveFromParent()
    local band = content:AddChildToCanvas(named.RoundBox)
    band:SetPosition({ X = 150, Y = 223 })
    band:SetSize({ X = 600, Y = 49 })
    named.RoundBox:SetVisibility(3)
    local fields = {
        { "Alcohol", "AlcoholMax", "Intoxication", "intox" }, { "LP", "LP", "Lives", "lives" },
        { "InitialHand", "InitialHand", "Cards in Hand", "cards" }, { "HandLimit", "HandLimit", "Max Intoxication", "cap" }
    }
    local values = {}
    for _, spec in ipairs(fields) do
        local label, value = named["Label_" .. spec[1]], named[spec[2] .. "ValueText"]
        if not valid(label) or not valid(value) then error("Missing original menu row: " .. spec[1]) end
        label:SetText(FText(spec[3]))
        values[spec[4]] = value
        local bonus = named[spec[2] .. "BonusText"]
        if valid(bonus) then bonus:SetVisibility(1) end
    end
    layout:SetRenderOpacity(1)
    return { layout = layout, title = named.GameLevelRoundText, values = values }
end

function original.currentRules(controller, valid)
    local template, _, named = widgetParts(controller, valid, currentRuleClass)
    named.TextBlock_Round = named.TextBlock_Round or named.TextBlock_Round_1
    local title, firstBar, firstName, secondBar, secondName = detachParts(template, named, valid,
        { "TextBlock_Round", "ImageBar", "TextBlock_SkillName", "ImageBar2", "TextBlock_SkillName2" })
    local guide = named.WB_Guide_Button or template.WB_Guide_Button
    local open = valid(guide) and guide.OpenButton
    return title, firstBar, firstName, secondBar, secondName, valid(open) and open.WidgetStyle or nil
end

function original.scoreVisual(controller, valid)
    local template, layout, named = widgetParts(controller, valid, singleScoreClass)
    local function findName(name)
        local part = template[name]
        return valid(part) and part or named[name]
    end
    local current = findName("TextBlock_Score")
    local limit = findName("TextBlock_MAX")
    local heading = findName("TextBlock_Name")
    if not valid(layout) or not valid(current) or not valid(limit) or not valid(heading) then
        error("Original score layout unavailable")
    end
    layout:SetRenderOpacity(1)
    layout:SetVisibility(3)
    for _, part in ipairs({ current, limit, heading }) do part:SetVisibility(3) end
    local line
    for _, child in pairs(named) do
        if child:IsA("/Script/UMG.Image") then
            line = child
            line:SetVisibility(3)
            line:SetRenderOpacity(1)
            line:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = 1 })
            break
        end
    end
    return { layout = layout, current = current, limit = limit, heading = heading, line = line }
end

function original.resultRow(controller, valid)
    local template, _, named = widgetParts(controller, valid, resultRowClass)
    return detachParts(template, named, valid, { "Text_Category", "Text_Old" })
end

function original.resultButton(controller, valid)
    local template = createWidget(controller, loadObject(resultOkClass, valid), valid)
    local accept = valid(template) and template.OkButton
    if not valid(accept) or not valid(accept.NavButton) or not valid(accept.NavText) then
        error("Original game-over button unavailable")
    end
    return { style = accept.NavButton.WidgetStyle, font = accept.NavText.Font, color = accept.NavText.ColorAndOpacity }
end

local function playSound(controller, name, valid)
    local sound = readAsset("/Game/Bacchus/Audio/SE/" .. name, valid)
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    statics:PlaySound2D(controller, sound, 1, 1, 0, nil, nil, true)
end

function original.rewardSound(controller, name, valid)
    local audio = StaticFindObject("/Script/Bacchus.Default__BCS_AudioLibrary")
    if valid(audio) then audio:PlaySE(controller, readAsset("/Game/Bacchus/Audio/SE/" .. name, valid), 1)
    else playSound(controller, name, valid) end
end

local function playBoardSound(scene, name, index)
    local audio = StaticFindObject("/Script/Bacchus.Default__BCS_AudioLibrary")
    local sound = readAsset("/Game/Bacchus/Audio/SE/" .. name, scene.valid)
    if scene.valid(audio) then
        local ok = pcall(function()
            local context = scene.valid(scene.drunkBoard.source) and scene.drunkBoard.source or scene.drunkBoard.actor
            local playing = audio:PlaySE(context, sound, 1)
            if index then
                if not scene.valid(playing) then error("Original board cue returned no audio component") end
                playing:SetIntParameter(FName("Index"), index)
            end
        end)
        if ok then
            if not scene.boardAudioNative then
                scene.boardAudioNative = true
                scene.log("Shared board sounds use the original Bacchus PlaySE route")
            end
            return
        end
    end
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if index then
        local playing = statics:SpawnSound2D(scene.controller, sound, 1, 1, 0, nil, false, true)
        if scene.valid(playing) then playing:SetIntParameter(FName("Index"), index) end
    else statics:PlaySound2D(scene.controller, sound, 1, 1, 0, nil, nil, true) end
end

function original.cupEffectSound(controller, kind, valid)
    local name = glassEffectSounds[kind]
    if name then pcall(playSound, controller, name, valid) end
end

-- GA_MainGameState_Cheer arms one pulse for the player's combined drink.
-- The stock subsystem decides the threshold, strength and bust suppression.
function original.armDrinkPulse(scene, entry, now)
    if not scene or not entry then return end
    local alcohol = 0
    for _, cup in ipairs(entry.cups) do alcohol = alcohol + cup.abv end
    local pulse = inWorld("BCS_NegaPulseSubsystem", scene.world, scene.valid)
    if not pulse then return end
    local ok, armed = pcall(function() return pulse:ArmForDrinkAnimation(alcohol, entry.status ~= "") end)
    if ok and armed then
        scene.drinkPulse, scene.pulseDeadline = pulse, now + 6
        scene.log("Original drink pulse armed: " .. alcohol)
    elseif not ok then scene.log("Original drink pulse unavailable: " .. tostring(armed)) end
end

function original.drinkPulsePlaying(scene, now, finished)
    if not scene or not scene.drinkPulse then return false end
    local pulse = scene.drinkPulse
    local ok, playing = pcall(function()
        if not scene.valid(pulse) then return false end
        if now >= scene.pulseDeadline then pulse:Stop(); return false end
        if finished then pulse:NotifyDrinkAnimationFinished() end
        return pulse:IsPendingForResult() or pulse:IsPlaying()
    end)
    if ok and playing then return true end
    scene.drinkPulse, scene.pulseDeadline = nil, nil
    return false
end

local function drunkLevel(scene, level)
    if level == (scene.drunkLevel or 0) then return end
    local ok, reason = pcall(function()
        local actor = scene.drunkActor
        if level == 0 then
            if scene.valid(actor) then actor:K2_DestroyActor() end
            scene.drunkActor = nil
        else
            if not scene.valid(actor) then
                local class = loadObject(drunkEffectClass, scene.valid)
                actor = scene.world:SpawnActor(class, { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 })
                if not scene.valid(actor) then error("Original drunk post-process actor unavailable") end
                scene.drunkActor = actor
                actor:ChobiSetDrunkEnabled(true)
            end
            actor:ChobiSetDrunkLevel(level)
        end
    end)
    scene.drunkLevel = level
    if ok then scene.log("Original drunk post-process level " .. level)
    else scene.log("Original drunk post-process unavailable: " .. tostring(reason)) end
end

-- GA_MainGame_UpdateDrunkEffect uses strict greater-than comparisons.
function original.syncAlcohol(scene, view)
    if scene.drunkPlayback then return end
    for _, player in ipairs(view.players) do
        if player.id == view.selfId then
            local value, cap = player.intox or 0, player.cap or 0
            local ratio = cap > 0 and value < cap and value / cap or 0
            drunkLevel(scene, ratio > .6 and 2 or ratio > .2 and 1 or 0)
            return
        end
    end
    drunkLevel(scene, 0)
end

function original.startDrunkPlayback(scene, view, now)
    local drunk, selfDrunk = false, nil
    for _, entry in ipairs(view.last.entries) do
        if entry.status ~= "" then
            drunk = true
            if entry.id == view.selfId then selfDrunk = entry; break end
        end
    end
    if not drunk then return end
    scene.drunkPlayback = { since = now, stage = "lead-in", swayAt = selfDrunk and now or nil }
    if not selfDrunk then return "Someone got knocked out" end
    pcall(playSound, scene.controller, "PlayerVomit", scene.valid)

    drunkLevel(scene, 4)
    return selfDrunk.overkill and "Overkill!" or "You got knocked out"
end

local function cameraFade(scene, from, to, duration, hold)
    if not scene.valid(scene.camera) then return false end
    local ok, reason = pcall(function()
        scene.camera:StartCameraFade(from, to, duration, blackoutColor, false, hold)
    end)
    if not ok then scene.log("Original blackout fade unavailable: " .. tostring(reason)) end
    return ok
end

function original.tickDrunkPlayback(scene, now)
    local playback = scene.drunkPlayback
    if not playback then return false end
    local elapsed = now - playback.since
    local fadeOut, fadeIn = 0.55, 0.65
    if playback.stage == "lead-in" and elapsed >= (playback.swayAt and 1.45 or 0.9) then
        playback.stage, playback.since = "blackout", now
        playback.fading = cameraFade(scene, 0, 1, fadeOut, true)
        pcall(playSound, scene.controller, "Blackout", scene.valid)
        if playback.fading then scene.log("Original drunk blackout started") end
    elseif playback.stage == "blackout" and elapsed >= 0.9 then
        if playback.swayAt then drunkLevel(scene, 0) end
        playback.stage, playback.since = "recover", now
        if playback.fading then cameraFade(scene, 1, 0, fadeIn, false) end
    elseif playback.stage == "recover" and elapsed >= fadeIn then
        if playback.fading and scene.valid(scene.camera) then pcall(function() scene.camera:StopCameraFade() end) end
        scene.drunkPlayback = nil
        return false
    end
    elapsed = now - playback.since
    if playback.stage == "recover" then return true, nil, 1 - elapsed / fadeIn end
    local sway = playback.swayAt and now - playback.swayAt
    return true, sway, playback.stage == "blackout" and math.min(elapsed / fadeOut, 1) or 0
end

function original.setDrunkDialogue(scene, motion, fade)
    fade = fade or 0
    local active = motion ~= nil or fade > 0
    local dialogue = scene.drunkDialogue
    if not active and not dialogue then return end
    if not dialogue then
        dialogue = {}
        for _, widget in ipairs(FindAllOf("WB_MainGame_DialogueText_C") or {}) do
            if belongsToWorld(widget, scene.world, scene.valid) then
                local transform = widget.RenderTransform
                dialogue[#dialogue + 1] = { widget = widget, opacity = widget:GetRenderOpacity(), transform = {
                    Translation = { X = transform.Translation.X, Y = transform.Translation.Y },
                    Scale = { X = transform.Scale.X, Y = transform.Scale.Y },
                    Shear = { X = transform.Shear.X, Y = transform.Shear.Y },
                    Angle = transform.Angle
                } }
            end
        end
        scene.drunkDialogue = dialogue
    end
    for _, entry in ipairs(dialogue) do
        local widget, base = entry.widget, entry.transform
        if scene.valid(widget) then
            if motion then
                widget:SetRenderTransform({
                    Translation = { X = base.Translation.X + motion.X, Y = base.Translation.Y + motion.Y },
                    Scale = base.Scale, Shear = { X = base.Shear.X + motion.shear, Y = base.Shear.Y },
                    Angle = base.Angle + motion.angle
                })
            elseif dialogue.moving then widget:SetRenderTransform(base) end
            if fade ~= dialogue.fade then widget:SetRenderOpacity(entry.opacity * (1 - fade)) end
        end
    end
    dialogue.moving, dialogue.fade = motion ~= nil, fade
    if not active then scene.drunkDialogue = nil end
end

function original.startPlayerClip(controller, name, valid, now, canvas, handLayout)
    local clip = playerClips[name]
    local texture = readAsset("/Game/Bacchus/Art/Character/Player/Media/" .. clip.texture, valid)
    local widget, attached
    if name == "snap" and handLayout then
        widget = original.createDuelHand(controller, valid, canvas, handLayout, 14,
            { texture = texture, frames = clip.frames })
        attached = true
    else
        widget = createWidget(controller, loadObject(playerAnimationClass, valid), valid)
        if not valid(widget) then return nil end
        widget.Texture2DArray = texture
        widget.MaxFrame = clip.frames
        widget.Loop = false
        widget.AutoStart = true
        widget["Auto Remove When Finished"] = false
        widget.UseChromaKey = true
        if clip.scale then
            widget:SetRenderTransformPivot({ X = clip.anchor, Y = 1 })
            widget:SetRenderScale({ X = clip.scale, Y = clip.scale })
        end
        if name == "drink" then
            local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
            if valid(layout) then
                local size, scale = layout:GetViewportSize(controller), layout:GetViewportScale(controller)
                if size.X > 0 and size.Y > 0 and scale > 0 then
                    local imageWidth = math.min(size.X, size.Y * 16 / 9)
                    local gutter = (size.X - imageWidth) / 2
                    -- Cover the green margin in all frames where the cup is raised.
                    -- The original 1920 px texture shows the glove past x=1408 until it retracts.
                    local crop = imageWidth * (512 / 1920)
                    widget:SetRenderTranslation({ X = (gutter + crop) * clip.scale / scale, Y = 0 })
                end
            end
        end
        widget:SetVisibility(3)
        widget:AddToViewport(95)
    end
    if not valid(widget) then return nil end
    pcall(playSound, controller, clip.sound, valid)
    return { widget = widget, attached = attached, limit = now + clip.frames / 30 + 0.45 }
end

function original.tickPlayerClip(clip, valid, now)
    if not valid(clip.widget) then return false end
    if clip.attached then
        if not valid(clip.widget:GetParent()) then return false end
    elseif not clip.widget:IsInViewport() then return false end
    if now < clip.limit then return true end
    clip.widget:RemoveFromParent()
    return false
end

-- WB_MainGame_RunSkill animates a separate world-space post process. Unmounting
-- the movie mid-fade skips the final strength keyframe. Only touch its own volume.
local function moviePostProcess(movie, valid)
    if valid(movie.postProcess) then return movie.postProcess end
    if not valid(movie.surface) then return end
    local volume = movie.surface["Spawned PPVolume"]
    if valid(volume) and valid(volume.PostProcess) then
        movie.postProcess = volume.PostProcess
        return movie.postProcess
    end
end

function original.stopTrick(movie, valid)
    if not movie or movie.stopped then return end
    movie.stopped = true
    local ok, reset = pcall(function()
        local effect = moviePostProcess(movie, valid)
        if not effect then return false end
        effect.BlendWeight = 0
        effect.bEnabled = false
        return true
    end)
    movie.postProcess = nil
    if valid(movie.surface) then pcall(function() movie.surface:RemoveFromParent() end) end
    if valid(movie.player) then pcall(function() movie.player:Close() end) end
    if movie.log and (not ok or not reset) then
        movie.log("RunSkill post-process " .. (ok and "already detached" or "reset failed: " .. tostring(reset)) ..
            " (" .. movie.kind .. ")")
    end
end

function original.startTrick(controller, cue, valid, log)
    local media = trickMedia[cue.kind]
    local path = media and "/Game/Bacchus/Movie/Player/T_PLAYER_" .. media
    if cue.kind == "ruleFallback" then path = famArt.movies.T01 end
    if not path then return nil end
    local source = readAsset(path, valid)
    local widget = createWidget(controller, loadObject(trickMovieClass, valid), valid)
    if not valid(widget) then error("Original trick movie widget unavailable") end
    local player = readAsset("/Game/Bacchus/Art/UI/MainGame/RunSkill/MP_MainGame_Runskill", valid)
    local movie = { surface = widget, player = player, kind = cue.kind, sequence = cue.sequence, log = log }
    local ok, reason = pcall(function()
        widget["Media Source"] = source
        widget:AddToViewport(85)
        -- Retain the component while the widget is live, even if it detaches itself later.
        pcall(moviePostProcess, movie, valid)
        if valid(widget.SkipButton) then
            widget.SkipButton:SetIsEnabled(false)
            widget.SkipButton:SetVisibility(1)
        end
        movie.since = os.clock()
    end)
    if not ok then original.stopTrick(movie, valid); error(reason) end
    return movie
end

function original.trickFinished(movie, valid, now)
    if not valid(movie.surface) or not movie.surface:IsInViewport() or not valid(movie.player) then return true end
    local skip = movie.surface.SkipButton
    if valid(skip) and skip:IsVisible() then skip:SetVisibility(1) end
    if movie.player:IsPlaying() then movie.played = true; movie.pausedAt = nil end
    local elapsed = now - movie.since
    if movie.played and not movie.player:IsPlaying() then
        movie.pausedAt = movie.pausedAt or now
        return now - movie.pausedAt > 0.75 or elapsed > 30
    end
    return elapsed > (movie.played and 30 or 4)
end

function original.mount(controller, construct, valid, modalZ, opaque)
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not valid(library) then error("Original widget library unavailable") end
    local surface = library:Create(controller, loadObject(guideClass, valid), controller)
    if not valid(surface) then error("Original guide widget unavailable") end
    local guide = surface.TextBlock_Guide
    local owner = surface.WidgetTree
    if not valid(owner) and valid(guide) then owner = guide:GetOuter() end
    if not valid(owner) then error("Original guide widget tree unavailable") end
    local root = owner.RootWidget
    local canvas = construct("/Script/UMG.CanvasPanel", owner)
    local design = construct("/Script/UMG.SizeBox", owner)
    design:SetWidthOverride(1920)
    design:SetHeightOverride(1080)
    design:SetContent(canvas)
    local scaled = construct("/Script/UMG.ScaleBox", owner)
    scaled:SetStretch(2) -- EStretch::ScaleToFit
    scaled:SetContent(design)
    if valid(root) and root:IsA("/Script/UMG.Overlay") then
        for index = 0, root:GetChildrenCount() - 1 do
            local child = root:GetChildAt(index)
            if valid(child) then
                if not valid(guide) and child:IsA("/Script/UMG.TextBlock") then guide = child end
                child:SetVisibility(1)
            end
        end
        if opaque then
            -- Fill the letterbox/pillarbox area too, including between the lobby and title menus.
            local backdrop = construct("/Script/UMG.Border", owner)
            backdrop:SetBrushColor({ R=0, G=0, B=0, A=1 })
            local base = root:AddChildToOverlay(backdrop)
            base:SetHorizontalAlignment(0)
            base:SetVerticalAlignment(0)
        end
        local slot = root:AddChildToOverlay(scaled)
        if not valid(slot) then error("Original scene controls could not be placed in the viewport") end
        slot:SetHorizontalAlignment(0)
        slot:SetVerticalAlignment(0)
    else
        owner.RootWidget = scaled
        root = scaled
    end
    -- Consume clicks on the table between multiplayer controls. Solo map actors are still loaded.
    local inputShield = construct("/Script/UMG.Button", owner)
    inputShield:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
    local shieldSlot = canvas:AddChildToCanvas(inputShield)
    shieldSlot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
    shieldSlot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    shieldSlot:SetZOrder(-100)
    surface:AddToViewport(modalZ or 90)
    -- The solo guide starts with its animated root fully transparent.
    surface:StopAllAnimations()
    surface:SetRenderOpacity(1)
    surface:SetVisibility(4)
    root:SetRenderOpacity(1)
    root:SetVisibility(4)
    local presentation = { surface = surface, canvas = canvas, owner = owner,
        template = { NavText = valid(guide) and guide or nil }, controller = controller, library = library, focusTarget = inputShield,
        oldClicks = controller.bEnableClickEvents, oldHover = controller.bEnableMouseOverEvents }
    if not modalZ then original.takeInput(presentation) end
    return presentation
end

function original.takeInput(presentation)
    local controller = presentation.controller
    controller.bEnableClickEvents = false
    controller.bEnableMouseOverEvents = false
    controller.bShowMouseCursor = true
    presentation.library:SetInputMode_UIOnlyEx(controller, presentation.focusTarget, 0, true)
end

function original.releaseInput(presentation, valid)
    local controller = presentation.controller
    if valid(controller) then
        controller.bEnableClickEvents = presentation.oldClicks == true
        controller.bEnableMouseOverEvents = presentation.oldHover == true
    end
end

local function cameraModes(valid)
    local enum = StaticFindObject(farModePath)
    if not valid(enum) then return nil end
    local modes = {}
    enum:ForEachName(function(name, value)
        local mode = name:ToString():match("::(%w+)$")
        if mode then modes[mode] = value end
    end)
    return modes
end

local function updateCameraMode(scene)
    local nextMode = (scene.meterCloseup and scene.cameraModes.WatchBoard) or
        (scene.cardCamera and (scene.cameraModes.BeforeStart or scene.cameraModes.WatchBoard)) or scene.cameraModes.Far
    if scene.cameraMode == nextMode then return false end
    scene.cameraMode = nextMode
    scene.log(scene.meterCloseup and "Original board close-up requested" or
        scene.cardCamera and "Original card camera requested" or "Original table camera requested")
    return true
end

function original.setCardView(scene, active)
    scene.cardCamera = active
    return updateCameraMode(scene)
end

local function removeTitleLayers(scene, widget)
    local parent = widget:GetParent()
    while scene.valid(parent) do
        for index = 0, parent:GetChildrenCount() - 1 do
            local child = parent:GetChildAt(index)
            if scene.valid(child) and child:GetAddress() ~= widget:GetAddress() then
                scene.layers[#scene.layers + 1] = { widget = child, visibility = child:GetVisibility() }
                child:SetVisibility(2) -- Hidden preserves the geometry of the original title canvas.
            end
        end
        widget, parent = parent, parent:GetParent()
    end
end

function original.reviewShelf(scene, visible, hand)
    scene.menuLeftHand = scene.valid(hand) and hand:GetAddress() or nil
    if scene.reviewRack == visible and (not visible or scene.valid(scene.rackActor)) then return end
    scene.reviewRack = visible
    if not visible then
        if scene.valid(scene.rackActor) then scene.rackActor:SetActorHiddenInGame(true) end
        return
    end
    for _, board in ipairs(FindAllOf("BP_DrinkBoard_C") or {}) do
        if belongsToWorld(board, scene.world, scene.valid) then
            scene.rackActor = board
            board:SetActorHiddenInGame(false)
            return
        end
    end
end

local function suppressSoloPrompts(scene)
    for _, className in ipairs(soloPrompts) do
        for _, prompt in ipairs(FindAllOf(className) or {}) do
            if belongsToWorld(prompt, scene.world, scene.valid) and prompt:GetAddress() ~= scene.matchConfirm and
                prompt:GetAddress() ~= scene.menuLeftHand and
                prompt:IsVisible() then
                local address = prompt:GetAddress()
                if not scene.prompts[address] then
                    scene.prompts[address] = { widget = prompt, visibility = prompt:GetVisibility() }
                    scene.log("Hidden solo prompt " .. className)
                end
                prompt:SetVisibility(1)
            end
        end
    end
    for _, className in ipairs(soloActors) do
        for _, actor in ipairs(FindAllOf(className) or {}) do
            if belongsToWorld(actor, scene.world, scene.valid) and not actor.bHidden and
                not (className == "BP_DrinkBoard_C" and scene.reviewRack) then
                local address = actor:GetAddress()
                if not scene.hiddenActors[address] then
                    scene.hiddenActors[address] = actor
                    scene.log("Hidden solo prop " .. className)
                end
                actor:SetActorHiddenInGame(true)
            end
        end
    end
end

local function vectorCopy(vector)
    return { X = vector.X, Y = vector.Y, Z = vector.Z }
end

local function writeOffset(camera, offset)
    local property = camera.CameraPositionOffset
    property.X, property.Y, property.Z = offset.X, offset.Y, offset.Z
end

function original.setMeterView(scene, active)
    if scene.meterCloseup == active then return false end
    scene.meterCloseup = active
    if active and scene.savedOffset and scene.valid(scene.camera) then
        scene.tableOffsetBeforeMeter = vectorCopy(scene.camera.CameraPositionOffset)
        writeOffset(scene.camera, scene.savedOffset)
    elseif scene.tableOffsetBeforeMeter and scene.valid(scene.camera) then
        writeOffset(scene.camera, scene.tableOffsetBeforeMeter)
        scene.tableOffsetBeforeMeter = nil
    end
    return updateCameraMode(scene)
end

local function cameraDistance(camera, character)
    local eye, focal = camera:GetCameraLocation(), character:K2_GetComponentLocation()
    return math.sqrt((eye.X - focal.X)^2 + (eye.Y - focal.Y)^2 + (eye.Z - focal.Z)^2)
end

local function widenPartyCamera(scene)
    local camera, fam = scene.camera, scene.fam
    local distance = cameraDistance(camera, fam.PaperFlipbook_Front)
    local pull = math.min(80, math.max(45, distance * 0.325))
    local saved = vectorCopy(camera.CameraPositionOffset)
    scene.savedOffset, scene.baseDistance = saved, distance
    writeOffset(camera, { X = saved.X - pull, Y = saved.Y, Z = saved.Z })
    scene.log(("Party camera pullback requested: %.1f (was %.1f from Fam)"):format(pull, distance))
end

local function attachLayer(scene, src, flipbook, pose)
    local point, rotation, scale = seatLayout.place(pose,
        src:K2_GetComponentLocation(), src:K2_GetComponentRotation(), src:K2_GetComponentScale())
    local actor = scene.world:SpawnActor(scene.flipbookClass, point, rotation)
    if not scene.valid(actor) then error("Could not create an original-asset side seat") end
    scene.actors[#scene.actors + 1] = actor
    local component = actor.RenderComponent
    if not scene.valid(component) then error("Original Paper2D component unavailable") end
    actor:SetActorScale3D(scale)
    local material = src:GetMaterial(0)
    if scene.valid(material) then component:SetMaterial(0, material) end
    if flipbook then
        component:SetFlipbook(flipbook)
        component:SetLooping(false)
    end
    return component
end

function original.setPortraits(scene, activePortraits, famSeats)
    if not scene.valid(scene.fam) then return end
    scene.activePortraits = activePortraits
    if famSeats then
        scene.famSeats = {}
        for _, seat in pairs(famSeats) do scene.famSeats[seat] = true end
    end
    local farAction = scene.seatActions.far
    if scene.farLayers then
        for _, component in ipairs(scene.farLayers) do
            if scene.valid(component) then component:SetVisibility(farAction ~= nil and farAction.flipbooks ~= nil, false) end
        end
    end
    for seat, plane in pairs(scene.portraitPlanes or {}) do
        local action = scene.seatActions[seat]
        local idle = scene.sideIdle[seat]
        local hidden = (action and action.movieVisible or idle and idle.visible) == true
        if hidden ~= (plane.hidden == true) and scene.valid(plane.actor) then
            plane.actor:SetActorHiddenInGame(hidden)
            plane.hidden = hidden
        end
    end
    if activePortraits.far or (scene.party and scene.famSeats and not scene.famSeats.far) or
        (farAction and (farAction.movieVisible or farAction.flipbooks)) or (scene.sideIdle.far and scene.sideIdle.far.visible) then
        if not scene.famPortrait then scene.famPortrait = { hidden = scene.fam.bHidden == true } end
        scene.fam:SetActorHiddenInGame(true)
    elseif scene.famPortrait then
        scene.fam:SetActorHiddenInGame(scene.famPortrait.hidden)
        scene.famPortrait = nil
    end
    for seat, pair in pairs(scene.sideLayers or {}) do
        local action = scene.seatActions[seat]
        local visible = action and action.flipbooks and not activePortraits[seat]
        for _, component in ipairs(pair) do
            if scene.valid(component) then component:SetVisibility(visible == true, false) end
        end
    end
end

local function makeSeatMovie(scene, seat)
    local source = scene.fam.PlaneMovie
    if not scene.valid(source) then error("Original Fam movie plane unavailable") end
    local media = seatMedia[seat]
    local player = readAsset(media.path .. "MP_" .. media.name, scene.valid)
    local texture = readAsset(media.path .. "MT_" .. media.name, scene.valid)
    local point, rotation, scale = seatLayout.place(scene.sidePoses[seat],
        source:K2_GetComponentLocation(), source:K2_GetComponentRotation(), source:K2_GetComponentScale())
    local actor = scene.world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"), point, rotation)
    if not scene.valid(actor) then error("Could not create Fam movie plane") end
    scene.actors[#scene.actors + 1] = actor
    actor:SetActorHiddenInGame(true)
    actor:SetActorEnableCollision(false)
    local component = actor.StaticMeshComponent
    component:SetMobility(2)
    component:SetStaticMesh(source.StaticMesh)
    actor:SetActorScale3D(scale)
    local material = readAsset("/Game/Bacchus/Art/Character/Fam/MI_Fam_Movie", scene.valid)
    local brush = component:CreateDynamicMaterialInstance(0, material, FName("None"))
    brush:SetScalarParameterValue(FName("UseTexture01"), 0)
    brush:SetScalarParameterValue(FName("UseMouthOverlay"), 0)
    brush:SetTextureParameterValue(FName("Texture00"), texture)
    local movie = { actor = actor, scale = scale, player = player, texture = texture, looping = player:IsLooping(), autoPlay = player.PlayOnOpen }
    -- The artwork has transparent padding above the hair. Use the visible
    -- crown on the placed plane, independent of the current animation frame.
    movie.head = { X = point.X, Y = point.Y, Z = point.Z + 69 }
    scene.seatMovies[seat] = movie
    return movie
end

local function closeMovie(movie)
    movie.actor:SetActorHiddenInGame(true)
    movie.player:Close()
    movie.player.PlayOnOpen = movie.autoPlay
    movie.player:SetLooping(movie.looping)
end

local clearMedia
local function stopSideIdle(scene, seat)
    local idle = scene.sideIdle[seat]
    if not idle then return end
    clearMedia(scene,idle)
    if idle.movie then closeMovie(idle.movie) end
    scene.sideIdle[seat] = nil
end

local seatOrder = { "far", "left", "right" }

local function openClip(scene, movie, profile, key, code, loop)
    local player = movie.player
    player.PlayOnOpen = true
    player:SetLooping(loop)
    local function source(path) return readAsset(path, scene.valid) end
    local opened
    if profile then opened = characters.open(player, profile, key, source)
    else opened = player:OpenSource(source(assert(famArt.movies[code]))) end
    if not opened then error("Could not open " .. (code or key)) end
end

-- Reuse the same movie plane and material as the far seat, without opening
-- a match or borrowing the story player's media channel.
function original.barDrunk(s)
    local fam=original.barActor("BP_BT0000_C",s.world,s.valid)
    if not fam then return end
    local scene={valid=s.valid,world=s.world,fam=fam,sidePoses={},actors={},seatMovies={}}
    local function finish()
        if scene.seatMovies.far then pcall(closeMovie,scene.seatMovies.far) end
        for _,actor in ipairs(scene.actors) do
            if s.valid(actor) then actor:K2_DestroyActor() end
        end
    end
    local ok,movie=pcall(function()
        local m=makeSeatMovie(scene,"far")
        openClip(scene,m,nil,nil,"P04",false)
        return m
    end)
    if not ok then finish();s.log("Bar drunk animation unavailable: "..tostring(movie));return end
    return {finish=finish,playing=function()
        if not s.valid(movie.actor) or not s.valid(movie.player) then return false end
        if not movie.player:IsPlaying() then return false end
        movie.actor:SetActorHiddenInGame(false)
        return true
    end}
end

local library = require("character_library")
clearMedia=function(scene, state)
    local plane=state.mediaPlane
    if plane and scene.valid(plane) then pcall(function() plane:K2_DestroyActor() end) end
    state.mediaPlane,state.mediaHead,state.mediaItem=nil,nil,nil
end

-- A local image uses the same stock MediaSource as a clock, with its movie
-- plane hidden. Looping stills stay in place until the state changes.
local function openImported(scene,state,seat,profile,key,seed,stock,loop)
    local item=library.choose(profile,key,(scene.characterSeed or "").."/"..seed)
    scene.mediaCache=scene.mediaCache or {}
    local face=assert(require("portraits").preview(scene.mediaCache,profile.root,item,scene.controller,scene.valid),
        "Missing character preview")
    local mat=assert(scene.mat,"Table not ready")
    state.mediaItem=item
    if not loop or item.ms>0 then
        local movie=scene.seatMovies[seat] or makeSeatMovie(scene,seat)
        state.movie=movie
        if item.ms>0 then
            local player=movie.player
            player.PlayOnOpen=true
            player:SetLooping(loop)
            assert(player:OpenFile(library.path(profile.root,item,true)),"Could not open character video")
            face={texture=movie.texture,aspect=face.aspect,chroma=item.chroma,bounds=face.bounds}
        else
            openClip(scene,movie,nil,key,stock,false)
        end
    end
    state.mediaPlane,state.mediaHead=worldPortraits.still(scene,seat,face,mat,readAsset)
    state.mediaPlane:SetActorHiddenInGame(true)
    scene.log(("Imported %s %s at %s"):format(key,item.ms>0 and (item.ms.."ms") or (stock or "image"),seat))
end

local function syncSideIdle(scene)
    if not scene.famSeats then return end
    for _, seat in ipairs(seatOrder) do
        local member = scene.members and scene.members[seat]
        local eliminated = member and member.eliminated
        local profile = member and member.profile
        local key = eliminated and "eliminated" or "idle"
        local code
        if not profile then
            if eliminated then code = "I25"
            elseif member and member.fam then code = famArt.select("Idle", member.ctx)
            elseif not scene.members and scene.famSeats[seat] then code = "I01" end
        end
        local path = profile and profile.clips[key] or famArt.movies[code]
        local idle = scene.sideIdle[seat]
        if idle and (idle.path ~= path or idle.profile ~= profile) then
            stopSideIdle(scene, seat)
            idle = nil
        end
        if not path or scene.seatActions[seat] then stopSideIdle(scene, seat)
        elseif not idle then
            idle = { path = path, profile = profile }
            scene.sideIdle[seat] = idle
            local ok, reason = pcall(function()
                if profile and profile.imported then
                    openImported(scene,idle,seat,profile,key,member.seed,nil,true)
                    if not idle.movie then
                        idle.visible=true
                        idle.mediaPlane:SetActorHiddenInGame(false)
                    end
                else
                    idle.movie = scene.seatMovies[seat] or makeSeatMovie(scene, seat)
                    openClip(scene, idle.movie, profile, key, code, true)
                end
            end)
            if not ok then
                clearMedia(scene,idle)
                if idle.movie then closeMovie(idle.movie); idle.movie = nil end
                if profile and profile.imported and not scene.mat then scene.sideIdle[seat]=nil end
                scene.log("Seat idle unavailable at " .. seat .. ": " .. tostring(reason))
            end
        elseif idle.movie and not idle.visible and idle.movie.player:IsPlaying() then
            idle.movie.player:SetLooping(true)
            idle.visible = true
            local surface=idle.mediaPlane or idle.movie.actor
            surface:SetActorHiddenInGame(false)
            scene.log((code == "I25" and "Eliminated I25 loop playing at " or
                "Seat idle " .. (code or profile.id .. "/" .. key) .. " playing at ") .. seat)
        end
    end
end

local function stopVoice(scene)
    local component = scene.famAudio
    scene.famAudio = nil
    if scene.valid(component) then pcall(function() component:Stop() end) end
end

-- One voice across the table. Multiple players may reach the same cup at different times.
local function playVoice(scene, sound, group)
    if not sound or scene.heard[group] then return end
    scene.heard[group] = true
    local ok, reason = pcall(function()
        local voice = readAsset("/Game/Bacchus/Audio/" .. sound, scene.valid)
        local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        stopVoice(scene)
        local component = statics:SpawnSound2D(scene.controller, voice, 1, 1, 0, nil, false, true)
        if not scene.valid(component) then error("No audio component") end
        scene.famAudio = component
        scene.log("Fam audio " .. group .. " · " .. sound)
    end)
    if not ok then scene.log("Fam audio unavailable: " .. tostring(reason)) end
end

-- The level actor keeps its own Movie plane active. Hide the whole actor while
-- rendering a paired flipbook instead of changing Paper2D layers underneath it.
local function flipbookPair(scene, seat, back, front)
    if seat ~= "far" then return scene.sideLayers[seat] end
    if not scene.farLayers then
        scene.flipbookClass = scene.flipbookClass or StaticFindObject("/Script/Paper2D.PaperFlipbookActor")
        if not scene.valid(scene.flipbookClass) then error("Paper2D unavailable") end
        local rear = attachLayer(scene, scene.fam.PaperFlipbook_Back, back)
        rear:SetVisibility(false, false)
        local face = attachLayer(scene, scene.fam.PaperFlipbook_Front, front)
        face:SetVisibility(false, false)
        scene.farLayers = { rear, face }
    end
    return scene.farLayers
end

local function playSeatClip(scene, action, take, now)
    local seat, code = action.seat, take.code
    stopSideIdle(scene, seat)
    action.clip, action.take = take.key, take
    action.started, action.observed, action.paused = now, nil, nil
    local prefix = famArt.layers[code]
    if action.profile and action.profile.imported then
        openImported(scene,action,seat,action.profile,take.key,action.seed.."/"..take.group,take.stock,false)
    elseif prefix then
        local back, front = readAsset(prefix .. "BACK", scene.valid), readAsset(prefix .. "FRONT", scene.valid)
        local pair = flipbookPair(scene, seat, back, front)
        local duration = math.max(back:GetTotalDuration(), front:GetTotalDuration())
        original.setPortraits(scene, scene.activePortraits or {})
        action.flipbooks = { components = pair, untilTime = now + duration }
        for index, flipbook in ipairs({ back, front }) do
            local component = pair[index]
            component:SetVisibility(true, false)
            component:SetFlipbook(flipbook)
            component:SetLooping(false)
            component:PlayFromStart()
        end
        action.observed = now
        original.setPortraits(scene, scene.activePortraits or {})
    else
        local movie = scene.seatMovies[seat] or makeSeatMovie(scene, seat)
        action.movie = movie
        openClip(scene, movie, action.profile, take.key, code, false)
    end
    scene.log(("Seat %s: %s · %s"):format(seat, take.key, code or action.profile.id))
end

local function endSeatClip(scene, action)
    clearMedia(scene,action)
    if action.movie then
        closeMovie(action.movie)
        action.movie, action.movieVisible = nil, nil
    end
    if action.flipbooks then
        for index, component in ipairs(action.flipbooks.components) do
            if scene.valid(component) then
                component:SetVisibility(false, false)
            end
        end
        action.flipbooks = nil
    end
end

local function clearSeatActions(scene)
    stopVoice(scene)
    for _, action in pairs(scene.seatActions) do endSeatClip(scene, action) end
    scene.seatActions, scene.heard = {}, {}
end

local function updateSeatClip(scene, action, now)
    local movie = action.movie
    if movie then
        if movie.player:IsPlaying() then
            action.observed = action.observed or now
            action.paused = nil
            if not action.movieVisible and (action.mediaItem or now - action.observed >= 0.08) then
                action.movieVisible = true
                local surface=action.mediaPlane or movie.actor
                surface:SetActorHiddenInGame(false)
                original.setPortraits(scene, scene.activePortraits or {})
                scene.log("Seat movie rendered at " .. action.seat .. ": " .. action.clip)
            end
        elseif action.observed then action.paused = action.paused or now end
    end
    local take = action.take
    if take and take.sound and (action.movieVisible or action.flipbooks) and not action.paused and
        now - action.observed >= take.delay then
        playVoice(scene, take.sound, take.group)
        take.sound = nil
    end
    if action.flipbooks then return now < action.flipbooks.untilTime end
    if action.mediaItem and action.observed then
        local ms=action.mediaItem.ms
        if action.paused or (ms>0 and now-action.observed>=ms/1000) then return false end
    end
    return movie and now - action.started < (action.observed and 25 or 4) and
        (not action.paused or now - action.paused < 0.25)
end

local function addTake(action, key, event, ctx, group, cup)
    local take = { key = key, group = group or key }
    if action.profile and action.profile.imported then
        take.stock = assert(famArt.select(event,ctx),event)
    elseif not action.profile then
        take.code = assert(famArt.select(event, ctx), event)
        if action.fam then take.sound, take.delay = famArt.sound(event, take.code, ctx, cup) end
    end
    action.clips[#action.clips + 1] = take
    return take
end

local function resultAction(view, member, entry)
    local action = { id = entry.id, seat = member.seat, profile = member.profile, fam = member.fam, clips = {}, seed=member.seed }
    local before = famArt.context(view, entry.before)
    local after = famArt.context(view, entry.value)
    if (member.fam or member.profile) and entry.animationCups > 0 then
        addTake(action, "cheer", "Cheers", before)
        local strong
        for index = 1, entry.animationCups do
            strong = entry.cups[index].abv >= 5
            addTake(action, strong and "strong" or "drink", strong and "Drink.Strong" or "Drink.Weak",
                before, "cup" .. index, index - 1)
        end
        if member.fam and entry.status == "" then
            addTake(action, "result", strong and "Result.Strong" or "Result.Weak", after)
        end
    end
    if entry.status ~= "" then
        local key = entry.overkill and "overkill" or "drunk"
        addTake(action, key, key, after, "puke")
    end
    if #action.clips > 0 then return action end
end

-- Scripted stock events never become extra requirements for new characters.
function original.playFamEvent(scene, seat, event)
    local member = scene.members and scene.members[seat]
    if not member or not member.fam or member.eliminated or not famArt.select(event, member.ctx) then return end
    local prior = scene.seatActions[seat]
    if prior and not prior.ambient then return end
    if prior then endSeatClip(scene, prior) end
    local action = { id = member.id, seat = seat, fam = true, clips = {}, ambient = true }
    local take = addTake(action, event, event, member.ctx)
    scene.seatActions[seat] = action
    return take
end

function original.ruleMotion(scene, view, event)
    if not scene or scene.seatView ~= view or
        not (view.phase == "act" or view.phase == "review-rule" or view.phase == "choose-menu") then return end
    for _, seat in ipairs(seatOrder) do
        local take = original.playFamEvent(scene, seat, event)
        if take and event == "Suggest" then
            take.sound, take.delay, take.group = famArt.ruleVoice(view.rules, view.round), 0, "rule" .. view.round
        end
    end
end

local function bindMembers(scene, view, famSeats)
    scene.seatView, scene.members = view, {}
    for _, player in ipairs(view.players or {}) do
        local seat = famSeats[player.id] or (scene.customSeats and scene.customSeats[player.id])
        if seat and player.id ~= view.selfId and not player.departed then
            local profile = characters.byId[player.portrait] or (scene.peerRoles and scene.peerRoles[player.id])
            if profile and profile.imported and not scene.allowImported then profile=nil end
            local seed=("%s/%s/%s"):format(player.id,view.round or 0,view.performanceVersion or 0)
            scene.members[seat] = { id = player.id, seat = seat, profile = profile, seed=seed, eliminated = player.lives == 0,
                fam = not profile and famSeats[player.id] ~= nil,
                ctx = famArt.context(view, player.intox) }
        end
    end
    for seat, action in pairs(scene.seatActions) do
        local member = scene.members[seat]
        if not member or member.id ~= action.id or (action.ambient and member.eliminated) then
            endSeatClip(scene, action)
            scene.seatActions[seat] = nil
            stopVoice(scene)
        end
    end
end

function original.updateSeatActions(scene, view, famSeats, now)
    if scene.seatView ~= view then bindMembers(scene, view, famSeats) end
    local result = (view.phase == "result" or view.phase == "ended") and view.last
    if result then
        local key = view.performanceVersion or result.kind .. ":" .. result.round
        if scene.seatResult ~= key then
            clearSeatActions(scene)
            scene.seatResult = key
            for _, entry in ipairs(result.entries) do
                local stock = famSeats[entry.id]
                local seat = stock or (scene.customSeats and scene.customSeats[entry.id])
                local member = scene.members[seat]
                if member and member.id == entry.id then
                    scene.seatActions[seat] = resultAction(view, member, entry)
                end
            end
        end
    elseif scene.playingResult then clearSeatActions(scene) end
    scene.playingResult = result and true or false
    if view.phase == "ended" and view.winner and not scene.winSeen then
        scene.winSeen = true
        local seat = famSeats[view.winner]
        local member = scene.members[seat]
        if member and member.fam and not member.eliminated then
            local action = scene.seatActions[seat] or { id = view.winner, seat = seat, fam = true, clips = {} }
            addTake(action, "win", "Win.B", member.ctx)
            scene.seatActions[seat] = action
        end
    end
    local playing = false
    for _, seat in ipairs(seatOrder) do
        local action = scene.seatActions[seat]
        if action and not updateSeatClip(scene, action, now) then
            local fallback = (action.clip == "drunk" or action.clip == "overkill") and not action.observed and action.fam
            endSeatClip(scene, action)
            original.setPortraits(scene, scene.activePortraits or {})
            local take = fallback and { key = "puke", code = "P02" } or table.remove(action.clips, 1)
            if take then
                local ok, reason = pcall(playSeatClip, scene, action, take, now)
                if not ok then
                    endSeatClip(scene, action)
                    scene.log("Seat " .. seat .. " animation unavailable: " .. tostring(reason))
                end
            else scene.seatActions[seat] = nil end
        end
        if scene.seatActions[seat] and not action.ambient then playing = true end
    end
    return playing
end

local function cameraFocalLength(camera)
    local currentFov = camera:GetFOVAngle()
    local fov = tonumber(currentFov) or tonumber(camera.DefaultFOV) or 70
    return 960 / math.tan(math.rad(math.max(35, math.min(110, fov))) / 2)
end

local function glassRow(scene)
    local center = { X = 0, Y = 0, Z = 0 }
    local count = 0
    for _, actor in ipairs(FindAllOf("BP_Glass_C") or {}) do
        if belongsToWorld(actor, scene.world, scene.valid) and scene.valid(actor.PaperFlipbook_Glass) then
            local position = actor.PaperFlipbook_Glass:K2_GetComponentLocation()
            center.X, center.Y, center.Z = center.X + position.X, center.Y + position.Y, center.Z + position.Z
            count = count + 1
        end
    end
    if count > 0 then return { X = center.X / count, Y = center.Y / count, Z = center.Z / count } end
    -- The scene can be ready before the solo glass actors spawn.
    local camera = scene.camera
    local view, location = camera:GetCameraRotation(), camera:GetCameraLocation()
    local yaw, pitch = math.rad(view.Yaw or 0), math.rad(view.Pitch or 0)
    local depth, focal = 210, cameraFocalLength(camera)
    local height = (540 - 750) * depth / focal
    local along = depth * math.cos(pitch) - height * math.sin(pitch)
    return { X = location.X + along * math.cos(yaw), Y = location.Y + along * math.sin(yaw),
        Z = location.Z + depth * math.sin(pitch) + height * math.cos(pitch) }
end

local function stockTable(scene)
    local mat, bar = scene.mat, scene.barTable
    if mat and scene.valid(mat.actor) and scene.valid(bar) then return mat, bar end
    if mat and not scene.valid(mat.actor) then mat = nil end
    if not scene.valid(bar) then bar = nil end
    local now = os.clock()
    if now < (scene.nextStockTableProbe or 0) then return mat, bar end
    scene.nextStockTableProbe = now + 0.5
    for _, actor in ipairs(FindAllOf("StaticMeshActor") or {}) do
        if belongsToWorld(actor, scene.world, scene.valid) then
            local component = actor.StaticMeshComponent
            local mesh = scene.valid(component) and component.StaticMesh
            if scene.valid(mesh) then
                local name = mesh:GetFullName()
                if not mat and name:find(tableMatPath, 1, true) then
                    local center, extent = {}, {}
                    actor:GetActorBounds(false, center, extent, false)
                    local origin = center.Z and center or component:K2_GetComponentLocation()
                    local yaw = scene.camera:GetCameraRotation().Yaw or 0
                    local aim = math.rad(yaw)
                    local lx, ly = -math.sin(aim), math.cos(aim)
                    mat = { actor = actor, X = origin.X, Y = origin.Y, Z = origin.Z + (extent.Z or 0),
                        yaw = yaw, lateralX = lx, lateralY = ly,
                        halfWidth = extent.X and extent.Y and math.abs(lx) * extent.X + math.abs(ly) * extent.Y,
                        halfDepth = extent.X and extent.Y and math.abs(ly) * extent.X + math.abs(lx) * extent.Y }
                    scene.log("Original table mat located for cup placement")
                elseif not bar and name:find(barTablePath, 1, true) then
                    bar = actor
                end
            end
            if mat and bar then break end
        end
    end
    scene.mat, scene.barTable = mat, bar
    return mat, bar
end

local function closeTable(scene)
    local current = scene.squareTable
    if not current then return end
    worldTable.restore(current, scene.valid)
    if scene.valid(current.actor) then pcall(function() current.actor:K2_DestroyActor() end) end
    for _, entry in ipairs(current.stock) do
        if scene.valid(entry.actor) then
            pcall(function() entry.actor:SetActorHiddenInGame(entry.hidden) end)
        end
    end
    scene.squareTable = nil
end

local function updateTable(scene, count)
    if count < 3 then
        closeTable(scene)
        return
    end
    if scene.squareTable then
        if scene.valid(scene.squareTable.actor) then return end
        closeTable(scene)
    end
    local now = os.clock()
    if now < (scene.nextSquareTableProbe or 0) then return end
    scene.nextSquareTableProbe = now + 0.5
    local ok, reason = pcall(function()
        local mat, bar = stockTable(scene)
        if not mat or not bar then return end
        local replacement = worldTable.open(scene, mat, bar)
        replacement.stock = {
            { actor = mat.actor, hidden = mat.actor.bHidden == true },
            { actor = bar, hidden = bar.bHidden == true }
        }
        scene.squareTable = replacement
        for _, entry in ipairs(replacement.stock) do entry.actor:SetActorHiddenInGame(true) end
        local arranged, reason = pcall(worldTable.arrange, scene, replacement, mat, belongsToWorld)
        if not arranged then scene.log("Original tabletop decoration placement incomplete: " .. tostring(reason)) end
        scene.log(("Multiplayer %d-seat square table mounted at %.2f %.2f %.2f"):
            format(count, replacement.row.X, replacement.row.Y, replacement.row.Z))
    end)
    if not ok then
        closeTable(scene)
        if scene.squareTableError ~= reason then
            scene.log("Square table unavailable, using the active table: " .. tostring(reason))
        end
        scene.squareTableError = reason
    end
end

function original.mountPortraits(scene, faces)
    if next(faces) == nil then return worldPortraits.sync(scene, faces) end
    local ok, mat = pcall(stockTable, scene)
    return worldPortraits.sync(scene, ok and mat and faces or {}, ok and mat or nil, readAsset)
end

-- BP_Glass gives LabelWidget a 480 × 240 draw size, scale .105 and relative Z 12.
-- The default glass flipbook origin is at relative Z -10.
local stockCup = { height = 16, labelLift = 30, labelHalfHeight = 240 * .105 / 2 }

local function originalGlassLayout(scene)
    if scene.cupLayout then return scene.cupLayout end
    local now = os.clock()
    if now < (scene.nextGlassSizeProbe or 0) then return stockCup end
    scene.nextGlassSizeProbe = now + 1
    local statics = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if scene.valid(statics) and statics.GetComponentBounds then
        for _, actor in ipairs(FindAllOf("BP_Glass_C") or {}) do
            if belongsToWorld(actor, scene.world, scene.valid) and scene.valid(actor.PaperFlipbook_Glass) then
                local origin, extent = {}, {}
                local ok = pcall(function()
                    statics:GetComponentBounds(actor.PaperFlipbook_Glass, origin, extent, {})
                end)
                if ok and origin.Z and extent.Z and extent.Z > 3 and extent.Z < 30 then
                    local layout = { height = extent.Z * 2, labelLift = 22 + extent.Z,
                        labelHalfHeight = stockCup.labelHalfHeight }
                    local label = actor.LabelWidget
                    if scene.valid(label) then
                        local measured, lift, halfHeight = pcall(function()
                            local center, scale, size = label:K2_GetComponentLocation(), label:K2_GetComponentScale(),
                                label:GetDrawSize()
                            return center.Z - (origin.Z - extent.Z), math.abs(scale.Z) * size.Y / 2
                        end)
                        if measured and lift > 0 and lift < 80 and halfHeight > 0 then
                            layout.labelLift, layout.labelHalfHeight = lift, halfHeight
                        end
                    end
                    scene.cupLayout = layout
                    return layout
                end
            end
        end
    end
    return stockCup
end

local function project(camera, position)
    local location, rotation = camera:GetCameraLocation(), camera:GetCameraRotation()
    local yaw, pitch = math.rad(rotation.Yaw or 0), math.rad(rotation.Pitch or 0)
    local cx, sx, cy, sy = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    local dx, dy, dz = position.X - location.X, position.Y - location.Y, position.Z - location.Z
    local along = dx * cx + dy * sx
    local forward = along * cy + dz * sy
    if forward < 1 then return nil end
    local focal = cameraFocalLength(camera)
    return { x = 960 + (dy * cx - dx * sx) * focal / forward, y = 540 - (dz * cy - along * sy) * focal / forward }
end

local function tableProjector(scene)
    local camera = scene.camera
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    if scene.valid(scene.controller) and scene.valid(statics) and scene.valid(layout) and
        statics.ProjectWorldToScreen and layout.GetViewportSize then
        local size = layout:GetViewportSize(scene.controller)
        local scale = math.min(size.X / 1920, size.Y / 1080)
        if scale > 0 then
            local offsetX, offsetY = (size.X - 1920 * scale) / 2, (size.Y - 1080 * scale) / 2
            return function(position)
                local screen = {}
                if statics:ProjectWorldToScreen(scene.controller, position, screen, false) and screen.X and screen.Y then
                    return { x = (screen.X - offsetX) / scale, y = (screen.Y - offsetY) / scale }
                end
                return project(camera, position)
            end
        end
    end
    return function(position) return project(camera, position) end
end

-- Selection moves only the displayed plane. The immutable crown remains the
-- hit-test anchor even during a bounce or a change of idle clip.
local function portraitSurface(scene, seat)
    local active = scene.seatActions[seat] or scene.sideIdle[seat]
    if active and (active.visible or active.movieVisible) then
        if active.mediaPlane then return active.mediaHead, active.mediaPlane end
        if active.movie then return active.movie.head, active.movie.actor, active.movie.scale end
    end
    local plane = scene.portraitPlanes and scene.portraitPlanes[seat]
    if plane and not plane.hidden then return plane.head, plane.actor end
    local movie = scene.seatMovies[seat]
    return movie and movie.head
end

function original.focusPortrait(scene, seat, amount)
    local _, actor, scale = portraitSurface(scene, seat)
    scene.focusPlanes = scene.focusPlanes or {}
    local prior = scene.focusPlanes[seat]
    if prior and (prior.actor ~= actor or amount == 0) then
        if scene.valid(prior.actor) then
            prior.actor:SetActorScale3D(prior.scale)
            prior.actor:K2_SetActorLocation(prior.base, false, {}, true)
        end
        scene.focusPlanes[seat], prior = nil, nil
    end
    if amount == 0 or not scene.valid(actor) then return end
    if not prior then
        prior = { actor = actor, scale = scale or { X = 1, Y = 1, Z = 1 },
            base = vectorCopy(actor:K2_GetActorLocation()) }
        scene.focusPlanes[seat] = prior
    end
    if prior.amount == amount then return end
    prior.amount = amount
    scale = prior.scale
    local k = 1 + amount * 0.065
    actor:SetActorScale3D({ X = scale.X * k, Y = scale.Y * k, Z = scale.Z * k })
    local point = vectorCopy(prior.base)
    point.Z = point.Z + 2.5 * amount
    actor:K2_SetActorLocation(point, false, {}, true)
end

local function portraitHeads(scene, picking)
    local projectPoint = tableProjector(scene)
    local heads = {}
    local pivot
    local function add(seat, pose)
        local head = portraitSurface(scene, seat)
        if not head then
            -- The original Paper2D layer can appear before the first movie.
            local front = scene.fam.PaperFlipbook_Front
            if not scene.valid(front) then return end
            pivot = pivot or vectorCopy(front:K2_GetComponentLocation())
            head = { X = pivot.X + (pose and pose.X or 0), Y = pivot.Y + (pose and pose.Y or 0),
                Z = pivot.Z + (pose and pose.Z or 0) + 69 }
        end
        local point = projectPoint(vectorCopy(head))
        heads[seat] = point
        if picking and point then
            local height = head.height or (pose and 112 or 118)
            local foot = projectPoint({ X = head.X, Y = head.Y, Z = head.Z - height })
            if foot and foot.y > point.y then
                point.height = foot.y - point.y
                point.width = point.height * (head.width and head.width / height or 0.76)
            end
        end
    end
    add("far")
    for seat, pose in pairs(scene.sidePoses) do add(seat, pose) end
    return heads
end

function original.portraitHeads(scene, picking)
    if not scene.valid(scene.fam) or not scene.valid(scene.camera) then return {} end
    local ok, heads = pcall(portraitHeads, scene, picking)
    if ok then return heads end
    if scene.headError ~= heads then scene.log("Portrait projection unavailable: " .. tostring(heads)) end
    scene.headError = heads
    return {}
end

function original.pointer(controller, valid)
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    if not valid(layout) then return nil end
    local size = layout:GetViewportSize(controller)
    local scale = math.min(size.X / 1920, size.Y / 1080)
    if scale <= 0 then return nil end
    local mouse = layout:GetMousePositionOnViewport(controller)
    local dpi = layout:GetViewportScale(controller)
    return { x = (mouse.X * dpi - (size.X - 1920 * scale) / 2) / scale,
        y = (mouse.Y * dpi - (size.Y - 1080 * scale) / 2) / scale }
end

function original.drawMeter(scene, view, reading, hovered, showing, now)
    local active = showing and (view.phase == "act" or view.phase == "result" or view.phase == "ended")
    local meter = scene.drunkBoard
    if not active then
        if meter then worldMeter.hide(meter) end
        return
    end
    if not meter or meter.count ~= #view.players or not scene.valid(meter.actor) then
        if scene.nextBoardTry and now < scene.nextBoardTry then return end
        scene.nextBoardTry = now + 1
        local stock = inWorld("BP_Board_C", scene.world, scene.valid)
        if not stock then return end
        local ok, result = pcall(worldMeter.create, scene, stock, #view.players, readAsset)
        if not ok then
            if scene.boardError ~= result then scene.log("Shared board unavailable: " .. tostring(result)) end
            scene.boardError = result
            return
        end
        if not result then return end
        if meter and scene.valid(meter.actor) then meter.actor:K2_DestroyActor() end
        result.source = stock
        meter, scene.drunkBoard = result, result
    end
    local seats = meterState.seats(view)
    local flip = view.offer and #view.offer > 0 and (not reading.queue or reading.finished)
    local frame = worldMeter.frame(meter, scene.camera, tableProjector(scene), scene.valid, seats, reading,
        hovered, flip, meterState.kick(reading, now), now)
    if frame then
        local flipping = (hovered and flip) == true
        if flipping ~= meter.soundFace then
            if flipping or meter.amount > 0 then pcall(playBoardSound, scene, "RotateBoard") end
            meter.soundFace = flipping
        end
        if reading.cueSerial and meter.soundStep ~= reading.cueSerial then
            meter.soundStep = reading.cueSerial
            local file = reading.lastDelta > 0 and "SC_MainGame_Board_Count_Up" or "SC_MainGame_Board_Count_Down"
            local ok = pcall(playBoardSound, scene, "SoundCue/" .. file, reading.soundIndex)
            if ok and meter.countCue ~= file then
                meter.countCue = file
                scene.log("Shared board count uses " .. file)
            end
        end
    end
    return frame
end

local function tableGlasses(scene, view, allCups)
    local mat = scene.squareTable and scene.squareTable.row or stockTable(scene)
    if not mat then scene.glassRow = scene.glassRow or glassRow(scene) end
    local row = mat or scene.glassRow
    local projectPoint = tableProjector(scene)
    local anchor = projectPoint(row)
    if not anchor then return nil end
    local matEdge
    if mat and mat.halfDepth then
        matEdge = projectPoint({ X = row.X - row.lateralY * mat.halfDepth,
            Y = row.Y + row.lateralX * mat.halfDepth, Z = row.Z })
    end
    if view.phase ~= "act" and not allCups then return nil, anchor, matEdge end
    if not row.lateralX then
        local yaw = math.rad(scene.camera:GetCameraRotation().Yaw or 0)
        row.lateralX, row.lateralY = -math.sin(yaw), math.cos(yaw)
    end
    local spacing = math.min(31, 164 / math.max(2, #view.cups - 1))
    if mat and mat.halfWidth and mat.halfWidth > 20 then
        spacing = math.min(spacing, (mat.halfWidth - 12) * 2 / math.max(2, #view.cups - 1))
    end
    local layout = originalGlassLayout(scene)
    local oneSlot = projectPoint({ X = row.X + row.lateralX * spacing, Y = row.Y + row.lateralY * spacing, Z = row.Z })
    local points = {}
    for index, cup in ipairs(view.cups) do
        if allCups or (not cup.broken and not cup.selectedBy) then
            local lateral = ((cup.slot or index) - (#view.cups + 1) / 2) * spacing
            local position = { X = row.X + row.lateralX * lateral, Y = row.Y + row.lateralY * lateral, Z = row.Z }
            local point = projectPoint(position)
            local top = projectPoint({ X = position.X, Y = position.Y, Z = position.Z + layout.height })
            if point and top and point.x >= 40 and point.x <= 1880 and point.y >= 135 and point.y <= 1050 then
                local size = math.max(50, math.min(#view.cups > 3 and 106 or 138, point.y - top.y))
                local lifted = projectPoint({ X = position.X, Y = position.Y, Z = position.Z + 20 })
                point.lift = lifted and point.y - lifted.y or size * 1.25
                point.spacing = oneSlot and oneSlot.x - anchor.x or 112
                point.footY = mat and point.y or point.y + size / 2
                point.base = position
                point.y, point.height = point.footY - size / 2, size
                local labelZ = position.Z + layout.labelLift
                local labelTop = projectPoint({ X = position.X, Y = position.Y, Z = labelZ + layout.labelHalfHeight })
                local labelBottom = projectPoint({ X = position.X, Y = position.Y, Z = labelZ - layout.labelHalfHeight })
                if labelTop and labelBottom and labelBottom.y > labelTop.y then
                    point.question = { x = (labelTop.x + labelBottom.x) / 2,
                        y = (labelTop.y + labelBottom.y) / 2, height = labelBottom.y - labelTop.y }
                end
                points[cup.id] = point
            end
        end
    end
    return points, anchor, matEdge
end

function original.tableGlasses(scene, view, allCups)
    local ok, points, anchor, matEdge = pcall(tableGlasses, scene, view, allCups)
    if not ok then
        if scene.glassError ~= points then scene.log("Original table cup positions pending: " .. tostring(points)) end
        scene.glassError = points
        return nil
    end
    if points and not scene.glassLogged then
        scene.glassLogged = true
        scene.log("Original table cup positions projected to the multiplayer overlay")
    end
    return points, anchor, matEdge
end

local function clearRing(scene, id)
    local ring = scene.glassRings[id]
    scene.glassRings[id] = nil
    if scene.valid(ring.actor) then pcall(function() ring.actor:K2_DestroyActor() end) end
end

local function addRing(scene, id, base)
    local system = readAsset("/Game/Bacchus/Art/Effect/Glass/NS_Glass", scene.valid)
    local at = { X = base.X, Y = base.Y, Z = base.Z + 0.2 }
    local actor = scene.world:SpawnActor(StaticFindObject("/Script/Niagara.NiagaraActor"),
        at, {Pitch=0,Yaw=0,Roll=0})
    if not scene.valid(actor) then error("Glass ring actor unavailable") end
    scene.glassRings[id] = { actor=actor, base=base }
    local fx = actor.NiagaraComponent
    fx:SetAsset(system, true)
    fx:Activate(true)
end

-- Only the viewer's current, revealed cups own an effect. The animation queue
-- can contain other players' actions and must not be used for visibility.
function original.syncGlassRings(scene, view, screen)
    local points = view and view.phase == "act" and not screen.shuffle and not screen.meterCloseup
        and not screen.statusView and not screen.movie and screen.nativeCupPoints
    local rings = scene.glassRings
    if points and not scene.ringError then
        for index, cup in ipairs(view.cups) do
            local id, button = cup.id, screen.cups[index]
            local base = points[id] and points[id].base
            -- Wait for renderCups to reveal the drink after the card animation.
            if base and cup.visible and not cup.broken and not cup.selectedBy and button
                and button.cupId == id and button.drinkName and button.display:IsVisible() then
                if not rings then rings = {}; scene.glassRings = rings end
                local old = rings[id] and rings[id].base
                if old and (old.X ~= base.X or old.Y ~= base.Y or old.Z ~= base.Z) then
                    clearRing(scene, id)
                end
                if not rings[id] then
                    local ok, reason = pcall(addRing, scene, id, base)
                    if not ok then
                        scene.ringError = reason
                        scene.log("Glass ring unavailable: " .. tostring(reason))
                        break
                    end
                end
                rings[id].keep = true
            end
        end
    end
    if not rings then return end
    for id, ring in pairs(rings) do
        if ring.keep then ring.keep = nil else clearRing(scene, id) end
    end
end

function original.close(scene)
    if not scene then return end
    original.syncGlassRings(scene)
    original.setDrunkDialogue(scene)
    original.drinkPulsePlaying(scene, math.huge)
    drunkLevel(scene, 0)
    if scene.drunkPlayback then
        if scene.drunkPlayback.fading and scene.valid(scene.camera) then
            pcall(function() scene.camera:StopCameraFade() end)
        end
        scene.drunkPlayback = nil
    end
    worldPortraits.sync(scene, {})
    closeTable(scene)
    clearSeatActions(scene)
    for seat in pairs(scene.sideIdle) do pcall(stopSideIdle, scene, seat) end
    if scene.pre and scene.post then pcall(UnregisterHook, cameraFunction, scene.pre, scene.post) end
    if scene.savedOffset and scene.valid(scene.camera) then pcall(writeOffset, scene.camera, scene.savedOffset) end
    if scene.famPortrait and scene.valid(scene.fam) then
        pcall(function() scene.fam:SetActorHiddenInGame(scene.famPortrait.hidden) end)
    end
    for _, actor in pairs(scene.hiddenActors) do
        if scene.valid(actor) then pcall(function() actor:SetActorHiddenInGame(false) end) end
    end
    for _, prompt in pairs(scene.prompts) do
        if scene.valid(prompt.widget) then pcall(function() prompt.widget:SetVisibility(prompt.visibility) end) end
    end
    for _, layer in ipairs(scene.layers) do
        if scene.valid(layer.widget) then pcall(function() layer.widget:SetVisibility(layer.visibility) end) end
    end
    for _, actor in ipairs(scene.actors) do
        if scene.valid(actor) then pcall(function() actor:K2_DestroyActor() end) end
    end
end

-- Use an inert copy of the guide, just as for the main overlay, but leave
-- ownership and rendering to a world-space WidgetComponent on the board.
local function newBoardFace(controller, valid, construct)
    local surface = createWidget(controller, loadObject(guideClass, valid), valid)
    if not valid(surface) then error("Board widget unavailable") end
    local tree = surface.WidgetTree
    if not valid(tree) then tree = surface.TextBlock_Guide:GetOuter() end
    local canvas = construct("/Script/UMG.CanvasPanel", tree)
    local root = tree.RootWidget
    if valid(root) and root:IsA("/Script/UMG.Overlay") then
        for i = 0, root:GetChildrenCount() - 1 do root:GetChildAt(i):SetVisibility(1) end
        local slot = root:AddChildToOverlay(canvas)
        slot:SetHorizontalAlignment(0)
        slot:SetVerticalAlignment(0)
    else
        tree.RootWidget = canvas
        root = canvas
    end
    surface:StopAllAnimations()
    surface:SetRenderOpacity(1)
    surface:SetVisibility(3)
    root:SetRenderOpacity(1)
    root:SetVisibility(3)
    return surface, canvas
end

original.nameSurface = newBoardFace

function original.open(title, matchRoot, view, valid, log, duelHand, construct)
    local controller, world = original.playerWorld(title, valid)
    if not original.isBar(world, valid) then
        return nil, "Original bar is not the current game world: " ..
            (valid(world) and world:GetFullName() or "<world unavailable>")
    end
    local fam = inWorld("BP_BT0000_C", world, valid)
    local camera = inWorld("BP_GameplayCameraPlayerCameraManager_C", world, valid)
    if not fam or not camera then return nil, "Original bar actor or camera not available" end
    local scene = { world = world, valid = valid, actors = {}, layers = {}, prompts = {}, hiddenActors = {},
        log = log, matchConfirm = valid(duelHand) and duelHand:GetAddress() or nil,
        controller = controller, camera = camera, fam = fam,
        party = view.settings.mode ~= "duel",
        newBoardFace = construct and function() return newBoardFace(controller, valid, construct) end,
        wideTable = view.settings.mode ~= "duel" and #view.players > 2, tableCount = #view.players,
        sidePoses = {}, heard = {}, seatActions = {}, seatMovies = {}, sideIdle = {} }
    local ok, reason = pcall(function()
        scene.cameraModes = cameraModes(valid)
        scene.cameraMode = scene.cameraModes and scene.cameraModes.Far
        if not scene.cameraMode or not valid(StaticFindObject(cameraFunction)) then error("Original far camera mode unavailable") end
        if #view.players > 2 then
            local front, back = fam.PaperFlipbook_Front, fam.PaperFlipbook_Back
            scene.flipbookClass = StaticFindObject("/Script/Paper2D.PaperFlipbookActor")
            if not valid(scene.flipbookClass) or not valid(front) or not valid(back) then
                error("Original character layers are unavailable")
            end
            scene.sideLayers = {}
            local cameraYaw = camera:GetCameraRotation().Yaw
            local pivot = vectorCopy(front:K2_GetComponentLocation())
            local sides = #view.players == 4 and { "left", "right" } or { "right" }
            for _, seat in ipairs(sides) do
                local pose = seatLayout.worldPose(seat, cameraYaw, pivot)
                scene.sidePoses[seat] = pose
                scene.sideLayers[seat] = {
                    attachLayer(scene, back, nil, pose), attachLayer(scene, front, nil, pose)
                }
            end
        end
        scene.pre, scene.post = RegisterHook(cameraFunction, function() end, function(context)
            local subsystem = context:get()
            local current = valid(subsystem) and subsystem:GetWorld()
            if valid(current) and valid(world) and current:GetAddress() == world:GetAddress() then
                if not scene.applied then
                    scene.applied = true
                    log("Original camera director requested Far")
                end
                return scene.cameraMode
            end
        end)
        removeTitleLayers(scene, matchRoot)
        suppressSoloPrompts(scene)
    end)
    if not ok then original.close(scene); return nil, tostring(reason) end
    return scene
end

function original.tick(scene, tick, view)
    if tick % 12 ~= 0 then return end
    if scene.wideTable and scene.applied then
        updateTable(scene, view and #view.players or scene.tableCount)
    end
    suppressSoloPrompts(scene)
    if scene.valid(scene.fam) then syncSideIdle(scene) end
    if scene.activePortraits then original.setPortraits(scene, scene.activePortraits) end
    if scene.wideTable and not scene.meterCloseup and scene.applied and scene.valid(scene.camera) and scene.valid(scene.fam) then
        if not scene.cameraReadyAt then
            scene.cameraReadyAt = tick + 24 -- Wait for the original camera blend into Far.
        elseif tick >= scene.cameraReadyAt and not scene.savedOffset then
            widenPartyCamera(scene)
        elseif scene.savedOffset and not scene.measuredDistance then
            scene.measuredDistance = true
            scene.log(("Party camera distance from Fam: %.1f → %.1f"):
                format(scene.baseDistance, cameraDistance(scene.camera, scene.fam.PaperFlipbook_Front)))
        end
    end
end

original.barActor = inWorld
original.barAsset = loadObject
original.walkerAsset = readAsset
original.project = project
original.projector = tableProjector
return original
