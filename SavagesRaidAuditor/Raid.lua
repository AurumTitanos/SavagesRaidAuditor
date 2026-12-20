local addon, A = ...
local call,safe,now=A.call,A.safe,A.now
local getCVar=GetCVar or (C_CVar and C_CVar.GetCVar)
local setCVar=SetCVar or (C_CVar and C_CVar.SetCVar)
local advanced="advancedCombatLogging"
local sample,armed,startedAt,dungeonPull,dungeonEndDue,testSolo
local meter={}
-- Raid recording is disabled for all non-raid instances.
function A.canDungeonTest() return false end
function A.inDungeon() return false end
function A.testing() return armed or sample~=nil end
local function sameTestScope()
    return A.canDungeonTest() and testSolo==((call(GetNumGroupMembers) or 0)<2)
end

-- WoW timestamps are Unix seconds. Capture the realm's wall clock separately
-- instead of depending on the desktop time zone or the clock UI preference.
local nextClockCheck=0
local function realmOffset()
    local at=math.floor(now())
    local calendar=call(C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime)
    local h,m
    if type(calendar)=="table" then h,m=safe(calendar.hour),safe(calendar.minute) end
    if type(h)~="number" or type(m)~="number" then h,m=call(GetGameTime) end
    if type(h)~="number" or type(m)~="number" or h<0 or h>23 or m<0 or m>59 then return end
    local delta=h*60+m-math.floor(at/60)%1440
    -- The date disambiguates midnight and offsets beyond UTC+12.
    if type(calendar)=="table" then
        for day=-1,1 do
            local stamp=call(date,"!*t",at+day*86400)
            if type(stamp)=="table" and stamp.year==safe(calendar.year)
                and stamp.month==safe(calendar.month) and stamp.day==safe(calendar.monthDay) then
                delta=delta+day*1440
                if delta < -725 or delta > 845 then return end
                return 15*math.floor(delta/15+.5)
            end
        end
    end
    return 15*math.floor(((delta+720)%1440-720)/15+.5)
end
local function syncClock()
    local ok,offset=pcall(realmOffset)
    if ok and offset then A.db.serverOffsetMinutes=offset end
    nextClockCheck=GetTime()+((ok and offset) and 60 or 5)
end
function A.serverTime(at,offset,includeDate,withSeconds)
    if type(at)~="number" then return "Unknown" end
    offset=offset or (A.db and A.db.serverOffsetMinutes)
    local stamp=math.floor(at)+(offset or 0)*60
    local d=call(date,offset and "!*t" or "*t",stamp)
    if not d then return "Unknown" end
    local prefix=includeDate and (call(date,offset and "!%b %d" or "%b %d",stamp) or "").."  " or ""
    return prefix..string.format("%d:%02d",((d.hour+11)%12)+1,d.min)
        ..(withSeconds and string.format(":%02d",d.sec) or "")
        ..(d.hour<12 and " AM" or " PM")..(offset and "" or " local")
end

-- Readiness is independent of the combat log and the panel. Keep only
-- observed changes, not a fresh copy of everyone's gear every four seconds.
local session,dirty,buffDue,dirtyDue=nil,{},0,0
local PERIOD,MAX_GAP,RESUME_WINDOW=4,12,900
local MAX_SESSIONS,MAX_HISTORY,MAX_EVENTS,MAX_PLAYERS=8,24000,256,80
local function scope()
    local inside,kind=call(IsInInstance)
    if not inside or (call(GetNumGroupMembers) or 0)<2 then return end
    if kind=="raid" then return "raid" end
end
function A.currentSession() return session end
local function closeSession()
    if session then
        session.ended=session.last
        session,dirty,dungeonPull=nil,{},nil
        A.changed=true
    end
end
local function trimSessions(list)
    local total=0
    for _,s in ipairs(list) do total=total+(s.count or 0) end
    while #list>MAX_SESSIONS or (total>MAX_HISTORY and #list>1) do
        total=total-(table.remove(list,1).count or 0)
    end
