local root = os.getenv("PHANTOM_NATIVE_PROFILE")
if not root or root == "" then return end
local savePath = os.getenv("PHANTOM_NATIVE_SAVE_PATH")
if not savePath or savePath == "" then return end

local logPath = os.getenv("PHANTOM_NATIVE_MOD_LOG")
local netPath = os.getenv("PHANTOM_NATIVE_NET_DLL")
local release = os.getenv("PHANTOM_NATIVE_RELEASE")
local updatePipe = os.getenv("PHANTOM_NATIVE_UPDATE_PIPE")
local rulesPath = netPath and netPath:gsub("[^\\/]+$", "match-rules.js")
local testRole = os.getenv("PHANTOM_NATIVE_TEST_ROLE")
local testMode = os.getenv("PHANTOM_NATIVE_TEST_MODE")
local testStartSeats = tonumber(os.getenv("PHANTOM_NATIVE_TEST_START_SEATS"))
local rooms = require("rooms")
local chatUI = require("chat_ui")
local matchUI = require("match_ui")
local originalScene = require("original_scene")
local waiting = require("bar_scene")
local hall = require("lobby_ui")
local directory, waitingSession, reopenLobby
local privateState

local meterState = require("meter_state")
local portraits = require("portraits")
local fit = require("text_fit")
local portraitCache = {}
local portraitChoice = "fam"
local nativeInput
local joinFailed = "Couldn't join the room"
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
        fit.set(fit.track(item, width, 0), text)
        item:SetJustification(1)
        item:SetVisibility(3)
        return item
    end
    local title = label("Join Room", 582, 377, 756, 45, 30)
    title:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 } })
    local border = widget("Border", 570, 463, 780, 78, 3)
    border:SetBrushColor({ R = 0.026, G = 0.009, B = 0.018, A = 1 })
    border:SetPadding({ Left = 22, Top = 0, Right = 22, Bottom = 0 })
    local input = construct("/Script/UMG.EditableText", dialog.owner)
    local font = menu.template.NavText.Font
    font.Size = 26
    input:SetFont(font)
    input:SetHintText(FText("Paste a room code"))
    input.AllowContextMenu = true
    input.ClearKeyboardFocusOnCommit = false
    border:SetContent(input)
    input.Slot:SetVerticalAlignment(2)
    dialog.message = label("Enter a full room code (public, casual or private)", 565, 567, 790, 43, 24)
    local function option(text, x)
        local button = makeButton(dialog.owner, menu.template, text, menu.template.NavButton.WidgetStyle, true)
        local slot = dialog.canvas:AddChildToCanvas(button.widget)
        slot:SetPosition({ X = x, Y = 640 })
        slot:SetSize({ X = 264, Y = 57 })
        slot:SetZOrder(3)
        return button
    end
    dialog.back, dialog.join = option("Back", 652), option("Join", 1004)
    dialog.input, dialog.focusTarget = input, input
    menu.codeDialog = dialog
    dialog.surface:ForceLayoutPrepass()
    originalScene.takeInput(dialog)
    input:SetUserFocus(menu.controller)
    if nativeInput and nativeInput.captureRoomCode then dialog.shortcuts = nativeInput.captureRoomCode(true) end
    log("Room code dialog focused")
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

