-- Inspection is a single, rate-limited client resource. Do not change the
-- target, open a character window, or clear anyone else's inspect request.
local _, A = ...
local function plain(v)
    if issecretvalue and issecretvalue(v) then return false end
    if canaccessvalue and not canaccessvalue(v) then return false end
    return true
end
local function safe(v)
    if plain(v) then return v end
end
local function call(fn,...)
    if type(fn)~="function" then return nil end
    local ok,a,b,c,d,e=pcall(fn,...)
    if ok then return safe(a),safe(b),safe(c),safe(d),safe(e) end
end
local function now() return call(GetServerTime) or time() end
local function combat() return InCombatLockdown and InCombatLockdown() or false end
A.call,A.safe,A.plain,A.now,A.combat=call,safe,plain,now,combat
A.order,A.units={},{}
local due,waiting,quietUntil,started={},nil,0,false
local gearSlots={1,2,3,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19}
A.slots=gearSlots

-- Keep manual selections on the live GUID row only. A verified build takes
-- precedence. Neither selection nor reset touches actual talents or raid role.
A.builds={
    DRUID={"Balance","Feral (Cat)","Restoration","Feral (Bear)"},
    HUNTER={"Beast Mastery","Marksmanship","Survival"},
    MAGE={"Arcane","Fire","Frost"},
    PALADIN={"Holy","Protection","Retribution"},
    PRIEST={"Discipline","Holy","Shadow"},
    ROGUE={"Assassination","Combat","Subtlety"},
    SHAMAN={"Elemental","Enhancement","Restoration"},
    WARLOCK={"Affliction","Demonology","Destruction"},
    WARRIOR={"Arms","Fury","Protection"},
}
local ids={DRUID={102,103,105,104},HUNTER={253,254,255},MAGE={62,63,64},
    PALADIN={65,66,70},PRIEST={256,257,258},ROGUE={259,260,261},
    SHAMAN={262,263,264},WARLOCK={265,266,267},WARRIOR={71,72,73}}
local function fallbackSpec(unit,class)
    if unit=="player" then return end
    local id=call(GetInspectSpecialization or (C_SpecializationInfo and C_SpecializationInfo.GetInspectSpecialization),unit)
    if id then
        if class=="DRUID" and id==103 then return "Feral Combat" end
        for i,v in ipairs(ids[class] or {}) do if v==id then return A.builds[class][i] end end
    end
end
-- Inspect gear and record role information without bundling third-party item data.
local function clearBiS(r)
    r.bis,r.bisNote,r.bisMeta,r.bisSource,r.bisSpec,r.bisBasis=nil,nil,nil,nil,nil,nil
    r.bisPersonal,r.bisRaid,r.bisPersonalMeta=nil,nil,nil
end
local function updateBiS(r)
    clearBiS(r)
    local spec,basis=r.bisBuild or r.spec,r.bisBuild and "Officer selection" or r.specSource
    if r.class=="DRUID" and (spec=="Feral Combat" or spec=="Feral") then
        if r.role=="TANK" then spec,basis="Feral (Bear)","Tank role"
        elseif r.role=="DAMAGER" then spec,basis="Feral (Cat)","Damage role" end
    end
    r.bisSpec,r.bisBasis=spec,basis
end
function A.chooseGearBuild(r,spec)
    if combat() or A.db.active or not r or A.db.roster[r.guid]~=r or not r.spec
        or r.specSource=="Officer selection" or call(UnitGUID,A.units[r.guid])~=r.guid then return end
    if spec then
        local found=false
        for _,name in ipairs(A.builds[r.class] or {}) do if name==spec then found=true break end end
        if not found then return end
    end
    r.bisBuild=spec
    updateBiS(r)
    A.db.rosterAt=now()
    A.changed=true
    return true
end
function A.chooseSpec(r,spec)
    if combat() or A.db.active or not r or A.db.roster[r.guid]~=r or
        not A.units[r.guid] or call(UnitGUID,A.units[r.guid])~=r.guid then return end
    if r.spec and r.specSource~="Officer selection" and r.specSource~="Roster fallback" then return end
    if spec then
        local found=false
        for _,name in ipairs(A.builds[r.class] or {}) do if name==spec then found=true break end end
        if not found then return end
    end
    r.spec,r.specSource=spec,spec and "Officer selection" or nil
    r.bisBuild=nil
    updateBiS(r)
    A.db.rosterAt=now()
    A.changed=true
    return true
end

