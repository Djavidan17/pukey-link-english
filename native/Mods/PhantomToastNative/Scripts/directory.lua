local directory={}
local cloud=require("cloud")
local function parse(data,pool)
    if type(data)~="string" or #data>16384 or not utf8.len(data) then return end
    local tag,page,total,rest=data:match("^(%x+)\t(%d+)\t(%d+)(.*)$")
    page,total=tonumber(page),tonumber(total)
    if not tag or #tag~=24 or total>256 or page>=total then return end
    local rows={}
    for line in rest:gmatch("[^\n]+") do
        local id,mode,count,name,route,flag,extra=line:match("^(%x+)\t(%a+)\t([1-4])\t([^\t]+)\t([ACSacs])(!?)(.*)$")
        local playing=flag=="!"
        if count=="4" and not playing then return end
        local quick=route and route:match("%l")~=nil
        if route then route=route:upper() end
        local hint=extra and extra:match("^\t([ -~]+)$")
        if extra and extra~="" and (not hint or #hint>1023 or route=="A") then return end
        local duel=mode=="duel" and route=="S" and not quick and (count=="1" or playing and count=="2")
        if not id or #id~=8 or (not duel and mode~="party" and mode~="fast" and mode~="drunk" and mode~="drunkfast") or (pool=="A")~=(route=="A") or
            #rows>=16 or utf8.len(name)>20 or name:find("[%c<>]") then return end
        rows[#rows+1]={id=id,name=name,mode=mode,count=tonumber(count),route=route,hint=hint,quick=quick,playing=playing}
    end
    return rows,tag,page,total
end
local function lag(ms)
    if math.type(ms)=="integer" and ms>=0 and ms<=9999 then return math.max(1,ms) end
end
local function updateLatency(net,rows,elapsed)
    local server=lag(elapsed)
    local warm=false
    for _,row in ipairs(rows) do
        row.ms=nil
        if row.route=="A" then row.ms=server
        elseif row.route=="C" and server and row.hint and row.hint:match("^%d%d?%d?%d?$") then
            local remote=tonumber(row.hint)
            if remote>0 then row.ms=server+remote end
        elseif row.route=="S" and row.hint and net.pingLocation then
            if not warm then net.pingLocation(); warm=true end
            row.ms=lag(net.pingLocation(row.hint))
        end
    end
end
local function publishLatency(net,socket,steam,previous)
    local value
    if steam and net.pingLocation then
        local location=net.pingLocation()
        if type(location)=="string" and #location<=1023 and location:match("^[ -~]+$") then value=location end
    elseif socket.route=="C" and socket.latency then
        local ms=lag(socket:latency())
        if ms then value=tostring(ms) end
    end
    if value and value~=previous and socket:publish("NET "..value) then return value end
    return previous
end
function directory.new(net,host,log)
    local d={net=net,host=host,pool="A",rows={},page=0,pages=1,nextRead=0,backoff=3,
        quickRetryAt=0,quickRetryMessage=nil}
    function d:request(op,value)
        if self.wanted or not self.host or self.joinCode then return false end
        if op=="OPEN" and not self.candidates then
            for _,row in ipairs(self.rows) do
                if row.id==value and row.playing then return false end
            end
        end
        if op=="QUICK" and os.time()<self.quickRetryAt then
            local left=self.quickRetryAt-os.time()
            self.message=self.quickRetryMessage or ("Quick Match is limited for now. Try again in %d seconds."):format(left)
            return false
        end
        -- Let a click queue behind the automatic list refresh. Ignore its late response.
        if self.pending then
            if not self.pending.cancelled and self.pending.op~="LIST" then return false end
            self.pending.cancelled=true
        end
        self.wanted={op=op,value=value,pool=self.pool}
        self.message=op=="QUICK" and (self.pool=="S" and "Finding a casual room…" or "Finding a public room…") or "Connecting…"
        return true
    end
    function d:cancel()
        self.wanted,self.joinCode,self.candidates,self.message=nil,nil,nil,nil
        self.createQuick,self.joining,self.retryQuick=nil,nil,nil
        if self.pending then self.pending.cancelled=true end
    end
    function d:switch()
        self:cancel()
        self.pool=self.pool=="A" and "S" or "A"
        self.rows,self.tag,self.page,self.pages,self.nextRead={},nil,0,1,0
    end
    function d:nextCandidate()
        if not self.candidates then return end
        local row=table.remove(self.candidates,1)
        if row then return self:request("OPEN",row.id) end
        self.candidates=nil
        self.createQuick=true
        self.message="Creating a quick room…"
    end
    function d:complete(item,status,data,now,elapsed)
        if item.cancelled or self.pool~=item.pool then return end
        if item.op=="OPEN" then
            local route,_,cipher=cloud.parse(data)
            if status==200 and type(data)=="string" and ((self.pool=="A" and route=="A") or
                (self.pool=="S" and ((route=="C" and not cipher) or require("steam_rooms").parseCode(data)))) then
                self.joinCode,self.message=data,"Joining room…";return
            end
            if status==404 and self.candidates then
                self:nextCandidate();return
            end
        elseif status==204 and item.op=="LIST" then
            updateLatency(net,self.rows,elapsed)
            self.message,self.nextRead,self.backoff=nil,now+15,3;return
        elseif status==200 then
            local rows,tag,page,total=parse(data,self.pool)
            if rows then
                self.message,self.nextRead,self.backoff=nil,now+15,3
                if item.op=="QUICK" then
                    self.quickRetryAt,self.quickRetryMessage=0,nil
                    -- Preserve the directory order within each group.
                    self.candidates={}
                    for _,quick in ipairs({true,false}) do
                        for _,row in ipairs(rows) do
                            if not row.playing and row.mode~="duel" and row.quick==quick then self.candidates[#self.candidates+1]=row end
                        end
                    end
                    self:nextCandidate()
                else
                    updateLatency(net,rows,elapsed)
                    self.rows,self.tag,self.page,self.pages=rows,tag,page,total
                end
                return
            end
        end
        self.candidates=nil
        local limited=status==429
        self.message=status==404 and "The room has started, is full or was closed." or (limited and "Too many requests. Try again later." or "Couldn't reach the lobby. Try again shortly.")
        if limited and item.op=="QUICK" then
            self.quickRetryAt=now+30
            self.quickRetryMessage="Too many Quick Match searches. Try again in 30 seconds."
        end
        self.nextRead=now+self.backoff
        self.backoff=math.min(60,self.backoff*2)
    end
    function d:publish(r,now)
        local count=1
        for _ in pairs(r.seats) do count=count+1 end
        if r.roomType=="private" then return end
        local steam=r.code~=nil
        local playing=not not (r.match or r.view or (r.quick and r.quick.playing))
        local wanted=not r.encrypted and (r.wantPublic==true or (r.wantPublic==nil and r.public))
            and (not steam or count<(r.gameMode=="duel" and 2 or 4) or playing)
        if wanted and playing and not steam then
            -- The authoritative server and the relay already know when admission closes.
            if r.posted then r.posted.playing=true end
            return
        end
        if playing and r.view and r.view.players then
            count=0
            for _,p in ipairs(r.view.players) do if not p.departed then count=count+1 end end
            count=math.max(1,count)
        end
        local socket=r.socket
        if steam then
            if not r.listing and wanted and now>=(r.listRetry or 0) then
                -- NEW is limited per account, even across different Steam lobbies.
                -- Allow one extra second for the integer clock and network delay.
                if self.nextSteamNew and now<self.nextSteamNew then
                    self.hostMessage=("Waiting to list the room. Retrying in %d seconds."):format(self.nextSteamNew-now)
                    return
                end
                local listing,problem=cloud.open(r,"S")
                r.listing=listing
                r.listRetry=now+60
                if not listing then
                    self.hostMessage="Couldn't list the room. Retrying shortly."
                    if log then log("Steam directory open: "..tostring(problem)) end
                    return
                end
                self.hostMessage="Listing the public room…"
            end
            socket=r.listing
            if not socket then
                if r.quick and wanted then self.hostMessage="Couldn't list the quick room. Waiting to retry." end
                return
            end
            local event,_,detail,reason=socket:poll()
            if event=="hosted" then
                self.nextSteamNew=now+11
                r.listLimited=nil
            elseif event=="error" then
                r.listing,r.posted,r.publicPass=nil,nil,nil
                local limited=reason=="E429"
                local delay=limited and (r.listLimited and 300 or 12) or 60
                r.listLimited=limited
                r.listRetry=now+delay
                if log then log(("Steam directory %s %s: %s; retry=%ds"):format(
                    r.gameMode,reason or "connection",tostring(detail),delay)) end
                self.hostMessage=limited and (delay==12 and "Listing limited. Retrying in 12 seconds." or "Listing limited. Retrying in 5 minutes.")
                    or (reason=="rejected" and "Listing refused. Retrying shortly." or "Listing connection lost. Retrying shortly.")
                return
            end
        end
        if not socket or not socket.ready then return end
        if wanted then
            if r.posted and r.posted.playing==playing and r.posted.count==count and now<r.posted.next then return end
            local cmd=r.posted and "BEAT" or "PUT"
            if steam and playing then
                r.publicPass=nil
                cmd="PLAY "..count
            elseif steam then
                r.publicPass=r.publicPass or net.randomToken()
                if not r.publicPass then return end
                cmd=cmd.." "..count.." "..r.code:match("^%d+").."-"..r.publicPass
            end
            if socket:publish(cmd) then
                local hint=publishLatency(net,socket,steam,r.posted and r.posted.hint)
                r.posted={count=count,next=now+25,hint=hint,playing=playing}
                self.hostMessage=nil
            end
        elseif r.posted then
            socket:publish("DROP");r.posted,r.publicPass=nil,nil
        end
    end
    function d:tick(r,browse,now)
        if not self.host then return end
        local status,body,elapsed,cold=net.directoryPoll()
        if status and self.pending then
            local item=self.pending
            self.pending=nil
            -- Do not display DNS and TLS startup time as gameplay latency.
            if cold then elapsed=nil end
            self:complete(item,status,body,now,elapsed)
            if cold and item.op=="LIST" and item.pool==self.pool and not item.cancelled and (status==200 or status==204) then
                for _,row in ipairs(self.rows) do
                    if row.route~="S" then self.nextRead=now+2;break end
                end
            end
        end
        if self.joining then
            if r and r.seat then self:cancel()
            elseif not r or r.mode=="idle" then
                self.joining,self.message=nil,nil
                if self.retryQuick then
                    self.retryQuick=nil
                    self:request("QUICK")
                else self:nextCandidate() end
            end
        end
        if r and r.mode=="host" and r.seat and (r.relayCode or r.code) then
            self:publish(r,now)
            return
        end
        self.hostMessage=nil
        if self.pending or not browse or self.joinCode or self.createQuick then return end
        if not self.wanted and now>=self.nextRead then self:request("LIST",self.page) end
        local item=self.wanted
        if not item then return end
        local parts={item.op,item.value or 0}
        if item.op~="OPEN" then parts[3]=item.op=="LIST" and item.value==self.page and self.tag or "-" end
        -- Opt in only on the Steam list. Older clients reject unknown modes.
        if item.op=="LIST" and item.pool=="S" then parts[3]="U"..parts[3] end
        if item.op~="OPEN" then parts[3]="D"..parts[3] end
        if item.op=="LIST" then parts[3]=(item.pool=="S" and "PG" or "G")..parts[3] end
        if item.op~="OPEN" then parts[3]="Q"..parts[3] end
        parts[#parts+1]=item.pool
        if net.directorySend(self.host,table.concat(parts,"\t")) then self.pending,self.wanted=item,nil
        else self.message="Can't reach the lobby right now.";self.nextRead=now+5;self.wanted,self.candidates=nil,nil end
    end
    return d
end
return directory