-- Reuse the localized image so the original switcher, background and fade still work.
local function applyTitleLogo(title)
    -- These designer images aren't exposed as Lua fields on the cooked widget.
    local prefix = title:GetFullName():match("^%S+ (.+)$") .. ".WidgetTree"
    local image
    for _, item in ipairs(FindAllOf("Image") or {}) do
        if valid(item) then
            local name = item:GetFullName()
            if name:find(prefix, 1, true) and name:match("%.WB_Title_Logo%.WidgetTree[^.]*%.Logozn$") then
                image = item
                break
            end
        end
    end
    if not valid(image) or not netPath then return false end
    local path = netPath:gsub("[^\\/]+$", "title.png")
    local library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local texture = library:ImportFileAsTexture2D(title, path)
    if not valid(texture) then return false end
    image:SetBrushFromTexture(texture, false)
    return true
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

    local ok, applied = pcall(applyTitleLogo, title)
    log(ok and applied and "Multiplayer title logo applied" or "Using original title logo")

    local panel = construct("/Script/UMG.VerticalBox", owner)
    local function option(text, collapsed)
        local item = makeButton(owner, template, text, template.NavButton.WidgetStyle, true)
        fit.set(fit.track(item.label, bounds.width - 20, 0), text)
        item.size = construct("/Script/UMG.SizeBox", owner)
        item.size:SetContent(item.widget)
        item.slot = panel:AddChildToVerticalBox(item.size)
        if not valid(item.slot) then error("Unable to add multiplayer controls to title panel") end
        item.slot:SetHorizontalAlignment(1)
        item.size:SetVisibility(collapsed and 1 or 0)
        item.size:SetWidthOverride(bounds.width)
        item.size:SetHeightOverride(bounds.height)
        item.slot:SetPadding({ Left = 0.0, Top = 0.0, Right = 0.0, Bottom = 8.0 })
        return item
    end
    local entry = option("Multiplayer")
    local importer = option("Import Character")
    local checkUpdate = option("Check Updates")
    local nickname = option("Set Nickname")
    local leave = option("Leave Room", true)
    local detail = construct("/Script/UMG.TextBlock", owner)
    detail:SetFont(template.NavText.Font)
    detail:SetJustification(1)
    local detailSlot = panel:AddChildToVerticalBox(detail)
    if not valid(detailSlot) then error("Unable to add multiplayer details to original title") end
    detail:SetVisibility(1) -- Collapsed
    detail.AutoWrapText = true
    detail.WrapTextAt = bounds.width
    local position = canvas:AddChildToCanvas(panel)
    if not valid(position) then error("Unable to position the multiplayer menu") end
    position:SetAutoSize(true)
    position:SetZOrder(30)
    position:SetAnchors({ Minimum = { X = bounds.anchorX, Y = bounds.anchorY },
        Maximum = { X = bounds.anchorX, Y = bounds.anchorY } })
    position:SetPosition({ X = bounds.x, Y = bounds.y })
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
        titleLabel("Multiplayer mod by 碳十一 (Carbon-11)", 18, 1, -28, -20, { R = 0.83, G = 0.8, B = 0.79, A = 0.85 })
    end
    local menu = { nicknameButton=nickname, importButton=importer, updateButton=checkUpdate, title = title, canvas = canvas, owner = owner, template = template, controller = controller, panel = panel,
        entry = entry, leave = leave, labels = labels, detail = detail }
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

local function signalUpdateLauncher()
    -- A per-launch pipe is only a doorbell. No command, URL or process name
    -- comes from the game, and the launcher owns all network and UI work.
    local pipe=updatePipe and updatePipe:match("^PhantomToastUpdate%-%x+$") and
        io.open("\\\\.\\pipe\\"..updatePipe,"rb")
    if not pipe then return false end
    pipe:close()
    return true
end

local function requestUpdate(item)
    -- The game can reach the title screen before the launcher has created its
    -- listener. Retry briefly so that startup timing does not look like a dead
    -- button. A directly launched game still reports the real cause clearly.
    item.updateRetryUntil=os.clock()+1.5
    item.updateRetryAt=0
    fit.set(item.label, "Connecting…")
end

local function tickUpdateRequest(item)
    if not item.updateRetryUntil then return end
    local now=os.clock()
    if now < (item.updateRetryAt or 0) then return end
    item.updateRetryAt=now+0.1
    if signalUpdateLauncher() then
        item.updateRetryUntil=nil
        item.updateRetryAt=nil
        log("Manual update check requested")
        fit.set(item.label, "Checking…")
        item.resetAt=now+2
    elseif now>=item.updateRetryUntil then
        item.updateRetryUntil=nil
        item.updateRetryAt=nil
        log("Update launcher unavailable or busy; start the game with together.exe")
        fit.set(item.label, "Launcher not found")
        item.resetAt=now+3
    end
end

local function failedRoom(mode, reason)
    log("Native lobby " .. mode .. " failed: " .. tostring(reason))
    roomFailure = reason or joinFailed
end

