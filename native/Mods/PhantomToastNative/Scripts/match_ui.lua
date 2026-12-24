local matchUI = {}
local glassShuffle = require("glass_shuffle")
local seatLayout = require("seat_layout")
local fit = require("text_fit")
local assetRoot = "/Game/Bacchus/Art/Character/Fam/"
local glassPath = "/Game/Bacchus/Art/Prop/Glass/Texture/T_GLASS_A_TYPEA_LOOP/T_GLASS_A_TYPEA_LOOP_0001"
local glassAnimation = "/Game/Bacchus/Art/Prop/Glass/Animation/PF_GLASS_A_TYPEA_"
local framePath = "/Game/Bacchus/Art/UI/MainGame/RunSkill/T_MainGame_RunSkillFrame"
-- Opaque crop of the original 1200 × 1200 cup frame.
local glassCrop = { width = 392, height = 555, x = 403, y = 473, source = 1200 }
local glassAspect = glassCrop.width / glassCrop.height
local glassPivot = { X = (glassCrop.x + glassCrop.width / 2) / glassCrop.source,
    Y = (glassCrop.y + glassCrop.height / 2) / glassCrop.source }
-- The original cup and effect sprites use 10 pixels per world unit.
-- Effect art is authored at 2000 × 1500 with a centered sprite pivot.
local effectCanvas = { width = 2000, height = 1500 }
local handArt = "/Game/Bacchus/Art/UI/Daialogue/Bacchus_GUI_06_HandUI_OK-Cancel-"
local famRulesAnimation = assetRoot .. "Animation/T_FAM_TRICK/"
local statusIcons = require("status_icons")
local glassEffects = { check = "FIRE", bless = "THUNDER", hammer = "HAMMER", heaven = "SMOKE" }
local ruleCutInType = {
    water = 1, spirit = 1, asta = 1, sudden = 1, armageddon = 1,
    chaos = 3, fog = 3, limit = 3, ban = 3, hangover = 3
}
local ruleCutInName = { "BOTTLE", "RULE", "CARD" }
local bottles = {
    hellmouth = "00_Hellmouth_010", hellquila = "00_Hellquila_020", water = "01_Water_030",
    spirit = "01_Hellspiritus_040", lucifabsinthe = "01_Lucifabsinthe_050", belphemead = "01_Belphemead_060",
    asmoretto = "01_Asmoretto_070", satavodka = "01_Satavodka_080", mammotreau = "01_Mamontreau_090",
    leviavit = "01_Leviavit_100", beelzebourbon = "01_Beelzebourbon_110", asta = "01_Astarquila_120"
}
-- Opaque extents of the original 1500 x 1500 DXT5 sheets, rounded out to
-- whole texture blocks. Keep one scale for the entire menu, including both rows.
local bottleBounds = {
    hellmouth = { 616, 724, 888, 1484 }, hellquila = { 572, 452, 928, 1484 },
    water = { 620, 732, 880, 1484 }, spirit = { 568, 32, 932, 1484 },
    lucifabsinthe = { 584, 704, 916, 1484 }, belphemead = { 564, 724, 936, 1500 },
    asmoretto = { 612, 632, 888, 1484 }, satavodka = { 524, 412, 976, 1484 },
    mammotreau = { 540, 468, 960, 1484 }, leviavit = { 536, 456, 984, 1488 },
    beelzebourbon = { 616, 412, 884, 1484 }, asta = { 508, 440, 992, 1484 }
}
local fullSheet = { 0, 0, 1500, 1500 }
local function bottleLayout(menu, list, columns)
    local width = menu.width / columns
    local tallest, widest = {}, 0
    for i, drink in ipairs(list) do
        local box = bottleBounds[drink.key] or fullSheet
        local row = (i - 1) // columns + 1
        tallest[row] = math.max(tallest[row] or 0, box[4] - box[2])
        widest = math.max(widest, box[3] - box[1])
    end
    local total = 0
    for _, h in ipairs(tallest) do total = total + h end
    local gap = menu.height * .035
    local scale = math.min(.94 * width / widest, (menu.height - gap * #tallest) / total)
    local spare = (menu.height - total * scale) / #tallest
    local y = menu.y
    local rows = {}
    for i, h in ipairs(tallest) do
        local height = h * scale + spare
        rows[i] = { top = y, height = height, bottom = y + height - spare / 2 }
        y = y + height
    end
    return rows, scale
end
-- Menu flipbooks referenced by the original DA_Soul_* assets. Several souls
-- share artwork, so the picker also labels each choice by name.
local soulMenuStems = {
    drunkard = "GHOST_A_Menu", blessed = "GHOST_A_Menu", miser = "GHOST_A_Menu"
}
for i, key in ipairs({ "lucifabsinthe", "belphemead", "asmoretto", "satavodka",
    "mammotreau", "leviavit", "beelzebourbon" }) do
    soulMenuStems[key] = ("GHOST_A_01_SpecialTrick_%03d_Menu"):format(40 + i * 10)
end
for _, key in ipairs({ "charity", "hope", "faith", "prudence", "justice", "courage", "order" }) do
    soulMenuStems[key] = "GHOST_A_02_PassiveNormal_Menu"
end
for grade = 1, 3 do soulMenuStems["cursed" .. grade] = "GHOST_A_02_PassiveSpecial_Menu" end
local ghostArt = "/Game/Bacchus/Art/Character/Ghost/"
local cardTextures = {
    check = "00_Check_010", double = "00_Twohand_020", cool = "01_Cooldown_030", bless = "01_Demonblessing_090",
    bell = "01_Madnessbell_060", hammer = "01_Breakthrough_080", doping = "01_Doping_110", heaven = "01_Heavenhell_050",
    kiss = "01_Pukeykiss_070", reset = "01_Resetshot_100", liver = "02_Demonliver_500",
    badDrunk = "02_Baddrunk_510"
}
local portraits = {
    "Texture/T_FAM_STAND/T_FAM_STAND1_I_TYPEA",
    "Texture/T_FAM_STAND/T_FAM_STAND2_I_TYPEA"
}
local animations = {
    cheers = "Animation/PF_FAM_CHEERS_A_TYPEA",
    puke = "Animation/PF_FAM_PUKE_A_02/PF_FAM_PUKE_A_02_FRONT",
    win = "Animation/PF_FAM_WIN_A_TYPEA/PF_FAM_WIN_A_TYPEA_FRONT"
}
local positions = {
    near = { x = 904, y = 668, width = 96, height = 141 },
    left = { x = 380, y = 347, width = 120, height = 219 },
    far = { x = 903, y = 204, width = 105, height = 189 },
    right = { x = 1420, y = 347, width = 120, height = 219 }
}
local barPositions = {
    near = positions.near,
    left = { x = 88, y = 352, width = 302, height = 470, headY = 328, nameMinY = 328 },
    far = { x = 741, y = 322, width = 438, height = 420, headY = 220 },
    right = { x = 1530, y = 352, width = 302, height = 470, headY = 310 }
}
matchUI.barPositions = barPositions
local seatNames = { near = "You", left = "Left", far = "Across", right = "Right" }
local playedCard = { width = 76 * 0.9, height = 112 * 0.9, spreadX = 118 * 0.9, spreadY = 54 * 0.9 }
local seating = {
    [2] = { "near", "far" },
    [3] = { "near", "far", "right" },
    [4] = { "near", "left", "far", "right" }
}

local setText = fit.set

local function locateAsset(package, valid, objectName)
    local name = objectName or package:match("([^/]+)$")
    local path = package .. "." .. name
    local object = StaticFindObject(path)
    if not valid(object) then
        LoadAsset(path)
        object = StaticFindObject(path)
    end
    return valid(object) and object or nil
end

local function bottleTexture(key, valid)
    local name = bottles[key]
    return name and locateAsset("/Game/Bacchus/Art/Prop/Drink/Texture/T_BOTTLE_I_" .. name, valid)
end

local function soulTexture(screen, key, elapsed)
    local stem = soulMenuStems[key]
    if not stem then return end
    if elapsed then
        local clip = locateAsset(ghostArt .. "Animation_Menu/PF_" .. stem, screen.valid)
        local duration = clip and clip:GetTotalDuration() or 0
        if duration > 0 then
            local sprite = clip:GetSpriteAtTime(elapsed % duration, true)
            if screen.valid(sprite) then
                local frame = sprite.BakedSourceTexture
                if screen.valid(frame) then return frame end
            end
        end
    end
    -- The board uses the first frame. If the flipbook is unavailable, the
    -- original menu textures follow the same 24 fps cadence, three ticks each.
    local frame = elapsed and math.floor(elapsed * 8) % 8 or 0
    local texture = "T_" .. stem
    return locateAsset(ghostArt .. "Texture_Menu/" .. texture .. "/" .. texture ..
        ("_%04d"):format(1 + 3 * frame), screen.valid)
end

local function animateSouls(screen, now)
    local souls = screen.dice.souls
    if not souls.since then return end
    local elapsed = math.max(0, now - souls.since)
    local frame = math.floor(elapsed * 8)
    if frame == souls.frame then return end
    souls.frame = frame
    local textures = {}
    for _, icon in ipairs(souls.icons) do
        local stem = soulMenuStems[icon.key]
        if stem then
            local texture = textures[stem] or soulTexture(screen, icon.key, elapsed)
            if texture then
                textures[stem] = texture
                icon.widget:SetBrushFromTexture(texture, false)
                icon.widget:SetVisibility(3)
            end
        end
    end
end

local detailTitleInk = { ColorUseRule = 0, SpecifiedColor = { R = 0.02, G = 0.04, B = 0.02, A = 1 } }
local headingFont = "/Game/Bacchus/Gameplay/Font/Composite/Font_Heading"
local boardArt = "/Game/Bacchus/Art/UI/Daialogue/Bacchus_GUI_09_BOARDlayout_02_psd/Bacchus_GUI_09_BOARDlayout_02_"
local resultStats = {
    { key = "drinks", title = "Lush", unit = "", hint = "Drank the most glasses, not counting Water." },
    { key = "tricks", title = "Card King", unit = "", hint = "Played the most cards." },
    { key = "degrees", title = "Sanitizer", unit = "°", hint = "Drank the highest total ABV, not counting Water." },
    { key = "water", title = "Kids' Table", unit = "", hint = "Drank the most glasses of Water." },
    { key = "ruleTarget", title = "Femme's Pick", unit = "", hint = "Marked most often by Femme's Deceptions. Each active Deception that marks a player counts once per round." }
}
-- Fixed below Esc, aligned with the left frame in every camera mode.
local ruleX, ruleY, ruleWidth, ruleStep = 50, 215, 520, 46
local stateRestY = 886
local ruleAcceptBounds = { x = 823, y = 820, width = 274, height = 60 }
local drinkInfoWidth, drinkInfoHeight, drinkInfoRewardHeight = 432, 126, 176
local scoreDesignWidth, scoreDesignHeight = 194, 342
local scoreNameWidth, scoreNameHeight = 178, 88
local scoreFonts = { heading = 50, current = 124, limit = 78 }

function matchUI.detailBackground(valid)
    return locateAsset("/Game/Bacchus/Art/UI/MainGame/BeforeStart/daialgue_0316", valid)
end

local function cardTexture(id, level)
    local stem = cardTextures[id]
    return stem and ("T_CARD_I_%s_LEVEL%d"):format(stem, math.max(1, math.min(4, (level or 0) + 1)))
end

matchUI.cardTexture = cardTexture

local function move(slot, x, y, width, height)
    slot:SetPosition({ X = x, Y = y })
    slot:SetSize({ X = width, Y = height })
end

local function put(canvas, widget, x, y, width, height, order)
    local slot = canvas:AddChildToCanvas(widget)
    move(slot, x, y, width, height)
    if order then slot:SetZOrder(order) end
    return slot
end

local function digitRow(widget, owner, width, height, count)
    local number = widget("/Script/UMG.HorizontalBox", owner)
    number:SetVisibility(3)
    local digits = {}
    for index = 1, count or 5 do
        local image = widget("/Script/UMG.Image", owner)
        local cell = widget("/Script/UMG.SizeBox", owner)
        cell:SetWidthOverride(width)
        cell:SetHeightOverride(height)
        cell:SetContent(image)
        cell:SetVisibility(1)
        number:AddChildToHorizontalBox(cell)
        digits[index] = { image = image, cell = cell }
    end
    return number, digits
end

local function drawDigits(screen, digits, value, focused)
    local text = value and tostring(value) or ""
    local hasTexture = value ~= nil and #text <= #digits
    for index, part in ipairs(digits) do
        local glyph = text:sub(index, index)
        local texture, key
        if glyph ~= "" and hasTexture then
            key = (focused and glyph ~= "-" and "N3_" or "N2_") .. glyph ..
                (focused and glyph ~= "-" and "_Number_focus" or "_Number_blackborder")
            texture = part.key == key and part.texture or locateAsset("/Game/Bacchus/Art/UI/Common/Number/" .. key,
                screen.valid)
            hasTexture = hasTexture and texture ~= nil
        end
        if texture and texture ~= part.texture then
            part.image:SetBrushFromTexture(texture, false)
            part.texture, part.key = texture, key
        end
        part.cell:SetVisibility(texture and 3 or 1)
    end
    if not hasTexture then for _, part in ipairs(digits) do part.cell:SetVisibility(1) end end
    return hasTexture
end

local function moveControl(item, x, y, width, height)
    if width ~= item.width or height ~= item.height then
        item.resize(width, height)
        item.width, item.height = width, height
    end
    item.x, item.y = x, y
    move(item.placement, x, y, width, height)
end

local function nameWithRuleMark(screen, label)
    local marker = statusIcons.create(screen)
    local row = screen.widget("/Script/UMG.HorizontalBox", screen.owner)
    local slot = row:AddChildToHorizontalBox(marker.box)
    slot:SetVerticalAlignment(2)
    slot:SetPadding({ Left = 0, Top = 0, Right = 5, Bottom = 0 })
    row:AddChildToHorizontalBox(label):SetVerticalAlignment(2)
    marker.row = row
    return marker
end

local function fitBoardHeading(screen, heading)
    local parent = heading:GetParent()
    if not screen.valid(parent) or not parent:IsA("/Script/UMG.VerticalBox") then return end
    local children, headingIndex = {}, nil
    local headingAddress = heading:GetAddress()
    for index = 0, parent:GetChildrenCount() - 1 do
        local widget = parent:GetChildAt(index)
        if widget:GetAddress() == headingAddress then headingIndex = index + 1 end
        local slot = widget.Slot
        local padding, size = slot.Padding, slot.Size
        children[#children + 1] = { widget = widget, horizontal = slot.HorizontalAlignment, vertical = slot.VerticalAlignment,
            padding = { Left = padding.Left, Top = padding.Top, Right = padding.Right, Bottom = padding.Bottom },
            size = { Value = size.Value, SizeRule = size.SizeRule } }
    end
    if not headingIndex then return end
    parent:ClearChildren()
    -- A fixed name row keeps the two numbers independent of nickname length.
    local aligned = screen.widget("/Script/UMG.SizeBox", screen.owner)
    aligned:SetWidthOverride(scoreNameWidth)
    aligned:SetHeightOverride(scoreNameHeight)
    local canvas = screen.widget("/Script/UMG.CanvasPanel", screen.owner)
    aligned:SetContent(canvas)
    local nameSlot = put(canvas, heading, scoreNameWidth/2, scoreNameHeight/2, 1, 1)
    nameSlot:SetAutoSize(true)
    nameSlot:SetAlignment({ X = 0.5, Y = 0.5 })
    heading:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
    for index, entry in ipairs(children) do
        local slot = parent:AddChildToVerticalBox(index == headingIndex and aligned or entry.widget)
        slot:SetHorizontalAlignment(entry.horizontal)
        slot:SetVerticalAlignment(entry.vertical)
        slot:SetPadding(entry.padding)
        slot:SetSize(entry.size)
    end
    return true
end

function matchUI.clickPoint(x, y, width, height)
    if not x then return nil end
    local scale = math.min(width / 1920, height / 1080)
    return { x = (x - (width - 1920 * scale) / 2) / scale,
        y = (y - (height - 1080 * scale) / 2) / scale }
end

local function contains(area, point)
    return point.x >= area.x and point.x < area.x + area.width and
        point.y >= area.y and point.y < area.y + area.height
end

function matchUI.hit(control, point)
    if not point then return false end
    if control.angle and control.angle ~= 0 then
        local x, y = control.x + control.width / 2, control.y + control.height / 2
        local radians = math.rad(-control.angle)
        local dx, dy = point.x - x, point.y - y
        point = { x = x + dx * math.cos(radians) - dy * math.sin(radians),
            y = y + dx * math.sin(radians) + dy * math.cos(radians) }
    end
    return contains(control.hitArea or control, point)
end

function matchUI.attach(canvas, owner, style, widget, button, valid, clicked, log, originalWidgets)
    local shell = widget("/Script/UMG.CanvasPanel", owner)
    local root = widget("/Script/UMG.CanvasPanel", owner)
    local underFrame = widget("/Script/UMG.CanvasPanel", owner)
    underFrame:SetVisibility(4)
    root:SetVisibility(4)
    put(shell, underFrame, 0, 0, 1920, 1080, 1)
    put(shell, root, 0, 0, 1920, 1080, 3)
    local screen = { root = shell, content = root, drunkLayers = { underFrame, root },
        seats = {}, cups = {}, cards = {}, targets = {}, pendingCups = {}, faces = {},
        clicked = clicked, valid = valid, log = log, animations = {}, art = {}, cardTextureCache = {},
        originalWidgets = originalWidgets,
        owner = owner, widget = widget }

    local function makeLabel(fontSize, wrapWidth)
        local text = widget("/Script/UMG.TextBlock", owner)
        if style.NavText then text:SetFont(style.NavText.Font) end
        if fontSize then
            local font = text.Font
            font.Size = fontSize
            text:SetFont(font)
        end
        text:SetJustification(1)
        if wrapWidth then
            text.AutoWrapText = true
            text.WrapTextAt = wrapWidth
        end
        text:SetVisibility(4) -- Self Hit Test Invisible
        return text
    end

    local function label(x, y, width, height, fontSize, parent)
        local text = fit.track(makeLabel(fontSize), width, height)
        return text, put(parent or root, text, x, y, width, height)
    end

    local function control(x, y, width, height, kind, parent)
        local item = button(width, height, kind)
        item.display = item.widget
        local font = item.label.Font
        font.Size = 28
        item.label:SetFont(font)
        item.label:SetJustification(1)
        item.label:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = kind and
            { R = 0.98, G = 0.91, B = 0.90, A = 1 } or { R = 0.055, G = 0.015, B = 0.022, A = 1 } })
        if kind == "card" or kind == "glass" or kind == "duel" then
            local overlay = widget("/Script/UMG.Overlay", owner)
            if kind == "duel" then
                item.ribbon = widget("/Script/UMG.Image", owner)
                local ribbonSlot = overlay:AddChildToOverlay(item.ribbon)
                ribbonSlot:SetHorizontalAlignment(0)
                ribbonSlot:SetVerticalAlignment(0)
                item.ribbon:SetVisibility(3)
            end
            local buttonSlot = overlay:AddChildToOverlay(item.widget)
            buttonSlot:SetHorizontalAlignment(0)
            buttonSlot:SetVerticalAlignment(0)
            item.display = overlay
        end
        item.x, item.y, item.width, item.height = x, y, width, height
        if not kind and width > 1 then fit.track(item.label, width - 28, 0) end
        item.placement = put(parent or root, item.display, x, y, width, height)
        return item
    end

    local function fitLabel(text, parent, x, y, width, height, order)
        local fit = widget("/Script/UMG.ScaleBox", owner)
        fit:SetStretch(2)
        fit:SetStretchDirection(1) -- DownOnly
        fit:SetVisibility(3)
        fit:SetContent(text)
        return put(parent, fit, x, y, width, height, order)
    end

    local backdrop = widget("/Script/UMG.Border", owner)
    backdrop:SetBrushColor({ R = 0.037, G = 0.014, B = 0.03, A = 0.94 })
    put(underFrame, backdrop, 200, 144, 1520, 790, -10)
    screen.backdrop = backdrop
    screen.state, screen.stateSlot = label(504, 680, 912, 46)
    screen.stateSlot:SetZOrder(12)
    local stateFont = screen.state.Font
    if stateFont.OutlineSettings then
        stateFont.OutlineSettings.OutlineSize = 3
        stateFont.OutlineSettings.OutlineColor = { R = 0, G = 0, B = 0, A = 1 }
        screen.state:SetFont(stateFont)
    end
    local resultPanel = widget("/Script/UMG.CanvasPanel", owner)
    resultPanel:SetVisibility(2)
    put(root, resultPanel, 0, 0, 1920, 1080, 30)
    local resultBackdrop = widget("/Script/UMG.Border", owner)
    resultBackdrop:SetBrushColor({ R = 0, G = 0, B = 0, A = 1 })
    put(resultPanel, resultBackdrop, 0, 0, 1920, 1080)
    local result = { panel = resultPanel, winner = makeLabel(46), rows = {} }
    fitLabel(result.winner, resultPanel, 532, 312, 856, 68)
    local resultRow = originalWidgets and originalWidgets.resultRow
    for index, stat in ipairs(resultStats) do
        local native, category, count = pcall(resultRow)
        if not native then
            if resultRow then
                log("Original result row unavailable: " .. tostring(category))
                resultRow = nil
            end
            category, count = makeLabel(34), makeLabel(34)
        end
        category:SetJustification(0)
        category:SetVisibility(3)
        count:SetJustification(1)
        count:SetVisibility(3)
        local y = 425 + (index - 1) * 72
        local line = widget("/Script/UMG.Image", owner)
        line:SetVisibility(2)
        local heading = widget("/Script/UMG.HorizontalBox", owner)
        heading:SetVisibility(4)
        heading:AddChildToHorizontalBox(category)
        local help = widget("/Script/UMG.SizeBox", owner)
        help:SetWidthOverride(36)
        help:SetHeightOverride(36)
        local fallback = makeLabel(22)
        setText(fallback, "?")
        fallback:SetVisibility(3)
        help:SetContent(fallback)
        help:SetVisibility(0)
        -- A custom tooltip keeps the larger type local to the result screen.
        local tip = widget("/Script/UMG.Border", owner)
        tip:SetBrushColor({ R = 0.94, G = 0.94, B = 0.94, A = 1 })
        tip:SetPadding({ Left = 10, Top = 5, Right = 10, Bottom = 5 })
        local hint = widget("/Script/UMG.TextBlock", owner)
        local hintFont = hint.Font
        hintFont.Size = 14
        hint:SetFont(hintFont)
        hint:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 0.01, G = 0.01, B = 0.01, A = 1 } })
        tip:SetContent(hint)
        help:SetToolTip(tip)
        local slot = heading:AddChildToHorizontalBox(help)
        slot:SetPadding({ Left = 9, Top = 0, Right = 6, Bottom = 0 })
        slot:SetVerticalAlignment(2)
        put(resultPanel, heading, 555, y + 10, 290, 52)
        local players = makeLabel(34)
        players:SetFont(category.Font)
        fitLabel(players, resultPanel, 845, y, 405, 62)
        fitLabel(count, resultPanel, 1250, y, 115, 62)
        put(resultPanel, line, 555, y + 64, 810, 6)
        setText(fit.track(category, 239, 52), stat.title)
        result.rows[index] = { category = category, help = help, hint = hint, players = players, count = count, line = line }
    end
    result.ok = control(735, 818, 450, 76, nil, resultPanel)
    local nativeButton, buttonArt = pcall(originalWidgets and originalWidgets.resultButton)
    if nativeButton then
        result.ok.button:SetStyle(buttonArt.style)
        result.ok.label:SetFont(buttonArt.font)
        result.ok.label:SetColorAndOpacity(buttonArt.color)
    elseif originalWidgets and originalWidgets.resultButton then
        log("Original result button unavailable: " .. tostring(buttonArt))
    end
    screen.roundResult = result
    local rewards = widget("/Script/UMG.CanvasPanel", owner)
    rewards:SetVisibility(2)
    put(root, rewards, 0, 0, 1920, 1080, 25)
    screen.roundRewards = { layer = rewards, items = {} }
    screen.hand = label(170, 811, 220, 34, 24)
    screen.notice, screen.noticeSlot = label(568, 882, 784, 44, 24)

    local hasNativeRules, title, firstBar, firstName, secondBar, secondName, helpStyle =
        pcall(originalWidgets and originalWidgets.currentRules)
    local ruleRail = { entries = {}, native = hasNativeRules }
    if not hasNativeRules then
        if originalWidgets and originalWidgets.currentRules then log("Original current rules unavailable: " .. tostring(title)) end
        title = makeLabel(23)
    end
    title:SetVisibility(3)
    setText(title, "Femme's Deception")
    for index = 1, 2 do
        local rail = widget("/Script/UMG.CanvasPanel", owner)
        rail:SetVisibility(2)
        local y = ruleY + (index - 1) * ruleStep
        put(root, rail, ruleX, y, ruleWidth, 72, 9)
        local bar = hasNativeRules and (index == 1 and firstBar or secondBar) or widget("/Script/UMG.Image", owner)
        bar:SetVisibility(3)
        if not hasNativeRules then bar:SetColorAndOpacity({ R = 1, G = 0, B = 0.10224, A = 1 }) end
        put(rail, bar, 0, 29, ruleWidth, 38)
        if index == 1 then
            title:SetJustification(1)
            fitLabel(title, rail, 0, 0, ruleWidth, 27)
        end
        local name = hasNativeRules and (index == 1 and firstName or secondName) or makeLabel(30)
        name:SetVisibility(3)
        name:SetJustification(1)
        if not hasNativeRules then
            name:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 0, G = 0, B = 0, A = 1 } })
        end
        fitLabel(name, rail, 118, 29, 284, 38)
        -- The guide brush has a transparent margin around its circular glyph.
        local help = control(400, 10, 76, 76, "help", rail)
        help.hitArea = { x = ruleX + 418, y = y + 28, width = 40, height = 40 }
        if helpStyle then help.button:SetStyle(helpStyle) end
        local icon = widget("/Script/UMG.Image", owner)
        icon:SetVisibility(2)
        put(rail, icon, 400, 10, 76, 76, 2)
        help.placement:SetZOrder(1)
        ruleRail.entries[index] = { rail = rail, bar = bar, name = name, icon = icon, help = help }
    end
    ruleRail.heading = title
    ruleRail.nativeHelp = helpStyle ~= nil
    local limited = { x = ruleX + 24, y = ruleY + 77, width = 68, height = 94 }
    limited.display = widget("/Script/UMG.CanvasPanel", owner)
    limited.image = widget("/Script/UMG.Image", owner)
    limited.button = widget("/Script/UMG.Button", owner)
    limited.button:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
    limited.label = makeLabel(18, limited.width)
    limited.placement = put(root, limited.display, limited.x, limited.y, limited.width, limited.height, 9)
    put(limited.display, limited.image, 0, 0, limited.width, limited.height)
    put(limited.display, limited.label, 0, 0, limited.width, limited.height)
    put(limited.display, limited.button, 0, 0, limited.width, limited.height, 1)
    limited.banMark = widget("/Script/UMG.Border", owner)
    limited.banMark:SetBrushColor({ R = 0.58, G = 0.01, B = 0.045, A = 0.97 })
    local banText = makeLabel(16)
    banText:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 0.96, B = 0.87, A = 1 } })
    setText(banText, "BAN")
    limited.banMark:SetContent(banText)
    put(limited.display, limited.banMark, limited.width - 12, 0, 60, 32, 2)
    limited.banMark:SetVisibility(2)
    limited.display:SetVisibility(2)
    ruleRail.limited = limited
    screen.ruleRail = ruleRail

    local rulePanel = widget("/Script/UMG.CanvasPanel", owner)
    rulePanel:SetVisibility(2)
    put(root, rulePanel, 0, 0, 1920, 1080, 20)
    local ruleShade = widget("/Script/UMG.Border", owner)
    ruleShade:SetBrushColor({ R = 0.033, G = 0.008, B = 0.02, A = 0.76 })
    put(rulePanel, ruleShade, 0, 0, 1920, 1080)
    local ruleFrames = widget("/Script/UMG.CanvasPanel", owner)
    ruleFrames:SetVisibility(3)
    put(rulePanel, ruleFrames, 0, 0, 1920, 1080, 1)
    local ruleFallback = widget("/Script/UMG.CanvasPanel", owner)
    put(rulePanel, ruleFallback, 420, 390, 1080, 260, 2)
    local ruleBackground = widget("/Script/UMG.Border", owner)
    ruleBackground:SetBrushColor({ R = 0.083, G = 0.016, B = 0.038, A = 0.98 })
    put(ruleFallback, ruleBackground, 0, 0, 1080, 260)
    local ruleTitle = label(25, 27, 1030, 52, 34, ruleFallback)
    local ruleEffect = label(25, 100, 1030, 138, 28, ruleFallback)
    ruleEffect.AutoWrapText = true
    ruleEffect.WrapTextAt = 1030
    local ruleAccept = control(ruleAcceptBounds.x, ruleAcceptBounds.y, ruleAcceptBounds.width, ruleAcceptBounds.height)
    ruleAccept.placement:SetZOrder(21)
    ruleAccept.display:SetVisibility(2)
    screen.ruleReveal = { panel = rulePanel, shade = ruleShade, frameLayer = ruleFrames, fallback = ruleFallback,
        title = ruleTitle, effect = ruleEffect, accept = ruleAccept }

    local cardPanel = widget("/Script/UMG.SizeBox", owner)
    cardPanel:SetWidthOverride(1056)
    cardPanel:SetMinDesiredHeight(174)
    cardPanel:SetVisibility(2)
    local cardSlot = put(root, cardPanel, 0, -38, 1056, 174, 12)
    cardSlot:SetAnchors({ Minimum = { X = 0.5, Y = 1 }, Maximum = { X = 0.5, Y = 1 } })
    cardSlot:SetAlignment({ X = 0.5, Y = 1 })
    cardSlot:SetAutoSize(true)
    local cardFrame = widget("/Script/UMG.Overlay", owner)
    cardPanel:SetContent(cardFrame)
    local cardBacking = widget("/Script/UMG.Border", owner)
    cardBacking:SetBrushColor({ R = 0.043, G = 0.017, B = 0.034, A = 0.97 })
    local cardPanelBg = widget("/Script/UMG.Image", owner)
    cardPanelBg:SetVisibility(2)
    local cardContent = widget("/Script/UMG.VerticalBox", owner)
    for _, layer in ipairs({ cardBacking, cardPanelBg, cardContent }) do
        local slot = cardFrame:AddChildToOverlay(layer)
        slot:SetHorizontalAlignment(0)
        slot:SetVerticalAlignment(0)
        if layer == cardContent then slot:SetPadding({ Left = 46, Top = 22, Right = 46, Bottom = 24 }) end
    end
    local titleBand = widget("/Script/UMG.Overlay", owner)
    cardContent:AddChildToVerticalBox(titleBand):SetPadding({ Left = 86, Top = 0, Right = 86, Bottom = 10 })
    local titleBg = widget("/Script/UMG.Image", owner)
    titleBg:SetVisibility(2)
    local titleBgSlot = titleBand:AddChildToOverlay(titleBg)
    titleBgSlot:SetHorizontalAlignment(0)
    titleBgSlot:SetVerticalAlignment(0)
    local cardTitle = makeLabel(27)
    titleBand:AddChildToOverlay(cardTitle):SetHorizontalAlignment(0)
    local cardEffectText = makeLabel(27, 964)
    local cardDetail = makeLabel(25, 964)
    local cardGate = makeLabel(23, 964)
    for _, line in ipairs({ cardEffectText, cardDetail, cardGate }) do
        local slot = cardContent:AddChildToVerticalBox(line)
        slot:SetHorizontalAlignment(0)
        slot:SetPadding({ Left = 0, Top = line == cardGate and 9 or 3, Right = 0, Bottom = 0 })
    end
    screen.cardInfo = { panel = cardPanel, slot = cardSlot, background = cardPanelBg, ribbon = titleBg,
        title = cardTitle, effect = cardEffectText, detail = cardDetail, gate = cardGate }

    local offerRack = widget("/Script/UMG.CanvasPanel", owner)
    offerRack:SetVisibility(2)
    put(root, offerRack, 0, 0, 1920, 1080, 8)
    local offer = { rack = offerRack, entries = {} }
    local plank = widget("/Script/UMG.Border", owner)
    plank:SetBrushColor({ R = 0.038, G = 0.023, B = 0.027, A = 1 })
    plank:SetVisibility(3)
    offer.plank = put(offerRack, plank, 0, 0, 320, 13, 3)
    for index = 1, 8 do
        local art = widget("/Script/UMG.Image", owner)
        if originalWidgets then
            art:SetRenderTransformPivot({ X = 0.5, Y = 1 })
            art:SetRenderScale({ X = 3.5, Y = 1.25 })
        end
        local hit = widget("/Script/UMG.Button", owner)
        hit:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
        offer.entries[index] = { art = art, artSlot = put(offerRack, art, 0, 0, 1, 1, 2),
            hit = hit, hitSlot = put(offerRack, hit, 0, 0, 1, 1, 4) }
    end
    screen.offer = offer

    local infoPanel = widget("/Script/UMG.CanvasPanel", owner)
    infoPanel:SetVisibility(2)
    local infoSlot = put(root, infoPanel, 0, 0, drinkInfoWidth, drinkInfoHeight, 14)
    local infoBacking = widget("/Script/UMG.Border", owner)
    infoBacking:SetBrushColor({ R = 0.043, G = 0.017, B = 0.034, A = 0.97 })
    local infoBackground = widget("/Script/UMG.Image", owner)
    infoBackground:SetVisibility(2)
    for _, layer in ipairs({ infoBacking, infoBackground }) do
        local fill = infoPanel:AddChildToCanvas(layer)
        fill:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
        fill:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    end
    local infoRibbon = widget("/Script/UMG.Image", owner)
    infoRibbon:SetVisibility(2)
    put(infoPanel, infoRibbon, 35, 14, 362, 48, 1)
    local drinkName, drinkDegree, drinkReward = makeLabel(36), makeLabel(32), makeLabel(32)
    fitLabel(drinkName, infoPanel, 51, 16, 330, 45, 2)
    fitLabel(drinkDegree, infoPanel, 36, 68, 360, 43)
    fitLabel(drinkReward, infoPanel, 36, 114, 360, 45)
    screen.drinkInfo = { panel = infoPanel, slot = infoSlot, background = infoBackground, ribbon = infoRibbon,
        name = drinkName, degree = drinkDegree, reward = drinkReward }

    local boardLayer = widget("/Script/UMG.CanvasPanel", owner)
    boardLayer:SetVisibility(2)
    -- The original RunSkill frame at Z 2 is drawn in front of the board's UI.
    put(underFrame, boardLayer, 0, 0, 1920, 1080, 1)
    local boardHit = widget("/Script/UMG.Button", owner)
    boardHit:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
    boardHit:SetVisibility(2)
    screen.drunkBoard = { layer = boardLayer, hit = boardHit, hitSlot = put(boardLayer, boardHit, 0, 0, 1, 1),
        lanes = {}, bottles = {}, separators = {} }
    local function boardPart(child)
        local fit = widget("/Script/UMG.ScaleBox", owner)
        fit:SetStretch(2)
        fit:SetContent(child)
        fit:SetVisibility(2)
        return { widget = fit, slot = put(boardLayer, fit, 0, 0, 1, 1, 1), content = child }
    end
    local scoreVisual = originalWidgets and originalWidgets.scoreVisual
    for index = 1, 4 do
        local ok, score = pcall(scoreVisual)
        if not ok then
            if scoreVisual then
                log("Original board score unavailable: " .. tostring(score))
                scoreVisual = nil
            end
            local layout = widget("/Script/UMG.VerticalBox", owner)
            local heading, current, limit = makeLabel(), makeLabel(), makeLabel()
            local line = widget("/Script/UMG.Image", owner)
            local size = widget("/Script/UMG.SizeBox", owner)
            size:SetWidthOverride(144)
            size:SetHeightOverride(17)
            size:SetContent(line)
            for _, part in ipairs({ heading, current, size, limit }) do layout:AddChildToVerticalBox(part) end
            score = { layout = layout, heading = heading, current = current, limit = limit, line = line }
        end
        score.size = widget("/Script/UMG.SizeBox", owner)
        -- Keep the stock score layout at a fixed design size. Only the camera scales it.
        score.size:SetWidthOverride(scoreDesignWidth)
        score.size:SetHeightOverride(scoreDesignHeight)
        score.size:SetContent(score.layout)
        score.stain = boardPart(widget("/Script/UMG.Image", owner))
        score.visual = boardPart(score.size)
        score.soul = boardPart(widget("/Script/UMG.Image", owner))
        for key, size in pairs(scoreFonts) do
            local font = score[key].Font
            font.Size = size
            score[key]:SetFont(font)
        end
        score.fitHeading = fitBoardHeading(screen, score.heading)
        screen.drunkBoard.lanes[index] = score
    end
    for index = 1, 3 do
        local image = widget("/Script/UMG.Image", owner)
        image:SetVisibility(2)
        screen.drunkBoard.separators[index] = { widget = image, slot = put(boardLayer, image, 0, 0, 1, 1, 1) }
    end
    for index = 1, 8 do
        local hit = widget("/Script/UMG.Button", owner)
        hit:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
        hit:SetVisibility(2)
        local image = widget("/Script/UMG.Image", owner)
        image:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
        screen.drunkBoard.bottles[index] = { art = boardPart(image),
            hit = hit, hitSlot = put(boardLayer, hit, 0, 0, 1, 1, 2) }
    end

    local diceBackdrop = widget("/Script/UMG.Border", owner)
    diceBackdrop:SetBrushColor({ R = 0.054, G = 0.015, B = 0.034, A = 0.96 })
    diceBackdrop:SetVisibility(2)
    put(root, diceBackdrop, 582, 388, 756, 304, 5)
    local diceBackground = widget("/Script/UMG.Image", owner)
    diceBackground:SetVisibility(2)
    put(root, diceBackground, 582, 388, 756, 304, 6)
    local diceTitle, titleSlot = label(636, 423, 648, 38, 29)
    diceTitle:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 } })
    titleSlot:SetZOrder(8)
    local diceFace, faceSlot = label(864, 475, 192, 89, 60)
    faceSlot:SetZOrder(8)
    local faceDigits, digits = digitRow(widget, owner, 47, 84, 2)
    local faceDigitsSlot = put(root, faceDigits, 960, 479, 1, 1, 8)
    faceDigitsSlot:SetAutoSize(true)
    faceDigitsSlot:SetAlignment({ X = 0.5, Y = 0 })
    local diceStatus, statusSlot = label(696, 618, 528, 34, 22)
    statusSlot:SetZOrder(8)
    local diceOthers = {}
    for index = 1, 3 do
        local y = 466 + (index - 1) * 44
        local name, nameSlot = label(1088, y + 5, 88, 29, 22)
        local score, scoreSlot = label(1178, y + 5, 112, 29, 22)
        local number, scoreDigits = digitRow(widget, owner, 19, 34, 2)
        local slot = put(root, number, 1234, y + 13, 1, 1, 8)
        slot:SetAutoSize(true)
        slot:SetAlignment({ X = 0.5, Y = 0 })
        nameSlot:SetZOrder(8)
        scoreSlot:SetZOrder(8)
        diceOthers[index] = { name = name, score = score, number = number, digits = scoreDigits,
            nameSlot = nameSlot, digitSlot = slot }
    end
    screen.dice = { backdrop = diceBackdrop, background = diceBackground,
        title = diceTitle, face = diceFace, faceDigits = faceDigits, digits = digits, status = diceStatus, others = diceOthers,
        primary = control(828, 606, 264, 57), secondary = control(980, 606, 264, 57) }
    for _, action in ipairs({ screen.dice.primary, screen.dice.secondary }) do
        local font = action.label.Font
        font.Size = 22
        action.label:SetFont(font)
        fit.track(action.label, action.width - 28, 0)
        action.placement:SetZOrder(9)
    end
    local soulLayer = widget("/Script/UMG.CanvasPanel", owner)
    soulLayer:SetVisibility(2)
    put(root, soulLayer, 0, 0, 1920, 1080, 9)
    local soulBacking = widget("/Script/UMG.Border", owner)
    soulBacking:SetBrushColor({ R = 0.054, G = 0.015, B = 0.034, A = 0.96 })
    soulBacking:SetVisibility(3)
    local soulBackground = widget("/Script/UMG.Image", owner)
    soulBackground:SetVisibility(2)
    local backingSlot=put(soulLayer, soulBacking, 582, 698, 756, 198)
    local backgroundSlot=put(soulLayer, soulBackground, 582, 698, 756, 198)
    local souls = { backingSlot=backingSlot,backgroundSlot=backgroundSlot,layer = soulLayer, background = soulBackground, choices = {}, icons = {},
        skip = control(828, 905, 264, 52, nil, soulLayer) }
    for index = 1, 5 do
        local x = 603 + (index - 1) * 239
        local option = control(x, 701, 236, 192, "soul", soulLayer)
        souls.choices[index] = option
        local icon = widget("/Script/UMG.Image", owner)
        icon:SetVisibility(2)
        local iconSlot=put(soulLayer, icon, x + 43, 704, 150, 150, 1)
        local caption = makeLabel(23)
        caption:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 0.95, B = 0.83, A = 1 } })
        local captionSlot=fitLabel(caption, soulLayer, x + 6, 854, 224, 36, 2)
        local mark=widget("/Script/UMG.Image",owner)
        mark:SetVisibility(2)
        local markSlot=put(soulLayer,mark,480+(index-1)*239,706,52,50,3)
        souls.icons[index] = { widget = icon, caption = caption,mark=mark,markSlot=markSlot,iconSlot=iconSlot,captionSlot=captionSlot }
    end
    screen.dice.souls = souls
    screen.buildDuel=function()
        local d={items={},buttons={}}
        d.layer=widget("/Script/UMG.CanvasPanel",owner)
        put(root,d.layer,0,0,1920,1080,10)
        local function image(x,y,w,h,z,texture)
            local item=widget("/Script/UMG.Image",owner)
            if texture then item:SetBrushFromTexture(texture,false) end
            item:SetVisibility(texture and 3 or 2)
            local slot=put(d.layer,item,x,y,w,h,z)
            return item,slot
        end
        local function text(size,x,y,w,h)
            local label=makeLabel(size)
            local slot=fitLabel(label,d.layer,x,y,w,h,4)
            return label,slot
        end
        local function art(folder,name)
            return locateAsset("/Game/Bacchus/Art/UI/Daialogue/"..folder.."_psd/"..folder.."_"..name,valid)
        end
        d.green=art("Bacchus_GUI_01_DaialogueBASE-01","DialogueBox_Obi")
        d.pink=art("Bacchus_GUI_01_DaialogueBASE-02","Fam_Obi")
        d.moneyTexture=art("Bacchus_GUI_08_Money","Money_obi")
        d.money,d.moneySlot=image(74,40,320,76,1,d.moneyTexture)
        d.balance,d.balanceSlot=text(35,94,45,210,64)
        d.title,d.titleSlot=text(31,450,488,1020,88)
        d.handCountBg=image(46,974,330,60,2,d.green)
        d.handCount=text(23,56,977,310,54)
        if d.green then d.handCount:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor={R=.03,G=.01,B=.02,A=1}}) end
        d.handInfo=text(23,280,815,1360,70)
        d.handCards={}
        function d.addHandCard()
            local c={}
            c.face,c.faceSlot=image(0,0,1,1,2)
            c.name,c.nameSlot=text(22,0,0,1,1)
            c.hit=control(0,0,1,1,"soul",d.layer)
            c.hit.placement:SetZOrder(6)
            d.handCards[#d.handCards+1]=c
            return c
        end
        d.shade=widget("/Script/UMG.Border",owner)
        d.shade:SetBrushColor({R=0,G=0,B=0,A=.61})
        d.shade:SetVisibility(3)
        put(d.layer,d.shade,0,0,1920,1080,-1)
        for i=1,3 do
            local item={art={}}
            item.bg,item.bgSlot=image(0,0,1,1,0,matchUI.detailBackground(valid))
            item.mark,item.markSlot=image(0,0,1,1,5,locateAsset("/Game/Bacchus/Art/UI/MainGame/BeforeStart/T_CardCheck",valid))
            item.rail,item.railSlot=image(0,0,1,1,1)
            item.kind,item.kindSlot=text(25,0,0,1,1)
            item.name,item.nameSlot=text(30,0,0,1,1)
            item.reward,item.rewardSlot=text(24,0,0,1,1)
            item.detail,item.detailSlot=text(25,0,0,1,1)
            item.detail:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor={R=1,G=.13,B=.37,A=1}})
            for k=1,3 do
                local art={}
                art.image,art.slot=image(0,0,1,1,2)
                art.name,art.nameSlot=text(24,0,0,1,1)
                art.degree,art.degreeSlot=text(32,0,0,1,1)
                art.degree:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor={R=1,G=.035,B=.23,A=1}})
                if i==1 then
                    art.number,art.digits=digitRow(widget,owner,36,64,3)
                    local slot=put(d.layer,art.number,960+(k-2)*116,264,1,1,4)
                    slot:SetAutoSize(true)
                    slot:SetAlignment({X=.5,Y=0})
                    art.number:SetVisibility(2)
                end
                item.art[k]=art
            end
            d.items[i]=item
            d.buttons[i]=control(0,0,1,1,"soul",d.layer)
            d.buttons[i].placement:SetZOrder(6)
        end
        d.accept=control(635,926,280,62,nil,d.layer)
        d.change=control(984,926,340,62,nil,d.layer)
        d.buttons[4],d.buttons[5]=d.accept,d.change
        local page=widget("/Script/UMG.CanvasPanel",owner)
        put(d.layer,page,0,0,1920,1080,7)
        page:SetVisibility(2)
        d.reviewPage=page
        if originalWidgets and originalWidgets.duelHand and screen.duelHand then
            local mirror=widget("/Script/UMG.CanvasPanel",owner)
            put(page,mirror,0,0,1920,1080,-1)
            mirror:SetRenderScale({X=-1,Y=1})
            mirror:SetVisibility(3)
            local ok,left=pcall(originalWidgets.duelHand,mirror)
            if ok and valid(left) then d.leftHand=left;left:SetVisibility(3) end
        end
        local normal="Bacchus_GUI_06_HandUI_OK-Cancel-01_normal"
        local focus="Bacchus_GUI_06_HandUI_OK-Cancel-02_Focus"
        local function ribbon(right,x,y,w,h)
            local suffix=right and "1W_Dup_1" or "2W_Dup_0"
            local strip=widget("/Script/UMG.Image",owner)
            put(page,strip,x,y,w,h,0)
            local b=control(x,y,w,h,"soul",page)
            b.angle=right and -4 or 4
            strip:SetRenderTransformAngle(b.angle)
            b.display:SetRenderTransformAngle(b.angle)
            b.strip=strip
            b.normal=art(normal,"Hand_normal_obi_"..suffix)
            b.focus=art(focus,"Hand_focus_obi_"..suffix)
            b.placement:SetZOrder(3)
            return b
        end
        d.menuAccept=ribbon(true,1520,815,440,90)
        -- Keep the refresh control fully inside the lower action row.
        d.menuChange=ribbon(false,40,815,440,90)
        d.buttons[6],d.buttons[7]=d.menuAccept,d.menuChange
        local function caption(size,x,y,w,h)
            local t=makeLabel(size)
            fitLabel(t,page,x,y,w,h,2)
            t:SetRenderTransformAngle(4)
            return t
        end
        -- Follow the ribbon's 4-degree slope, with separate bounds for text, coin and price.
        d.changeLabel=caption(34,92,826,140,54)
        setText(d.changeLabel,"Change")
        d.price=caption(34,300,839,120,54)
        d.price:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor={R=.018,G=.008,B=.016,A=1}})
        local coin=art(normal,"Hand_money_coin")
        d.rewardCoin,d.rewardCoinSlot=image(1165,791,78,78,3,coin)
        d.rewardCoin:SetVisibility(2)
        d.hasCoin=coin~=nil
        local icon=widget("/Script/UMG.Image",owner)
        if coin then icon:SetBrushFromTexture(coin,false) end
        d.refreshCoinSlot=put(page,icon,237,833,54,54,2)
        icon:SetVisibility(coin and 3 or 2)
        screen.duelPanel=d
        return d
    end
    local vote = button(264, 60)
    vote.x, vote.y, vote.width, vote.height = 1550, 949, 264, 60
    vote.display = vote.widget
    vote.display:SetVisibility(2)
    put(canvas, vote.display, 1550, 949, 264, 60, 60)
    screen.movieVote = vote

    -- Sibling of the match HUD so card cut-ins cannot hide the countdown.
    -- Keep clear of the 145px frame, reconnect banner and right-hand buttons.
    local timer = widget("/Script/UMG.CanvasPanel", owner)
    timer:SetVisibility(2)
    local timerCenter = 1684
    local timerSlot = put(canvas, timer, timerCenter - 47, 164, 94, 74, 61)
    local number, digits = digitRow(widget, owner, 41, 73, 2)
    local numberSlot = put(timer, number, 47, 0, 1, 1, 1)
    numberSlot:SetAutoSize(true)
    numberSlot:SetAlignment({ X = 0.5, Y = 0 })
    local timerText = makeLabel(46)
    fitLabel(timerText, timer, 0, 0, 94, 74, 1)
    screen.timer = { layer = timer, text = timerText, slot = timerSlot, digits = digits }

    for seat = 1, 4 do
        local art = widget("/Script/UMG.Image", owner)
        art:SetVisibility(4)
        art:SetRenderTransformPivot({ X = 0.5, Y = 1 })
        local artSlot = put(underFrame, art, 0, 0, 1, 1, 0)
        local motion = widget("/Script/UMG.Image", owner)
        motion:SetVisibility(2)
        motion:SetRenderTransformPivot({ X = 0.5, Y = 1 })
        local motionSlot = put(underFrame, motion, 0, 0, 1, 1, 0)
        local nameFit = widget("/Script/UMG.ScaleBox", owner)
        nameFit:SetStretch(2)
        nameFit:SetVisibility(2)
        local nameSlot = put(underFrame, nameFit, 0, 0, 1, 1, 2)
        local name = makeLabel(36)
        local nameFont = name.Font
        if nameFont.OutlineSettings then
            nameFont.OutlineSettings.OutlineSize = 3
            nameFont.OutlineSettings.OutlineColor = { R = 0.05, G = 0.01, B = 0.04, A = 1 }
            name:SetFont(nameFont)
        end
        local ruleMark = nameWithRuleMark(screen, name)
        nameFit:SetContent(ruleMark.row)
        local played = widget("/Script/UMG.CanvasPanel", owner)
        played:SetVisibility(2)
        local playedSlot = put(root, played, 0, 0, 1, 1, 8)
        -- Transparent mouse surface for UMG when native click capture is unavailable.
        local target = control(0, 0, 1, 1, "portrait")
        target.display:SetRenderOpacity(0)
        target.display:SetVisibility(2)
        target.placement:SetZOrder(-1)
        screen.seats[seat] = { art = art, artSlot = artSlot, motion = motion, motionSlot = motionSlot,
            name = name, nameFit = nameFit, nameSlot = nameSlot, ruleMark = ruleMark, nameHeight = nameFont.Size,
            played = played, playedSlot = playedSlot, playedCards = {}, target = target }
    end

    screen.cardFrame = widget("/Script/UMG.Image", owner)
    screen.cardFrame:SetVisibility(2)
    screen.cardFrameSlot = put(shell, screen.cardFrame, 0, 0, 1920, 1080, 2)
    for index = 1, 8 do
        local cup = control(0, 0, 108, 136, "glass")
        cup.placement:SetZOrder(2)
        cup.button:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
        local image = widget("/Script/UMG.Image", owner)
        image:SetVisibility(4)
        local size = widget("/Script/UMG.SizeBox", owner)
        size:SetVisibility(4)
        size:SetWidthOverride(74)
        size:SetHeightOverride(91)
        size:SetContent(image)
        local imageSlot = cup.display:AddChildToOverlay(size)
        imageSlot:SetHorizontalAlignment(2)
        imageSlot:SetVerticalAlignment(1)
        cup.label.Slot:SetVerticalAlignment(1)
        cup.label.Slot:SetPadding({ Left = 0, Top = -66, Right = 0, Bottom = 0 })
        local numberFont = cup.label.Font
        if numberFont.OutlineSettings then
            numberFont.OutlineSettings.OutlineSize = 4
            numberFont.OutlineSettings.OutlineColor = { R = 0.14, G = 0.06, B = 0.04, A = 1 }
        end
        cup.label:SetFont(numberFont)
        cup.label:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 0.96, B = 0.70, A = 1 } })
        cup.image, cup.imageSize = image, size
        if originalWidgets and originalWidgets.glassQuestion and not screen.questionFailed then
            local ok, material = pcall(originalWidgets.glassQuestion)
            if ok and valid(material) then
                local glyph = widget("/Script/UMG.Image", owner)
                glyph:SetBrushFromMaterial(material)
                glyph:SetVisibility(2)
                local layer = widget("/Script/UMG.CanvasPanel", owner)
                layer:SetVisibility(3)
                local slot = cup.display:AddChildToOverlay(layer)
                slot:SetHorizontalAlignment(0)
                slot:SetVerticalAlignment(0)
                cup.question = { material = material, size = glyph, slot = put(layer, glyph, 0, 0, 1, 1) }
                if index == 1 then log("Original T2DA_Number glass glyphs 10/21 mounted") end
            else
                screen.questionFailed = true
                log("Glass question texture unavailable: " .. tostring(material))
            end
        end
        if not cup.question and originalWidgets and originalWidgets.glassLabel and not screen.glassLabelFailed then
            local ok, native = pcall(originalWidgets.glassLabel)
            if ok and valid(native) then
                -- BP_Glass renders WB_GlassLabel on its 480 by 240 widget component.
                local canvas = widget("/Script/UMG.SizeBox", owner)
                canvas:SetWidthOverride(480)
                canvas:SetHeightOverride(240)
                canvas:SetContent(native)
                local fit = widget("/Script/UMG.ScaleBox", owner)
                fit:SetStretch(2)
                fit:SetContent(canvas)
                fit:SetVisibility(2)
                local layer = widget("/Script/UMG.CanvasPanel", owner)
                layer:SetVisibility(3)
                local slot = cup.display:AddChildToOverlay(layer)
                slot:SetHorizontalAlignment(0)
                slot:SetVerticalAlignment(0)
                cup.question = { widget = native, size = fit, slot = put(layer, fit, 0, 0, 1, 1) }
                if index == 1 then log("Original WB_GlassLabel mounted on the multiplayer cups") end
            else
                screen.glassLabelFailed = true
                log("Original glass label unavailable: " .. tostring(native))
            end
        end
        local number, digits = digitRow(widget, owner, 23, 40)
        cup.numberSlot = cup.display:AddChildToOverlay(number)
        cup.numberSlot:SetHorizontalAlignment(2)
        cup.digits = digits
        screen.cups[index] = cup
    end
    screen.cupEffects = {}
    screen.cupEffectAssets = widget("/Script/UMG.CanvasPanel", owner)
    screen.cupEffectAssets:SetVisibility(2)
    put(root, screen.cupEffectAssets, 0, 0, 1, 1)
    for index = 1, 7 do
        local art = widget("/Script/UMG.Image", owner)
        art:SetVisibility(2)
        screen.cupEffects[index] = { art = art, slot = put(root, art, 0, 0, 1, 1, 3) }
    end
    for index = 1, 14 do
        local row = (index - 1) // 7
        local column = (index - 1) % 7
        local card = control(150 + column * 88, 883 - row * 123, 90, 122, "card")
        card.placement:SetZOrder(4)
        card.allowHover = true
        screen.cards[index] = card
    end
    if originalWidgets and originalWidgets.duelHand then
        local ok, hand, layout = pcall(originalWidgets.duelHand, root)
        if ok and valid(hand) then
            screen.duelHand, screen.duelHandLayout = hand, layout
        else log("Original selection glove unavailable: " .. tostring(hand)) end
    end
    if originalWidgets then
        screen.confirm = control(1450, 654, 470, 84, "duel")
        screen.confirm.placement:SetZOrder(5)
    else screen.confirm = control(823, 940, 274, 52) end
    screen.cancel = control(1540, 785, 264, 57)
    screen.useCard = control(1540, 714, 264, 57)
    screen.cancel.placement:SetZOrder(12)
    screen.useCard.placement:SetZOrder(12)
    -- Match input owns activation. Keep both stock layouts outside the camera sway.
    local menu = {}
    screen.matchMenu = menu
    local hasKey, key = pcall(originalWidgets and originalWidgets.menuButton)
    if hasKey then
        menu.key, menu.nativeKey = key, true
        key.x, key.y, key.width, key.height = 156, 150, 180, 64
        key.placement = put(shell, key.display, key.x, key.y, key.width, key.height, 13)
    else
        if originalWidgets and originalWidgets.menuButton then log("Original Esc button unavailable: " .. tostring(key)) end
        menu.key = control(156, 150, 180, 64, nil, shell)
        menu.key.placement:SetZOrder(13)
        setText(menu.key.label, "Esc")
    end
    menu.key.display:SetVisibility(2)
    menu.layer = widget("/Script/UMG.CanvasPanel", owner)
    menu.layer:SetVisibility(2)
    put(shell, menu.layer, 0, 0, 1920, 1080, 70)
    local hasMenu, native = pcall(originalWidgets and originalWidgets.matchMenu)
    if hasMenu then
        menu.native = native
        native.layout:SetVisibility(3)
        put(menu.layer, native.layout, 0, 0, 1920, 1080, 1)
    else
        if originalWidgets and originalWidgets.matchMenu then log("Original game menu unavailable: " .. tostring(native)) end
        local title = makeLabel(36)
        setText(title, "Match Menu")
        fitLabel(title, menu.layer, 300, 466, 580, 70, 2)
    end
    -- This input shield also catches clicks outside the two match actions.
    local shield = widget("/Script/UMG.Border", owner)
    shield:SetBrushColor({ R = 0.024, G = 0.009, B = 0.022, A = hasMenu and 0 or 0.93 })
    shield:SetVisibility(0)
    put(menu.layer, shield, 0, 0, 1920, 1080, 0)
    local note = makeLabel(28)
    setText(note, "The match is still running. The timer won't pause.")
    fitLabel(note, menu.layer, 480, 175, 960, 60, 3)
    menu.warning = makeLabel(23)
    menu.warning:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 0.78, B = 0.57, A = 1 } })
    fitLabel(menu.warning, menu.layer, 940, 670, 680, 50, 3)
    menu.back = control(1040, 422, 480, 72, nil, menu.layer)
    menu.quit = control(1040, 540, 480, 72, nil, menu.layer)
    for _, item in ipairs({ menu.back, menu.quit }) do item.placement:SetZOrder(4) end
    setText(menu.back.label, "Resume Match")
    setText(menu.quit.label, "Leave Match")
    -- Absolute hit testing is used in the original game window, so a full-screen
    -- UMG background alone would not prevent a card or a glass from being clicked.
    screen.clicked = function(item)
        if menu.blocked and item ~= menu.key and item ~= menu.back and item ~= menu.quit then return false end
        return clicked(item)
    end
    screen.reconnectText = makeLabel(26)
    fitLabel(screen.reconnectText, shell, 342, 107, 938, 48, 8)
    screen.reconnectText:SetVisibility(2)
    screen.reconnectCopy = control(1300, 107, 282, 50, nil, shell)
    screen.reconnectCopy.placement:SetZOrder(8)
    screen.reconnectCopy.display:SetVisibility(2)
    screen.status = control(timerCenter - 78, 252, 156, 55, nil, shell)
    screen.status.placement:SetZOrder(4)
    local inspection, inspectionSlot = label(0, 0, 240, 38, 26)
    local inspectionFont = inspection.Font
    if inspectionFont.OutlineSettings then
        inspectionFont.OutlineSettings.OutlineSize = 3
        inspectionFont.OutlineSettings.OutlineColor = { R = 0.10, G = 0.04, B = 0.03, A = 1 }
    end
    inspection:SetFont(inspectionFont)
    inspection:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = { R = 1, G = 0.96, B = 0.70, A = 1 } })
    inspection:SetVisibility(2)
    inspectionSlot:SetZOrder(5)
    screen.inspection, screen.inspectionSlot = inspection, inspectionSlot
    local discardBanner = widget("/Script/UMG.CanvasPanel", owner)
    discardBanner:SetVisibility(2)
    put(root, discardBanner, 514, 691, 892, 94, 6)
    local discardBg = widget("/Script/UMG.Image", owner)
    discardBg:SetVisibility(2)
    put(discardBanner, discardBg, 0, 0, 892, 94)
    local discardText = label(32, 22, 828, 47, 30, discardBanner)
    local discardPrev = control(315, 761, 178, 48)
    local discardNext = control(1427, 761, 178, 48)
    discardPrev.placement:SetZOrder(6)
    discardNext.placement:SetZOrder(6)
    screen.discard = { banner = discardBanner, background = discardBg, text = discardText,
        prev = discardPrev, next = discardNext, page = 1, marked = {} }
    local statusFont = screen.status.label.Font
    statusFont.Size = 24
    screen.status.label:SetFont(statusFont)
    fit.track(screen.status.label, screen.status.width - 28, 0)
    screen.choices = { screen.cancel, screen.useCard, screen.confirm, screen.status, discardPrev, discardNext }

    shell:SetVisibility(2)
    local slot = canvas:AddChildToCanvas(shell)
    slot:SetAnchors({ Minimum = { X = 0.0, Y = 0.0 }, Maximum = { X = 1.0, Y = 1.0 } })
    slot:SetOffsets({ Left = 0.0, Top = 0.0, Right = 0.0, Bottom = 0.0 })
    slot:SetZOrder(40)
    return screen
