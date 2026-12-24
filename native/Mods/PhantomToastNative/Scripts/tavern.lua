-- The host (or public room service) grants one drink at a time. Personal
-- scores, choices and story progress never travel with the shared counter.
-- Waiting rooms share one fixed threshold, independent of solo progression.
local bar = {famLimit=4}
local function spawn(seat)
    return { x = (seat-2)*90, y = 95, z = 96 }
end
local function bounded(x,y,z)
    return x and y and z and math.abs(x)<=3000 and math.abs(y)<=3000 and math.abs(z)<=1200
end
function bar.reset(r)
    r.fam,r.lastFam,r.sentLimit=nil,nil,nil
    r.walkers, r.walkRate, r.lastPositions, r.lastRoster = {}, {}, nil, nil
    r.sentWalk, r.nextWalk, r.nextBroadcast = nil, 0, 0
    r.public, r.publicPass, r.share, r.roomName = false, nil, nil, "Guest's Tavern"
    r.wantPublic,r.roomType=nil,nil
end
local function encodeFam(f)
    local wire=("SIP %s %d %d %d"):format(f.phase,f.owner,f.count,f.limit)
    return f.phase=="away" and wire.." "..f.visit or wire
end
local function release(f)
    if f.phase=="away" then f.count=0 end
    f.owner,f.phase=0,"free"
    if f.count>=f.limit then
        f.phase,f.visit="away",(f.visit or 0)+1
    end
end
local function command(r,seat,op)
    local f=r.fam
    if not f then return end
    if op=="take" and f.phase=="free" then
        f.owner,f.phase=seat,"busy"
    elseif f.phase=="away" and f.owner==0 and op=="enter "..f.visit then
        f.owner=seat
    elseif seat==f.owner then
        if op=="count" and f.phase=="busy" then
            f.count,f.phase=f.count+1,"counted"
        elseif op=="end" and (f.phase=="busy" or f.phase=="counted") then
            release(f)
        elseif op=="back" and f.phase=="away" then
            release(f)
        end
    end
end
function bar.depart(r,seat)
    local f=r.fam
    if f and f.owner==seat then release(f) end
end
function bar.prepare(r)
    if r.seat~=1 then return end
    if r.authority then
        -- Wait for the server's capability announcement before sending new commands.
        if r.fam and r.fam.limit==0 and not r.sentLimit then
            r.sentLimit=r.socket:send(1,"SIP limit "..bar.famLimit)
        end
    elseif not r.fam then
        r.fam={owner=0,count=0,limit=bar.famLimit,phase="free"}
    end
end
function bar.sip(r,op)
    if not r.fam or r.fam.limit==0 or r.match or r.view then return false end
    if op=="enter" then
        if r.fam.phase~="away" or r.fam.owner~=0 or not r.fam.visit then return false end
        op="enter "..r.fam.visit
    end
    if r.authority or r.mode=="join" then
        return r.socket:send(r.hostPeer,"SIP "..op)
    end
    command(r,r.seat,op)
    return true
end
function bar.service(r,peer,data)
    local seat=r.seats[peer]
    if not seat or not r.fam then return end
    command(r,seat,data:sub(5))
    -- A rejected racing request also needs a reply.
    if data=="SIP take" or data:sub(1,10)=="SIP enter " then
        r.socket:send(peer,encodeFam(r.fam))
        r.lastFam=nil
    end
end
function bar.snapshot(r,data)
    if r.view then return end
    local phase,owner,count,limit,visit=data:match("^SIP (%a+) ([0-4]) (%d+) (%d+) ?(%d*)$")
    if phase~="free" and phase~="busy" and phase~="counted" and phase~="away" then return end
    owner,count,limit=tonumber(owner),tonumber(count),tonumber(limit)
    if limit>999 or count>limit then return end
    if phase=="away" then
        if count~=limit or #visit>10 or not tonumber(visit) or tonumber(visit)<1 then return end
    elseif visit~="" or (phase=="free")~=(owner==0) then return end
    r.fam={phase=phase,owner=owner,count=count,limit=limit,visit=tonumber(visit)}
end
function bar.visibility(r, public)
    if r.roomType or r.encrypted or r.mode ~= "host" or r.view or r.match or not r.seat or not (r.code or r.relayCode) then return false end
    if r.public ~= public then
        r.public, r.publicPass, r.wantPublic = public, nil, public
    end
    return true
