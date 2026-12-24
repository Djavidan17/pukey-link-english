-- No game or network. Exercise the same layout and buttons with minimal UMG stand-ins.
local dir,assets=...
package.path=dir.."/?.lua;"..package.path
local function valid(x) return type(x)=="table" end
function FText(s) return {ToString=function() return s end} end
function FName(s) return s end
local function noop() end
local function widget()
    local w={Font={OutlineSettings={}},value="",v=0}
    function w:SetVisibility(n) self.v=n end
    function w:SetClipping(n) self.clip=n end
    function w:GetVisibility() return self.v end
    function w:SetRenderTranslation(offset) self.dx=offset.X end
    function w:SetIsEnabled(n) self.enabled=n end
    function w:IsHovered() return self.hover end
    function w:IsPressed() return false end
    function w:SetColorAndOpacity(v) self.color=v end
    function w:SetFont(f) self.Font={Size=f.Size,OutlineSettings={OutlineSize=f.OutlineSettings.OutlineSize}} end
    function w:SetText(v) self.value=v:ToString() end
    function w:GetText() return FText(self.value) end
    function w:SetKeyboardFocus() self.focus=true end
    function w:HasKeyboardFocus() return self.focus end
    function w:SetRenderTransformAngle(a) self.angle=a end
    function w:SetBrushFromTexture(t) self.texture=t end
    function w:SetBrushColor(c) self.fill=c end
    function w:SetContent(c) c.Slot={SetVerticalAlignment=noop} end
    function w:SetHeightOverride(h) self.height=h end
    function w:SetWidthOverride(b) self.width=b end
    function w:AddChild(c) self.child=c end
    function w:AddChildToCanvas(c)
        self[#self+1]=c
        c.Slot={SetPosition=function(_,p) c.x,c.y=p.X,p.Y end,SetSize=function(_,v) c.w,c.h=v.X,v.Y end,
            SetZOrder=function(_,z) c.z=z end}
        return c.Slot
    end
    w.SetJustification,w.SetPadding,w.SetHintText,w.SetUserFocus=noop,noop,noop,noop
    w.SetRenderScale,w.SetRenderOpacity,w.RemoveFromParent=noop,noop,noop
    return w
end
local artCount=0
local scene={}
local template={NavText=widget(),NavButton={WidgetStyle={}},["Button Style"]={}}
function scene.walkerAsset(path)
    if assets then
        local file=assert(io.open(assets.."/"..path:match("^/Game/Bacchus/(.+)$")..".uasset","rb"),path)
        file:close()
    end
    artCount=artCount+1
    return {name=path}
end
function scene.mount(c,construct,ok,z,opaque)
    assert(opaque)
    return {owner={},canvas=widget(),controller=c,surface=widget(),z=z}
end
scene.choiceTemplate=function() return template end
scene.takeInput,scene.releaseInput=noop,noop
scene.duelHandLayout=function() return {} end
scene.createDuelHand=widget
package.loaded.original_scene=scene
local ctx={construct=widget,valid=valid,log=error}
function ctx.makeButton(_,_,text)
    local button,label=widget(),widget()
    label.value=text
    return {label=label,button=button,widget=button}
end
function ctx.click(b)
    local hit=b.fired
    b.fired=false
    return hit
end
local ui=require("lobby_ui")
local menu={template=template,controller={}}
local list={page=0,pages=1,host=true,pool="A",rows={},request=function(self,op,id) self.op,self.id,self.requestPool=op,id,self.pool end}
local function press(b) b.fired=true end
local function fit(w) assert(w.x>=140 and w.x+w.w<=1780 and w.y>=140 and w.y+w.h<=930) end
local function checkPlaque(p,text)
    local rail,title
    for _,w in ipairs(p.canvas) do
        if w.clip==1 and w[1] then rail=w end
        if w.value==text then title=w end
    end
    assert(rail and rail.x+rail.w/2==960 and rail.y>=0 and rail.y+rail.h<=145)
    assert(rail[1].texture.name:find("FRAME_HEADING_SERIF",1,true))
    assert(title and title.x+title.w/2==960 and title.y+title.h<rail.y+rail.h)
end
local lobby=ui.lobby(ctx,menu)
checkPlaque(lobby,"Multiplayer Tavern")
assert(lobby.server.label.value=="Refereed Hall" and lobby.casual.label.value=="Casual Hall")
local function step() return ui.tickLobby(ctx,lobby,list,false) end
ctx.escape=true
assert(step()=="exit")
ctx.escape=false
step()
assert(lobby.empty.value=="No public rooms yet" and lobby.still[1].v==3 and lobby.columns[1].v==1)
assert(lobby.next.widget.v==1 and lobby.prev.widget.v==1)
for _,b in ipairs(lobby.actions) do fit(b.widget) end
for _,name in ipairs({"create","join","exit"}) do press(lobby[name]); assert(step()==name) end
local refresh,quick=lobby.reload.widget,lobby.quick.widget
assert(refresh.y==quick.y and refresh.h==quick.h and refresh.w==quick.w and refresh.x+refresh.w<quick.x)
assert(lobby.prev.widget.w==lobby.next.widget.w and lobby.next.widget.w<refresh.w and lobby.next.widget.h<refresh.h)
local top={lobby.server,lobby.casual,lobby.create,lobby.join,lobby.exit}
for i,b in ipairs(top) do
    assert(b.widget.h==top[1].widget.h)
    if i<5 then
        assert(b.widget.w==top[1].widget.w and b.widget.x+b.widget.w+22==top[i+1].widget.x)
    else assert(b.widget.w>top[1].widget.w and b.widget.w<top[1].widget.w*1.2) end
end
assert(lobby.columns[2].value=="Mode" and lobby.columns[3].value=="Ping")
assert(lobby.columns[2].x==701 and lobby.columns[1].x+lobby.columns[1].w<lobby.columns[2].x)
assert(lobby.status.x+lobby.status.w<lobby.prev.widget.x and lobby.next.widget.x+lobby.next.widget.w<refresh.x)
assert(quick.x+quick.w==lobby.exit.widget.x+lobby.exit.widget.w)
press(lobby.reload);step();assert(list.op=="LIST" and list.requestPool=="A")
press(lobby.quick);step();assert(list.op=="QUICK" and list.requestPool=="A")
list.pages=2
for i=1,8 do list.rows[i]={id="id"..i,name=string.rep("酒",20),count=i%3+1,mode=i%2==0 and "party" or "fast",ms=48} end
step()
assert(lobby.still[1].v==1 and lobby.columns[1].v==3 and lobby.empty.value=="")
for i,row in ipairs(lobby.rows) do
    fit(row.btn.widget)
    assert(row.btn.widget.y+row.btn.widget.h<820 and row.labels[3].value=="~48 ms")
    assert(row.labels[2].value==(i%2==0 and "Guest · Normal" or "Guest · Fast"))
    assert(row.labels[1].Font.Size==15 and row.labels[2].x==lobby.columns[2].x)
    for j=1,5 do assert(row.labels[j].x+row.labels[j].w<row.labels[j+1].x) end
    press(row.btn); step(); assert(list.op=="OPEN" and list.id=="id"..i)
end
list.op=nil
for mode,title in pairs({drunk="Drunkard · Normal",drunkfast="Drunkard · Fast",duel="Femme Mode"}) do
    list.rows[1].mode=mode
    step()
    local labels=lobby.rows[1].labels
    assert(labels[1].value==string.rep("酒",20) and labels[2].value==title)
    assert(labels[3].value=="~48 ms" and labels[4].value==(mode=="duel" and "2 / 2" or "2 / 4"))
end
list.rows[1].mode="fast"
list.rows[1].playing=true
list.rows[1].count=4
lobby.rows[1].btn.button.hover=true
press(lobby.rows[1].btn);step()
assert(not list.op and not lobby.rows[1].btn.button.enabled)
assert(lobby.rows[1].labels[6].value=="In Game" and lobby.rows[1].labels[4].value=="4 / 4")
assert(lobby.rows[1].focus.v==1 and lobby.rows[1].arrow.v==1)
list.rows[1].playing=false;list.rows[1].count=2
list.rows[1].ms=nil;step();assert(lobby.rows[1].labels[3].value=="—")
assert(not list.op and lobby.rows[1].btn.button.enabled and lobby.rows[1].labels[6].value=="Join")
press(lobby.next); step(); assert(list.op=="LIST" and list.id==1)
lobby.rows[1].btn.button.hover=true; step()
assert(lobby.rows[1].focus.v==3 and lobby.rows[1].bg.v==1)
assert(lobby.serverMark.v==3 and lobby.casualMark.v==1)
local q={count=1,votes=0,route="A"}
local function matchStep() return ui.tickLobby(ctx,lobby,list,true,nil,q) end
matchStep()
assert(not lobby.matching and lobby.exit.label.value=="Leave Room")
assert(lobby.rows[1].labels[1].value=="Quick Room" and not lobby.rows[1].btn.button.enabled)
press(lobby.exit);assert(matchStep()=="leaveQuick")
q.count=2; matchStep()
local dialog=lobby.matching
assert(dialog.title.value=="Match Found" and dialog.count.value=="Players found: 2/4")
assert(dialog.start.label.value=="Start 0/2" and dialog.leave.label.value=="Leave Room")
press(dialog.start);assert(matchStep()=="vote")
q.count,q.votes,q.voted=3,1,true
press(dialog.start);assert(not matchStep() and not dialog.start.button.enabled)
assert(dialog.start.label.value=="Start 1/3")
press(dialog.leave);assert(matchStep()=="leaveQuick")
ctx.escape=true;assert(matchStep()=="leaveQuick");ctx.escape=false
q.count=1;matchStep();assert(dialog.shade.v==1 and dialog.start.widget.v==1)
q.count=4;q.voted=false;matchStep();assert(not dialog.start.button.enabled and dialog.hint.value:find("Starting"))
step();assert(lobby.exit.label.value=="Leave Lobby" and dialog.shade.v==1)
local public=ui.create(ctx,menu,list.pool)
ctx.escape=true
assert(ui.tickCreate(ctx,public,list)=="close")
ctx.escape=false
checkPlaque(public,"Refereed Hall · Create Room")
ui.tickCreate(ctx,public,list)
assert(public.roomType=="public" and not public.private and not public.casual and public.hint.value:find("The server runs the match"))
assert(public.hint.value:find("Listed in the Refereed Hall"))
assert(public.mode.label.value=="Normal Mode")
press(public.mode);ui.tickCreate(ctx,public,list);assert(public.mode.label.value=="Fast Mode" and public.gameMode=="fast")
press(public.mode);ui.tickCreate(ctx,public,list);assert(public.mode.label.value=="Normal Mode" and public.gameMode=="party")
assert(public.modeScroll.h==598 and public.modeScroll.child.height==912 and public.duel.widget.y==628)
press(public.drunk);ui.tickCreate(ctx,public,list)
assert(public.gameMode=="drunk" and public.drunk.mark.v==3 and public.party.mark.v==1)
press(public.mode);ui.tickCreate(ctx,public,list)
assert(public.gameMode=="drunkfast" and public.ruleLabel.value=="Drunkard Rules")
press(public.duel);ui.tickCreate(ctx,public,list);assert(public.error and public.gameMode=="drunkfast")
press(public.party);ui.tickCreate(ctx,public,list);assert(not public.error and public.gameMode=="fast")
press(public.drunk);ui.tickCreate(ctx,public,list)
public.input.value="Server test"
press(public.accept)
assert(ui.tickCreate(ctx,public,list)=="host" and public.roomType=="public" and public.gameMode=="drunkfast")
ui.close(ctx,public)
function list:switch() self.pool=self.pool=="S" and "A" or "S";self.rows={} end
press(lobby.casual);step();step()
assert(list.pool=="S" and lobby.casualMark.v==3 and lobby.empty.value=="No casual rooms yet")
press(lobby.casual);step();assert(list.pool=="S")
press(lobby.quick);step();assert(list.op=="QUICK" and list.requestPool=="S")
local p=ui.create(ctx,menu,list.pool)
checkPlaque(p,"Casual Hall · Create Room")
ui.tickCreate(ctx,p,list)
assert(p.roomType=="casual" and p.casualMark.v==3 and p.hint.value:find("used by Quick Match"))
assert(p.hint.value:find("Listed in the Casual Hall"))
press(p.duel);ui.tickCreate(ctx,p,list)
assert(p.gameMode=="duel" and p.roomType=="casual" and p.duel.mark.v==3 and p.mode.label.value=="Femme")
press(p.mode);ui.tickCreate(ctx,p,list);assert(p.hostGuest and p.mode.label.value=="Guest")
press(p.private);ui.tickCreate(ctx,p,list);assert(p.roomType=="private" and not p.error)
press(p.casual);ui.tickCreate(ctx,p,list);assert(p.roomType=="casual" and not p.error and p.casual.label.value=="Public Room")
p.input.value="Public duel test"
press(p.accept);assert(ui.tickCreate(ctx,p,list)=="host" and p.gameMode=="duel" and p.hostGuest)
list.rows={{id="A0A0A0A0",name=p.name,mode="duel",route="S",count=1}}
step();assert(lobby.rows[1].labels[4].value=="1 / 2" and lobby.rows[1].btn.button.enabled)
list.rows[1].playing=true;list.rows[1].count=2
step();assert(lobby.rows[1].labels[4].value=="2 / 2" and not lobby.rows[1].btn.button.enabled)
list.rows={}
press(p.party);ui.tickCreate(ctx,p,list);press(p.casual);ui.tickCreate(ctx,p,list)
fit(p.casual.widget);fit(p.private.widget)
assert(p.casual.widget.x+p.casual.widget.w<p.private.widget.x and p.mode.widget.y+p.mode.widget.h<p.hint.y)
press(p.private);ui.tickCreate(ctx,p,list)
assert(p.roomType=="private" and p.privateMark.v==3 and p.hint.value:find("not used by Quick Match"))
p.input.value="Invite only"
press(p.accept);assert(ui.tickCreate(ctx,p,list)=="host" and p.roomType=="private")
press(p.casual);ui.tickCreate(ctx,p,list)
assert(p.roomType=="casual" and p.privateMark.v==1)
press(lobby.server);step();step();assert(list.pool=="A")
local a,b=p.accept.widget,p.back.widget
fit(a); fit(b)
assert(a.y==b.y and a.w==b.w and a.w<300 and a.x+a.w<b.x and b.x+b.w==1746)
local chars,focus,composing
local net={roomNameText=function(on) local r=chars; chars=nil; focus=on; return r,composing end}
local function input(time,text,keys)
    if text then p.input.value=text end
    chars=keys
    ui.nameInput(p,false,net,time)
end
input(.01,"")
input(.02,nil,"梵と酒館ABC한글繁體42")
input(.10)
assert(p.input.value=="梵と酒館ABC한글繁體42")
input(.12,nil,"\b\b🍷")
input(.20)
assert(p.input.value=="梵と酒館ABC한글繁體🍷")
input(.21,nil,"\b")
input(.30)
assert(p.input.value=="梵と酒館ABC한글繁體")
composing=true
input(.31,"")
input(.32,nil,"日本語")
input(.44)
assert(p.input.value=="")
composing=false
input(.45,"日本語")
input(.56)
assert(p.input.value=="日本語")
input(.58,nil,("酒"):rep(19))
input(.68)
assert(p.input.value=="日本語"..("酒"):rep(17))
press(p.accept)
assert(ui.tickCreate(ctx,p,list)=="host" and p.name==p.input.value)
input(1,"Tavern")
input(1.03,nil,"01")
input(1.11)
assert(p.input.value=="Tavern01")
input(1.14,"Tavern012","2")
input(1.24)
assert(p.input.value=="Tavern012")
input(1.28,"1234567890123456789")
input(1.31,nil,"00")
input(1.39)
assert(p.input.value=="12345678901234567890")
press(p.accept)
assert(ui.tickCreate(ctx,p,list)=="host" and p.name=="12345678901234567890")
ui.nameInput(p,true,net,2)
assert(not focus)
-- Digits immediately followed by a click. Slate may keep or drop keyboard focus.
ctx.nameInput=function(target,off,commit) ui.nameInput(target,off,net,2.02,commit) end
input(2,"Tavern")
chars="29"
p.input.focus=false
press(p.accept)
assert(ui.tickCreate(ctx,p,list)=="host" and p.name=="Tavern29" and not focus)
p.input.focus=true
input(2,"Room")
chars="7"
press(p.accept)
assert(ui.tickCreate(ctx,p,list)=="host" and p.name=="Room7" and focus)
input(2.2,"Room7","8")
input(2.24,"Room78")
input(2.32)
assert(p.input.value=="Room78")
ui.close(ctx,p)
assert(not focus)
local ending=ui.ending(ctx,menu)
checkPlaque(ending,"Multiplayer Tavern")
local words,centers={},{}
for _,w in ipairs(ending.canvas) do
    if w.angle and w.value~="" then
        assert(w.angle~=0)
        words[#words+1]=w.value
        centers[#centers+1]=w.x+w.w/2
    end
end
assert(#words==4 and table.concat(words," ")=="You Missed the Party")
for i=2,4 do assert(centers[i]>centers[i-1]) end
press(ending.again); assert(ui.tickEnding(ctx,ending)=="create")
press(ending.title); assert(ui.tickEnding(ctx,ending)=="title")
assert(ui.curtain(ctx,menu.controller))
local waiting=require("bar_scene")
local portraits=require("portraits")
local rooms=require("rooms")
local hostPortrait,owner="fam","Manager"
local world={GetAddress=function() return 123 end}
local currentMenu
function FindAllOf(name)
    assert(name=="WB_GameMenu_C")
    return currentMenu and {currentMenu} or {}
end
local function panel(name,kind,children)
    local obj=widget()
    obj.name=name
    function obj:GetFullName() return "Widget /test."..name end
    function obj:IsA(class)
        return class=="/Script/UMG."..kind or (children~=nil and class=="/Script/UMG.PanelWidget")
    end
    function obj:GetChildrenCount() return #children end
    function obj:GetChildAt(i) return children[i+1] end
    return obj
end
local function openMenu(id)
    local parts,children={},{}
    for _,name in ipairs({"CoinBox","RoundBox","GlassIcon","LevelRow","XPBarBox","SoulLabel","SoulPanel","StatusList",
        "TrickNewBadge","BackButton","BackGuideGlyph","WB_Common_Frame"}) do
        parts[name]=panel(name,"Image")
        children[#children+1]=parts[name]
    end
    local buttons={}
    for _,name in ipairs({"TrickListButton","SettingButton","TitleButton","QuitButton"}) do
        parts[name]=panel(name,"NativeButton")
        parts[name].Slot={SetPadding=noop,SetHorizontalAlignment=noop}
        buttons[#buttons+1]=parts[name]
    end
    parts.MenuButtons=panel("MenuButtons","VerticalBox",buttons)
    parts.MenuButtons.Slot={SetAutoSize=noop,SetPosition=function(_,p) parts.MenuButtons.x=p.X end,SetSize=noop}
    children[#children+1]=parts.MenuButtons
    parts.Content=panel("Content","CanvasPanel",children)
    local root=panel("Root","CanvasPanel",{panel("PanelOverlay","Overlay",{parts.Content})})
    currentMenu={WidgetTree={RootWidget=root,GetAddress=function() return id*10 end},
        GetWorld=function() return world end,GetAddress=function() return id end,
        GetFullName=function() return "WB_GameMenu_C /menu" end,
        IsInViewport=function() return true end,IsVisible=function() return true end}
    return parts
end
local surface=widget()
local waitingPage={owner={},canvas=widget(),controller={},surface=surface}
local k=ui.room(ctx,waitingPage)
local s={menu=true,state={player=1,fam=1},cap=6,p=waitingPage,valid=valid,world=world,cache={}}
local r={mode="host",seat=1,portraits={hostPortrait},names={owner},portrait=hostPortrait,code="private",gameMode="party",
    roomName="Tavern 2026",public=true}
waiting.tick=noop
local function stepRoom() return ui.tickRoom(ctx,k,s,r,list,1) end
stepRoom()
assert(not k.guide and not k.room and not k.invite and not k.exit)
assert(k.back.widget.v==0 and k.sip.widget.v==0 and k.stop.widget.v==1)
assert(k.sip.label.value=="Have a Drink With Me" and k.back.label.value=="Keep Exploring")
s.talk=27
waiting.resume=function(state) state.activity,state.talk,state.menu=nil,nil,false end
press(k.back)
assert(not stepRoom() and not s.menu and not s.talk)
s.menu,s.talk,ctx.escape=true,28,true
assert(not stepRoom() and not s.menu and not s.talk)
ctx.escape=false
s.menu,s.talk=false,nil
stepRoom()
assert(k.back.widget.v==1 and k.sip.widget.v==1 and not k.pause)
s.menu=true
waiting.sip=function(state) state.activity="sip"; state.menu=false; return true end
press(k.sip)
stepRoom()
assert(k.stop.widget.v==0 and k.back.widget.v==1 and k.sip.widget.v==1)
stepRoom()
assert(k.stop.widget.v==0 and k.back.widget.v==1 and k.sip.widget.v==1)
press(k.stop); assert(not stepRoom() and not s.activity)
s.activity,ctx.escape="sip",true
assert(not stepRoom() and not s.activity)
ctx.escape=false
s.activity=nil
local parts=openMenu(4)
stepRoom()
local pause=k.pause
assert(pause and surface.v==1 and #parts.Content==1)
for _,name in ipairs({"CoinBox","RoundBox","GlassIcon","LevelRow","XPBarBox","SoulLabel","SoulPanel","StatusList"}) do
    assert(parts[name].v==1,name)
end
assert(parts.MenuButtons.v==4 and parts.BackButton.v==0 and parts.WB_Common_Frame.v==0)
assert(parts.TrickListButton.v==1 and parts.TrickNewBadge.v==1)
assert(parts.MenuButtons.x==95 and parts.BackButton.dx<0 and parts.BackGuideGlyph.dx<0)
assert(pause.name.value==r.roomName and pause.host.value:find(owner) and pause.info.value:find("1 / 4"))
assert(not pause.info.value:find(r.code) and pause.begin.button.enabled==false)
assert(not pause.privacy and pause.info.value:find("Casual Room"))
r.gameMode="drunkfast";stepRoom()
assert(pause.tricks.widget.v==1 and pause.info.value:find("Drunkard · Fast"))
r.gameMode="party";stepRoom()
for _,btn in ipairs(pause.actions) do assert(btn.label.Font.Size==(btn==pause.outfit and 25 or 28)) end
for i,btn in ipairs({pause.invite,pause.copy,pause.begin}) do
    local w=btn.widget
    assert(w.v==0 and w.x==910 and w.w==480 and w.y==338+(i-1)*118)
end
for _,btn in ipairs({pause.tricks,pause.outfit,pause.exit}) do
    local w=btn.widget
    assert(w.v==0 and w.x==447 and w.x+w.w<900 and w.y>=407 and w.y+w.h<694)
end
r.code,r.relayCode=nil,"C20-"..("B"):rep(40)
stepRoom()
assert(pause.invite.widget.v==1 and pause.copy.widget.v==0 and pause.host.value:find("Cloud relay"))
r.authority=true;stepRoom();assert(pause.info.value:find("Public Room") and pause.invite.widget.v==1)
r.authority=nil
r.code,r.relayCode="private",nil
stepRoom()
press(pause.tricks); stepRoom(); stepRoom()
local book=pause.book
assert(#book.buttons==12 and parts.MenuButtons.v==1 and parts.BackButton.v==1)
assert(pause.invite.widget.v==1 and pause.exit.widget.v==1)
local cards=require("trick_catalog")
-- The real menu can draw a single line even when AutoWrapText is set.
-- Verify the actual FText, including the space reserved above the next control.
local function checkBookText(label,source,below)
    assert(label.value:gsub("\n"," ")==source,source)
    local lines=0
    for line in (label.value.."\n"):gmatch("(.-)\n") do
        lines=lines+1
        assert(line~="" and not line:match("^[%%,.]"),line)
        assert(require("text_fit").em(line)*label.Font.Size*4/3+12<=label.w,"Guide line too wide: "..line)
    end
    -- In-game GetDesiredSize measured 44.3 units per 20 pt line at 2560x1440.
    assert(lines*label.Font.Size*2.25<=label.h and label.y+label.h+10<=below,"Guide text too tall: "..source)
end
assert(book.description.y>book.name.y+book.name.h and book.effect.y>book.gate.y+book.gate.h)
for _,tab in ipairs(book.tabs) do assert(tab.widget.y+tab.widget.h+10<=book.gate.y) end
for i,card in ipairs(cards) do
    press(book.buttons[i]); stepRoom()
    for rank=1,4 do
        press(book.tabs[rank]); stepRoom()
        assert(book.buttons[i].art.texture.name:match("LEVEL"..rank.."$"))
        assert(book.name.value==card.name and book.gate.value==card.ranks[rank].gate)
        checkBookText(book.description,card.description,book.tabs[1].widget.y)
        checkBookText(book.effect,card.ranks[rank].effect,book.close.widget.y)
        if card.id=="double" and rank==4 then
            assert(book.effect.value:gsub("\n"," "):match("^50%%.* 30%% chance of a Demon's Liver Lv%.1 at settlement%.$"))
        end
        if card.id=="bell" then assert(book.effect.value:find(({30,40,55,70})[rank].."%",1,true)) end
        if card.id=="kiss" then assert(book.gate.value:find("max")) end
    end
end
press(book.close); stepRoom(); stepRoom()
press(pause.tricks); stepRoom(); stepRoom()
ctx.escape=true
assert(not stepRoom() and not pause.reading)
ctx.escape=false
stepRoom()
assert(parts.MenuButtons.v==4 and parts.BackButton.v==0 and parts.BackGuideGlyph.v==0)
assert(book.buttons[1].widget.v==1 and pause.invite.widget.v==0)
r.portraits[2]="fam"
press(pause.begin); assert(stepRoom()=="begin")
r.public=false;stepRoom();assert(pause.info.value:find("Private Room"))
local invited,shared=false,false
rooms.invite=function() invited=true; return true end
rooms.copyCode=function() shared=true; return true end
press(pause.invite); stepRoom()
press(pause.copy); stepRoom()
assert(invited and shared)
local chosen
assert(portraits.byId.fam.name=="Femme")
assert(#portraits.available(ctx.root,true)==1 and #portraits.options==1)
portraits.available=function() return {portraits.byId.fam,{name="Custom",id="a01"}} end
portraits.load=function(_,_,id) return {texture=id,aspect=id=="fam" and .57 or 1.35} end
ctx.choose=function(id) chosen=id end
press(pause.outfit); stepRoom(); stepRoom()
local pic=pause.picker
ctx.escape=true
assert(not stepRoom() and not pause.index)
ctx.escape=false
stepRoom()
press(pause.outfit); stepRoom(); stepRoom()
assert(pic.name.value=="Femme" and pic.portrait.texture=="fam" and pause.name.v==1)
assert(pic.prev.widget.v==0 and pic.next.widget.v==0 and pic.use.widget.v==0 and pause.exit.widget.v==1)
for _,w in ipairs(pic.widgets) do assert(w.v==3 and w.x>0 and w.x+w.w<840) end
press(pic.next); stepRoom()
assert(pic.name.value=="Custom" and pic.portrait.texture=="a01")
assert(math.abs(pic.portrait.w/pic.portrait.h-1.35)<.001 and pic.portrait.w<=310)
press(pic.prev); stepRoom(); assert(pic.portrait.texture=="fam")
press(pic.cancel); stepRoom(); stepRoom(); assert(not chosen and pause.name.v==3)
press(pause.outfit); stepRoom(); stepRoom(); press(pic.next); stepRoom()
press(pic.use); stepRoom(); stepRoom()
assert(chosen=="a01" and pause.name.v==3 and #parts.Content==1)
r.gameMode,r.hostGuest,r.seats,r.resuming,r.port="duel",false,{},{},1234
stepRoom()
assert(pause.outfit.label.value=="Switch to Guest")
press(pause.outfit);stepRoom();stepRoom()
assert(not pause.index and r.hostGuest and pause.outfit.label.value=="Switch to Femme")
press(pause.outfit);stepRoom();stepRoom()
assert(not r.hostGuest and pause.outfit.label.value=="Switch to Guest")
r.gameMode="party";stepRoom()
assert(pause.outfit.label.value=="Choose Character")
currentMenu=nil; stepRoom(); assert(surface.v==4)
r.mode,r.seat="join",2
openMenu(5); stepRoom()
assert(k.pause~=pause)
pause=k.pause
assert(not pause.privacy and pause.begin.widget.v==1 and pause.invite.widget.v==0)
assert(pause.outfit.widget.x==pause.exit.widget.x and pause.exit.widget.y>pause.outfit.widget.y)
assert(pause.tricks.widget.v==0 and pause.copy.widget.v==0)
press(pause.begin); assert(not stepRoom() and not r.public)
press(pause.exit); assert(stepRoom()=="leave")
s.activity="story"
ui.tickRoom(ctx,{},s,r,list,1) -- story owns the UI, never access old controls
print("Lobby, multilingual input, ending, two dialogue actions, native Esc menu, 48 unlocked card ranks, host permissions and left portrait picker passed. Art references: "..artCount)
