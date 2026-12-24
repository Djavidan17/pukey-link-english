-- Only the bartender and positions are shared. The player's story stays local.
local original=require("original_scene")
local bar=require("tavern")
local drink=require("bar_drink")
local M={}
local drinkAsset="/Game/Bacchus/EventScript/Search/CS_Search_BarDrink.CS_Search_BarDrink"
local function instance(name,valid)
    for _,obj in ipairs(FindAllOf(name) or {}) do
        if valid(obj) and not obj:GetFullName():find("Default__",1,true) then return obj end
    end
end

-- The waiting room only uses the original stool and the two sides of Fam's
-- door. IDs are the InteractPointID values in the cooked DA_InteractPoint_*
-- assets and LV_Sandbox_MainGame_InteractObject, not actor instance indices.
local stool,door,exitDoor=13,2,26
-- Only keep addresses and primitive collision modes between scans. The
-- interaction sublevel can be unloaded and rebuilt during a local story.
local function disablePoint(s,actor,reward,first)
    local id=actor:GetAddress()
    local box=reward and actor.Box or actor.InteractBox
    actor:SetActorEnableCollision(false)
    if s.valid(box) then
        if first then s.boxModes[id]=box:GetCollisionEnabled() end
        box:SetCollisionEnabled(0)
    end
    if not reward then return end
    if actor.SetCanInteract then actor:SetCanInteract(false) end
    if actor.bIsFocused then actor:EndFocus() end
    actor.bShowHintOutlineWithoutAura=false
    if first or actor.bHintOutlineActive then actor:ClearHintOutline() end
    -- The gramophone's visible mesh is a separate actor. A fading focus
    -- material can remain there even when the proxy no longer has a target.
    local outline=actor.OutlineActor
    local mesh=s.valid(outline) and outline.StaticMeshComponent
    if mesh and s.valid(mesh) and mesh.GetOverlayMaterial and mesh.SetOverlayMaterial then
        -- Match BP_InteractObjectReward.ClearHintOutline's default overlay slot.
        local overlay=mesh:GetOverlayMaterial(false,0)
        if s.valid(overlay) then
            for _,field in ipairs({"FocusMID","HintOutlineMaterial","Outline Material","FocusMIDSource"}) do
                local material=actor[field]
                if s.valid(material) and overlay:GetAddress()==material:GetAddress() then
                    mesh:SetOverlayMaterial(nil,false,0)
                    break
                end
            end
        end
    end
    if first or s.valid(actor.SpawnedAuraEffect) then
        local stop=actor["Stop Aura"]
        if stop then stop(actor) end
    end
end

local function refreshInteractions(s,now)
    local blocked=s.unavailable or s.departure or s.pendingEntry or s.returning
    local enabled=s.state.inside and exitDoor or (blocked and -1 or (s.state.away and door or stool))
    if enabled==s.enabledPoint and now<(s.nextInteractCheck or 0) then return end
    s.nextInteractCheck=now+.35
    s.enabledPoint=enabled
    s.boxModes=s.boxModes or {}
    local current,blocked={},0
    local allowed=enabled>0 and s.search:FindInteractObject(enabled) or nil
    local allowedId=s.valid(allowed) and allowed:GetAddress()
    local function update(actor,reward)
        local id=actor:GetAddress()
        if current[id]~=nil then return end
        local on=reward and (id==allowedId or (not allowedId and actor.InteractPointID==enabled))
        local changed=not s.points or s.points[id]~=on
        if on then
            if changed then
                actor:SetActorEnableCollision(true)
                if s.valid(actor.Box) and s.boxModes[id] then
                    local mode=s.boxModes[id]
                    actor.Box:SetCollisionEnabled(mode==0 and 1 or mode)
                    s.boxModes[id]=nil
                end
                actor.bIsSpendSearchCost=false
                if actor.SetCanInteract then actor:SetCanInteract(true) end
            end
        else
            disablePoint(s,actor,reward,changed)
            blocked=blocked+1
        end
        current[id]=on
    end
    local function apply(actor,reward)
        local ok,err=pcall(update,actor,reward)
        if not ok and s.pointError~=err then
            s.pointError=err
            s.log("Interaction filter: "..tostring(err))
        end
    end
    -- The search subsystem's own list includes streamed actors whose outer
    -- world can be different from the persistent controller's world.
    local registry=s.search.InteractObjects
    if registry then
        registry:ForEach(function(_,item)
            local actor=item:get()
            if not s.valid(actor) then return end
            local name=actor:GetFullName()
            if name:find("Default__",1,true) then return end
            apply(actor,not name:find("BP_InteractObject_Rabbit_C",1,true))
        end)
    end
    -- Also catch non-registered rabbits, late spawns and sublevel objects.
    for _,name in ipairs({"BP_InteractObjectReward_C","BP_InteractObject_Rabbit_C"}) do
        for _,actor in ipairs(FindAllOf(name) or {}) do
            if s.valid(actor) and current[actor:GetAddress()]==nil then
                local full=actor:GetFullName()
                local world=actor:GetWorld()
                if not full:find("Default__",1,true) and s.valid(world) and
                    (world:GetAddress()==s.world:GetAddress() or
                    full:find("LV_Sandbox_MainGame_InteractObject",1,true)) then
                    apply(actor,name=="BP_InteractObjectReward_C")
                end
            end
        end
    end
    -- A previously focused target can still be held by the native ability
    -- after its collision is gone. Clear only targets on this room's block list.
    for _,ability in ipairs(FindAllOf("GA_SearchMode_Player_SearchInteractObject_C") or {}) do
        if s.valid(ability) and not ability:GetFullName():find("Default__",1,true) then
            local target=ability["Current Intractable Object"]
            if s.valid(target) then
                local permitted=current[target:GetAddress()]
                local prompt=ability["WB Interact Input"]
                if permitted==false then
                    ability["Current Intractable Object"]=nil
                    if s.valid(prompt) then
                        s.mutedPrompt=prompt:GetAddress()
                        prompt:SetVisibility(1)
                    end
                elseif permitted and s.mutedPrompt and s.valid(prompt) then
                    if prompt:GetAddress()==s.mutedPrompt then prompt:SetVisibility(3) end
                    s.mutedPrompt=nil
                end
            end
        end
    end
    if s.blocked~=blocked or s.allowed~=enabled then
        s.log(("Waiting interaction point %d, blocked %d"):format(enabled,blocked))
        s.blocked,s.allowed=blocked,enabled
    end
    s.points=current