end
function bar.walk(r,x,y,z)
    if not r.seat or r.view or r.match or not bounded(x,y,z) then return end
    r.walkers[r.seat] = {x=math.floor(x),y=math.floor(y),z=math.floor(z)}
end
function bar.input(r, peer, data, now)
    local seat = r.seats[peer]
    if not seat or #data > 22 or now < (r.walkRate[seat] or 0) then return end
    local x,y,z = data:match("^W (%-?%d+) (%-?%d+) (%-?%d+)$")
    x,y,z = tonumber(x), tonumber(y), tonumber(z)
    if not bounded(x,y,z) then return end
    r.walkRate[seat] = now + 0.04
    r.walkers[seat] = { x=x, y=y, z=z }
end
function bar.receive(r,data,decode,valid)
    if not r.seat or r.view or #data > 1500 then return end
    if data:sub(1,2) == "W " then
        for seat,x,y,z in data:gmatch(" ([1-4]):(%-?%d+):(%-?%d+):(%-?%d+)") do
            seat,x,y,z = tonumber(seat), tonumber(x), tonumber(y),tonumber(z)
            if seat ~= r.seat and r.portraits[seat] and bounded(x,y,z) then r.walkers[seat]={x=x,y=y,z=z} end
        end
        return
    end
    local public,name,list = data:match("^BAR ([01]) (%x+) (.+)$")
    if not list then return end
    local faces, names = {}, {}
    for seat,face,nick in list:gmatch("([1-4]):([a-z%d]+):([%x%-]+)") do
        seat = tonumber(seat)
        if not valid(face) or faces[seat] then return end
        names[seat], faces[seat] = decode(nick),face
    end
    if not faces[1] or not faces[r.seat] then return end
    r.portraits,r.names,r.public,r.roomName = faces,names,public=="1",decode(name) or "Tavern"
    for i=1,4 do
        if not faces[i] then r.walkers[i]=nil end
    end
end
function bar.tick(r,now,encode)
    if not r.seat or r.view or r.match or r.leavingUntil then return end
    r.walkers[r.seat] = r.walkers[r.seat] or spawn(r.seat)
    if r.mode == "join" or r.authority then
        local p = r.walkers[r.seat]
        if now >= r.nextWalk then
            local wire = ("W %d %d %d"):format(p.x,p.y,p.z)
            if wire ~= r.sentWalk and r.socket:send(r.hostPeer,wire) then r.sentWalk = wire end
            r.nextWalk = now + 0.08
        end
        return
    end
    if now < r.nextBroadcast then return end
    -- A relay host fans out up to three reliable messages per update.
    r.nextBroadcast = now + (r.relayCode and 0.17 or 0.065)
    local meta = {"BAR",r.public and "1" or "0",encode(r.roomName)}
    local moves = {"W"}
    local positions={}
    local changedRoster=r.lastRoster==nil
    for i=1,4 do if (r.lastPositions and r.lastPositions[i]~=nil)~=(r.portraits[i]~=nil) then changedRoster=true end end
    for i=1,4 do
        if r.portraits[i] then
            r.walkers[i] = r.walkers[i] or spawn(i)
            local p = r.walkers[i]
            meta[#meta+1] = ("%d:%s:%s"):format(i,r.portraits[i],encode(r.names[i]))
            positions[i] = ("%d:%d:%d:%d"):format(i,p.x,p.y,p.z)
            if changedRoster or not r.lastPositions or r.lastPositions[i]~=positions[i] then moves[#moves+1]=positions[i] end
        end
    end
    local roster,pos = table.concat(meta," "),table.concat(moves," ")
    local changed = r.lastRoster ~= roster
    local fam=r.fam and encodeFam(r.fam)
    local success = true
    for peer in pairs(r.seats) do
        if changed and not r.socket:send(peer,roster) then success=false end
        if fam and (changed or fam~=r.lastFam) and not r.socket:send(peer,fam) then success=false end
        if (#moves>1) and not r.socket:send(peer,pos) then success=false end
    end
    if success then r.lastRoster,r.lastPositions,r.lastFam = roster,positions,fam end
end
return bar