end
local function openSession(kind,at,rows)
    local d=A.db
    local owner=call(UnitGUID,"player") or (session and session.owner)
    local zone=call(GetRealZoneText)
    local instance,_,difficulty=call(GetInstanceInfo)
    zone=instance or zone or kind
    if not owner or not rows[owner] then return end
    local function same(s)
        return s and not s.ended and s.owner==owner and s.kind==kind and s.zone==zone
            and s.difficulty==difficulty and at>=s.last and at-s.last<=RESUME_WINDOW
    end
    if same(session) then return session end
    closeSession()
    local tail=d.sessions[#d.sessions]
    if same(tail) then
        for guid in pairs(rows) do
            local p=tail.players[guid]
            if guid~=owner and p and p.events[#p.events].kind~="leave" then
                session=tail
                return session,true
            end
        end
    end
    if tail and not tail.ended then tail.ended=tail.last end
    d.sessionSerial=(d.sessionSerial or 0)+1
    session={id=at.."-"..d.sessionSerial,kind=kind,zone=zone,owner=owner,difficulty=difficulty,
        at=at,last=at,count=0,members=0,players={},serverOffsetMinutes=d.serverOffsetMinutes}
    d.sessions[#d.sessions+1]=session
    trimSessions(d.sessions)
    return session
end
local function add(s,p,e)
    local list=p.events
    if #list>=MAX_EVENTS then
        -- Always retain the first observation. Discard a block at once to
        -- bound both file size and the frequency of array copying.
        local keep={list[1]}
        for i=66,#list do keep[#keep+1]=list[i] end
        s.count=s.count-(#list-#keep)
        s.truncated,p.truncated,p.events,list=true,true,keep,keep
    end
    list[#list+1]=e
    s.count=s.count+1
end
local function unknown(s,p,kind,at)
    add(s,p,{kind=kind,at=at,last=at,buffStatus="Unknown",flaskStatus="Unknown",buffSource="Unknown"})
end
-- Timeline snapshots compare the same build reference for every player.
local function timelineBiS(r)
    local shared=r.bisRaid or (r.bisMeta and r.bisMeta.raidScore)
    if shared then return shared end
    if not r.bisPersonal and r.bisSource~="Forever BiS" then return r.bis end
end
local function timelineSource(r)
    if timelineBiS(r) then return (r.bisMeta and r.bisMeta.supplement) and "Raid model + WoWSims" or "Raid model" end
end
local function point(s,guid,r,at,reason,boss,id,reloaded)
    local p=s.players[guid]
    if not p then
        if s.members>=MAX_PLAYERS then
            -- Massive turnover: evict only a departed player, never a
            -- current member. Leave a visible warning for the report.
            local old,key
            for k,v in pairs(s.players) do
                local e=v.events[#v.events]
                if e.kind=="leave" and (not old or e.last<old) then old,key=e.last,k end
            end
            s.truncated=true
            if not key then return end
            s.count=s.count-#s.players[key].events
            s.players[key]=nil
            s.members=s.members-1
        end
        p={events={}}
        s.players[guid],s.members=p,s.members+1
    end
    p.name,p.class,p.role,p.spec=r.name or p.name,r.class or p.class,r.role or p.role,r.spec or p.spec
    local prev=p.events[#p.events]
    local kind=reason
    local tabard=r.tabard
    if not r.scanned or at-r.scanned>210 or r.status=="Offline" or r.status=="Out of range"
        or r.buffSource=="Unknown" then tabard=nil end
    if not prev or prev.kind=="leave" then
        kind=kind or "join"
    elseif reloaded or at-prev.last>MAX_GAP then
        -- A load screen, logout or data blackout is not evidence of an
        -- unbuffed player. Never stretch the previous segment over it.
        if at>prev.last+1 then unknown(s,p,"gap",prev.last+1) end
        kind=kind or "resume"
    elseif not kind then
        local expiry=r.flaskExpires
        local delta=expiry and prev.flaskExpires and expiry-prev.flaskExpires
        if r.flask and r.flask==prev.flask and delta and delta>2 then
            kind="refresh"
        elseif r.buffSource=="Unknown" and prev.buffSource~="Unknown" then
            kind="gap"
        elseif r.buffSource~="Unknown" and prev.buffSource=="Unknown" then
            kind="resume"
        elseif prev.flask==r.flask and prev.flaskStatus==r.flaskStatus
            and (prev.flaskExpires==expiry or (delta and math.abs(delta)<=2))
            and prev.buffStatus==r.buffStatus and prev.buffSource==r.buffSource
            and prev.buffList==r.buffList and prev.missingBuffs==r.missingBuffs
            and prev.tabard==tabard and prev.spec==r.spec and prev.score==r.score and prev.bis==timelineBiS(r)
            and prev.bisSpec==r.bisSpec and prev.bisSource==r.bisSource then
            prev.last=at
            return
        else kind="change" end
    end
    add(s,p,{at=at,last=at,kind=kind,boss=boss,bossId=id,flask=r.flask,
        flaskStatus=r.flaskStatus or "Unknown",flaskExpires=r.flaskExpires,buffStatus=r.buffStatus or "Unknown",
        buffSource=r.buffSource or "Unknown",buffAt=r.buffAt,buffList=r.buffList,missingBuffs=r.missingBuffs,
        tabard=tabard,scanned=r.scanned,score=r.score,bis=timelineBiS(r),spec=r.spec,
        bisSpec=r.bisSpec,bisSource=timelineSource(r)})
end
local function record(rows,reason,boss,id,focus)
    local kind=scope()
    if not kind then closeSession() return end
    local at=now()
    local s,reloaded=openSession(kind,at,rows)
    if not s then return end
    -- Only a complete census may report departures. A restricted GUID
    -- during combat or a delayed roster update can temporarily hide a unit.
    if not focus and not reason and not A.combat() and #A.order==call(GetNumGroupMembers) then
        for guid,p in pairs(s.players) do
            if not rows[guid] and p.events[#p.events].kind~="leave" then unknown(s,p,"leave",at) end
        end
    end
    for i=1,math.min(40,#A.order) do
        local guid=A.order[i]
        if rows[guid] and (not focus or focus[guid]) then point(s,guid,rows[guid],at,reason,boss,id,reloaded) end
    end
    s.serverOffsetMinutes=s.serverOffsetMinutes or A.db.serverOffsetMinutes
    s.last=at
    trimSessions(A.db.sessions)
    return s.id
end
local function poll(t,focus)
    if not A.checkBuffs then return end
    if not focus then buffDue=t+PERIOD end
    dirty,dirtyDue={},t+1
    A.checkBuffs(A.db.roster,A.units,false,focus)
    record(A.db.roster,nil,nil,nil,focus)
    A.changed=true
end
local function isAdvanced()
    local value=call(getCVar,advanced)
    return value=="1" or value==1 or value==true
end
local function isLogging()
    local value=call(LoggingCombat)
    return value==true or value==1
end
function A.logState()
    if isLogging() then
        if isAdvanced() then return "Recording",true end
        return "Basic log only",false
    end
    if not A.db.autoLog then return "Auto log off",false end
    if A.context() or A.inDungeon() then return "Log unavailable",false end
    return "Auto log ready",nil
end
local function release()
    local d=A.db
    if d.ownsLog then
        if isLogging() then call(LoggingCombat,false) end
        d.ownsLog=nil
    end
    if d.restoreAdvanced~=nil then
        if isAdvanced() then call(setCVar,advanced,d.restoreAdvanced) end
        if not isAdvanced() then d.restoreAdvanced=nil end
    end
end
local function reconcile()
    local d=A.db
    local dungeon=A.inDungeon()
    if A.testing() and not sameTestScope() then
        armed,sample,startedAt,testSolo=nil,nil,nil,nil
        A.testMessage="Dungeon test canceled. Group or instance changed."
    end
    if not A.testing() and (not d.autoLog or not (A.context() or dungeon)) then
        release()
    else
        local original=call(getCVar,advanced)
        if original~=nil and not isAdvanced() then
            if d.restoreAdvanced==nil then d.restoreAdvanced=original end
            call(setCVar,advanced,"1")
        end
        local logging=call(LoggingCombat)
        if logging==false or logging==0 then
            call(LoggingCombat,true)
            if isLogging() then d.ownsLog=true end
        end
    end
    A.changed=true
end
function A.toggleTest()
    if A.combat() or not A.canDungeonTest() or sample or A.db.active then return end
    armed=not armed
    A.testMessage=nil
    if armed then
        testSolo=not A.inDungeon()
        A.roster(testSolo)
        if testSolo then poll(GetTime()) end
        meter.idle()
    end
    reconcile()
    if armed and not isLogging() then
        armed=false
        A.testMessage="Recording unavailable. Check your log settings."
        reconcile()
    end
end
function A.toggleAuto()
    if A.combat() or A.testing() or A.db.active then return end
    A.db.autoLog=not A.db.autoLog
    reconcile()
end
function A.scan()
    if A.combat() then A.refreshAfter=true return end
    A.roster(true)
    poll(GetTime())
    A.inspectNext()
    reconcile()
end
function A.requestReport(view)
    if A.combat() or A.db.active or A.testing() then return false end
    local reload=(C_UI and C_UI.Reload) or ReloadUI
    if not reload then return false end
    local old,oldView=A.db.request,A.db.requestView
    A.db.request=now()
    A.db.requestView=view=="days" and "days" or nil
    -- Only an explicit export click requests an interface reload to save raid data.
    if not pcall(reload) then A.db.request,A.db.requestView=old,oldView return false end
    return true
end

local function clone(t)
    local out={}
    for k,v in pairs(t) do
        if type(v)=="table" then out[k]=clone(v) else out[k]=v end
    end
    return out
end
-- Forever disallows raw combat events in addons. Read the public meter
-- outside combat, only for a unique new session matching this attempt.
-- Store this evidence separately from the desktop log and from pull scans.
do
    local known,checkAt,pending=nil,0,{}
    local anchors=setmetatable({},{__mode="k"})
    local claimed={}
    local categories={
        {"DamageDone","damage"},{"HealingDone","healing"},{"DamageTaken","taken"},
        {"Absorbs","absorbs"},{"AvoidableDamageTaken","avoidable"},
        {"Interrupts","interrupts"},{"Dispels","dispels"},{"Deaths","deaths"},
        {"EnemyDamageTaken","targets"},
    }
    local poisons={}
    for _,id in ipairs({2818,2819,11353,11354,25349,8680,8685,8689,11335,11336,11337,13218,13222,13223,13224}) do
        poisons[id]=true
    end
    local function num(x)
        x=safe(x)
        if type(x)=="number" and x>=0 and x<1e15 then return x end
    end
    local function text(x)
        x=safe(x)
        if type(x)=="string" and #x>0 and #x<256 then return x end
    end
    local function object(x)
        x=safe(x)
        if type(x)=="table" then return x end
    end
    local function apiAvailable()
        return C_DamageMeter and C_DamageMeter.GetAvailableCombatSessions
            and C_DamageMeter.GetCombatSessionFromID and Enum and Enum.DamageMeterType
            and (not C_DamageMeter.IsDamageMeterAvailable or call(C_DamageMeter.IsDamageMeterAvailable)==true)
    end
    local function sessions()
        if not apiAvailable() then return end
        local list=object(call(C_DamageMeter.GetAvailableCombatSessions))
        if not list then return end
        local map={}
        for i=1,#list do
            local info=object(list[i])
            local id=info and num(info.sessionID)
            -- Partial metadata cannot establish a reliable starting boundary.
            if not id then return end
            map[id]={name=text(info.name),seconds=num(info.durationSeconds)}
        end
        return map
    end
    local function read(id,name)
        local t=Enum.DamageMeterType[name]
        if t==nil then return end
        local entry=object(call(C_DamageMeter.GetCombatSessionFromID,id,t))
        if entry and object(entry.combatSources) then return entry end
    end
    local function spellName(id)
        if not id then return end
        if id==0 then return "Melee" end
        return text(call((C_Spell and C_Spell.GetSpellName) or GetSpellInfo,id)) or ("#"..id)
    end
    local function death(m,source,amount,seconds)
        local at,recap=num(source.deathTimeSeconds),num(source.deathRecapID)
        local counted=amount and amount>=1 and amount<=64 and amount==math.floor(amount) and amount
        -- Empty meter rows may carry all three fields as numeric zero.
        if not counted and not ((at and at>0 and at<=seconds+1) or (recap and recap>0)) then return end
        m.deaths=(m.deaths or 0)+(counted or 1)
        if not at or at>seconds+1 then return end
        local rec={at=at,confidence="unknown"}
        if recap and recap>0 and C_DeathRecap and C_DeathRecap.GetRecapEvents then
            local events=object(call(C_DeathRecap.GetRecapEvents,recap))
            local matched
            for i=1,math.min(events and #events or 0,40) do
                local ev=object(events[i])
                -- Do not guess from ordering. Only use explicit lethal evidence.
                if ev and (safe(ev.isKillingBlow)==true or (num(ev.overkill) or 0)>0) then
                    if matched then matched=nil break end
                    matched=ev
                end
            end
            if matched then
                rec.spell=text(matched.spellName) or spellName(num(matched.spellID) or num(matched.spellId))
                rec.source=text(matched.sourceName)
                rec.confidence="meter"
            end
        end
        m.deathEvents=m.deathEvents or {}
        m.deathEvents[#m.deathEvents+1]=rec
        m.firstDeath=math.min(m.firstDeath or at,at)
    end
    local function normalized(value)
        return ((value or ""):gsub("^%(!%)%s*",""):gsub("^%s+",""):gsub("%s+$","")):lower()
    end
    local function candidate(job,list)
        local e=job.e
        local match
        for id,entry in pairs(list) do
            if not job.before[id] and (e.test or not claimed[id]) and
                (e.test or (entry.name and normalized(entry.name)==normalized(e.boss))) then
                local duration=entry.seconds
                if not duration or duration==0 then
                    local damage=read(id,"DamageDone")
                    duration=damage and num(damage.durationSeconds)
                end
                if duration and duration>0 and math.abs(duration-e.duration)<=math.max(1.5,math.min(4,e.duration*.04)) then
                    if match then return nil,"Meter match ambiguous" end
                    match={id=id,seconds=duration}
                end
            end
        end
        return match,"No matching meter session"
    end
    -- EnemyDamageTaken can expose a per-unit breakdown on some builds.
    -- Require a unique NPC, exact full names and class, a GUID-backed player
    -- row and reconciled visible amounts. Never distribute group damage by DPS.
    local function bossAmounts(e,id,seconds,target,meters)
        local npc=num(target.sourceCreatureID)
        local sum=num(target.totalAmount)
        if not npc or npc==0 or not sum or sum==0 then return end
        local kind=Enum.DamageMeterType.EnemyDamageTaken
        local data=object(call(C_DamageMeter.GetCombatSessionSourceFromID,id,kind,text(target.sourceGUID),npc))
        local spells=data and object(data.combatSpells)
        if not spells or #spells<1 or #spells>512 or num(data.totalAmount)~=sum then return end
        local names,values,total={},{},0
        for guid,r in pairs(e.players) do
            local name=normalized(r.name)
            if name~="" then
                if names[name]~=nil then names[name]=false else names[name]=guid end
            end
        end
        for _,row in ipairs(spells) do
            local details=object(row) and object(row.combatSpellDetails)
            if not details or safe(details.isPet)~=false or safe(details.isMob)~=false then return end
            local name=text(details.unitName)
            local guid=name and names[normalized(name)]
            local m=guid and meters[guid]
            local class=text(details.unitClassFilename)
            local amount=num(details.amount)
            if not m or not m.damage or not class or e.players[guid].class~=class or not amount
                or amount~=num(row.totalAmount) then return end
            values[guid]=(values[guid] or 0)+amount
            if values[guid]>m.damage then return end
            total=total+amount
        end
        if sum~=total then return end
        for guid,value in pairs(values) do
            local m=meters[guid]
            m.bossDamage,m.bossDps=value,value/seconds
            if m.damage>0 then m.bossPct=100*value/m.damage end
        end
    end
    -- Accept GUIDs only. A display name or a pet's owner label can collide.
    local function collect(job,match)
        local e,id,seconds=job.e,match.id,match.seconds
        local meters,targets,boss,targetCount={},{},nil,0
        for _,kind in ipairs(categories) do
            local field=kind[2]
            local sessionData=read(id,kind[1])
            local sources=sessionData and object(sessionData.combatSources)
            if sources then
                local length=num(sessionData.durationSeconds)
                if length and length>0 and math.abs(length-seconds)>1 then return end
                for i=1,math.min(#sources,256) do
                    local source=object(sources[i])
                    if source then
                        local guid=text(source.sourceGUID)
                        local amount=num(source.totalAmount)
                        if field=="targets" then
                            local name=text(source.name)
                            if name and amount then targets[name]=(targets[name] or 0)+amount end
                            if not e.test and name and normalized(name)==normalized(e.boss) then
                                targetCount,boss=targetCount+1,source
                            end
                        else
                            if not guid and safe(source.isLocalPlayer)==true then guid=call(UnitGUID,"player") end
                            if guid and e.players[guid] and (amount or field=="deaths") then
                                local m=meters[guid] or {}
                                if field=="deaths" then
                                    death(m,source,amount,seconds)
                                elseif m[field]==nil then
                                    m[field]=amount
                                else
                                    -- Never add duplicate owner and pet rows blindly.
                                    m[field]=false
                                end
                                meters[guid]=m
                            end
                        end
                    end
                end
            end
        end
        local work,seen={},false
        for guid,m in pairs(meters) do
            for k,v in pairs(m) do if v==false then m[k]=nil end end
            if m.damage or m.healing or m.taken or m.deaths then
                seen=true
                if m.damage then m.dps=m.damage/seconds end
                if m.healing then m.hps=m.healing/seconds end
                if m.absorbs then m.aps=m.absorbs/seconds end
                if m.taken then m.dtps=m.taken/seconds end
                if C_DamageMeter.GetCombatSessionSourceFromID then
                    for i=1,3 do
                        local field=categories[i][2]
                        if (m[field] or 0)>0 then
                            work[#work+1]={m=m,guid=guid,field=field,category=categories[i][1]}
                        end
                    end
                end
            end
        end
        if not seen then return end
        if targetCount==1 then pcall(bossAmounts,e,id,seconds,boss,meters) end
        for guid,m in pairs(meters) do if next(m) then e.players[guid].meter=m end end
        e.meterDuration,e.meterStatus=seconds,"WoW meter"
        e.meterTargets=next(targets) and targets or nil
        if not e.test then claimed[id]=true end
        job.work,job.id=work,id
        A.changed=true
        return true
    end
    -- Keep the largest abilities. Even 40-player history remains bounded.
    local function abilities(id,item)
        local t=Enum.DamageMeterType[item.category]
        local field,m=item.field,item.m
        local source=object(call(C_DamageMeter.GetCombatSessionSourceFromID,id,t,item.guid))
        local spells=source and object(source.combatSpells)
        if not spells or #spells<1 or #spells>512 then return end
        local totals,order,poison,deadly={},{}
        local sourceTotal=num(source.totalAmount)
        if sourceTotal and sourceTotal~=m[field] then return end
        for i=1,#spells do
            local spell=object(spells[i])
            local sid=spell and num(spell.spellID)
            local amount=spell and num(spell.totalAmount)
            local name=spellName(sid)
            if name and amount and amount>0 then
                if not totals[name] then order[#order+1]=name end
                totals[name]=(totals[name] or 0)+amount
                if field=="damage" and (poisons[sid] or name:match("^Deadly Poison") or
                    name:match("^Instant Poison") or name:match("^Wound Poison")) then
                    poison=(poison or 0)+amount
                elseif field=="taken" and safe(spell.isDeadly)==true then
                    if deadly==nil then deadly=name elseif deadly~=name then deadly=false end
                end
            end
        end
        if #order==0 then return end
        table.sort(order,function(a,b) return totals[a]>totals[b] end)
        for i=7,#order do totals[order[i]]=nil end
        m[field=="taken" and "takenBy" or field.."By"]=totals
        if poison and poison<=m.damage then m.poisonDamage=poison end
        if deadly and m.deaths==1 and m.deathEvents and #m.deathEvents==1 and not m.deathEvents[1].spell then
            local rec=m.deathEvents[1]
            rec.spell,rec.confidence=deadly,"meter"
        end
    end
    local function baseline()
        local ok,list=pcall(sessions)
        if ok and list then
            for id in pairs(claimed) do if not list[id] then claimed[id]=nil end end
            known=list
        else known=nil end
        checkAt=GetTime()+12
    end
    function meter.anchor(e)
        anchors[e]=known
    end
    function meter.queue(e)
        local before=anchors[e]
        anchors[e]=nil
        if not before or e.incomplete or e.duration<=0 then
            e.meterStatus=e.incomplete and "Incomplete attempt" or "Meter unavailable"
            return
        end
        if #pending>=8 then
            local old=table.remove(pending,1)
            if not old.work then old.e.meterStatus="Meter unavailable" end
        end
        pending[#pending+1]={e=e,before=before,at=GetTime()+.7,tries=0}
        e.meterStatus="Waiting for meter"
    end
    function meter.reset(reason)
        for _,job in ipairs(pending) do if not job.work then job.e.meterStatus=reason or "Meter reset" end end
        known,pending,claimed,checkAt=nil,{},{},0
        anchors=setmetatable({},{__mode="k"})
    end
    function meter.idle()
        checkAt=0
        if not A.combat() and not A.db.active and not sample then
            if A.context() or A.inDungeon() or armed then baseline() else known=nil end
        end
    end
    function meter.pending() return #pending>0 end
    function meter.step(t,running)
        if A.db.active or sample then return end
        if t>=checkAt and (running or A.context() or armed) then baseline() end
        for i=#pending,1,-1 do
            local job=pending[i]
            if not job.work and t>=job.at then
                job.tries=job.tries+1
                local ok,match,reason=pcall(function()
                    local list=sessions()
                    if not list then return nil,"Meter unavailable" end
                    local match,why=candidate(job,list)
                    if match and collect(job,match) then return match end
                    return nil,why
                end)
                if not ok or not match then
                    if job.tries>=5 then
                        job.e.meterStatus=ok and reason or "Meter unavailable"
                        table.remove(pending,i)
                        A.changed=true
                    else job.at=t+1.25 end
                else
                    checkAt=0
                end
                return
            end
        end
        -- Defer the optional spell drilldown and spread reads over ticks.
        for i=1,#pending do
            local job=pending[i]
            if job.work then
                for n=1,4 do
                    local item=table.remove(job.work)
                    if not item then break end
                    pcall(abilities,job.id,item)
                end
                if #job.work==0 then table.remove(pending,i) end
                A.changed=true
                return
            end
        end
    end
end

-- Monotonic time for the live clock. Only a confirmed encounter start can arm
-- it. Never use the local combat state to start a clock for an ordinary pack.
local clockStart,clockSecond,raidEndDue
local function updateClock(t)
    if not clockStart then return end
    local seconds=math.max(0,math.floor(t-clockStart))
    if seconds~=clockSecond then
        clockSecond=seconds
        if A.bossClock then A.bossClock(seconds) end
    end
end
local function stopClock()
    if clockStart and A.bossClock then A.bossClock(nil) end
    clockStart,clockSecond,raidEndDue=nil,nil,nil
end
local function beginClock(age)
    local t=GetTime()
    clockStart,clockSecond,raidEndDue=t-(age or 0),nil,nil
    updateClock(t)
end

-- Boss loot is observation-only. Keep source GUIDs, raw links and Gargul
-- transaction keys in memory. Only confirmed kill rows go into SavedVariables.
local loot={}
do
    local active,recent,listening,pendingItems=nil,{},{},{}
    local function number(v,min,max)
        v=safe(v)
        if type(v)=="number" and v>=min and v<=max and v==math.floor(v) then return v end
    end
    local function stringValue(v)
        v=safe(v)
        if type(v)=="string" and v~="" and #v<=256 then return v end
    end
    local function zone()
        if not A.context() then return end
        local z=call(GetRealZoneText) or call(GetInstanceInfo)
        if type(z)~="string" then return end
        z=z:lower():gsub("^the ","")
        if z:match("^barrows? deeps?$") then return "barrow" end
        z=z:gsub("^battle for ",""):gsub("^battle of ",""):gsub("^mount ","")
        if z=="hyjal" or z=="hyjal summit" then return "hyjal" end
    end
    local function roster(e,value)
        local v=stringValue(value)
        if not v then return end
        -- The Forever client uses both first-surname and first surname.
        -- Match the whole character and allow only a recognized realm suffix.
        local realm=call(GetNormalizedRealmName)
        local function key(s) return s:lower():gsub("[- ]+"," ") end
        local name=key(v)
        if realm and realm~="" then
            local suffix=" "..key(realm)
            if name:sub(-#suffix)==suffix then name=name:sub(1,-#suffix-1) end
        end
        local found
        for _,p in pairs(e.players or {}) do
            if p.name and key(p.name)==name then
                if found or p.name=="Unknown" then return end
                found=p.name
            end
        end
        return found
    end
    local function details(o)
        local r=o.row
        local ref=o.link or ("item:"..r.itemID)
        local get=(C_Item and C_Item.GetItemInfo) or GetItemInfo
        if not get then return end
        local ok,name,_,quality,level,_,_,_,_,_,icon,_,_,_,bind=pcall(get,ref)
        if not ok or not stringValue(name) then return end
        r.name=stringValue(name)
        r.quality=number(quality,0,8)
        r.level=number(level,1,10000)
        r.icon=number(icon,1,2147483647) or number(call(C_Item and C_Item.GetItemIconByID,r.itemID),1,2147483647)
        r.bindType=number(bind,0,10)
        local stats=call((C_Item and C_Item.GetItemStats) or GetItemStats,ref)
        if type(stats)=="table" then
            local n=0
            for k,v in pairs(stats) do
                if n>=32 then break end
                if stringValue(k) and #k<=64 and (k:match("^ITEM_MOD_[A-Z0-9_]+$") or k:match("^RESISTANCE[0-6]_NAME$"))
                   and number(v,-1000000,1000000) then
                    r.stats=r.stats or {}
                    r.stats[k]=v
                    n=n+1
                end
            end
        end
        o.loaded=true
        -- Auctionator's price is a per-item snapshot in copper. Scans may
        -- have no recorded age. Never substitute vendor or disenchant value.
        local api=Auctionator and Auctionator.API and Auctionator.API.v1
        if r.bindType==1 or not api or now()-r.at>30 then return end
        local price=number(call(api.GetAuctionPriceByItemID,addon,r.itemID),1,1000000000000)
        if price then
            r.priceCopper=price
            r.priceAt=math.floor(now())
            r.priceAgeDays=number(call(api.GetAuctionAgeByItemID,addon,r.itemID),0,21)
        end
    end
    local function capture(s,id,qty,link,kind,who)
        if not number(id,1,100000000) or not number(qty,1,10000) then return end
        link=stringValue(link)
        if link and tonumber(link:match("item:(%d+)"))~=id then return end
        local o=s.items[id]
        if not o then
            if #s.rows>=64 then return end
            local r={itemID=id,at=math.floor(now()),source=kind,quantity=qty}
            local title=link and link:match("|h%[([^%[%]|]+)%]|h")
            if title and #title<=96 then r.name=title end
            o={row=r,link=link,receipts=0,visible=0}
            s.items[id]=o
            s.rows[#s.rows+1]=r
            if s.pull.kill then s.pull.loot=s.rows end
        end
        local r=o.row
        if kind=="boss" then
            -- LOOT_READY, LOOT_OPENED and reopening a corpse may show
            -- the same slots. Use the largest simultaneous stack total.
            o.visible=math.max(o.visible,qty)
        else
            local receiver=roster(s.pull,who)
            local t=GetTime()
            if o.last and t-o.last<.2 and receiver==o.lastName and qty==o.lastQty then return end
            if o.receipts>0 and r.looter~=receiver then o.mixed=true end
            o.last,o.lastName,o.lastQty=t,receiver,qty
            o.receipts=math.min(10000,o.receipts+qty)
            r.source="encounter"
            if not o.mixed then r.looter=receiver else r.looter=nil end
        end
        r.quantity=math.max(o.receipts,o.visible)
        if r.quantity~=1 then r.winner,r.awardSource=nil,nil end
        if not o.loaded then
            pcall(details,o)
            if not o.loaded then pendingItems[id]=true end
        end
    end
    function loot.identify()
        if not active then return end
        local function unit(u)
            local id=stringValue(call(UnitGUID,u))
            if not id or not id:match("^Creature%-") and not id:match("^Vehicle%-") then return end
            local name,last=call(UnitName,u)
            if name==active.pull.boss or name and last and name.." "..last==active.pull.boss then
                active.bosses[id]=true
            end
        end
        for i=1,5 do unit("boss"..i) end
        unit("target")
    end
    local function scopes(includeActive,fn)
        if not active and not recent[1] then return end
        local z=zone()
        if not z then return end
        if includeActive and active and active.zone==z then fn(active) end
        for _,s in ipairs(recent) do
            local age=now()-s.pull.ended
            if s.zone==z and age>=0 and age<=600 then fn(s) end
        end
    end
    local function inspectSlots()
        local keyed={}
        scopes(true,function(s)
            for guid in pairs(s.bosses) do keyed[guid]=s end
        end)
        if not next(keyed) or not GetLootSourceInfo then return end
        local count=number(call(GetNumLootItems),1,128)
        if not count then return end
        local totals={}
        for slot=1,count do
            local link=stringValue(call(GetLootSlotLink,slot))
            local id=link and tonumber(link:match("item:(%d+)"))
            if id then
                local parts={pcall(GetLootSourceInfo,slot)}
                if parts[1] then
                    for i=2,#parts,2 do
                        local guid=stringValue(parts[i])
                        local amount=number(parts[i+1],1,10000)
                        if guid and not amount and #parts==2 then
                            local _,_,q=call(GetLootSlotInfo,slot)
                            amount=number(q,1,10000)
                        end
                        local s=keyed[guid]
                        if s and amount then
                            local rows=totals[s] or {}
                            totals[s]=rows
                            local value=rows[id] or {qty=0,link=link}
                            value.qty=value.qty+amount
                            rows[id]=value
                        end
                    end
                end
            end
        end
        for s,rows in pairs(totals) do
            for id,v in pairs(rows) do capture(s,id,v.qty,v.link,"boss") end
        end
    end
    local function award(ev,entry)
        if type(entry)~="table" or not recent[1] then return end
        local key=stringValue(entry.checksum)
        if not key then return end
        local z=zone()
        if not z then return end
        local id=number(entry.itemID,1,100000000)
        local stamp=number(entry.timestamp,1,4102444800)
        local match,owner,ambiguous
        for _,s in ipairs(recent) do
            if s.zone==z then
                for item,o in pairs(s.items) do
                    if o.award==key then
                        if ev=="GL.ITEM_UNAWARDED" then
                            o.award,o.row.winner,o.row.awardSource=nil,nil,nil
                            return
                        elseif item~=id then return end
                    end
                    if item==id and stamp and stamp>=s.pull.ended-3 and stamp<=now()+5 and stamp-s.pull.ended<=7200 then
                        if match then ambiguous=true end
                        match,owner=o,s.pull
                    end
                end
            end
        end
        if ev=="GL.ITEM_UNAWARDED" or not match or ambiguous or match.row.quantity~=1 or entry.isBonusLoot then return end
        if match.award and match.award~=key then
            match.conflict=true
            match.row.winner,match.row.awardSource=nil,nil
        end
        if match.conflict then return end
        local winner=roster(owner,entry.awardedTo)
        if winner or match.award==key then
            match.award,match.row.winner,match.row.awardSource=key,winner,winner and "gargul" or nil
        end
    end
    local function register()
        -- Gargul Classes/AwardedLoot.lua emits the same event locally and
        -- after processing a remote award. Never inspect or store chat.
        local events=Gargul and Gargul.Events
        if not events or type(events.register)~="function" then return end
        for _,event in ipairs({"GL.ITEM_AWARDED","GL.ITEM_AWARD_EDITED","GL.ITEM_UNAWARDED"}) do
            if not listening[event] then
                local ok,result=pcall(events.register,events,addon.."."..event,event,function(ev,entry)
                    pcall(award,ev,entry)
                end)
                listening[event]=ok and result~=false
            end
        end
    end
    function loot.reset() active,recent,pendingItems=nil,{},{} end
    function loot.begin(e)
        active=nil
        local z=zone()
        if not z or e.dungeon or not number(e.id,1,1000000) then return end
        active={pull=e,zone=z,items={},rows={},bosses={}}
        loot.identify()
        register()
    end
    function loot.finish(e)
        local s=active
        active=nil
        if s and s.pull==e and e.kill and not e.incomplete then
            recent[#recent+1]=s
            if #recent>32 then table.remove(recent,1) end
            if #s.rows>0 then e.loot=s.rows end
        end
    end
    function loot.observe(ev,...)
        if not active and not recent[1] then return end
        if ev=="ENCOUNTER_LOOT_RECEIVED" then
            local eid,id,link,qty,who=...
            eid=safe(eid)
            local match,conflict
            scopes(true,function(s)
                if s.pull.id==eid then
                    if match then conflict=true end
                    match=s
                end
            end)
            if match and not conflict then capture(match,id,qty,link,"encounter",who) end
        elseif ev=="LOOT_READY" or ev=="LOOT_OPENED" then
            inspectSlots()
        elseif ev=="GET_ITEM_INFO_RECEIVED" then
            local id,ok=...
            id=safe(id)
            if not id or not pendingItems[id] or not safe(ok) then return end
            pendingItems[id]=nil
            scopes(true,function(s)
                local o=s.items[id]
                if o and not o.loaded and now()-o.row.at<=30 then pcall(details,o) end
            end)
        end
    end
end

local function finish(id,result,interrupted)
    local d=A.db
    local e=d.active
    if not e or (id and e.id and id~=e.id) then return end
    stopClock()
    if type(e.at)~="number" then d.active=nil A.changed=true return end
    e.ended=now()
    e.duration=math.max(0,e.ended-e.at)
    if interrupted then e.incomplete=true
    elseif result~=nil then e.kill=result==1 or result==true end
    pcall(loot.finish,e)
    meter.queue(e)
    local list=e.dungeon and d.dungeonPulls or d.pulls
    list[#list+1]=e
    while #list>(e.dungeon and 100 or 180) do table.remove(list,1) end
    if e.dungeon then dungeonPull,dungeonEndDue=nil,nil end
    d.active=nil
    A.changed=true
end
local function snapshot(light)
    local d=A.db
    -- Restricted combat data must not replace the last out-of-combat scan.
    -- A roster entry is frozen at pull time. The inspection timestamp stays
    -- visible so stale equipment can never masquerade as a fresh scan.
    if not A.combat() then A.roster(false) end
    local players={}
    for i=1,math.min(40,#A.order) do
        local guid=A.order[i]
        local r=d.roster[guid]
        local current=call(UnitGUID,A.units[guid])
        if r and (not current or current==guid) then
            local p
            if light then
                p={guid=guid,name=r.name,class=r.class,role=r.role,spec=r.spec,score=r.score,bis=timelineBiS(r),
                    tabard=r.tabard,scanned=r.scanned,status=r.status,bisSpec=r.bisSpec,bisSource=timelineSource(r)}
            else p=clone(r) end
            if p.scanned then p.age=math.max(0,now()-p.scanned) end
            if p.buffAt then p.buffAge=math.max(0,now()-p.buffAt) end
            players[guid]=p
        end
    end
    if A.checkBuffs then A.checkBuffs(players,A.units,true) end
    return players
end
-- A dungeon boss can raise REGEN_DISABLED and ENCOUNTER_START in either
-- order. Annotate the original pull check instead of double-counting it or
-- replacing the pre-combat evidence with a later restricted observation.
local function dungeonMarker(reason,boss,id,players,named)
    local prior=dungeonPull
    if prior and session and prior.sessionId==session.id and
        (not named or prior.named or now()-prior.at<=15) and
        (not named or not prior.named or prior.id==id) then
        if named then prior.named,prior.id=true,id end
        for _,e in ipairs(prior.points) do
            if named then e.boss,e.bossId=boss,id end
            if reason=="test" then e.kind="test" end
        end
        return prior.sessionId
    end
    players=players or snapshot(true)
    local key=record(players,reason,boss,id)
    if not key then return end
    local points={}
    for guid in pairs(players) do
        local p=session.players[guid]
        if p then points[#points+1]=p.events[#p.events] end
    end
    dungeonPull={at=now(),sessionId=key,id=id,named=named,points=points}
    return key
end
local function start(id,boss,difficulty,size)
    local dungeon=A.inDungeon()
    if not dungeon and not A.context() then return end
    local d=A.db
    if d.active then
        if d.active.id==id and not dungeonEndDue and not raidEndDue and
            (now()-d.active.at<3 or A.combat()) then return end
        finish(nil,nil,true)
    end
    if dungeon and (not size or size<1 or size>5) then size=call(GetNumGroupMembers) end
    if not dungeon then beginClock() end
    d.active={at=now(),serverOffsetMinutes=d.serverOffsetMinutes,boss=boss or "Unknown encounter",id=id,difficulty=difficulty,
        size=size,players=snapshot(),zone=call(GetRealZoneText),logging=isLogging(),advanced=isAdvanced(),
        dungeon=dungeon or nil}
    pcall(loot.begin,d.active)
    meter.anchor(d.active)
    if dungeon then
        d.active.sessionId=dungeonMarker("pull",d.active.boss,id,d.active.players,true)
    else
        d.active.sessionId=record(d.active.players,"pull",d.active.boss,id)
    end
    A.changed=true
end

-- A one-fight check works on ordinary dungeon mobs, including pulls with
-- no boss events. Keep the sample entirely outside the raid pull history.
local function beginTest()
    if not armed or not sameTestScope() or sample then return end
    armed=false
    startedAt=GetTime()
    sample={at=now(),serverOffsetMinutes=A.db.serverOffsetMinutes,id=-1,test=true,boss="Dungeon test",
        size=testSolo and 1 or call(GetNumGroupMembers),solo=testSolo or nil,
        zone=call(GetRealZoneText),logging=isLogging(),advanced=isAdvanced(),players=snapshot()}
    meter.anchor(sample)
    if not testSolo then sample.sessionId=dungeonMarker("test",sample.boss,sample.id,sample.players) end
end
local function endTest()
    if not sample then return end
    local duration=GetTime()-startedAt
    if duration>=1 and sameTestScope() then
        sample.duration=math.floor(duration*1000+.5)/1000
        sample.ended=math.max(now()+1,sample.at+math.ceil(duration))
        meter.queue(sample)
        A.db.dungeonTest=sample
        A.testMessage="Dungeon test saved. Open Raid days to review it."
    else
        A.testMessage="Test too short or interrupted. Try another pull."
    end
    sample,startedAt,testSolo=nil,nil,nil
    reconcile()
end

local function login()
    if type(SavagesRaidDB)~="table" then SavagesRaidDB={} end
    local d=SavagesRaidDB
    d.version=1
    if type(d.pulls)~="table" then d.pulls={} end
    if type(d.dungeonPulls)~="table" then d.dungeonPulls={} end
    if type(d.sessions)~="table" then d.sessions={} end
    trimSessions(d.sessions)
    if type(d.roster)~="table" then d.roster={} end
    if d.autoLog==nil then d.autoLog=true end
    A.db=d
    for _,pulls in ipairs({d.pulls,d.dungeonPulls,{d.dungeonTest}}) do
        for _,pull in ipairs(pulls) do
            if pull.meterStatus=="Waiting for meter" then pull.meterStatus="Check saved log" end
        end
    end
    syncClock()
    if A.launch then A.launch() end
end
local refreshAt,force,watch=0,false,0
local function schedule(scan)
    if refreshAt==0 then refreshAt=GetTime()+.45 end
    force=force or scan
end
local function observedDeath(e,guid)
    local p=e and guid and e.players[guid]
    if not p then return end
    p.seenDeaths=(p.seenDeaths or 0)+1
    p.seenDeathTimes=p.seenDeathTimes or {}
    if #p.seenDeathTimes<64 then
        p.seenDeathTimes[#p.seenDeathTimes+1]=math.max(0,now()-e.at)
    end
end
local function event(_,ev,...)
    if ev=="PLAYER_LOGIN" then login() return end
    if not A.db then return end
    if ev=="DAMAGE_METER_RESET" then meter.reset() A.changed=true return end
    if ev=="PLAYER_ENTERING_WORLD" then
        if not A.context() then loot.reset() end
        syncClock()
        meter.idle()
        reconcile()
        if not scope() then
            closeSession()
            local tail=A.db.sessions[#A.db.sessions]
            if tail and not tail.ended then tail.ended=tail.last end
        end
        buffDue=0
        local active=A.db.active
        if active then
            local inProgress=call(IsEncounterInProgress)
            local valid=active.dungeon and A.inDungeon() or (not active.dungeon and A.context())
            local age=type(active.at)=="number" and now()-active.at or -1
            local zone=call(GetRealZoneText)
            if not valid or age<0 or age>86400 or (active.zone and zone and zone~=active.zone)
                or inProgress==false or (not inProgress and not A.combat()) then
                finish(nil,nil,true)
            elseif not active.dungeon and not clockStart then beginClock(age) pcall(loot.begin,active) end
        end
        schedule(true)
    elseif ev=="PLAYER_LOGOUT" then
        stopClock()
        meter.reset("Check saved log")
        -- Leave the last session resumable for Save & open report (/reload).
        session,dirty,buffDue,dirtyDue,dungeonPull=nil,{},0,0,nil
        release()
    elseif ev=="INSPECT_READY" then
        local guid=safe(...)
        A.inspectReady(...)
        if session and guid and A.units[guid] then dirty[guid]=true end
    elseif ev=="UNIT_AURA" then
        -- Collapse bursts (e.g. raid-wide buffs) into one targeted pass.
        if session then
            local unit=safe(...)
            if type(unit)=="string" and (unit=="player" or unit:match("^party%d+$") or unit:match("^raid%d+$")) then
                local guid=call(UnitGUID,unit)
                if guid and A.units[guid] then dirty[guid]=true end
            end
        end
    elseif ev=="INSTANCE_ENCOUNTER_ENGAGE_UNIT" or ev=="PLAYER_TARGET_CHANGED" then
        if A.db.active then pcall(loot.identify) end
    elseif ev=="LOOT_READY" or ev=="LOOT_OPENED" or ev=="ENCOUNTER_LOOT_RECEIVED" or ev=="GET_ITEM_INFO_RECEIVED" then
        pcall(loot.observe,ev,...)
    elseif ev=="ENCOUNTER_START" then
        local id,name,difficulty,size=...
        start(safe(id),safe(name),safe(difficulty),safe(size))
    elseif ev=="ENCOUNTER_END" then
        local id,name,difficulty,size,result=...
        finish(safe(id),safe(result))
    elseif ev=="BOSS_KILL" then
        local id=safe(...)
        if id and A.db.active and A.db.active.id==id then finish(id,1) end
    elseif ev=="UNIT_DIED" then
        -- Positive observations only. The external log is authoritative for
        -- death counts; absence of an accessible event is not survival.
        local guid=safe(...)
        observedDeath(A.db.active,guid)
        observedDeath(sample,guid)
    elseif ev=="PLAYER_REGEN_DISABLED" then
        beginTest()
        if not sample and A.inDungeon() then dungeonMarker("pull","Dungeon combat") end
        A.changed=true
    elseif ev=="PLAYER_REGEN_ENABLED" then
        endTest()
        meter.idle()
        dungeonPull=nil
        -- ENCOUNTER_END can follow combat exit. Give it time to arrive.
        -- Never label an interrupted or unconfirmed encounter as a wipe.
        if A.db.active then
            if A.db.active.dungeon then dungeonEndDue=GetTime()+3
            else raidEndDue=GetTime()+3 end
        end
        A.changed=true
        buffDue=0
        schedule(false)
    elseif ev=="ZONE_CHANGED_NEW_AREA" then
        if not A.context() then loot.reset() end
        if A.db.active and not A.db.active.dungeon and not A.context() then finish(nil,nil,true) end
        reconcile()
        schedule(true)
    elseif ev=="READY_CHECK" then schedule(true)
    elseif ev=="PLAYER_EQUIPMENT_CHANGED" or ev=="PLAYER_TALENT_UPDATE" then
        A.selfRefresh=true
        schedule(false)
    elseif ev=="GROUP_ROSTER_UPDATE" or ev=="PLAYER_GUILD_UPDATE" or ev=="UNIT_CONNECTION" then schedule(false) end
end
local function tick()
    if not A.db then return end
    local t=GetTime()
    local raid=A.context()
    local running=scope()
    if session and not running then closeSession() end
    local combat=A.combat()
    if clockStart then
        if not raid then finish(nil,nil,true)
        elseif raidEndDue and t>=raidEndDue and not combat then
            -- The local player can drop combat early. Leave a live encounter alone.
            local state=call(IsEncounterInProgress)
            if state==false then finish(nil,nil,true)
            elseif state==true then raidEndDue=t+3
            elseif t>=raidEndDue+7 and not call(UnitExists,"boss1") then finish(nil,nil,true) end
        end
        updateClock(t)
    end
    if not raid and not running and not A.open and not A.testing() and not A.db.active then
        if not combat and meter.pending() then meter.step(t,false) end
        if #A.order>0 then A.clearInspections() end
        if A.db.ownsLog or A.db.restoreAdvanced~=nil then release() end
        if A.changed then A.changed=false if A.paint then A.paint() end end
        return
    end
    if t>=nextClockCheck then syncClock() end
    if not combat then
        meter.step(t,running)
        if dungeonEndDue and t>=dungeonEndDue and A.db.active and A.db.active.dungeon
            and call(IsEncounterInProgress)~=true then finish(nil,nil,true) end
        if A.refreshAfter or (refreshAt>0 and t>=refreshAt) or t>=watch then
            local immediate=A.refreshAfter or refreshAt>0
            local full=force or A.refreshAfter
            force,refreshAt,A.refreshAfter,watch=false,0,false,t+12
            local active=A.db.active
            if active and now()-active.at>3 then
                local left=(active.dungeon and not A.inDungeon()) or (not active.dungeon and not A.context())
                if left or (not dungeonEndDue and not raidEndDue and call(IsEncounterInProgress)==false) then finish(nil,nil,true) end
            end
            reconcile()
            if running or A.context() or A.open or #A.order>0 or armed then A.roster(full or (armed and testSolo)) end
            if immediate then buffDue=0 end
        end
        if running or A.context() or A.open or armed then A.inspectNext() end
    end
    if #A.order>0 and (running or (not combat and (A.open or A.context() or armed))) then
        if t>=buffDue then poll(t)
        elseif session and t>=dirtyDue and next(dirty) then poll(t,dirty) end
    end
    if A.changed then A.changed=false if A.paint then A.paint() end end
end
local f=CreateFrame("Frame")
for _,name in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_LOGOUT","GROUP_ROSTER_UPDATE",
    "INSPECT_READY","READY_CHECK","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED",
    "LOOT_READY","LOOT_OPENED","ENCOUNTER_LOOT_RECEIVED","GET_ITEM_INFO_RECEIVED","INSTANCE_ENCOUNTER_ENGAGE_UNIT","PLAYER_TARGET_CHANGED",
    "ENCOUNTER_START","ENCOUNTER_END","BOSS_KILL","UNIT_DIED","PLAYER_EQUIPMENT_CHANGED","PLAYER_TALENT_UPDATE",
    "PLAYER_GUILD_UPDATE","ZONE_CHANGED_NEW_AREA","UNIT_CONNECTION","UNIT_AURA","DAMAGE_METER_RESET"}) do
    pcall(f.RegisterEvent,f,name)
end
f:SetScript("OnEvent",event)
if C_Timer and C_Timer.NewTicker then
    A.timer=C_Timer.NewTicker(.35,tick)
else
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt) elapsed=elapsed+dt if elapsed>=.35 then elapsed=0 tick() end end)
end
