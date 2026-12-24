local folder = ...
package.path=folder.."/?.lua;"..package.path
local bar, directory=require("tavern"),require("directory")
local queue, response, token={},nil,0
local hints={}
local net={
    directorySend=function(host,data) queue[#queue+1]=data; return true end,
    directoryPoll=function()
        if response then local r=response; response=nil; return table.unpack(r) end
    end,
    pingLocation=function(loc)
        if not loc then return "self" end
        return ({slow=220,near=23})[loc]
    end,
    randomToken=function(big) token=token+1; return string.rep(tostring(token),big and 64 or 32) end
}
local d=directory.new(net,"example.invalid")
local r={mode="host",seat=1,seats={},gameMode="party",code="109775241000000005-ABCDEF0123456789"}
bar.reset(r)
r.listing={ready=true,poll=function() end,publish=function(_,cmd)
    if cmd:match("^NET ") then hints[#hints+1]=cmd else queue[#queue+1]=cmd end
    return true
end}
d:tick(r,false,1)
assert(#queue==0)
assert(not bar.visibility({mode="join",seat=2,code=r.code},true))
assert(bar.visibility(r,true))
d:tick(r,false,2)
assert(not queue[1]:find("ABCDEF",1,true) and queue[1]:match("^PUT"))
local public=r.publicPass
response={204}
d:tick(r,false,3)
d:tick(r,false,26)
assert(#queue==1)
d:tick(r,false,28)
assert(queue[2]:match("^BEAT"))
assert(#hints==1 and hints[1]=="NET self")
assert(bar.visibility(r,false) and r.publicPass==nil)
response={204}
d:tick(r,false,29)
assert(queue[3]:match("^DROP"))
response={204}
d:tick(r,false,30)
assert(#queue==3)
assert(bar.visibility(r,true))
d:tick(r,false,31)
assert(public~=r.publicPass)
r.match=true
r.view={players={{},{},{},{}}}
response={204}
d:tick(r,false,32)
assert(queue[5]=="PLAY 4" and not r.publicPass and r.posted.playing)
response={204}
d:tick(nil,true,33)
assert(queue[6]:match("^LIST"))
local a,b=("A"):rep(8),("B"):rep(8)
d:complete({op="LIST",pool="A"},200,("b"):rep(24).."\t0\t1\n"..a.."\tdrunk\t3\tBlind\tA\n"..b.."\tdrunkfast\t2\tFast\tA",33,32)
assert(d.rows[1].mode=="drunk" and d.rows[2].mode=="drunkfast")
local page=("f"):rep(24).."\t0\t1\n"..a.."\tparty\t3\tFirst\tA\n"..b.."\tfast\t2\tSecond\tA"
response={200,page,78}
d:tick(nil,true,34)
assert(d.rows[1].ms==78 and d.rows[2].ms==78)
assert(#d.rows==2 and d.rows[2].route=="A")
assert(d:request("QUICK"))
d:tick(nil,true,35)
response={200,page}
d:tick(nil,true,36)
assert(queue[#queue]=="OPEN\t"..a.."\tA")
response={404}
d:tick(nil,true,37)
assert(queue[#queue]=="OPEN\t"..b.."\tA")
d:cancel()
response={200,"109775241000000001-"..a}
d:tick(nil,false,38)
assert(not d.joinCode)
d:switch()
d:tick(nil,true,39)
assert(d.pool=="S" and not d.rows[1] and queue[#queue]:match("S$"))
response={200,page}
d:tick(nil,true,40)
assert(#d.rows==0 and not d.joinCode and d.nextRead>40)
response=nil
local casual=("c"):rep(24).."\t0\t1\n"..a.."\tparty\t3\tCoffee\tS\n"..b.."\tfast\t2\tTea\tC"
local function sent(text) assert(queue[#queue]==text,queue[#queue]) end
assert(d:request("QUICK")); d:tick(nil,true,41); sent("QUICK\t0\tQD-\tS")
response={200,casual};d:tick(nil,true,42);sent("OPEN\t"..a.."\tS")
response={404};d:tick(nil,true,43);sent("OPEN\t"..b.."\tS")
local relay="C20-"..("B"):rep(40)
response={200,relay};d:tick(nil,true,44);assert(d.joinCode==relay)
d:switch();d:tick(nil,true,45);sent("LIST\t0\tQGD-\tA")
-- A click while an automatic LIST is in flight must not disappear.
assert(d:request("QUICK"));response={200,page};d:tick(nil,true,46);sent("QUICK\t0\tQD-\tA")
response={200,page};d:tick(nil,true,47);sent("OPEN\t"..a.."\tA")
local authority="A20-"..("A"):rep(40)
-- A late OPEN from the old pool cannot join a room or continue the fallback list.
d:switch();assert(d:request("QUICK"));response={200,authority};d:tick(nil,true,48)
sent("QUICK\t0\tQD-\tS");assert(not d.joinCode and not d.candidates)
response={200,casual};d:tick(nil,true,49);sent("OPEN\t"..a.."\tS")
response={200,authority};d:tick(nil,true,50);assert(not d.joinCode and not d.candidates)
d:switch();assert(d:request("QUICK"));d:tick(nil,true,51);sent("QUICK\t0\tQD-\tA")
response={200,page};d:tick(nil,true,52);sent("OPEN\t"..a.."\tA")
response={200,authority};d:tick(nil,true,53);assert(d.joinCode==authority)
d:switch();assert(d:request("QUICK"));d:tick(nil,true,54);sent("QUICK\t0\tQD-\tS")
response={200,casual};d:tick(nil,true,55);sent("OPEN\t"..a.."\tS")
local steam="109775241000000001-"..("A"):rep(16)
response={200,steam};d:tick(nil,true,56);assert(d.joinCode==steam)
print("QUICK uses current pool for public, Steam and relay, ignores old pool and wrong OPEN")
local quickDir=directory.new(net,"example.invalid")
local function ask(reply)
    assert(quickDir:request("QUICK"))
    quickDir:tick(nil,true,1)
    response=reply;quickDir:tick(nil,true,2)
end
local empty=("f"):rep(24).."\t0\t1"
ask({200,empty});assert(quickDir.createQuick)
quickDir:cancel();assert(not quickDir.createQuick)
ask({429,""});assert(not quickDir.createQuick)
ask({200,empty.."\n"..a.."\tparty\t3\t普通房\tA\n"..b.."\tparty\t1\t快速房间\ta"})
sent("OPEN\t"..b.."\tA")
quickDir:cancel();response={404};quickDir:tick(nil,false,3)
ask({200,empty.."\n"..b.."\tparty\t1\t快速房间\ta"})
sent("OPEN\t"..b.."\tA")
response={404};quickDir:tick(nil,true,3);assert(quickDir.createQuick)
quickDir:cancel()
ask({200,page})
response={200,authority};quickDir:tick(nil,true,4)
assert(quickDir.joinCode==authority)
quickDir.joinCode=nil;quickDir.joining=true
quickDir:tick({mode="idle"},true,5);sent("OPEN\t"..b.."\tA")
quickDir:cancel();response={404};quickDir:tick(nil,false,6);assert(not quickDir.createQuick)
quickDir.retryQuick,quickDir.joining=true,true
quickDir:tick({mode="idle"},true,7);sent("QUICK\t0\tQD-\tA")
quickDir:cancel();response={200,empty};quickDir:tick(nil,false,8);assert(not quickDir.createQuick)
local latency=directory.new(net,"example.invalid")
latency:switch();latency:tick(nil,true,1);sent("LIST\t0\tQPGDU-\tS")
response={200,casual:gsub("\tS\n","\tS\tnear\n").."\t41",26}
latency:tick(nil,true,2)
assert(latency.rows[1].ms==23 and latency.rows[2].ms==67)
latency:tick(nil,true,18);sent("LIST\t0\tQPGDU"..("c"):rep(24).."\tS")
response={204,"",34};latency:tick(nil,true,19)
assert(latency.rows[1].ms==23 and latency.rows[2].ms==75)
latency:tick(nil,true,35);response={200,casual,19};latency:tick(nil,true,36)
assert(not latency.rows[1].ms and not latency.rows[2].ms)
latency:switch();latency:tick(nil,true,37);response={200,page,31};latency:tick(nil,true,38)
assert(latency.rows[1].ms==31)
latency:tick(nil,true,55);response={204,"",58};latency:tick(nil,true,56);assert(latency.rows[2].ms==58)
print("Row latency: server response, Steam estimate, two relay legs, unknown, cached list refresh passed")
local cold=directory.new(net,"example.invalid")
cold:tick(nil,true,1)
response={200,page,310,true};cold:tick(nil,true,2)
assert(not cold.rows[1].ms and cold.nextRead==4)
cold:tick(nil,true,3);assert(not cold.pending)
cold:tick(nil,true,4);sent("LIST\t0\tQGD"..("f"):rep(24).."\tA")
response={204,"",63,false};cold:tick(nil,true,5)
assert(cold.rows[1].ms==63 and cold.nextRead==20)
cold:switch();cold:tick(nil,true,6)
response={200,casual:gsub("\tS\n","\tS\tnear\n").."\t41",310,true}
cold:tick(nil,true,7)
assert(cold.rows[1].ms==23 and not cold.rows[2].ms and cold.nextRead==9)
cold:tick(nil,true,9);response={204,"",62,false};cold:tick(nil,true,10)
assert(cold.rows[1].ms==23 and cold.rows[2].ms==103)
print("Cold connection passed: exclude startup, keep Steam estimate, recheck server and relay in 2 seconds")
local out={}
local host={mode="host",seat=1,seats={[12]=2},portraits={"fam","a01"},names={"a","b"},
    socket={send=function(_,peer,data) out[#out+1]=data; return true end}}
bar.reset(host)
host.story="private"
host.drinks=999
bar.input(host,12,"W 999999 0 0",1)
assert(not host.walkers[2])
bar.input(host,12,"W -120 60 96",1)
bar.tick(host,1,function() return "41" end)
assert(#out==2 and not table.concat(out):find("private") and not table.concat(out):find("999"))
assert(out[2]:find(" 2:-120:60:96",1,true))
bar.tick(host,1.2,function() return "41" end)
assert(#out==2)
bar.input(host,12,"W 10 12 13",1.21)
bar.tick(host,1.33,function() return "41" end)
assert(#out==3 and not out[3]:find("1:",1,true) and out[3]:find("2:10:12:13",1,true))
print("Room authority, rotation, heartbeat, quick sort, cancellation, bounds, idle and private fields passed")

local games=directory.new(net,"example.invalid")
local gamePage=("a"):rep(24).."\t0\t1\n"..a.."\tparty\t4\tFull\ta!\n"..b.."\tfast\t2\tBusy\tA!"
games:complete({op="LIST",pool="A"},200,gamePage,11,34)
assert(#games.rows==2 and games.rows[1].playing and games.rows[1].quick and games.rows[1].count==4)
assert(not games:request("OPEN",a) and not games:request("OPEN",b))
games:complete({op="QUICK",pool="A"},200,gamePage,12,35)
assert(games.createQuick and not games.wanted)
games:switch()
games:complete({op="LIST",pool="S"},200,("e"):rep(24).."\t0\t1\n"..a.."\tparty\t3\tTest\tC!\t47",13,33)
assert(games.rows[1].playing and games.rows[1].ms==80)
games:publish(r,60)
assert(queue[#queue]=="PLAY 4" and not r.publicPass)
r.match,r.view=nil,nil
games:publish(r,61)
assert(queue[#queue]:match("^BEAT 1 ") and r.publicPass and not r.posted.playing)
print("Running tables: visible, no OPEN or QUICK, Steam renewal and return to tavern passed")

-- Exercise real cloud.lua authentication + registration with controlled server responses.
do
    local opens,logs=0,{}
    local dir=directory.new(net,"example.invalid",function(msg) logs[#logs+1]=msg end)
    local function steamRoom(mode)
        return {seats={},gameMode=mode,code=r.code,public=true,roomName="123",portrait="fam",
            config={directory="example.invalid"},device=("a"):rep(64),random=net.randomToken,
            wire=function() return ("b"):rep(64) end,
            relayOpen=function()
                opens=opens+1
                local reply=opens==2 or opens==3
                local events={"T "..("a"):rep(64).." "..os.time(),
                    reply and "E429" or "H S20-"..("c"):rep(40).." "..("d"):rep(32)}
                local closed=false
                return {send=function() return true end,close=function() closed=true end,
                    poll=function() if closed then return false end;return table.remove(events,1) end}
            end}
    end
    local party=steamRoom("party")
    dir:publish(party,100)
    assert(party.posted and opens==1)
    party.listing:close()
    local duel=steamRoom("duel")
    dir:publish(duel,110)
    assert(opens==1 and not duel.listing)
    dir:publish(duel,111)
    assert(opens==2 and duel.listRetry==123 and logs[1]:find("E429"))
    dir:publish(duel,122)
    assert(opens==2)
    dir:publish(duel,123)
    assert(opens==3 and duel.listRetry==423)
    dir:publish(duel,423)
    assert(opens==4 and duel.posted and not dir.hostMessage and not duel.listLimited)
    duel.listing:disconnect()
    dir:publish(duel,424)
    assert(duel.listRetry==484 and logs[3]:find("connection"))
    print("Steam directory: party to duel cooldown, E429 backoff, recovery and disconnect passed")
end
