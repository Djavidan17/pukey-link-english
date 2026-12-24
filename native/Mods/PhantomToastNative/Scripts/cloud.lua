-- Protocol 20. WSS only in production. A is authoritative, C is casual forwarding,
-- S is a directory-only connection alongside Steam's peer transport.
local cloud={host="pukeylink.xyz"}
local function hex(s)
    if not s then return "-" end
    return (s:gsub(".",function(b) return ("%02X"):format(b:byte()) end))
end
local function credential(r)
    if r.device then return r.device end
    local root=os.getenv("PHANTOM_NATIVE_PROFILE")
    if not root then r.device=r.random(true); return r.device end
    local path=root.."\\Jiugui.device"
    local f=io.open(path,"rb")
    if f then
        local b=f:read(4097);f:close()
        local key=b and r.protect(b,true)
        if key and #key==64 and key:match("^%x+$") then r.device=key end
    else
        local key=r.random(true)
        local b=key and r.protect(key)
        if b then
            f=io.open(path,"wb")
            if f then local ok=f:write(b);if f:close() and ok then r.device=key end end
        end
    end
    return r.device
end
function cloud.parse(text)
    if type(text)~="string" then return end
    local private,keypart=text:upper():match("^%s*E20%-(%x+)%-(%x+)%s*$")
    if private and #private==40 and #keypart==32 then return "C","C20-"..private,keypart end
    local route,key=text:upper():match("^%s*([AC])20%-(%x+)%s*$")
    if route and #key==40 then return route,route.."20-"..key end
