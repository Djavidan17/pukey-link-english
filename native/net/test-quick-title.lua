-- Exercise the real title update loop without opening Unreal or any sockets.
local dir=...
package.path=dir.."/?.lua;"..package.path
local function yes() return true end
local function noop() end
local controller={IsValid=yes}
local title={IsValid=yes,IsVisible=yes,IsInViewport=yes}
local hall={}
local action,travel,waiting,lastQ,loop
function hall.tickLobby(_,_,directory,busy,_,q)
    lastQ=q
    local a=action;action=nil
    if a=="quick" then assert(directory:request("QUICK")) end
    return a
end
hall.close=noop
hall.curtain=function()waiting=true end
package.loaded.lobby_ui=hall
package.loaded.original_scene={
    playerWorld=function()return controller,nil end,isBar=function()return false end,
    travel=function(_,bar)assert(bar);travel=true;return true end
}
package.loaded.bar_scene={}
local rooms=require("rooms")
rooms.readConfig=function()return {transport="server",directory="loopback",scene="original"} end
rooms.readNickname=function()return "" end
local status,body,request
local net={directoryPoll=function()local v=status;status=nil;return v,body end,
    directorySend=function(_,data) request=data;return true end}
local function field(f,name,value)
    for i=1,100 do
        local n,v=debug.getupvalue(f,i)
        if n==name then if value~=nil then debug.setupvalue(f,i,value) end;return v end
        if not n then break end
    end
    error(name)
end
local oldEnv=os.getenv
os.getenv=function(key)
    if key=="PHANTOM_NATIVE_PROFILE" or key=="PHANTOM_NATIVE_SAVE_PATH" then return "mock" end
    return nil
end
LoopInGameThreadWithDelay=function(_,fn) loop=fn end
dofile(dir.."/main.lua")
os.getenv=oldEnv
local update=field(loop,"update")
local function setup()
    local d=require("directory").new(net,"loopback")
    d.nextRead=math.huge
    field(update,"directory",d)
    field(update,"current",{lobby={},title=title,controller=controller,
        entry={button={IsValid=yes}},panel={GetParent=function()return controller end}})
    return d
end
local voted
local socket={poll=noop,close=noop,send=function(_,_,data)
    if data=="VOTE" then voted=true end
    return true
end}
local r={mode="idle",socket=socket,lanSocket=socket,seats={},holds={},missing={}}
field(update,"room",r)
local function connect(hosting)
    r.mode=hosting and "host" or "join"
    r.config=rooms.readConfig()
    r.authority=true;r.seat=hosting and 1 or 2
    r.quick={count=hosting and 1 or 2,mask=0,votes=0}
    r.status="mock";r.hostPeer=1;r.portraits={};r.walkers={};r.nextWalk=math.huge
end
local code="A20-"..("F"):rep(40)
rooms.start=function(_,mode,cfg,game,_,key,creation)
    if mode=="host" then
        assert(game=="party" and creation.quick and creation.roomType=="public")
    else assert(key==code) end
    connect(mode=="host")
    return true
end
local d=setup()
local function frame()
    update()
    assert(not waiting and not travel,"entered 3D before match")
end
action="quick";frame();frame()
assert(request=="QUICK\t0\tQD-\tA")
status,body=200,("f"):rep(24).."\t0\t1"
frame();frame()
assert(lastQ.count==1 and r.mode=="host")
r.quick.count=2;frame()
assert(lastQ.count==2)
action="leaveQuick";frame()
assert(r.mode=="idle" and not r.quick and field(update,"current").lobby)
assert(d:request("OPEN","AAAAAAAA"))
frame();assert(request=="OPEN\tAAAAAAAA\tA")
status,body=200,code
frame();frame()
assert(lastQ.count==2 and r.mode=="join")
action="vote";frame();assert(voted)
r.view={phase="dice"}
update()
assert(travel and not waiting and not field(update,"current").lobby)
print("Title update: empty search, host wait, exit, list join, vote, direct game travel passed.")
