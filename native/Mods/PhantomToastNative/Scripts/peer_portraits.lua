-- Optional protocol 20 side stream. Only authenticated seats on the live Steam
-- room socket participate. No network string is ever interpreted as a path.
local lib=require("character_library")
local characters=require("character_animations")
local sync={}
local chunk,window=12288,8
local maxPack=128*1024*1024

local function active(r)
    return r.seat and r.gameMode~="duel" and not r.authority and r.config and r.config.transport=="steam"
        and r.socket and r.socket==r.steamSocket and r.mediaNet and r.mediaNet.peerMedia
        and r.mediaRoot and not r.leavingUntil
end
local function roster(r,seat)
    if r.view then
        for _,p in ipairs(r.view.players or {}) do
            if p.id==seat and not p.departed then return p.portrait end
        end
    elseif seat==r.seat then return r.portrait
    else return r.portraits[seat] end
end
local function owner(r,seat)
    if seat==r.seat then return end
    if r.mode=="join" then return r.hostPeer end
    for peer,n in pairs(r.seats) do if n==seat then return peer end end
end
local function custom(id)
    return type(id)=="string" and #id==24 and id:match("^u[0-9a-f]+$")
end
local function reset(t)
    if t and t.file then t.file:close();t.file=nil end
end
function sync.drop(r,peer)
    local a=r.art
    if not a then return end
    for k,t in pairs(a.tx) do
        if t.peer==peer or owner(r,t.seat)==peer then reset(t);a.tx[k]=nil end
    end
    for seat,t in pairs(a.rx) do if t.peer==peer then a.rx[seat]=nil end end
end
function sync.clear(r)
    if r.art then
        for _,t in pairs(r.art.tx) do reset(t) end
        r.art=nil
    end
end
function sync.profile(r,seat,id)
    local t=r.art and r.art.rx[seat]
    if active(r) and t and t.id==id and t.role and owner(r,seat)==t.peer and
        r.socket:identity(t.peer)==t.user and roster(r,seat)==id then return t.role end
end

