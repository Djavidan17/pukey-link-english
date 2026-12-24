-- Screen-space layer shared by the live tavern and the match viewport.
local chat=require("chat")
local original=require("original_scene")
local match=require("match_ui")
local meter=require("world_meter")
local fit=require("text_fit")
local frames
local M={}
local white={R=1,G=.95,B=.92,A=1}
local rose={R=1,G=.27,B=.44,A=1}
local peach={R=1,G=.71,B=.37,A=1}
local dark={R=.018,G=.01,B=.022,A=.94}
local function hit(p,x,y,w,h)
    return p and p.x>=x and p.y>=y and p.x<x+w and p.y<y+h
end
local function move(w,x,y) w.Slot:SetPosition({X=x,Y=y}) end
local function show(w,on) w:SetVisibility(on and 3 or 1) end
local text=fit.set
local function widget(u,parent,kind,x,y,w,h,z)
    local item=u.ctx.construct("/Script/UMG."..kind,u.p.owner)
    local slot=parent:AddChildToCanvas(item)
    slot:SetPosition({X=x,Y=y})
    slot:SetSize({X=w,Y=h})
    slot:SetZOrder(z or 1)
    item:SetVisibility(3)
    return item
end
local function label(u,parent,t,x,y,w,h,size,tint,center)
    local v=widget(u,parent,"TextBlock",x,y,w,h,4)
    v:SetFont(u.p.template.NavText.Font)
    local f=v.Font
    f.Size=size
    f.OutlineSettings.OutlineSize=2
    f.OutlineSettings.OutlineColor={R=0,G=0,B=0,A=1}
    v:SetFont(f)
    v:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=tint or white})
    v:SetJustification(center and 1 or 0)
    v:SetClipping(1)
    if center then fit.track(v,w,0) end
    text(v,t)
    return v
end
local function panel(u,parent,x,y,w,h,color)
    local v=widget(u,parent,"Border",x,y,w,h,0)
    v:SetBrushColor(color or dark)
    return v
end
local function texture(u,key)
    local t=u.cache[key]
    if not u.ctx.valid(t) then
        local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        t=lib:ImportFileAsTexture2D(u.p.surface,u.path..key..".png")
        assert(u.ctx.valid(t),"chat texture missing: "..key)
        u.cache[key]=t
    end
    return t
end

-- The game's Slate hardware cursor is not drawn reliably by the native
-- viewport after an input-mode handoff.  Keep the operating-system arrow as
-- the bottom layer and add the same CommonUI virtual pointer that the game
-- uses for its modal UI as a normal, hit-test-invisible widget.  This gives
-- chat and the reaction wheel a visible in-game cursor even when the native
-- cursor is suppressed by another scene layer.
local virtualPointerClass =
    "/Engine/Plugins/Runtime/CommonUI/Content/WBP_VirtualPointer.WBP_VirtualPointer_C"
local virtualPointerMaterial =
    "/Engine/Plugins/Runtime/CommonUI/Content/M_UI_VirtualPointer.M_UI_VirtualPointer"
