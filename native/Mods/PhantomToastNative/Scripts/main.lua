local root = os.getenv("PHANTOM_NATIVE_PROFILE")
if not root or root == "" then return end
local savePath = os.getenv("PHANTOM_NATIVE_SAVE_PATH")
if not savePath or savePath == "" then return end

local logPath = os.getenv("PHANTOM_NATIVE_MOD_LOG")
local netPath = os.getenv("PHANTOM_NATIVE_NET_DLL")
local release = os.getenv("PHANTOM_NATIVE_RELEASE")
local rulesPath = netPath and netPath:gsub("[^\\/]+$", "match-rules.js")
local testRole = os.getenv("PHANTOM_NATIVE_TEST_ROLE")
local testMode = os.getenv("PHANTOM_NATIVE_TEST_MODE")
local testStartSeats = tonumber(os.getenv("PHANTOM_NATIVE_TEST_START_SEATS"))
local rooms = require("rooms")
local matchUI = require("match_ui")
local originalScene = require("original_scene")
local meterState = require("meter_state")
local portraits = require("portraits")
local portraitCache = {}
local portraitChoice = portraits.readChoice(root)
local nativeInput
local joinFailed = "加入房间失败"
local function log(message)
    print("[PhantomToastNative] " .. message .. "\n")
    if not logPath then return end
    local file = io.open(logPath, "a")
    if file then
        file:write(os.date("!%Y-%m-%dT%H:%M:%SZ"), " ", message, "\n")
        file:close()
    end
end

local function valid(value)
    if value == nil then return false end
    local ok, result = pcall(function() return value:IsValid() end)
    return ok and result == true
end

local function class(path)
    local object = StaticFindObject(path)
    if not valid(object) then error("Widget class not loaded: " .. path) end
    return object
end

local function construct(path, outer)
    local object = StaticConstructObject(class(path), outer, 0, 0, 0, nil, false, false, nil)
    if not valid(object) then error("Widget construction failed: " .. path) end
    return object
end

local function findCanvas(widget)
    local panel = widget:GetParent()
    while valid(panel) do
        local kind = panel:GetClass()
        while valid(kind) do
            local name = kind:GetFullName()
            if name:find("/Script/UMG.CanvasPanel", 1, true) then return panel, widget.Slot end
            kind = kind:GetSuperStruct()
        end
        widget = panel
        panel = widget:GetParent()
    end
end

local function boundsBelow(widget, original)
    local desired = widget:GetDesiredSize()
    if valid(original) then
        local anchors = original:GetAnchors()
        local offset = original:GetPosition()
        local alignment = original:GetAlignment()
        local size = original:GetSize()
        if original:GetAutoSize() then size = desired end
        if anchors.Minimum.X == anchors.Maximum.X and anchors.Minimum.Y == anchors.Maximum.Y and
            size.X >= 100 and size.X <= 420 and size.Y >= 22 and size.Y <= 105 then
            return { anchorX = anchors.Minimum.X, anchorY = anchors.Minimum.Y,
                x = offset.X - size.X * alignment.X, y = offset.Y + size.Y * (1 - alignment.Y) + 8.0,
                width = size.X, height = size.Y }
        end
    end
    -- WB_Title's 16:9 canvas, below the Delete Save button at the top right.
    return { anchorX = 0.761, anchorY = 0.219, x = 0.0, y = 0.0, width = 300.0, height = 58.0 }
end

local buttonClicks = setmetatable({}, { __mode = "v" })
local clickHookReady
local function bindClick(control)
    local receiver = "ForceLayoutPrepass"
    if clickHookReady == nil then
        -- UE4SS binds Unreal functions to delegates. This hook forwards the native click to our control.
        local ok = pcall(RegisterHook, "/Script/UMG.Widget:" .. receiver, function(context)
            local called = context:get()
            local target = valid(called) and buttonClicks[called:GetAddress()]
            if target then target.fired = true end
        end)
        clickHookReady = ok
        if not ok then log("UMG button event hook unavailable; using press tracking") end
    end
    if clickHookReady then
        local ok = pcall(function()
            control.button.OnClicked:Add(control.button, FName(receiver))
        end)
        if ok then
            buttonClicks[control.button:GetAddress()] = control
        end
    end
end

local function makeButton(owner, template, text, style, titleMode)
    -- Use the original art on a plain input control. Solo navigation callbacks can act on stale menus after level travel.
    local button = construct("/Script/UMG.Button", owner)
    local label = construct("/Script/UMG.TextBlock", owner)
    if style then button:SetStyle(style)
    else button:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 }) end
    if template and valid(template.NavText) then label:SetFont(template.NavText.Font) end
    label:SetText(FText(text))
    label:SetJustification(1)
    button:SetContent(label)
    label.Slot:SetHorizontalAlignment(0)
    label.Slot:SetVerticalAlignment(2)
    if titleMode then
        local font = label.Font
        font.OutlineSettings.OutlineSize = 2
        font.OutlineSettings.OutlineColor = { R = 0.04, G = 0.015, B = 0.02, A = 1 }
        label:SetFont(font)
        label:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 0.94, B = 0.91, A = 1 } })
    end
    local control = { widget = button, button = button, label = label, resize = function() end }
    bindClick(control)
    return control
end

local function place(menu, bounds)
    for _, option in ipairs(menu.options) do
        option.size:SetWidthOverride(bounds.width)
        option.size:SetHeightOverride(bounds.height)
        option.slot:SetPadding({ Left = 0.0, Top = 0.0, Right = 0.0, Bottom = 8.0 })
    end
    menu.position:SetAnchors({ Minimum = { X = bounds.anchorX, Y = bounds.anchorY },
        Maximum = { X = bounds.anchorX, Y = bounds.anchorY } })
    menu.position:SetPosition({ X = bounds.x, Y = bounds.y })
    menu.detail.AutoWrapText = true
    menu.detail.WrapTextAt = bounds.width
    menu.previewSize:SetWidthOverride(bounds.width)
    menu.previewSize:SetHeightOverride(218)
end

