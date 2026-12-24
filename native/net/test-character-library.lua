-- No user profile or game is touched. Hashing uses the production wire library.
local dll, scripts = ...
package.path = scripts.."/?.lua;"..package.path
local net = assert(package.loadlib(dll,"luaopen_phantomnet"))()
local lib = require("character_library")
local rooms = require("rooms")
local root = "TEST_PROFILE"
local files, manifest = {}, root.."\\Characters\\roles.txt"
local function sample(n,ms)
    local item = {hash=("%064x"):format(n),ms=ms}
    files[lib.path(root,item)] = "preview"
    if ms>0 then files[lib.path(root,item,true)] = "movie" end
    return item
end
local realOpen=io.open
io.open=function(path,mode)
    if path:sub(1,#root+1)~=root.."\\" then return realOpen(path,mode) end
    assert(mode=="rb")
    local data=files[path]
    if data then
        return {seek=function() return #data end,close=function() end,
                lines=function() return data:gmatch("[^\n]+") end}
    end
end
local api={wire=net.wire,characterSave=function(text) files[manifest]=text;return true end}
local image,movie=sample(1,0),sample(2,6000)
movie.chroma=true
movie.fit="1700.550.7900.10000"
local slots={}
for _,key in ipairs(lib.slots) do slots[key]={image} end
local function reject(name,expected)
    local role,why=lib.submit(root,api,name,slots)
    assert(not role and why:find(expected,1,true) and not files[manifest],why)
end
reject(" 　","1–16")
reject(("字"):rep(17),"1–16")
for i,key in ipairs(lib.slots) do
    slots[key]=nil
    reject("Demo",lib.names[i])
    slots[key]={image}
end
slots.idle={sample(3,6001)}
reject("Demo","6 seconds")
slots.idle={}
for n=4,36 do slots.idle[#slots.idle+1]=sample(n,0) end
reject("Demo","32")
table.remove(slots.idle)
assert(not lib.submit(root,{wire=net.wire,characterSave=function() return false end},"Demo",slots))
assert(#require("character_animations").list==0)
slots.idle={movie,image,movie}
local role=assert(lib.submit(root,api,"  Demo  ",slots))
assert(#role.id==24 and role.name=="Demo" and #role.clips.idle==2)
assert(role.clips.idle[2].ms==6000 and role.clips.idle[2].chroma)
local id=role.id
slots.idle={image,movie}
assert(lib.submit(root,api,("字"):rep(16),slots).id==id)
assert(#require("character_animations").list==1)
local saved=files[manifest]
local variants={}
for i=1,48 do
    local seed="match/seat/"..i
    local clip=lib.choose(role,"idle",seed)
    assert(clip==lib.choose(role,"idle",seed))
    variants[clip.hash]=true
end
assert(variants[image.hash] and variants[movie.hash])
slots.drink={movie}
assert(lib.submit(root,api,"Another set",slots).id~=id)
local steam={config={transport="steam"}}
local function reload(text)
    files[manifest]=text
    for _,name in ipairs({"character_library","character_animations","portraits","rooms"}) do
        package.loaded[name]=nil
    end
    lib,rooms=require("character_library"),require("rooms")
    return lib.load(root,api)
end
assert(reload(saved)==1)
local loaded=require("character_animations").byId[id]
assert(loaded.line.."\n"==saved and loaded.clips.idle[2].fit==movie.fit)
assert(rooms.displayPortrait(steam,id)==id)
assert(rooms.displayPortrait({config={transport="relay"}},id)==id)
assert(rooms.displayPortrait({authority=true,config={transport="server"}},id)=="fam")
assert(rooms.displayPortrait(steam,"unknown")=="fam")
assert(#require("portraits").available(root,true)==2)
assert(#require("portraits").available(root,false)==1)
assert(reload("invalid"..saved)==0)
files[lib.path(root,movie,true)]=nil
assert(reload(saved)==0 and rooms.displayPortrait(steam,id)=="fam")
files[lib.path(root,movie,true)]="movie"
files[lib.path(root,image)]=nil
assert(reload(saved)==0 and rooms.displayPortrait(steam,id)=="fam")
io.open=realOpen
print("Character library passed: seven slots, names, 6s limit, count, save failure, ID, picks, reload, routing and missing media")
