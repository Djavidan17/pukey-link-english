local scene = require("original_scene")
local match = require("match_ui")
local rooms = require("rooms")
local portraits = require("portraits")
local fit = require("text_fit")
local english = require("english")
local ui={}
local black={R=0.011,G=0.004,B=0.009,A=0.90}
local ivory={R=1,G=0.945,B=0.87,A=1}
local gold={R=1,G=0.715,B=0.39,A=1}

local modeLabels={duel="Femme Mode",party="Normal Mode",fast="Fast Mode",drunk="Drunkard · Normal",drunkfast="Drunkard · Fast"}
local function kit(ctx,p,template,style)
    local k={p=p,ctx=ctx}
    function k:place(w,x,y,width,height,z)
        local slot=p.canvas:AddChildToCanvas(w)
        slot:SetPosition({X=x,Y=y})
        slot:SetSize({X=width,Y=height})
        slot:SetZOrder(z or 1)
        return slot
    end
    function k:widget(class,x,y,width,height,z)
        local w=ctx.construct("/Script/UMG."..class,p.owner)
        self:place(w,x,y,width,height,z)
        return w
    end
    function k:panel(x,y,w,h,color,z)
        local panel=self:widget("Border",x,y,w,h,z)
        panel:SetBrushColor(color)
        return panel
    end
    function k:art(x,y,w,h,z)
        self:panel(x,y,w,h,black,z)
        local tex=match.detailBackground(ctx.valid)
        if tex then
            local art=self:widget("Image",x,y,w,h,z+1)
            art:SetBrushFromTexture(tex,false)
            art:SetVisibility(3)
        end
    end
    function k:font(target,size)
        target:SetFont(template.NavText.Font)
        local f=target.Font
        f.Size=size
        f.OutlineSettings.OutlineSize=2
        f.OutlineSettings.OutlineColor=black
        target:SetFont(f)
    end
    function k:label(text,x,y,w,h,size,color,z,align)
        local label=self:widget("TextBlock",x,y,w,h,z or 4)
        self:font(label,size)
        fit.set(fit.track(label,w,h,size),text)
        label:SetJustification(align or 1)
        label:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=color or ivory})
        label:SetVisibility(3)
        return label
    end
    function k:button(text,x,y,w,h,z,size)
        local btn=ctx.makeButton(p.owner,template,text,style,true)
        self:font(btn.label,size or 23)
        -- The paper edges take some of the width, and a button only has one line.
        fit.set(fit.track(btn.label,w-28,0),text or "")
        self:place(btn.widget,x,y,w,h,z or 5)
        return btn
    end
    return k
end
local function show(b,on)
    b.widget:SetVisibility(on and 0 or 1)
    if not on then b.fired,b.held=false,false end
end
local function setText(w,s)
    if fit.tracked(w) then fit.set(w,s); return end
    if w:GetText():ToString()~=s then w:SetText(FText(s)) end
end
function ui.close(ctx,p)
    if not p then return end
    if p.nameInput and ctx.nameInput then ctx.nameInput(p,true) end
    if p.draft then require("character_library").discard(ctx.root,p.draft);p.draft=nil end
    if ctx.valid(p.surface) then p.surface:RemoveFromParent() end
    scene.releaseInput(p,ctx.valid)
end
-- The lobby and creation screen share the stock difficulty frame and choice buttons.
local ink={R=.022,G=.014,B=.024,A=1}
local mint={R=.025,G=.92,B=.49,A=1}
local function plain(label)
    local f=label.Font
    f.OutlineSettings.OutlineSize=0
    label:SetFont(f)
    return label
end
local function tint(label,color)
    label:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=color})
end
local function paperButton(button)
    plain(button.label)
    tint(button.label,ink)
    return button
end
local function hoverButton(button)
    local active=button.button:IsHovered() or button.button:IsPressed()
    if button.lit~=active then button.lit=active; tint(button.label,active and ivory or ink) end
end
local function art(ctx,k,path,x,y,w,h,z)
    local texture=scene.walkerAsset("/Game/Bacchus/Art/"..path,ctx.valid)
    local widget=k:widget("Image",x,y,w,h,z)
    widget:SetBrushFromTexture(texture,false)
    widget:SetVisibility(3)
    return widget
end
local function frame(ctx,k,title)
    k:panel(0,0,1920,1080,{R=.004,G=.0015,B=.005,A=1},0)
    art(ctx,k,"UI/MainGame/RunSkill/T_MainGame_RunSkillFrame",0,0,1920,1080,1)
    if title then
        -- The visible plaque sits in the upper part of the original texture.
        -- Align its center with the top rail of the 1920 x 1080 wooden frame.
        -- Clip the texture's long drop shadow to the rail, above the buttons.
        local rail=k:widget("CanvasPanel",464,1,992,130,2)
        rail:SetVisibility(3)
        rail:SetClipping(1)
        local plaque=ctx.construct("/Script/UMG.Image",k.p.owner)
        local slot=rail:AddChildToCanvas(plaque)
        slot:SetPosition({X=0,Y=0})
        slot:SetSize({X=992,Y=232})
        plaque:SetBrushFromTexture(scene.walkerAsset("/Game/Bacchus/Art/UI/Common/Texture/FRAME_HEADING_SERIF",ctx.valid),false)
        plaque:SetVisibility(3)
        local heading=k:label(title,604,36,712,76,39,mint,4)
        local ok,font=pcall(scene.walkerAsset,"/Game/Bacchus/Gameplay/Font/Composite/Font_Heading",ctx.valid)
        if ok and ctx.valid(font) then local f=heading.Font; f.FontObject=font; heading:SetFont(f) end
    end
end