end

local function removeWalker(w,valid)
    if not w then return end
    if valid(w.actor) then w.actor:K2_DestroyActor() end
    if valid(w.label) then w.label:SetVisibility(1) end
end
local function gameInput(s)
    local p=s.p
    p.controller.bShowMouseCursor=false
    p.library:SetInputMode_GameOnly(p.controller,true)
end

-- Start the ordinary BP_Player_Search phase, which adds IMC_Search, including
-- the game's own movement, look sensitivity, controller and interact bindings.
-- Return control only at exploration boundaries. Never fight a choice or a cinematic.
local function lockControls(s,locked)
    local c=s.p.controller
    if (s.controlsLocked==true)==locked then
        -- The stock closing dialogue may reset both flags after handing off.
        if locked and c.IsLookInputIgnored and not c:IsLookInputIgnored() then c:SetIgnoreLookInput(true) end
        if locked and c.IsMoveInputIgnored and not c:IsMoveInputIgnored() then c:SetIgnoreMoveInput(true) end
        return
    end
    c:SetIgnoreLookInput(locked)
    c:SetIgnoreMoveInput(locked)
    s.controlsLocked=locked
end

local function explore(s)
    lockControls(s,false)
    local c=s.p.controller
    local game=StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local pawn=game:GetPlayerPawn(c,0)
    if not s.valid(pawn) or pawn:GetAddress()~=s.player:GetAddress() then
        c:Possess(s.player)
    end
    c:ResetIgnoreMoveInput()
    c:ResetIgnoreLookInput()
    s.player:EnableInput(c)
    s.p.focusTarget:SetVisibility(1)
    gameInput(s)
end

-- The game releases finished script instances itself. Never query or abort a
-- cached UObject after a cinematic, a GC pass or a map change.
local function live(s,id,asset)
    if not s.valid(s.scripts) then return end
    local found
    s.scripts.RunningInstances:ForEach(function(_,item)
        local obj=item:get()
        if not s.valid(obj) then return end
        if id and obj:GetAddress()~=id then return end
        -- Script instances can be recycled. Match their source as well as the address.
        local source=obj:GetSourceAsset()
        if s.valid(source) then
            if source:GetFullName():match("[^.]+$")==asset then found=obj; return true end
        elseif id and s.cup and id==s.scriptId then
            -- SourceAsset is weak. A streamed scene can release it while the
            -- live instance still owns the exact commands recorded at start.
            if drink.phase(s,obj:GetCurrentCommand()) then found=obj; return true end
        end
    end)
    return found
end
local function playScript(s,path)
    local lib=StaticFindObject("/Script/ChobiScript.Default__CBS_ScriptLibrary")
    local asset=original.barAsset(path,s.valid)
    if s.valid(lib) and s.valid(asset) then return lib:RunScript(s.p.controller,asset,nil,{}) end
end
local function stopTalk(s)
    if not s.talk then return end
    local talk=live(s,s.talk,s.talkAsset)
    if talk then talk:Abort() end
    -- The stool may have started its own nested choice. Let the parent
    -- release it first, then stop only the still-live dialogue child.
    local child=live(s,nil,"CS_Search_FamTalk_Normal")
    if child and child:GetAddress()~=s.talk then child:Abort() end
    s.talk,s.talkAsset=nil,nil
end
function M.menu(s,on)
    s.menu=on
    if on then
        if s.dialogueHidden then
            s.main:SetDialogueVisible(true,0)
            s.dialogueHidden=nil
        end
        lockControls(s,true)
        if s.atStool and not s.state.away and not s.state.inside and not s.talk then
            local talk=playScript(s,"/Game/Bacchus/EventScript/Search/CS_Serach_ConfirmFinishSearch.CS_Serach_ConfirmFinishSearch")
            if s.valid(talk) then s.talk,s.talkAsset=talk:GetAddress(),"CS_Serach_ConfirmFinishSearch" end
        end
        s.p.focusTarget:SetVisibility(0)
        original.takeInput(s.p)
    else
        stopTalk(s)
        explore(s)
    end
end
-- The reward actor can run the solo "door locked" branch synchronously
-- without calling the reflected script library. Keep the stock target trace
-- and input bindings, but let the room decide who gets the story.
local interactPath="/Game/Bacchus/Gameplay/Search/InteractObject/BP_InteractObjectReward.BP_InteractObjectReward_C:Interacted"
local acceptPath="/Script/Bacchus.BCS_InteractObject:CanAcceptInteractInput"
local function watchDoors(s)
    local function point(context)
        local actor=context:get()
        if not s.points or not s.valid(actor) then return end
        local id=actor.InteractPointID
        if id~=door and id~=exitDoor then return end
        local enabled=s.points[actor:GetAddress()]
        if enabled~=nil then return id,enabled end
    end
    local ok,pre,post=pcall(RegisterHook,interactPath,function(context)
        local id,enabled=point(context)
        if enabled and not s.activity and not s.menu and not s.departure and not s.pendingEntry and not s.returning then
            s.doorEvent=id
        end
    end)
    if not ok then s.log("Door interaction unavailable: "..tostring(pre));return end
    s.doorHooks={[interactPath]={pre,post}}
    ok,pre,post=pcall(RegisterHook,acceptPath,function() end,function(context)
        -- A query alone is not a button press. Only Interacted queues entry.
        if point(context) then return false end
    end)
    if ok then
        s.doorHooks[acceptPath]={pre,post}
    else
        s.log("Door input override unavailable: "..tostring(pre))
    end