local function gamePointer(u,point,want)
    if not want then
        if u.virtualPointer and u.ctx.valid(u.virtualPointer) then
            show(u.virtualPointer,false)
        end
        return
    end
    if not u.virtualPointer or not u.ctx.valid(u.virtualPointer) then
        local ok,widgetOrError=pcall(function()
            local cls=StaticFindObject(virtualPointerClass)
            if not u.ctx.valid(cls) then
                local loadedOk,loaded=pcall(LoadAsset,virtualPointerClass)
                cls=loadedOk and u.ctx.valid(loaded) and loaded or StaticFindObject(virtualPointerClass)
            end
            if not u.ctx.valid(cls) and class then
                local classOk,classValue=pcall(class,virtualPointerClass)
                cls=classOk and u.ctx.valid(classValue) and classValue or nil
            end
            local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
            assert(u.ctx.valid(lib),"UMG widget library unavailable")
            local w
            if u.ctx.valid(cls) then
                local createOk,created=pcall(function()
                    return lib:Create(u.p.controller,cls,u.p.controller)
                end)
                if createOk and u.ctx.valid(created) then w=created end
            end
            -- Some builds do not expose the generated CommonUI class through
            -- StaticFindObject even though the material is cooked.  The
            -- material is the same cursor art used by WBP_VirtualPointer, so
            -- use it on a plain Image as a compatible fallback.
            if not w then
                local mat=StaticFindObject(virtualPointerMaterial)
                if not u.ctx.valid(mat) then
                    local loadedOk,loaded=pcall(LoadAsset,virtualPointerMaterial)
                    mat=loadedOk and u.ctx.valid(loaded) and loaded or StaticFindObject(virtualPointerMaterial)
                end
                assert(u.ctx.valid(mat),"CommonUI virtual pointer asset unavailable")
                w=u.ctx.construct("/Script/UMG.Image",u.p.owner)
                assert(u.ctx.valid(w),"CommonUI virtual pointer image unavailable")
                local brushOk=pcall(function() w:SetBrushFromMaterial(mat) end)
                assert(brushOk,"CommonUI virtual pointer material unavailable")
            end
            local slot=u.p.canvas:AddChildToCanvas(w)
            slot:SetPosition({X=0,Y=0})
            -- WBP_VirtualPointer is authored at a 64 px cursor size.  A
            -- fixed canvas slot keeps the hotspot stable across DPI scales.
            slot:SetSize({X=64,Y=64})
            slot:SetZOrder(400)
            w:SetVisibility(3)
            -- WBP_VirtualPointer exposes the cursor image as Image_Pointer.
            -- Make that child visible explicitly because some cooked builds
            -- leave the CommonUI visual-state widget collapsed until its
            -- input subsystem sends the first state transition.
            pcall(function()
                if u.ctx.valid(w.Image_Pointer) then w.Image_Pointer:SetVisibility(3) end
            end)
            pcall(function() w:SetRenderOpacity(1) end)
            return w
        end)
        if not ok then
            u.ctx.log("CommonUI virtual pointer unavailable: "..tostring(widgetOrError))
            u.virtualPointerFailed=true
            return
        end
        u.virtualPointer=widgetOrError
        u.ctx.log("CommonUI virtual pointer attached")
    end
    if u.virtualPointerFailed or not u.ctx.valid(u.virtualPointer) then return end
    if point then
        local slot=u.virtualPointer.Slot
        if slot then slot:SetPosition({X=point.x,Y=point.y}) end
    end
    show(u.virtualPointer,true)
end
-- A clipped image over a prepacked sprite sheet. No per-frame decoding or file IO.
local function sprite(u,parent,x,y,size)
    local box=widget(u,parent,"CanvasPanel",x,y,size,size,5)
    box:SetClipping(1)
    local image=widget(u,box,"Image",0,0,size,size)
    show(box,false)
    return {box=box,image=image,size=size}
