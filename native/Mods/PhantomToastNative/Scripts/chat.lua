-- Ephemeral room events. T = chat, S = chat sticker, R = world reaction.
-- The sender transmits no seat, filename, player name or duration.
local M={}
M.names={"Cheers","Bow","Drink","Victory","Collapse","Raise a Glass","Cheers","Peek","Ecstasy","Hold Hands","Self-Pollution","Darling Died"}
function M.valid(body)
    if type(body)~="string" or #body>242 then return false end
    local kind,value=body:match("^([TSR]) (.+)$")
    if not kind then return false end
    if kind~="T" then return value:match("^[1-9]$")~=nil or value:match("^1[0-2]$")~=nil end
    local len=utf8.len(value)
    if not len or len>60 or not value:find("%S") then return false end
    for _,c in utf8.codes(value) do
        if c<32 or (c>=127 and c<=159) or (c>=0x2028 and c<=0x202E) or
            (c>=0x2066 and c<=0x2069) then return false end
    end
    return true
end
local function state(r)
    if not r.chat then r.chat={history={},reactions={},limits={},serial=0} end
    return r.chat
end
M.state=state
local function append(r,id,body)
    local s=state(r)
    local kind,v=body:sub(1,1),body:sub(3)
    local icon=kind~="T" and tonumber(v) or nil
    local name=r.names[id]
    if not name and r.view then
        for _,p in ipairs(r.view.players) do if p.id==id then name=p.name end end
    end
    local e={seat=id,name=id==r.seat and "Me" or name or ("Guest "..id),time=os.clock(),
        icon=icon,text=icon and M.names[icon] or v}
    if kind=="R" then s.reactions[id]=e;return end
    s.serial=s.serial+1
    e.index=s.serial
    s.history[#s.history+1]=e
    if #s.history>100 then table.remove(s.history,1) end
end
local function allow(s,id)
    local now=os.clock()
    local t=s.limits[id] or {credit=3,at=now}
    t.credit=math.min(3,t.credit+now-t.at)
    t.at=now
    s.limits[id]=t
    if t.credit<1 then return false end
    t.credit=t.credit-1
    return true
end
function M.forward(r,id,body)
    if not id or not M.valid(body) or not allow(state(r),id) then return false end
    append(r,id,body)
    for peer in pairs(r.seats) do r.socket:send(peer,"SAY "..id.." "..body) end
    return true
end
function M.receive(r,data)
    if data=="CHAT1" then r.chatReady=true;return true end
    if data:sub(1,4)~="SAY " then return false end
    if r.seat and #data<=248 then
        local id,body=data:match("^SAY ([1-4]) (.+)$")
        if id and M.valid(body) and allow(state(r),"in"..id) then append(r,tonumber(id),body) end
    end
    return true
end
function M.send(r,kind,value)
    local body=kind.." "..tostring(value)
    if not r.seat or r.leavingUntil or r.reconnecting then return false,"Not connected yet" end
    if not M.valid(body) then return false,"Enter 1–60 visible characters" end
    if r.mode=="host" and not r.authority then
        if M.forward(r,r.seat,body) then return true end
    elseif not r.chatReady then
        return false,"The host or server doesn't have chat enabled"
    elseif allow(state(r),"out") then
        if r.socket:send(r.hostPeer,"SAY "..body) then return true end
        return false,"Couldn't send. Try again shortly"
    end
    return false,"Sending too fast. Try again shortly"
end
return M