end
function M.open(ctx,p,state,room)
    local c=p.controller
    local world=c:GetWorld()
    local function get(name) return original.barActor(name,world,ctx.valid) end
    local main=get("BCS_MainGameSubsystem")
    local search=get("BCS_SearchModeSubsystem")
    local camera=get("BP_GameplayCameraPlayerCameraManager_C")
    local scripts=instance("CBS_ScriptSubsystem",ctx.valid)
    local player=get("BP_Player_Search_C")
    if not main or not search or not scripts or not player or not camera then return end
    -- A freshly loaded search map always starts outside the private room.
    if room then state.inside=nil end
    local s={world=world,room=room,valid=ctx.valid,log=ctx.log,ctx=ctx,p=p,camera=camera,main=main,search=search,
        scripts=scripts,player=player,state=state,planes={},sidePoses={},cache={},cap=bar.famLimit}
    -- Only in the new, dedicated waiting world. Stop the automatic solo game before possessing its search pawn.
    scripts:AbortAll()
    main:End()
    -- Start(bWin, bEventScene). The event phase leaves IA_Move and IA_Look inactive.
    search:Start(true,false)
    s.opened=os.clock()
    -- Original search lighting. Direct travel can leave the battle fog active alongside the win fog.
    local game=StaticFindObject("/Script/Engine.Default__GameplayStatics")
    for _,suffix in ipairs({"Fog_MainGame","Light_MainGame","Light_MainGame_Backup","Light_Search_Backup"}) do
        local level=game:GetStreamingLevel(c,FName("LV_Sandbox_MainGame_"..suffix))
        if ctx.valid(level) then
            local searchLight=suffix=="Light_Search_Backup"
            if searchLight then level:SetShouldBeLoaded(true) end
            level:SetShouldBeVisible(searchLight)
        end
    end
    -- GA_SearchMode_Player_StartFromWin runs CS_Search_StartFromWin itself.
    p.focusTarget:SetVisibility(1)
    gameInput(s)
    watchDoors(s)
    ctx.log("Waiting tavern in original search mode, Fam limit "..s.cap)
    return s
end

function M.ready(s)
    -- Let the original possession/lighting transition finish before uncovering the viewport.
    if s.ready then return true end
    local elapsed=os.clock()-s.opened
    if elapsed<.35 then return false end
    local game=StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local layer=game:GetStreamingLevel(s.p.controller,FName("LV_Sandbox_MainGame_Light_Search_Backup"))
    if elapsed<3 and s.valid(layer) and layer.IsLevelVisible and not layer:IsLevelVisible() then return false end
    for _,name in ipairs({"WB_MainGame_BeforeStart_C","WB_MainGame_BeforeStart_V2_C"}) do
        local solo=original.barActor(name,s.world,s.valid)
        if solo then solo:SetVisibility(1) end
    end
    refreshInteractions(s,os.clock())
    explore(s)
    if s.room and s.room.seat and s.room.seat>1 and not s.state.inside then
        -- Space the four search pawns out in the open floor around the spawn.
        local seat=s.room.seat
        local pos=s.player:K2_GetActorLocation()
        local dx=seat==2 and -105 or seat==3 and 105 or 0
        s.player:K2_SetActorLocation({X=pos.X+dx,Y=pos.Y+(seat==4 and 110 or 0),Z=pos.Z},true,{},true)
    end
    local offset=s.camera.CameraPositionOffset
    if offset then
        s.baseOffset={X=offset.X,Y=offset.Y,Z=offset.Z}
        s.baseFov=s.camera.SearchCameraFOVOverride
    end
    M.remember(s)
    s.ready=true
    return true
end
function M.remember(s)
    if s.state.inside or s.talk or s.activity then return end
    -- Keep scalar values only. The level can replace the camera material.
    if not s.exploreFocus and not s.menu then
        local mat=s.camera.DofBlurMaterialInstance
        if s.valid(mat) then
            local distance=mat:K2_GetScalarParameterValue(FName("FocalDistance"))
            local radius=mat:K2_GetScalarParameterValue(FName("CocRadius"))
            if distance>1 and radius>=0 then s.exploreFocus={distance=distance,radius=radius} end
        end
    end
    local pos=s.player:K2_GetActorLocation()
    local rot=s.p.controller:GetControlRotation()
    s.pose={pos={X=pos.X,Y=pos.Y,Z=pos.Z},rot={Pitch=rot.Pitch or 0,Yaw=rot.Yaw or 0,Roll=0}}
end

-- Use the game's own context. Only the temporary command list belongs to the mod.
local function startCommands(s,asset,first,source)
    source=source or original.barAsset(drinkAsset,s.valid)
    local task=s.scripts:CreateInstance(s.p.controller,source,nil,first and first.RequiredContextClass or nil,{})
    if not s.valid(task) then error("No bar script instance") end
    local context=task:GetContext()
    if not s.valid(context) or not task:Start(asset,context) then
        s.scripts:ReleaseInstance(task)
        error("Could not start bar commands")
    end
    return task
end