local function startRoom(mode, gameMode, code, creation)
    local config, message = rooms.readConfig(root)
    if not config then failedRoom(mode, message); return end
    if creation and config.transport~="lan" then
        config.transport=creation.roomType=="public" and "server" or "steam"
    end
    if testRole then config.transport = "lan" end
    if not room then
        room, message = rooms.create(netPath, log)
        if not room then failedRoom(mode, message); return end
        local steamPersona=room.persona
        room.persona=function()
            if room.nickname and room.nickname~="" then return room.nickname end
            if steamPersona then return steamPersona() end
        end
    end
    room.nickname=rooms.readNickname(root)
    roomFailure = nil
    local ok, reason = rooms.start(room, mode, config, gameMode, portraitChoice, code, creation)
    if ok then log("Native lobby " .. mode .. " · " .. config.transport .. " · " .. (room.gameMode or ""))
    else
        if room.quick then rooms.leave(room) end
        failedRoom(mode, reason)
    end
    return ok
end

local ctx = { construct=construct,valid=valid,makeButton=makeButton,click=clicked,root=root,log=log }
function ctx.nameInput(p,off,commit)
    hall.nameInput(p,off,nativeInput,os.clock(),commit)
end
function ctx.choose(id)
    if rooms.setPortrait(room,id) then portraitChoice=id; portraits.writeChoice(root,id) end
end
local function disposeHall()
    if not current then return end
    closeCodeDialog(current)
    hall.close(ctx,current.nickname)
    current.nickname=nil
    hall.close(ctx,current.importer)
    current.importer=nil
    hall.close(ctx,current.ending)
    current.ending=nil
    hall.close(ctx,current.createDialog)
    hall.close(ctx,current.lobby)
    current.createDialog,current.lobby=nil,nil
    if directory then directory:cancel() end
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
    end
end