local function openCodeDialog(menu)
    local dialog = originalScene.mount(menu.controller, construct, valid, 150)
    local function widget(class, x, y, width, height, order)
        local item = construct("/Script/UMG." .. class, dialog.owner)
        local slot = dialog.canvas:AddChildToCanvas(item)
        slot:SetPosition({ X = x, Y = y })
        slot:SetSize({ X = width, Y = height })
        slot:SetZOrder(order or 0)
        return item
    end
    local dim = widget("Border", 0, 0, 1920, 1080)
    dim:SetBrushColor({ R = 0.008, G = 0.002, B = 0.006, A = 0.8 })
    local panel = widget("Border", 510, 338, 900, 398)
    panel:SetBrushColor({ R = 0.066, G = 0.021, B = 0.041, A = 0.99 })
    local background = matchUI.detailBackground(valid)
    if background then
        local art = widget("Image", 510, 338, 900, 398, 1)
        art:SetBrushFromTexture(background, false)
        art:SetVisibility(3)
    end
    local function label(text, x, y, width, height, size)
        local item = widget("TextBlock", x, y, width, height, 3)
        local font = menu.template.NavText.Font
        font.Size = size
        item:SetFont(font)
        item:SetText(FText(text))
        item:SetJustification(1)
        item:SetVisibility(3)
        return item
    end
    local title = label("加入 Steam 房间", 582, 377, 756, 45, 30)
    title:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 } })
    local border = widget("Border", 570, 463, 780, 78, 3)
    border:SetBrushColor({ R = 0.026, G = 0.009, B = 0.018, A = 1 })
    border:SetPadding({ Left = 22, Top = 0, Right = 22, Bottom = 0 })
    local input = construct("/Script/UMG.EditableText", dialog.owner)
    local font = menu.template.NavText.Font
    font.Size = 26
    input:SetFont(font)
    input:SetHintText(FText("粘贴 Steam 房间码"))
    input.AllowContextMenu = true
    input.ClearKeyboardFocusOnCommit = false
    border:SetContent(input)
    input.Slot:SetVerticalAlignment(2)
    dialog.message = label("输入或粘贴房主发来的房间码", 565, 567, 790, 43, 24)
    local function option(text, x)
        local button = makeButton(dialog.owner, menu.template, text, menu.template.NavButton.WidgetStyle, true)
        local slot = dialog.canvas:AddChildToCanvas(button.widget)
        slot:SetPosition({ X = x, Y = 640 })
        slot:SetSize({ X = 264, Y = 57 })
        slot:SetZOrder(3)
        return button
    end
    dialog.back, dialog.join = option("返回", 652), option("确认加入", 1004)
    dialog.input, dialog.focusTarget = input, input
    menu.codeDialog = dialog
    dialog.surface:ForceLayoutPrepass()
    originalScene.takeInput(dialog)
    input:SetUserFocus(menu.controller)
    if nativeInput and nativeInput.captureRoomCode then dialog.shortcuts = nativeInput.captureRoomCode(true) end
    log("Steam room code dialog focused")
end

local function closeCodeDialog(menu)
    local dialog = menu.codeDialog
    if not dialog then return end
    menu.codeDialog = nil
    if dialog.shortcuts then nativeInput.captureRoomCode(false) end
    if valid(dialog.surface) then dialog.surface:RemoveFromParent() end
    originalScene.releaseInput(dialog, valid)
    if valid(menu.controller) and valid(menu.entry.button) then
        dialog.library:SetInputMode_GameAndUIEx(menu.controller, menu.entry.button, 0, false, true)
    end
end