local function playVisit(s,path,duel)
    local source=original.barAsset(path,s.valid)
    local asset=s.ctx.construct("/Script/ChobiScript.CBS_ScriptAsset",s.scripts)
    local final=duel or (s.state.visits or 0)>=2
    local n,branch,done=0,false,false
    local function append(cmd)
        if duel then
            local kind=cmd:GetFullName():match("^(%S+)")
            if kind=="BCS_ChobiCommand_RecordOneNight" or kind=="BCS_ChobiCommand_AchieveEnding"
                or kind=="BCS_ChobiCommand_MarkTipAcquired" or kind=="BCS_ChobiCommand_ShowTutorial"
                or kind=="BCS_ChobiCommand_SetPlayerInFamRoom" or kind=="BCS_ChobiCommand_SetPlayerLocation"
                or kind=="BCS_ChobiCommand_SetPlayerRotation" or kind=="CBS_Command_If" then return end
        end
        n=n+1
        asset.Commands[n]=cmd
    end
    -- Use the local room visit count, not the solo save or the shared door
    -- generation. Leave the cooked script and its conditions untouched.
    source.Commands:ForEach(function(_,item)
        local cmd=item:get()
        local gate=false
        if cmd:GetFullName():match("^CBS_Command_If ") then
            cmd.Conditions:ForEach(function(_,value)
                if value:get():GetFullName():match("^BCS_ChobiCondition_OneNightEnding ") then gate=true end
            end)
        end
        if not gate then append(cmd);return end
        branch=true
        if not final then return end
        -- Preserve the lead-in. Finish after the original CG is dismissed,
        -- before the single-player retry and growth screens.
        cmd.ThenCommands:ForEach(function(_,value)
            local part=value:get()
            if part:GetFullName():match("^CBS_Command_RunScript ") then return true end
            append(part)
        end)
        local ending=original.barAsset("/Game/Bacchus/EventScript/Event/EVENT_100/CS_EVENT_100_00.CS_EVENT_100_00",s.valid)
        ending.Commands:ForEach(function(_,value)
            local part=value:get()
            append(part)
            if part:GetFullName():match("^BCS_ChobiCommand_HideEnding ") then done=true;return true end
        end)
        return true
    end)
    assert(branch and (not final or done),"Missing Fam story branch")
    local name=asset:GetFullName():match("[^.]+$")
    return startCommands(s,asset,nil,source),name
end

-- The match world has no search pawn. Keep only the cinematic and its ending card.
local function playDefeat(s)
    local source=original.barAsset("/Game/Bacchus/EventScript/Event/EVENT_020/CS_EVENT_020_00.CS_EVENT_020_00",s.valid)
    local ending=original.barAsset("/Game/Bacchus/EventScript/Battle/CS_Battle_GameOver.CS_Battle_GameOver",s.valid)
    local asset=s.ctx.construct("/Script/ChobiScript.CBS_ScriptAsset",s.scripts)
    local n,done=0,false
    local function copy(_,value)
        local part=value:get()
        local kind=part:GetFullName():match("^(%S+)")
        if kind=="BCS_ChobiCommand_AchieveEnding" then return end
        n=n+1
        asset.Commands[n]=part
        if kind=="BCS_ChobiCommand_HideEnding" then done=true;return true end
    end
    source.Commands:ForEach(copy)
    ending.Commands:ForEach(copy)
    assert(done,"Missing GameOver card")
    local name=asset:GetFullName():match("[^.]+$")
    return startCommands(s,asset,nil,source),name
end

function M.duelEnding(ctx,p,role)
    assert(role=="guest" or role=="femme","Missing duel winner role")
    local s={ctx=ctx,p=p,valid=ctx.valid,scripts=assert(instance("CBS_ScriptSubsystem",ctx.valid))}
    local world=p.controller:GetWorld()
    s.worldId=world:GetAddress()
    local main=original.barActor("BCS_MainGameSubsystem",world,ctx.valid)
    s.scripts:AbortAll()
    if main and main.SetDialogueVisible then main:SetDialogueVisible(true,0) end
    p.surface:SetVisibility(1)
    p.controller.bEnableClickEvents=true
    p.controller.bEnableMouseOverEvents=true
    gameInput(s)
    local task,name
    if role=="guest" then
        task,name=playVisit(s,"/Game/Bacchus/EventScript/Event/EVENT_090/CS_EVENT_090_00.CS_EVENT_090_00",true)
    else
        task,name=playDefeat(s)
    end
    s.scriptId,s.scriptAsset,s.since=task:GetAddress(),name,os.clock()
    return s
end

function M.duelPlaying(s)
    if not s.valid(s.p.controller) or not s.valid(s.scripts) then return false end
    local world=s.p.controller:GetWorld()
    if not s.valid(world) or world:GetAddress()~=s.worldId then return false end
    local elapsed=os.clock()-s.since
    if elapsed<0.5 then return true end
    -- The temporary source is weak. Nested comic scripts can outlive that reference.
    if not s.scripts:IsAnyScriptRunning() then return false end
    if elapsed>300 then
        local task=live(s,s.scriptId,s.scriptAsset)
        if task then task:Abort() end
        error("Duel cinematic timed out")
    end
    return true
end

