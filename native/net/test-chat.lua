-- Run directly on loopback or via cloud/smoke.mjs test-chat server|steam.
local dll,protocol,rules,port,route=...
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
local chat=require("chat")
local c=add()
pump(function()
    for _,r in ipairs(clients) do
        if (r~=h or r.authority) and not r.chatReady then return false end
    end
    return rooms.playerCount(h)==4
end)
for _,bad in ipairs({"R 13","S 0","R 01","T ","T x\ny","T "..string.char(255),"T "..("字"):rep(61),"1 T fake"}) do
    assert(not chat.valid(bad),bad)
end
assert(a.socket:send(a.hostPeer,"SAY 1 T forged"))
assert(chat.send(a,"T","碰杯！hello 🍷"))
pump(function()
    for _,r in ipairs(clients) do
        local e=chat.state(r).history[1]
        if not e then return false end
        assert(e.seat==a.seat and e.text=="碰杯！hello 🍷")
    end
    return true
end)
assert(chat.send(b,"R",4))
pump(function()
    for _,r in ipairs(clients) do
        local e=r.chat.reactions[b.seat]
        if not e then return false end
        assert(e.icon==4)
    end
    return true
end)
assert(rooms.beginMatch(h,rules,{}))
pump(function() for _,r in ipairs(clients) do if not r.view then return false end end return true end)
local v=h.view.version
assert(chat.send(c,"S",12))
assert(chat.send(h,"R",7))
pump(function()
    for _,r in ipairs(clients) do
        if not r.chat.history[2] or not r.chat.reactions[1] then return false end
        assert(r.chat.history[2].icon==12 and r.chat.reactions[1].icon==7 and r.view.version==v)
    end
    return true
end)
for _,r in ipairs(clients) do rooms.leave(r);assert(not r.chat and not r.chatReady) end
print("4 seats: tavern, chat, spoof rejection, reactions, match, cleanup passed")