local function attach(title)
    local template = title.Button_DeleteSaveGame
    if not valid(template) or not valid(template.NavButton) or not valid(template.NavText) then
        return nil, "Waiting for original title button"
    end
    local canvas, original = findCanvas(template)
    if not valid(canvas) then return nil, "Waiting for original title canvas" end
    local bounds = boundsBelow(template, original)
    local owner = canvas:GetOuter()
    if not valid(owner) then return nil, "Waiting for original widget tree" end
    local controller = originalScene.playerWorld(title, valid)
    if not valid(controller) then return nil, "Waiting for title controller" end

    local panel = construct("/Script/UMG.VerticalBox", owner)
    local options = {}
    local function option(text)
        local item = makeButton(owner, template, text, template.NavButton.WidgetStyle, true)
        item.size = construct("/Script/UMG.SizeBox", owner)
        item.size:SetContent(item.widget)
        item.slot = panel:AddChildToVerticalBox(item.size)
        if not valid(item.slot) then error("Unable to add multiplayer controls to title panel") end
        item.slot:SetHorizontalAlignment(1)
        item.size:SetVisibility(#options == 0 and 0 or 1)
        options[#options + 1] = item
        return item
    end
    local entry = option("联机游戏")
    local host = option("创建房间")
    local party = option("酒客 · 普通模式")
    local fast = option("酒客 · 极速模式")
    local duel = option("梵·醺儿")
    duel.button:SetBackgroundColor({ R = 0.48, G = 0.48, B = 0.48, A = 1 })
    duel.label:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 0.68, G = 0.68, B = 0.68, A = 1 } })
    local join = option("加入房间")
    local copyCode = option("复制房间码")
    local invite = option("邀请好友")
    local outfit = option("选择角色")
    local leave = option("离开房间")
    local begin = option("开始对局")
    local detail = construct("/Script/UMG.TextBlock", owner)
    detail:SetFont(template.NavText.Font)
    detail:SetJustification(1)
    local detailSlot = panel:AddChildToVerticalBox(detail)
    if not valid(detailSlot) then error("Unable to add multiplayer details to original title") end
    detail:SetVisibility(1) -- Collapsed
    local previewSize = construct("/Script/UMG.SizeBox", owner)
    local previewFit = construct("/Script/UMG.ScaleBox", owner)
    local preview = construct("/Script/UMG.Image", owner)
    previewFit:SetStretch(2)
    previewFit:SetContent(preview)
    previewSize:SetContent(previewFit)
    panel:AddChildToVerticalBox(previewSize)
    previewSize:SetVisibility(1)
    local previous = option("上一张")
    local nextPortrait = option("下一张")
    local confirmPortrait = option("使用这张")
    local back = option("返回")
    local position = canvas:AddChildToCanvas(panel)
    if not valid(position) then error("Unable to position the multiplayer menu") end
    position:SetAutoSize(true)
    position:SetZOrder(30)
    local labels = {}
    if release and release ~= "" then
        local function titleLabel(text, size, anchor, x, y, color)
            local label = construct("/Script/UMG.TextBlock", owner)
            label:SetFont(template.NavText.Font)
            local font = label.Font
            font.Size = size
            font.OutlineSettings.OutlineSize = 2
            font.OutlineSettings.OutlineColor = { R = 0.04, G = 0.015, B = 0.02, A = 1 }
            label:SetFont(font)
            label:SetText(FText(text))
            label:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = color })
            label:SetVisibility(3)
            local slot = canvas:AddChildToCanvas(label)
            slot:SetAnchors({ Minimum = { X = anchor, Y = anchor }, Maximum = { X = anchor, Y = anchor } })
            slot:SetAlignment({ X = anchor, Y = anchor })
            slot:SetPosition({ X = x, Y = y })
            slot:SetAutoSize(true)
            slot:SetZOrder(30)
            labels[#labels + 1] = label
        end
        titleLabel(release, 25, 0, 28, 22, { R = 1, G = 0.94, B = 0.91, A = 1 })
        titleLabel("联机模式制作者 碳十一", 18, 1, -28, -20, { R = 0.83, G = 0.8, B = 0.79, A = 0.85 })
    end
    local menu = { title = title, canvas = canvas, owner = owner, template = template, controller = controller, panel = panel,
        position = position, entry = entry,
        host = host, party = party, fast = fast, duel = duel, join = join, copyCode = copyCode, invite = invite, outfit = outfit, leave = leave,
        begin = begin, options = options, labels = labels,
        preview = preview, previewSize = previewSize, previous = previous, nextPortrait = nextPortrait,
        confirmPortrait = confirmPortrait, back = back,
        detail = detail, open = false }
    place(menu, bounds)
    log(("Original WB_Title buttons attached below Delete Save (%.2f, %.2f, %.0f, %.0f)"):
        format(bounds.anchorX, bounds.anchorY, bounds.x, bounds.y))
    return menu
end

local function visibleTitle()
    local _, activeWorld = originalScene.playerWorld(nil, valid)
    for _, title in ipairs(FindAllOf("WB_Title_C") or {}) do
        if valid(title) and title:IsVisible() and (title:IsInViewport() or valid(title:GetParent())) then
            local owner = title:GetOwningPlayer()
            local titleWorld = valid(owner) and owner:GetWorld() or title:GetWorld()
            if not valid(activeWorld) or (valid(titleWorld) and titleWorld:GetAddress() == activeWorld:GetAddress()) then
                return title
            end
        end
    end
    return nil
end

local current
local lastFailure
local room
local roomFailure
local nativeSession
local tick = 0
local nextTestConnection = 0
local testConnected = false
local singleClicksReady = false
local singleClicksError
local function clicked(control)
    local pressed = control.button:IsPressed()
    local click = control.fired or (control.held and not pressed and control.button:IsHovered())
    control.fired = false
    control.held = pressed
    if not click then return false end
    local now = os.clock()
    if control.lastClick and now - control.lastClick < 0.24 then return false end
    control.lastClick = now
    return true
end

local function failedRoom(mode, reason)
    log("Native lobby " .. mode .. " failed: " .. tostring(reason))
    roomFailure = mode == "join" and joinFailed or reason
end

local function startRoom(mode, gameMode, code)
    local config, message = rooms.readConfig(root)
    if not config then failedRoom(mode, message); return end
    if testRole then config.transport = "lan" end
    if not room then
        room, message = rooms.create(netPath)
        if not room then failedRoom(mode, message); return end
    end
    roomFailure = nil
    local ok, reason = rooms.start(room, mode, config, gameMode, portraitChoice, code)
    if ok then log("Native lobby " .. mode .. " · " .. config.transport .. " · " .. (room.gameMode or ""))
    else failedRoom(mode, reason) end
    return ok
end

local function displayOptions()
    local picker = current.open and current.portraitIndex ~= nil
    local lobby = current.open and not current.choosingMode and not picker and not current.codeDialog
    local modes = current.open and current.choosingMode
    current.detail:SetVisibility(current.open and 0 or 1)
    local actions = rooms.lobbyActions(room)
    for _, key in ipairs({ "host", "join", "copyCode", "invite", "outfit", "leave", "begin" }) do
        local item = current[key]
        local visible = lobby and actions[key]
        item.size:SetVisibility(visible and 0 or 1)
        if not visible then item.held, item.fired = false, false end
    end
    for _, option in ipairs({ current.party, current.fast, current.duel }) do option.size:SetVisibility(modes and 0 or 1) end
    for _, option in ipairs({ current.previous, current.nextPortrait, current.confirmPortrait, current.back }) do
        option.size:SetVisibility(picker and 0 or 1)
    end
    current.previewSize:SetVisibility(picker and 4 or 1)
    current.begin.button:SetIsEnabled(lobby and actions.begin and rooms.playerCount(room) >= 2 or false)
end

local function updatePortraitPicker()
    local count = #current.portraitOptions
    local offset = clicked(current.previous) and -1 or (clicked(current.nextPortrait) and 1 or 0)
    local index = (current.portraitIndex - 1 + offset) % count + 1
    current.portraitIndex = index
    local option = current.portraitOptions[index]
    if current.previewId ~= option.id or tick % 40 == 0 then
        local image = portraits.load(portraitCache, root, option.id, current.title, valid)
        if image then current.preview:SetBrushFromTexture(image.texture, true) end
        current.preview:SetVisibility(image and 4 or 2)
        current.previewId, current.previewAvailable = option.id, image ~= nil
    end
    if clicked(current.confirmPortrait) and (option.id == "fam" or current.previewAvailable) then
        local ok, reason = true, nil
        if room and room.mode ~= "idle" then ok, reason = rooms.setPortrait(room, option.id) end
        if ok then
            portraitChoice = option.id
            local saved = portraits.writeChoice(root, option.id)
            roomFailure = not saved and "已选择立绘，偏好文件写入失败" or nil
            current.portraitIndex = nil
            return
        end
        roomFailure = reason
    end
    if clicked(current.back) then current.portraitIndex = nil; return end
    local detail = ("%s　%d / %d"):format(option.name, index, count)
    if not current.previewAvailable and option.id ~= "fam" then detail = detail .. "\nPNG 未能读取" end
    current.detail:SetText(FText(detail))
end

local function beginMatch()
    local ok, reason = rooms.beginMatch(room, rulesPath, room.config)
    roomFailure = not ok and reason or nil
    if ok then log("Native multiplayer match started") end
end

local titleButtons = {
    "Button_NewGame", "Button_Continue", "Button_Setting", "Button_Exit", "Button_DeleteSaveGame",
    "Button_Credits", "Button_Twitter", "Button_Discord", "Button_Issue", "Button_StreamGuide", "Button_Challenge"
}

local function showMatch(active)
    if active == current.inMatch then return end
    current.inMatch = active
    current.panel:SetVisibility(active and 2 or 0)
    for _, label in ipairs(current.labels) do label:SetVisibility(active and 2 or 3) end
    if active then
        current.savedButtons = {}
        for _, name in ipairs(titleButtons) do
            local control = current.title[name]
            if valid(control) then
                current.savedButtons[#current.savedButtons + 1] = { button = control, enabled = control:GetIsEnabled() }
                control:SetIsEnabled(false)
            end
        end
    else
        originalScene.close(current.original)
        current.original = nil
        local reveal = current.matchScreen.ruleReveal
        if reveal and reveal.movie then pcall(reveal.movie, true); reveal.movie = nil end
        originalScene.stopTrick(current.matchScreen.movie, valid)
        for _, entry in ipairs(current.savedButtons or {}) do
            if valid(entry.button) then entry.button:SetIsEnabled(entry.enabled) end
        end
        current.savedButtons = nil
        current.matchScreen.timer.layer:RemoveFromParent()
        current.matchScreen.movieVote.display:RemoveFromParent()
        current.matchScreen.root:RemoveFromParent()
        current.matchScreen = nil
        displayOptions()
    end
end

local function clearTitle()
    if not current then return end
    closeCodeDialog(current)
    if current.inMatch then showMatch(false) end
    if valid(current.panel) then current.panel:RemoveFromParent() end
    for _, label in ipairs(current.labels) do if valid(label) then label:RemoveFromParent() end end
    current = nil
end

local function projectedPositionsChanged(previous, current)
    if not previous or not current then return previous ~= current end
    for id, position in pairs(current) do
        local old = previous[id]
        if not old or math.abs(old.x - position.x) >= 2 or math.abs(old.y - position.y) >= 2 or
            math.abs((old.height or 0) - (position.height or 0)) >= 2 then return true end
        local a, b = old.question, position.question
        if a and b then
            if math.abs(a.x - b.x) >= 2 or math.abs(a.y - b.y) >= 2 or math.abs(a.height - b.height) >= 2 then return true end
        elseif a ~= b then return true end
    end
    for id in pairs(previous) do if not current[id] then return true end end
    return false
end

local function updateTrickMovie(screen, presentation, view)
    screen.tricks = screen.tricks or {}
    local cues = {}
    for _, cue in ipairs(view.trickQueue or {}) do
        cues[cue.sequence] = cue
        if cue.sequence > (screen.lastTrick or 0) then
            screen.lastTrick = cue.sequence
            screen.tricks[#screen.tricks + 1] = cue
        end
    end
    local now = os.clock()
    local function effectPoints()
        if not presentation.original then return nil end
        return originalScene.tableGlasses(presentation.original, view, true)
    end
    if screen.cupEffectCue then
        if matchUI.updateCupEffects(screen, now, effectPoints()) then return "effect" end
        log("Original cup effect finished: " .. screen.cupEffectCue.kind)
        screen.cupEffectCue, screen.redraw = nil, true
    end
    local function cupEffect(cue)
        if not cue or not cue.cups or #cue.cups == 0 or cue.round ~= view.round or cue.roundKind ~= view.kind then return end
        local ok, shown = pcall(matchUI.playCupEffect, screen, cue, effectPoints())
        if ok and shown then
            screen.cupEffectCue = cue
            originalScene.cupEffectSound(presentation.controller, cue.kind, valid)
            return true
        elseif not ok then log("Original cup effect unavailable: " .. tostring(shown)) end
    end
    if screen.pendingCupEffect then
        local cue = screen.pendingCupEffect
        screen.pendingCupEffect = nil
        if cupEffect(cue) then return "effect" end
    end
    if screen.cardUse then
        if matchUI.tickCardUse(screen.cardUse, now) then return "card" end
        screen.cardUse = nil
    end
    local currentCue = screen.movie and cues[screen.movie.sequence]
    local skipped = currentCue and currentCue.skipped
    if screen.movie and (skipped or originalScene.trickFinished(screen.movie, valid, now)) then
        local movie = screen.movie
        originalScene.stopTrick(movie, valid)
        log((skipped and "Original trick animation skipped by all: " or
            movie.played and "Original trick animation finished: " or "Original trick animation failed to open: ") .. movie.kind)
        screen.movie = nil
        screen.redraw = true
        matchUI.movieVote(screen)
        if movie.cue and movie.cue.cups and #movie.cue.cups > 0 then
            -- Let Slate finish the movie's removal before drawing the new cup brushes.
            screen.pendingCupEffect = movie.cue
            return "effect"
        end
    end
    while not screen.movie and #screen.tricks > 0 do
        local nextCue = screen.tricks[1]
        if not nextCue.shownCard and not (cues[nextCue.sequence] and cues[nextCue.sequence].skipped) then
            nextCue.shownCard = true
            local ok, use = pcall(matchUI.beginCardUse, screen, nextCue, view.selfId, now)
            if ok and use then
                screen.cardUse = use
                log("Original card use material started: " .. nextCue.kind)
                return "card"
            end
            if not ok then log("Original card use material unavailable: " .. tostring(use)) end
        end
        local cue = table.remove(screen.tricks, 1)
        if not (cues[cue.sequence] and cues[cue.sequence].skipped) then
            local ok, movie = pcall(originalScene.startTrick, presentation.controller, cue, valid)
            if ok then
                screen.movie = movie
                if movie then
                    movie.cue = cue
                    originalScene.takeInput(presentation)
                    log("Original trick animation started: " .. cue.kind)
                elseif cupEffect(cue) then return "effect" end
            else log("Original trick animation unavailable: " .. tostring(movie)) end
            if not ok and cupEffect(cue) then return "effect" end
        elseif cupEffect(cue) then return "effect" end
    end
    local cue = screen.movie and cues[screen.movie.sequence]
    matchUI.movieVote(screen, cue, view.selfId, #view.players, function()
        local ok, reason = rooms.play(room, "skip-trick", cue.sequence)
        if not ok then log("Could not send trick skip vote: " .. tostring(reason)) end
    end)
    return screen.movie and "movie" or nil
end

local function updatePlayerClips(screen, presentation, view, drinks)
    local last = drinks and (view.phase == "result" or view.phase == "ended") and view.last
    if last then
        local key = last.round .. ":" .. last.kind
        if screen.lastDrink ~= key then
            screen.lastDrink = key
            for _, entry in ipairs(last.entries) do
                if entry.id == view.selfId and entry.animationCups > 0 then
                    screen.playerClips[#screen.playerClips + 1] = "cheer"
                    for _ = 1, entry.animationCups do screen.playerClips[#screen.playerClips + 1] = "drink" end
                    break
                end
            end
        end
    end
    local now = os.clock()
    if screen.playerClip and originalScene.tickPlayerClip(screen.playerClip, valid, now) then return true end
    if screen.playerClip then
        screen.redraw = true
        if screen.playerClip.attached and presentation.original then
            presentation.original.matchConfirm = screen.duelHand:GetAddress()
        end
    end
    screen.playerClip, screen.playerClipKind = nil, nil
    if not drinks and screen.playerClips[1] ~= "snap" then return false end
    local nextClip = table.remove(screen.playerClips, 1)
    if not nextClip then return false end
    local ok, clip = pcall(originalScene.startPlayerClip, presentation.controller, nextClip, valid, now,
        screen.content, screen.duelHandLayout)
    if ok and clip then
        screen.playerClip, screen.playerClipKind = clip, nextClip
        if clip.attached and presentation.original then presentation.original.matchConfirm = clip.widget:GetAddress() end
        log("Original first-person animation started: " .. nextClip)
        return true
    end
    log("Original first-person animation unavailable: " .. nextClip .. " " .. tostring(clip))
    return #screen.playerClips > 0
end

local function updateMatch(presentation, useOriginal)
    local screen = presentation.matchScreen
    if useOriginal and nativeInput and not presentation.capturesMouse then
        presentation.capturesMouse = nativeInput.captureClicks(true) == true
        if presentation.capturesMouse then log("Multiplayer owns click actions in the game window") end
    end
    if not screen then
        local choice = originalScene.choiceTemplate(presentation.controller, valid)
        screen = matchUI.attach(presentation.canvas, presentation.owner, presentation.template,
            construct, function(_, _, kind)
                return makeButton(presentation.owner, presentation.template, "", not kind and choice["Button Style"] or nil)
            end, valid, function(control)
                if not presentation.capturesMouse then return clicked(control) end
                if not matchUI.hit(control, screen.filteredClick) then return false end
                screen.filteredClick = nil
                return true
            end, log, {
                cardMaterial = function(context, use) return originalScene.createCardMaterial(context, valid, use) end,
                cardVisual = function() return originalScene.createCardVisual(presentation.controller, valid) end,
                rewardVisual = function() return originalScene.createRewardVisual(presentation.controller, valid) end,
                rewardPanel = function() return originalScene.createRewardPanel(presentation.controller, valid) end,
                rewardSound = function(name) return originalScene.rewardSound(presentation.controller, name, valid) end,
                scoreVisual = function() return originalScene.scoreVisual(presentation.controller, valid) end,
                glassQuestion = function() return originalScene.glassQuestion(presentation.controller, valid) end,
                glassLabel = function() return originalScene.glassLabel(presentation.controller, valid) end,
                duelHand = function(root)
                    local layout = originalScene.duelHandLayout(presentation.controller, valid)
                    return originalScene.createDuelHand(presentation.controller, valid, root, layout, 3), layout
                end,
                ruleFallback = function()
                    local movie = originalScene.startTrick(presentation.controller, { kind = "ruleFallback" }, valid)
                    return function(cancel)
                        if not cancel and not originalScene.trickFinished(movie, valid, os.clock()) then return true end
                        originalScene.stopTrick(movie, valid)
                        if not cancel then originalScene.takeInput(presentation) end
                    end
                end,
                ruleMotion = function(view, event) originalScene.ruleMotion(presentation.original, view, event) end,
                ruleVisual = function() return originalScene.ruleVisual(presentation.controller, valid) end,
                currentRules = function() return originalScene.currentRules(presentation.controller, valid) end,
                resultRow = function() return originalScene.resultRow(presentation.controller, valid) end,
                resultButton = function() return originalScene.resultButton(presentation.controller, valid) end
            })
        screen.originalScene = useOriginal
        screen.meterReading = meterState.new()
        screen.playerClips = {}
        if room.resume then
            local resume = room.resume
            -- A new process has no animation history. Do not replay old cards or
            -- re-enter the same transition that may have caused the disconnect.
            screen.lastTrick = resume.lastTrick
            screen.shuffled = room.view.shuffleId
            if screen.shuffled then
                screen.cupSlots, screen.dealtRound, screen.dealtKind = {}, room.view.round, room.view.kind
                for i, cup in ipairs(room.view.cups) do screen.cupSlots[cup.id] = cup.slot or i end
            end
            if resume.kind == "normal" then screen.ruleReveal.acceptedRound = resume.round end
            if resume.performance then
                screen.lastDrink = resume.round .. ":" .. resume.kind
                screen.roundRewards.key = screen.lastDrink
                screen.resumedPerformance = resume.performance
            end
            room.resume = nil
            log("Steam seat restored from host snapshot: " .. room.seat)
        end
        if useOriginal then screen.backdrop:SetVisibility(2) end
        matchUI.loadArt(screen)
        presentation.matchScreen = screen
        log("Original WB_ChoiseSimpleButton artwork attached to multiplayer controls")
    end
    screen.filteredClick = presentation.capturesMouse and matchUI.clickPoint(nativeInput.pollClick()) or nil
    local landed = room.view.shuffleId == screen.shuffled and not screen.shuffle
    matchUI.turnTimer(screen, landed and rooms.turnRemaining(room) or nil)
    matchUI.reconnect(screen, rooms.reconnectNotice(room), room.code ~= nil, function() return rooms.copyCode(room) end)
    if useOriginal then
        local ok, point = pcall(originalScene.pointer, presentation.controller, valid)
        screen.pointer = ok and point or nil
    end
    if not useOriginal then showMatch(true) end
    if useOriginal and not presentation.original and tick >= (presentation.nextSceneRetry or 0) then
        local scene, reason = originalScene.open(presentation.surface, screen.root, room.view, valid, log,
            screen.duelHand, construct)
        presentation.original = scene
        presentation.nextSceneRetry = tick + 40
        if scene then
            log("Original bar underlay attached")
            screen.statusAvailable = true
            screen.view = nil
        elseif presentation.lastSceneError ~= reason then
            presentation.lastSceneError = reason
            log("Original bar underlay pending: " .. tostring(reason))
        end
    end
    if presentation.original then originalScene.tick(presentation.original, tick, room.view) end
    if screen.view ~= room.view or tick % 40 == 0 then
        for _, player in ipairs(room.view.players) do
            local face = player.portrait and
                portraits.load(portraitCache, root, player.portrait, screen.root, valid) or nil
            if screen.faces[player.id] ~= face then
                screen.faces[player.id] = face
                screen.redraw = true
            end
        end
        local scene = presentation.original
        screen.famSeats = matchUI.famSeats(screen, room.view, scene and function(faces)
            return originalScene.mountPortraits(scene, faces)
        end)
        if scene then
            scene.customSeats = screen.customSeats
            originalScene.setPortraits(scene, screen.worldPortraits, screen.famSeats)
        end
    end
    if screen.view ~= room.view then
        if useOriginal and screen.view and screen.view.phase ~= room.view.phase then originalScene.takeInput(presentation) end
        if screen.statusView and screen.view and
            (screen.view.round ~= room.view.round or screen.view.kind ~= room.view.kind) then
            screen.statusView = nil
        end
        screen.view = room.view
        meterState.sync(screen.meterReading, room.view)
        screen.waiting = false
        screen.targetCard = nil
        screen.error = nil
        screen.redraw = true
        log(("Match rev %d · %s · round %d"):format(room.view.version, room.view.phase, room.view.round))
    end
    if screen.serverError ~= room.matchError then
        screen.serverError = room.matchError
        screen.waiting = false
        screen.redraw = true
    end
    local function submit(kind, subject, target)
        local ok, reason = rooms.play(room, kind, subject, target)
        if ok then log("Match input sent: " .. kind .. (subject and (" " .. tostring(subject)) or "")) end
        if ok and useOriginal and kind == "confirm-cups" then
            screen.playerClips[#screen.playerClips + 1] = "snap"
        end
        screen.waiting = ok and room.mode == "join"
        if ok then screen.serverError = nil end
        screen.error = not ok and reason or nil
        screen.redraw = true
        return ok
    end
    local confirmed = matchUI.takeCupConfirmation(screen, room.view, os.clock())
    if confirmed then submit("confirm-cups", confirmed) end
    local snap = screen.playerClipKind == "snap" or screen.playerClips[1] == "snap"
    if presentation.original then
        local now = os.clock()
        local view = room.view
        if screen.statusView and not matchUI.canViewStatus(screen, view) then
            screen.statusView, screen.redraw = nil, true
        end
        local rulesReady = view.kind == "penalty" or #view.rules == 0 or screen.ruleReveal.acceptedRound == view.round
        local cardTurn = view.phase == "act" and view.active == view.selfId and not screen.dice.roll and
            rulesReady and #view["local"].cards > 0
        local cupTrick = screen.cupEffectCue ~= nil or screen.pendingCupEffect ~= nil
        for _, cue in ipairs(view.trickQueue or {}) do
            if cue.sequence > (screen.lastTrick or 0) and cue.cups and #cue.cups > 0 then
                cupTrick = true
                break
            end
        end
        local lookDown = cardTurn or (snap and screen.cardView == true) or cupTrick or screen.cardUse ~= nil or
            (screen.movie and screen.movie.cue and screen.movie.cue.cups ~= nil) == true
        local cameraChanged = originalScene.setCardView(presentation.original, lookDown)
        local inspecting = screen.statusView == true
        if not screen.meterShotAt then
            cameraChanged = originalScene.setMeterView(presentation.original, inspecting) or cameraChanged
            matchUI.setMeterCloseup(screen, inspecting)
        end
        if cameraChanged then
            screen.cameraBlendUntil = now + 0.8
            screen.redraw = true
        end
        lookDown = lookDown and not inspecting
        if screen.cardView ~= lookDown then screen.cardView, screen.redraw = lookDown, true end
    end
    if presentation.original and (screen.redraw or tick % 12 == 0 or os.clock() < (screen.cameraBlendUntil or 0)) then
        local keepCupSpots = room.view.phase == "act" or screen.cardView
        local points, _, matEdge = originalScene.tableGlasses(presentation.original, room.view, keepCupSpots)
        screen.nativeMatEdge = matEdge
        screen.headPoints = originalScene.portraitHeads(presentation.original)
        if points then screen.cupProjection = true end
        if projectedPositionsChanged(screen.nativeCupPoints, points) then
            screen.nativeCupPoints = points
            screen.redraw = true
        end
    end
    if presentation.original then matchUI.syncTable(screen, room.view) end
    local function drawMeter(showing)
        if not presentation.original then return end
        local frame = originalScene.drawMeter(presentation.original, room.view, screen.meterReading,
            matchUI.boardHovered(screen), showing, os.clock())
        matchUI.paintBoard(screen, frame, room.view, screen.meterReading)
    end
    if useOriginal and snap and updatePlayerClips(screen, presentation, room.view, false) then
        matchUI.hideHandForPlayback(screen)
        drawMeter(true)
        return
    end
    local hadMovie = screen.movie ~= nil
    local performance = useOriginal and updateTrickMovie(screen, presentation, room.view)
    if useOriginal and hadMovie and not screen.movie then originalScene.takeInput(presentation) end
    if performance then
        screen.root:SetVisibility(performance == "movie" and 2 or 0)
        drawMeter(performance ~= "movie")
        return
    end
    if presentation.original then
        if screen.resumedPerformance and screen.resumedPerformance == room.view.performanceVersion then
            presentation.original.seatResult = screen.resumedPerformance
            if room.view.phase == "ended" then presentation.original.winSeen = true end
        end
        local playing = originalScene.updateSeatActions(presentation.original, room.view, screen.famSeats, os.clock())
        if playing ~= screen.seatPlayback then
            screen.seatPlayback, screen.redraw = playing, true
        end
    end
    if useOriginal then
        local drinking = updatePlayerClips(screen, presentation, room.view, true)
        if drinking or screen.seatPlayback then
            screen.root:SetVisibility(0)
            matchUI.hideHandForPlayback(screen)
            drawMeter(true)
            return
        end
    end
    local performanceVersion = room.view.performanceVersion
    if performanceVersion and not room.view.resultRevealed then
        local now = os.clock()
        if screen.resumedPerformance == performanceVersion then
            screen.drunkVersion = performanceVersion
            screen.meterReading.finished = true
        end
        if presentation.original and not screen.meterShotAt then
            screen.meterShotAt = now
            originalScene.setMeterView(presentation.original, true)
            matchUI.setMeterCloseup(screen, true)
        end
        local blending = screen.meterShotAt and now - screen.meterShotAt < 0.38
        local counting = blending or (useOriginal and meterState.step(screen.meterReading, now))
        drawMeter(true)
        if counting then
            matchUI.waitForSettlement(screen, function() rooms.returnToLobby(room) end, "正在结算醉酒值")
            return
        end
        local scene = presentation.original
        if scene and screen.drunkVersion ~= performanceVersion then
            screen.drunkVersion = performanceVersion
            screen.drunkStatus = originalScene.startDrunkPlayback(scene, room.view, now)
        end
        local playingDrunk, sway, fade
        if scene then playingDrunk, sway, fade = originalScene.tickDrunkPlayback(scene, now) end
        local motion = matchUI.setDrunkPresentation(screen, sway, fade)
        if scene then originalScene.setDrunkDialogue(scene, motion, fade) end
        if playingDrunk then
            matchUI.waitForSettlement(screen, function() rooms.returnToLobby(room) end, screen.drunkStatus)
            return
        end
        if screen.performanceAcknowledged ~= performanceVersion and now >= (screen.nextPerformanceReport or 0) then
            screen.nextPerformanceReport = now + 1
            local ok, reason = rooms.play(room, "performance-ready", performanceVersion)
            if ok then
                screen.performanceAcknowledged = performanceVersion
                log("Round animations completed: " .. performanceVersion)
            else log("Could not report the round animations: " .. tostring(reason)) end
        end
        matchUI.waitForSettlement(screen, function() rooms.returnToLobby(room) end)
        return
    end
    matchUI.setDrunkPresentation(screen)
    if presentation.original then originalScene.setDrunkDialogue(presentation.original) end
    if screen.meterShotAt and presentation.original then
        screen.meterShotAt = nil
        originalScene.setMeterView(presentation.original, false)
        matchUI.setMeterCloseup(screen, false)
    end
    drawMeter(true)
    if screen.redraw then
        screen.redraw = false
        matchUI.refresh(screen, room.view, function(kind, subject, target)
            if screen.waiting or screen.cupConfirmation then return end
            if kind == "confirm-cups" then
                -- Do not spend the last second waiting for the glove animation.
                if (rooms.turnRemaining(room) or 60) <= 2 then return submit(kind, subject, target) end
                local view = room.view
                screen.cupConfirmation = { at = os.clock() + 0.5, round = view.round, kind = view.kind, mask = subject }
                matchUI.hideDuel(screen, true)
                matchUI.hideHandForPlayback(screen)
                screen.redraw = true
                log("Match duel confirmation queued")
                return true
            end
            return submit(kind, subject, target)
        end, function()
            rooms.returnToLobby(room)
        end, screen.error or screen.serverError)
    end
    local showingRewards = useOriginal and matchUI.showRoundRewards(screen, room.view, os.clock())
    matchUI.updateMatchResult(screen, room.view, showingRewards)
    matchUI.tick(screen)
    if room.view == screen.view and room.view and screen.shuffled and not screen.shuffle and
        rooms.cupsReady(room, screen.shuffled) then
        log("Turn landing reported " .. screen.shuffled)
        matchUI.turnTimer(screen, rooms.turnRemaining(room))
    end
    local resultVersion = room.view and room.view.resultVersion
    if resultVersion and not screen.seatPlayback and room.view.resultRevealed ~= false then
        local now = os.clock()
        if screen.resultVersion ~= resultVersion then
            screen.resultVersion, screen.resultShownAt = resultVersion, now
            log("Round settlement displayed: " .. resultVersion)
        end
        if not showingRewards and screen.resultAcknowledged ~= resultVersion and now - screen.resultShownAt >= 2 then
            local ok, reason = rooms.play(room, "result-ready", resultVersion)
            if ok then screen.resultAcknowledged = resultVersion end
            if ok then log("Round result presentation finished: " .. resultVersion)
            else log("Could not acknowledge the result: " .. tostring(reason)) end
        end
    end
end

local function closeNativeMatch()
    local presentation = nativeSession.presentation
    if presentation then
        if presentation.matchScreen then
            local reveal = presentation.matchScreen.ruleReveal
            if reveal and reveal.movie then pcall(reveal.movie, true); reveal.movie = nil end
            originalScene.stopTrick(presentation.matchScreen.movie, valid)
            local clip = presentation.matchScreen.playerClip
            if clip and valid(clip.widget) then clip.widget:RemoveFromParent() end
        end
        if presentation.capturesMouse and nativeInput then nativeInput.captureClicks(false) end
        originalScene.releaseInput(presentation, valid)
        originalScene.close(presentation.original)
        if valid(presentation.surface) then presentation.surface:RemoveFromParent() end
    end
    local controller, world = originalScene.playerWorld(nil, valid)
    if originalScene.isBar(world, valid) then
        local ok, reason = originalScene.travel(controller, false, valid)
        if not ok then log("Return to the title map failed: " .. tostring(reason)) end
    end
    nativeSession = nil
    clearTitle()
    log("Multiplayer title entry will be reattached on return")
end

local function updateNativeMatch()
    if not nativeSession then nativeSession = { startedAt = os.clock() } end
    local title = not nativeSession.travelRequested and current and current.title or nil
    local controller, world = originalScene.playerWorld(title, valid)
    if not originalScene.isBar(world, valid) then
        if nativeSession.reachedBar and originalScene.isTitle(world, valid) then
            rooms.leave(room)
            closeNativeMatch()
            return
        end
        if valid(controller) and not nativeSession.travelRequested then
            local ok, reason = originalScene.travel(controller, true, valid)
            if ok then
                nativeSession.travelRequested = true
                log("Original bar travel requested from " .. (valid(world) and world:GetFullName() or "<unknown>"))
            else
                nativeSession.error = reason
                log("Original bar travel failed: " .. tostring(reason))
            end
        end
        if current and valid(current.detail) then
            local failed = nativeSession.error or os.clock() - nativeSession.startedAt >= 35
            current.detail:SetText(FText(failed and "原版酒吧未能载入\n可离开房间后重试" or "正在载入原版酒吧"))
            if clicked(current.leave) then rooms.leave(room) end
        end
        return
    end
    nativeSession.reachedBar = true
    local presentation = nativeSession.presentation
    if not presentation then
        if not valid(controller) or tick < (nativeSession.nextMountRetry or 0) then return end
        local ok, value = pcall(originalScene.mount, controller, construct, valid)
        if not ok then
            if nativeSession.lastMountError ~= value then log("Original viewport pending: " .. tostring(value)) end
            nativeSession.lastMountError = value
            nativeSession.nextMountRetry = tick + 40
            return
        end
        presentation = value
        nativeSession.presentation = presentation
        log("Original bar viewport ready: " .. world:GetFullName())
    end
    updateMatch(presentation, true)
end

local function update()
    tick = tick + 1
    if not singleClicksReady and tick % 30 == 1 and netPath then
        local ok, result, reason = pcall(function()
            nativeInput = nativeInput or assert(package.loadlib(netPath, "luaopen_phantomnet"))()
            return nativeInput.singleClicks()
        end)
        singleClicksReady = ok and result == true
        local problem = ok and reason or result
        if singleClicksReady then log("Unreal window double-click filter enabled")
        elseif problem ~= singleClicksError then log("Game input filter pending: " .. tostring(problem)) end
        singleClicksError = problem
    end
    if room then
        local hadCode = room.code ~= nil
        local waitingForSteam = room.mode == "host" and room.config.transport == "steam" and not hadCode
        local waitingForJoin = room.mode == "join" and not room.seat
        rooms.step(room)
        if not hadCode and room.code then log("Steam lobby created and room code is available")
        elseif waitingForSteam and room.mode == "idle" then log(room.status) end
        if waitingForJoin and room.mode == "idle" then failedRoom("join", room.status) end
    end
    if room and room.seat then testConnected = true end
    if room and room.view and room.config.scene == "original" then
        updateNativeMatch()
        return
    end
    if nativeSession then closeNativeMatch() end
    if not current or not valid(current.title) or not valid(current.entry.button) or not current.title:IsVisible() or
        not valid(current.panel:GetParent()) or not (current.title:IsInViewport() or valid(current.title:GetParent())) then
        clearTitle()
        if tick % 10 ~= 0 then return end
        local title = visibleTitle()
        if not valid(title) then return end
        local newItem, message = attach(title)
        if not newItem then
            if lastFailure ~= message then log(message) end
            lastFailure = message
            return
        end
        current = newItem
    end
    if room and room.view then
        updateMatch(current, false)
        return
    end
    if current.inMatch then showMatch(false) end
    if not testConnected and tick >= nextTestConnection and (testRole == "host" or testRole == "guest") then
        if room and (room.mode == "host" or room.seat) then testConnected = true
        elseif not room or room.mode == "idle" then
            current.open = true
            current.entry.label:SetText(FText("收起联机游戏"))
            startRoom(testRole == "host" and "host" or "join", testMode)
            nextTestConnection = tick + 100
        end
    end
    if testStartSeats and room and room.mode == "host" and rooms.playerCount(room) == testStartSeats then
        testStartSeats = nil
        beginMatch()
    end
    -- Accept only explicit Steam join callbacks. Never displace another room
    -- or an active match, and keep manual LAN test profiles independent.
    if not testRole and nativeInput and nativeInput.pollSteamInvite and tick % 15 == 0 then
        local code = rooms.invitationCode(nativeInput.pollSteamInvite())
        if code and (not room or room.mode == "idle") then
            local config = rooms.readConfig(root)
            if config and config.transport == "steam" then
                if current.codeDialog then closeCodeDialog(current) end
                current.open, current.choosingMode, current.portraitIndex = true, false, nil
                current.entry.label:SetText(FText("收起联机游戏"))
                current.copyMessageUntil = nil
                startRoom("join", nil, code)
                displayOptions()
                log("Accepted Steam friend invitation at title")
            end
        end
    end
    local dialog = current.codeDialog
    if dialog then
        if singleClicksReady and nativeInput.captureRoomCode and not dialog.shortcuts then
            dialog.shortcuts = nativeInput.captureRoomCode(true)
        end
        local shortcut = dialog.shortcuts and nativeInput.pollRoomCode()
        if shortcut == "paste" then
            local code = nativeInput.pasteRoomCode()
            if code then
                dialog.input:SetText(FText(code))
                dialog.input:SetUserFocus(current.controller)
            end
        elseif shortcut == "copy" then
            nativeInput.copyRoomCode(dialog.input:GetText():ToString())
        end
        if clicked(dialog.back) then
            closeCodeDialog(current)
            roomFailure = nil
        elseif clicked(dialog.join) then
            if startRoom("join", nil, dialog.input:GetText():ToString()) then closeCodeDialog(current)
            else
                dialog.message:SetText(FText(joinFailed))
                dialog.input:SetUserFocus(current.controller)
            end
        end
        displayOptions()
        return
    end
    if clicked(current.entry) then
        current.open = not current.open
        current.choosingMode = false
        current.modeMessage = nil
        current.portraitIndex = nil
        displayOptions()
        current.entry.label:SetText(FText(current.open and "收起联机游戏" or "联机游戏"))
        log("Native title option toggled")
    end
    if current.open then
        if current.portraitIndex then
            updatePortraitPicker()
            displayOptions()
            if not current.portraitIndex then current.status = nil end
            return
        elseif current.choosingMode then
            local gameMode = clicked(current.party) and "party" or clicked(current.fast) and "fast"
            if gameMode then
                startRoom("host", gameMode)
                current.choosingMode = false
                current.modeMessage = nil
                displayOptions()
            elseif clicked(current.duel) then
                current.modeMessage = "尚未开发完全"
            end
        else
            local actions = rooms.lobbyActions(room)
            if actions.outfit and clicked(current.outfit) then
                current.portraitOptions = portraits.available(root)
                current.portraitIndex = 1
                for index, option in ipairs(current.portraitOptions) do
                    if option.id == portraitChoice then current.portraitIndex = index; break end
                end
                current.previewId = nil
                displayOptions()
                return
            end
            if actions.host and clicked(current.host) then current.choosingMode = true; displayOptions() end
            if actions.join and clicked(current.join) then
                local config, reason = rooms.readConfig(root)
                if not config then failedRoom("join", reason)
                elseif config.transport == "lan" or testRole then startRoom("join")
                else
                    roomFailure = nil
                    openCodeDialog(current)
                    displayOptions()
                    return
                end
            end
            if room and room.code and clicked(current.copyCode) then
                current.copyMessage = rooms.copyCode(room) and "房间码已复制。" or "未能复制房间码，请再试一次。"
                current.copyMessageUntil = os.time() + 3
            end
            if actions.invite and clicked(current.invite) then
                local opened, reason = rooms.invite(room)
                current.copyMessage = opened and "请在 Steam 中选择好友。" or reason
                current.copyMessageUntil = os.time() + 4
            end
            if actions.leave and clicked(current.leave) and room then
                current.copyMessageUntil = nil
                rooms.leave(room)
                roomFailure = nil
                current.open = true
                current.panel:SetVisibility(0)
            end
            if actions.begin and rooms.playerCount(room) >= 2 and clicked(current.begin) then
                beginMatch()
            end
        end
        displayOptions()
        local message = current.choosingMode and (current.modeMessage or "普通 3 条命 · 极速 1 条命\n酒客 · 2～4 人") or
            roomFailure or
            (room and room.matchError) or (room and room.status) or "通过 Steam 创建或加入房间。"
        if room and room.code and current.copyMessageUntil and os.time() < current.copyMessageUntil then
            message = message .. "\n" .. current.copyMessage
        end
        if current.status ~= message then
            current.detail:SetText(FText(message))
            current.status = message
        end
    end
end

LoopInGameThreadWithDelay(24, function()
    local ok, message = pcall(update)
    if not ok and lastFailure ~= message then
        lastFailure = message
        log(tostring(message))
    end
end)

log("Native mod loaded with a separate user profile and game save namespace")

if os.getenv("PHANTOM_NATIVE_SELFTEST") == "1" then
    ExecuteInGameThreadWithDelay(12000, function()
        local ok, errorMessage = pcall(function()
            local testRoom, reason = rooms.create(netPath)
            if not testRoom then error(reason) end
            rooms.leave(testRoom)
            log("Self-test: Winsock module created inside the game process")
            if visibleTitle() then return end
            local path = "/Game/Bacchus/Art/UI/Title/WB_Title.WB_Title_C"
            if not valid(StaticFindObject(path)) then LoadAsset(path) end
            local actor = FindFirstOf("PlayerController")
            if not valid(actor) then error("No local player controller for title test") end
            local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
            if not valid(library) then error("No UMG widget factory for title test") end
            local testTitle = library:Create(actor, class(path), actor)
            if not valid(testTitle) then error("Original title fixture could not be created") end
            testTitle:AddToViewport(20)
            log("Self-test: original WB_Title added in disposable profile")
        end)
        if not ok then log("Self-test: " .. tostring(errorMessage)) end
    end)
end