local function nameOf(unit)
    -- Forever's second UnitName result is the surname.
    local first,last=call(UnitName,unit)
    if first and first~="" and first~=UNKNOWNOBJECT and first~=UNKNOWN then
        if first:find(" ",1,true) then return first end
        if last and last~="" and last~=UNKNOWNOBJECT and last~=UNKNOWN then return first.." "..last end
    end
    local full=call(GetUnitName,unit,true)
    if full and full~="" and full~=UNKNOWN and full~=UNKNOWNOBJECT then
        return (full:gsub("^([^%- ]+)%-([^%- ]+)$","%1 %2"))
    end
    return first or "Unknown"
end

local function membership(unit,guid)
    local own=call(GetGuildInfo,"player")
    local guild=call(GetGuildInfo,unit)
    local member=call(UnitIsInMyGuild,unit)
    local byID=call(IsGuildMember,guid)
    if member==true or byID==true or (own and own~="" and guild==own) then return guild or own,"Guild" end
    if not own or own=="" then return guild,"Unknown" end
    if (guild and guild~="") or member==false or byID==false then return guild,"PUG" end
    return guild,"Unknown"
end

-- Only use an inspect config for another player. Never fill an empty
-- inspected build from the player's own active talents.
local function readTrees(self)
    local T,S=C_Traits,C_SpecializationInfo
    if not T then return end
    local cfg
    if self then
        local group=S and call(S.GetActiveSpecGroup)
        cfg=group and call(S.GetCombatConfigIDForSpecGroup,group)
        cfg=cfg or (C_ClassTalents and call(C_ClassTalents.GetActiveConfigID))
    else
        cfg=Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID
    end
    if not cfg then return end
    local info=call(T.GetConfigInfo,cfg)
    local tree=info and info.treeIDs and safe(info.treeIDs[1])
    if not tree then return end
    local groups=call(T.GetGroupDisplayInfoByTreeID,tree)
    local nodes=call(T.GetTreeNodes,tree)
    if not groups or not nodes then return end
    local trees,lookup={},{}
    for _,g in ipairs(groups) do
        if safe(g.groupID) and safe(g.displayName) then
            local t={name=g.displayName,points=0,order=safe(g.orderIndex) or 0,nodes={}}
            trees[#trees+1]=t
            lookup[g.groupID]=t
        end
    end
    if #trees~=3 then return end
    table.sort(trees,function(a,b) return a.order<b.order end)
    for _,node in ipairs(nodes) do
        local n=call(T.GetNodeInfo,cfg,node)
        if n and n.isVisible~=false then
            for _,gid in ipairs(n.groupIDs or {}) do
                local t=lookup[gid]
                if t then
                    local rank=safe(n.ranksPurchased) or safe(n.currentRank)
                    if (not rank or rank==0) and safe(n.activeRank) then rank=n.activeRank end
                    if not rank or not safe(n.posY) or not safe(n.posX) then return end
                    t.nodes[#t.nodes+1]={x=n.posX,y=n.posY,rank=rank,id=node}
                    t.points=t.points+rank
                    break
                end
            end
        end
    end
    local best,tied=nil,false
    for _,t in ipairs(trees) do
        if #t.nodes==0 then return end
        table.sort(t.nodes,function(a,b) if a.y==b.y then return a.x<b.x end return a.y<b.y end)
        t.ranks={}
        for i,n in ipairs(t.nodes) do t.ranks[i]=n.rank end
        t.nodes,t.order=nil,nil
        if not best or t.points>best.points then best,tied=t,false
        elseif t.points==best.points then tied=true end
    end
    if not best or best.points==0 then return end
    return trees,not tied and best.name or nil
end

local function itemLevel(ref,id)
    local C=C_Item or {}
    local level=call(C.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo,ref)
    if type(level)~="number" or level<=0 then
        local _,_,_,base=call(C.GetItemInfo or GetItemInfo,ref)
        level=base
    end
    if type(level)=="number" and level>0 then return level end
    if id then call(C.RequestLoadItemDataByID,id) end
end
local function readSlot(fn,unit,slot)
    if type(fn)~="function" then return nil,false end
    local ok,v=pcall(fn,unit,slot)
    if not ok or not plain(v) then return nil,false end
    return v,true
end
local function equipment(unit,r)
    local items,ids,levels,enchants={},{},{},{}
    local slots,coverage,count,total,unreadable=17,0,0,0,false
    local tabard
    for _,s in ipairs(gearSlots) do
        local link,gotLink=readSlot(GetInventoryItemLink,unit,s)
        local id,gotID=readSlot(GetInventoryItemID,unit,s)
        if type(link)~="string" or not link:find("item:%d+") then link=nil end
        if type(id)~="number" or id<=0 then id=nil end
        local linkedID=link and tonumber(link:match("item:(%d+)"))
        if id and linkedID and id~=linkedID then return false end
        id=id or linkedID
        if id then
            ids[s],items[s]=id,link or id
            if link then enchants[s]=tonumber((link:match("item:%d+:(%d+)"))) or 0 end
            if s==19 then tabard=true
            else
                count=count+1
                local ilvl=itemLevel(items[s],id)
                if ilvl then
                    coverage,total=coverage+1,total+ilvl
                    levels[s]=ilvl
                end
            end
        elseif s==19 then
            if gotID and (gotLink or not GetInventoryItemLink) then tabard=false end
        elseif not gotID or (GetInventoryItemLink and not gotLink) then unreadable=true end
    end
    if count==0 or call(UnitGUID,unit)~=r.guid then return false end
    if ids[16] and not ids[17] then
        local _,_,_,where=call((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant,ids[16])
        if where=="INVTYPE_2HWEAPON" then slots=slots-1 end
    end
    r.items,r.itemIDs,r.levels,r.enchants=items,ids,levels,enchants
    r.slots,r.coverage,r.equipped,r.scanned=slots,coverage,count,now()
    r.score=nil
    -- The score is the mean level of equipped combat items. A missing
    -- item is exposed in the coverage column. Pending levels never count as 0.
    if count==coverage and not unreadable then r.score=math.floor(10*total/count+.5)/10 end
    if not unreadable then r.tabard=tabard else r.tabard=nil end
    local ok,trees,spec=pcall(readTrees,unit=="player")
    r.talents=ok and trees or nil
    local build=(ok and spec) or fallbackSpec(unit,r.class)
    -- Use Shadow for the Shadow Magic tree.
    -- Keep the original tree in r.talents for inspection details.
    if r.class=="PRIEST" and build=="Shadow Magic" then build="Shadow" end
    r.guild,r.affiliation=membership(unit,r.guid)
    if not build and r.specSource~="Officer selection" then
        r.bisBuild,r.spec,r.specSource=nil,nil,nil
    elseif build then
        if build~=r.spec then r.bisBuild=nil end
        r.spec,r.specSource=build,"Inspection"
    end
    updateBiS(r)
    if not r.score then r.status="Loading gear"
    elseif r.tabard==nil then r.status="Tabard unknown"
    elseif count<slots then r.status="Check slots"
    else r.status="Scanned" end
    return true
end

local function visibleInspect()
    return (InspectFrame and InspectFrame:IsShown()) or (InspectPaperDollFrame and InspectPaperDollFrame:IsShown())
end
local function countRaid()
    local n=call(GetNumGroupMembers) or 0
    return math.min(40,n),call(IsInRaid)==true
end
function A.context()
    -- A raid group can also be outdoors, in a battleground or inside a dungeon.
    -- Trust the instance type, independent of localized raid and encounter names.
    local inside,instance=call(IsInInstance)
    return inside==true and instance=="raid"
end
function A.clearInspections()
    -- Discard only our own pending work. Do not clear other addons' inspect requests.
    A.units,A.order,due,waiting={},{},{},nil
    A.expected,A.refreshAfter=nil,nil
end
function A.roster(force)
    if combat() then A.refreshAfter=true return end
    local d=A.db
    local n,raid=countRaid()
    if (not raid and n<2) and not force and not A.open and not A.context() then
        -- Keep the last group for export after the player leaves it.
        A.units,A.order,due,waiting={},{},{},nil
        return
    end
    local old,rows,units,order=d.roster,{},{},{}
    local me=call(UnitGUID,"player")
    local function capture(unit,party)
        local guid=call(UnitGUID,unit)
        if not guid or rows[guid] then return end
        if guid==me then unit="player" end
        local r=old[guid] or {guid=guid,status="Queued"}
        r.name=nameOf(unit)
        local _,class=call(UnitClass,unit)
        local _,race=call(UnitRace,unit)
        r.level,r.class,r.race=call(UnitLevel,unit),class or r.class,race or r.race
        local oldRole=r.role
        r.role,r.party=call(UnitGroupRolesAssigned,unit),party
        if oldRole~=r.role and r.class=="DRUID" and r.scanned then updateBiS(r) end
        r.guild,r.affiliation=membership(unit,guid)
        if not started or not A.units[guid] then
            -- Do not carry a prior session's verified gear into a new pull.
            r.status,r.score,r.scanned,r.tabard="Queued",nil,nil,nil
            clearBiS(r)
            r.bisBuild=nil
            r.items,r.itemIDs,r.levels,r.enchants=nil,nil,nil,nil
            r.coverage,r.equipped,r.slots,r.spec,r.talents,r.specSource=nil,nil,nil,nil,nil,nil
        end
        rows[guid],units[guid]=r,unit
        order[#order+1]=guid
        if force or not due[guid] then due[guid]=0 end
    end
    if raid then
        for i=1,n do
            local _,_,party=call(GetRaidRosterInfo,i)
            capture("raid"..i,party)
        end
    elseif n>1 then
        for i=1,n-1 do capture("party"..i,1) end
    end
    capture("player",1)
    if #order==0 then return end
    for guid in pairs(due) do if not rows[guid] then due[guid]=nil end end
    if waiting and units[waiting.guid]~=waiting.unit then waiting=nil end
    d.roster,d.rosterAt=rows,now()
    A.units,A.order=units,order
    A.expected=math.max(n,1)
    started=true
    if me and rows[me] and (A.selfRefresh or (due[me] or 0)<=GetTime()) then
        A.selfRefresh=nil
        local r=rows[me]
        if not equipment("player",r) then r.status="Loading gear" end
        due[me]=GetTime()+(r.score and 60 or 4)
    end
    A.changed=true
end

local function retry(guid,state,delay)
    local r=A.db.roster[guid]
    if r then r.status=state due[guid]=GetTime()+delay end
    A.changed=true
end
function A.inspectReady(value)
    local guid=safe(value)
    if not waiting or not guid or waiting.guid~=guid then
        quietUntil=GetTime()+2
        return
    end
    local unit=waiting.unit
    waiting=nil
    local r=A.db.roster[guid]
    if A.units[guid]~=unit or call(UnitGUID,unit)~=guid or not r then
        A.refreshAfter=true
        return
    end
    if combat() or visibleInspect() then
        retry(guid,"Waiting",3)
        return
    end
    if not equipment(unit,r) then retry(guid,"Retrying",7) return end
    A.db.rosterAt=now()
    due[guid]=GetTime()+((not r.score or r.tabard==nil) and 8 or 180)
    A.changed=true
end
local cursor=0
function A.inspectNext()
    if combat() then return end
    local clock=GetTime()
    if waiting then
        if waiting.expires>clock then return end
        retry(waiting.guid,"Retrying",12)
        waiting=nil
    end
    if clock<quietUntil or #A.order==0 or visibleInspect() then return end
    for _=1,#A.order do
        cursor=cursor%#A.order+1
        local guid=A.order[cursor]
        local unit,r=A.units[guid],A.db.roster[guid]
        if unit and r and (due[guid] or 0)<=clock then
            if call(UnitGUID,unit)~=guid then
                A.refreshAfter=true
            elseif unit=="player" then
                if not equipment(unit,r) then r.status="Loading gear" end
                due[guid]=clock+(r.score and 60 or 4)
                A.changed=true
            elseif call(UnitIsConnected,unit)==false then retry(guid,"Offline",12)
            elseif call(UnitAffectingCombat,unit)==true then retry(guid,"In combat",5)
            elseif not CanInspect or not NotifyInspect then retry(guid,"Unavailable",30)
            elseif call(CanInspect,unit)~=true or call(CheckInteractDistance,unit,1)==false then
                retry(guid,"Out of range",5)
            else
                waiting={guid=guid,unit=unit,expires=clock+5}
                quietUntil=clock+1.8
                r.status="Inspecting"
                local ok,sent=pcall(NotifyInspect,unit)
                if not ok or safe(sent)==false then waiting=nil retry(guid,"Retrying",8) end
                A.changed=true
                return
            end
        end
    end
end

-- Read the helpful auras the client exposes. No buffs are cast or removed.
-- Only recognized families leave this file. The short snapshot cache stays in memory.
local _,A=...
do
    local byID,byName,flasks={},{},{}
    local order={"Mark","Fortitude","Intellect","Kings","Might","Wisdom","Spirit","Battle Shout","Well Fed"}
    local function family(key,ids,...)
        for _,id in ipairs(ids) do byID[id]=key end
        for i=1,select("#",...) do byName[select(i,...):lower()]=key end
    end
    -- Spell effects, not items or crafting recipes. The 1293743 spell tooltip
    -- can repeat the name of Accuracy. The consumable mapping distinguishes it.
    local function flask(id,name)
        local label="Flask of "..name
        flasks[label]=true
        family(label,{id},label,name)
    end
    flask(17626,"the Titans")
    flask(17627,"Distilled Wisdom")
    flask(17628,"Supreme Power")
    flask(17629,"Chromatic Resistance")
    flask(1293740,"Natural Accuracy")
    flask(1293741,"Natural Aggression")
    flask(1293742,"Natural Precision")
    flask(1293743,"Natural Swiftness")
    family("Mark",{1126,5232,5234,6756,8907,9884,9885,21849,21850},"Mark of the Wild","Gift of the Wild")
    family("Fortitude",{1243,1244,1245,2791,10937,10938,21562,21564},"Power Word: Fortitude","Prayer of Fortitude")
    family("Intellect",{1459,1460,1461,10156,10157,23028},"Arcane Intellect","Arcane Brilliance")
    family("Kings",{20217,25898,1213408},"Blessing of Kings","Greater Blessing of Kings")
    family("Might",{19740,19834,19835,19836,19837,19838,25291,25782,25916},"Blessing of Might","Greater Blessing of Might")
    family("Wisdom",{19742,19850,19852,19853,19854,25290,25894,25918},"Blessing of Wisdom","Greater Blessing of Wisdom")
    family("Spirit",{14752,14818,14819,27841,27681},"Divine Spirit","Prayer of Spirit")
    family("Battle Shout",{5242,6192,6673,11549,11550,11551,25289},"Battle Shout")
    family("Well Fed",{19705,19710,24799,24870,25941,1225778,1225779,1225780,1248406,1248420,1248421,
        1248422,1248688,1249519,1249520,1249521,1249523,1249907,1249926,1249927,1294007,1319310},"Well Fed")
    local function yes(v) return v==true or v==1 end
    local function no(v) return v==false or v==0 end
    -- A range check can be unavailable even when the unit's buffs are readable.
    -- "visible" permits positive observations only. Never infer a missing flask
    -- from an uncertain distance, a stale gear inspection or an incomplete read.
    local function present(unit,guid)
        if not unit or A.call(UnitGUID,unit)~=guid then return nil,"Roster changed" end
        local connected=A.call(UnitIsConnected,unit)
        if not yes(connected) then return nil,no(connected) and "Offline" or "Connection unknown" end
        if UnitIsDeadOrGhost then
            local dead=A.call(UnitIsDeadOrGhost,unit)
            if not no(dead) then return nil,yes(dead) and "Dead or ghost" or "Life status unknown" end
        end
        if unit=="player" then return "near" end
        local visible=A.call(UnitIsVisible,unit)
        if no(visible) then return nil,"Player not visible" end
        local inRange,checked=A.call(UnitInRange,unit)
        if yes(checked) and no(inRange) then return nil,"Outside buff range" end
        if yes(inRange) and not no(checked) then return "near" end
        if not A.combat() and yes(A.call(CheckInteractDistance,unit,1)) then return "near" end
        if yes(visible) then return "visible","Range unconfirmed" end
        return nil,"Visibility and range unknown"
    end
    local function read(unit)
        local modern=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
        local legacy=UnitBuff or UnitAura
        if not modern and not legacy then return nil,nil,"Buff API unavailable" end
        local seen,partial={}
        for i=1,128 do
            local name,id,expiry
            if modern then
                local a=modern(unit,i,"HELPFUL")
                if not A.plain(a) then return seen,i-1,"Restricted buff data" end
                if a==nil then return seen,i-1,partial end
                name,id,expiry=a.name,a.spellId,a.expirationTime
            else
                local icon,count,kind,duration,source,stealable,personal
                name,icon,count,kind,duration,expiry,source,stealable,personal,id=legacy(unit,i,"HELPFUL")
                if not A.plain(name) then return seen,i-1,"Restricted buff data" end
                if name==nil then return seen,i-1,partial end
            end
            if not A.plain(name) or not A.plain(id) or not A.plain(expiry) then
                partial="Restricted buff data"
            elseif type(id)~="number" and (type(name)~="string" or name=="") then
                partial="Incomplete buff data"
            else
                -- Reject item and recipe IDs even when the English name matches.
                local recipe=type(id)=="number" and ((id>=17634 and id<=17638) or (id>=1293559 and id<=1293562)
                    or (id>=13510 and id<=13513) or (id>=274273 and id<=274276))
                local k=not recipe and (byID[id] or (type(name)=="string" and byName[name:lower()]))
                if k then seen[k]=type(expiry)=="number" and expiry or 0 end
            end
        end
        return nil,nil,"Buff list truncated"
    end
    local function classify(r,seen,providers,complete,grouped,clock,now)
        local good,missing={},{}
        local function has(k)
            local expires=seen[k]
            return expires and (expires==0 or expires>clock)
        end
        for name in pairs(flasks) do
            if has(name) then
                r.flask=name
                -- expirationTime is on the client's monotonic clock. Convert
                -- once for storage so timestamps remain valid after logout.
                if seen[name]>0 then r.flaskExpires=now+math.floor(seen[name]-clock+.5) end
                break
            end
        end
        r.flaskStatus=r.flask and "Active" or complete and "Missing" or "Unknown"
        for _,k in ipairs(order) do if has(k) then good[#good+1]=k end end
        if #good>0 then r.buffList=table.concat(good,", ") end
        local c,s=r.class,r.spec
        if not grouped or not c then return end
        local feral=c=="DRUID" and (s=="Feral Combat" or s=="Guardian" or s=="Feral" or s=="Feral (Cat)" or s=="Feral (Bear)")
        local mana=c~="ROGUE" and c~="WARRIOR" and not feral
        local physical=not mana or c=="HUNTER" or (c=="SHAMAN" and (not s or s=="Enhancement"))
            or (c=="PALADIN" and s~="Holy") or (c=="DRUID" and not s)
        if providers.DRUID and not has("Mark") then missing[#missing+1]="Mark" end
        if providers.PRIEST and not has("Fortitude") then missing[#missing+1]="Fortitude" end
        if mana and providers.MAGE and not has("Intellect") then missing[#missing+1]="Intellect" end
        if providers.PALADIN and not (has("Kings") or (physical and has("Might")) or (mana and has("Wisdom"))) then
            missing[#missing+1]="Blessing"
        end
        if #missing==0 then r.buffStatus="Ready"
        elseif complete then r.buffStatus="Missing" r.missingBuffs=table.concat(missing,", ") end
    end
    local recent={}
    function A.checkBuffs(rows,units,atPull,focus)
        local now,clock=A.now(),GetTime()
        local visible,reasons,providers,n={},{},{},0
        for guid,r in pairs(rows) do
            visible[guid],reasons[guid]=present(units[guid],guid)
            if visible[guid]=="near" then
                n=n+1
                if r.class then providers[r.class]=true end
            elseif not visible[guid] then recent[guid]=nil end
        end
        local restricted=C_Secrets and C_Secrets.ShouldAurasBeSecret
            and A.call(C_Secrets.ShouldAurasBeSecret)~=false
        local combat=A.combat()
        for guid,r in pairs(rows) do
          if not focus or focus[guid] then
            r.flask,r.missingBuffs,r.buffList,r.buffAt,r.buffAge=nil,nil,nil,nil,nil
            r.flaskExpires,r.buffReason=nil,reasons[guid]
            r.buffStatus,r.flaskStatus,r.buffSource="Unknown","Unknown","Unknown"
            if visible[guid] then
                local ok,seen,count,partial
                if not restricted then ok,seen,count,partial=pcall(read,units[guid]) end
                local state,reason=present(units[guid],guid)
                local complete=visible[guid]=="near" and state=="near" and not partial
                if not state then
                    r.buffReason=reason
                    recent[guid]=nil
                elseif ok and seen and (complete or next(seen)) and not ((combat or atPull) and count==0) then
                    r.buffAt,r.buffAge,r.buffSource=now,0,"Live"
                    classify(r,seen,providers,complete,n>1,clock,now)
                    r.buffReason=partial or reason or reasons[guid]
                    if not combat and not atPull then recent[guid]={at=now,seen=seen} end
                else
                    r.buffReason=restricted and "Buffs restricted by WoW" or not ok and "Buff read failed"
                        or partial or reason or reasons[guid] or "No buff data during combat"
                    -- Preserve only recent positive observations when combat locks
                    -- aura access. A pre-pull absence cannot prove a missed buff.
                    local last=atPull and recent[guid]
                    local age=last and now-last.at
                    if age and age>=0 and age<=15 then
                        r.buffAt,r.buffAge,r.buffSource=last.at,age,"Pre-pull"
                        r.buffReason="Pre-pull check only"
                        classify(r,last.seen,providers,false,n>1,clock,now)
                    end
                end
            end
          end
        end
        for guid,last in pairs(recent) do if not rows[guid] or now-last.at>15 then recent[guid]=nil end end
    end
end