end

local function hide(item)
    item.display:SetVisibility(2)
    item.held = false
    item.fired = false
    item.run = nil
end

local function show(item, text, run)
    item.display:SetVisibility(0)
    item.button:SetIsEnabled(item.allowHover or run ~= nil)
    item.run = run
    setText(item.label, text)
end

local function menuStats(native, view)
    local speed = view.settings.speed == "fast" and "Fast Mode" or "Normal Mode"
    local round = view.round and view.round > 0 and ("Round %d"):format(view.round) or "Getting ready"
    setText(native.title, ("%s  ·  %s  ·  %s"):format(view.settings.mode == "duel" and "Femme Mode" or view.settings.mode == "drunk" and "Drunkard Mode" or "Guest Mode", speed, round))
    local own
    for _, player in ipairs(view.players) do
        if player.id == view.selfId then own = player; break end
    end
    for field, label in pairs(native.values) do
        setText(label, tostring(own and own[field] or "—"))
    end
end

-- Run before any gameplay callbacks, including the early settlement and movie paths.
function matchUI.updateMenu(screen, view, escape, serverAuthority)
    local m = screen.matchMenu
    local enabled = view.phase ~= "ended" and not screen.movie
    local wasOpen = m.open
    local quit = false
    -- Include the frame above and to the left so a cursor entering at the
    -- viewport corner can reach the button without it disappearing en route.
    local p, key = screen.pointer, m.key
    local corner = p and p.x >= 0 and p.y >= 0 and p.x < key.x + key.width + 14 and
        p.y < key.y + key.height + 4
    if not enabled then
        m.open = false
        local result = screen.roundResult
        quit = escape and view.phase == "ended" and result.view == view
            and result.panel:IsVisible() and result.ok.run ~= nil or false
    elseif escape then
        if m.open then m.open = false
        elseif screen.ruleReveal.help and screen.ruleReveal.accept.run then screen.ruleReveal.accept.run()
        elseif screen.statusView then screen.statusView, screen.redraw = nil, true
        elseif screen.swapping or screen.targetCard then
            screen.swapping, screen.swapUid, screen.targetCard, screen.redraw = nil, nil, nil, true
        elseif next(screen.pendingCups) and not screen.cupConfirmation and not screen.waiting then
            screen.pendingCups, screen.redraw = {}, true
        else m.open = true end
    elseif m.open then
        if screen.clicked(m.back) then m.open = false
        elseif screen.clicked(m.quit) then m.open, quit = false, true end
    elseif (corner or matchUI.hit(key, screen.filteredClick)) and screen.clicked(key) then
        m.open = true
    end
    local visible = enabled and not m.open and corner or false
    if m.visible ~= visible then
        m.visible = visible
        key.display:SetVisibility(visible and 0 or 2)
        if not visible then key.held, key.fired = false, false end
    end
    m.blocked = wasOpen or m.open or escape
    if m.blocked then screen.filteredClick, screen.pointer = nil, nil end
    if m.open ~= wasOpen then
        if m.open then
            setText(m.warning, not serverAuthority and view.hostId == view.selfId and "The room closes if the host leaves." or
                "If you leave, you can't rejoin this match.")
        end
        m.layer:SetVisibility(m.open and 4 or 2)
        m.back.held, m.back.fired, m.quit.held, m.quit.fired = false, false, false, false
        m.view = nil
    end
    if m.open and m.native and m.view ~= view then
        menuStats(m.native, view)
        m.view = view
    end
    return quit
