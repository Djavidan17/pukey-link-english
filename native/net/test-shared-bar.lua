-- Run directly on loopback or via cloud/smoke.mjs test-shared-bar server|steam.
local dll,protocol,_,port,route=...
package.path=protocol:match("^(.*[/\\])").."?.lua;"..package.path
local rooms,bar=require("rooms"),require("tavern")
local clients={}
local net=assert(package.loadlib(dll,"luaopen_phantomnet"))()
local cfg={key="123456789ABCDEF0",address="127.0.0.1",bind="127.0.0.1",port=0,
    transport=port and route or "lan",directory=port and "127.0.0.1"}
local function pump(untilReady)
    local deadline=os.clock()+7
    repeat
        for _,c in ipairs(clients) do
            rooms.step(c)
            assert(c.mode~="idle",c.status)
        end
        if untilReady() then return end
    until os.clock()>deadline
    for _,c in ipairs(clients) do
        local f=c.fam or {}
        print(c.seat,c.status,f.owner,f.phase,f.count,f.limit)
    end
    error("tavern synchronization timeout")
end
local function add()
    local c=assert(rooms.create(dll))
    local id=#clients+1
    clients[id]=c
    c.device=net.randomToken(true)
    c.persona=function() return "Test "..id end
    c.relayOpen=function() return net.relayOpen("127.0.0.1",assert(tonumber(port))) end
    c.steamFactory=function() return {host=function() return false end,pollLobby=function()end,receive=function()end} end
    assert(rooms.start(c,id==1 and "host" or "join",cfg,"party","fam",id>1 and clients[1].relayCode or nil))
    pump(function() return c.seat and not c.awaitRoster end)
    if id==1 and not port then cfg.port=c.port end
    return c
end
local h=add()
pump(function() bar.prepare(h);return h.fam and h.fam.limit==4 end)
local a,b=add(),add()
local function state(phase,n,count)
    pump(function()
        for _,c in ipairs(clients) do
            local f=c.fam
            if not f or f.limit~=4 or f.phase~=phase or f.owner~=n or f.count~=count then return false end
        end
        return true
    end)
end
state("free",0,0)
assert(bar.sip(a,"take") and bar.sip(b,"take"))
pump(function() return h.fam.owner~=0 end)
local who=h.fam.owner
assert(who==2 or who==3)
state("busy",who,0)
local first,other=clients[who],clients[5-who]
assert(bar.sip(other,"count") and bar.sip(other,"end"))
assert(bar.sip(first,"count") and bar.sip(first,"count"))
state("counted",who,1)
assert(bar.sip(first,"end"))
local function drinkToLimit(client,previous)
    for count=previous,3 do
        state("free",0,count)
        assert(bar.sip(client,"take"))
        state("busy",client.seat,count)
        -- Model a short drink instead of sending four full visits in one burst.
        local ready=os.clock()+.15
        pump(function() return os.clock()>=ready end)
        assert(bar.sip(client,"count") and bar.sip(client,"end"))
    end
    state("away",0,4)
end
drinkToLimit(other,1)
assert(bar.sip(other,"back") and bar.sip(first,"take"))
local fourth=add()
state("away",0,4)
assert(fourth.fam.visit==1)
-- Two seats race without processing any replies. Neither drank the last glass.
assert(bar.sip(first,"enter") and bar.sip(fourth,"enter"))
pump(function() return h.fam.owner~=0 end)
local winner=h.fam.owner
assert(winner==first.seat or winner==4)
state("away",winner,4)
assert(not bar.sip(clients[winner],"enter"))
assert(bar.sip(other,"back") and bar.sip(h,"back"))
local start=os.clock()
for frame=1,8 do
    for n,c in ipairs(clients) do bar.walk(c,n*35+frame,-100+frame,96) end
    pump(function()
        for _,c in ipairs(clients) do
            for n=1,4 do
                if not c.walkers[n] or c.walkers[n].x~=n*35+frame then return false end
            end
        end
        return true
    end)
end
print(("All four clients saw every position, 8 updates in %.2fs"):format(os.clock()-start))
state("away",winner,4)
assert(bar.sip(clients[winner],"back"))
state("free",0,0)
drinkToLimit(h,0)
assert(h.fam.visit==2)
assert(bar.sip(h,"enter 1"))
assert(bar.sip(fourth,"enter"))
state("away",4,4)
table.remove(clients)
rooms.leave(fourth)
state("free",0,0)
drinkToLimit(h,0)
assert(bar.sip(h,"enter"))
state("away",1,4)
assert(bar.sip(h,"back"))
state("free",0,0)
assert(bar.sip(b,"take"))
state("busy",3,0)
table.remove(clients)
rooms.leave(b)
state("free",0,0)
-- Closing the host during a visit must disband the lobby. A guest leaving
-- during a visit above released the room for the remaining seats instead.
drinkToLimit(h,0)
assert(bar.sip(h,"enter"))
state("away",1,4)
rooms.leave(h)
local deadline=os.clock()+10
repeat rooms.step(a) until a.mode=="idle" or os.clock()>deadline
assert(a.mode=="idle","guest remained in the lobby after host exit")
print("Shared tavern passed: 4 shared drinks per visit, door races, late join, stale visit, movement, guest exit, host disband and disconnect")