local function run(s,kind,path)
    if s.activity then return end
    M.menu(s,false)
    s.p.controller.bEnableClickEvents=true
    s.p.controller.bEnableMouseOverEvents=true
    local fam=original.barActor("BP_BT0000_C",s.world,s.valid)
    if kind=="sip" then
        s.dialogueHidden=nil
        if s.main.SetDialogueVisible then s.main:SetDialogueVisible(true,0) end
        if fam then fam:SetActorHiddenInGame(false) end
        if s.valid(s.main.Board) then s.main.Board:SetActorHiddenInGame(false) end
        if s.valid(s.main.Player) then s.main.Player:SetActorHiddenInGame(false) end
    end
    local ok,script,assetName=pcall(kind=="story" and playVisit or playScript,s,path)
    if not ok or not s.valid(script) then
        s.log("Could not start "..kind..": "..tostring(script))
        if kind=="sip" then M.menu(s,true) end
        return
    end
    s.scriptId,s.activity,s.since=script:GetAddress(),kind,os.clock()
    s.scriptAsset=assetName or path:match("[^.]+$")
    lockControls(s,true)
    if kind=="sip" then
        local owner=script:GetOuter()
        if s.valid(owner) and owner:GetFullName():match("^CBS_ScriptSubsystem ") then s.scripts=owner end
        drink.start(s,script)
    else
        s.state.visits=(s.state.visits or 0)+1
        s.log("Personal Fam room visit "..s.state.visits)
        -- The cinematic owns the screen. Hide the waiting UI and other
        -- players once, then leave them alone while the story runs.
        s.p.surface:SetVisibility(1)
        for seat,w in pairs(s.planes) do
            removeWalker(w,s.valid)
            s.planes[seat]=nil
        end
    end
    s.ctx.log("Original local interaction started: "..kind)
    return true
end

function M.sip(s)
    if s.state.away or s.pending or s.activity or s.departure then return end
    if s.room then
        local f=s.room.fam
        if not f or f.phase~="free" or not bar.sip(s.room,"take") then return end
        s.pending=os.clock()
        return true
    end
    return run(s,"sip",drinkAsset)
end
function M.story(s)
    if not s.state.away or s.departure then return end
    if s.room then
        local f=s.room.fam
        if not f or f.phase~="away" or f.owner~=s.room.seat or s.pendingEntry~=f.visit then return end
    end
    return run(s,"story","/Game/Bacchus/EventScript/Event/EVENT_090/CS_EVENT_090_00.CS_EVENT_090_00")
end
function M.close(s,detached)
    if not s then return end
    for path,ids in pairs(s.doorHooks or {}) do pcall(UnregisterHook,path,ids[1],ids[2]) end
    if detached then return end
    stopTalk(s)
    local script=s.activity and live(s,s.scriptId,s.scriptAsset)
    if script then pcall(function() script:Abort() end) end
    if s.departure then s.departure.finish() end
    if s.valid(s.p.controller) then lockControls(s,false) end
    for _,w in pairs(s.planes) do pcall(removeWalker,w,s.valid) end
end
-- A waiting avatar never depends on the outfit chosen for the table. Use
-- the shared host name and seat so peers agree without new WALK fields.
local function soulNumber(r,seat)
    local seed=0
    for c in (r.names[1] or ""):gmatch(".") do seed=(seed*31+c:byte())%7 end
    return 50+10*((seed+seat-1)%7)
end
local function spawnSoul(s,id,pos)
    local path=("/Game/Bacchus/Art/Character/Ghost/Animation/PF_GHOST_A_01_SpecialTrick_%03d"):format(id)
    local clip=original.walkerAsset(path,s.valid)
    local actor=s.world:SpawnActor(StaticFindObject("/Script/Paper2D.PaperFlipbookActor"),pos,{Pitch=0,Yaw=0,Roll=0})
    assert(s.valid(actor),"Paper2D soul unavailable")
    local ok,value=pcall(function()
        local sprite=actor.RenderComponent
        actor:SetActorEnableCollision(false)
        sprite:SetMobility(2)
        sprite:SetCollisionEnabled(0)
        sprite:SetCastShadow(false)
        sprite:SetFlipbook(clip)
        sprite:SetLooping(true)
        sprite:PlayFromStart()
        -- At zero yaw Paper2D lies in XZ. Measure the complete flipbook
        -- once, before rotating it towards the camera, not the current frame.
        local center,ext={},{}
        actor:GetActorBounds(false,center,ext,false)
        local width=2*math.max(ext.X,ext.Y)
        assert(width>0 and ext.Z>0 and clip:GetTotalDuration()>0,"Invalid soul bounds")
        local scale=174*.57*(2/3)/width
        local offset=(center.Z-pos.Z)*scale
        actor:SetActorScale3D({X=scale,Y=scale,Z=scale})
        s.ctx.log(("Waiting soul %03d · %.2f wide · %.2fs loop"):format(id,width*scale,clip:GetTotalDuration()))
        return {actor=actor,id=id,pos=pos,scale=scale,height=ext.Z*scale,offset=offset,turn=ext.X>ext.Y and 90 or 0}
    end)
    if not ok then actor:K2_DestroyActor();error(value) end
    return value
end
-- Screen-space WidgetComponents are projected by Unreal every rendered
-- frame, including frames between two network or Lua updates.
local function attachName(s,w)
    w.labelHeight=w.height*.63+10
    local z=(w.offset+w.labelHeight)/w.scale
    local tag=w.actor:AddComponentByClass(StaticFindObject("/Script/UMG.WidgetComponent"),false,
        {Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=z},Scale3D={X=1,Y=1,Z=1}},false)
    assert(s.valid(tag),"missing name component")
    tag:SetMobility(2)
    tag:SetCollisionEnabled(0)
    tag:SetCastShadow(false)
    if tag.SetWidgetSpace then tag:SetWidgetSpace(1) else tag.Space=1 end
    tag:SetDrawSize({X=460,Y=52})
    local widget,canvas=original.nameSurface(s.p.controller,s.valid,s.ctx.construct)
    local label=s.ctx.construct("/Script/UMG.TextBlock",widget.WidgetTree)
    label:SetFont(w.label.Font)
    label:SetText(w.label:GetText())
    label:SetJustification(1)
    label:SetVisibility(3)
    local slot=canvas:AddChildToCanvas(label)
    slot:SetSize({X=460,Y=52})
    slot:SetPosition({X=0,Y=0})
    tag:SetWidget(widget)
    w.tag=tag
    s.ctx.log("Waiting soul name attached")