local library=require("character_library")
function ui.importer(ctx,menu)
    local p=scene.mount(menu.controller,ctx.construct,ctx.valid,145,true)
    local choice=scene.choiceTemplate(p.controller,ctx.valid)
    local k=kit(ctx,p,choice,choice["Button Style"])
    frame(ctx,k,"Import Character")
    k:label("Supports PNG, JPG and BMP images, and H.264 MP4 animations up to 6 seconds. Add several per state to play one at random.",135,136,1650,54,21,ivory)
    p.cells,p.cache,p.slots,p.actions,p.draft={},{},{},{},{}
    local function button(label,x,y,w)
        local b=paperButton(k:button(label,x,y,w,56,6,20))
        p.actions[#p.actions+1]=b
        return b
    end
    for i=1,8 do
        local x,y=154+408*((i-1)%4),203+340*((i-1)//4)
        k:panel(x,y,388,322,{R=.165,G=.108,B=.139,A=.95},2)
        k:panel(x+2,y+2,384,318,{R=.013,G=.006,B=.018,A=1},3)
        if i==8 then
            k:label("Character Name",x+18,y+17,352,50,24,mint)
            art(ctx,k,"UI/GameOver/daialgue_0316",x+16,y+82,356,68,4)
            local box=k:panel(x+18,y+82,352,66,{R=0,G=0,B=0,A=0},5)
            box:SetPadding({Left=16,Top=0,Right=12,Bottom=0})
            p.input=ctx.construct("/Script/UMG.EditableText",p.owner)
            local font=menu.template.NavText.Font
            font.Size=21
            p.input:SetFont(font)
            p.input.ClearKeyboardFocusOnCommit=false
            p.input.AllowContextMenu=true
            p.input:SetHintText(FText("Name, up to 16 characters"))
            box:SetContent(p.input)
            p.input.Slot:SetVerticalAlignment(2)
            p.progress=k:label("",x+10,y+182,368,50,21,gold)
            p.submit=button("Save Character",x+35,y+247,318)
        else
            local key=library.slots[i]
            p.slots[key]={}
            local c={x=x,y=y,key=key,items=p.slots[key],index=1}
            p.cells[i]=c
            k:label(library.names[i],x+8,y+10,372,48,24,mint)
            c.image=k:widget("Image",x+130,y+59,128,140,4)
            c.image:SetVisibility(1)
            c.empty=k:label("Nothing added yet",x+12,y+119,364,53,20,{R=.6,G=.53,B=.56,A=1})
            c.count=k:label("",x+9,y+202,370,41,17,gold)
            c.add=button("Add",x+18,y+247,108)
            c.next=button("Next",x+136,y+247,116)
            c.remove=button("Remove",x+262,y+247,108)
        end
    end
    p.hint=k:label("",155,908,1328,59,20,ivory,5,0)
    p.back=button("Back",1515,897,245)
    p.focusTarget=p.input
    scene.takeInput(p)
    return p
end

local function fitPreview(image,face,x,y,width,height)
    local b=face.bounds or {w=1,h=1,x=.5,top=0}
    local aspect=face.aspect or .57
    local h=math.min(height/b.h,width/(aspect*b.w))
    local w=h*aspect
    image.Slot:SetSize({X=w,Y=h})
    image.Slot:SetPosition({X=x-w*b.x,Y=y-h*(b.top+b.h*.5)})
    image:SetBrushFromTexture(face.texture,false)
end
local function updateCell(ctx,p,c)
    local item=c.items[c.index]
    if c.current==item and c.size==#c.items then return end
    c.current,c.size=item,#c.items
    c.next.button:SetIsEnabled(c.size>1)
    c.remove.button:SetIsEnabled(item~=nil)
    local face=item and portraits.preview(p.cache,ctx.root,item,p.controller,ctx.valid)
    c.empty:SetVisibility(face and 1 or 3)
    c.image:SetVisibility(face and 3 or 1)
    if face then
        fitPreview(c.image,face,c.x+194,c.y+128,324,137)
    end
    setText(c.empty,item and "Preview unavailable" or "Nothing added yet")
    setText(c.count,item and ("%d / %d    %s%s"):format(c.index,c.size,item.ms==0 and "Image" or
        ("Animation %.2f s"):format(item.ms/1000),item.chroma and " · Chroma key" or "") or "")
end
function ui.tickImporter(ctx,p,net)
    if p.pending then
        local items,err=net.characterPoll()
        if not items then return end
        local c=p.pending
        p.pending,p.notice=nil,err
        local seen={}
        for _,item in ipairs(c.items) do seen[item.hash]=true end
        for _,item in ipairs(items) do if item.fresh then p.draft[item.hash]=item end end
        for _,item in ipairs(items) do
            if #c.items>=32 then p.notice="Up to 32 media files per state" break end
            if not seen[item.hash] then
                c.items[#c.items+1]=item
                seen[item.hash]=true
                c.index=#c.items
            else p.notice=p.notice or "Skipped duplicate media" end
        end
        scene.takeInput(p)
    end
    for _,button in ipairs(p.actions) do hoverButton(button) end
    if ctx.escape or ctx.click(p.back) then return true end
    local submit=ctx.click(p.submit)
    if ctx.nameInput then ctx.nameInput(p,false,submit) end
    local filled=0
    for _,c in ipairs(p.cells) do
        if ctx.click(c.add) then
            if net and net.characterPick and net.characterPick() then
                p.pending=c
                setText(p.hint,"Choosing media…")
                return
            end
            p.notice="Couldn't open the file picker"
        elseif ctx.click(c.next) and #c.items>1 then c.index=c.index%#c.items+1
        elseif ctx.click(c.remove) and #c.items>0 then
            table.remove(c.items,c.index)
            c.index=math.max(1,math.min(#c.items,c.index))
            p.notice=nil
        end
        if #c.items>0 then filled=filled+1 end
        updateCell(ctx,p,c)
    end
    local text=p.input:GetText():ToString()
    if text~=p.lastText then p.notice=nil;p.lastText=text end
    local name=library.name(text)
    setText(p.progress,("%d / 7 states filled"):format(filled))
    local ready=filled==7 and name~=nil
    p.submit.button:SetIsEnabled(ready)
    if submit and ready then
        local role,err=library.submit(ctx.root,net,text,p.slots)
        if role then
            ctx.log("Local character submitted")
            p.notice="Saved. Switch to \""..role.name.."\" under Choose Character in a Casual Hall tavern."
        else p.notice=err end
    end
    setText(p.hint,p.notice or (filled==7 and not name and "Enter a character name of 1–16 characters" or
        "Steam rooms in the Casual Hall send your character's images and clips to the table, so others don't need to import them."))
end

function ui.lobby(ctx,menu)
    local p=scene.mount(menu.controller,ctx.construct,ctx.valid,110,true)
    local choice=scene.choiceTemplate(p.controller,ctx.valid)
    local k=kit(ctx,p,choice,choice["Button Style"])
    frame(ctx,k,"Multiplayer Tavern")
    p.server=paperButton(k:button("Refereed Hall",175,167,288,73))
    p.casual=paperButton(k:button("Casual Hall",485,167,288,73))
    p.serverMark=k:panel(191,242,256,4,mint,4)
    p.casualMark=k:panel(501,242,256,4,mint,4)
    p.create=paperButton(k:button("Create Room",795,167,288,73))
    p.join=paperButton(k:button("Join Room",1105,167,288,73))
    p.exit=paperButton(k:button("Leave Lobby",1415,167,328,73))
    local function line(y)
        return art(ctx,k,"UI/GameOver/line_0316",177,y,1566,6,3)
    end
    line(254)
    line(819)
    p.columns={}
    local positions={245,701,958,1164,1320,1600}
    local widths={438,239,188,138,265,115}
    for i,v in ipairs({"Room Name","Mode","Ping","Players","Connection"}) do
        p.columns[i]=k:label(v,positions[i],271,widths[i],44,20,ivory,4,0)
    end
    p.rows={}
    for i=1,8 do
        local y=315+(i-1)*62
        local btn=ctx.makeButton(p.owner,choice,"",nil,true)
        k:place(btn.widget,183,y,1554,60,7)
        local row={btn=btn,labels={},
            bg=art(ctx,k,"UI/Setting/Texture/zabuton_Normal",178,y,1564,60,2),
            focus=art(ctx,k,"UI/Setting/Texture/zabuton_Hover",178,y,1564,60,3),
            arrow=art(ctx,k,"UI/GameOver/Triangle_arrow",203,y+16,18,26,4)}
        for j,x in ipairs(positions) do
            row.labels[j]=k:label("",x,y+9,widths[j],46,j==3 and 20 or 22,ivory,5,0)
            row.labels[j]:SetClipping(1)
        end
        p.rows[i]=row
    end
    -- The original glass and bottles are padded square textures. Align their visible bases.
    p.still={}
    local function prop(path,cx,base,size,bottom)
        local item=art(ctx,k,"Prop/"..path,cx-size/2,base-size*bottom,size,size,4)
        p.still[#p.still+1]=item
    end
    prop("Drink/Texture/T_BOTTLE_I_00_Hellmouth_010",869,542,241,1484/1500)
    prop("Drink/Texture/T_BOTTLE_I_01_Astarquila_120",960,542,281,1484/1500)
    prop("Drink/Texture/T_BOTTLE_I_01_Lucifabsinthe_050",1054,542,253,1484/1500)
    prop("Glass/Texture/T_GLASS_A_TYPEA_LOOP/T_GLASS_A_TYPEA_LOOP_0001",903,558,145,1028/1200)
    prop("Glass/Texture/T_GLASS_A_TYPEA_LOOP/T_GLASS_A_TYPEA_LOOP_0001",1018,558,145,1028/1200)
    p.empty=k:label("",255,595,1410,72,31,ivory,4)
    p.hint=k:label("",255,674,1410,64,22,{R=.70,G=.62,B=.65,A=1},4)
    p.status=k:label("",191,858,648,60,20,ivory,4,0)
    p.prev=paperButton(k:button("Prev",854,847,125,60,5,21))
    p.page=k:label("",980,856,127,51,20)
    p.next=paperButton(k:button("Next",1108,847,125,60,5,21))
    p.reload=paperButton(k:button("Refresh",1265,844,228,66))
    p.quick=paperButton(k:button("Quick Match",1515,844,228,66))
    p.actions={p.server,p.casual,p.create,p.join,p.exit,p.prev,p.next,p.reload,p.quick}
    scene.takeInput(p)
    return p
end
local function nameField(ctx,k,menu,x,y,width,hint)
    local p=k.p
    local box=k:panel(x,y,width,78,{R=0,G=0,B=0,A=0},4)
    box:SetPadding({Left=18,Top=0,Right=16,Bottom=0})
    p.input=ctx.construct("/Script/UMG.EditableText",p.owner)
    local f=menu.template.NavText.Font
    f.Size=25
    p.input:SetFont(f)
    p.input.ClearKeyboardFocusOnCommit=false
    p.input.AllowContextMenu=true
    p.input.SelectAllTextWhenFocused=false
    pcall(function() p.input:SetColorAndOpacity({ColorUseRule=0,SpecifiedColor=ivory}) end)
    p.input:SetHintText(FText(hint))
    box:SetContent(p.input)
    p.input.Slot:SetVerticalAlignment(2)
end

local function focusName(ctx,p,menu)
    p.focusTarget=p.input
    scene.takeInput(p)
    p.input:SetUserFocus(menu.controller)
    p.input:SetKeyboardFocus()
    if ctx.nameInput then ctx.nameInput(p) end
    return p
end

function ui.nickname(ctx,menu)
    local p=scene.mount(menu.controller,ctx.construct,ctx.valid,145,true)
    local choice=scene.choiceTemplate(p.controller,ctx.valid)
    local k=kit(ctx,p,choice,choice["Button Style"])
    k:panel(0,0,1920,1080,{R=.006,G=.002,B=.009,A=.70},0)
    k:art(481,291,958,498,1)
    k:label("Set Nickname",570,350,780,64,36,mint,4)
    art(ctx,k,"UI/GameOver/daialgue_0316",583,448,754,96,3)
    nameField(ctx,k,menu,587,455,741,"Nickname, up to 16 characters")
    p.nameLimit=16
    p.input:SetText(FText(rooms.readNickname(ctx.root)))
    p.hint=k:label("Save it empty to use your Steam name",560,554,800,55,22,ivory,4)
    p.accept=paperButton(k:button("Save",648,635,290,76))
    p.back=paperButton(k:button("Cancel",982,635,290,76))
    return focusName(ctx,p,menu)
end

function ui.tickNickname(ctx,p)
    hoverButton(p.accept)
    hoverButton(p.back)
    if ctx.escape or ctx.click(p.back) then return true end
    local save=ctx.click(p.accept)
    if ctx.nameInput then ctx.nameInput(p,false,save) end
    if save then
        local value,reason=rooms.saveNickname(ctx.root,p.input:GetText():ToString())
        if value then return true end
        setText(p.hint,reason)
    end
end

function ui.create(ctx,menu,pool)
    local p=scene.mount(menu.controller,ctx.construct,ctx.valid,145,true)
    local choice=scene.choiceTemplate(p.controller,ctx.valid)
    local k=kit(ctx,p,choice,choice["Button Style"])
    local function art(name,x,y,w,h,z,parent)
        local tex=scene.walkerAsset("/Game/Bacchus/Art/UI/"..name,ctx.valid)
        local image=(parent or k):widget("Image",x,y,w,h,z)
        image:SetBrushFromTexture(tex,false)
        image:SetVisibility(3)
        return image
    end
    local casual=pool=="S"
    p.roomType=casual and "casual" or "public"
    frame(ctx,k,casual and "Casual Hall · Create Room" or "Refereed Hall · Create Room")
    -- Keep the original two-card viewport. Only the cards scroll, not the form or footer.
    p.modeScroll=k:widget("ScrollBox",906,179,858,598,5)
    p.modeScroll:SetClipping(1)
    local content=ctx.construct("/Script/UMG.SizeBox",p.owner)
    content:SetHeightOverride(912)
    content:SetWidthOverride(840)
    p.modeScroll:AddChild(content)
    local canvas=ctx.construct("/Script/UMG.CanvasPanel",p.owner)
    content:SetContent(canvas)
    local cards=kit(ctx,{canvas=canvas,owner=p.owner},choice,choice["Button Style"])
    local function card(y,title,description,locked)
        local bg=art("GameOver/daialgue_0316",0,y,840,284,2,cards)
        local strip=art("Daialogue/DialogueBox_Obi_White",199,y+39,510,51,3,cards)
        art("Setting/Texture/checkbox_box",60,y+39,52,52,3,cards)
        local label=cards:label(title,194,y+39,520,55,24,black,4)
        local font=label.Font
        font.OutlineSettings.OutlineSize=0
        label:SetFont(font)
        cards:label(description,72,y+(locked and 128 or 109),713,locked and 126 or 158,24,locked and {R=.44,G=.4,B=.41,A=1} or ivory,4,0)
        local hit=ctx.makeButton(p.owner,choice,"",nil,true)
        cards:place(hit.widget,0,y,840,284,5)
        if locked then bg:SetRenderOpacity(.54);strip:SetRenderOpacity(.4)
        else
            hit.mark=art("MainGame/BeforeStart/T_CardCheck",52,y+6,93,87,4,cards)
            hit.bg,hit.strip=bg,strip
        end
        return hit
    end
    p.party=card(0,"Guest Mode","2–4 players drink around the table.\nFlashy tricks galore: be the last guest standing.\nA true battle of wits. You'll need your brain here.")
    p.drunk=card(314,"Drunkard Mode","2–4 players. Random first player, then clockwise.\nThe drink menu is on the back of the score board.\nEvery third round adds a 9 ABV drink or Water.")
    p.duel=card(628,"Femme Mode",casual and "One life each  ·  Guest starts with 3 of 5 souls\nEvery 3 glasses, the Guest picks a soul and Femme picks a Deception." or "Create two-player rooms in the Casual Hall.",not casual)
    k:label("Room Name",195,208,600,60,28,ivory,4,0)
    art("GameOver/daialgue_0316",186,273,633,94,3)
    nameField(ctx,k,menu,190,280,620,"Room name, up to 20 characters")
    local function row(y,title)
        p.ruleLabel=k:label(title,195,y+9,241,53,25,ivory,4,0)
        k:panel(192,y+79,618,2,{R=.4,G=.34,B=.34,A=.7},3)
        return k:button("",485,y,325,65)
    end
    k:label("Room Type",195,409,200,53,25,ivory,4,0)
    if casual then
        p.casual=paperButton(k:button("Casual Room",406,400,194,65))
        p.private=paperButton(k:button("Private Room",616,400,194,65))
        p.casualMark=k:panel(422,470,162,4,mint,4)
        p.privateMark=k:panel(632,470,162,4,mint,4)
    else
        k:label("Public Room",485,409,325,53,25,mint,4)
    end
    k:panel(192,484,618,2,{R=.4,G=.34,B=.34,A=.7},3)
    p.mode=paperButton(row(508,"Guest Rules"))
    p.hint=k:label("",195,614,696,177,20,ivory,4,0)
    p.accept=paperButton(k:button("OK",1160,833,280,74))
    p.back=paperButton(k:button("Back",1466,833,280,74))
    p.actions={p.accept,p.back,p.mode,p.casual,p.private}
    p.gameMode="party"
    if p.duel.mark then p.duel.mark:SetVisibility(1) end
    p.drunk.mark:SetVisibility(1)
    return focusName(ctx,p,menu)
end

-- Let Slate handle the caret, selections, paste and IME first. Only repair a
-- missed edit after the editor has been unchanged for a few frames.
local function appendName(text,chars,limit)
    local count=utf8.len(text)
    if not count or not utf8.len(chars) then return text end
    for _,cp in utf8.codes(chars) do
        if cp==8 and count>0 then
            text=text:sub(1,utf8.offset(text,-1)-1)
            count=count-1
        elseif cp>=32 and cp~=127 and count<limit then
            text=text..utf8.char(cp)
            count=count+1
        end
    end
    return text
end
function ui.nameInput(p,off,net,now,commit)
    if not net or not net.roomNameText then return end
    local focused=not off and p.input:HasKeyboardFocus()
    -- A click can move focus away before the next poll. Drain the previous
    -- field's queue once before disabling capture or validating the room name.
    local blur=not focused and not off and p.nameInput
    local chars,composing=net.roomNameText(focused or blur or false)
    if blur then net.roomNameText(false) end
    p.nameInput=focused
    if not focused and not blur then p.lastName,p.pendingName=nil,nil; return end
    local text=p.input:GetText():ToString()
    if text~=p.lastName then p.pendingName=nil
    elseif chars then
        p.pendingName=appendName(p.pendingName or text,chars,p.nameLimit or (p.draft and 16 or 20))
        p.nameTime=now
    end
    if p.pendingName and (commit or blur or (not composing and now-p.nameTime>=.06)) then
        if p.pendingName~=text then
            text=p.pendingName
            p.input:SetText(FText(text))
        end
        p.pendingName=nil
    end
    p.lastName=focused and text or nil
end

local roomHints={
    public="Listed in the Refereed Hall and used by Quick Match.\nThe server runs the match. The host only sees their own hand.\nYou reconnect automatically if you drop out.",
    casual="Listed in the Casual Hall and used by Quick Match.\nNeeds Steam. The host runs the match.\nFalls back to a cloud relay, which can read messages.",
    private="Not listed and not used by Quick Match.\nJoin by Steam invite or room code. The host runs the match.\nFalls back to a cloud relay (room code only).\nStandard relays can read messages."
}
function ui.tickCreate(ctx,p,dir)
    for _,action in ipairs(p.actions) do hoverButton(action) end
    if ctx.escape or ctx.click(p.back) then return "close" end
    local accept=ctx.click(p.accept)
    if ctx.nameInput then ctx.nameInput(p,false,accept) end
    if ctx.click(p.duel) then
        if p.private then p.isDuel,p.blind,p.error=true,false,nil
        else p.error="Create two-player rooms in the Casual Hall." end
    end
    if ctx.click(p.party) then p.isDuel=false;p.blind=false;p.error=nil end
    if ctx.click(p.drunk) then p.isDuel=false;p.blind=true;p.error=nil end
    if p.casual then
        setText(p.casual.label,p.isDuel and "Public Room" or "Casual Room")
        if ctx.click(p.casual) then p.roomType="casual";p.error=nil end
        if ctx.click(p.private) then p.roomType="private";p.error=nil end
        p.casualMark:SetVisibility(p.roomType=="casual" and 3 or 1)
        p.privateMark:SetVisibility(p.roomType=="private" and 3 or 1)
    end
    if ctx.click(p.mode) then if p.isDuel then p.hostGuest=not p.hostGuest else p.fast=not p.fast end end
    p.gameMode=p.isDuel and "duel" or p.blind and (p.fast and "drunkfast" or "drunk") or (p.fast and "fast" or "party")
    setText(p.mode.label,p.isDuel and (p.hostGuest and "Guest" or "Femme") or p.fast and "Fast Mode" or "Normal Mode")
    setText(p.ruleLabel,p.isDuel and "Host Role" or p.blind and "Drunkard Rules" or "Guest Rules")
    if p.selectedMode~=(p.isDuel and p.duel or p.blind and p.drunk or p.party) then
        p.selectedMode=p.isDuel and p.duel or p.blind and p.drunk or p.party
        for _,button in ipairs({p.party,p.drunk,p.duel.mark and p.duel}) do
            local selected=button==p.selectedMode
            button.mark:SetVisibility(selected and 3 or 1)
            button.bg:SetRenderOpacity(selected and 1 or .76)
            button.strip:SetRenderOpacity(selected and 1 or .7)
        end
    end
    if accept then
        local name=p.input:GetText():ToString():match("^%s*(.-)%s*$")
        if name=="" or not utf8.len(name) or utf8.len(name)>20 or name:find("[%c<>]") then
            p.error="Enter a room name of 1–20 characters, with no line breaks or angle brackets."
        elseif p.roomType~="private" and not dir.host then p.error="The lobby isn't connected. You can create a private room in the Casual Hall."
        else p.name=name; return "host" end
    end
    local duelHint=p.roomType=="private" and "Private rooms are joined by invite or room code." or "Public rooms are listed in the Casual Hall for anyone to join."
    setText(p.hint,p.error or p.isDuel and (duelHint.."\nTwo players over direct Steam, same version needed. Not used by Quick Match.") or roomHints[p.roomType])
end

-- A single modal lives on the hall canvas. The shield consumes pointer input
-- without changing maps, controller focus or any of the tavern sessions.
local function quickDialog(ctx,p)
    local choice=scene.choiceTemplate(p.controller,ctx.valid)
    local k=kit(ctx,p,choice,choice["Button Style"])
    local q={}
    q.shade=k:panel(0,0,1920,1080,{R=.006,G=.002,B=.009,A=.72},20)
    q.panel=k:panel(475,286,970,508,black,21)
    q.art=art(ctx,k,"UI/GameOver/daialgue_0316",481,292,958,496,22)
    q.title=k:label("Match Found",560,351,800,72,38,mint,23)
    q.count=k:label("",560,449,800,62,29,ivory,23)
    q.hint=k:label("",545,526,830,52,21,gold,23)
    q.start=paperButton(k:button("",609,620,340,78,24))
    q.leave=paperButton(k:button("Leave Room",971,620,340,78,24))
    return q
end

function ui.tickLobby(ctx,p,dir,busy,message,quick)
    local matched=quick and quick.count>=2
    if matched and not p.matching then p.matching=quickDialog(ctx,p) end
    local box=p.matching
    if box then
        box.shade:SetVisibility(matched and 0 or 1)
        for _,w in ipairs({box.panel,box.art,box.title,box.count,box.hint}) do w:SetVisibility(matched and 3 or 1) end
        show(box.start,matched)
        show(box.leave,matched)
    end
    setText(p.exit.label,quick and "Leave Room" or "Leave Lobby")
    p.exit.button:SetIsEnabled(not matched)
    if matched then
        local starting=quick.count==4 or quick.votes==quick.count
        local canVote=not starting and not quick.voted
        setText(box.count,("Players found: %d/4"):format(quick.count))
        setText(box.start.label,("Start %d/%d"):format(quick.votes,quick.count))
        setText(box.hint,message or (starting and "Starting the match…" or
            quick.voted and "You're ready. Waiting for the others" or "Starts when everyone is ready, or at 4 players"))
        box.start.button:SetIsEnabled(canVote)
        hoverButton(box.start)
        hoverButton(box.leave)
        if ctx.escape or ctx.click(box.leave) then return "leaveQuick" end
        if ctx.click(box.start) and canVote then return "vote" end
    elseif ctx.escape or ctx.click(p.exit) then return quick and "leaveQuick" or "exit" end
    local available=not busy and not dir.wanted and not dir.joinCode and dir.host~=nil and
        (not dir.pending or dir.pending.cancelled or dir.pending.op=="LIST")
    local paging=not quick and dir.pages>1
    local empty=#dir.rows==0 and not quick
    for _,action in ipairs(p.actions) do hoverButton(action) end
    local casual=dir.pool=="S"
    local kind=casual and "casual rooms" or "public rooms"
    p.server.button:SetIsEnabled(not busy)
    p.casual.button:SetIsEnabled(not busy)
    p.serverMark:SetVisibility(casual and 1 or 3)
    p.casualMark:SetVisibility(casual and 3 or 1)
    if not busy and ((ctx.click(p.server) and casual) or (ctx.click(p.casual) and not casual)) then dir:switch();return "switch" end
    p.create.button:SetIsEnabled(not busy)
    p.join.button:SetIsEnabled(not busy)
    p.quick.button:SetIsEnabled(available)
    p.prev.button:SetIsEnabled(available and dir.page>0)
    p.next.button:SetIsEnabled(available and dir.page+1<dir.pages)
    p.reload.button:SetIsEnabled(available)
    show(p.prev,paging)
    show(p.next,paging)
    p.page:SetVisibility(paging and 3 or 1)
    if not busy then
        if ctx.click(p.create) then return "create" end
        if ctx.click(p.join) then return "join" end
        if available then
            if ctx.click(p.quick) then dir:request("QUICK");return "quick"
            elseif dir.page>0 and ctx.click(p.prev) then dir:request("LIST",dir.page-1)
            elseif dir.page+1<dir.pages and ctx.click(p.next) then dir:request("LIST",dir.page+1)
            elseif ctx.click(p.reload) then dir:request("LIST",dir.page) end
        end
    end
    for _,w in ipairs(p.still) do w:SetVisibility(empty and 3 or 1) end
    for _,w in ipairs(p.columns) do w:SetVisibility(empty and 1 or 3) end
    for i,row in ipairs(p.rows) do
        local r=dir.rows[i]
        if quick and i==1 then
            r={id="local",name="Quick Room",mode="party",quick=true,count=quick.count,route=quick.route or (casual and "S" or "A")}
        elseif quick then r=nil end
        show(row.btn,r~=nil)
        local joinable=available and r~=nil and not r.playing
        row.btn.button:SetIsEnabled(joinable)
        if not joinable then row.btn.held,row.btn.fired=false,false end
        local hot=joinable and row.btn.button:IsHovered()
        row.bg:SetVisibility(r and not hot and 3 or 1)
        row.focus:SetVisibility(hot and 3 or 1)
        row.arrow:SetVisibility(hot and 3 or 1)
        for _,label in ipairs(row.labels) do label:SetVisibility(r and 3 or 1) end
        if r then
            if row.id~=r.id then row.btn.held,row.btn.fired=false,false; row.id=r.id end
            local lag=r.ms and (r.ms>9999 and ">9999 ms" or ("~%d ms"):format(r.ms)) or "—"
            local label=not r.quick and (r.name==english.quickRoom or r.name=="Quick Room") and "Quick Room (standard)" or english.text(r.name)
            local mode=r.mode=="party" and "Guest · Normal" or r.mode=="fast" and "Guest · Fast" or modeLabels[r.mode] or "Unknown mode"
            for j,text in ipairs({label,mode,lag,r.count..(r.mode=="duel" and " / 2" or " / 4"),
                r.route=="A" and "Public Room" or r.mode=="duel" and "Public · Steam" or r.route=="S" and "Casual · Steam" or r.route=="C" and "Casual · Relay" or "Unknown",r.playing and "In Game" or "Join"}) do
                setText(row.labels[j],text)
                tint(row.labels[j],j==6 and r.playing and gold or (j==6 or hot) and mint or ivory)
            end
            if joinable and ctx.click(row.btn) then dir:request("OPEN",r.id) end
        else row.id=nil end
    end
    setText(p.page,(dir.page+1).." / "..dir.pages)
    local loading=dir.pending and not dir.tag
    setText(p.empty,not empty and "" or (not dir.host and "Not connected to the lobby" or
        (loading and "Looking for "..kind.."…" or "No "..kind.." yet")))
    setText(p.hint,(not empty or loading) and "" or (casual and "Femme Mode supports two-player public rooms. Private rooms are joined by invite or room code." or
        "Create a public room and wait for other guests to take a seat."))
    if quick then message=message or ("Quick Room · Matching %d/4"):format(quick.count) end
    setText(p.status,message or dir.message or (casual and "Casual rooms only · Host runs the match, standard relays can read messages" or "Public rooms only · The server runs the match"))
end

-- Opaque from the first waiting-world frame until the search pawn is ready.
-- No title widgets or duel prompts may show through non-16:9 margins.
function ui.curtain(ctx,controller)
    local p=scene.mount(controller,ctx.construct,ctx.valid,1200,true)
    local shade=ctx.construct("/Script/UMG.Border",p.owner)
    shade:SetBrushColor({R=0,G=0,B=0,A=1})
    local slot=p.canvas:AddChildToCanvas(shade)
    slot:SetPosition({X=0,Y=0})
    slot:SetSize({X=1920,Y=1080})
    return p.surface
end

function ui.ending(ctx,menu)
    local p=scene.mount(menu.controller,ctx.construct,ctx.valid,500,true)
    local k=kit(ctx,p,menu.template,menu.template.NavButton.WidgetStyle)
    frame(ctx,k,"Multiplayer Tavern")
    local ok,heading=pcall(scene.walkerAsset,"/Game/Bacchus/Gameplay/Font/Composite/Font_Heading",ctx.valid)
    -- Word, vertical center, angle, size and the width reserved for it.
    local words={{"You",516,-7,84,270},{"Missed",474,4,92,500},{"the",511,-5,78,250},{"Party",482,6,94,420}}
    local left=1920
    for _,word in ipairs(words) do left=left-word[5] end
    left=left/2
    for _,word in ipairs(words) do
        local w=k:label(word[1],left,word[2]-89,word[5],207,word[4],ivory,5)
        left=left+word[5]
        if ok and ctx.valid(heading) then local f=w.Font; f.FontObject=heading; w:SetFont(f) end
        w:SetRenderTransformAngle(word[3])
    end
    local function hand(right)
        -- Reuse the detached game hand: the solo WB_GameOver buttons also start a
        -- single-player run and write progression, so never bind those callbacks.
        local canvas=k:widget("CanvasPanel",0,0,1920,1080,2)
        canvas:SetVisibility(3)
        if not right then canvas:SetRenderScale({X=-1,Y=1}) end
        local loaded=pcall(function()
            local layout=scene.duelHandLayout(p.controller,ctx.valid)
            local glove=scene.createDuelHand(p.controller,ctx.valid,canvas,layout,2)
            if ctx.valid(glove) then glove:SetVisibility(3) end
        end)
        if not loaded then ctx.log("Ending glove unavailable") end
        local x,y=right and 1500 or -28,right and 765 or 839
        local angle=right and -5 or 5
        local prefix="UI/Daialogue/Bacchus_GUI_06_HandUI_OK-Cancel-"
        local suffix="_Hand_normal_obi_1W_Dup_"..(right and "1" or "0")
        local idle=art(ctx,k,prefix.."01_normal_psd/Bacchus_GUI_06_HandUI_OK-Cancel-01_normal"..suffix,x,y,456,101,3)
        local hover=art(ctx,k,prefix.."02_Focus_psd/Bacchus_GUI_06_HandUI_OK-Cancel-02_Focus"..
            suffix:gsub("_normal_","_focus_"),x,y,456,101,4)
        hover:SetVisibility(1)
        local btn=ctx.makeButton(p.owner,menu.template,right and "Play Again" or "Title Screen",nil,true)
        k:font(btn.label,28)
        plain(btn.label)
        k:place(btn.widget,x,y,456,101,6)
        for _,part in ipairs({idle,hover,btn.widget}) do part:SetRenderTransformAngle(angle) end
        btn.idle,btn.hover=idle,hover
        return btn
    end
    p.title,p.again=hand(false),hand(true)
    scene.takeInput(p)
    return p
end

function ui.tickEnding(ctx,p)
    local onTitle=p.title.button:IsHovered()
    for _,item in ipairs({p.title,p.again}) do
        local active=(item==p.title)==onTitle
        item.idle:SetVisibility(active and 1 or 3)
        item.hover:SetVisibility(active and 3 or 1)
    end
    if ctx.escape then return "title" end
    if ctx.click(p.again) then return "create" end
    if ctx.click(p.title) then return "title" end
end

-- Only extend the live stock menu. Its buttons, controller mappings, blur,
-- subtitles and close animation stay under the game's control.
local replaceSolo={
    CoinBox=true,CoinBand=true,CoinText=true,RoundBox=true,RoundBand=true,GameLevelRoundText=true,
    LevelRow=true,GlassIcon=true,XPBarBox=true,StatusList=true,SoulLabel=true,SoulPanel=true,SoulPopup=true
}
local function menuContent(ctx,menu)
    local tree=menu.WidgetTree
    if not ctx.valid(tree) then return end
    local content
    local native={}
    local function visit(w)
        if not ctx.valid(w) then return end
        local name=w:GetFullName():match("[^.: ]+$")
        if name=="Content" and w:IsA("/Script/UMG.CanvasPanel") then content=w end
        if replaceSolo[name] or name=="TrickListButton" or name=="TrickNewBadge" then
            w:SetVisibility(1)
            return
        end
        if name=="MenuButtons" or name=="BackButton" or name=="BackGuideGlyph" then native[name]=w end
        if w:IsA("/Script/UMG.PanelWidget") then
            for i=0,w:GetChildrenCount()-1 do visit(w:GetChildAt(i)) end
        end
    end
    visit(tree.RootWidget)
    return content,tree,native
end

-- Coordinates are relative to WB_GameMenu.Content, inside the stock frame.
-- Its right-hand MenuButtons column begins at x=910.
local function pickerControls(ctx,k,choice)
    local pic={}
    pic.paper=art(ctx,k,"UI/Daialogue/DialogueBox_Obi_White",196,193,474,58,5)
    pic.name=plain(k:label("",202,198,462,53,26,ink,6))
    pic.portrait=k:widget("Image",325,269,216,378,5)
    local function arrow(x,left)
        local icon=art(ctx,k,"UI/GameOver/Triangle_arrow",x-15,437,30,42,6)
        if left then icon:SetRenderScale({X=-1,Y=1}) end
        local hit=ctx.makeButton(k.p.owner,choice,"",nil,true)
        k:place(hit.widget,x-49,405,98,106,7)
        hit.icon=icon
        return hit
    end
    pic.prev,pic.next=arrow(199,true),arrow(667,false)
    pic.use=paperButton(k:button("Use",151,663,265,65,7,24))
    pic.cancel=paperButton(k:button("Cancel",450,663,265,65,7,24))
    pic.widgets={pic.paper,pic.name,pic.portrait,pic.prev.icon,pic.next.icon}
    return pic
end

local catalog=require("trick_catalog")
local function bookControls(ctx,k,choice)
    local book={buttons={},tabs={},parts={}}
    local function part(w) book.parts[#book.parts+1]=w; return w end
    for i,card in ipairs(catalog) do
        local x,y=49+((i-1)%6)*148,187+math.floor((i-1)/6)*233
        local button=ctx.makeButton(k.p.owner,choice,"",nil,true)
        k:place(button.widget,x,y,144,224,8)
        button.art=part(art(ctx,k,"Prop/Card/"..match.cardTexture(card.id,0),x+22,y,100,177,5))
        button.rank=1
        button.caption=part(k:label(card.name,x,y+181,144,39,18,ivory,6))
        book.buttons[i]=button
    end
    part(art(ctx,k,"UI/Daialogue/DialogueBox_Obi_White",965,201,600,59,5))
    book.name=part(plain(k:label("",970,207,590,52,25,ink,6)))
    -- Font_Main needs 132.8 layout units for three lines at 20 pt.
    book.description=part(k:label("",970,268,590,136,20,ivory,6,0))
    for i,v in ipairs({"Lv.1","Lv.2","Lv.3","MAX"}) do
        book.tabs[i]=paperButton(k:button(v,966+(i-1)*153,416,139,60,7,21))
    end
    book.gate=part(k:label("",970,491,590,52,21,mint,6))
    book.effect=part(k:label("",970,554,590,101,20,ivory,6,0))
    book.close=paperButton(k:button("Back to Menu",1102,702,324,62,7,22))
    return book
end
local function tickBook(ctx,k,on)
    local b=k.book
    if not b then return end
    for _,w in ipairs(b.parts) do w:SetVisibility(on and 3 or 1) end
    for _,button in ipairs(b.buttons) do show(button,on) end
    for _,button in ipairs(b.tabs) do show(button,on) end
    show(b.close,on)
    if not on then return end
    hoverButton(b.close)
    if ctx.escape or ctx.click(b.close) then k.reading=nil; return end
    for i,btn in ipairs(b.buttons) do
        if ctx.click(btn) then b.index=i end
    end
    for i,btn in ipairs(b.tabs) do
        if ctx.click(btn) then b.rank=i end
    end
    for i,btn in ipairs(b.tabs) do
        local current=i==b.rank
        btn.widget:SetRenderOpacity(current and 1 or .65)
        hoverButton(btn)
    end
    for i,btn in ipairs(b.buttons) do
        local hot=i==b.index or btn.button:IsHovered()
        tint(btn.caption,hot and mint or ivory)
        btn.art:SetRenderOpacity(hot and 1 or .73)
        local rank=i==b.index and b.rank or 1
        if btn.rank~=rank then
            local key=match.cardTexture(catalog[i].id,rank-1)
            btn.art:SetBrushFromTexture(scene.walkerAsset("/Game/Bacchus/Art/Prop/Card/"..key,ctx.valid),false)
            btn.rank=rank
        end
    end
    local card=catalog[b.index]
    setText(b.name,card.name)
    setText(b.description,card.description)
    setText(b.gate,card.ranks[b.rank].gate)
    setText(b.effect,card.ranks[b.rank].effect)
end

local function pauseControls(ctx,menu,choice)
    local content,tree,native=menuContent(ctx,menu)
    if not content then return end
    local canvas=ctx.construct("/Script/UMG.CanvasPanel",tree)
    canvas:SetVisibility(4)
    local slot=content:AddChildToCanvas(canvas)
    slot:SetPosition({X=0,Y=0})
    slot:SetSize({X=1660,Y=780})
    slot:SetZOrder(10)
    local k=kit(ctx,{canvas=canvas,owner=tree},choice,choice["Button Style"])
    k.address=menu:GetAddress()
    k.tree=tree:GetAddress()
    k.native=native
    -- Keep the original bound controls in their own VerticalBox so their
    -- settings, return and quit callbacks remain attached.
    local column=native.MenuButtons
    if column then
        column.Slot:SetAutoSize(false)
        column.Slot:SetPosition({X=95,Y=420})
        column.Slot:SetSize({X=324,Y=249})
        for i=0,column:GetChildrenCount()-1 do
            local slot=column:GetChildAt(i).Slot
            slot:SetPadding({Left=0,Top=0,Right=0,Bottom=11})
            slot:SetHorizontalAlignment(0)
        end
    end
    if native.BackButton then native.BackButton:SetRenderTranslation({X=-1240,Y=0}) end
    if native.BackGuideGlyph then
        native.BackGuideGlyph:SetRenderTranslation({X=-1240,Y=0})
    end
    k.paper=art(ctx,k,"UI/Daialogue/DialogueBox_Obi_White",98,201,670,61,3)
    k.name=plain(k:label("",112,208,642,55,24,ink,4))
    k.info=k:label("",88,283,690,49,22,ivory,4)
    k.host=k:label("",88,335,690,47,21,ivory,4)
    k.line=art(ctx,k,"UI/GameOver/line_0316",83,392,700,5,4)
    k.infoWidgets={k.paper,k.name,k.info,k.host,k.line}
    local function roomAction(text,y,side)
        local btn=paperButton(k:button(text,side and 447 or 910,y,side and 324 or 480,72,5,28))
        -- Match the baseline of the stock SettingButton above its paper shadow.
        btn.label:SetRenderTranslation({X=0,Y=-4})
        return btn
    end
    k.invite=roomAction("Invite Friends",338)
    k.copy=roomAction("Copy Room Code",456)
    k.begin=roomAction("Start Match",574)
    k.tricks=roomAction("Card Guide",420,true)
    k.outfit=roomAction("Choose Character",503,true)
    k.exit=roomAction("Leave Room",586,true)
    k.actions={k.invite,k.copy,k.begin,k.tricks,k.outfit,k.exit}
    k.note=k:label("",700,708,930,52,19,gold,8)
    k.picker=pickerControls(ctx,k,choice)
    return k
end

local function shortName(name)
    local cut=utf8.offset(name,19)
    return cut and (name:sub(1,cut-1).."…") or name
end
local function tickPicker(ctx,k,s,r)
    local pic=k.picker
    local multiple=#k.options>1
    for _,btn in ipairs({pic.prev,pic.next}) do
        show(btn,multiple)
        btn.icon:SetVisibility(multiple and 3 or 1)
        btn.button:SetIsEnabled(multiple)
        btn.icon:SetRenderOpacity(not multiple and .35 or (btn.button:IsHovered() and 1 or .8))
    end
    local delta=ctx.click(pic.prev) and -1 or (ctx.click(pic.next) and 1 or 0)
    k.index=(k.index-1+delta)%#k.options+1
    local opt=k.options[k.index]
    if pic.id~=opt.id then
        local face=portraits.load(s.cache,ctx.root,opt.id,s.p.controller,s.valid)
        setText(pic.name,shortName(opt.name))
        setText(pic.use.label,opt.imported and r.steamSocket and r.socket==r.steamSocket and "Use and Share" or "Use")
        pic.id,pic.available=opt.id,face~=nil
        pic.use.button:SetIsEnabled(pic.available)
        if face then
            fitPreview(pic.portrait,face,433,458,310,378)
        end
    end
    pic.portrait:SetVisibility(pic.available and 3 or 1)
    hoverButton(pic.use)
    hoverButton(pic.cancel)
    if ctx.escape or ctx.click(pic.cancel) then k.index=nil; return end
    if pic.available and ctx.click(pic.use) then ctx.choose(opt.id); k.index=nil end
end

local function tickPause(ctx,k,s,r,dir,now)
    local host=r.mode=="host"
    local picker=k.index~=nil
    local blind=r.gameMode=="drunk" or r.gameMode=="drunkfast"
    local reading=k.reading==true
    local home=not picker and not reading
    if k.native.MenuButtons then k.native.MenuButtons:SetVisibility(home and 4 or 1) end
    if k.native.BackButton then k.native.BackButton:SetVisibility(reading and 1 or 0) end
    if k.native.BackGuideGlyph then
        if reading and not k.guidePrevious then
            k.guidePrevious=k.native.BackGuideGlyph:GetVisibility()
            k.native.BackGuideGlyph:SetVisibility(1)
        elseif not reading and k.guidePrevious then
            k.native.BackGuideGlyph:SetVisibility(k.guidePrevious)
            k.guidePrevious=nil
        end
    end
    if reading and not k.book then
        local choice=scene.choiceTemplate(s.p.controller,ctx.valid)
        k.book=bookControls(ctx,kit(ctx,k.p,choice,choice["Button Style"]),choice)
        k.book.index,k.book.rank=1,1
    end
    tickBook(ctx,k,reading)
    local count=0
    for _ in pairs(r.portraits) do count=count+1 end
    for _,w in ipairs(k.infoWidgets) do w:SetVisibility(home and 3 or 1) end
    for _,button in ipairs(k.actions) do
        show(button,home and not (blind and button==k.tricks) and not (r.relayCode and button==k.invite) and (host or button~=k.begin))
        hoverButton(button)
    end
    for _,w in ipairs(k.picker.widgets) do w:SetVisibility(picker and 3 or 1) end
    for _,button in ipairs({k.picker.prev,k.picker.next,k.picker.use,k.picker.cancel}) do show(button,picker) end
    local message=k.untilTime and now<k.untilTime and k.status or r.matchError or (host and dir.hostMessage)
    setText(k.note,not home and "" or (message or ""))
    if reading then return end
    if picker then return tickPicker(ctx,k,s,r) end
    setText(k.name,english.text(r.roomName))
    setText(k.info,("%s  ·  %s  ·  %d / %d players"):format((r.authority or (r.public and r.gameMode=="duel")) and "Public Room" or r.public and "Casual Room" or "Private Room",
        r.gameMode=="duel" and ("Femme Mode · "..(rooms.role(r)=="fam" and "Femme" or "Guest")) or modeLabels[r.gameMode] or "Normal Mode",count,r.gameMode=="duel" and 2 or 4))
    local owner=r.names and r.names[1]
    setText(k.host,"Host:  "..shortName(owner or (host and "You" or "Guest 1"))..
        (r.authority and "  ·  Server-run" or r.encrypted and "  ·  Encrypted relay" or r.relayCode and "  ·  Cloud relay" or "  ·  Steam"))
    local duel=r.gameMode=="duel"
    setText(k.outfit.label,duel and (rooms.role(r)=="fam" and "Switch to Guest" or "Switch to Femme") or "Choose Character")
    local canBegin=host and count>=2 and not r.beginPending and not r.reconnecting and (not duel or r.duelReady~=nil)
    k.begin.button:SetIsEnabled(canBegin)
    local function tip(text) k.status,k.untilTime=text,now+3 end
    if ctx.click(k.exit) then return "leave"
    elseif canBegin and ctx.click(k.begin) then return "begin"
    elseif not blind and ctx.click(k.tricks) then k.reading=true
    elseif ctx.click(k.outfit) then
        if duel then
            local ok,reason=rooms.swapRole(r)
            if not ok then tip(reason or "Couldn't switch roles.") end
            return
        end
        k.options=portraits.available(ctx.root,rooms.casual(r))
        k.index=1
        k.picker.id=nil
        for i,o in ipairs(k.options) do if o.id==r.portrait then k.index=i end end
    elseif not r.relayCode and ctx.click(k.invite) then
        local ok,reason=rooms.invite(r)
        tip(ok and "Choose a friend in Steam" or reason or "A Steam room is needed")
    elseif ctx.click(k.copy) then tip(rooms.copyCode(r) and "Room code copied" or "Can't copy the room code right now")
    end
end

-- The stock menu keeps its own toggle outside the mod's subpages.
local function activeMenu(s)
    for _,w in ipairs(FindAllOf("WB_GameMenu_C") or {}) do
        if s.valid(w) and not w:GetFullName():find("Default__",1,true) and w:IsVisible() and
            (w:IsInViewport() or s.valid(w:GetParent())) then
            local world=w:GetWorld()
            if s.valid(world) and world:GetAddress()==s.world:GetAddress() then return w end
        end
    end
end

local waiting=require("bar_scene")
function ui.room(ctx,p)
    local choice=scene.choiceTemplate(p.controller,ctx.valid)
    local k=kit(ctx,p,choice,choice["Button Style"])
    k.walkerLabels={}
    for i=1,4 do
        k.walkerLabels[i]=k:label("",0,0,460,52,20,nil,1)
        k.walkerLabels[i]:SetVisibility(1)
    end
    k.back=paperButton(k:button("Keep Exploring",724,448,472,76,9,26))
    k.sip=paperButton(k:button("Have a Drink With Me",724,544,472,76,9,26))
    k.stop=paperButton(k:button("Stop Drinking",1630,40,238,58,8))
    for _,button in ipairs({k.back,k.sip,k.stop}) do show(button,false) end
    return k
end

function ui.tickRoom(ctx,k,s,r,dir,now)
    local result=waiting.tick(s,r,k,now)
    if result then return result end
    if s.activity=="story" then return end
    local menu=activeMenu(s)
    if menu then
        if not k.inMenu then
            k.p.surface:SetVisibility(1)
            k.inMenu=true
        end
        local tree=menu.WidgetTree
        if not ctx.valid(tree) then return end
        if not k.pause or k.pause.address~=menu:GetAddress() or k.pause.tree~=tree:GetAddress() then
            k.pause=pauseControls(ctx,menu,scene.choiceTemplate(s.p.controller,ctx.valid))
        end
        if k.pause then return tickPause(ctx,k.pause,s,r,dir,now) end
        return
    end
    if k.inMenu then
        k.inMenu=nil
        if k.pause then k.pause.index,k.pause.reading=nil,nil end
        k.p.surface:SetVisibility(4)
    end
    local talking=s.menu and not s.activity and not s.departure and not s.state.away
    show(k.back,talking)
    show(k.sip,talking)
    show(k.stop,s.activity=="sip")
    if s.activity=="sip" then
        hoverButton(k.stop)
        if ctx.escape or ctx.click(k.stop) then waiting.resume(s);show(k.stop,false) end
        return
    end
    if not talking then return end
    hoverButton(k.back)
    hoverButton(k.sip)
    local blocked=s.room and (not r.fam or r.fam.limit==0 or s.unavailable or s.pending)
    k.sip.button:SetIsEnabled(not blocked)
    setText(k.sip.label,s.unavailable and "Femme is busy" or blocked and "Syncing…" or "Have a Drink With Me")
    if ctx.escape or ctx.click(k.back) then
        waiting.resume(s)
    elseif ctx.click(k.sip) and not blocked then
        if waiting.sip(s) then
            show(k.back,false)
            show(k.sip,false)
            show(k.stop,true)
        end
    end
end
return ui