end
local function animate(u,v,id,ms)
    if not id then
        if v.on then show(v.box,false);v.on=false end
        return
    end
    local f=frames[id]
    local ends=f.ends
    local index=0
    ms=math.max(0,ms)%ends[#ends]
    while ms>=ends[index+1] do index=index+1 end
    if v.id~=id then
        v.image:SetBrushFromTexture(texture(u,"e"..id),false)
        v.image.Slot:SetSize({X=v.size*f.cols,Y=v.size*math.ceil(#ends/f.cols)})
        v.id,v.index=id,nil
    end
    if v.index~=index then
        move(v.image,-v.size*(index%f.cols),-v.size*(index//f.cols))
        v.index=index
    end
    if not v.on then show(v.box,true);v.on=true end
end
local function row(u,parent,x,y,wide)
    local total=wide or 602
    local w=widget(u,parent,"CanvasPanel",x,y,total,51,3)
    local name=label(u,w,"",0,6,132,42,19)
    local body=label(u,w,"",136,5,total-136,44,20)
    return {w=w,name=name,body=body,icon=sprite(u,w,136,1,46),wide=total,bodyX=136}
end
local function build(u)
    frames=frames or assert(loadfile(u.path.."frames.lua"))()
    local root=widget(u,u.p.canvas,"CanvasPanel",0,0,1920,1080,200)
    u.root=root
    -- Match the stock dialogue path with a transparent, hit-testable shield.
    -- The artwork stays above it while Slate can draw the game's cursor image
    -- instead of leaving only the native fallback arrow visible.
    local shield=u.ctx.construct("/Script/UMG.Button",u.p.owner)
    local shieldSlot=u.p.canvas:AddChildToCanvas(shield)
    shieldSlot:SetPosition({X=0,Y=0})
    shieldSlot:SetSize({X=1920,Y=1080})
    shieldSlot:SetZOrder(150)
    pcall(function() shield:SetBackgroundColor({R=0,G=0,B=0,A=0}) end)
    shield:SetVisibility(1)
    u.cursorShield=shield
    -- Keep a real EditableText in the same viewport canvas as the chat layer.
    -- The visible editor remains our custom text row, while Slate handles
    -- composition, candidate selection, caret editing and committed Unicode.
    --
    -- This receiver must not be a child of `root`.  `root` is deliberately
    -- HitTestInvisible because it only draws the chat overlay.  A focusable
    -- child below a HitTestInvisible parent is excluded from Slate's hit-test
    -- and keyboard-focus path, even when SetKeyboardFocus is called from Lua.
    -- The old arrangement therefore reported a visible chat box but never
    -- gave Windows a stable EditableText target.
    u.imeInput=u.ctx.construct("/Script/UMG.EditableText",u.p.owner)
    local imeSlot=u.p.canvas:AddChildToCanvas(u.imeInput)
    -- Keep the receiver over the visible editor's caret area. It is fully
    -- transparent and only shown while editing, so the artwork is unchanged.
    imeSlot:SetPosition({X=52,Y=979})
    imeSlot:SetSize({X=396,Y=52})
    imeSlot:SetZOrder(250)
    u.imeInput:SetVisibility(1)
    u.imeInput:SetRenderOpacity(0)
    pcall(function() u.imeInput:SetIsEnabled(true) end)
    pcall(function() u.imeInput:SetIsReadOnly(false) end)
    u.imeInput.ClearKeyboardFocusOnCommit=false
    u.imeInput.AllowContextMenu=true
    u.imeInput:SetText(FText(""))
    u.tags,u.lines,u.feed,u.icons,u.slices,u.radial={},{},{},{},{},{}
    for i=1,4 do u.tags[i]=sprite(u,root,0,0,158) end
    for i=1,3 do u.feed[i]=row(u,root,32,540+(i-1)*54,800) end
    local box=widget(u,root,"CanvasPanel",24,602,640,454,8)
    u.box=box
    local ok,tex=pcall(match.detailBackground,u.ctx.valid)
    local function frame(parent,width,height)
        if ok and u.ctx.valid(tex) then
            widget(u,parent,"Image",0,0,width,height,0):SetBrushFromTexture(tex,false)
        else
            panel(u,parent,0,0,width,height)
        end
    end
    frame(box,640,454)
    widget(u,box,"Image",24,12,46,46,3):SetBrushFromTexture(texture(u,"wine"),false)
    panel(u,box,570,34,32,3,white).Slot:SetZOrder(4)
    u.scrollLabel=label(u,box,"",80,19,450,40,16,peach)
    for i=1,5 do u.lines[i]=row(u,box,20,70+(i-1)*53) end
    panel(u,box,18,363,416,65,{R=.004,G=.002,B=.006,A=.85}):SetVisibility(3)
    u.editor=label(u,box,"",28,377,396,52,20)
    widget(u,box,"Image",447,371,46,46,4):SetBrushFromTexture(texture(u,"smile"),false)
    local button=widget(u,box,"Image",505,363,116,64,3)
    local loaded,base=pcall(original.walkerAsset,"/Game/Bacchus/Art/UI/Common/Texture/Base_Button_Normal_",u.ctx.valid)
    if loaded and u.ctx.valid(base) then button:SetBrushFromTexture(base,false) else show(button,false) end
    label(u,box,"Send",505,377,116,50,21,white,true)
    local pick=widget(u,box,"CanvasPanel",652,88,370,366,8)
    u.pick=pick
    frame(pick,370,366)
    for i=1,6 do
        local x,y=((i-1)%3)*116+11,((i-1)//3)*144+12
        u.icons[i]={v=sprite(u,pick,x+10,y,96),label=label(u,pick,"",x,y+99,116,37,17,white,true)}
    end
    u.pageno=label(u,pick,"",0,307,370,55,21,rose,true)
    local wheel=widget(u,root,"CanvasPanel",624,204,672,672,10)
    u.wheel=wheel
    for i=1,6 do
        local a=(i-1)*math.pi/3
        local slice=widget(u,wheel,"Image",0,0,672,672)
        slice:SetRenderTransformPivot({X=.5,Y=.5})
        slice:SetRenderTransformAngle((i-1)*60)
        u.slices[i]=slice
        u.radial[i]=sprite(u,wheel,268+231*math.sin(a),268-231*math.cos(a),136)
    end
    u.title=label(u,wheel,"",252,293,168,50,25,white,true)
    for i,x in ipairs({202,404}) do label(u,wheel,i==1 and "<" or ">",x,300,66,72,33,rose,true) end
    u.hint=label(u,wheel,"",243,345,186,39,16,white,true)
    u.number=label(u,wheel,"",276,389,120,42,16,white,true)
    u.alert=label(u,root,"",368,457,1184,60,22,peach,true)
    u.editor:SetText(FText("Say something…"))
    show(box,false);show(pick,false);show(wheel,false)
end
local function split(s,width)
    local lines,part,n={},"",0
    for _,cp in utf8.codes(s) do
        local size=cp<128 and 1 or 2
        if n+size>width then lines[#lines+1]=part;part,n="",0 end
        part,n=part..utf8.char(cp),n+size
    end
    lines[#lines+1]=part
    return lines
end
local function drawRow(u,v,e,now)
    local name=e and e.name or ""
    local bodyX=136
    if name~="" then
        local pixels=0
        for _,cp in utf8.codes(name) do
            if cp==32 then pixels=pixels+9
            elseif cp<128 then pixels=pixels+11
            else pixels=pixels+19 end
        end
        -- One visible space follows the player ID.  Keep a small safety
        -- margin while allowing short IDs to pull the message left.
        -- The font outline adds a few pixels beyond the nominal glyph width.
        -- Keep a stable one-space gap even for a one-character Chinese ID.
        local maxName=math.max(80,v.wide-176)
        if pixels>maxName then
            local out,n="",0
            for _,cp in utf8.codes(name) do
                local add=cp<128 and 11 or 19
                if n+add>maxName-22 then break end
                out=out..utf8.char(cp);n=n+add
            end
            name=out.."..."
            pixels=n+22
        end
        bodyX=math.max(42,math.min(v.wide-40,pixels+18))
    end
    if v.bodyX~=bodyX then
        v.bodyX=bodyX
        v.name.Slot:SetSize({X=math.max(1,bodyX-10),Y=42})
        v.body.Slot:SetPosition({X=bodyX,Y=5})
        v.body.Slot:SetSize({X=math.max(1,v.wide-bodyX),Y=44})
    end
    if e then
        local tint=meter.nameColor(u.seatCount,e.seat,e.seat==u.room.seat)
        if v.tint~=tint then
            v.name:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=tint})
            v.tint=tint
        end
    end
    if v.entry~=e then
        v.entry=e
        text(v.name,name)
        text(v.body,e and not e.icon and e.text or "")
    end
    animate(u,v.icon,e and e.icon,e and (now-e.time)*1000)
end
local function history(u,s,now,scroll)
    -- The tavern roster can change while the same messages remain visible.
    if u.room.view then
        u.seatCount=#u.room.view.players
    else
        local count=0
        for _ in pairs(u.room.portraits) do count=count+1 end
        u.seatCount=count
    end
    if u.serial~=s.serial then
        u.serial=s.serial
        local lines={}
        for _,e in ipairs(s.history) do
            if e.icon then lines[#lines+1]=e
            else
                for i,line in ipairs(split(e.text,30)) do
                    lines[#lines+1]={name=i==1 and e.name or "",text=line,time=e.time,seat=e.seat,index=e.index}
                end
            end
        end
        u.rows=lines;u.offset=0
    end
    if u.edit then
        u.read=s.serial;s.read=u.read
        u.offset=math.max(0,math.min(#u.rows-5,u.offset+scroll))
        local start=math.max(1,#u.rows-u.offset-4)
        for i,v in ipairs(u.lines) do drawRow(u,v,u.rows[start+i-1],now) end
        if u.shownOffset~=u.offset then
            text(u.scrollLabel,u.offset>0 and ("↑  "..u.offset.." lines  ·  Scroll down for the latest") or "")
            u.shownOffset=u.offset
        end
    end
    local visible={}
    if not u.edit then
        for i=#u.rows,1,-1 do
            local e=u.rows[i]
            if e.index<=u.read or now-e.time>6 then break end
            if e.seat~=u.room.seat then table.insert(visible,1,e) end
            if #visible==3 then break end
        end
    end
    for i,v in ipairs(u.feed) do drawRow(u,v,visible[i],now) end
end
local function submit(u,kind,value,now)
    local ok,why=chat.send(u.room,kind,value)
    if not ok then
        u.untilTime=now+2.3
        text(u.alert,why)
    else
        u.untilTime=nil
    end
    return ok
end
-- Apply committed native text.  The first v1.3.1 build used this path and it
-- remains stable when Slate focus is delayed or an IME changes composition.
-- Native chatInput returns UTF-8 WM_CHAR and GCS_RESULTSTR text.  The player
-- still chooses the keyboard layout and IME in Windows, while Lua owns the
-- visible draft and the 60-character limit.
local function typeText(u,chars,now)
    for _,c in utf8.codes(chars or "") do
        if c==8 then
            u.draft=u.draft:sub(1,(utf8.offset(u.draft,-1) or 1)-1)
        elseif c==13 then
            if u.draft:find("%S") and submit(u,"T",u.draft,now) then u.draft="" end
        elseif c>=32 and utf8.len(u.draft)<60 then
            u.draft=u.draft..utf8.char(c)
        end
    end
    if u.previousDraft~=u.draft then
        local start,width=#u.draft+1,0
        while start>1 do
            local pos=utf8.offset(u.draft,-1,start)
            width=width+(utf8.codepoint(u.draft,pos)<128 and 1 or 2)
            if width>23 then break end
            start=pos
        end
        u.tail=(start>1 and "…" or "")..u.draft:sub(start)
        u.previousDraft=u.draft
    end
    local display=(u.tail=="" and "Say something…" or u.tail)..(now%1<.6 and "│" or "")
    if u.lastText~=display then text(u.editor,display);u.lastText=display end
end

local function editor(u,click,chars,now)
    if hit(click,582,602,82,72) then
        u.net.chatInput(false);u.edit=false;return
    elseif hit(click,529,965,116,64) then chars=(chars or "").."\r"
    elseif hit(click,460,956,69,88) then u.picker=not u.picker
    elseif u.picker and hit(click,676,690,370,366) then
        if click.y>=986 then
            if math.abs(click.x-861)>38 then u.tab=1-u.tab end
        else
            local x=math.floor((click.x-687)/116)
            local y=math.floor((click.y-702)/144)
            if x>=0 and x<3 and y>=0 and y<2 then
                u.picker=not submit(u,"S",6*u.tab+1+x+3*y,now)
            end
        end
    elseif click then u.picker=false end
    typeText(u,chars,now)
    -- Keep a real EditableText in the focus path for Windows IME activation
    -- and candidate placement.  It is a receiver only.  Lua's native queue
    -- above remains the source of committed text, so GetText() is never used
    -- to overwrite a draft when Slate reports an empty value.
    if u.imeInput and u.ctx.valid(u.imeInput) and u.imeValue~=u.draft then
        u.imeInput:SetText(FText(u.draft))
        u.imeValue=u.draft
    end
    show(u.pick,u.picker)
    if u.picker then
        for i,v in ipairs(u.icons) do
            local id=u.tab*6+i
            animate(u,v.v,id,now*1000)
            if u.prevTab~=u.tab then text(v.label,chat.names[id]) end
        end
        if u.prevTab~=u.tab then text(u.pageno,"<        "..(u.tab+1).." / 2        >");u.prevTab=u.tab end
    end
end
local function sector(point)
    if not point then return end
    local x,y=point.x-960,point.y-540
    if x*x+y*y<135*135 then return end
    return math.floor(math.atan(x,-y)*3/math.pi+.5)%6+1
end
local function radial(u,point,click,release,now,page)
    local aim=click or point
    local overArrow=hit(aim,826,498,70,89) or hit(aim,1028,498,70,89)
    local j=not overArrow and sector(aim) or nil
    local flip=click and overArrow
    if flip then u.page=1-u.page;j=nil end
    if page and page~=0 then u.page=(u.page+page)%2;j=nil end
    if release or (click and j) then
        if j then submit(u,"R",u.page*6+j,now) end
        u.net.chatInput(false);u.open=false;return
    end
    for i,v in ipairs(u.radial) do
        if u.highlight~=j then u.slices[i]:SetBrushFromTexture(texture(u,i==j and "selected" or "slice"),false) end
        animate(u,v,u.page*6+i,now*1000)
    end
    if u.highlight~=j or u.prevPage~=u.page then
        text(u.title,j and chat.names[u.page*6+j] or "Emotes")
        text(u.hint,j and "Release E to send" or "A / D: page  ·  Esc: cancel")
        text(u.number,(u.page+1).." / 2")
        u.highlight,u.prevPage=j,u.page
    end
end
local function anchor(u,id,screen,bar)
    if id==u.room.seat then return 1720,825 end
    if bar then
        local w=bar.planes[id]
        if not w or w.chatHidden or not bar.valid(w.actor) then return end
        if not u.project or os.clock()>u.refresh then
            u.project=original.projector({camera=bar.camera,controller=u.p.controller,valid=bar.valid})
            u.refresh=os.clock()+.5
        end
        local p=w.pos
        local v=u.project({X=p.X,Y=p.Y,Z=p.Z+34+w.height*.63+10})
        if v then return v.x,v.y-58 end
    elseif screen and screen.seats and not screen.meterCloseup then
        for i,player in ipairs(u.room.view.players) do
            if player.id==id and not player.departed then
                local column=screen.seats[i]
                local h=column and screen.headPoints and screen.headPoints[column.position]
                if h then return h.x,h.y-55 end
                if column and column.flatX then return column.flatX,column.flatY-6 end
            end
        end
    end
end
local function reactions(u,s,screen,bar,now)
    for id,v in ipairs(u.tags) do
        local e=s.reactions[id]
        local icon,elapsed
        if e then
            local f=frames[e.icon]
            elapsed=(now-e.time)*1000
            if elapsed>=f.ends[#f.ends]*f.cycles then s.reactions[id]=nil
            else
                local x,y=anchor(u,id,screen,bar)
                if x and x>=0 and x<=1920 and y>=0 and y<=1080 then
                    -- Keep the reaction centred on the speaker even over the top subtitle.
                    local left,top=math.max(0,math.min(1762,x-79)),math.max(0,y-158)
                    local dx,dy=math.max(0,math.abs(left+79-960)-79),math.max(0,math.abs(top+79-540)-79)
                    if not u.open or dx*dx+dy*dy>336*336 then
                        move(v.box,left,top)
                        icon=e.icon
                    end
                end
            end
        end
        animate(u,v,icon,elapsed)
    end
end
local function worldInputLock(u,locked)
    local c=u.p.controller
    if not c then return end
    if locked then
        -- The stock dialogue and match layers may reset these flags after a
        -- focus handoff. Reassert both locks for every frame while the modal
        -- editor or wheel is open, so movement and camera look never leak.
        if c.IsMoveInputIgnored and not c:IsMoveInputIgnored() then c:SetIgnoreMoveInput(true)
        elseif not c.IsMoveInputIgnored then c:SetIgnoreMoveInput(true) end
        if c.IsLookInputIgnored and not c:IsLookInputIgnored() then c:SetIgnoreLookInput(true)
        elseif not c.IsLookInputIgnored then c:SetIgnoreLookInput(true) end
        u.inputLocked=true
    elseif u.inputLocked then
        u.inputLocked=false
        if c.ResetIgnoreMoveInput then c:ResetIgnoreMoveInput()
        else c:SetIgnoreMoveInput(false) end
        if c.ResetIgnoreLookInput then c:ResetIgnoreLookInput()
        else c:SetIgnoreLookInput(false) end
    end
end
local function cursor(u,bar,want,keepLock)
    -- Chat must own both keyboard and pointer input in the tavern and in the
    -- native match viewport.  The latter has no `bar` object, so do not use
    -- its presence as a gate for the movement and camera lock.
    if want or not keepLock then worldInputLock(u,want) end
    local p=u.p
    if want then
        -- Other scene layers can restore GameOnly input after this tick, for
        -- example when the native match scene finishes a transition. Reapply
        -- the focus path only when the cursor flag shows that happened.
        -- Calling SetKeyboardFocus every frame interrupts IME composition.
        -- Do not use HasKeyboardFocus() as a per-frame trigger.  In UE4SS
        -- builds that property can report false while Slate is applying the
        -- focus change, even though the next native message will reach the
        -- EditableText. Re-entering UIOnlyEx on every tick resets the Windows
        -- input context and causes the active keyboard layout to appear to
        -- toggle between languages. Establish focus once when chat opens,
        -- then leave the IME composition untouched until the user closes it.
        local needFocus=not u.cursor
        if not u.cursor then
            u.oldClickEvents=p.controller.bEnableClickEvents
            u.oldMouseOverEvents=p.controller.bEnableMouseOverEvents
        end
        u.cursor=true
        p.controller.bShowMouseCursor=true
        p.controller.bEnableClickEvents=true
        p.controller.bEnableMouseOverEvents=true
        if u.cursorShield then show(u.cursorShield,true) end
        if u.imeInput and u.ctx.valid(u.imeInput) then
            -- Visible is required for Slate to accept keyboard focus.  The
            -- widget remains transparent, and is collapsed again on close.
            u.imeInput:SetVisibility(0)
        end
        if needFocus then
            -- Chat is modal. UI-only routing prevents the original game from
            -- consuming Backspace, Enter, layout-switch keys or committed
            -- WM_CHAR text before Slate's EditableText sees them. Movement
            -- and look are locked separately every frame below.
            -- Match the stock dialogue option path. The final `true` keeps
            -- the viewport cursor owned by Slate while the modal editor is
            -- open. Re-enter this path only once per chat opening so Windows
            -- does not rebuild the IME context every frame.
            p.library:SetInputMode_UIOnlyEx(p.controller,u.cursorShield or u.imeInput or p.surface,0,true)
            p.controller.bShowMouseCursor=true
            p.controller.bEnableClickEvents=true
            p.controller.bEnableMouseOverEvents=true
            if u.imeInput and u.imeInput.SetUserFocus then
                u.imeInput:SetUserFocus(p.controller)
                u.imeInput:SetKeyboardFocus()
            end
        end
        if needFocus and u.imeInput and u.ctx.valid(u.imeInput) and u.ctx.log then
            u.ctx.log("Chat Slate focus requested mode=ui-only")
        end
    elseif not want and u.cursor then
        u.cursor=false
        if u.imeInput and u.ctx.valid(u.imeInput) then
            u.imeInput:SetVisibility(1)
        end
        if u.cursorShield then show(u.cursorShield,false) end
        if not bar or not bar.activity and not bar.menu and not bar.talk then
            p.controller.bShowMouseCursor=false
            p.library:SetInputMode_GameOnly(p.controller,true)
        end
        if u.oldClickEvents~=nil then p.controller.bEnableClickEvents=u.oldClickEvents end
        if u.oldMouseOverEvents~=nil then p.controller.bEnableMouseOverEvents=u.oldMouseOverEvents end
        u.oldClickEvents,u.oldMouseOverEvents=nil,nil
    end
end
local function update(u,r,screen,bar,active)
    if not active then
        u.net.chatInput(false)
        if u.root then show(u.root,false) end
        u.picker,u.draft,u.edit,u.open=false,"",false,false
        cursor(u,bar,false)
        gamePointer(u,nil,false)
        return
    end
    local now=os.clock()
    local click=screen and screen.filteredClick
    local entry=not u.edit and not u.open and hit(click,24,990,210,66)
    local mode,chars,scroll,page,x,y,w,h=u.net.chatInput(true,bar~=nil,u.picker,entry)
    if entry then screen.filteredClick=nil end
    local s=chat.state(r)
    if not u.root then
        if mode=="idle" and s.serial==0 and not next(s.reactions) then return end
        build(u)
    end
    show(u.root,true)
    local point=screen and screen.pointer or original.pointer(u.p.controller,u.ctx.valid)
    local tap=match.clickPoint(x,y,w,h)
    u.edit,u.open=mode=="edit" or mode=="submit",mode=="wheel" or mode=="send"
    -- Lock movement and camera as soon as E is held, before the radial wheel
    -- appears.  This also applies to the native match viewport where `bar` is
    -- nil.
    worldInputLock(u,mode=="hold" or u.open or u.edit)
    if u.edit then editor(u,tap or click,chars,now) else u.draft,u.picker="",false end
    if u.open then radial(u,point,tap or click,mode=="send",now,page) end
    if screen and (u.open or mode=="send" or (u.edit and
        (hit(point,24,602,640,454) or (u.picker and hit(point,676,690,370,366))))) then
        screen.pointer=nil
        if u.open or mode=="send" then screen.filteredClick=nil end
    end
    cursor(u,bar,u.open or u.edit,mode=="hold")
    -- Use the viewport position directly instead of screen.pointer, which is
    -- intentionally cleared after modal clicks are consumed.  The overlay is
    -- visual only and therefore never changes hit testing or click routing.
    gamePointer(u,original.pointer(u.p.controller,u.ctx.valid) or point,u.open or u.edit)
    show(u.box,u.edit);show(u.wheel,u.open)
    history(u,s,now,scroll)
    reactions(u,s,screen,bar,now)
    show(u.alert,u.untilTime and now<u.untilTime)
end
function M.tick(ctx,p,net,r,screen,bar,active)
    if not net or not net.chatInput then return end
    local u=p.chatUI
    if not u then
        u={room=r,ctx=ctx,p=p,net=net,cache={},path=os.getenv("PHANTOM_NATIVE_NET_DLL"):gsub("[^\\/]+$","chat_art/"),
            draft="",read=chat.state(r).read or 0,page=0,tab=0,highlight=false}
        p.chatUI=u
    end
    if u.failed then return end
    local ok,err=pcall(update,u,r,screen,bar,active)
    if not ok then
        u.failed=true;net.chatInput(false)
        if ctx.valid(u.root) then show(u.root,false) end
        pcall(cursor,u,bar,false)
        ctx.log("Chat UI unavailable: "..tostring(err))
    end
end
return M