-- Slot order and sorted source hashes are the existing character-v1 identity.
-- A static image is sent as its normalized PNG, not its original JPG/BMP.
local function describe(role)
    local groups,files,seen={},{},{}
    for i,key in ipairs(lib.slots) do
        local group={}
        for _,item in ipairs(role.clips[key]) do
            local hash=item.source or item.hash
            group[#group+1]=(item.ms>0 and "v" or "p")..hash
            if not seen[hash] then
                files[#files+1]=item
                seen[hash]=true
            end
        end
        groups[i]=table.concat(group,",")
    end
    return table.concat(groups,"|"),files
end
local function parse(r,t,data)
    if #data>14784 then return end
    local identity,files,clips,seen={},{},{},{}
    for group in (data.."|"):gmatch("([^|]*)|") do
        local i=#identity+1
        if not lib.slots[i] or #group>2111 then return end
        local keys,items={},{}
        for token in (group..","):gmatch("([^,]*),") do
            if #token~=65 or not token:match("^[pv][0-9a-f]+$") then return end
            local hash,film=token:sub(2),token:sub(1,1)=="v"
            if #keys>=32 or (#keys>0 and keys[#keys]>=hash) then return end
            local item=seen[hash]
            if not item then
                item={source=hash,film=film}
                seen[hash]=item
                files[#files+1]=item
            elseif item.film~=film then return end
            keys[#keys+1]=hash
            items[#items+1]=item
        end
        clips[lib.slots[i]]=items
        identity[i]=table.concat(keys,",")
    end
    if #identity~=7 then return end
    local digest=r.wire(0,"character-v1",table.concat(identity,"|"))
    if not digest or "u"..digest:sub(1,23)~=t.id then return end
    local handle,folder=r.mediaNet.peerMedia()
    if not handle then return end
    t.pending={id=t.id,imported=true,clips=clips,root=r.mediaRoot.."\\"..folder,cache=handle}
    t.files,t.index=files,1
    return true
end

local function source(r,seat,id)
    if seat==r.seat then
        -- A forged roster/request cannot select an arbitrary local library entry.
        if r.portrait~=id then return end
        local role=(r.localCharacters or characters.byId)[id]
        if role and role.imported then return role end
    elseif r.mode=="host" then
        -- Forward only what the seated player actually supplied.
        return sync.profile(r,seat,id)
    end
end
local function packet(t,kind,body)
    return "ART1 "..kind.." "..t.seat.." "..t.id.." "..t.tag.." "..(body or "")
end
local function send(r,t,kind,body)
    return r.socket:send(t.peer,packet(t,kind,body))
end
local function failed(t)
    reset(t)
    t.failed=true
    t.pending,t.files,t.waiting,t.buffer=nil,nil,nil,nil
end
local function state(r)
    if not r.art then r.art={rx={},tx={},serial=0,bytes=0,starts=0} end
    return r.art
end
local function accepted(r,peer)
    return r.mode=="host" and r.seats[peer] or r.mode=="join" and peer==r.hostPeer
end
function sync.receive(r,peer,data)
    if not active(r) or not accepted(r,peer) or #data>16384 then return end
    local kind,n,id,tag,body=data:match("^ART1 ([QMACFNW]) ([1-4]) ([a-z0-9]+) (%d+) (.*)$")
    if not kind or #tag>9 or not custom(id) then return end
    local seat=tonumber(n)
    if roster(r,seat)~=id then return end
    local a=state(r)
    local user=r.socket:identity(peer)
    if not user then return end
    local key=peer*8+seat
    local t=a.tx[key]
    if kind=="Q" then
        if #body>0 or owner(r,seat)==peer or (r.mode=="join" and seat~=r.seat) then return end
        if t and t.id==id and t.user==user and t.tag==tag then return end
        if t and t.user==user and t.id==id and os.clock()<t.retryAfter then return end
        reset(t)
        a.tx[key]={peer=peer,user=user,seat=seat,id=id,tag=tag,last=os.time(),retryAfter=os.clock()+0.25}
        return
    end
    if kind=="A" or kind=="N" then
        if not t or not t.files or t.user~=user or t.id~=id or t.tag~=tag or #body~=0 then return end
        if kind=="A" and t.credit<window then t.credit=t.credit+1 end
        if kind=="N" and t.waiting then
            t.index,t.waiting,t.credit=t.index+1,nil,window
            if not t.files[t.index] then failed(t) end
        end
        return
    end
    t=a.rx[seat]
    if not t or t.peer~=peer or t.user~=user or t.id~=id or t.tag~=tag or t.failed or t.role then return end
    if kind=="W" then
        -- The host is still receiving another player's data.
        if r.mode=="join" and not t.pending and #body==0 then t.last=os.time() end
        return
    end
    if kind=="M" then
        if t.pending or not parse(r,t,body) then failed(t) end
    elseif t.pending and not t.waiting then
        local item=t.files[t.index]
        if #body==0 or #body>chunk or a.bytes+#body>4*maxPack or t.bytes+#body>maxPack then
            failed(t);return
        end
        t.bytes,a.bytes=t.bytes+#body,a.bytes+#body
        if not r.mediaNet.peerWrite(t.pending.cache,body,item.film,kind=="F") then failed(t);return end
        if kind=="F" then t.waiting=true
        elseif not send(r,t,"A") then failed(t) end
    else failed(t) end
    t.last=os.time()
end

local function receiveTick(r,a,seat)
    local id=roster(r,seat)
    local peer=owner(r,seat)
    local user=peer and r.socket:identity(peer)
    local t=a.rx[seat]
    if t and (t.id~=id or t.peer~=peer or t.user~=user) then a.rx[seat]=nil;t=nil end
    if not user or not custom(id) then return end
    if not t then
        -- Even if the host owns this ID, never substitute its own files for another sender.
        local multi=r.mode=="host" and next(r.seats,next(r.seats))
        if (r.localCharacters or characters.byId)[id] and not multi then return end
        if a.starts>=32 or a.bytes>=4*maxPack then return end
        a.serial,a.starts=a.serial+1,a.starts+1
        t={id=id,seat=seat,peer=peer,user=user,tag=tostring(a.serial),last=os.time(),bytes=0}
        a.rx[seat]=t
        if not send(r,t,"Q") then failed(t) end
    elseif not t.failed and not t.role then
        if os.time()-t.last>45 then failed(t);return end
        if t.waiting then
            local result=r.mediaNet.peerPoll(t.pending.cache)
            if result==nil then return end
            local item=t.files[t.index]
            if not result or item.film and result.hash~=item.source then failed(t);return end
            item.hash,item.ms,item.fit,item.chroma=result.hash,result.ms,result.fit,result.chroma
            send(r,t,"N")
            t.index,t.waiting,t.last=t.index+1,nil,os.time()
            if not t.files[t.index] then
                t.role,t.pending=t.pending,nil
                if r.timingLog then r.timingLog("Steam portrait ready: seat "..seat) end
            end
        end
    end
end

local function transmit(r,t)
    local role=source(r,t.seat,t.id)
    if not role then
        local upstream=r.art.rx[t.seat]
        if r.mode=="host" and upstream and upstream.pending and not upstream.failed and
            os.time()-t.last>=10 and send(r,t,"W") then t.last=os.time() end
        return
    end
    if not t.files then
        local desc,files=describe(role)
        if not send(r,t,"M",desc) then return end
        t.files,t.index,t.credit,t.bytes=files,1,window,0
    end
    if t.waiting or t.credit<=0 then return end
    if not t.file then
        local item=t.files[t.index]
        t.file=io.open(lib.path(role.root,item,item.ms>0),"rb")
        if not t.file then failed(t);return end
        t.left=t.file:seek("end")
        if not t.left or t.left<12 or t.left+t.bytes>maxPack or not t.file:seek("set") then failed(t);return end
    end
    local size=math.min(chunk,t.left)
    local data=t.buffer or t.file:read(size)
    if not data or #data~=size then failed(t);return end
    if not send(r,t,size==t.left and "F" or "C",data) then t.buffer=data;return end
    t.buffer,t.credit,t.left,t.last,t.bytes=nil,t.credit-1,t.left-size,os.time(),t.bytes+size
    if t.left==0 then reset(t);t.waiting=true end
end
function sync.tick(r)
    if not active(r) then sync.clear(r);return end
    local a=state(r)
    for seat=1,4 do receiveTick(r,a,seat) end
    for key,t in pairs(a.tx) do
        if not accepted(r,t.peer) or r.socket:identity(t.peer)~=t.user or roster(r,t.seat)~=t.id then
            reset(t);a.tx[key]=nil
        elseif not t.failed then
            if os.time()-t.last>45 then failed(t)
            else transmit(r,t) end
        end
    end
end
return sync