end

function matchUI.turnTimer(screen, seconds)
    local timer = screen.timer
    if timer.seconds == seconds then return end
    timer.seconds = seconds
    timer.layer:SetVisibility(seconds and 3 or 2)
    if seconds then
        local ink = seconds <= 10 and { R = 1, G = 0.12, B = 0.15, A = 1 } or
            { R = 1, G = 0.91, B = 0.75, A = 1 }
        for _, part in ipairs(timer.digits) do part.image:SetColorAndOpacity(ink) end
        local textured = drawDigits(screen, timer.digits, seconds)
        timer.text:SetVisibility(textured and 2 or 3)
        if not textured then
            setText(timer.text, tostring(seconds))
            timer.text:SetColorAndOpacity({ ColorUseRule = 0, SpecifiedColor = ink })
        end
    end
end

function matchUI.reconnect(screen, notice, canCopy, copyCode)
    if screen.reconnectNotice ~= notice then
        screen.reconnectNotice = notice
        screen.reconnectText:SetVisibility(notice and 3 or 2)
        if notice then setText(screen.reconnectText, notice) end
        if notice and canCopy then
            show(screen.reconnectCopy, "Copy Room Code", copyCode)
        else
            hide(screen.reconnectCopy)
            screen.copiedUntil = nil
        end
    end
    local copy = screen.reconnectCopy
    if copy.run and screen.clicked(copy) then
        screen.copiedUntil = os.time() + 2
        screen.copyStatus = copy.run() and "Copied" or "Copy failed"
    end
    if screen.copiedUntil then
        if os.time() >= screen.copiedUntil then screen.copiedUntil = nil end
        setText(copy.label, screen.copiedUntil and screen.copyStatus or "Copy Room Code")
    end
end