end
local function display(s,r,seat,point,k,now)
    local w=s.planes[seat]
    local id=r.portraits[seat] and soulNumber(r,seat)
    if w and (not point or w.id~=id or w.name~=r.names[seat] or not s.valid(w.actor)) then
        removeWalker(w,s.valid)
        w,s.planes[seat]=nil,nil
    end
    if not point or not id then return end
    if not w then
        local pos={X=point.x,Y=point.y,Z=point.z}
        if now<(s.retrySoul or 0) then return end
        local ok,soul=pcall(spawnSoul,s,id,pos)
        if not ok then
            s.retrySoul=now+2
            if s.soulError~=soul then s.ctx.log("Waiting soul unavailable: "..tostring(soul));s.soulError=soul end
            return
        end
        w=soul
        w.label,w.name=k.walkerLabels[seat],r.names[seat]
        w.label:SetText(FText(w.name or ("Guest "..seat)))
        local bound,reason=pcall(attachName,s,w)
        if not bound then s.ctx.log("Waiting name projection fallback: "..tostring(reason)) end
        s.planes[seat]=w
    end
    local p=w.pos
    local a=1-math.exp(-20*math.max(0,now-(w.last or now)))
    w.last=now
    p.X,p.Y,p.Z=p.X+(point.x-p.X)*a,p.Y+(point.y-p.Y)*a,p.Z+(point.z-p.Z)*a
    local eye=s.camera:GetCameraLocation()
    local yaw=math.deg(math.atan(p.Y-eye.Y,p.X-eye.X))
    local dist=(p.X-eye.X)^2+(p.Y-eye.Y)^2
    local hide=dist<28^2 or s.activity~=nil or s.talk~=nil or s.state.inside==true
    w.chatHidden=hide
    w.actor:SetActorHiddenInGame(hide)
    local bob=6*math.sin(now*2.6+seat*1.7)
    local center=p.Z+34+bob
    w.actor:K2_SetActorLocationAndRotation({X=p.X,Y=p.Y,Z=center-w.offset},
        {Pitch=0,Yaw=yaw+w.turn,Roll=0},false,{},true)
    if s.valid(w.tag) then
        -- Inherit actual player motion. Cancel just the sprite bob in local space.
        local z=(w.offset+w.labelHeight-bob)/w.scale
        w.tag:K2_SetRelativeLocation({X=0,Y=0,Z=z},false,{},true)
        local show=not hide and not k.inMenu
        if w.shown~=show then w.tag:SetVisibility(show,false);w.shown=show end
        return
    end
    if not s.project or now>=(s.nextProject or 0) then
        s.project=original.projector({camera=s.camera,controller=s.p.controller,valid=s.valid})
        s.nextProject=now+.5
    end
    local screen=not hide and s.project({X=p.X,Y=p.Y,Z=p.Z+34+w.height*.63+10})
    if screen and screen.x>=0 and screen.x<=1920 and screen.y>0 and screen.y<1080 then
        w.label.Slot:SetPosition({X=screen.x-230,Y=screen.y-44})
        w.label:SetVisibility(3)
    else w.label:SetVisibility(1) end
end
local function setAway(s,away)
    if s.retreated==away then return end
    local fam=original.barActor("BP_BT0000_C",s.world,s.valid)
    -- The battle actor and the exploration layer have separate Fam sprites.
    if fam then fam:SetActorHiddenInGame(true) end
    local game=StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local layer=game:GetStreamingLevel(s.p.controller,FName("LV_Sandbox_SearchMode_Fam"))
    if s.valid(layer) then
        if not away and layer.SetShouldBeLoaded then layer:SetShouldBeLoaded(true) end
        layer:SetShouldBeVisible(not away)
        s.retreated=away
    end
end

-- We take over the exit interaction, so the stock door script never clears
-- its room flags. The search trace filters out the stool while inside.
local function leaveFamRoom(s)
    local asset=s.ctx.construct("/Script/ChobiScript.CBS_ScriptAsset",s.scripts)
    local player=s.ctx.construct("/Script/Bacchus.BCS_ChobiCommand_SetPlayerInFamRoom",asset)
    local fam=s.ctx.construct("/Script/Bacchus.BCS_ChobiCommand_SetFamInRoom",asset)
    player.bInRoom,fam.bInRoom=false,false
    asset.Commands[1]=player
    asset.Commands[2]=fam
    asset.Commands[3]=s.ctx.construct("/Script/Bacchus.BCS_ChobiCommand_ClearFamRoomMorningTalk",asset)
    startCommands(s,asset,player)
end

local function resetBarFocus(s,phase)
    local asset=s.ctx.construct("/Script/ChobiScript.CBS_ScriptAsset",s.scripts)
    local reset=s.ctx.construct("/Script/Bacchus.BCS_ChobiCommand_ResetDepthOfField",asset)
    -- Exploration restores yaw immediately. A 0.1 s fade can still focus
    -- behind the camera for a few frames, unlike the stock faded-out exit.
    reset.duration,reset.Wait=0,false
    asset.Commands[1]=reset
    -- Cancelling at WaitSelectGlass also skips ResetVignette after the pick.
    if phase=="ready" then
        local vignette=s.ctx.construct("/Script/Bacchus.BCS_ChobiCommand_ResetVignette",asset)
        vignette.duration,vignette.Wait=.5,false
        asset.Commands[2]=vignette
    end
    startCommands(s,asset,reset)
    -- Instant reset releases tracking but leaves the last shot's parameters.
    local mat=s.camera.DofBlurMaterialInstance
    if s.exploreFocus and s.valid(mat) then
        mat:SetScalarParameterValue(FName("FocalDistance"),s.exploreFocus.distance)
        mat:SetScalarParameterValue(FName("CocRadius"),s.exploreFocus.radius)
    end
