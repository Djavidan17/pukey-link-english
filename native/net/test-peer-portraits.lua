-- Optional fourth argument to test-steam-rooms.lua: "media". Use an isolated
-- PHANTOM_NATIVE_PROFILE with an imported seven-state PNG/MP4 role.
return function(rooms,participants,step,rules)
    local host,guest,watcher,legacy=table.unpack(participants)
    local sync=require("peer_portraits")
    local lib=require("character_library")
    local chars=require("character_animations")
    local root=assert(os.getenv("PHANTOM_NATIVE_PROFILE"))
    local net=host.mediaNet
    assert(net.peerMedia and lib.load(root,net)==1)
    local tmp=assert(net.peerMedia())
    assert(not net.peerWrite(tmp,"invalid data",false,true))
    assert(not net.peerWrite(tmp,string.rep("x",16384),true,true))
    assert(net.peerWrite(tmp,"\137PNG\r\n\26\ntruncated",false,true))
    local deadline=os.time()+5
    local bad
    repeat bad=net.peerPoll(tmp);assert(os.time()<=deadline) until bad~=nil
    assert(bad==false)
    tmp=nil
    local original=chars.list[1]
    local still=original.clips.idle[1]
    assert(still.ms==0)
    local slots={}
    for _,k in ipairs(lib.slots) do slots[k]={still} end
    local other=assert(lib.submit(root,{wire=net.wire,characterSave=function()return true end},"host",slots))
    assert(other.id~=original.id)
    host.localCharacters={[other.id]=other}
    guest.localCharacters={[original.id]=original}
    if watcher then watcher.localCharacters={} else watcher=host end
    if legacy then legacy.mediaNet=nil end
    local total=0
    for _,r in ipairs(participants) do
        local send=r.steamAPI.send
        r.steamAPI.send=function(dest,data,flush)
            assert(#data<=16416)
            if data:find(":ART1 ",1,true) then
                assert(dest~=4 and not data:find(root,1,true))
                total=total+#data
            end
            return send(dest,data,flush)
        end
    end
    -- Neither foreign seats nor non-Steam modes may request local media.
    for _,route in ipairs({"lan","relay","server"}) do
        local isolated={seat=1,config={transport=route},mediaNet=net,mediaRoot=root,
            socket=host.socket,steamSocket=host.socket}
        sync.tick(isolated)
        assert(not isolated.art)
    end
    assert(rooms.setPortrait(host,other.id))
    sync.receive(host,99,"ART1 Q 1 "..other.id.." 1 ")
    assert(not host.art.tx[99*8+1])
    sync.receive(host,1,"ART1 Q 1 "..original.id.." 1 ")
    assert(not host.art.tx[9])
    assert(rooms.setPortrait(guest,original.id))
    local function pump(check)
        local stop=os.time()+20
        repeat
            step()
            if check() then return end
        until os.time()>=stop
        for _,r in ipairs(participants) do
            for n,t in pairs(r.art and r.art.rx or {}) do
                print("rx",r.seat,n,t.index,t.bytes,t.failed,t.waiting,t.role~=nil)
            end
        end
        error("peer media timeout")
    end
    -- Reject a broken manifest without starting a decoder, then swap back
    -- and ensure a stale transfer cannot install itself on the new seat.
    if not legacy then
        pump(function()return host.art.rx[2]~=nil end)
        local old=host.art.rx[2]
        sync.receive(host,old.peer,"ART1 M 2 "..original.id.." "..old.tag.." ../invalid")
        assert(old.failed and not old.pending)
        assert(rooms.setPortrait(guest,"fam"))
        pump(function()return host.portraits[2]=="fam" and not host.art.rx[2] end)
        assert(rooms.setPortrait(guest,original.id))
        pump(function()return host.art.rx[2]~=nil end)
        assert(host.art.rx[2].tag~=old.tag)
        sync.receive(host,old.peer,"ART1 F 2 "..original.id.." "..old.tag.." stale")
        assert(not host.art.rx[2].failed)
    end
    pump(function()return host.art.rx[2] and host.art.rx[2].bytes>0 end)
    assert(not sync.profile(host,2,original.id))
    local t=host.art.rx[2]
    local progress=t.bytes
    sync.receive(host,2,"ART1 F 2 "..original.id.." "..t.tag.." wrong seat")
    assert(t.bytes==progress and not t.failed)
    assert(rooms.beginMatch(host,rules,{}))
    pump(function()return watcher.view end)
    pump(function()return sync.profile(watcher,2,original.id) and sync.profile(host,2,original.id)
        and sync.profile(guest,1,other.id) and (watcher==host or sync.profile(watcher,1,other.id)) end)
    assert(not legacy or not sync.profile(legacy,1,other.id))
    local received=sync.profile(watcher,2,original.id)
    local videos=0
    for _,k in ipairs(lib.slots) do
        for i,item in ipairs(received.clips[k]) do
            local src=original.clips[k][i]
            assert(item.source==src.hash and item.ms==src.ms)
            local file=assert(io.open(lib.path(received.root,item),"rb"))
            assert(file:read(8)=="\137PNG\r\n\26\n");file:close()
            if item.ms>0 then
                videos=videos+1
                assert(io.open(lib.path(received.root,item,true),"rb")):close()
            end
        end
    end
    assert(videos>0 and #chars.list==2 and not io.open(received.root.."\\Characters\\roles.txt","rb"))
    assert(sync.profile(watcher,2,original.id)==received)
    local preview=require("portraits")
    local loaded
    function StaticFindObject() return {ImportFileAsTexture2D=function(_,ctx,path)
        loaded=path;return {}
    end} end
    local face=preview.preview({},received.root,received.clips.idle[1],{},function(x)return x~=nil end)
    assert(face and face.bounds and loaded==lib.path(received.root,received.clips.idle[1]))
    assert(not sync.profile(watcher,1,original.id))
    watcher.authority=true
    assert(not sync.profile(watcher,2,original.id))
    watcher.authority=nil
    local cfg=watcher.config
    watcher.config={transport="relay"}
    assert(not sync.profile(watcher,2,original.id))
    watcher.config=cfg
    sync.drop(watcher,watcher.hostPeer or t.peer)
    t=nil
    assert(not sync.profile(watcher,2,original.id))
    local cached=lib.path(received.root,received.clips.idle[1])
    received=nil
    for _,r in ipairs(participants) do rooms.leave(r);assert(not r.art) end
    collectgarbage("collect");collectgarbage("collect")
    assert(not io.open(cached,"rb"))
    print("Peer portraits passed: 2 distinct roles, mid-match, PNG + MP4, cleanup; seats, bytes",#participants,total)
end