local function ruleAnimation(rules)
    local types = {}
    for _, rule in ipairs(rules) do types[#types + 1] = ruleCutInType[rule.key] or 2 end
    table.sort(types)
    local clip = "PF_FAM_TRICK_TYPE-" .. ruleCutInName[types[1]]
    if types[2] then return "DOUBLE/" .. clip .. "-" .. ruleCutInName[types[2]] end
    return clip
end

local function clearRuleAnimation(reveal)
    if reveal.frame then reveal.frame:SetVisibility(2) end
    reveal.frames, reveal.frame = nil, nil
end

local function prepareFlipbook(screen, path, bindFrame)
    local clip = locateAsset(path, screen.valid)
    if not clip then return {}, 0 end
    local duration, count = clip:GetTotalDuration(), clip:GetNumFrames()
    if duration <= 0 or count <= 0 then return {}, 0 end
    local frames, bindings = {}, {}
    for index = 1, count do
        local key = clip:GetKeyFrameIndexAtTime((index - 0.5) * duration / count, true)
        if bindings[key] == nil then
            local sprite = clip:GetSpriteAtFrame(key)
            local texture = screen.valid(sprite) and sprite.BakedSourceTexture
            bindings[key] = screen.valid(texture) and bindFrame(texture) or false
        end
        frames[index] = bindings[key]
    end
    return frames, duration
end

local function loadRuleAnimation(screen, name)
    local reveal = screen.ruleReveal
    local clip = reveal.clip
    if clip and clip.name == name then return clip.frames, clip.duration end
    reveal.clip = nil
    reveal.frameLayer:ClearChildren()
    local frames, duration = prepareFlipbook(screen, famRulesAnimation .. name, function(texture)
        local art = screen.widget("/Script/UMG.Image", screen.owner)
        art:SetBrushFromTexture(texture, true)
        local fit = screen.widget("/Script/UMG.ScaleBox", screen.owner)
        fit:SetStretch(2)
        fit:SetContent(art)
        fit:SetVisibility(2)
        put(reveal.frameLayer, fit, 0, 0, 1920, 1080)
        return fit
    end)
    if duration > 0 then reveal.clip = { name = name, frames = frames, duration = duration } end
    return frames, duration
end

local function drawRuleDialog(screen, rules)
    local reveal = screen.ruleReveal
    local names, effects = {}, {}
    for index, rule in ipairs(rules) do
        names[index] = rule.name
        effects[index] = #rules > 1 and (rule.name .. ": " .. rule.description) or rule.description
    end
    local title, description = table.concat(names, "  "), table.concat(effects, "\n")
    if reveal.frames then clearRuleAnimation(reveal) end
    local pending
    local native = reveal.native
    if screen.originalWidgets and screen.originalWidgets.ruleVisual then
        local ok, reason = pcall(function()
            if not native then
                pending = screen.originalWidgets.ruleVisual()
                put(reveal.panel, pending.widget, 0, 0, 1920, 1080, 3)
                local styled, message = pcall(function()
                    reveal.accept.button:SetStyle(pending.buttonStyle)
                    reveal.accept.label:SetFont(pending.buttonFont)
                end)
                if not styled then screen.log("Original Fam rule button style unavailable: " .. tostring(message)) end
                native = pending
            end
            native.reveal(rules)
            reveal.native = native
        end)
        if not ok then
            if pending then pending.widget:RemoveFromParent()
            elseif native then native.widget:SetVisibility(2) end
            native = nil
            screen.log("Original Fam rule dialogue unavailable: " .. tostring(reason))
        else
            screen.log("Original Fam rule dialogue shown: " .. title)
        end
    end
    reveal.shade:SetVisibility(native and 2 or 3)
    reveal.fallback:SetVisibility(native and 2 or 3)
    if not native then
        setText(reveal.title, "Femme's Deception:  " .. title)
        setText(reveal.effect, description)
    end
    return native
end

local function ruleClickSound(screen)
    local play = screen.originalWidgets and screen.originalWidgets.rewardSound
    if play then pcall(play, "ClickButton") end
end

local function closeRuleHelp(screen)
    local reveal = screen.ruleReveal
    if not reveal.help then return end
    reveal.help = nil
    reveal.panel:SetVisibility(2)
    hide(reveal.accept)
    screen.redraw = true
end

local function showRuleReveal(screen, view, now)
    local reveal = screen.ruleReveal
    local rules = view.rules
    local help = reveal.help
    if help then
        local rule = rules[help.index]
        if help.round == view.round and help.phase == view.phase and view.kind ~= "penalty" and rule and
            rule.key == help.key then
            reveal.panel:SetVisibility(4)
            local detail = statusIcons.ruleHelp(rule, view, screen.markSeat)
            if not help.drawn or help.description ~= detail.description then
                local native = drawRuleDialog(screen, { detail })
                local bounds = native and native.closeBounds or ruleAcceptBounds
                moveControl(reveal.accept, bounds.x, math.max(bounds.y, 708), bounds.width, bounds.height)
                help.drawn, help.description = true, detail.description
            end
            show(reveal.accept, "OK", function()
                ruleClickSound(screen)
                closeRuleHelp(screen)
            end)
            return true
        end
        closeRuleHelp(screen)
    end
    -- Only the post-review snapshot carries the final rule after a possible reroll.
    local duelCutIn = view.settings.mode=="duel" and view.phase=="choose-menu"
    local active = (duelCutIn or view.phase == "act") and view.kind ~= "penalty" and #rules > 0 and not screen.dice.roll
    if not active or reveal.acceptedRound == view.round then
        if reveal.movie then pcall(reveal.movie, true); reveal.movie = nil end
        if reveal.frames then clearRuleAnimation(reveal) end
        reveal.panel:SetVisibility(2)
        hide(reveal.accept)
        return false
    end

    reveal.panel:SetVisibility(4)
    if reveal.round ~= view.round then
        reveal.round, reveal.started = view.round, now
        if reveal.frames then clearRuleAnimation(reveal) end
        reveal.duration = 0
        if screen.originalWidgets and screen.originalWidgets.ruleVisual then
            local animationName = ruleAnimation(rules)
            screen.log(("Fam rule reveal · round %d · %s"):format(view.round, animationName))
            local ok, frames, duration = pcall(loadRuleAnimation, screen, animationName)
            if ok then
                reveal.frames, reveal.duration = frames, duration
                local play = screen.originalWidgets.rewardSound
                if duration > 0 and play then
                    local single = { "Bottle", "Rule", "Card" }
                    local level = view.settings and (view.settings.mode ~= "duel" and 5 or view.settings.stage) or 1
                    local sound = rules[2] and (level >= 4 and "Combo2" or "Combo1") or single[ruleCutInType[rules[1].key] or 2]
                    pcall(play, "FemmeTrick_" .. sound)
                end
            else
                clearRuleAnimation(reveal)
                screen.log("Original Fam rule cut-in unavailable: " .. tostring(frames))
            end
            if reveal.duration == 0 and screen.originalWidgets.ruleFallback then
                clearRuleAnimation(reveal)
                local opened, movie = pcall(screen.originalWidgets.ruleFallback)
                if opened then reveal.movie = movie end
            end
            reveal.started = os.clock()
        end
        reveal.shade:SetVisibility(3)
        reveal.fallback:SetVisibility(2)
        if reveal.native then reveal.native.widget:SetVisibility(2) end
    end
    if reveal.movie or now - reveal.started < reveal.duration then
        hide(reveal.accept)
        return true
    end

    if duelCutIn then
        reveal.acceptedRound = view.round
        reveal.panel:SetVisibility(2)
        hide(reveal.accept)
        screen.log("Duel rule animation complete · round " .. view.round .. " · " .. rules[1].key)
        return false
    end
    if reveal.presentedRound ~= view.round then
        reveal.presentedRound = view.round
        local motion = screen.originalWidgets and screen.originalWidgets.ruleMotion
        if motion then motion(view, "Suggest") end
        drawRuleDialog(screen, rules)
        moveControl(reveal.accept, ruleAcceptBounds.x, ruleAcceptBounds.y, ruleAcceptBounds.width, ruleAcceptBounds.height)
    end
    show(reveal.accept, "Accept", function()
        reveal.acceptedRound = view.round
        local motion = screen.originalWidgets and screen.originalWidgets.ruleMotion
        if motion then motion(view, "Suggest.Yes") end
        reveal.panel:SetVisibility(2)
        hide(reveal.accept)
        screen.redraw = true
        screen.log("Fam rule confirmed · round " .. view.round)
    end)
    return true
end

local function animateRuleReveal(screen, now)
    local reveal = screen.ruleReveal
    if reveal.movie then
        local ok, active = pcall(reveal.movie, false)
        if not ok then pcall(reveal.movie, true) end
        if not active or not ok then reveal.movie, screen.redraw = nil, true end
        return
    end
    if not reveal.frames or not reveal.panel:IsVisible() then return end
    local elapsed = now - reveal.started
    if elapsed >= reveal.duration then
        clearRuleAnimation(reveal)
        screen.redraw = true
        return
    end
    local index = math.max(1, math.floor(elapsed / reveal.duration * #reveal.frames) + 1)
    local frame = reveal.frames[index]
    if frame ~= reveal.frame then
        if reveal.frame then reveal.frame:SetVisibility(2) end
        if frame then frame:SetVisibility(3) end
        reveal.frame = frame
    end
end

local function renderRuleRail(screen, view, visible)
    for index, entry in ipairs(screen.ruleRail.entries) do
        local rule = visible and view.rules[index]
        entry.rule = rule
        entry.rail:SetVisibility(rule and 4 or 2)
        if rule then
            setText(entry.name, rule.name)
            show(entry.help, entry.helpText or "?", function()
                ruleClickSound(screen)
                screen.ruleReveal.help = { round = view.round, phase = view.phase, index = index, key = rule.key }
                screen.redraw = true
            end)
        else
            hide(entry.help)
        end
    end
    local limited = screen.ruleRail.limited
    local banned = view["local"].bannedCard
    local card = visible and not screen.ruleReveal.help and (banned or view["local"].limitedCard)
    limited.banMark:SetVisibility(card and banned and 3 or 2)
    limited.item = card
    limited.display:SetVisibility(card and 4 or 2)
    if not card then return end

    local y = ruleY + (#view.rules - 1) * ruleStep + 77
    if y ~= limited.y then
        limited.y = y
        move(limited.placement, limited.x, y, limited.width, limited.height)
    end
    local key = cardTexture(card.id, card.level)
    if key and limited.key ~= key then
        local texture = screen.cardTextureCache[key] or locateAsset("/Game/Bacchus/Art/Prop/Card/" .. key, screen.valid)
        if texture then
            screen.cardTextureCache[key], limited.key = texture, key
            limited.image:SetBrushFromTexture(texture, false)
        end
    end
    local hasArt = key ~= nil and limited.key == key
    limited.image:SetVisibility(hasArt and 3 or 2)
    limited.label:SetVisibility(hasArt and 2 or 3)
    if not hasArt then setText(limited.label, card.name) end
end

local function showDuel(screen, ready, run, label)
    local confirm = screen.confirm
    show(confirm, label or "SHOWDOWN", ready and run or nil)
    if screen.duelHand then screen.duelHand:SetVisibility(3) end
    if confirm.ribbon then
        local texture = ready and confirm.readyTexture or confirm.idleTexture
        if texture then
            if confirm.ribbonTexture ~= texture then confirm.ribbon:SetBrushFromTexture(texture, false) end
            confirm.ribbonTexture = texture
        end
        local color = texture and { R = 1, G = 1, B = 1, A = ready and 1 or 0.76 } or
            (ready and { R = 0.8, G = 0.03, B = 0.24, A = 1 } or { R = 0.12, G = 0.065, B = 0.08, A = 0.92 })
        confirm.ribbon:SetColorAndOpacity(color)
    end
end

function matchUI.hideDuel(screen, keepHand)
    hide(screen.confirm)
    if screen.duelHand then screen.duelHand:SetVisibility(keepHand and 3 or 2) end
end

function matchUI.movieVote(screen, cue, view, vote)
    local button = screen.movieVote
    if not cue then hide(button); return end
    local eligible, total = {}, 0
    for _, seat in ipairs(view.players) do
        if not seat.departed and seat.lives > 0 then
            eligible[seat.id], total = true, total + 1
        end
    end
    if not eligible[view.selfId] or cue.skipped then
        button.lastLabel = nil
        hide(button)
        return
    end
    if button.sequence ~= cue.sequence then
        hide(button)
        button.sequence, button.lastLabel = cue.sequence, nil
    end
    local voted, count = false, 0
    for _, seat in ipairs(cue.votes or {}) do
        if eligible[seat] then count = count + 1 end
        if seat == view.selfId then voted = true end
    end
    local label = ("%s  %d/%d"):format(voted and "Voted" or "Skip", count, math.max(1, total - 1))
    if button.lastLabel ~= label then
        show(button, label, not voted and vote or nil)
        button.lastLabel = label
    else
        button.display:SetVisibility(0)
        button.run = not voted and vote or nil
        button.button:SetIsEnabled(not voted)
    end
    if button.run and screen.clicked(button) then button.run() end
end

local function nameAt(view, id)
    for _, player in ipairs(view.players) do
        if player.id == id then return player.name end
    end
    return "Seat " .. tostring(id)
end

function matchUI.updateMatchResult(screen, view, showingRewards)
    local result = screen.roundResult
    local ready = view.phase == "ended" and view.winner and view.resultRevealed ~= false and
        not screen.seatPlayback and not showingRewards
    if not ready then
        result.panel:SetVisibility(2)
        return
    end
    if view.settings.mode == "duel" then
        result.panel:SetVisibility(2)
        for _,player in ipairs(view.players) do
            if player.id == view.winner then return player.role end
        end
        return "unknown"
    end
    if result.view ~= view then
        local function playerID(player)
            return player.name .. " #" .. tostring(player.id)
        end
        local summary = view.summary
        local winner = summary and summary.winner or { id = view.winner, name = nameAt(view, view.winner) }
        setText(result.winner, "Winner: " .. playerID(winner))
        local row = 0
        for _, stat in ipairs(resultStats) do
            if (stat.key ~= "tricks" and stat.key ~= "ruleTarget") or view.settings.mode ~= "drunk" then
                row = row + 1
                local item = result.rows[row]
                setText(item.category, stat.title)
                setText(item.hint, stat.hint)
                item.help:SetVisibility(0)
                if item.divider then item.line:SetVisibility(3) end
                local leader = summary and summary.leaders[stat.key]
                local names = {}
                for _, player in ipairs(leader and leader.players or {}) do names[#names + 1] = playerID(player) end
                setText(result.rows[row].players, #names > 0 and table.concat(names, ", ") or "—")
                setText(item.count, leader and (tostring(leader.count) .. stat.unit) or "—")
            end
        end
        for i = row + 1, #result.rows do
            result.rows[i].help:SetVisibility(2)
            result.rows[i].line:SetVisibility(2)
            setText(result.rows[i].category, "")
            setText(result.rows[i].players, "")
            setText(result.rows[i].count, "")
        end
        show(result.ok, "OK", result.onClose)
        result.view = view
        screen.log("Match summary displayed")
    end
    result.panel:SetVisibility(4)
end

local function renderOffer(screen, view, now)
    local offer = screen.offer
    local list = view.offer or {}
    local available = not screen.originalScene and #list > 0 and (view.phase == "act" or view.phase == "result")
    offer.rack:SetVisibility(available and 4 or 2)
    offer.open = available
    if not available then return end
    local round = view.round .. ":" .. (view.kind or "normal")
    if offer.round ~= round then
        offer.round, offer.openedAt, offer.placed = round, now, false
    end
    local left, bottom = 69, 328
    local spacing = #list <= 3 and 115 or #list <= 5 and 98 or 83
    local width = #list * spacing + 42
    offer.infoX = left + width + 14
    move(offer.plank, left, bottom, width, 12)
    for index, entry in ipairs(offer.entries) do
        local drink = list[index]
        entry.drink = drink
        entry.hit:SetVisibility(drink and 0 or 2)
        entry.art:SetVisibility(2)
        if drink then
            local x = left + 21 + (index - 0.5) * spacing
            move(entry.artSlot, x - spacing * 0.36, bottom - 183, spacing * 0.72, 183)
            move(entry.hitSlot, x - spacing / 2, bottom - 190, spacing, 190)
            if drink.key ~= entry.bottle then
                local texture = bottleTexture(drink.key, screen.valid)
                if texture then
                    entry.art:SetBrushFromTexture(texture, false)
                    entry.bottle = drink.key
                end
            end
            if drink.key and drink.key == entry.bottle then entry.art:SetVisibility(3) end
        end
    end
end

local function paintBoardPart(part, x, y, w, h)
    if not part.x or math.abs(x-part.x)+math.abs(y-part.y)+math.abs(w-part.w)+math.abs(h-part.h) > 0.15 then
        move(part.slot, x, y, w, h)
        part.x, part.y, part.w, part.h = x, y, w, h
    end
    part.widget:SetVisibility(3)
end

local function showDetail(screen, kind, x, y, name, detail, footer)
    local info = screen.drinkInfo
    if not name or screen.ruleReveal.help then
        if info.shown and info.kind == kind then
            info.panel:SetVisibility(2)
            info.shown = false
        end
        return
    end
    local height = footer and drinkInfoRewardHeight or drinkInfoHeight
    y = math.max(144, math.min(936 - height, y))
    if info.x ~= x or info.y ~= y or info.height ~= height then
        move(info.slot, x, y, drinkInfoWidth, height)
        info.x, info.y, info.height = x, y, height
    end
    if info.nameText ~= name or info.detailText ~= detail or info.footerText ~= footer then
        setText(info.name, name)
        setText(info.degree, detail)
        setText(info.reward, footer or "")
        info.nameText, info.detailText, info.footerText = name, detail, footer
    end
    if not info.shown then
        info.panel:SetVisibility(3) -- Let the cursor reach the objects behind the detail panel.
        info.shown = true
    end
    info.kind = kind
end

local function showDrinkInfo(screen, drink, x, y)
    if drink then
        showDetail(screen, "drink", x, y, drink.name, ("ABV %d°"):format(drink.abv),
            drink.reward and ("Card:  " .. drink.reward))
    else showDetail(screen, "drink") end
end

local function showSoulInfo(screen, kind, soul, x, y)
    if soul then
        local effect = soul.effect or ("%s odds ×%d"):format(soul.drink, soul.multiplier)
        showDetail(screen, kind, x, y, soul.name, effect, soul.detail or "All match, whole table, no stacking")
    else showDetail(screen, kind) end
end

local function detailBeside(area)
    local right = area.x + area.width + 24
    return right + drinkInfoWidth <= 1780 and right or math.max(140, area.x - drinkInfoWidth - 24)
end

local function hoveredBoardSoul(screen)
    if not screen.pointer or screen.ruleReveal.help or screen.roundRewards.stage or
        screen.roundResult.panel:IsVisible() then return end
    for _, lane in ipairs(screen.drunkBoard.lanes) do
        local soul = lane.soul
        if soul.area and contains(soul.area, screen.pointer) then return soul end
    end
end

function matchUI.boardHovered(screen)
    local boardView = screen.drunkBoard
    if screen.ruleReveal.help or not boardView.layer:IsVisible() then return false end
    if hoveredBoardSoul(screen) then return false end
    if boardView.hit:IsVisible() and boardView.hit:IsHovered() then return true end
    for _, bottle in ipairs(boardView.bottles) do
        if bottle.hit:IsVisible() and bottle.hit:IsHovered() then return true end
    end
    return false
end

local function stablePixel(value, previous)
    if previous and math.abs(value - previous) < 1 then return previous end
    return math.floor(value + 0.5)
end

local function bindBoardArtwork(boardView, faces)
    if boardView.faces == faces then return end
    local front, back = faces and faces.front or boardView.layer, faces and faces.back or boardView.layer
    local function place(part, canvas)
        part.widget:RemoveFromParent()
        part.slot = put(canvas, part.widget, 0, 0, 1, 1, 1)
        part.x, part.y, part.w, part.h = nil, nil, nil, nil
    end
    for _, parts in ipairs(boardView.lanes) do
        place(parts.stain, front)
        place(parts.visual, front)
        place(parts.soul, front)
    end
    for _, line in ipairs(boardView.separators) do place(line, front) end
    for _, item in ipairs(boardView.bottles) do place(item.art, back) end
    boardView.faces = faces
    boardView.scoreWidth, boardView.scoreHeight = nil, nil
end

function matchUI.paintBoard(screen, frame, view, reading)
    local boardView = screen.drunkBoard
    boardView.layer:SetVisibility(frame and 4 or 2)
    if not frame then
        showDrinkInfo(screen)
        showSoulInfo(screen, "board-soul")
        return
    end
    bindBoardArtwork(boardView, frame.faces)
    boardView.layer:SetRenderOpacity(frame.scoreOpacity or 1)
    local hit = frame.hit
    move(boardView.hitSlot, hit.x, hit.y, hit.width, hit.height)
    boardView.hit:SetVisibility(0)
    -- A single projected size keeps every seat aligned even at oblique camera angles.
    local width, height = math.huge, math.huge
    for _, lane in pairs(frame.lanes) do
        width = math.min(width, lane.area.width)
        height = math.min(height, lane.area.height)
    end
    if width < math.huge then
        width = stablePixel(width, boardView.scoreWidth)
        height = stablePixel(height, boardView.scoreHeight)
        boardView.scoreWidth, boardView.scoreHeight = width, height
    end
    for i, parts in ipairs(boardView.lanes) do
        local lane = frame.lanes[i]
        local soul = parts.soul
        local key = lane and lane.player.soulKey
        if key and key ~= soul.key then
            local texture = soulTexture(screen, key)
            if texture then soul.content:SetBrushFromTexture(texture, true) end
            soul.key, soul.ready = key, texture ~= nil
        end
        local area = key and soul.ready and lane.soul
        if frame.faces then soul.area = area and lane.soulHit or nil
        else soul.area = area end
        if area then
            paintBoardPart(soul, area.x, area.y, area.width, area.height)
        else soul.widget:SetVisibility(2) end
        local stain = parts.stain
        local marked = lane and reading.eliminated[lane.player.id]
        if not marked then stain.widget:SetVisibility(2) end
        if not lane then
            parts.visual.widget:SetVisibility(2)
        else
            local area, player = lane.area, lane.player
            local current, cap = reading.values[player.id] or 0, reading.caps[player.id] or player.cap or 1
            if parts.name ~= lane.heading then
                setText(parts.heading, lane.heading)
                parts.name, parts.fitPending = lane.heading, true
            end
            if parts.fitHeading and parts.fitPending then
                parts.heading:ForceLayoutPrepass()
                local nameWidth = parts.heading:GetDesiredSize().X
                if nameWidth > 0 then
                    parts.heading:SetRenderScale({X=math.min(1,scoreNameWidth/nameWidth), Y=1})
                    parts.fitPending = nil
                end
            end
            if parts.value ~= current then
                setText(parts.current, tostring(current))
                parts.value = current
            end
            if parts.cap ~= cap then
                setText(parts.limit, tostring(cap))
                parts.cap = cap
            end
            local visual = parts.visual
            local x = stablePixel(area.x + (area.width - width) / 2, visual.x)
            local y = stablePixel(area.y + (area.height - height) / 2, visual.y)
            -- Draw behind the nickname and numbers, on the same face as this player's meter.
            paintBoardPart(visual, x, y, width, height)
            if marked then
                if not screen.valid(stain.texture) then
                    stain.texture = statusIcons.texture(screen, "blood")
                    if stain.texture then stain.content:SetBrushFromTexture(stain.texture, true) end
                end
                if stain.texture then paintBoardPart(stain, x, y, width, height) end
            end
        end
    end
    local hoveredSoul = hoveredBoardSoul(screen)
    local soulInfo
    if hoveredSoul then
        for _, effect in ipairs(view.activeSouls or {}) do
            if effect.key == hoveredSoul.key then soulInfo = effect; break end
        end
    end
    if soulInfo then
        local area = hoveredSoul.area
        showSoulInfo(screen, "board-soul", soulInfo, detailBeside(hit), area.y + (area.height - drinkInfoRewardHeight) / 2)
    else showSoulInfo(screen, "board-soul") end
    for index, separator in ipairs(boardView.separators) do
        local a, b = frame.lanes[index], frame.lanes[index + 1]
        -- Only the central seam of the two- and four-seat models has no tube.
        if index == #view.players / 2 and separator.texture and a and b then
            local left, right = a.area, b.area
            local x = (left.x + left.width / 2 + right.x + right.width / 2) / 2
            local height = math.min(left.height, right.height)
            local width = height * 10 / 335
            paintBoardPart(separator, x - width / 2, (left.y + right.y) / 2, width, height)
        else
            separator.widget:SetVisibility(2)
        end
    end
    local menu = frame.menu
    local list = view.offer or {}
    local columns = math.max(1, math.min(4, #list))
    local rows, scale
    if menu and #list > 0 then rows, scale = bottleLayout(menu, list, columns) end
    local hoveredDrink, hoverY
    for i, item in ipairs(boardView.bottles) do
        local drink = menu and list[i]
        if not drink then
            item.art.widget:SetVisibility(2)
            item.hit:SetVisibility(2)
        else
            local row = (i - 1) // columns
            local band = rows[row + 1]
            local width, height = menu.width / columns, band.height
            local inRow = math.min(columns, #list - row * columns)
            local x = menu.x + ((columns - inRow) / 2 + (i - 1) % columns) * width
            local y = band.top
            if item.key ~= drink.key then
                item.key = drink.key
                item.texture = bottleTexture(drink.key, screen.valid)
                if item.texture then item.art.content:SetBrushFromTexture(item.texture, true) end
            end
            if item.texture then
                local box = bottleBounds[drink.key] or fullSheet
                local left = x + width / 2 - (box[1] + box[3]) * scale / 2
                paintBoardPart(item.art, left, band.bottom - box[4] * scale, 1500 * scale, 1500 * scale)
            else item.art.widget:SetVisibility(2) end
            local area
            if frame.projectBottle then
                area = frame.projectBottle(x, y, width, height)
            elseif not frame.faces then
                area = { x = x, y = y, width = width, height = height }
            end
            item.hit:SetVisibility(area and 0 or 2)
            if area then
                move(item.hitSlot, area.x, area.y, area.width, area.height)
                if item.hit:IsHovered() then
                    hoveredDrink, hoverY = drink, area.y + area.height / 2
                end
            end
        end
    end
    if hoveredDrink then
        local height = hoveredDrink.reward and drinkInfoRewardHeight or drinkInfoHeight
        showDrinkInfo(screen, hoveredDrink, detailBeside(frame.menuHit or hit), hoverY - height / 2)
    else showDrinkInfo(screen) end
end

local function hoverOffer(screen)
    local offer = screen.offer
    if offer.open and offer.placed then
        for _, entry in ipairs(offer.entries) do
            if entry.drink and entry.hit:IsHovered() then
                showDrinkInfo(screen, entry.drink, offer.infoX, 185)
                return
            end
        end
    end
    showDrinkInfo(screen)
end

local function positionSeats(screen, view)
    if screen.seatCount == #view.players and screen.viewer == view.selfId then return end
    screen.seatCount, screen.viewer = #view.players, view.selfId
    local selfIndex
    for index, player in ipairs(view.players) do
        if player.id == view.selfId then selfIndex = index; break end
    end
    local arrangement = seating[#view.players]
    if not arrangement or not selfIndex then return end
    screen.posById, screen.placeById = {}, {}
    for index, player in ipairs(view.players) do
        local name = arrangement[(index - selfIndex) % #arrangement + 1]
        local point, column = (screen.originalScene and barPositions or positions)[name], screen.seats[index]
        screen.posById[player.id] = point
        screen.placeById[player.id] = seatNames[name]
        column.position = name
        move(column.artSlot, point.x, point.y, point.width, point.height)
        local center = point.x + point.width / 2
        move(column.motionSlot, center - 135, point.y + 15, 270, math.min(point.height, 169))
    end
end

function matchUI.famSeats(screen, view, mountPortraits)
    positionSeats(screen, view)
    screen.customSeats = {}
    local seats, faces = {}, {}
    for index, player in ipairs(view.players) do
        if player.id ~= view.selfId and not player.departed then
            local seat, face = screen.seats[index].position, screen.faces[player.id]
            if face and not face.native and player.portrait ~= "fam" then
                faces[seat] = face
                if mountPortraits then seats[player.id] = seat end
            else seats[player.id] = seat end
        end
    end
    if mountPortraits then
        screen.worldPortraits = mountPortraits(faces)
        for id, seat in pairs(seats) do
            if screen.worldPortraits[seat] then screen.customSeats[id], seats[id] = seat, nil end
        end
    end
    return seats
end

local function placePortrait(column, point, image)
    local side = seatLayout.side[column.position]
    local width, height = point.width, point.height
    if image then
        width = math.min(side and width or width * 1.25, height * image.aspect)
        height = width / image.aspect
    end
    local center, base = point.x + point.width / 2, point.y + point.height
    column.portraitWidth, column.portraitHeight, column.flatBase = width, height, base
    move(column.artSlot, center - width / 2, base - height, width, height)
    local head = image and base - height - 38 or point.headY or point.y - 37
    column.flatX, column.flatY = center, math.max(point.nameMinY or 122, head)
    local scale, shear = seatLayout.portraitTransform(column.position, center, base - height / 2)
    column.flatScale = scale
    for _, art in ipairs({ column.art, column.motion }) do
        art:SetRenderScale(scale)
        art:SetRenderShear(shear)
    end
end

local function positionTarget(screen, column)
    local head = screen.headPoints and screen.headPoints[column.position]
    local height = head and head.height or column.portraitHeight
    local width = head and head.width or column.portraitWidth * column.flatScale.X
    local x = head and head.x or column.flatX
    local y = head and head.y or column.flatBase - height
    width = math.min(510, width)
    height = math.max(0, math.min(height, 845 - y))
    moveControl(column.target, x - width / 2, y, width, height)
end

local function alignName(screen, column, player)
    local heads = screen.headPoints
    local pos = heads and heads[column.position]
    local x, y = column.flatX, column.flatY
    if pos then x, y = pos.x, pos.y - 48 end
    local available = player and not player.departed and not screen.meterCloseup and not screen.duelChoosing
    local visible = available and player.id ~= screen.viewer
    if heads then
        visible = visible and pos and x >= 0 and x <= 1920 and y >= (screen.cardView and 146 or 0) and y <= 1038
    end
    -- First-person and close-up views may have no visible head. Move the
    -- same marked name above the rule rail until the portrait returns.
    local rail = screen.ruleRail
    local fallback = not visible and available and screen.markSeat == player.id
        and column.ruleMark.key and rail.entries[1].rule
    column.nameFit:SetVisibility((visible or fallback) and 3 or 2)
    column.played:SetVisibility(visible and column.playedWidth and 4 or 2)
    if fallback then
        x,y = ruleX + ruleWidth / 2, ruleY - 52
    elseif not visible or not x then return end
    if rail.entries[1].rule and x - 172 < ruleX + ruleWidth then
        local bottom = ruleY + (rail.entries[2].rule and ruleStep or 0) + 74
        if y + 48 > ruleY and y < bottom then y = bottom end
        if rail.limited.item and x - 172 < rail.limited.x + rail.limited.width + 50
            and y + 42 > rail.limited.y then
            y = math.max(y, rail.limited.y + rail.limited.height + 6)
        end
    end
    local width = visible and column.playedWidth
    -- Reserve space on the right of the name, including at the edge of the viewport.
    if width then x = math.min(x, 1900 - width - 121) end
    if x ~= column.nameX or y ~= column.nameY then
        column.nameX, column.nameY = x, y
        move(column.nameSlot, x - 172, y, 344, 42)
    end
    if width then
        move(column.playedSlot, x + 121,
            math.max(12, y - 22), width, playedCard.height + playedCard.spreadY)
    end
end

local function renderPlayedCards(screen, column, cards)
    local count = cards and #cards or 0
    column.playedWidth = nil
    if count == 0 then return end

    local across = math.min(22 * 0.9, playedCard.spreadX / math.max(1, count - 1))
    local down = math.min(9 * 0.9, playedCard.spreadY / math.max(1, count - 1))
    local width = playedCard.width + (count - 1) * across
    column.playedWidth = width
    for index, card in ipairs(cards) do
        local entry = column.playedCards[index]
        if not entry then
            local art = screen.widget("/Script/UMG.Image", screen.owner)
            local hit = screen.widget("/Script/UMG.Button", screen.owner)
            hit:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 0 })
            entry = { art = art, hit = hit,
                artSlot = put(column.played, art, 0, 0, 1, 1, index * 2),
                hitSlot = put(column.played, hit, 0, 0, 1, 1, index * 2 + 1) }
            column.playedCards[index] = entry
        end
        local offset = (index - 1) * across
        local y = (index - 1) * down
        move(entry.artSlot, offset, y, playedCard.width, playedCard.height)
        move(entry.hitSlot, offset, y, playedCard.width, playedCard.height)
        local key = cardTexture(card.kind, card.level)
        if key and key ~= entry.key then
            local texture = screen.cardTextureCache[key] or locateAsset("/Game/Bacchus/Art/Prop/Card/" .. key, screen.valid)
            if texture then
                screen.cardTextureCache[key], entry.key = texture, key
                entry.art:SetBrushFromTexture(texture, false)
            end
        end
        local level = card.level == 3 and "MAX" or "Lv." .. tostring(math.max(0, card.level or 0) + 1)
        local tip = card.name .. " " .. level
        for _, line in ipairs({ card.description or "", card.details or "" }) do
            if line ~= "" then tip = tip .. "\n" .. line end
        end
        if entry.tip ~= tip then
            entry.hit:SetToolTipText(FText(tip))
            entry.tip = tip
        end
        local visible = key and entry.key == key
        entry.art:SetVisibility(visible and 3 or 2)
        entry.hit:SetVisibility(visible and 0 or 2)
    end
    for index = count + 1, #column.playedCards do
        column.playedCards[index].art:SetVisibility(2)
        column.playedCards[index].hit:SetVisibility(2)
    end
end

local function renderPlayers(screen, view, act, picking)
    positionSeats(screen, view)
    local targets = {}
    if picking then
        for _, seat in ipairs(view.order) do targets[seat] = seat ~= view.selfId end
    end
    for seat, column in ipairs(screen.seats) do
        local player = view.players[seat]
        hide(column.target)
        local own = player and player.id == view.selfId
        local ownParty = own and view.settings.mode ~= "duel"
        if not player then
            column.art:SetVisibility(2)
            column.motion:SetVisibility(2)
        else
            setText(column.name, own and "You" or player.name)
            local image = screen.faces[player.id]
            if image and image.animated and player.role == "guest" and view.settings.mode == "duel" then
                local animated = soulTexture(screen, "asmoretto", os.clock())
                if animated and animated ~= image.texture then
                    image.texture = animated
                    screen.redraw = true
                end
            end
            local custom = image and (not screen.originalScene or (player.id ~= view.selfId and not image.native))
            local face = custom and image.texture or screen.art[seat] and screen.art[seat][player.lives == 0 and 2 or 1]
            if face and column.face ~= face then column.art:SetBrushFromTexture(face, false); column.face = face end
            if not column.animation then
                column.art:SetVisibility(not ownParty and not player.departed and
                    ((custom and not screen.worldPortraits) or (face and not screen.originalScene)) and 4 or 2)
            end
            placePortrait(column, screen.posById[player.id], custom and image or nil)
        end
        renderPlayedCards(screen, column, not screen.meterCloseup and player and not player.departed and player.played or nil)
        alignName(screen, column, player)
        if player and targets[player.id] and not player.departed and player.lives > 0 then
            local card = screen.targetCard
            positionTarget(screen, column)
            show(column.target, "", function()
                if screen.targetCard ~= card or screen.waiting or screen.portraitPress then return end
                if act("play", card.uid, player.id) ~= false then
                    screen.portraitPress = { column = column, since = os.clock() }
                end
            end)
            screen.targets[#screen.targets + 1] = column.target
        end
    end
end

local function cupSelection(screen, view, canChoose)
    if screen.candidateRound ~= view.round or screen.candidateKind ~= view.kind then
        screen.pendingCups = {}
        screen.candidateRound, screen.candidateKind = view.round, view.kind
    end
    local available = 0
    local count, mask = 0, 0
    local kept = {}
    for _, cup in ipairs(view.cups) do
        if not cup.selectedBy and not cup.broken then
            available = available + 1
            if canChoose and screen.pendingCups[cup.id] then
                kept[cup.id] = true
                count = count + 1
                mask = mask | (1 << (cup.id - 1))
            end
        end
    end
    local personal = view["local"]
    local need = math.max(0, math.min(personal.need - personal.selected, available))
    if count > need then kept, count, mask = {}, 0, 0 end
    screen.pendingCups = kept
    return count, need, mask
end

local function cupNumber(screen, button, value, known, focused)
    button.numberSlot:SetVerticalAlignment(known and 1 or 3)
    button.numberSlot:SetPadding({ Left = 0, Top = known and -58 or 0, Right = 0, Bottom = 0 })
    return drawDigits(screen, button.digits, value, focused)
end

function matchUI.takeCupConfirmation(screen, view, now)
    local pending = screen.cupConfirmation
    if not pending then return end
    if view.phase ~= "act" or view.active ~= view.selfId or
        view.round ~= pending.round or view.kind ~= pending.kind then
        screen.cupConfirmation, screen.redraw = nil, true
    elseif now >= pending.at then
        screen.cupConfirmation, screen.redraw = nil, true
        return pending.mask
    end
end

local function projectedCupSize(point, points)
    local width = point.height * glassAspect + 30
    for _, other in pairs(points) do
        if other ~= point then width = math.min(width, math.abs(other.x - point.x) * 0.92) end
    end
    return width, math.min(point.height, width / glassAspect)
end

local function positionCup(screen, button, index, id, count)
    if button.cupLayout == screen.nativeCupPoints and button.cupId == id and button.cupCount == count and button.cupSlot == index then return end
    button.cupSlot = index
    button.cupLayout, button.cupCount = screen.nativeCupPoints, count
    local x, y, width, height = 960 - count * 56 + (index - 1) * 112 + 54, 749, 108, 136
    local artWidth, artHeight = 74, 91
    local nativeGlass = screen.nativeCupPoints and screen.nativeCupPoints[id]
    if nativeGlass then
        width, artHeight = projectedCupSize(nativeGlass, screen.nativeCupPoints)
        artWidth = artHeight * glassAspect
        x, y, height = nativeGlass.x, nativeGlass.y + (nativeGlass.height - artHeight) / 2, artHeight
    end
    button.cupArtHeight = artHeight
    moveControl(button, x - width / 2, y - height / 2, width, height)
    button.imageSize:SetWidthOverride(artWidth)
    button.imageSize:SetHeightOverride(artHeight)
    if screen.glass then
        button.image:SetRenderTranslation({ X = artWidth * (0.5 - glassPivot.X),
            Y = artHeight * (0.5 - glassPivot.Y) })
    end
    if button.question then
        local point = nativeGlass and nativeGlass.question
        local labelHeight = point and point.height or artHeight * 1.35
        local centerX, centerY = point and point.x or x, point and point.y or button.y - labelHeight * 0.24
        local labelWidth = labelHeight * 2
        if button.question.material then
            labelHeight = artHeight * 0.57
            labelWidth = labelHeight * 317 / 438
        end
        move(button.question.slot, centerX - button.x - labelWidth / 2, centerY - button.y - labelHeight / 2,
            labelWidth, labelHeight)
        return
    end
    local labelSize = math.floor(math.max(32, artHeight * 0.60))
    if button.labelSize ~= labelSize then
        local font = button.label.Font
        font.Size = labelSize
        button.label:SetFont(font)
        button.labelSize = labelSize
    end
    button.label.Slot:SetPadding({ Left = 0, Top = -artHeight * 1.35, Right = 0, Bottom = 0 })
end

local function cupCanAppear(screen, cup)
    return cup and not cup.selectedBy and not cup.broken and
        (not screen.cupProjection or (screen.nativeCupPoints and screen.nativeCupPoints[cup.id]))
end

function matchUI.hideHandForPlayback(screen)
    closeRuleHelp(screen)
    for _, card in ipairs(screen.cards) do hide(card) end
    hide(screen.status)
    screen.inspection:SetVisibility(2)
    screen.cardInfo.panel:SetVisibility(2)
    setText(screen.hand, "")
end

function matchUI.setMeterCloseup(screen, enabled)
    if screen.meterCloseup == enabled then return end
    screen.meterCloseup = enabled
    screen.stateX, screen.stateY = nil, nil
    if enabled then
        move(screen.stateSlot, 504, 912, 912, 46)
        for _, column in ipairs(screen.seats) do
            column.nameFit:SetVisibility(2)
            column.played:SetVisibility(2)
        end
    else screen.redraw = true end
end

local function showCardFrame(screen)
    local visible = screen.drunkFrame or (screen.cardView and not screen.meterCloseup)
    screen.cardFrame:SetVisibility(screen.cardFrameReady and visible and 3 or 2)
end

function matchUI.syncTable(screen, view)
    local target = statusIcons.target(screen, view)
    for index, column in ipairs(screen.seats) do
        local player = view.players[index]
        local badges = player and (player.id ~= view.selfId or target == player.id)
            and statusIcons.list(view, player, target)
        statusIcons.draw(screen, column.ruleMark, badges or nil, column.nameHeight, 164)
        if screen.headPoints then alignName(screen, column, player) end
        if column.target.run then positionTarget(screen, column) end
    end
    if screen.turnPhase ~= view.phase then
        screen.turnPhase = view.phase
        if view.phase == "result" or view.phase == "ended" then
            setText(screen.state, ("Round %d  ·  Settling"):format(view.round))
        end
    end
    if screen.originalScene and not screen.meterCloseup then
        local edge = view.phase == "act" and screen.nativeMatEdge
        local x = edge and math.max(14, math.min(994, edge.x - 456)) or 504
        local y = edge and math.max(16, math.min(1020, edge.y + 8)) or (view.phase == "act" and 620 or stateRestY)
        -- Selected cards rise above the fan. Keep the swap instruction clear of their top edge.
        if screen.swapping then y = math.min(y, 590) end
        local width = 912
        if screen.portraitPress or (screen.targetCard and screen.targetCard.target == "player") then
            x, y, width = 1380, 866, 480
        end
        if x ~= screen.stateX or y ~= screen.stateY then
            move(screen.stateSlot, x, y, width, 46)
            screen.stateX, screen.stateY = x, y
        end
    end
    showCardFrame(screen)
    for index, button in ipairs(screen.cups) do
        local cup = view.cups[index]
        if button.display:IsVisible() then
            if view.phase == "act" and cupCanAppear(screen, cup) and button.cupId == cup.id then
                positionCup(screen, button, cup.slot or index, cup.id, #view.cups)
            else hide(button) end
        end
    end
end

local function renderCups(screen, view, canChoose, card, act, count, need)
    for index, cup in ipairs(view.cups) do
        if cupCanAppear(screen, cup) then
            local button = screen.cups[index]
            local text = cup.visible and tostring(cup.visible.abv) or "?"
            local pending = screen.pendingCups[cup.id]
            positionCup(screen, button, cup.slot or index, cup.id, #view.cups)
            button.drawGlass = screen.glass and true or false
            button.image:SetVisibility(button.drawGlass and 4 or 2)
            button.image:SetColorAndOpacity(pending and { R = 1, G = 0.73, B = 0.42, A = 1 } or
                { R = 1, G = 1, B = 1, A = 1 })
            local value = not screen.shuffle and cup.visible and cup.visible.abv or nil
            button.drinkName = not screen.shuffle and cup.visible and cup.visible.name or nil
            if screen.shuffle then text = "" end
            local focused = pending == true or screen.hoverGlass == cup.id
            if cupNumber(screen, button, value, cup.visible ~= nil, focused) then
                text = ""
            end
            if button.question then
                local question = button.question
                question.size:SetVisibility(text == "?" and 3 or 2)
                if text == "?" then
                    if question.focused ~= focused then
                        if question.material then
                            question.material:SetScalarParameterValue(FName("Index"), focused and 21 or 10)
                        else question.widget:SetFocused(focused) end
                        question.focused = focused
                    end
                    text = ""
                end
            end
            local run
            if canChoose then
                if card and card.target == "glass" then run = function() act("play", card.uid, cup.id) end
                elseif not card and (pending or count < need or need == 1) then
                    run = function()
                        if need == 1 then screen.pendingCups = {} end
                        screen.pendingCups[cup.id] = not pending or nil
                        screen.redraw = true
                    end
                end
            end
            button.cupId = cup.id
            show(button, text, run)
        end
    end
end

local function mountCard(screen, control)
    local ok, face = pcall(screen.originalWidgets.cardVisual)
    if ok then
        if not screen.cardVisualLogged then
            screen.cardVisualLogged = true
            screen.log("Original hand card Start/Focus/UnFocus animation tracks attached")
        end
    else
        if not screen.cardVisualWarning then
            screen.cardVisualWarning = true
            screen.log("Original hand card visual unavailable: " .. tostring(face))
        end
        local image = screen.widget("/Script/UMG.Image", screen.owner)
        face = { widget = image, image = image }
    end
    local slot = control.display:AddChildToOverlay(face.widget)
    slot:SetHorizontalAlignment(0)
    slot:SetVerticalAlignment(0)
    face.widget:SetVisibility(3)
    if screen.discard.checkTexture then
        local check = screen.widget("/Script/UMG.Image", screen.owner)
        check:SetBrushFromTexture(screen.discard.checkTexture, false)
        check:SetVisibility(3)
        local size = screen.widget("/Script/UMG.SizeBox", screen.owner)
        size:SetWidthOverride(56)
        size:SetHeightOverride(56)
        size:SetContent(check)
        local checkSlot = control.display:AddChildToOverlay(size)
        checkSlot:SetHorizontalAlignment(1)
        checkSlot:SetVerticalAlignment(1)
        checkSlot:SetPadding({ Left = 13, Top = 15, Right = 0, Bottom = 0 })
        face.discardMark = size
    end
    control.face = face
    return face
end

local function retainCardMaterial(screen, control, material)
    -- A Lua UObject reference does not keep a material alive while Slate uses another brush.
    local brush = screen.widget("/Script/UMG.Image", screen.owner)
    brush:SetVisibility(2)
    brush:SetBrushFromMaterial(material)
    control.display:AddChildToOverlay(brush)
end

local function presentCard(screen, control, item, text, run, marked)
    control.item = item
    control.uid = item.uid
    if screen.originalWidgets then
        local key = cardTexture(item.id, item.level)
        local face = control.face or mountCard(screen, control)
        if screen.valid(face.discardShade) then face.discardShade:SetVisibility(marked and 3 or 1) end
        if face.discardMark then face.discardMark:SetVisibility(marked and 3 or 1)
        elseif screen.valid(face.discardCheck) then face.discardCheck:SetVisibility(marked and 3 or 1) end
        local texture = key and (face.key == key and face.texture or
            locateAsset("/Game/Bacchus/Art/Prop/Card/" .. key, screen.valid))
        control.face.widget:SetVisibility(texture and 3 or 2)
        if texture then
            if face.uid ~= item.uid then
                face.uid, face.draw = item.uid, true
            end
            if not face.texture then
                local ok, material = pcall(screen.originalWidgets.cardMaterial, screen.root)
                if ok and screen.valid(material) then
                    retainCardMaterial(screen, control, material)
                    face.image:SetBrushFromMaterial(material)
                    face.material = material
                end
            end
            if face.texture ~= texture then
                if face.material then
                    face.material:SetTextureParameterValue(FName("Texture"), texture)
                else
                    face.image:SetBrushFromTexture(texture, false)
                end
                face.texture, face.key = texture, key
                if texture.Blueprint_GetSizeX and texture.Blueprint_GetSizeY then
                    local width, height = texture:Blueprint_GetSizeX(), texture:Blueprint_GetSizeY()
                    if width > 0 and height > 0 then face.aspect = width / height end
                end
            end
            local alpha = run and 1 or 0.58
            control.face.image:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = alpha })
            text = ""
        end
    end
    if marked and text ~= "" then text = "✓  " .. text end
    show(control, text, run)
end

-- Only swap actions use the gap between the fan and the original glove.
-- The same controls also handle normal card use, so restore their layout on exit.
local function positionHandActions(screen, available, picking)
    local layout = picking and "portrait" or available and "swap" or "normal"
    if screen.actionLayout == layout then return end
    screen.actionLayout = layout
    local x, width = available and 1178 or 1540, available and 236 or 264
    if picking then
        moveControl(screen.status, 1484, 951, 156, 55)
        moveControl(screen.cancel, 1660, 951, 156, 55)
    else
        moveControl(screen.status, 1606, 252, 156, 55)
        moveControl(screen.cancel, x, 785, width, 57)
    end
    moveControl(screen.useCard, x, 714, width, 57)
    screen.cardInfo.slot:SetPosition({ X = available and -340 or 0, Y = -38 })
end

local function positionHandCard(control, index, size, discarding, compact, reserveSwap)
    local row = (index - 1) // 7
    local column = (index - 1) % 7
    local rowSize = math.min(7, size - row * 7)
    local spread = column - (rowSize - 1) / 2
    local aspect = control.face and control.face.aspect or 218 / 298
    local height = compact and 85 or discarding and 202 or 298
    local width = height * aspect
    local center, gap = 804, 150
    if reserveSwap and rowSize > 3 then
        -- Keep the rightmost card clear even when rotated and raised. Narrow
        -- only the six/seven-card spread so the first card stays in frame.
        gap = math.min(gap, 614 / (rowSize - 1))
        center = 965 - (rowSize - 1) * gap / 2
    end
    local x = (discarding and 814 + spread * 111 or center + spread * gap) - width / 2
    -- Limit the drop of the outermost cards so their rotated corners stay on screen.
    local y = discarding and 840 - row * 156 or 703 + math.min(36, spread * spread * 10) - row * 220
    local angle = discarding and 0 or spread * 8
    if compact then
        -- Keep the fan just inside the original wooden camera frame.
        x, y, angle = 152 + column * 38, 836, 0
    end
    moveControl(control, x, y, width, height)
    control.hitArea = nil
    control.angle = angle
    control.display:SetRenderTransformAngle(angle)
end

local function effectAnchor(layer, point, points)
    local _, cupHeight = projectedCupSize(point, points)
    layer.x, layer.y = point.x, point.y + (point.height - cupHeight) / 2
    layer.cupHeight = cupHeight
end

function matchUI.playCupEffect(screen, cue, points)
    local effect = glassEffects[cue.kind]
    if not effect or not cue.cups or #cue.cups == 0 then return end
    local clip = screen.cupEffectClip
    if not clip or clip.name ~= effect then
        screen.cupEffectClip = nil
        screen.cupEffectAssets:ClearChildren()
        local frames, duration = prepareFlipbook(screen,
            "/Game/Bacchus/Art/Effect/TrickEffect/Animation/PF_TRICKEFFECT_" .. effect .. "_A",
            function(texture)
                local art = screen.widget("/Script/UMG.Image", screen.owner)
                art:SetBrushFromTexture(texture, false)
                put(screen.cupEffectAssets, art, 0, 0, 1, 1)
                return texture
            end)
        if duration <= 0 then return end
        clip = { name = effect, duration = duration, frames = frames }
        screen.cupEffectClip = clip
    end
    local now = os.clock()
    for _, id in ipairs(cue.cups) do
        local layer, cup = screen.cupEffects[id], screen.cups[id]
        if layer and cup then
            local point = points and points[id]
            if point and point.height then effectAnchor(layer, point, points)
            elseif not screen.cupProjection then
                layer.x = point and point.x or cup.x + cup.width / 2
                layer.y = point and point.y or cup.y + cup.height / 2
                layer.cupHeight = cup.cupArtHeight or 91
            end
            layer.clip, layer.ends, layer.start = clip, now + clip.duration, now
            layer.texture = nil
        end
    end
    screen.log("Original cup effect " .. effect .. " · cups " .. #cue.cups)
    return true
end

function matchUI.updateCupEffects(screen, now, points)
    local playing = false
    for id, layer in ipairs(screen.cupEffects) do
        if layer.clip then
            if now >= layer.ends then
                layer.art:SetVisibility(2)
                layer.clip = nil
            else
                playing = true
                local point = points and points[id]
                if screen.cupProjection and not point then
                    layer.art:SetVisibility(2)
                else
                    if point and point.height then effectAnchor(layer, point, points)
                    elseif point then layer.x, layer.y = point.x, point.y end
                    local frameIndex = math.max(1, math.floor((now - layer.start) / layer.clip.duration * #layer.clip.frames) + 1)
                    local texture = layer.clip.frames[frameIndex]
                    if texture and texture ~= layer.texture then
                        layer.art:SetBrushFromTexture(texture, false)
                        layer.texture = texture
                    end
                    if layer.texture then
                        layer.art:SetVisibility(3)
                        local scale = layer.cupHeight / glassCrop.height
                        local width, height = effectCanvas.width * scale, effectCanvas.height * scale
                        local pivotX = layer.x + (0.5 - glassPivot.X) * glassCrop.source * scale
                        local pivotY = layer.y + (0.5 - glassPivot.Y) * glassCrop.source * scale
                        move(layer.slot, pivotX - width / 2, pivotY - height / 2, width, height)
                    end
                end
            end
        end
    end
    return playing
end

local function discardHand(screen, cards, need, act)
    local discard = screen.discard
    local pageCount = math.ceil(#cards / 7)
    discard.page = math.min(discard.page, pageCount)
    discard.banner:SetVisibility(3)
    local marked, count, mask = {}, 0, 0
    for index, item in ipairs(cards) do
        if discard.marked[item.uid] then
            marked[item.uid] = true
            count = count + 1
            mask = mask | (1 << (index - 1))
        end
    end
    discard.marked = marked
    local page = pageCount > 1 and ("    Page %d / %d"):format(discard.page, pageCount) or ""
    if screen.discardReward then page=page.."  Coins +"..(need*screen.discardReward) end
    setText(discard.text, ("Choose cards to discard  %d / %d%s"):format(count, need, page))
    local ready = not screen.waiting and count == need
    showDuel(screen, ready, function() act("discard-cards", mask) end, "DISCARD")
    if discard.page > 1 then
        show(discard.prev, "Previous", function()
            discard.page = discard.page - 1
            screen.redraw = true
        end)
    end
    if discard.page < pageCount then
        show(discard.next, "Next", function()
            discard.page = discard.page + 1
            screen.redraw = true
        end)
    end
    return (discard.page - 1) * 7, count
end

local function showCardInfo(screen, item)
    local info = screen.cardInfo
    info.panel:SetVisibility(item and 3 or 2)
    if not item then return end
    local level = item.level == 3 and "MAX" or tostring(math.max(0, item.level) + 1)
    setText(info.title, item.name .. " Lv." .. level)
    setText(info.effect, item.description or "")
    local detail = item.details or ""
    setText(info.detail, detail)
    info.detail:SetVisibility(detail ~= "" and 3 or 1)
    local disabled = item.disabled or ""
    setText(info.gate, item.target == "passive" and "Passive  ·  The effect ends when it leaves your hand" or ("Required intoxication: %d%s"):format(item.required or item.gate,
        disabled ~= "" and ("  ·  " .. disabled) or ""))
end

local function animateCard(screen, card, hover)
    local face = card.face
    if not face or not card.display:IsVisible() then return end
    local selected = screen.targetCard and screen.targetCard.uid == card.uid or
        screen.swapping and screen.swapUid == card.uid
    local state = selected and "selected" or hover and "hover" or "idle"
    if not face.draw and face.animationState == state then return end
    local focused = state ~= "idle"
    card.placement:SetZOrder(selected and 6 or hover and 5 or 4)
    if face.clips then
        local clip = focused and face.clips.focused or face.draw and face.clips.draw or face.clips.idle
        face.widget:StopAllAnimations()
        face.widget:PlayAnimation(clip, 0, 1, 0, 1, false)
    else face.image:SetRenderTranslation({ X = 0, Y = focused and -14 or 0 }) end
    face.animationState, face.draw = state, false
end

function matchUI.beginCardUse(screen, cue, player, now)
    if cue.player ~= player then return nil end
    for _, card in ipairs(screen.cards) do
        local face = card.face
        if card.uid == cue.uid and face and face.texture and card.display:IsVisible() then
            local use = face.useMaterial
            if not use then
                use = screen.originalWidgets.cardMaterial(screen.root, true)
                if not screen.valid(use) then return nil end
                retainCardMaterial(screen, card, use)
                face.useMaterial = use
            end
            use:SetTextureParameterValue(FName("Texture"), face.texture)
            face.image:SetBrushFromMaterial(use)
            if face.clips then
                face.widget:StopAllAnimations()
                face.widget:PlayAnimation(face.clips.focused, 0, 1, 0, 1, false)
            end
            screen.cardInfo.panel:SetVisibility(2)
            return { face = face, since = now }
        end
    end
end

function matchUI.tickCardUse(use, now)
    local face = use.face
    local t = (now - use.since) / 0.55
    if t < 1 then
        face.image:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = math.min(1, (1 - t) * 2.25) })
        return true
    end
    if face.material then face.image:SetBrushFromMaterial(face.material)
    else face.image:SetBrushFromTexture(face.texture, false) end
    face.image:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = 1 })
    return false
end

local function rewardTexture(item, texture, width)
    item.image:SetBrushFromTexture(texture, false)
    item.image:SetDesiredSizeOverride({ X = width, Y = 400 })
end

local function clearRewards(sequence)
    sequence.layer:ClearChildren()
    sequence.layer:SetVisibility(2)
    sequence.items, sequence.panel, sequence.stage = {}, nil, nil
end

local function startRewards(screen, receipt, drinks, now)
    local sequence, widgets = screen.roundRewards, screen.originalWidgets
    local entries, special = {}, {}
    for _, drink in ipairs(drinks) do entries[#entries + 1] = { served = drink } end
    for _, card in ipairs(receipt.cards or {}) do
        local bonus = card.drink and card.id ~= "check" and card.id ~= "double" and card.id ~= "cool"
        local group = bonus and special or entries
        group[#group + 1] = card
    end
    for _, card in ipairs(special) do entries[#entries + 1] = card end
    if #entries == 0 then return end

    local ok, panel = pcall(widgets and widgets.rewardPanel)
    if not ok then
        local shade = screen.widget("/Script/UMG.Border", screen.owner)
        shade:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.75 })
        put(sequence.layer, shade, 0, 0, 1920, 1080)
        local row = screen.widget("/Script/UMG.HorizontalBox", screen.owner)
        put(sequence.layer, row, 210, 300, 1500, 380)
        panel = { row = row }
    else
        put(sequence.layer, panel.widget, 0, 0, 1920, 1080)
        panel.widget:SetVisibility(3)
    end

    for _, entry in ipairs(entries) do
        local drink = entry.served
        local bottle = drink and bottleTexture(drink.key, screen.valid)
        local cardKey = entry.id and cardTexture(entry.id, entry.level)
        local card = cardKey and locateAsset("/Game/Bacchus/Art/Prop/Card/" .. cardKey, screen.valid)
        if drink or card then
            local loaded, visual
            if not drink then loaded, visual = pcall(widgets and widgets.rewardVisual) end
            if not loaded then
                local image = screen.widget("/Script/UMG.Image", screen.owner)
                visual = { widget = image, image = image }
            end
            local fit = screen.widget("/Script/UMG.ScaleBox", screen.owner)
            fit:SetStretch(2)
            fit:SetStretchDirection(1)
            fit:SetContent(visual.widget)
            local cell = fit
            if drink then
                cell = screen.widget("/Script/UMG.VerticalBox", screen.owner)
                cell:AddChildToVerticalBox(fit):SetSize({ Value = 1, SizeRule = 1 })
                local caption = screen.widget("/Script/UMG.TextBlock", screen.owner)
                caption:SetFont(screen.state.Font)
                caption:SetJustification(1)
                setText(caption, drink.abv ~= nil and (drink.name .. "  " .. tostring(drink.abv) .. "°") or drink.name)
                local captionFit = screen.widget("/Script/UMG.ScaleBox", screen.owner)
                captionFit:SetStretch(2)
                captionFit:SetStretchDirection(1)
                captionFit:SetContent(caption)
                local footer = screen.widget("/Script/UMG.SizeBox", screen.owner)
                footer:SetHeightOverride(42)
                footer:SetContent(captionFit)
                cell:AddChildToVerticalBox(footer)
                visual.caption = caption
            end
            local slot = panel.row:AddChildToHorizontalBox(cell)
            slot:SetSize({ Value = 1, SizeRule = 1 })
            cell:SetVisibility(1)
            visual.widget:SetVisibility((bottle or card) and 3 or 2)
            visual.cell, visual.served, visual.bottle, visual.card = cell, drink, bottle, card
            sequence.items[#sequence.items + 1] = visual
        end
    end
    if #sequence.items == 0 then
        clearRewards(sequence)
        return
    end
    sequence.panel, sequence.stage = panel, #drinks > 0 and "serve" or "reveal"
    sequence.layer:SetVisibility(3)
    if panel.fadeIn then panel.widget:PlayAnimation(panel.fadeIn, 0, 1, 0, 1, false) end
    if panel.frame then pcall(function() panel.frame["Play FadeIn"](panel.frame) end) end
    if widgets and widgets.rewardSound then pcall(widgets.rewardSound, "Framein") end
    sequence.nextAt = now + (panel.fadeIn and panel.fadeIn:GetEndTime() or 0.625)
    screen.log(("Round reward animation · %d bottles · %d cards%s"):format(#drinks,
        #(receipt.cards or {}), panel.widget and " · original draw panel" or ""))
end

local function rewardClipPlaying(widget, animation)
    return animation and widget.IsAnimationPlaying and widget:IsAnimationPlaying(animation)
end

function matchUI.showRoundRewards(screen, view, now)
    local sequence = screen.roundRewards
    local eligible = view.settings.mode ~= "drunk" and (view.phase == "result" or view.phase == "ended") and view.resultRevealed ~= false
    local receipt = eligible and view["local"].rewards
    local key = receipt and (view.round .. ":" .. view.kind)
    if sequence.key ~= key then
        clearRewards(sequence)
        sequence.key = key
        if key then
            local drinks = {}
            for _, entry in ipairs(view.last and view.last.entries or {}) do
                if entry.id == view.selfId then drinks = entry.cups; break end
            end
            startRewards(screen, receipt, drinks, now)
        end
    end
    if not sequence.stage then return false end
    if sequence.stage == "drink" then
        local t = math.min(1, math.max(0, (now - sequence.servedAt) / 0.65))
        for _, item in ipairs(sequence.items) do
            if item.bottle then item.image:SetRenderTranslation({ X = 0, Y = 112 * (1 - t)^3 }) end
        end
    end
    if now < sequence.nextAt then return true end

    local play = screen.originalWidgets and screen.originalWidgets.rewardSound
    local panel = sequence.panel
    if sequence.stage == "serve" then
        if rewardClipPlaying(panel.widget, panel.fadeIn) then return true end
        for _, item in ipairs(sequence.items) do
            if item.served then
                item.cell:SetVisibility(3)
                if item.bottle then
                    rewardTexture(item, item.bottle, 400)
                    item.image:SetRenderTranslation({ X = 0, Y = 112 })
                end
            end
        end
        if play then pcall(play, "TrickCardServe") end
        sequence.stage, sequence.servedAt, sequence.nextAt = "drink", now, now + 0.75
    elseif sequence.stage == "drink" then
        sequence.stage, sequence.nextAt = "reveal", now + 0.85
    elseif sequence.stage == "reveal" then
        if rewardClipPlaying(panel.widget, panel.fadeIn) then return true end
        local duration, hasCards = 0, false
        for _, item in ipairs(sequence.items) do
            if item.card then
                hasCards = true
                item.cell:SetVisibility(3)
                if item.widget.ForceLayoutPrepass then item.widget:ForceLayoutPrepass() end
                rewardTexture(item, item.card, 225)
                item.image:SetRenderTranslation({ X = 0, Y = 0 })
                if item.change then item.widget:PlayAnimation(item.change, 0, 1, 0, 1, true) end
                duration = math.max(duration, item.change and item.change:GetEndTime() or 0.75)
            end
        end
        if hasCards then
            for _, item in ipairs(sequence.items) do if item.served then item.cell:SetVisibility(1) end end
            if play then pcall(play, "TakeTrickCard") end
        end
        sequence.stage, sequence.nextAt = "fade", now + duration + 0.8
    elseif sequence.stage == "fade" then
        for _, item in ipairs(sequence.items) do
            if rewardClipPlaying(item.widget, item.change) then return true end
        end
        if panel.fadeOut then panel.widget:PlayAnimation(panel.fadeOut, 0, 1, 0, 1, false) end
        if panel.frame then pcall(function() panel.frame["Play FadeOut"](panel.frame) end) end
        sequence.stage, sequence.nextAt = "finish", now + (panel.fadeOut and panel.fadeOut:GetEndTime() or 0.75)
    else
        if rewardClipPlaying(panel.widget, panel.fadeOut) then return true end
        clearRewards(sequence)
        return false
    end
    return true
end

-- Use the three frames and waits from CS_EVENT_020_Vomit without starting the solo story.
local function selfDrunkFrames(screen, elapsed)
    if elapsed and screen.drunkFrames == nil then
        local frames = {}
        for index = 1, 3 do
            local path = "/Game/Bacchus/EventScript/Event/EVENT_020/T_EVENT_020_00" .. index
            local ok, texture = pcall(locateAsset, path, screen.valid)
            if not ok or not texture then
                screen.log("Original player drunk frame unavailable: " .. path)
                screen.drunkFrames = false
                return
            end
            local image = screen.widget("/Script/UMG.Image", screen.owner)
            image:SetVisibility(2)
            image:SetBrushFromTexture(texture, false)
            put(screen.drunkLayers[1], image, -48, -27, 2016, 1134, 8)
            frames[index] = image
        end
        screen.drunkFrames = frames
        screen.log("Original player drunk animation loaded: CS_EVENT_020_Vomit")
    end
    if not screen.drunkFrames then return end
    local index = elapsed and (elapsed < 0.6 and 1 or elapsed < 1 and 2 or 3)
    if screen.drunkIndex == index then return end
    if screen.drunkIndex then screen.drunkFrames[screen.drunkIndex]:SetVisibility(2) end
    if index then screen.drunkFrames[index]:SetVisibility(4) end
    screen.drunkIndex = index
end

function matchUI.setDrunkPresentation(screen, elapsed, fade)
    selfDrunkFrames(screen, elapsed)
    fade = fade or 0
    local showFrame = elapsed ~= nil or (screen.drunkFrame == true and fade > 0)
    if showFrame ~= (screen.drunkFrame == true) then
        screen.drunkFrame = showFrame
        showCardFrame(screen)
    end
    local motion
    if elapsed then
        local amount = math.min(elapsed / 0.16, 1)
        motion = {
            X = math.sin(elapsed * 13) * 25 * amount, Y = math.sin(elapsed * 17) * 12 * amount,
            angle = math.sin(elapsed * 9) * 1.9 * amount, shear = math.sin(elapsed * 12) * 0.065 * amount
        }
    end
    if motion or screen.drunkMotion then
        for _, layer in ipairs(screen.drunkLayers) do
            layer:SetRenderTranslation({ X = motion and motion.X or 0, Y = motion and motion.Y or 0 })
            layer:SetRenderTransformAngle(motion and motion.angle or 0)
            layer:SetRenderShear({ X = motion and motion.shear or 0, Y = 0 })
        end
        screen.drunkMotion = motion ~= nil
    end
    if fade ~= (screen.drunkFade or 0) then
        for _, layer in ipairs(screen.drunkLayers) do layer:SetRenderOpacity(1 - fade) end
        screen.drunkFade = fade
    end
    return motion
end

function matchUI.waitForSettlement(screen, message)
    closeRuleHelp(screen)
    if not screen.settlementWaiting then
        screen.settlementWaiting = true
        screen.root:SetVisibility(0)
        for _, items in ipairs({ screen.cards, screen.cups, screen.choices, screen.targets }) do
            for _, item in ipairs(items) do hide(item) end
        end
        screen.cardInfo.panel:SetVisibility(2)
        screen.inspection:SetVisibility(2)
        screen.roundResult.panel:SetVisibility(2)
        if screen.duelHand then screen.duelHand:SetVisibility(2) end
        setText(screen.notice, "")
    end
    message = message or "Waiting for the other players' animations"
    if screen.settlementMessage ~= message then
        screen.settlementMessage = message
        setText(screen.state, message)
    end
end

local function animateResult(screen, view)
    if screen.originalScene then return end
    if not view.last or (view.phase ~= "result" and view.phase ~= "ended" and view.phase ~= "dice") then return end
    local key = ("%d %s"):format(view.last.round, view.last.kind)
    if key == screen.resultKey then return end
    screen.resultKey = key
    local sequence = {}
    for _, entry in ipairs(view.last.entries) do
        if entry.status ~= "" then sequence[entry.id] = "puke"
        elseif entry.animationCups > 0 then sequence[entry.id] = "cheers" end
    end
    for index, player in ipairs(view.players) do
        local column = screen.seats[index]
        local keyForSeat = sequence[player.id]
        if keyForSeat and (player.id ~= view.selfId or view.settings.mode == "duel") then
            column.animation = { kind = keyForSeat, since = os.clock(),
                after = view.winner == player.id and "win" or nil }
        end
    end
end

local function animate(screen)
    for _, column in ipairs(screen.seats) do
        local clip = column.animation
        if clip then
            local flipbook = screen.animations[clip.kind]
            local elapsed = os.clock() - clip.since
            local duration = flipbook and flipbook:GetTotalDuration() or 0
            if elapsed < duration then
                local sprite = flipbook:GetSpriteAtTime(elapsed, true)
                local texture = screen.valid(sprite) and sprite.BakedSourceTexture or nil
                if screen.valid(texture) and texture ~= clip.frame then
                    column.motion:SetBrushFromTexture(texture, false)
                    column.motion:SetVisibility(4)
                    column.art:SetVisibility(2)
                    clip.frame = texture
                end
            else
                column.motion:SetVisibility(2)
                column.art:SetVisibility(column.face and 4 or 2)
                column.animation = clip.after and { kind = clip.after, since = os.clock() } or nil
            end
        end
    end
end

local phaseName = {
    dice = "Rolling for first turn", direction = "Choose the turn direction",
    act = "Glasses and cards", result = "Everyone drinks", ended = "Match results"
}

local function diceFace(screen, point)
    local panel = screen.dice
    local hasDigits = drawDigits(screen, panel.digits, point)
    panel.faceDigits:SetVisibility(hasDigits and 3 or 2)
    panel.face:SetVisibility(hasDigits and 2 or 3)
    setText(panel.face, point and tostring(point) or "?")
end

local function otherDice(screen, view, dice)
    local candidates, others = {}, {}
    if dice then
        for _, seat in ipairs(dice.candidates) do candidates[seat] = true end
        for _, player in ipairs(view.players) do
            if player.id ~= view.selfId and not player.departed then
                local id = tostring(player.id)
                local point = dice.results[id]
                if not point and not candidates[player.id] then
                    for i = #dice.history, 1, -1 do
                        point = dice.history[i][id]
                        if point then break end
                    end
                end
                if point or candidates[player.id] then
                    others[#others + 1] = { name = screen.placeById[player.id], point = point }
                end
            end
        end
    end
    for index, row in ipairs(screen.dice.others) do
        local player = others[index]
        local hasDigits = player and drawDigits(screen, row.digits, player.point)
        row.name:SetVisibility(player and 3 or 2)
        row.score:SetVisibility(player and not hasDigits and 3 or 2)
        row.number:SetVisibility(hasDigits and 3 or 2)
        if player then
            setText(row.name, player.name)
            setText(row.score, player.point and tostring(player.point) or "To roll")
        end
    end
    return candidates
end

-- The host sends candidate sets only to the deciding seat.
-- Hand faces come only from the private view of the player controlling Fam.
function matchUI.showGuestHand(screen,d,view,act,selecting)
    local count
    if view.settings.mode=="duel" then
        for _,p in ipairs(view.players) do
            if p.role=="guest" and p.id~=view.selfId then count=p.cards end
        end
    end
    d.handCountBg:SetVisibility(count and d.green and 3 or 2)
    d.handCount:SetVisibility(count and 3 or 2)
    if count then setText(d.handCount,("Guest's hand: %d"):format(count)) end
    local cards=count and view["local"].candidates or {}
    local rows=math.ceil(#cards/7)
    -- Match the waiting hand's 85px cards and 38px step. Keep the whole stack over its badge.
    local step=math.min(38,267/math.max(1,#cards-1))
    local selected=d.selected and cards[d.selected]
    local buttons,hasActive={},false
    for i,item in ipairs(cards) do
        local c=d.handCards[i] or d.addHandCard()
        local row,col=(i-1)//7,(i-1)%7
        local n=math.min(7,#cards-row*7)
        local pitch,gap=math.min(300,604/rows),227
        local x=selecting and 960+(col-(n-1)/2)*gap or 211+(i-(#cards+1)/2)*step
        local y=selecting and 495-rows*pitch/2+row*pitch or 876
        local h=selecting and pitch-60 or 85
        local w=h*218/298
        if not selecting then
            c.preview={x=x-w/2,y=y,width=w,height=h,item=item}
        end
        local key=cardTexture(item.id,item.level)
        local texture=key and (screen.cardTextureCache[key] or locateAsset("/Game/Bacchus/Art/Prop/Card/"..key,screen.valid))
        if texture then
            screen.cardTextureCache[key]=texture
            c.face:SetBrushFromTexture(texture,false)
            move(c.faceSlot,x-w/2,y,w,h)
            c.face:SetVisibility(3)
        end
        local passive=item.target=="passive"
        local marked=selecting and selected and selected.id==item.id
        local rank=passive and "Passive" or item.level<0 and "Locked" or "Lv."..(item.level+1)
        setText(c.name,(marked and "✓ " or "")..item.name..(selecting and ("  "..rank) or ""))
        c.name:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=marked and {R=.05,G=1,B=.65,A=1} or {R=1,G=.94,B=.88,A=1}})
        if selecting then
            move(c.nameSlot,x-gap/2+3,y+h,gap-6,60)
        elseif not texture then
            move(c.nameSlot,x-w/2,y,math.min(w,step),h)
        end
        c.name:SetVisibility((selecting or not texture) and 3 or 2)
        if selecting and not passive then
            hasActive=true
            moveControl(c.hit,x-gap/2+3,y,gap-6,pitch)
            show(c.hit,"",not screen.waiting and function() d.selected=i;screen.redraw=true end or nil)
            buttons[#buttons+1]=c.hit
        end
    end
    if not selecting then return end
    local limiting=view.rules[1].key=="limit"
    local name=limiting and "Limit" or "Ban"
    move(d.titleSlot,310,85,1300,84)
    setText(d.title,not count and ("Waiting for Femme to pick a card for "..name) or
        (limiting and "Limit  ·  Pick the only card allowed this round" or "Ban  ·  Pick the card to ban this round"))
    if count then
        d.handInfo:SetVisibility(3)
        setText(d.handInfo,not hasActive and "The Guest has no active cards, so there is nothing to pick this round." or
            selected and (selected.name..":  "..selected.description.."  "..(selected.details or "")) or
            "Click an active card. Every copy of it is affected this round.")
        moveControl(d.accept,790,910,340,66)
        show(d.accept,hasActive and ("Confirm "..name) or "Continue",not screen.waiting and
            (selected or not hasActive) and function() act("designate-card",d.selected or 0) end or nil)
        buttons[#buttons+1]=d.accept
    end
    return buttons
end

function matchUI.renderDuel(screen,view,act)
    local phase=view.phase
    local rule=phase=="choose-rule" or phase=="review-rule"
    local menu=phase=="choose-menu" or phase=="review-menu"
    local d=screen.duelPanel
    if not d and view.settings.mode=="duel" then d=screen.buildDuel() end
    if d then
        for _,c in ipairs(d.handCards) do
            c.preview=nil
            c.faceSlot:SetZOrder(2)
            c.face:SetVisibility(2);c.name:SetVisibility(2);hide(c.hit)
        end
        d.handInfo:SetVisibility(2)
        move(d.titleSlot,450,488,1020,88)
        moveControl(d.accept,635,926,280,62)
        d.reviewPage:SetVisibility(2)
        d.rewardCoin:SetVisibility(2)
        move(d.moneySlot,74,40,320,76)
        move(d.balanceSlot,94,45,210,64)
    end
    if not rule and not menu then
        local balance=view.settings.mode=="duel" and (phase=="act" or phase=="result" or phase=="ended")
        local souls=view.settings.mode=="duel" and phase=="souls"
        if d then
            d.layer:SetVisibility((balance or souls) and 4 or 2)
            d.key=nil
            if balance or souls then
                matchUI.showGuestHand(screen,d,view,act,false)
                d.shade:SetVisibility(2)
                for _,button in ipairs(d.buttons) do hide(button) end
                for _,item in ipairs(d.items) do
                    for _,part in ipairs({item.bg,item.mark,item.rail,item.name,item.kind,item.detail,item.reward}) do part:SetVisibility(2) end
                    for _,art in ipairs(item.art) do
                        art.image:SetVisibility(2);art.name:SetVisibility(2);art.degree:SetVisibility(2)
                        if art.number then art.number:SetVisibility(2) end
                    end
                end
                setText(d.title,"")
                d.money:SetVisibility(balance and d.moneyTexture and 3 or 2)
                setText(d.balance,balance and tostring(view.coins or 0) or "")
            end
        end
        return
    end
    d=d or screen.buildDuel()
    d.layer:SetVisibility(4)
    d.shade:SetVisibility(3)
    local own=view.active==view.selfId
    local review=phase=="review-rule" or phase=="review-menu"
    local rack=own and phase=="review-menu"
    local confirming=own and review
    d.shade:SetVisibility(confirming and 2 or 3)
    if confirming then
        move(d.moneySlot,16,394,420,98)
        move(d.balanceSlot,64,399,226,88)
        d.rewardCoin:SetVisibility(rack and d.hasCoin and 3 or 2)
    end
    local key=tostring(view.round)..phase..tostring(view.version)
    if d.key~=key then d.key,d.selected=key,nil end
    for _,b in ipairs(d.buttons) do hide(b) end
    local options=review and (rule and view.rules or {view.offer}) or
        (rule and view["local"].duelRules or view["local"].duelMenus)
    d.money:SetVisibility(d.moneyTexture and 3 or 2)
    setText(d.balance,tostring(view.coins or 0))
    local title=rule and "Deception" or "drink menu"
    setText(d.title,own and "" or
        (review and "Waiting for the Guest to confirm the "..title or "Waiting for Femme to choose a "..title))
    for i,item in ipairs(d.items) do
        local value=own and options and options[i]
        local x=review and 475 or rule and 397 or 88+(i-1)*884
        local y=review and 685 or rule and 104+(i-1)*268 or 268
        local w,h=review and 970 or rule and 1126 or 860,review and 238 or rule and 264 or 510
        for _,part in ipairs({item.name,item.kind,item.detail,item.reward}) do part:SetVisibility(value and 3 or 2) end
        item.bg:SetVisibility(value and 3 or 2)
        item.mark:SetVisibility(value and d.selected==i and 3 or 2)
        local rail=(review or d.selected==i) and d.pink or d.green
        item.rail:SetVisibility(value and rail and 3 or 2)
        if value and rail then item.rail:SetBrushFromTexture(rail,false) end
        item.name:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=rail and {R=.02,G=.006,B=.013,A=1} or {R=1,G=1,B=1,A=1}})
        setText(item.kind,value and rule and "Femme's Deception" or "")
        setText(item.name,value and (rule and value.name or review and "Each player gets" or "Drink menu · Each player gets") or "")
        local reward=value and menu and (review and view.menuReward or view["local"].duelRewards and view["local"].duelRewards[i])
        setText(item.reward,reward and ((rack and d.hasCoin and "+ " or "Coins  +")..reward) or "")
        item.detail:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=rack and
            {R=1,G=.97,B=.94,A=1} or {R=1,G=.13,B=.37,A=1}})
        local menuDetail=(value and menu and review and view.menuBreakdown) or nil
        local detailText=value and rule and value.description or ""
        if menuDetail then
            detailText=("Base points: %g    Matching: ×%g\nSpecial drinks: %g"):format(menuDetail.base,((menuDetail.sameCount or 1)+1)/2,menuDetail.special)
        end
        -- Two lines keep a long description larger than one line scaled to the box.
        setText(item.detail,rule and table.concat(fit.wrap(detailText,46),"\n") or detailText)
        if value then
            move(item.bgSlot,x,y,w,h)
            move(item.markSlot,x+w-124,y+(rule and 101 or 40),76,68)
            move(item.kindSlot,x+110,y+(review and 12 or 35),w-220,48)
            local barY=y+(review and (rule and 58 or 24) or rule and 86 or 46)
            move(item.railSlot,x+w*.175,barY,w*.65,55)
            move(item.nameSlot,x+w*.2,barY-2,w*.6,56)
            move(item.detailSlot,x+54,review and (menu and 775 or 808) or y+144,menu and review and 600 or w-108,review and (menu and 104 or 72) or 72)
            -- Reserve the bottom strip inside each candidate for its reward.
            move(item.rewardSlot,menu and review and 1245 or x+80,menu and review and 802 or y+h-82,menu and review and 135 or w-160,56)
            if not review then
                local b=d.buttons[i]
                moveControl(b,x,y,w,h)
                show(b,"",not screen.waiting and function() d.selected=i;screen.redraw=true end or nil)
            end
        end
        for j,art in ipairs(item.art) do
            local drink=value and menu and value[j]
            art.name:SetVisibility(drink and 3 or 2)
            local textured=rack and drink and art.digits and drawDigits(screen,art.digits,drink.abv)
            if art.number then art.number:SetVisibility(textured and 3 or 2) end
            art.degree:SetVisibility(drink and not textured and 3 or 2)
            local texture=drink and bottleTexture(drink.key,screen.valid)
            art.image:SetVisibility(texture and 3 or 2)
            setText(art.name,drink and drink.name or "")
            setText(art.degree,drink and (drink.abv.."°") or "")
            if drink then
                if texture then art.image:SetBrushFromTexture(texture,false) end
                if rack then
                    local center=960+(j-2)*116
                    move(art.slot,center-206,230,412,412)
                    art.name:SetVisibility(2)
                    move(art.degreeSlot,center-54,253,108,90)
                    art.degree:SetRenderScale({X=1.8,Y=1.8})
                    art.degree:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor={R=1,G=.96,B=.79,A=1}})
                    setText(art.degree,tostring(drink.abv))
                else
                    art.degree:SetRenderScale({X=1,Y=1})
                    art.degree:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor={R=1,G=.035,B=.23,A=1}})
                    local left=x+58+(j-1)*248
                    move(art.slot,left+24,y+120,200,200)
                    -- Leave a clear gap below each bottle before the name and degree.
                    move(art.nameSlot,left,y+320,248,49)
                    move(art.degreeSlot,left,y+370,248,46)
                end
            end
        end
    end
    if confirming then
        d.reviewPage:SetVisibility(4)
        if screen.duelHand then screen.duelHand:SetVisibility(3) end
        local cost=view.rerollCost or 0
        setText(d.changeLabel,"Refresh")
        setText(d.price,cost<0 and "" or tostring(cost))
        d.changeLabel:SetVisibility(3)
        d.price:SetVisibility(3)
        local function paint(b,texture)
            if texture then b.strip:SetBrushFromTexture(texture,false) end
            b.strip:SetVisibility(texture and 3 or 2)
        end
        paint(d.menuChange,d.menuChange.focus or d.menuChange.normal)
        paint(d.menuAccept,d.menuAccept.normal or d.menuAccept.focus)
        show(d.menuAccept,rule and "Accept" or "This One",not screen.waiting and function() act("lock-in",0) end or nil)
        show(d.menuChange,"",not screen.waiting and cost>=0 and view.coins>=cost and function() act(rule and "change-rule" or "reroll") end or nil)
    elseif own then
        local price=view.rerollCost
        if price then
            show(d.change,"Refresh options: "..price.." coins",not screen.waiting and view.coins>=price and function()
                act("refresh-options")
            end or nil)
        end
        show(d.accept,"Accept",not screen.waiting and d.selected and function()
            act(phase,d.selected)
        end or nil)
    end
    local selecting=phase=="choose-menu" and view["local"].candidates~=nil and not view["local"].duelMenus
    if selecting then
        for _,b in ipairs(d.buttons) do hide(b) end
    end
    return matchUI.showGuestHand(screen,d,view,act,selecting) or d.buttons
end

function matchUI.lustFace(screen)
    if screen.lust and screen.valid(screen.lust.texture) then return screen.lust end
    local stem="T_GHOST_A_01_SpecialTrick_070"
    local texture=locateAsset(ghostArt.."Texture/"..stem.."/"..stem.."_0001",screen.valid) or soulTexture(screen,"asmoretto")
    if texture then
        screen.lust={texture=texture,aspect=1,bounds={x=.5,w=.34,h=.52,top=.2},animated=true}
        return screen.lust
    end
end

local function renderSoulChoices(screen, view, act)
    local souls, personal = screen.dice.souls, view["local"]
    local options = personal.soulOptions or {}
    local active = view.phase == "souls" and not screen.dice.roll and #options > 0
    souls.layer:SetVisibility(active and 4 or 2)
    if active then souls.since = souls.since or os.clock()
    else souls.since, souls.frame = nil, nil end
    local duel=view.settings.mode=="duel"
    local slots=duel and #options>0 and #options or 3
    local required=slots==5 and 3 or 1
    local step=duel and active and #(view.activeSouls or {}) or -1
    if souls.step~=step then
        souls.mask,souls.count,souls.step=0,0,step
    end
    if souls.slots~=slots then
        souls.slots,souls.wide=slots,slots==5
        local w=39+239*slots
        local x=math.floor((1920-w)/2)
        move(souls.backingSlot,x,698,w,198)
        move(souls.backgroundSlot,x,698,w,198)
        for i,icon in ipairs(souls.icons) do
            local left=x+21+(i-1)*239
            moveControl(souls.choices[i],left,701,236,192)
            move(icon.markSlot,left+116,706,52,50)
            move(icon.iconSlot,left+43,704,150,150)
            move(icon.captionSlot,left+6,854,224,36)
        end
    end
    if not active then souls.mask,souls.count=0,0 end
    souls.mask,souls.count=souls.mask or 0,souls.count or 0
    hide(souls.skip)
    if active and duel then
        show(souls.skip,"Accept",not screen.waiting and souls.count==required and function() act("duel-souls",souls.mask) end or nil)
    elseif active then show(souls.skip, "Skip", not screen.waiting and function() act("choose-soul", 0) end or nil) end
    for index, choice in ipairs(souls.choices) do
        hide(choice)
        local option = active and options[index]
        local icon = souls.icons[index]
        icon.option = option
        local key = option and option.key or nil
        if icon.key ~= key then
            icon.key, souls.frame = key, nil
            icon.widget:SetVisibility(2)
            setText(icon.caption, option and option.name or "")
        end
        local bit=1 << (index-1)
        local checked=duel and (souls.mask & bit)~=0
        icon.mark:SetVisibility(checked and 3 or 2)
        if option and duel then
            show(choice,"",not screen.waiting and (checked or souls.count<required) and function()
                souls.mask=souls.mask ~ bit
                souls.count=souls.count+(checked and -1 or 1)
                screen.redraw=true
            end or nil)
        elseif option then show(choice, "", not screen.waiting and function() act("choose-soul", index) end or nil) end
    end
    if active then animateSouls(screen, os.clock()) else showSoulInfo(screen, "soul") end
end

local function renderDice(screen, view, act)
    local panel = screen.dice
    local direction = view.phase == "direction"
    local choosingSoul = view.phase == "souls"
    local roll = panel.roll
    local active = view.phase == "dice" or choosingSoul or direction or roll ~= nil
    for _, widget in ipairs({ panel.backdrop, panel.title, panel.status }) do
        widget:SetVisibility(active and 3 or 2)
    end
    panel.background:SetVisibility(active and panel.hasBackground and 3 or 2)
    hide(panel.primary)
    hide(panel.secondary)
    renderSoulChoices(screen, view, act)
    if choosingSoul and view.settings.mode=="duel" then
        setText(panel.status,"")
        panel.face:SetVisibility(2)
        panel.faceDigits:SetVisibility(2)
        panel.background:SetVisibility(2)
        panel.backdrop:SetVisibility(2)
        setText(panel.title,view["local"].soulOptions and (panel.souls.wide and ("Choose starting souls  %d / 3"):format(panel.souls.count) or ("Three glasses down: choose a soul  %d / 1"):format(panel.souls.count)) or "Waiting for the Guest to choose souls")
        return
    end
    local dice = active and view.dice
    local candidates = otherDice(screen, view, dice)
    if not active then
        panel.face:SetVisibility(2)
        panel.faceDigits:SetVisibility(2)
        return
    end
    setText(panel.status, "")
    if roll then
        local record = (view.lastRolls or {})[tostring(view.selfId)]
        if record and record.revision > roll.revision then roll.point = record.point end
        setText(panel.title, "Your Roll")
        setText(panel.status, roll.landed and "Result is in" or "Rolling…")
        return
    end
    local ownId = tostring(view.selfId)
    local ownPoint = dice.results[ownId]
    if not ownPoint and (choosingSoul or direction) then
        for index = #dice.history, 1, -1 do
            ownPoint = dice.history[index][ownId]
            if ownPoint then break end
        end
    end
    diceFace(screen, ownPoint)

    if choosingSoul then
        setText(panel.title, "Roll Results")
        if not view["local"].soulOptions then setText(panel.status, "Waiting for other players") end
    elseif direction then
        setText(panel.title, view.active == view.selfId and "You go first" or "First to act: " .. screen.placeById[view.active])
        if view.active == view.selfId then
            moveControl(panel.primary, 676, 606, 264, 57)
            show(panel.primary, "Clockwise", function() act("direction", 1) end)
            show(panel.secondary, "Counterclockwise", function() act("direction", -1) end)
        else
            setText(panel.status, "Waiting for the first player to choose a direction")
        end
    else
        local title = #dice.history > 0 and "Tied for highest. Roll again" or
            ({ penalty = "Roll for first turn of the penalty round", win = "Roll to decide the winner" })[dice.kind] or "Roll for first turn"
        setText(panel.title, title)
        moveControl(panel.primary, 828, 606, 264, 57)
        if not ownPoint and candidates[view.selfId] and not screen.waiting then
            show(panel.primary, "Roll", function()
                if act("roll") then
                    panel.roll = { since = os.clock(), revision = view.version or 0, sides = view.diceSides or 6 }
                    screen.redraw = true
                end
            end)
        else setText(panel.status, "Waiting for other players to roll") end
    end
end

local function animateDice(screen, now)
    local panel, roll = screen.dice, screen.dice.roll
    if not roll then return end
    local elapsed = now - roll.since
    local point
    if elapsed >= 0.7 and roll.point then
        point = roll.point
        setText(panel.status, "Result is in")
        roll.landed = roll.landed or now
    else
        local time = math.min(elapsed, 0.7)
        point = (math.floor(time * (25 - time * 12)) * 5 + 2) % roll.sides + 1
    end
    if panel.displayPoint ~= point then
        panel.displayPoint = point
        diceFace(screen, point)
    end
    if (roll.landed and now - roll.landed >= 0.52) or (not roll.landed and elapsed >= 4) then
        panel.roll, panel.displayPoint = nil, nil
        screen.redraw = true
    end
end

function matchUI.canViewStatus(screen, view)
    return screen.statusAvailable and view.phase == "act" and view.active == view.selfId and
        not (screen.shuffle or screen.dice.roll or view["local"].overflow or screen.waiting or screen.cupConfirmation)
end

function matchUI.duelChoosing(view)
    if view.settings.mode~="duel" then return false end
    local phase=view.phase
    return phase=="choose-rule" or phase=="choose-menu" or phase=="review-rule" or phase=="review-menu" or phase=="souls"
end

function matchUI.refresh(screen, view, act, leave, message)
    screen.duelChoosing=matchUI.duelChoosing(view)
    screen.settlementWaiting, screen.settlementMessage = nil, nil
    screen.targets = {}
    if message and screen.dice.roll then screen.dice.roll, screen.dice.displayPoint = nil, nil end
    local canAct = view.phase == "act" and view.active == view.selfId and not screen.dice.roll
    local personal = view["local"]
    local spectating = false
    for _, seat in ipairs(view.players) do
        if seat.id == view.selfId and seat.lives == 0 then spectating = true; break end
    end
    if spectating then
        canAct = false
        screen.targetCard, screen.swapUid, screen.swapping = nil, nil, nil
        screen.cardInfo.panel:SetVisibility(2)
    end
    local inspecting = screen.statusView
    screen.discardReward=view.discardReward
    local discarding = canAct and personal.overflow
    if view.settings.mode=="duel" and view.phase=="act" then screen.ruleReveal.acceptedRound=view.round end
    local accepted = view.kind == "penalty" or #view.rules == 0 or screen.ruleReveal.acceptedRound == view.round
    local ready = view.phase == "act" and accepted and
        not (screen.dice.roll or inspecting or discarding or screen.ruleReveal.help)
    if ready and (not screen.originalScene or not screen.glass) then screen.shuffled = view.shuffleId end
    glassShuffle.prepare(screen, view, ready, function()
        local clip = locateAsset(glassAnimation .. "START", screen.valid)
        return clip, clip and clip:GetTotalDuration()
    end)
    local canChoose = canAct and not screen.shuffle and not personal.overflow and not screen.waiting and not screen.cupConfirmation
    if not canChoose or not personal.canSwap or screen.targetCard then screen.swapping, screen.swapUid = nil, nil end
    local swapping = screen.swapping
    local reserveSwap = canChoose and personal.canSwap and not inspecting and not screen.targetCard and
        not screen.ruleReveal.help and accepted or false
    local card = not inspecting and screen.targetCard or nil
    local picking = ready and canChoose and card and card.target == "player"
    positionHandActions(screen, reserveSwap, picking and screen.originalScene)
    local compactHand = view.phase == "act" and not canAct and personal.selected > 0
    screen.compactHand = compactHand
    local count, need, cupMask = cupSelection(screen, view, canAct and not personal.overflow)
    local controls = {}
    screen.root:SetVisibility(0)
    matchUI.syncTable(screen, view)
    if screen.duelHand then screen.duelHand:SetVisibility(screen.cupConfirmation and 3 or 2) end
    screen.discard.banner:SetVisibility(2)
    screen.inspection:SetVisibility(2)
    if not discarding then screen.discard.marked, screen.discard.page = {}, 1 end
    for _, items in ipairs({ screen.cards, screen.cups, screen.choices }) do
        for _, item in ipairs(items) do hide(item) end
    end

    renderPlayers(screen, view, act, picking)
    renderDice(screen, view, act)
    renderOffer(screen, view, os.clock())
    local ruleRevealing = showRuleReveal(screen, view, os.clock())
    local helping = screen.ruleReveal.help ~= nil
    local showRules = not inspecting and (not ruleRevealing or helping) and view.kind ~= "penalty" and
        (view.phase == "act" or view.phase == "result")
    renderRuleRail(screen, view, showRules and not picking)
    local state = phaseName[view.phase] or ""
    if view.phase == "act" then
        state = canAct and ("Your turn  ·  Glasses chosen %d / %d"):format(count, need) or
            ("Now acting: " .. (screen.placeById[view.active] or nameAt(view, view.active)))
        state = ("Round %d%s  ·  %s"):format(view.round, view.kind == "penalty" and " penalty" or "", state)
    end
    if swapping then state = "Cursed Soul  ·  Choose a card to swap" end
    if screen.shuffle then state = "Shuffling the glasses" end
    if picking then state = "Click an opponent's portrait to target them" end
    setText(screen.state, (ruleRevealing or inspecting or discarding or view.phase == "dice" or view.phase == "souls" or
        view.phase == "direction" or screen.dice.roll)
        and "" or state)
    setText(screen.hand, view.phase == "act" and not spectating and not screen.cupConfirmation and #personal.cards > 0 and
        (not screen.originalScene and not discarding and "Your cards" or "") or "")
    local hint = picking and "" or card and ("Choose a target:  " .. card.name) or (not screen.originalScene and view.log[#view.log] or "")
    screen.noticeText = message or (screen.dice.roll and "" or hint)
    setText(screen.notice, screen.noticeText)

    if inspecting then
        screen.cardInfo.panel:SetVisibility(2)
        show(screen.status, "Back", function()
            screen.statusView, screen.redraw = nil, true
        end)
    elseif view.phase == "act" and not screen.dice.roll and not ruleRevealing then
        if not helping and matchUI.canViewStatus(screen, view) then
            show(screen.status, "View Status", function()
                screen.statusView, screen.redraw = true, true
            end)
        end
        local pageOffset, markedCount = 0, 0
        if discarding then pageOffset, markedCount = discardHand(screen, personal.cards, personal.discardNeed, act)
        elseif not picking then renderCups(screen, view, canChoose and not swapping, card, act, count, need) end
        if swapping then
            show(screen.cancel, "Cancel Swap", function()
                screen.swapping, screen.swapUid, screen.redraw = nil, nil, true
            end)
            if screen.swapUid then
                show(screen.useCard, "Confirm Swap", function()
                    local uid = screen.swapUid
                    screen.swapping, screen.swapUid, screen.redraw = nil, nil, true
                    act("swap-card", uid)
                end)
            end
        elseif canAct and not screen.shuffle and not discarding and not card and not screen.cupConfirmation then
            if canChoose and personal.canSwap and not helping then
                local price=personal.cost
                show(screen.cancel, price and ("Swap: "..price.." coins") or "Free Swap", (not price or view.coins>=price) and function()
                    screen.swapping, screen.redraw = true, true
                end or nil)
            end
            local ready = canChoose and need > 0 and count == need
            showDuel(screen, ready, function() act("confirm-cups", cupMask) end)
        end
        local visibleCards = (spectating or screen.cupConfirmation) and 0 or
            (discarding and math.min(7, #personal.cards - pageOffset) or #personal.cards)
        for index = 1, math.min(visibleCards, #screen.cards) do
            local item = personal.cards[index + pageOffset]
            local control = screen.cards[index]
            local text = item.name .. "\n" .. (item.level >= 0 and ("Lv.%d"):format(item.level + 1) or
                ("Needs %d"):format(item.gate))
            local run
            local marked = swapping and screen.swapUid == item.uid or discarding and screen.discard.marked[item.uid]
            if swapping then
                run = function()
                    screen.swapUid = not marked and item.uid or nil
                    screen.redraw = true
                end
            elseif discarding and not screen.waiting and (marked or markedCount < personal.discardNeed) then
                run = function()
                    screen.discard.marked[item.uid] = not marked or nil
                    screen.redraw = true
                end
            elseif canChoose and item.disabled == "" then
                run = function()
                    screen.targetCard = item
                    screen.redraw = true
                end
            end
            presentCard(screen, control, item, text, run, marked)
            if screen.originalScene then positionHandCard(control, index, visibleCards, discarding, compactHand, reserveSwap) end
        end
        if card and canChoose then
            show(screen.cancel, "Back", function()
                screen.targetCard = nil
                screen.redraw = true
            end)
            if card.target == "none" then show(screen.useCard, "Use", function() act("play", card.uid) end) end
        end
    end
    screen.roundResult.onClose = leave
    local handControls = {}
    for index = #screen.cards, 1, -1 do handControls[#handControls + 1] = screen.cards[index] end
    local helpControls = {}
    for _, entry in ipairs(screen.ruleRail.entries) do helpControls[#helpControls + 1] = entry.help end
    local groups = inspecting and { { screen.status } } or ruleRevealing and { { screen.ruleReveal.accept } } or
        { helpControls, screen.choices, handControls, screen.targets, screen.cups,
            { screen.dice.primary, screen.dice.secondary, screen.dice.souls.skip }, screen.dice.souls.choices }
    if ruleRevealing and view.phase=="choose-menu" then
        local panel=screen.duelPanel
        if panel then
            panel.layer:SetVisibility(2)
            for _,b in ipairs(panel.buttons) do hide(b) end
        end
        groups={}
    else
        local duelButtons=matchUI.renderDuel(screen,view,act)
        if duelButtons then groups={duelButtons} end
    end
    for _, group in ipairs(groups) do
        for _, item in ipairs(group) do
            if item.run and item.display:IsVisible() then controls[#controls + 1] = item end
        end
    end
    screen.controls = controls
    animateResult(screen, view)
end

function matchUI.loadArt(screen)
    local textures = {}
    local check=locateAsset("/Game/Bacchus/Art/UI/MainGame/BeforeStart/T_CardCheck",screen.valid)
    if check then for _,icon in ipairs(screen.dice.souls.icons) do icon.mark:SetBrushFromTexture(check,false) end end
    local background = matchUI.detailBackground(screen.valid)
    local ribbon = locateAsset("/Game/Bacchus/Art/UI/MainGame/BeforeStart/T_MainGame_BeforeStart_V2_Obi", screen.valid)
    if background then
        screen.dice.background:SetBrushFromTexture(background, false)
        screen.dice.hasBackground = true
        screen.dice.souls.background:SetBrushFromTexture(background, false)
        screen.dice.souls.background:SetVisibility(3)
        screen.drinkInfo.background:SetBrushFromTexture(background, false)
        screen.drinkInfo.background:SetVisibility(3)
    end
    if ribbon then
        screen.drinkInfo.ribbon:SetBrushFromTexture(ribbon, false)
        screen.drinkInfo.ribbon:SetVisibility(3)
        screen.drinkInfo.name:SetColorAndOpacity(detailTitleInk)
    end
    local ruleBar = not screen.ruleRail.native and
        locateAsset("/Game/Bacchus/Art/UI/Daialogue/DialogueBox_Obi_White", screen.valid)
    local help = locateAsset("/Game/Bacchus/Art/UI/Common/Texture/HELP_ICON", screen.valid)
    if help then
        for _, row in ipairs(screen.roundResult.rows) do
            local icon = screen.widget("/Script/UMG.Image", screen.owner)
            icon:SetBrushFromTexture(help, false)
            -- The stock texture includes a transparent margin around its circle.
            icon:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
            icon:SetRenderScale({ X = 1.8, Y = 1.8 })
            icon:SetVisibility(3)
            row.help:SetContent(icon)
        end
    end
    for _, entry in ipairs(screen.ruleRail.entries) do
        if ruleBar then entry.bar:SetBrushFromTexture(ruleBar, false) end
        if help then
            entry.icon:SetBrushFromTexture(help, false)
            entry.icon:SetVisibility(3)
            entry.help.button:SetBackgroundColor({ R = 1, G = 1, B = 1, A = 0 })
        end
        if help or screen.ruleRail.nativeHelp then entry.helpText = "" end
    end
    local heading = locateAsset(headingFont, screen.valid)
    if heading then
        local labels = { screen.roundResult.winner, screen.timer.text }
        if not screen.ruleRail.native then
            labels[#labels + 1] = screen.ruleRail.heading
            for _, entry in ipairs(screen.ruleRail.entries) do labels[#labels + 1] = entry.name end
        end
        for _, text in ipairs(labels) do
            local font = text.Font
            font.FontObject = heading
            text:SetFont(font)
        end
    end
    local divider = locateAsset("/Game/Bacchus/Art/UI/GameOver/line_0316", screen.valid)
    if divider then
        for _, row in ipairs(screen.roundResult.rows) do
            row.line:SetBrushFromTexture(divider, false)
            row.divider = true
            row.line:SetVisibility(row.help:IsVisible() and 3 or 2)
        end
    end
    local separator = locateAsset(boardArt .. "shikiri", screen.valid)
    if separator then
        for _, part in ipairs(screen.drunkBoard.separators) do
            part.widget:SetBrushFromTexture(separator, false)
            part.texture = separator
        end
    end
    local scoreLine = locateAsset(boardArt .. "line_Dup", screen.valid) or
        locateAsset(boardArt .. "line_Dup_0", screen.valid)
    if scoreLine then
        for _, lane in ipairs(screen.drunkBoard.lanes) do
            if lane.line then lane.line:SetBrushFromTexture(scoreLine, false) end
        end
    end
    if screen.originalScene then
        local frame = locateAsset(framePath, screen.valid)
        if frame then
            screen.cardFrame:SetBrushFromTexture(frame, false)
            screen.cardFrameReady = true
        end
        screen.discard.checkTexture = locateAsset("/Game/Bacchus/Art/UI/MainGame/BeforeStart/T_CardCheck", screen.valid)
        screen.confirm.idleTexture = locateAsset(handArt .. "01_normal_psd/" ..
            "Bacchus_GUI_06_HandUI_OK-Cancel-01_normal_Hand_normal_obi_2W_Dup_1", screen.valid)
        screen.confirm.readyTexture = locateAsset(handArt .. "02_Focus_psd/" ..
            "Bacchus_GUI_06_HandUI_OK-Cancel-02_Focus_Hand_focus_obi_2W_Dup_1", screen.valid)
        if background then
            screen.cardInfo.background:SetBrushFromTexture(background, false)
            screen.cardInfo.background:SetVisibility(3)
            screen.discard.background:SetBrushFromTexture(background, false)
            screen.discard.background:SetVisibility(3)
        end
        if ribbon then
            screen.cardInfo.ribbon:SetBrushFromTexture(ribbon, false)
            screen.cardInfo.ribbon:SetVisibility(3)
            screen.cardInfo.title:SetColorAndOpacity(detailTitleInk)
        end
        move(screen.stateSlot, 504, stateRestY, 912, 46)
        move(screen.noticeSlot, 568, 1005, 784, 44)
    else
        for index, path in ipairs(portraits) do
            local ok, asset = pcall(locateAsset, assetRoot .. path, screen.valid)
            if ok then textures[index] = asset end
        end
        for index = 1, 4 do screen.art[index] = textures end
        for kind, path in pairs(animations) do
            local ok, asset = pcall(locateAsset, assetRoot .. path, screen.valid)
            if ok then screen.animations[kind] = asset end
        end
    end
    local glassLoaded, glass = pcall(locateAsset, glassPath, screen.valid)
    if glassLoaded and glass then
        screen.glass = glass
        for _, cup in ipairs(screen.cups) do
            cup.image:SetBrushFromTexture(glass, false)
            cup.image:SetRenderTransformPivot(glassPivot)
            cup.image:SetRenderScale({ X = glassCrop.source / glassCrop.width, Y = glassCrop.source / glassCrop.height })
        end
    end
    screen.log(("Loaded %d original Fam portrait textures"):format(#textures))
end

-- Also tick during the card cut-in. The local press should finish even if
-- the next snapshot has already cleared targetCard.
function matchUI.updatePortraitFocus(screen, now, apply)
    local press = screen.portraitPress
    if press and now - press.since >= 0.30 then
        press.column.focusAmount = 0
        screen.portraitPress, press = nil, nil
        screen.redraw = true
    end
    local hovered
    if not press and screen.targetCard and screen.targetCard.target == "player" and
        not (screen.statusView or screen.waiting or screen.ruleReveal.help or screen.matchMenu.blocked) then
        -- Resolve the same priority as clicks, including the return button.
        for _, item in ipairs(screen.controls or {}) do
            if matchUI.hit(item, screen.pointer) or (not screen.pointer and item.button:IsHovered()) then
                hovered = item
                break
            end
        end
    end
    screen.hasPortraitFocus = false
    for _, column in ipairs(screen.seats) do
        local selected = hovered == column.target and column.target.run ~= nil
        local pressed = press and press.column == column
        if selected or pressed or column.focusAmount then
            local value = column.focusAmount or 0
            if pressed then
                -- Quick compression, overshoot, then settle to the unscaled pose.
                local t = (now - press.since) / 0.30
                if t < 0.18 then value = -0.55
                elseif t < 0.56 then value = -0.55 + 2.1 * math.sin(math.pi * (t - 0.18) / 0.76)
                else value = 0.775 * (1 + math.cos(math.pi * (t - 0.56) / 0.44)) end
            else
                local dt = math.max(0, now - (column.focusAt or now))
                local step = dt / 0.12
                value = selected and math.min(1, value + step) or math.max(0, value - step)
            end
            column.focusAt = now
            column.focusAmount = (selected or pressed or value > 0) and value or nil
            if column.focusAmount then screen.hasPortraitFocus = true else column.focusAt = nil end
            if apply then apply(column.position, value) end
            if column.flatScale and column.art:IsVisible() then
                local k = 1 + value * 0.065
                column.art:SetRenderScale({ X = column.flatScale.X * k, Y = k })
            end
            column.nameFit:SetRenderTranslation({ X = 0, Y = -40 * value })
            column.nameFit:SetRenderScale({ X = 1 + value * 0.08, Y = 1 + value * 0.08 })
        end
    end
end

function matchUI.guestHandHover(screen)
    local d=screen.duelPanel
    if not d then return end
    local focus
    if screen.pointer and d.layer:IsVisible() and not screen.statusView and not screen.matchMenu.blocked
        and not screen.ruleReveal.help and not screen.ruleReveal.panel:IsVisible() then
        -- Test the resting positions in paint order, so lifting a card does not change the hit area.
        for i=#d.handCards,1,-1 do
            local c=d.handCards[i]
            if c.preview and contains(c.preview,screen.pointer) then focus=c;break end
        end
    end
    if d.focus~=focus or d.focusPreview~=(focus and focus.preview) then
        if d.focus and d.focus.preview then
            local p=d.focus.preview
            move(d.focus.faceSlot,p.x,p.y,p.width,p.height)
            d.focus.faceSlot:SetZOrder(2)
        end
        d.focus,d.focusPreview=focus,focus and focus.preview
        if focus then
            local p=focus.preview
            move(focus.faceSlot,p.x-6,p.y-28,p.width+12,p.height+16)
            focus.faceSlot:SetZOrder(5)
        end
    end
    return focus and focus.preview.item
end

function matchUI.tick(screen)
    local result = screen.roundResult
    if result.panel:IsVisible() then
        if result.ok.run and screen.clicked(result.ok) then result.ok.run() end
        return
    end
    if screen.roundRewards.stage then return end
    local now = os.clock()
    animateDice(screen, now)
    animateSouls(screen, now)
    local hoveredSoul
    for index, choice in ipairs(screen.dice.souls.choices) do
        local icon = screen.dice.souls.icons[index]
        local hovered = icon.option and (choice.button:IsHovered() or matchUI.hit(choice, screen.pointer))
        if hovered then hoveredSoul = icon.option end
        if icon.widget:IsVisible() then
            local scale = hovered and 1.1 or 1
            if icon.scale ~= scale then
                icon.widget:SetRenderScale({ X = scale, Y = scale })
                icon.scale = scale
            end
        end
    end
    showSoulInfo(screen, "soul", hoveredSoul, screen.dice.souls.wide and 700 or 1362, screen.dice.souls.wide and 412 or 714)
    animateRuleReveal(screen, now)
    glassShuffle.update(screen, now)
    matchUI.updateCupEffects(screen, now)
    local offer = screen.offer
    if offer.open and not offer.placed then
        local t = math.min(1, (now - offer.openedAt) / 0.32)
        offer.rack:SetRenderTranslation({ X = 0, Y = -270 * (1 - t) ^ 3 })
        offer.placed = t == 1
    end
    if not screen.originalScene then hoverOffer(screen) end
    local hoveredGlass, inspected, hoveredCup
    for _, cup in ipairs(screen.cups) do
        if cup.display:IsVisible() then
            if not inspected and cup.drinkName then inspected = cup end
            if not screen.shuffle and (cup.button:IsHovered() or matchUI.hit(cup, screen.pointer)) then
                hoveredCup = cup
                if cup.run then hoveredGlass = cup.cupId end
                break
            end
        end
    end
    if hoveredCup then inspected = hoveredCup.drinkName and hoveredCup or nil end
    screen.inspection:SetVisibility(inspected and 3 or 2)
    if inspected then
        setText(screen.inspection, inspected.drinkName)
        local left = math.max(8, math.min(1672, inspected.x + inspected.width / 2 - 120))
        move(screen.inspectionSlot, left, math.max(8, inspected.y - 116), 240, 38)
    end
    if screen.hoverGlass ~= hoveredGlass then
        screen.hoverGlass = hoveredGlass
        screen.redraw = true
    end
    if screen.originalScene and screen.glass and screen.nativeCupPoints then
        if now >= (screen.nextCupFrame or 0) then
            screen.nextCupFrame = now + 0.05
            local idle = locateAsset(glassAnimation .. "LOOP", screen.valid)
            local focus = locateAsset(glassAnimation .. "SELECT", screen.valid)
            for _, cup in ipairs(screen.cups) do
                if cup.drawGlass and cup.display:IsVisible() then
                    local selected = screen.hoverGlass == cup.cupId or screen.pendingCups[cup.cupId]
                    if selected and not cup.focusSince then cup.focusSince = now end
                    if not selected then cup.focusSince = nil end
                    local motion = screen.shuffle
                    local dealing = motion and now - motion.started < motion.intro
                    local clip = dealing and motion.start or selected and focus or idle
                    local duration = clip and clip:GetTotalDuration() or 0
                    if duration > 0 then
                        local elapsed = dealing and math.max(0, now - motion.started) or
                            selected and math.min(now - cup.focusSince, math.max(0, duration - 0.001))
                            or now % duration
                        local sprite = clip:GetSpriteAtTime(elapsed, true)
                        local texture = screen.valid(sprite) and sprite.BakedSourceTexture
                        if screen.valid(texture) and texture ~= cup.frame then
                            cup.image:SetBrushFromTexture(texture, false)
                            cup.frame = texture
                        end
                    end
                end
            end
        end
    end
    local hovered
    for index = #screen.cards, 1, -1 do
        local card = screen.cards[index]
        if not screen.compactHand and card.display:IsVisible() and
            (card.button:IsHovered() or matchUI.hit(card, screen.pointer)) then
            hovered = card
            break
        end
    end
    for _, card in ipairs(screen.cards) do animateCard(screen, card, card == hovered) end
    local limited = screen.ruleRail.limited
    local hoverLimit = limited.item and limited.display:IsVisible() and
        (limited.button:IsHovered() or matchUI.hit(limited, screen.pointer))
    local guestCard=matchUI.guestHandHover(screen)
    local infoCard = not screen.statusView and #screen.targets == 0 and (guestCard or (hoverLimit and limited.item) or screen.targetCard or
        (hovered and hovered.item)) or nil
    if infoCard ~= screen.infoCard then
        screen.infoCard = infoCard
        -- Leave the opponent's meter, the rule icon and the cup markers visible.
        screen.cardInfo.slot:SetPosition({X=guestCard and -268 or screen.actionLayout=="swap" and -340 or 0,
            Y=guestCard and -440 or -38})
        showCardInfo(screen, infoCard)
    end
    if not screen.animationFailed then
        local ok, message = pcall(animate, screen)
        if not ok then
            screen.animationFailed = true
            for _, column in ipairs(screen.seats) do
                column.motion:SetVisibility(2)
                column.art:SetVisibility(column.face and 4 or 2)
                column.animation = nil
            end
            screen.log(tostring(message))
        end
    end
    for _, item in ipairs(screen.controls) do
        if screen.clicked(item) then item.run(); return end
    end
end

return matchUI

