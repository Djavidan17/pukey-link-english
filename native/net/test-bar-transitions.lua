-- Exercise the actual main-loop branches with a disposable in-memory environment.
-- No DLLs, game process, Steam, network, settings or save paths are available.
local dir=...
local f=assert(io.open(dir.."/main.lua","rb"))
local source=f:read("a")
f:close()
local function noop() end
local function yes() return true end
local function exercise(role,exit,destination)
    local now,loaded=0,nil
    local world,controller,cover,scene,menu,action,choice
    local travel,leaves,events={},{},{}
    local function object(t)
        t=t or {}
        t.IsValid=yes
        return t
    end
    local function map(bar)
        -- Reuse the address on purpose. Only the map callback can distinguish
        -- successive requests for the same waiting map.
        world=object{bar=bar,GetAddress=function() return bar and 7 or 1 end}
        controller=object()
        if loaded then loaded(nil,{get=function() return world end}) end
    end
    map(false)
    local function title()
        local w=object{IsVisible=yes,IsInViewport=yes,GetParent=function() return controller end}
        menu={title=w,controller=controller,entry={button=w},nicknameButton={button={IsPressed=function() return false end}},importButton={button={IsPressed=function() return false end}},panel=w}
        return menu
    end
    local room={mode=role,seat=role=="host" and 1 or 2,config={scene="original",transport="lan"}}
    local rooms={step=noop,leave=function(r)
        assert(r==room and r.mode~="idle")
        leaves[#leaves+1]=r.mode
        r.mode,r.seat="idle",nil
    end}
    local original={
        playerWorld=function() return controller,world end,
        isBar=function(w) return w.bar end,
        travel=function(c,bar)
            assert(c==controller)
            travel[#travel+1]=bar and "bar" or "title"
            return true
        end,
        mount=function(c,_,_,z)
            assert(c==controller and z==120 and cover.present)
            return {owner=world}
        end
    }
    local bar={
        open=function(_,p,state)
            assert(p.owner==world)
            scene={state=state,world=world}
            return scene
        end,
        ready=function(s) return s.ready end,
        close=function(s,detached)
            assert(s==scene and not s.closed)
            if not detached then assert(s.world==world) end
            s.closed,s.detached=true,detached
        end
    }
    local hall={
        curtain=function(_,c)
            assert(c==controller)
            cover=object{present=true,world=world,
                IsInViewport=function(self) return self.present end,
                RemoveFromParent=function(self) assert(self.world==world); self.present=false end}
            return cover
        end,
        close=function(_,p)
            if p and p.owner then assert(p.owner==world and not scene.detached) end
        end,
        room=function(_,p) assert(scene.ready and p.owner==world); return {} end,
        tickRoom=function(_,_,s)
            assert(s==scene and s.world==world and not s.closed)
            local op=action
            action=nil
            return op
        end,
        ending=function() events[#events+1]="ending"; return {} end,
        tickEnding=function() return choice end,
        lobby=function() events[#events+1]="lobby"; return {} end,
        create=function() assert(menu.lobby); events[#events+1]="create"; return {} end,
        tickLobby=noop,tickCreate=noop
    }
    local modules={rooms=rooms,chat_ui={tick=noop},match_ui={},original_scene=original,bar_scene=bar,lobby_ui=hall,
        meter_state={},text_fit=dofile(dir.."/text_fit.lua"),portraits={readChoice=noop}}
    local env=setmetatable({
        require=function(name) return assert(modules[name],name) end,
        os={clock=function() return now end,time=function() return 1 end,
            getenv=function(n) if n=="PHANTOM_NATIVE_PROFILE" or n=="PHANTOM_NATIVE_SAVE_PATH" then return "mock" end return nil end},
        print=noop,Key={},RegisterKeyBind=noop,LoopInGameThreadWithDelay=noop,
        RegisterLoadMapPostHook=function(cb) loaded=cb end,
        StaticFindObject=function() return {GetPlayerController=function() return controller end,
            SetInputMode_GameAndUIEx=function() events[#events+1]="title" end} end
    },{__index=_G})
    local bind=assert(load(source..[[
        return function(r,d,makeTitle)
            room,directory=r,d
            visibleTitle=function() return {IsValid=function() return true end} end
            attach=makeTitle
            current=makeTitle()
            current.lobby={}
            return update
        end
    ]],"main.lua","t",env))()
    local step=bind(room,{tick=noop,cancel=noop},title)
    local function enter()
        map(true)
        assert(cover.present and cover.world==world)
        local first=cover
        first.present=false -- game automatically removed initial viewport UI
        step()
        assert(cover~=first and cover.present)
        now=now+2
        step()
        step()
        assert(cover.present and scene.world==world)
        scene.ready=true
        step()
        assert(not cover.present)
    end
    step()
    assert(travel[1]=="bar" and cover.present)
    enter()
    -- The room UI resumes exploration in place, without a travel request.
    local current=scene
    scene.state.fam=4
    step()
    step()
    assert(scene==current and not scene.closed and scene.state.fam==4 and #travel==1 and not cover.present)
    if exit=="early" then
        scene.ending=true
        map(false) -- original story already returned to the title
    elseif exit=="hook" then scene.ending=true
    else action=exit end
    step()
    assert(scene.closed and #leaves==1 and leaves[1]==role)
    if exit~="leave" then assert(scene.detached) end
    if exit=="early" then assert(#travel==1)
    else assert(#travel==2 and travel[2]=="title"); map(false) end
    for _=1,10 do step() end
    if exit=="leave" then
        assert(table.concat(events,",")=="lobby")
    else
        assert(table.concat(events,",")=="ending")
        choice=destination
        step()
        assert(table.concat(events,",")==(choice=="create" and "ending,lobby,create" or "ending,title"))
        assert((menu.createDialog~=nil)==(choice=="create") and not menu.ending)
    end
end
for _,mode in ipairs({"host","join"}) do
    exercise(mode,"hook","create")
    exercise(mode,"early","create")
    exercise(mode,"ending","title")
    exercise(mode,"leave")
end
print("Waiting transitions: 8 paths passed (cover replacement, map reuse, ordinary leave, early travel, ending and title/create).")
