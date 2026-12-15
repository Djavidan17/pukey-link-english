-- CS_Search_BarDrink normally shows a one-glass preview and then restores solo stats.
-- Keep the waiting-room totals local. Only touch the face and liquids of this world's board.
local drink = {}

local function sides(valid)
    local enum=StaticFindObject("/Script/Bacchus.EBCS_BoardLiquidSide")
    if not valid(enum) then return end
    local result={}
    enum:ForEachName(function(name,value)
        local side=name:ToString():match("::(%w+)$")
        if side then result[side]=value end
    end)
    if result.Left and result.Right then return result end
end

function drink.start(s,script)
    -- Resolve this script's actual commands instead of timing the animation. Its length
    -- varies with Fam's level. The preview command itself may finish within one frame.
    local cup={phases={},sides=sides(s.valid)}
    local phase="before"
    script.RuntimeCommands:ForEach(function(_,item)
        local command=item:get()
        if not s.valid(command) then return end
        local kind=command:GetFullName():match("^([^ ]+)")
        if kind=="BCS_ChobiCommand_PrepareBoardDrinkPreview" then phase="ready"
        elseif kind=="BCS_ChobiCommand_ShowBoardDrinkPreview" then phase="count"
        elseif kind=="BCS_ChobiCommand_EndBoardDrinkPreview" then phase="done" end
        cup.phases[command:GetAddress()]=phase
    end)
    s.cup=cup
end

-- BarDrinkTalk can execute inside the parent's RunScript command. While the
-- source asset is unloaded, match the actual command tree, not just the
-- address of a potentially recycled script instance.
function drink.phase(s,command)
    if not s.cup then return end
    while s.valid(command) do
        local id=command:GetAddress()
        local phase=s.cup.phases[id]
        if phase then return phase end
        if id==s.scriptId or not command.GetOuter then return end
        command=command:GetOuter()
    end
end

local function writeText(field,value)
    if field:GetText():ToString()==value then return false end
    field:SetText(FText(value))
    return true
end

local function paint(s,cup)
    if not s.valid(s.main) then return end
    local board=s.main.Board
    if not s.valid(board) or not s.valid(board.Widget) then return end
    local face=board.Widget:GetUserWidgetObject()
    if not s.valid(face) then return end
    local left,right=face.Score_Fam,face.Score_Player
    if not s.valid(left) or not s.valid(right) then return end
    if not s.valid(left.TextBlock_Score) or not s.valid(left.TextBlock_MAX)
        or not s.valid(right.TextBlock_Score) or not s.valid(right.TextBlock_MAX) then return end
    local state=s.state
    local changed=writeText(left.TextBlock_Score,tostring(state.fam))
    changed=writeText(left.TextBlock_MAX,tostring(s.cap)) or changed
    changed=writeText(right.TextBlock_Score,tostring(state.player)) or changed
    changed=writeText(right.TextBlock_MAX,"∞") or changed
    if changed then board.Widget:RequestRenderUpdate() end

    local side=cup.sides
    if not side then return end
    local id=board:GetAddress()
    local fam=math.min(1,state.fam/s.cap)
    -- The player's tube has no bust threshold. One Fam limit fills half of it.
    local player=state.player/(state.player+s.cap)
    if cup.board~=id then
        board:SnapLiquidFill(side.Left,fam)
        board:SnapLiquidFill(side.Right,player)
        cup.board=id
    elseif cup.fam~=fam or cup.player~=player then
        board:SetLiquidTargetFill(side.Left,fam)
        board:SetLiquidTargetFill(side.Right,player)
    end
    cup.fam,cup.player=fam,player
end

function drink.step(s,command)
    local cup=s.cup
    local phase=drink.phase(s,command)
    if not phase then return end
    if phase~=cup.phase then
        cup.phase=phase
        if s.log then s.log("Local sip phase: "..phase) end
    end
    if phase=="done" then cup.hidden=true end
    if not cup.counted and (phase=="count" or phase=="done") then
        cup.counted=true
        local state=s.state
        state.fam,state.player=state.fam+1,state.player+1
        state.away=state.fam>=s.cap
    end
    if not cup.hidden and (phase=="ready" or phase=="count") then paint(s,cup) end
end

-- Never give the menu focus while the original selection or drinking
-- script is still running. A missing lookup alone is not an end signal.
function drink.finished(s,script,now)
    local cup=s.cup
    if not cup then return false end
    if script then
        cup.missing=nil
        drink.step(s,script:GetCurrentCommand())
        return false
    end
    cup.missing=cup.missing or now
    if now-cup.missing<.25 then return false end
    if not cup.counted then
        if not cup.reported then
            s.log("Local sip awaiting original selection or count, last phase "..(cup.phase or "starting"))
            cup.reported=true
        end
        -- Keep Leave available even if the stock script really was interrupted.
        return false
    end
    -- A nested voice or closing dialogue may outlive the tracked parent.
    if s.valid(s.scripts) and s.scripts:IsAnyScriptRunning() then return false end
    return true
end

return drink
