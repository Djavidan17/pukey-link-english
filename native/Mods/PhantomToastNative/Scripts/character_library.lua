-- Local media only. A remote ID can select an installed set, never a file.
local characters=require("character_animations")
local lib={slots=characters.slots,names={"Idle","Cheers","Normal Drink","Strong Drink","Knocked Out","Overkill","Eliminated"}}
local function validHash(s)
    return type(s)=="string" and #s==64 and s:match("^[a-f0-9]+$")
end
local function exists(path)
    local f=io.open(path,"rb")
    if not f then return false end
    local len=f:seek("end")
    f:close()
    return len and len>0
end
function lib.path(root,item,video)
    assert(validHash(item.hash))
    return root.."\\Characters\\"..item.hash..(video and ".mp4" or ".png")
end
function lib.name(text)
    local name=text:match("^%s*(.-)%s*$")
    if not name or name:find("[%c<>]") or not name:gsub("　",""):find("%S") or (utf8.len(name) or 99)>16 then
        return nil,"Enter a character name of 1–16 characters"
    end
    return name
end
function lib.bounds(fit)
    if type(fit)~="string" or #fit>23 then return end
    local a,b,c,d=fit:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return end
    a,b,c,d=tonumber(a),tonumber(b),tonumber(c),tonumber(d)
    if c>10000 or d>10000 or c-a<=200 or d-b<=200 then return end
    return {x=(a+c)/20000,top=b/10000,w=(c-a)/10000,h=(d-b)/10000}
end
local function prepare(root,net,text,slots)
    local name,why=lib.name(text)
    if not name then return nil,why end
    local parts,clips,identity={},{},{}
    for i,key in ipairs(lib.slots) do
        local group,hashes,seen,ids={},{},{},{}
        for _,item in ipairs(slots[key] or {}) do
            if not validHash(item.hash) or math.type(item.ms)~="integer" or item.ms<0 or item.ms>6000 then
                return nil,"Invalid media, or animation longer than 6 seconds"
            end
            if not seen[item.hash] then
                if not exists(lib.path(root,item)) or item.ms>0 and not exists(lib.path(root,item,true)) then
                    return nil,lib.names[i]..": media missing. Please add it again"
                end
                seen[item.hash]=true
                local fit=item.fit or "0.0.10000.10000"
                if not lib.bounds(fit) then return nil,"Invalid character display bounds" end
                group[#group+1]={hash=item.hash,ms=item.ms,chroma=item.chroma==true,fit=fit}
            end
        end
        if #group==0 then return nil,"Add media for "..lib.names[i] end
        if #group>32 then return nil,"Up to 32 media files per state" end
        table.sort(group,function(a,b) return a.hash<b.hash end)
        for _,item in ipairs(group) do
            hashes[#hashes+1]=item.hash..":"..item.ms..(item.chroma and "g" or "").."@"..item.fit
            ids[#ids+1]=item.hash
        end
        identity[i]=table.concat(ids,",")
        parts[i]=table.concat(hashes,",")
        clips[key]=group
    end
    local canonical=table.concat(parts,"|")
    local signature=net.wire(0,"character-v1",table.concat(identity,"|"))
    if not validHash(signature) then return nil,"Can't save the character right now" end
    local id="u"..signature:sub(1,23)
    return {id=id,name=name,clips=clips,imported=true,root=root,line=id.."\t"..name.."\t"..canonical}
end
local function install(role)
    local old=characters.byId[role.id]
    if old then
        if not old.imported then return end
        old.name,old.line,old.clips=role.name,role.line,role.clips
        role=old
    else
        characters.list[#characters.list+1]=role
        characters.byId[role.id]=role
    end
    require("portraits").register(role)
    return role
end
local function decode(root,net,line)
    local id,name,canonical=line:match("^([a-z0-9]+)\t([^\t]+)\t(.+)$")
    if not id or #line>24576 then return end
    local slots,i={},0
    for field in canonical:gmatch("[^|]+") do
        i=i+1
        local key=lib.slots[i]
        if not key then return end
        slots[key]={}
        for token in field:gmatch("[^,]+") do
            local hash,ms,flag,fit=token:match("^([0-9a-f]+):(%d+)(g?)@([%d.]+)$")
            if not hash then return end
            table.insert(slots[key],{hash=hash,ms=tonumber(ms),chroma=flag=="g",fit=fit})
        end
    end
    local role=prepare(root,net,name,slots)
    if role and role.line==line then return role end
end
function lib.load(root,net)
    local f=io.open(root.."\\Characters\\roles.txt","rb")
    if not f then return 0 end
    local n=0
    for line in f:lines() do
        local role=decode(root,net,line)
        if role and install(role) then n=n+1 end
    end
    f:close()
    return n
end
function lib.submit(root,net,name,slots)
    local role,err=prepare(root,net,name,slots)
    if not role then return nil,err end
    local old=characters.byId[role.id]
    if old and not old.imported then return nil,"Character ID conflict" end
    local lines={}
    for _,other in ipairs(characters.list) do
        if other.imported and other.id~=role.id then lines[#lines+1]=other.line end
    end
    lines[#lines+1]=role.line
    if not net.characterSave(table.concat(lines,"\n").."\n") then return nil,"Save failed. Check the local character folder" end
    return install(role)
end
-- Only remove files created by this edit and never submitted. A shared
-- hash can be referenced by any number of saved characters.
function lib.discard(root,draft)
    for _,role in ipairs(characters.list) do
        if role.imported then
            for _,group in pairs(role.clips) do
                for _,item in ipairs(group) do draft[item.hash]=nil end
            end
        end
    end
    for _,item in pairs(draft) do
        if item.fresh and validHash(item.hash) then
            os.remove(lib.path(root,item))
            if item.ms>0 then os.remove(lib.path(root,item,true)) end
        end
    end
end
-- Pick once per activation, independently of the gameplay RNG. A fresh
-- room key, shared player ID and outcome give all viewers the same variant.
function lib.choose(role,key,seed)
    local group=role.clips[key]
    if #group==1 then return group[1] end
    local h=2166136261
    local bytes=role.id.."/"..key.."/"..seed
    for i=1,#bytes do h=((h ~ bytes:byte(i))*16777619)&0xffffffff end
    return group[h%#group+1]
end
return lib