end
local function nick(r)
    local name=r.persona and r.persona()
    if type(name)~="string" or not utf8.len(name) then return "-" end
    name=name:gsub("[%c<>]"," "):match("^%s*(.-)%s*$")
    -- Keep the longest NEW frame below 512 bytes even with a 20-character room name.
    while #name>68 do name=name:sub(1,utf8.offset(name,-1)-1) end
    return name=="" and "-" or hex(name:sub(1,(utf8.offset(name,33) or #name+1)-1))
end
function cloud.open(r,route,code)
    local device=credential(r)
    if not device then return nil,"Couldn't read this PC's multiplayer credentials." end
    local sock={route=route,code=code,hosting=not code,queue={},nonce=0}
    local wire
    local function write(b)
        if wire and b and wire:send(b) then sock.beat=os.time()+12; return true end
        return nil,"The server connection was lost."
    end
    local function connect()
        if wire then wire:close() end
        wire=r.relayOpen(r.config.directory)
        if not wire then return nil end
        sock.ready,sock.deadline,sock.started,sock.last=nil,os.time()+15,nil,nil
        sock.beat=nil
        return write("AUTH "..device.." "..(r.account or os.getenv("JIUGUI_ACCOUNT") or "-"))
    end
    function sock:close()
        if wire then
            if self.ready then write("LEAVE") end
            wire:close();wire=nil
        end
        self.ready,self.session,self.digest=nil,nil,nil
        self.retry,self.expires,self.cipherKey,self.box,self.last=nil,nil,nil,nil,nil
        self.closed=true
    end
    function sock:disconnect() -- drop without a voluntary LEAVE, also used in the recovery tests
        if wire then wire:close() end
    end
    local function signed(cmd,owner)
        sock.nonce=sock.nonce+1
        local text=("%d %d %s"):format(os.time()+sock.offset,sock.nonce,cmd)
        local mac=r.wire(0,owner and sock.digest or sock.session,owner and (sock.session.." "..text) or text)
        if mac then return write((owner and "!" or "")..mac.." "..text) end
    end
    function sock:latency()
        if wire and wire.latency then return wire:latency() end
    end
    function sock:publish(cmd)
        if self.ready and self.hosting and self.digest then return signed(cmd,true) end
    end
    function sock:send(peer,payload)
        if not self.ready then return nil,"Reconnecting. Try again shortly." end
        if route=="A" then return write(payload) end
        if self.box then
            payload=self.box:encode(peer,payload)
            if not payload then return nil,"The encrypted message is too long or the key has expired." end
        end
        return write(string.pack(">c1I4","D",peer)..payload)
    end
    function sock:drop(peer) if route=="C" then write(string.pack(">c1I4","X",peer)) end end
    function sock:joinable(on) if route=="C" then return write(on and "U" or "L") end end
    local function failed(message,reason)
        sock:close()
        return "error",0,message,reason
    end
    local function retry(now)
        if route~="A" or not sock.resume or not r.seat then return failed("Connection failed. Check the server or your network.") end
        sock.expires=sock.expires or now+(r.view and 175 or 25)
        if now>=sock.expires then return failed("The time allowed for reconnecting has ended.") end
        if wire then wire:close();wire=nil end
        sock.ready=nil
        sock.delay=math.min(15,(sock.delay or 1)*2)
        sock.retry=now+sock.delay
        r.matchError="Connection lost. Reconnecting…"
        r.reconnecting=true
    end
    local function init()
        if sock.code or sock.resume then
            return signed(("JOIN %s %s %s"):format(sock.resume or sock.code,r.portrait,nick(r)))
        end
        local key=r.random(true)
        if not key then return end
        sock.digest=r.wire(0,key,"owner-v20")
        return signed(("NEW %s %s %d %s %s %s %s"):format(route,r.gameMode,r.config.cap or 34,
            r.portrait,nick(r),sock.digest,hex(r.roomName))..(r.quick and " Q" or ""))
    end
    function sock:poll()
        if self.closed then return end
        local now=os.time()
        if self.retry then
            if now<self.retry then return end
            self.retry=nil
            if not connect() then return retry(now) end
        end
        if not wire then return end
        if self.rekey and now>=self.rekey then write("REKEY");self.rekey=nil end
        if self.beat and now>=self.beat then write("P") end
        for _=1,10 do
            local msg=table.remove(self.queue,1)
            if not msg then msg=wire:poll() end
            if msg==nil then
                if now>=self.deadline then return retry(now) end
                return
            end
            if msg==false then return retry(now) end
            self.deadline=now+30
            local op=msg:sub(1,1)
            if op=="T" and msg:sub(2,2)==" " then
                local k,t=msg:match("^T (%x+) (%d+)$")
                if not k or #k~=64 then return failed("Session authentication failed.") end
                self.session,self.offset,self.rekey=k,tonumber(t)-now,now+660
                if not self.started then
                    self.started=true
                    if not init() then return failed("Couldn't submit the room request.") end
                end
            elseif op=="E" then
                if msg=="E404" and self.expires then return retry(now) end
                return failed(({E429="Too many rooms or room requests. Try again later.",E404="The room doesn't exist, is full or has started.",
                    ECLOSED="The room was closed."})[msg] or "The server refused the connection.",msg=="E429" and "E429" or "rejected")
            elseif not self.ready then
                local roomCode,pid=msg:match("^H ([AC]20%-%x+) (%w+)$")
                local resume
                if not pid then pid,resume=msg:match("^J (%w+) ([AC]20%-%x+)$") end
                if route=="S" then roomCode,pid=msg:match("^H (S20%-%x+) (%w+)$") end
                if not pid or #pid~=32 then return failed("Room protocol mismatch.") end
                self.ready,self.resume,self.playerId=true,roomCode or resume,pid
                self.expires,self.delay,r.reconnecting,r.matchError=nil,nil,nil,nil
                if route=="S" then return "hosted",0,roomCode end
                if route=="A" then
                    r.playerId=pid
                    if roomCode then r.relayCode=roomCode end
                    r.hostPeer=1
                else
                    if self.hosting and r.config.private_cipher=="on" and not r.public then
                        self.cipherKey=r.random()
                        if not self.cipherKey then return failed("Couldn't create the private room.") end
                    end
                    if self.cipherKey then
                        local key=(roomCode or self.code):sub(5)
                        self.box=require("private_relay").new(r,key,self.cipherKey,self.hosting)
                        if not self.box then return failed("Couldn't enable private transport.") end
                        r.encrypted=true
                    end
                    if roomCode then return "hosted",0,roomCode:sub(5) end
                    return "connected",1
                end
            elseif self.hosting and r.quick and msg:sub(1,9)=="REDIRECT " then
                r.redirect=msg:sub(10)
                return
            elseif msg=="P" then
            elseif route=="A" then
                local tag=msg:byte(1)&127
                if (tag==77 or tag==82 or tag==68) and msg:byte(2)==1 then
                    local raw=r.wire(1,self.last or "",msg)
                    if not raw then
                        if self.sync then return failed("Couldn't restore the room.") end
                        self.sync=true;write("SYNC")
                    else
                        self.last,self.sync=raw,nil
                        return "data",1,(tag==82 and "RESUME " or "MATCH ")..raw
                    end
                else
                    if msg=="FINISH" or msg=="ABORT" then self.last=nil end
                    return "data",1,msg
                end
            elseif op=="B" and route=="C" then
                local i=2
                while i<=#msg do
                    if i+1>#msg then return failed("Invalid relay message.") end
                    local size=string.unpack(">I2",msg,i);i=i+2
                    if size<6 or i+size-1>#msg or msg:sub(i,i)~="D" then return failed("Invalid relay message.") end
                    self.queue[#self.queue+1]=msg:sub(i,i+size-1);i=i+size
                end
            elseif op=="D" and #msg>5 then
                local peer=string.unpack(">I4",msg,2)
                if self.hosting and peer>1 or not self.hosting and peer==1 then
                    local payload=msg:sub(6)
                    if self.box then
                        payload=self.box:decode(peer,payload)
                        if not payload then
                            if not self.hosting then return failed("A private room message failed verification.") end
                            self:drop(peer)
                        end
                    end
                    if payload then return "data",peer,payload end
                end
            elseif op=="X" and self.hosting then
                local peer=tonumber(msg:sub(2))
                if self.box then self.box:drop(peer) end
                return "closed",peer
            else return failed("Unexpected relay state.") end
        end
    end
    if not connect() then return nil,"Couldn't connect to the multiplayer server." end
    return sock
end
return cloud