end

local function resume(s,cancelledPhase)
    local interrupted=cancelledPhase or s.talk or s.atStool
    s.atStool,s.menu,s.pending=nil,false,nil
    stopTalk(s)
    -- Aborting a stool dialogue bypasses its normal close commands. The
    -- exploration bartender is a separate actor from the close-up sprite.
    if not s.state.away and not s.state.inside then
        s.retreated=nil
        setAway(s,false)
        if s.main.SetDialogueVisible then
            s.main:SetDialogueVisible(false,0)
            s.dialogueHidden=true
        end
    end
    explore(s)
    if s.pose then
        s.player:K2_SetActorLocation(s.pose.pos,false,{},true)
        s.p.controller:SetControlRotation(s.pose.rot)
    end
    if s.camera.StopCameraFade then s.camera:StopCameraFade() end
    if s.baseOffset then
        local off=s.camera.CameraPositionOffset
        off.X,off.Y,off.Z=s.baseOffset.X,s.baseOffset.Y,s.baseOffset.Z
        s.camera.SearchCameraFOVOverride=s.baseFov
    end
    if interrupted then
        local ok,err=pcall(resetBarFocus,s,cancelledPhase)
        if not ok then s.log("Bar focus reset failed: "..tostring(err)) end
    end
    s.log("Tavern exploration resumed in place")
end

local function selectGuide(s,show)
    local hud=original.barActor("WB_MainGame_C",s.world,s.valid)
    local guide=hud and hud.SelectGlassGuide
    if not s.valid(guide) then guide=original.barActor("WB_MainGame_SelectGlassGuide_C",s.world,s.valid) end
    if s.valid(guide) then
        if not show then guide:StartOut() end
        guide:SetVisibility(show and 3 or 1)
    end
end

function M.resume(s)
    local cancelledPhase
    if s.activity=="sip" then
        cancelledPhase=s.cup and s.cup.phase or "before"
        local current=live(s,s.scriptId,s.scriptAsset)
        if current then current:Abort() end
        for _,asset in ipairs({"CS_Search_BarDrinkTalk","CS_Search_BarDrink_CheersVoice","CS_Search_BarDrink_DrinkVoice"}) do
            local child=live(s,nil,asset)
            if child then child:Abort() end
        end
        lockControls(s,false)
        s.activity,s.scriptId,s.scriptAsset,s.cup=nil,nil,nil,nil
        if s.room then bar.sip(s.room,"end") end
        -- Abort skips the original script's guide, preview and glass cleanup.
        selectGuide(s,false)
        if s.valid(s.main.GlassPlacementHandler) then s.main.GlassPlacementHandler:Reset() end
        if s.valid(s.main.Board) then s.main.Board:SetActorHiddenInGame(true) end
        if s.valid(s.main.Player) then s.main.Player:SetActorHiddenInGame(true) end
    elseif s.pending and s.room then bar.sip(s.room,"end") end
    resume(s,cancelledPhase)
end

local function syncFam(s,now)
    local r=s.room
    if not r then return end
    bar.prepare(r)
    local f=r.fam
    if not f or f.limit==0 then return end
    s.cap=f.limit
    local mine=f.owner==r.seat
    s.unavailable=f.owner~=0 and not mine
    if s.pending then
        if mine and f.phase=="busy" then
            s.pending=nil
            s.state.fam=f.count
            if not run(s,"sip",drinkAsset) then
                bar.sip(r,"end")
            end
        elseif s.unavailable or f.phase=="away" or now-s.pending>6 then
            s.pending=nil
            if not s.unavailable then bar.sip(r,"end") end
        end
    end
    if s.activity or s.state.inside then return end
    if s.returning then
        if f.phase=="away" and mine then return end
        s.returning=nil
    end
    s.state.fam=f.count
    if s.pendingEntry and (f.phase~="away" or f.visit~=s.pendingEntry or s.unavailable or now-s.entryAt>6) then
        s.pendingEntry=nil
    end
    if f.phase=="away" then
        s.state.away=true
        if not s.retreated or s.departure then
            if s.talk then resume(s) end
            if not s.departure then
                s.departure=original.barDrunk(s)
                s.departureAt=now
            end
            local anim=s.departure
            if anim and now-s.departureAt<12 then
                if anim.playing() then
                    if not anim.shown then
                        anim.shown=true
                        setAway(s,true)
                        s.log("Bar drunk animation playing")
                    end
                    return
                elseif not anim.shown and now-s.departureAt<2 then return end
            end
            setAway(s,true)
        end
        if s.departure then s.departure.finish();s.departure=nil end
        if mine then
            -- Never start a private scene from a stale grant after a map change.
            local started=s.pendingEntry and M.story(s)
            s.pendingEntry=nil
            if not started then
                s.returning=bar.sip(r,"back")
                explore(s)
            end
        end
    else
        if s.departure then s.departure.finish();s.departure=nil end
        if s.retreated then setAway(s,false) end
        s.state.away=false
    end
