-- E20 invitations include 128 secret bits after the C20 routing code. Never submit the
-- suffix to the directory or the relay. Each guest initiates a separate ordered stream.
local private={}
local function bytes(hex)
    return (hex:gsub("%x%x",function(pair) return string.char(tonumber(pair,16)) end))
end
function private.new(net,routeKey,secret,isHost)
    if #secret~=32 or #routeKey~=40 then return end
    local context="jiugui-v20-private/"..routeKey.."/"
    local sessions,used={},{}
    local function begin(peer,prefix)
        if used[prefix] then return end
        local function key(role) return net.wire(0,secret,context..role..prefix) end
        local state={prefix=prefix,tx=0,rx=0,out=key(isHost and "host" or "guest"),input=key(isHost and "guest" or "host")}
        if not state.out or not state.input then return end
        sessions[peer],used[prefix]=state,true
        return state
    end
    local box={}
    if not isHost then
        local rnd=net.random()
        if not rnd or not begin(1,bytes(rnd)) then return end
    end
    function box:encode(peer,data)
        local s=sessions[peer]
        if not s then return end
        s.tx=s.tx+1
        local payload=net.wire(5,s.out,s.prefix..string.pack(">I8",s.tx)..data)
        return payload and ("Z"..payload)
    end
    function box:decode(peer,frame)
        if #frame<42 or frame:sub(1,1)~="Z" then return end
        local prefix=frame:sub(2,17)
        local counter=string.unpack(">I8",frame,18)
        local s=sessions[peer]
        if not s and isHost and counter==1 then s=begin(peer,prefix) end
        if not s or s.prefix~=prefix or s.rx+1~=counter then return end
        local data=net.wire(6,s.input,frame:sub(2))
        if not data then return end
        s.rx=counter
        return data
    end
    function box:drop(peer) sessions[peer]=nil end
    return box
end
return private
