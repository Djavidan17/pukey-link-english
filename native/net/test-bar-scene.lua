-- Run with the standalone Lua test interpreter. No engine, Steam or user saves.
local dir=...
package.path=dir.."/?.lua;"..package.path
local now=0
os.clock=function() return now end
local function noop() end
local function valid(v) return type(v)=="table" and not v.dead end
function FName(s) return s end
local objects,instances,inputs={},{},{}
local hooks={}
local function call(name) inputs[#inputs+1]=name end
local world={GetAddress=function() return 1 end}
local lookLocked,moveLocked=false,false
local c={
    IsLookInputIgnored=function() return lookLocked end,
    IsMoveInputIgnored=function() return moveLocked end,
    GetWorld=function() return world end,
    GetControlRotation=function() return {Pitch=8,Yaw=36,Roll=0} end,
    SetControlRotation=function(self,rot) self.rot=rot end,
    Possess=function(self,p) self.pawn=p; call("possess") end,
    SetIgnoreLookInput=function(_,on) assert(lookLocked~=on); lookLocked=on end,
    SetIgnoreMoveInput=function(_,on) assert(moveLocked~=on); moveLocked=on end,
    ResetIgnoreMoveInput=function() assert(not moveLocked); call("move") end,
    ResetIgnoreLookInput=function() assert(not lookLocked); call("look") end
}
local player={
    pos={X=18,Y=7,Z=94},GetAddress=function() return 77 end,
    K2_GetActorLocation=function(self) return self.pos end,
    K2_SetActorLocation=function(self,p) self.pos=p end,
    EnableInput=function(_,pc) assert(pc==c); call("enable") end
}
local p={
    controller=c,focusTarget={SetVisibility=function(self,v) self.v=v end},
    surface={SetVisibility=function(self,v) self.v=v end},
    library={SetInputMode_GameOnly=function(_,pc) assert(pc==c); call("game") end,
        SetInputMode_GameAndUIEx=function(_,pc,target,lock,hide,flush)
            assert(pc==c and lock==0 and not hide)
            if target then assert(target==objects.WB_ChoiseSimple_C and flush) else assert(not flush) end
            call("mixed")
        end}
}
local search={Start=function(_,win,event) assert(win and event==false); call("search") end}
local scripts={
    GetFullName=function() return "CBS_ScriptSubsystem runtime" end,AbortAll=noop,
    IsAnyScriptRunning=function() return #instances>0 end,
    RunningInstances={ForEach=function(_,each)
        for i,script in ipairs(instances) do if each(i,{get=function() return script end}) then break end end
    end}
}
local scene={barActor=function(n) return objects[n] end,barAsset=function(path) return {path=path} end,
    takeInput=function() c.bShowMouseCursor=true;call("menu") end}
package.loaded.original_scene=scene
objects.BP_Player_Search_C=player
objects.BCS_MainGameSubsystem={End=noop,GetCurrentFamAlcoholMax=function() return 6 end}
local subtitles=0
function objects.BCS_MainGameSubsystem:SetDialogueVisible(visible,duration)
    assert(duration==0)
    if visible then subtitles=subtitles+1 end
end
objects.BCS_SearchModeSubsystem=search
local function dof(distance,radius)
    return {FocalDistance=distance,CocRadius=radius,
        K2_GetScalarParameterValue=function(self,id) return self[id] end,
        SetScalarParameterValue=function(self,id,v) self[id]=v end}
end
objects.BP_GameplayCameraPlayerCameraManager_C={DofBlurMaterialInstance=dof(200,.0012)}
local light={SetShouldBeLoaded=noop, SetShouldBeVisible=noop, IsLevelVisible=function() return now>=1 end}
local game={GetStreamingLevel=function() return light end,GetPlayerPawn=function() return c.pawn end}
local function script(id,source,kind)
    local obj={kind=kind}
    function obj:GetSourceAsset() return {GetFullName=function() return "Source /test."..source end} end
    function obj:GetAddress() return id end
    function obj:GetCurrentCommand()
        assert(not self.dead,"Retired command was queried")
        return self.kind and {GetFullName=function() return self.kind.." /test.x" end}
    end
    function obj:Abort() assert(not self.dead); self.aborted=true end
    return obj
end
local scriptLibrary={RunScript=function(_,pc,asset)
    local cmd=script(27,asset.path:match("[^.]+$"),"CBS_Command_Wait")
    function cmd:GetOuter() return scripts end
    if asset.path:find("CS_Search_BarDrink",1,true) then
        local steps={}
        for i,name in ipairs({"FadeOut","PrepareBoardDrinkPreview","WaitSelectGlass","ShowBoardDrinkPreview",
            "BoardFaceToCamera","EndBoardDrinkPreview","Dialogue"}) do
            steps[i]={GetAddress=function() return i+100 end,
                GetFullName=function() return "BCS_ChobiCommand_"..name.." /test.cmd."..i end}
        end
        cmd.RuntimeCommands={ForEach=function(_,action)
            for i,obj in ipairs(steps) do action(i,{get=function() return obj end}) end
        end}
        function cmd:GetCurrentCommand() return steps[self.index] end
    end
    instances={cmd}
    return cmd
end}
function StaticFindObject(name)
    if name:find("EBCS_BoardLiquidSide") then return nil end
    return name:find("GameplayStatics") and game or scriptLibrary
end
local function point(id,index,level)
    local actor={InteractPointID=id,bHintOutlineActive=true,bIsFocused=true,bIsSpendSearchCost=true}
    function actor:GetAddress() return index end
    function actor:GetFullName() return "BP_InteractObjectReward_C Test"..index end
    function actor:GetWorld() return level or world end
    function actor:SetActorEnableCollision(on) self.collision=on end
    function actor:GetActorEnableCollision() return self.collision end
    function actor:SetCanInteract(on) self.enabled=on end
    function actor:EndFocus() self.bIsFocused=false end
    function actor:ClearHintOutline() self.bHintOutlineActive=false end
    actor["Stop Aura"]=function(self) self.noAura=true end
    return actor
end
local chair,gramophone,door,exit,rabbit=point(13,4),point(3,5),point(2,6),point(26,7),point(0,8)
local foreign=point(3,12,{GetAddress=function() return 10 end})
local rewards={chair,gramophone,door,exit,foreign}
local isolatedLevel={GetAddress=function() return 51 end}
local linked=point(5,17,isolatedLevel)
local function box()
    return {mode=2,GetCollisionEnabled=function(self) return self.mode end,
        SetCollisionEnabled=function(self,v) self.mode=v end}
end
linked.Box=box()
door.Box=box()
local function material(id) return {GetAddress=function() return id end} end
local function mesh(mat)
    return {overlay=mat,GetOverlayMaterial=function(self,custom,index)
            assert(custom==false and index==0)
            return self.overlay
        end,
        SetOverlayMaterial=function(self,v,custom,index)
            assert(custom==false and index==0)
            self.overlay=v
        end}
end
gramophone.FocusMID=material(75)
gramophone.OutlineActor={StaticMeshComponent=mesh(gramophone.FocusMID)}
linked.OutlineActor={StaticMeshComponent=mesh(material(92))}
search.InteractObjects={ForEach=function(_,cb) cb(1,{get=function() return linked end}) end}
local prompt={GetAddress=function() return 93 end,SetVisibility=function(self,v) self.v=v end}
local ability={GetFullName=function() return "GA_SearchMode_Player_SearchInteractObject_C runtime" end,
    ["Current Intractable Object"]=gramophone,["WB Interact Input"]=prompt}
function search:FindInteractObject(id)
    for _,a in ipairs(rewards) do if a.InteractPointID==id then return a end end
end
function FindAllOf(name)
    if name=="GA_SearchMode_Player_SearchInteractObject_C" then return {ability} end
    if name=="BP_InteractObjectReward_C" then return rewards end
    if name=="BP_InteractObject_Rabbit_C" then return {rabbit} end
    assert(name=="CBS_ScriptSubsystem"); return {scripts}
end
function RegisterHook(path,cb,after) hooks[path]=after or cb; return 1,2 end
function UnregisterHook(path,pre,post) assert(pre==1 and post==2); hooks[path]=nil end
local waiting=require("bar_scene")
local ctx={valid=valid,log=noop}
local resets,contextClass={},{}
local events,exits={},0
local function commands(...)
    local items={...}
    function items:ForEach(fn)
        for i,item in ipairs(self) do if fn(i,{get=function() return item end}) then break end end
    end
    return items
end
local function command(kind)
    return {name=kind,GetFullName=function() return kind.." /test.command" end}
end
local gate=command("CBS_Command_If")
gate.Conditions=commands(command("BCS_ChobiCondition_OneNightEnding"))
gate.ThenCommands=commands(command("BCS_ChobiCommand_RecordOneNight"),command("CBS_Command_RunScript"))
function scene.barAsset(path)
    local list
    if path:find("EVENT_090") then
        list=commands(command("Intro"),gate,command("NormalRoom"))
    elseif path:find("EVENT_020") then
        list=commands(command("Defeat"))
    elseif path:find("EVENT_100") or path:find("CS_Battle_GameOver") then
        list=commands(command("BCS_ChobiCommand_AchieveEnding"),command("BCS_ChobiCommand_ShowEnding"),
            command("BCS_ChobiCommand_WaitNext"),command("BCS_ChobiCommand_HideEnding"),command("Retry"))
    end
    return {path=path,Commands=list}
end
function ctx.construct(path,outer)
    if path=="/Script/ChobiScript.CBS_ScriptAsset" then
        assert(outer==scripts)
        return {Commands={},GetFullName=function() return "CBS_ScriptAsset /test.visit" end}
    end
    assert(outer.Commands)
    return {name=path:match("BCS_ChobiCommand_(.+)$"),RequiredContextClass=contextClass}
end
function scripts:CreateInstance(pc,source,_,cls)
    if source.path:find("EVENT_090") or source.path:find("EVENT_020") then
        local task=script(27,"visit","CBS_Command_Wait")
        function task:GetContext() return {} end
        function task:Start(asset)
            local sequence={}
            for i,cmd in ipairs(asset.Commands) do sequence[i]=cmd.name end
            events[#events+1]=table.concat(sequence,",")
            instances={self}
            return true
        end
        return task
    end
    assert(pc==c and cls==contextClass and source.path:match("%.CS_Search_BarDrink$"))
    local context={}
    return {GetContext=function() return context end, Start=function(_,asset,ctx)
        assert(ctx==context and asset~=source)
        local commands=asset.Commands
        if commands[1].name=="SetPlayerInFamRoom" then
            assert(commands[1].bInRoom==false and commands[2].name=="SetFamInRoom" and commands[2].bInRoom==false)
            assert(commands[3].name=="ClearFamRoomMorningTalk")
            exits=exits+1
            return true
        end
        assert(commands[1].name=="ResetDepthOfField" and commands[1].duration==0 and commands[1].Wait==false)
        if commands[2] then
            assert(commands[2].name=="ResetVignette" and commands[2].duration==.5 and commands[2].Wait==false)
        end
        resets[#resets+1]=#commands
        return true
    end}
end
local state={fam=0,player=0}
player.pos={X=97,Y=82,Z=95}
local s=assert(waiting.open(ctx,p,state))
assert(s.cap==4)
local r={seat=1,walkers={},portraits={[1]="fam"},names={}}
assert(not waiting.ready(s))
now=.6
assert(not waiting.ready(s))
now=1.1
assert(waiting.ready(s))
assert(chair.collision and chair.enabled and not chair.bIsSpendSearchCost)
assert(not gramophone.collision and not gramophone.enabled and not gramophone.bHintOutlineActive)
assert(gramophone.noAura and not gramophone.bIsFocused and not door.enabled and not exit.enabled)
assert(rabbit.collision==false and foreign.collision==nil)
assert(not gramophone.OutlineActor.StaticMeshComponent.overlay and linked.OutlineActor.StaticMeshComponent.overlay)
assert(linked.Box.mode==0 and not linked.enabled and door.Box.mode==0)
assert(not ability["Current Intractable Object"] and prompt.v==1)
ability["Current Intractable Object"]=chair
linked.Box.mode=2
local streamed=point(31,16)
rewards[#rewards+1]=streamed
gramophone.bHintOutlineActive=true
gramophone.collision=true
now=1.55
assert(c.pawn==player and player.pos.X==97 and s.pose.rot.Yaw==36)
assert(table.concat(inputs,",")=="search,game,possess,move,look,enable,game")
local before=#inputs
waiting.ready(s); waiting.tick(s,r,{},now)
assert(#inputs==before and r.walkers[1].x==97 and not s.menu)
assert(streamed.enabled==false and not gramophone.bHintOutlineActive and not gramophone.collision)
assert(ability["Current Intractable Object"]==chair and prompt.v==3 and linked.Box.mode==0)
waiting.remember(s)
assert(s.pose.rot.Yaw==36 and s.pose.pos.Y==82)
local stool=script(12,"CS_Serach_ConfirmFinishSearch","BCS_ChobiCommand_WaitChoice")
player.pos.X=457 -- the stock trace chooses the stool, not a local coordinate box
instances={stool}
waiting.tick(s,r,{},now)
assert(s.talk==12 and s.menu and inputs[#inputs]=="menu")
assert(c.bShowMouseCursor and lookLocked and moveLocked)
c.bShowMouseCursor=false
lookLocked,moveLocked=false,false
waiting.tick(s,r,{},now)
assert(c.bShowMouseCursor and lookLocked and moveLocked)
waiting.menu(s,false)
assert(not lookLocked and not moveLocked)
assert(stool.aborted and not s.talk and inputs[#inputs]=="game")
-- On both failed live attempts the menu reopened after 0.53 s. Recreate a
-- missing instance and a weak SourceAsset disappearing before the board.
local function sipTick(dt)
    now=now+dt
    assert(not waiting.tick(s,r,{},now))
end
for cup=1,2 do
    if cup==1 then
        local parent=script(16,"CS_Serach_ConfirmFinishSearch","CBS_Command_RunScript")
        local child=script(17,"CS_Search_FamTalk_Normal","BCS_ChobiCommand_WaitChoice")
        instances={parent,child}
        sipTick(.01)
        assert(s.menu and waiting.sip(s) and parent.aborted and child.aborted)
    else
        instances={script(18,"CS_Serach_ConfirmFinishSearch","BCS_ChobiCommand_WaitChoice")}
        sipTick(.01)
        assert(s.menu and c.bShowMouseCursor and waiting.sip(s))
    end
    assert(lookLocked and moveLocked and c.bEnableClickEvents and c.bEnableMouseOverEvents)
    assert(subtitles==2*cup-1)
    local original=instances[1]
    instances={}
    sipTick(.03); sipTick(.5); sipTick(1.2)
    assert(not s.menu and s.activity=="sip" and state.player==cup-1)
    instances={original}
    original.GetSourceAsset=function() return nil end
    original.index=3
    sipTick(2); sipTick(90)
    assert(c.bShowMouseCursor and inputs[#inputs]=="mixed")
    c.bShowMouseCursor,c.bEnableClickEvents,c.bEnableMouseOverEvents=false,false,false
    sipTick(.05)
    assert(c.bShowMouseCursor and c.bEnableClickEvents and c.bEnableMouseOverEvents)
    assert(lookLocked and moveLocked)
    assert(not s.menu and s.activity=="sip" and state.player==cup-1)
    original.index=5
    sipTick(4); sipTick(.3)
    assert(not s.menu and state.player==cup and state.fam==cup)
    instances={}
    sipTick(.01)
    instances={original}
    original.index=6
    sipTick(.07)
    assert(not s.menu and s.cup.hidden and state.fam==cup)
    instances={script(99,"CS_Search_BarDrinkTalk","CBS_Command_Wait")}
    sipTick(.1); sipTick(1)
    assert(lookLocked and moveLocked)
    assert(s.activity=="sip" and not s.menu)
    instances={}
    sipTick(.3)
    assert(not s.activity and not s.menu and state.player==cup)
    assert(not s.talk and not s.atStool and #instances==0 and not c.bShowMouseCursor)
    assert(not lookLocked and not moveLocked and inputs[#inputs]=="game")
    assert(player.pos.X==97 and c.rot.Yaw==36)
    sipTick(.05)
    assert(not s.menu and not c.bShowMouseCursor and inputs[#inputs]=="game")
    assert(not lookLocked and not moveLocked)
end
instances={script(19,"CS_Search_FamTalk_Normal","BCS_ChobiCommand_Dialogue")}
sipTick(.01)
assert(s.menu and lookLocked)
instances={}
sipTick(.01)
assert(not s.menu and not s.talk and not lookLocked and not moveLocked and not c.bShowMouseCursor)
assert(waiting.sip(s))
local interrupted=instances[1]
interrupted.index=3
sipTick(.8)
assert(lookLocked and moveLocked)
waiting.close(s,false)
assert(not lookLocked and not moveLocked)
assert(interrupted.aborted and state.player==2 and state.fam==2)
assert(#resets==0,"No resets on sip entry, stock completion or map teardown")
s=assert(waiting.open(ctx,p,state))
now=1.55
waiting.remember(s)
local mat=dof(1,8.18)
s.camera.DofBlurMaterialInstance=mat
instances={script(91,"CS_Search_FamTalk_Normal","BCS_ChobiCommand_WaitChoice")}
waiting.tick(s,r,{},now)
assert(s.talk==91 and s.menu)
assert(mat.FocalDistance==1 and mat.CocRadius==8.18)
waiting.resume(s)
assert(instances[1].aborted and resets[1]==1)
assert(mat.FocalDistance==200 and mat.CocRadius==.0012)
assert(waiting.sip(s))
local cancel=instances[1]
cancel.index=3
sipTick(.4)
waiting.resume(s)
assert(cancel.aborted and resets[2]==2 and state.player==2)

-- The post-drink dialogue runs under a top-level command after the weak
-- SourceAsset disappears. Don't abort another script with a recycled address.
assert(waiting.sip(s))
local closing=instances[1]
closing.index=7
local parent=closing:GetCurrentCommand()
local nested={GetAddress=function() return 900 end,GetOuter=function() return parent end}
closing.GetSourceAsset=function() return nil end
closing.GetCurrentCommand=function() return nested end
sipTick(.2)
assert(s.cup.phase=="done" and state.player==3)
waiting.resume(s)
assert(closing.aborted and resets[3]==1 and state.player==3 and not lookLocked and not c.bShowMouseCursor)
assert(waiting.sip(s))
local reused=script(s.scriptId,"CS_Unrelated","CBS_Command_Wait")
reused.GetSourceAsset=function() return nil end
reused.GetCurrentCommand=function() return {GetAddress=function() return 777 end,GetOuter=function() return reused end} end
instances={reused}
waiting.resume(s)
assert(not reused.aborted and resets[4]==1)
waiting.close(s,true)
-- Networked door. The stock script can be running when a competing grant arrives.
local sent={}
local peer={seat=2,mode="join",walkers={},portraits={[2]="fam"},names={},hostPeer=1,
    socket={send=function(_,id,msg) assert(id==1);sent[#sent+1]=msg;return true end}}
local bar=require("tavern")
local moving=true
scene.barDrunk=function() return {playing=function() return moving end,finish=noop} end
local shared={fam=0,player=0}
instances={}
local client=assert(waiting.open(ctx,p,shared,peer))
local function frame(data,interaction)
    if data then bar.snapshot(peer,data) end
    local cmd=interaction and script(524,interaction,"CBS_Command_Wait")
    instances=cmd and {cmd} or {}
    now=now+.1
    waiting.tick(client,peer,{},now)
    if cmd then assert(cmd.aborted) end
end
local knock="CS_Search_FamRoomDoor"
frame("SIP away 0 2 2 1",knock)
assert(shared.away and client.departure and not door.enabled and #sent==0)
moving=false
frame()
assert(door.enabled and not chair.enabled)
frame(nil,knock)
assert(sent[1]=="SIP enter 1" and not client.activity and not lookLocked and not moveLocked)
frame(nil,knock)
assert(#sent==1 and not door.enabled)
frame("SIP away 3 2 2 1",knock)
assert(not client.pendingEntry and not client.activity and not door.enabled and #sent==1)
frame("SIP free 0 0 2")
assert(not shared.away and chair.enabled)
scene.barDrunk=function() end
frame("SIP away 0 2 2 2")
local function actorRef(actor) return {get=function() return actor end} end
local function doorEvent(actor)
    hooks["/Game/Bacchus/Gameplay/Search/InteractObject/BP_InteractObjectReward.BP_InteractObjectReward_C:Interacted"](actorRef(actor))
end
local accept=hooks["/Script/Bacchus.BCS_InteractObject:CanAcceptInteractInput"]
assert(accept(actorRef(door))==false and accept(actorRef(chair))==nil)
assert(accept(actorRef(point(2,200,isolatedLevel)))==nil)
doorEvent(exit)
doorEvent(chair)
frame()
assert(#sent==1 and not client.pendingEntry)
doorEvent(door)
doorEvent(door)
frame()
assert(sent[2]=="SIP enter 2" and not client.activity and not door.enabled)
doorEvent(door)
frame()
assert(#sent==2)
frame("SIP away 2 2 2 2")
assert(client.activity=="story" and not client.pendingEntry)
now=now+1
frame()
assert(shared.inside and exit.enabled)
assert(accept(actorRef(exit))==false)
doorEvent(exit)
frame()
assert(not shared.inside and sent[3]=="SIP back")
frame("SIP free 0 0 2")
assert(chair.enabled and not shared.away and not client.returning)
frame("SIP away 0 2 2 3",knock)
now=now+7
frame("SIP away 2 2 2 3")
assert(not client.activity and sent[5]=="SIP back")
frame("SIP free 0 0 2")
frame("SIP away 0 2 2 4",knock)
local loadAsset=scene.barAsset
scene.barAsset=function() error("missing story") end
frame("SIP away 2 2 2 4")
scene.barAsset=loadAsset
assert(not client.activity and sent[7]=="SIP back" and not client.menu and not lookLocked)
waiting.close(client,false)
instances={}
door.Box=box() -- reloaded map has new collision components
objects.BCS_MainGameSubsystem.GetCurrentFamAlcoholMax=function() return 18 end
s=assert(waiting.open(ctx,p,state))
assert(s.cap==4)
state.away=true
local entry=script(24,"CS_Search_FamRoomDoor","CBS_Command_Wait")
instances={entry}
waiting.tick(s,r,{},now)
assert(door.enabled and door.Box.mode==2 and not chair.enabled and entry.aborted and s.activity=="story")
objects.WB_ChoiseSimple_C={IsVisible=function() return true end}
lookLocked,moveLocked,c.bShowMouseCursor=false,false,false
now=now+.65
waiting.tick(s,r,{},now)
assert(c.bShowMouseCursor and lookLocked and moveLocked)
objects.WB_ChoiseSimple_C=nil
assert(s.activity=="story" and p.surface.v==1)
instances[1].dead=true
instances={}
waiting.tick(s,r,{},now)
assert(state.inside and not state.away and not s.activity and p.surface.v==4)
assert(exit.enabled and not door.enabled and not chair.enabled and s.cap==4)
instances={script(25,"CS_Search_FamRoomExit","CBS_Command_Wait")}
assert(not waiting.tick(s,r,{},now) and not state.inside and instances[1].aborted)
assert(#resets==4,"Room exit has no bar camera to reset")
state.away=true
assert(waiting.story(s))
assert(s.state.visits==2 and events[#events]=="Intro,NormalRoom")
assert(shared.visits==1 and exits==2,"Rejected, late and failed requests never count")
instances={}
now=now+1
waiting.tick(s,r,{},now)
assert(state.inside)
doorEvent(exit)
waiting.tick(s,r,{},now)
assert(not state.inside and exits==3)
state.away=true
assert(waiting.story(s) and state.visits==3)
assert(events[#events]=="Intro,BCS_ChobiCommand_RecordOneNight,BCS_ChobiCommand_AchieveEnding,BCS_ChobiCommand_ShowEnding,BCS_ChobiCommand_WaitNext,BCS_ChobiCommand_HideEnding")
now=now+1
for _,kind in ipairs({"AchieveEnding","ShowEnding","WaitNext","HideEnding"}) do
    instances[1].kind="BCS_ChobiCommand_"..kind
    assert(not waiting.tick(s,r,{},now) and not s.ending and not state.inside)
end
instances={}
assert(waiting.tick(s,r,{},now)=="ending" and s.ending)
for _,role in ipairs({"guest","femme"}) do
    local ending=waiting.duelEnding(ctx,s.p,role)
    local intro=role=="guest" and "Intro" or "Defeat"
    assert(events[#events]==intro..",BCS_ChobiCommand_ShowEnding,BCS_ChobiCommand_WaitNext,BCS_ChobiCommand_HideEnding")
    now=now+1
    assert(waiting.duelPlaying(ending))
    instances[1].GetSourceAsset=function() return nil end
    assert(waiting.duelPlaying(ending))
    instances={}
    assert(not waiting.duelPlaying(ending))
end
scripts.RunningInstances.ForEach=function() error("Read a script after ending") end
assert(waiting.tick(s,r,{},now)=="ending")
waiting.close(s,true)
assert(not next(hooks))
print("Search, controls, repeated sips, camera resets, exit flags, personal visits and third-visit CG completion passed.")