end
function M.tick(s,r,k,now)
    if s.ending then return "ending" end
    local doorEvent=s.doorEvent
    s.doorEvent=nil
    syncFam(s,now)
    if s.activity=="story" then
        -- AchieveEnding and ShowEnding both precede the player's final input.
        -- Do not leave the room until HideEnding has finished.
        if now-s.since<=.5 or s.scripts:IsAnyScriptRunning() then
            local choice=original.barActor("WB_ChoiseSimple_C",s.world,s.valid)
            if choice and choice:IsVisible() then
                lockControls(s,true)
                if not s.p.controller.bShowMouseCursor then
                    s.p.controller.bShowMouseCursor=true
                    s.p.library:SetInputMode_GameAndUIEx(s.p.controller,choice,0,false,true)
                end
            end
            return
        end
        if s.state.visits>=3 then
            s.ending=true
            return "ending"
        end
        lockControls(s,false)
        s.activity,s.scriptId,s.scriptAsset=nil,nil,nil
        s.state.away,s.state.fam,s.state.inside=false,0,true
        s.p.surface:SetVisibility(4)
        explore(s)
    end
    if not s.valid(s.player) or not s.valid(s.camera) then return end
    local pos=s.player:K2_GetActorLocation()
    if pos.Z < -250 and not s.activity then
        s.player:K2_SetActorLocation({X=0,Y=0,Z=96},false,{},true)
        return
    end
    if not s.activity then refreshInteractions(s,now) end
    if not s.activity and not s.menu then
        -- The game's IA_Interact, target trace and WB_InteractInputButton own
        -- all keys, controller glyphs, proximity checks and focus feedback.
        if s.state.inside then
            local exit=live(s,nil,"CS_Search_FamRoomExit")
            if exit or doorEvent==exitDoor then
                if exit then exit:Abort() end
                leaveFamRoom(s)
                s.state.inside=nil
                if s.room then s.returning=bar.sip(s.room,"back") end
                setAway(s,false)
                resume(s)
                return
            end
        elseif s.state.away or s.unavailable or s.returning then
            local entry=live(s,nil,"CS_Search_FamRoomDoor")
            if entry or doorEvent==door then
                -- A second player can still have an active door prompt on
                -- the frame the winner arrives. Always stop the solo script.
                if entry then entry:Abort() end
                if not s.room then
                    M.story(s)
                else
                    explore(s)
                    if s.state.away and not s.departure and not s.returning and not s.pendingEntry
                        and bar.sip(s.room,"enter") then
                        s.pendingEntry,s.entryAt=s.room.fam.visit,now
                        s.log("Requested Fam room visit "..s.pendingEntry)
                        refreshInteractions(s,now)
                    end
                end
                return
            end
        else
            local asset="CS_Serach_ConfirmFinishSearch"
            local talk=live(s,nil,asset)
            if not talk then
                asset="CS_Search_FamTalk_Normal"
                talk=live(s,nil,asset)
            end
            if talk then
                s.atStool,s.talk,s.talkAsset=true,talk:GetAddress(),asset
                M.menu(s,true)
            elseif now>=(s.rememberAt or 0) then
                M.remember(s)
                s.rememberAt=now+.15
            end
        end
        if not s.state.inside and not s.talk then bar.walk(r,pos.X,pos.Y,pos.Z) end
    end
    for i=1,4 do
        if i~=r.seat then display(s,r,i,r.walkers[i],k,now) end
    end
    if s.talk then
        -- Don't leave our buttons holding input after the stock dialogue ends.
        -- A pending drink still needs the host's response before we can leave.
        if not s.pending and not s.scripts:IsAnyScriptRunning() then
            s.talk,s.talkAsset,s.atStool=nil,nil,nil
            resume(s)
            return
        end
        local choices=original.barActor("WB_ChoiseSimple_C",s.world,s.valid)
        if choices and choices:IsVisible() then
            choices:SetVisibility(1)
            original.takeInput(s.p)
        end
    end
    if s.menu then lockControls(s,true) end
    if s.menu and not s.activity and not k.inMenu and not s.p.controller.bShowMouseCursor then
        s.p.focusTarget:SetVisibility(0)
        original.takeInput(s.p)
    end
    if s.activity=="sip" then
        lockControls(s,true)
        local script=live(s,s.scriptId,s.scriptAsset)
        if not script and s.cup then
            -- If the list published a different wrapper, accept it only for
            -- the same live command. Never dereference a retired instance.
            local current=live(s,nil,s.scriptAsset)
            local cmd=current and current:GetCurrentCommand()
                if drink.phase(s,cmd) then
                script=current
                s.scriptId=current:GetAddress()
            end
        end
        local done=drink.finished(s,script,now)
        if not done and not k.inMenu then
            local cmd=script and script:GetCurrentCommand()
            local selecting=s.cup.phase=="ready" and s.valid(cmd) and
                cmd:GetFullName():match("^BCS_ChobiCommand_WaitSelectGlass ")
            local c=s.p.controller
            -- Keep the world hit test for the glass and the UMG cancel button.
            -- The stock camera cut can switch back to game-only after a click.
            if (selecting and not s.cup.guideShown) or not c.bShowMouseCursor
                or not c.bEnableClickEvents or not c.bEnableMouseOverEvents then
                c.bShowMouseCursor,c.bEnableClickEvents,c.bEnableMouseOverEvents=true,true,true
                s.p.library:SetInputMode_GameAndUIEx(c,nil,0,false,false)
            end
            if selecting and not s.cup.guideShown then
                selectGuide(s,true)
                s.cup.guideShown=true
            end
        end
        if s.room and s.cup.counted and not s.cup.reportedCount then
            s.cup.reportedCount=bar.sip(s.room,"count")
        end
        if not done then return end
        s.activity,s.scriptId,s.scriptAsset,s.cup=nil,nil,nil,nil
        s.ctx.log("Local sip complete")
        if s.room then bar.sip(s.room,"end") end
        -- The stock outro already reset the camera. Return to the saved pose
        -- without opening another choice or interrupting Fam's departure.
        s.atStool=nil
        resume(s)
    end
    if not s.room and s.state.away and not s.activity then setAway(s,true) end
end
return M
