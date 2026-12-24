-- Public seat state only. No hand contents or UI click history are needed.
local icons = {}
local widths = { asta=144, decree=183, last=175, favor1=181, bell=83, hammer=114 }
local root = (os.getenv("PHANTOM_NATIVE_NET_DLL") or ""):match("^(.*[/\\])") or ""
local rules = { asta="asta", decree="decree", last="last", favor="favor1" }

local function afterHammer(view, id)
    local previous
    for _, seat in ipairs(view.order or {}) do
        if seat == id then break end
        previous = seat
    end
    if not previous then return false end
    -- Other seats publish played cards. The local player's own use is in the cue queue.
    for _, p in ipairs(view.players) do
        if p.id == previous then
            for _, card in ipairs(p.played or {}) do
                if card.kind == "hammer" then return true end
            end
        end
    end
    for _, cue in ipairs(view.trickQueue or {}) do
        if cue.kind == "hammer" and cue.player == previous and cue.round == view.round and cue.roundKind == view.kind then
            return true
        end
    end
    return false
end

-- Protocol 20 stops sending the target as soon as the last cup locks.
-- The drinking animation still belongs to the same normal round.
function icons.target(screen, view)
    if view.phase=="act" and view.kind~="penalty" then
        screen.markRound, screen.markSeat = view.round, view.ruleTarget
    elseif view.phase~="result" or view.kind=="penalty" or screen.markRound~=view.round then
        screen.markRound, screen.markSeat = nil, nil
    end
    return screen.markSeat
end

function icons.ruleHelp(rule, view, target)
    if not target or not rules[rule.key] then return rule end
    for _, player in ipairs(view.players) do
        if player.id == target and not player.departed then
            local name = player.name .. (target == view.selfId and " (you)" or "")
            return {key=rule.key, name=rule.name, description=rule.description .. "\nMarked player: " .. name}
        end
    end
    return rule
end

function icons.list(view, player, target)
    if not player or player.departed or view.kind=="penalty" then return end
    local acting = view.phase=="act" and player.lives~=0
    if not acting and view.phase~="result" then return end
    local targeted = (target or view.ruleTarget) == player.id
    local bells
    if acting then
        for _, badge in ipairs(player.meterStatuses or {}) do
            if badge.key == "bell" then bells = badge.count end
        end
    end
    if not targeted and not bells and not (acting and player.forbidden) then return end
    local list = {}
    if targeted then
        for _, rule in ipairs(view.rules or {}) do
            local icon = rules[rule.key]
            if icon then list[#list+1] = icon end
        end
    end
    if bells then
        for i=1,bells do list[#list+1] = "bell" end
        if player.forbidden then list[#list+1] = "hammer" end
    elseif acting and player.forbidden then
        -- Earlier protocol 20 hosts only reported the combined cup requirement.
        local need = player.id == view.selfId and view["local"] and view["local"].need
        for _, badge in ipairs(player.meterStatuses or {}) do
            if badge.key == "cups" then need = tonumber((badge.detail or ""):match("%d+")) or need end
        end
        local bells = math.max(0, (need or 1) - 1)
        for i=1,bells do list[#list+1] = "bell" end
        if bells == 0 or afterHammer(view, player.id) then list[#list+1] = "hammer" end
    end
    if #list > 0 then return list end
end

function icons.texture(screen, key)
    screen.statusTextures = screen.statusTextures or {}
    local entry = screen.statusTextures[key] or {}
    if screen.valid(entry.texture) then return entry.texture end
    if entry.retry and os.clock() < entry.retry then return end
    screen.statusTextures[key] = entry
    local ok, texture = pcall(function()
        local library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        return library:ImportFileAsTexture2D(screen.root, root .. "status\\" .. key .. ".png")
    end)
    if ok and screen.valid(texture) then
        entry.texture = texture
        return texture
    end
    if not entry.retry then screen.log("Waiting for status icon " .. key) end
    entry.retry = os.clock() + 1
end

function icons.create(screen)
    local box = screen.widget("/Script/UMG.SizeBox", screen.owner)
    local canvas = screen.widget("/Script/UMG.CanvasPanel", screen.owner)
    box:SetContent(canvas)
    box:SetVisibility(1)
    return { box=box, canvas=canvas, items={}, width=0 }
end

function icons.draw(screen, marker, list, height, maxWidth)
    if not marker then return end
    local key = list and table.concat(list, "/")
    if marker.key == key and not marker.retry then return end
    if not screen.valid(marker.box) or not screen.valid(marker.canvas) then return end
    marker.key, marker.retry, marker.width = key, nil, 0
    if not list then
        marker.box:SetVisibility(1)
        return
    end
    local total = (#list-1)*6
    for _, id in ipairs(list) do total = total + widths[id] end
    local scale = math.min(height/144, maxWidth/total)
    local x = 0
    for i,id in ipairs(list) do
        local part = marker.items[i]
        if not part then
            local art = screen.widget("/Script/UMG.Image", screen.owner)
            part = { art=art, slot=marker.canvas:AddChildToCanvas(art) }
            marker.items[i] = part
        end
        if not screen.valid(part.slot) or not screen.valid(part.art) then
            marker.box:SetVisibility(1)
            marker.retry = true
            return
        end
        local texture = icons.texture(screen, id)
        if texture then
            part.art:SetBrushFromTexture(texture, false)
            part.slot:SetPosition({X=x, Y=(height-144*scale)/2})
            part.slot:SetSize({X=widths[id]*scale, Y=144*scale})
            part.art:SetVisibility(3)
            marker.width = x + widths[id]*scale
            x = marker.width + 6*scale
        else
            part.art:SetVisibility(1)
            marker.retry = true
        end
    end
    for i=#list+1,#marker.items do marker.items[i].art:SetVisibility(1) end
    marker.box:SetWidthOverride(marker.width)
    marker.box:SetHeightOverride(height)
    marker.box:SetVisibility(marker.width>0 and 3 or 1)
end

return icons