local function clearTitle()
    if not current then return end
    disposeHall()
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
        log((skipped and "Original trick animation skipped by vote: " or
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
            local ok, movie = pcall(originalScene.startTrick, presentation.controller, cue, valid, log)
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
    matchUI.movieVote(screen, cue, view, function()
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
                    screen.drinkEntry = entry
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
    local finished = screen.playerClipKind == "drink"
    screen.playerClip, screen.playerClipKind = nil, nil
    if originalScene.drinkPulsePlaying(presentation.original, now, finished) then return true end
    if not drinks and screen.playerClips[1] ~= "snap" then return false end
    local nextClip = table.remove(screen.playerClips, 1)
    if not nextClip then return false end
    if nextClip == "drink" and #screen.playerClips == 0 then
        originalScene.armDrinkPulse(presentation.original, screen.drinkEntry, now)
        screen.drinkEntry = nil
    end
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
                    local movie = originalScene.startTrick(presentation.controller, { kind = "ruleFallback" }, valid, log)
                    return function(cancel)
                        if not cancel and not originalScene.trickFinished(movie, valid, os.clock()) then return true end
                        originalScene.stopTrick(movie, valid)
                        if not cancel then originalScene.takeInput(presentation) end
                    end
                end,
                ruleMotion = function(view, event) originalScene.ruleMotion(presentation.original, view, event) end,
                ruleVisual = function() return originalScene.ruleVisual(presentation.controller, valid) end,
                menuButton = function() return originalScene.menuButton(presentation.controller, valid) end,
                matchMenu = function() return originalScene.matchMenu(presentation.controller, valid) end,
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
            log("Seat restored from snapshot: " .. room.seat)
        end
        if useOriginal then screen.backdrop:SetVisibility(2) end
        matchUI.loadArt(screen)
        presentation.matchScreen = screen
        log("Original WB_ChoiseSimpleButton artwork attached to multiplayer controls")
    end
    screen.filteredClick = presentation.capturesMouse and matchUI.clickPoint(nativeInput.pollClick()) or nil
    local landed = room.view.shuffleId == screen.shuffled and not screen.shuffle
    matchUI.turnTimer(screen, landed and rooms.turnRemaining(room) or nil)
    local okPointer, point = pcall(originalScene.pointer, presentation.controller, valid)
    screen.pointer = okPointer and point or nil
    local escape = presentation.capturesMouse and nativeInput.pollEscape and nativeInput.pollEscape()
    if useOriginal then
        chatUI.tick(ctx,presentation,nativeInput,room,screen,nil,not screen.matchMenu.open and not escape)
    end
    if matchUI.updateMenu(screen, room.view, escape, room.authority) then
        rooms.returnToLobby(room)
        return
    end
    matchUI.reconnect(screen, rooms.reconnectNotice(room), room.code ~= nil or (room.authority and room.mode=="host"), function() return rooms.copyCode(room) end)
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
        local remote={}
        screen.peerCache=screen.peerCache or {}
        for _, player in ipairs(room.view.players) do
            local id=rooms.displayPortrait(room,player.portrait)
            local role=id=="fam" and require("peer_portraits").profile(room,player.id,player.portrait)
            local face
            if role then
                face=portraits.preview(screen.peerCache,role.root,role.clips.idle[1],screen.root,valid)
                if face then remote[player.id]=role end
            end
            if not face then
                face=room.view.settings.mode=="duel" and player.role=="guest" and matchUI.lustFace(screen)
                    or portraits.load(portraitCache, root, id, screen.root, valid)
            end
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
            -- A completed transfer can change a seat between two match snapshots.
            for _,player in ipairs(room.view.players) do
                if (scene.peerRoles or {})[player.id]~=remote[player.id] then scene.seatView=nil end
            end
            scene.peerRoles=remote
            scene.customSeats = screen.customSeats
            scene.allowImported = rooms.casual(room)
            scene.characterSeed = tostring(room.relayCode or (room.code or room.inputCode or ""):match("^%d+") or "")
            originalScene.setPortraits(scene, screen.worldPortraits, screen.famSeats)
        end
    end
    if screen.view ~= room.view then
        local previousView = screen.view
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
        if presentation.original and room.view.settings.mode == "duel" then
            local motionKey
            if room.view.phase == "review-rule" and (not previousView or previousView.phase ~= "review-rule") then
                motionKey = "Suggest"
            elseif room.view.phase == "choose-menu" and previousView and previousView.phase == "review-rule" then
                motionKey = "Suggest.Yes"
            end
            if motionKey then
                originalScene.ruleMotion(presentation.original, room.view, motionKey)
                log("Duel Fam rule motion · " .. motionKey .. " · round " .. room.view.round)
            end
        end
    end
    if screen.serverError ~= room.matchError then
        screen.serverError = room.matchError
        screen.waiting = false
        screen.redraw = true
    end
    local function submit(kind, subject, target)
        local ok, reason = rooms.play(room, kind, subject, target)
        if ok then log("Match input sent: " .. kind) end
        if ok and useOriginal and kind == "confirm-cups" then
            screen.playerClips[#screen.playerClips + 1] = "snap"
        end
        screen.waiting = ok and (room.authority or room.mode == "join")
        if ok then screen.serverError = nil end
        screen.error = not ok and reason or nil
        screen.redraw = true
        return ok
    end
    local confirmed = matchUI.takeCupConfirmation(screen, room.view, os.clock())
    if confirmed then submit("confirm-cups", confirmed) end
    local snap = screen.playerClipKind == "snap" or screen.playerClips[1] == "snap"
    local picking = screen.targetCard and screen.targetCard.target == "player"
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
        if picking or screen.portraitPress then lookDown = false end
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
        screen.headPoints = originalScene.portraitHeads(presentation.original, picking)
        if points then screen.cupProjection = true end
        if projectedPositionsChanged(screen.nativeCupPoints, points) then
            screen.nativeCupPoints = points
            screen.redraw = true
        end
    end
    if presentation.original then
        matchUI.syncTable(screen, room.view)
        originalScene.syncGlassRings(presentation.original, room.view, screen)
    end
    if picking or screen.portraitPress or screen.hasPortraitFocus then
        matchUI.updatePortraitFocus(screen, os.clock(), presentation.original and function(seat, amount)
            originalScene.focusPortrait(presentation.original, seat, amount)
        end)
    end
    local function drawMeter(showing)
        if not presentation.original then return end
        if (picking or screen.portraitPress) and not screen.statusView then showing = false end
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
    if presentation.original then originalScene.syncAlcohol(presentation.original, room.view) end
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
            matchUI.waitForSettlement(screen, "Settling intoxication")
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
            matchUI.waitForSettlement(screen, screen.drunkStatus)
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
        matchUI.waitForSettlement(screen)
        return
    end
    matchUI.setDrunkPresentation(screen)
    if presentation.original then
        local review = room.view.phase=="review-menu" and room.view.active==room.view.selfId
        originalScene.reviewShelf(presentation.original,review,screen.duelPanel and screen.duelPanel.leftHand)
        originalScene.setDrunkDialogue(presentation.original,nil,matchUI.duelChoosing(room.view) and 1 or 0)
    end
    if screen.meterShotAt and presentation.original then
        screen.meterShotAt = nil
        originalScene.setMeterView(presentation.original, false)
        matchUI.setMeterCloseup(screen, false)
    end
    drawMeter(true)
    -- The host can acknowledge the play on the very next frame. Keep the
    -- glove out of the portrait bounce, except near the turn deadline.
    if screen.portraitPress and room.view.phase == "act" and room.view.active == room.view.selfId
        and (rooms.turnRemaining(room) or math.huge) > 2 then
        screen.redraw = true
        return
    end
    if screen.redraw then
        screen.redraw = false
        matchUI.refresh(screen, room.view, function(kind, subject, target)
            if screen.waiting or screen.cupConfirmation then return end
            if kind == "confirm-cups" then
                -- Do not spend the last second waiting for the glove animation.
                if (rooms.turnRemaining(room) or math.huge) <= 2 then return submit(kind, subject, target) end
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
    local endingRole = matchUI.updateMatchResult(screen, room.view, showingRewards)
    if endingRole then
        if not useOriginal then rooms.returnToLobby(room); return end
        local ending = { role=endingRole }
        nativeSession.duelEnding = ending
        local ok, state = pcall(function()
            if presentation.capturesMouse then
                nativeInput.captureClicks(false)
                presentation.capturesMouse = false
            end
            originalScene.close(presentation.original)
            presentation.original = nil
            return waiting.duelEnding(ctx, presentation, endingRole)
        end)
        if ok then
            ending.state = state
            log("Duel cinematic started: " .. endingRole)
        else
            log("Duel cinematic unavailable: " .. tostring(state))
        end
        return
    end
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
    if nativeInput and nativeInput.chatInput then nativeInput.chatInput(false) end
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
            current.detail:SetText(FText(failed and "The original bar failed to load.\nLeave the room and try again" or "Loading the original bar"))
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

local showEnding=false
local function shadeWaiting(session,controller,world)
    if not session or session.uncovered or not valid(controller) or not originalScene.isBar(world,valid) then return end
    local address=world:GetAddress()
    if session.coverWorld==address and valid(session.cover) and session.cover:IsInViewport() then return end
    session.cover=hall.curtain(ctx,controller)
    session.coverWorld=address
end

-- Cover the new map in the map-load callback, before the first presentation.
-- The normal game-thread update also installs it if the viewport is not ready yet.
if RegisterLoadMapPostHook then
    RegisterLoadMapPostHook(function(_,loaded)
        local session=waitingSession
        if not session then return end
        -- A new world may reuse the old world's address. The map callback is
        -- authoritative, even when travel was initiated by a stock story script.
        if session.worldId then session.detached=true; return end
        pcall(function()
            local world=loaded:get()
            if not originalScene.isBar(world,valid) then return end
            session.cover,session.coverWorld=nil,nil
            local game=StaticFindObject("/Script/Engine.Default__GameplayStatics")
            shadeWaiting(session,game:GetPlayerController(world,0),world)
        end)
    end)
end

local function closeWaiting(travel,detached)
    if nativeInput and nativeInput.chatInput then nativeInput.chatInput(false) end
    local session=waitingSession
    if not session then return end
    waitingSession=nil
    local controller,world=originalScene.playerWorld(nil,valid)
    local inBar=originalScene.isBar(world,valid)
    local live=inBar and not session.detached and (not session.worldId or session.worldId==world:GetAddress())
    if live and travel and valid(controller) then hall.curtain(ctx,controller) end
    waiting.close(session.scene,detached or not live)
    if live and not detached then
        hall.close(ctx,session.p)
        if valid(session.cover) then session.cover:RemoveFromParent() end
    end
    if travel and inBar then
        local ok,reason=originalScene.travel(controller,travel~="title",valid)
        if not ok then
            rooms.leave(room)
            log("Could not leave the waiting scene: "..tostring(reason))
        end
    end
end

local function finishStory()
    -- End the local stay once, even if the original script already opened the
    -- title map. Only closing the host's connection disbands the whole room.
    showEnding,reopenLobby=true,nil
    log("Waiting tavern departure: ending")
    rooms.leave(room)
    closeWaiting("title",true)
end

local function updateWaiting()
    if not waitingSession then
        privateState=privateState or {player=0,fam=0}
        waitingSession={since=os.clock()}
        if current and valid(current.controller) then hall.curtain(ctx,current.controller) end
        disposeHall()
        current=nil
    end
    local session=waitingSession
    local controller,world=originalScene.playerWorld(nil,valid)
    local now=os.clock()
    if session.detached then rooms.leave(room); closeWaiting("title",true); return end
    if not originalScene.isBar(world,valid) then
        if session.scene then rooms.leave(room); closeWaiting(nil,true); return end
        if not session.requested and valid(controller) then
            session.requested=originalScene.travel(controller,true,valid)
            log("Waiting tavern travel requested")
        end
        if now-session.since>40 then rooms.leave(room); closeWaiting("title") end
        return
    end
    if not valid(controller) then return end
    local id=world:GetAddress()
    if session.worldId and session.worldId~=id then
        -- A vanilla story may have changed maps already. Release hooks without
        -- dereferencing widgets, actors or commands from the previous map.
        rooms.leave(room)
        closeWaiting("title",true)
        return
    end
    session.worldId=id
    session.barTime=session.barTime or now
    if not session.uncovered and now-session.barTime>20 then
        rooms.leave(room); closeWaiting("title"); return
    end
    shadeWaiting(session,controller,world)
    if now-session.barTime<1.8 then return end
    if not session.p then session.p=originalScene.mount(controller,construct,valid,120) end
    if not session.scene then
        session.scene=waiting.open(ctx,session.p,privateState,room)
        return
    end
    if not waiting.ready(session.scene) then return end
    if not session.ui then session.ui=hall.room(ctx,session.p) end
    local action=hall.tickRoom(ctx,session.ui,session.scene,room,directory,now)
    local scene=session.scene
    chatUI.tick(ctx,session.p,nativeInput,room,nil,scene,
        not session.ui.inMenu and not scene.activity and not scene.menu and not scene.talk and not action)
    if not session.uncovered then
        if valid(session.cover) then session.cover:RemoveFromParent() end
        session.cover=nil
        session.uncovered=true
    end
    if action=="begin" then beginMatch()
    elseif action=="ending" then finishStory()
    elseif action=="leave" then
        log("Waiting tavern departure: leave")
        rooms.leave(room)
        closeWaiting("title")
    end
end

-- Let the stock game handle Escape unless the mod has a return action on top.
local function captureBack()
    if waitingSession then
        local k,s=waitingSession.ui,waitingSession.scene
        if not k or not s or s.activity=="story" then return false end
        if k.inMenu then return k.pause and (k.pause.reading or k.pause.index) end
        return s.activity=="sip" or (s.menu and not s.departure)
    end
    return not nativeSession and current and not current.inMatch and
        (current.codeDialog or current.createDialog or current.nickname or current.importer or current.lobby or current.ending)
end

local function update()
    tick = tick + 1
    ctx.escape = false
    if singleClicksReady and nativeInput.captureBack then
        local back = not not captureBack()
        nativeInput.captureBack(back)
        if back then ctx.escape = nativeInput.pollEscape() end
    end
    if waitingSession and waitingSession.scene and waitingSession.scene.ending then
        finishStory()
        return
    end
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
        local wasQuick=room.quick
        local hadCode = room.code ~= nil or room.relayCode ~= nil
        local waitingForHost = room.mode == "host" and not room.seat
        local waitingForJoin = room.mode == "join" and not room.seat
        rooms.step(room)
        if not hadCode and (room.code or room.relayCode) then log("Lobby created via "..room.config.transport)
        elseif waitingForHost and room.mode == "idle" then failedRoom("host", room.status) end
        if waitingForJoin and room.mode == "idle" then failedRoom("join", room.status) end
        if hadCode and room.mode=="idle" then roomFailure=room.status end
        if wasQuick and room.mode=="idle" and directory then
            directory.nextRead=0
            if room.status=="Too many rooms or room requests. Try again later." then
                directory.quickRetryAt=os.time()+300
                directory.quickRetryMessage="Quick room creation is limited. Try again in 5 minutes."
            end
        end
    end
    if not directory and nativeInput then
        local count=require("character_library").load(root,nativeInput)
        if count>0 then log("Local characters loaded: "..count) end
        portraitChoice=portraits.readChoice(root)
        local cfg=rooms.readConfig(root)
        directory=require("directory").new(nativeInput,cfg and cfg.transport~="lan" and cfg.directory or nil,log)
    end
    if not directory then return end
    local browsing=current and current.lobby and not current.createDialog and not current.codeDialog
        and (not room or room.mode=="idle")
    directory:tick(room,browsing,os.time())
    -- Keep polling the network while the local player finishes the story.
    -- A remote FINISH must not tear down an in-progress cinematic.
    local ending = nativeSession and nativeSession.duelEnding
    if ending then
        if ending.state then
            local ok, playing = pcall(waiting.duelPlaying, ending.state)
            if ok and playing then return end
            if not ok then log("Duel cinematic interrupted: " .. tostring(playing)) end
            ending.state = nil
            log("Duel cinematic finished: " .. ending.role)
        end
        if room and room.view and room.view.phase=="ended" and not ending.returned then
            ending.returned = true
            rooms.returnToLobby(room)
        end
        if not room or not room.view or room.view.phase~="ended" then closeNativeMatch() end
        return
    end
    if room and room.quick and room.redirect and not room.view then
        local code=room.redirect
        rooms.leave(room)
        directory:cancel()
        directory.joinCode=code
        directory.retryQuick=true
        directory.nextRead=0
    end
    if room and room.seat then
        testConnected=true
        if room.quick and not room.authority and room.mode=="host" and not room.view
            and rooms.quickReady(room) and not room.quick.failed then
            beginMatch()
            if not room.view then room.quick.failed=roomFailure or "Couldn't start. Leave the room and try again." end
        end
        if testStartSeats and room.mode=="host" and rooms.playerCount(room)==testStartSeats and (room.gameMode~="duel" or room.duelReady) then
            testStartSeats=nil
            beginMatch()
        end
    end
    if room and room.quick and room.view and not room.quick.playing then
        room.quick.playing=true
        reopenLobby=true
        disposeHall()
    elseif room and room.quick and room.quick.playing and not room.view then
        rooms.leave(room)
    end
    if room and room.view and room.config.scene=="original" then
        if waitingSession then
            closeWaiting("restart")
            nativeSession={startedAt=os.clock(),travelRequested=true}
            return
        end
        updateNativeMatch()
        return
    end
    if nativeSession then closeNativeMatch(); return end
    if room and room.seat and not room.quick and not room.awaitRoster and not room.leavingUntil and room.config.scene=="original" then
        reopenLobby=true
        updateWaiting()
        return
    end
    if waitingSession then closeWaiting("title"); return end
    if not room or room.mode=="idle" then privateState=nil end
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
    if showEnding or current.ending then
        if not current.ending then current.ending=hall.ending(ctx,current) end
        local destination=hall.tickEnding(ctx,current.ending)
        if destination then
            showEnding=false
            hall.close(ctx,current.ending)
            current.ending=nil
            roomFailure,reopenLobby=nil,nil
            if destination=="create" then
                current.lobby=hall.lobby(ctx,current)
                directory.nextRead=0
                current.createDialog=hall.create(ctx,current,directory.pool)
            else
                local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
                lib:SetInputMode_GameAndUIEx(current.controller,current.entry.button,0,false,true)
            end
        end
        return
    end
    if not testConnected and tick >= nextTestConnection and (testRole == "host" or testRole == "guest") then
        if room and (room.mode == "host" or room.seat) then testConnected = true
        elseif not room or room.mode == "idle" then
            fit.set(current.entry.label, "Hide Multiplayer")
            startRoom(testRole == "host" and "host" or "join", testMode)
            nextTestConnection = tick + 100
        end
    end
    if not current.nickname and not current.lobby and not current.importer and not current.codeDialog
        and clicked(current.nicknameButton) then
        current.nickname=hall.nickname(ctx,current)
        return
    end
    if current.nickname then
        if hall.tickNickname(ctx,current.nickname) then
            hall.close(ctx,current.nickname)
            local returnButton=current.nicknameButton
            current.nickname=nil
            local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
            lib:SetInputMode_GameAndUIEx(current.controller,returnButton.button,0,false,true)
        end
        return
    end
    local check=current.updateButton
    if check and not current.lobby and not current.importer and not current.codeDialog then
        tickUpdateRequest(check)
        if check.resetAt and os.clock()>=check.resetAt then
            fit.set(check.label, "Check Updates")
            check.resetAt=nil
        end
        if clicked(check) and not check.resetAt and not check.updateRetryUntil then requestUpdate(check); return end
    end
    if not current.lobby and not current.importer and clicked(current.importButton) then
        current.importer=hall.importer(ctx,current)
    end
    if current.importer then
        if hall.tickImporter(ctx,current.importer,nativeInput) then
            hall.close(ctx,current.importer)
            current.importer=nil
            local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
            lib:SetInputMode_GameAndUIEx(current.controller,current.importButton.button,0,false,true)
        end
        return
    end
    -- Accept only explicit Steam join callbacks. Never displace another room
    -- or an active match, and keep manual LAN test profiles independent.
    if not testRole and nativeInput and nativeInput.pollSteamInvite and tick % 15 == 0 then
        local code = rooms.invitationCode(nativeInput.pollSteamInvite())
        if code and (not room or room.mode == "idle") then
            local config = rooms.readConfig(root)
            if config and config.transport ~= "lan" then
                disposeHall()
                startRoom("join",nil,code)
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
        if ctx.escape or clicked(dialog.back) then
            closeCodeDialog(current)
            roomFailure = nil
        elseif clicked(dialog.join) then
            if startRoom("join", nil, dialog.input:GetText():ToString()) then closeCodeDialog(current)
            else
                fit.set(dialog.message, (roomFailure or joinFailed):gsub("\n", " "))
                dialog.input:SetUserFocus(current.controller)
            end
        end
        if not current.codeDialog and current.lobby then originalScene.takeInput(current.lobby) end
        return
    end
    if current.createDialog then
        local create=current.createDialog
        local action=hall.tickCreate(ctx,create,directory)
        if action then
            hall.close(ctx,create)
            current.createDialog=nil
            originalScene.takeInput(current.lobby)
            if action=="host" then startRoom("host",create.gameMode,nil,create) end
        end
        return
    end
    if not current.lobby and (reopenLobby or room and room.quick or clicked(current.entry)) then
        reopenLobby=nil
        current.lobby=hall.lobby(ctx,current)
        directory.nextRead=0
        roomFailure=nil
        log("Multiplayer hall mounted")
    end
    if current.lobby then
        local busy=room and room.mode~="idle"
        if directory.createQuick and not busy then
            directory:cancel()
            startRoom("host","party",nil,{quick=true,roomType=directory.pool=="A" and "public" or "casual"})
            return
        end
        if directory.joinCode and not busy then
            local code=directory.joinCode
            directory.joinCode=nil
            directory.joining=true
            startRoom("join",nil,code)
            return
        end
        local q=busy and room.quick
        local message=roomFailure or (busy and room.status)
        if q then
            q.route=room.authority and "A" or room.config.transport=="relay" and "C" or "S"
            message=q.failed or roomFailure or directory.hostMessage or rooms.reconnectNotice(room)
                or (not room.seat and room.status or nil)
        elseif directory.candidates then message=nil end
        local action=hall.tickLobby(ctx,current.lobby,directory,busy,message,q)
        if action then roomFailure=nil end
        if action=="vote" then
            local ok,err=rooms.voteQuick(room)
            if not ok then roomFailure=err end
        elseif action=="leaveQuick" then
            rooms.leave(room)
            directory:cancel()
            directory.nextRead=0
        elseif action=="exit" then
            if busy then rooms.leave(room) end
            disposeHall()
            local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
            lib:SetInputMode_GameAndUIEx(current.controller,current.entry.button,0,false,true)
        elseif action=="create" then
            directory:cancel()
            current.createDialog=hall.create(ctx,current,directory.pool)
        elseif action=="join" then
            directory:cancel()
            local cfg=rooms.readConfig(root)
            if cfg and cfg.transport=="lan" then startRoom("join") else openCodeDialog(current) end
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

