local _,A=...
local G=A.Glass
local W,H=1024,608
local Review={}
local root,launch,view,selected,page,focus=nil,nil,"roster",nil,1,nil
local teal,muted,warm="|cff7ce6c8","|cffa3b9cf","|cffffbd83"
local col={26,194,253,365,508,570,628,717,804,872}
local wid={162,54,108,138,59,54,84,84,65,92}
local pastCol={19,275,375,477,562,656,739,820}
local pastWid={250,94,94,80,89,78,78,188}
local function layout(fields,history,offset,y)
    local xs,widths=history and pastCol or col,history and pastWid or wid
    for i,f in ipairs(fields) do
        f:SetShown(xs[i]~=nil)
        if xs[i] then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT",xs[i]-offset,-y)
            f:SetWidth(widths[i])
        end
    end
end
local function flask(r)
    if r.flaskStatus=="Active" then return teal.."Yes|r" end
    if r.flaskStatus=="Missing" then return "|cffff9581No|r" end
    return muted.."?|r"
end
local function buffs(r)
    if r.buffStatus=="Ready" then return teal.."Ready|r" end
    if r.missingBuffs and r.missingBuffs~="" then
        local _,commas=r.missingBuffs:gsub(",","")
        local label=#r.missingBuffs>15 and (commas+1).." missing" or r.missingBuffs
        return warm..label.."|r"
    end
    return muted.."?|r"
end
local slotNames={"Head","Neck","Shoulder","Shirt","Chest","Waist","Legs","Feet","Wrist",
    "Hands","Finger 1","Finger 2","Trinket 1","Trinket 2","Back","Main hand","Off hand","Ranged","Tabard"}
local small="GameFontHighlightSmall"
local function tint(color,text) return color..tostring(text).."|r" end
local function when(at,off) return A.serverTime(at,off,true,false) end
local function stamp(at,off) return A.serverTime(at,off,false,true) end
local red="|cffff8986"
local function buildName(r) return r.bisSpec or r.bisBuild or r.spec or r.class or "Unknown" end
local function tabard(r)
    if r.tabard==true then
        local id=r.itemIDs and tonumber(r.itemIDs[19] or r.itemIDs["19"])
        if id and id>0 then return tint(teal,id==5976 and "Guild" or "Other") end
        return tint(teal,"Yes")
    end
    if r.tabard==false then return tint(warm,"No") end
    return tint(muted,"?") 
end
local function median(rows)
    local levels={}
    for _,r in pairs(rows) do
        if r.score and r.slots and r.coverage==r.slots and not (r.age and r.age>300) then levels[#levels+1]=r.score end
    end
    if #levels<2 then return end
    table.sort(levels)
    return (levels[math.ceil(#levels/2)]+levels[math.floor(#levels/2)+1])/2
end
local function score(r,ref)
    if not r.score then return tint(muted,"—") end
    local v=string.format("%.1f",r.score)
    if not ref or r.coverage~=r.slots then return tint("|cff94c8ff",v) end
    local d=r.score-ref
    if math.abs(d)<.05 then return tint("|cff94c8ff",v.."  =") end
    return tint(d>0 and teal or warm,v..string.format("  %+.1f",d))
end
local function coverage(r)
    return r.slots and (r.coverage or 0).."/"..r.slots or "—"
end
local function result(p)
    if p.incomplete or p.kill==nil then return tint(muted,"Partial") end
    return p.kill and tint(teal,"Kill") or tint(warm,"Wipe")
end
local function shortDuration(s) return string.format("%d:%02d",math.floor((s or 0)/60),(s or 0)%60) end
local function note(owner,title,...)
    if not GameTooltip then return end
    local g=GameTooltip
    g:SetOwner(owner,"ANCHOR_LEFT")
    g:SetText(title,.88,.94,1)
    for i=1,select("#",...) do
        local line=select(i,...)
        if line then g:AddLine(line,.73,.84,.94,true) end
    end
    g:Show()
end
local function leave(b)
    if GameTooltip and GameTooltip:IsOwned(b) then GameTooltip:Hide() end
end
local function tip(b,title,...)
    local lines={...}
    b:SetScript("OnEnter",function(self) note(self,title,unpack(lines)) end)
    b:SetScript("OnLeave",leave)
end
local function members(players)
    local list={}
    for _,r in pairs(players) do list[#list+1]=r end
    table.sort(list,function(a,b)
        if (a.party or 1)~=(b.party or 1) then return (a.party or 1)<(b.party or 1) end
        if a.name==b.name then return a.guid<b.guid end
        return a.name<b.name
    end)
    return list
end
local function counts(players)
    local n,ready,guild,pug,yes,no=0,0,0,0,0,0
    for _,r in pairs(players) do
        n=n+1
        if r.score then ready=ready+1 end
        if r.affiliation=="Guild" then guild=guild+1 elseif r.affiliation=="PUG" then pug=pug+1 end
        if r.tabard==true then yes=yes+1 elseif r.tabard==false then no=no+1 end
    end
    return n,ready,guild,pug,yes,no
end
local function checkpoint(r)
    if r.age and r.age>300 then return tint(warm,"Older gear") end
    if not selected and r.scanned and A.now()-r.scanned>300 then return tint(warm,"Older gear") end
    if r.status=="Scanned" then return tint(teal,"Scanned") end
    return r.status or "Queued"
end
local function showInfo(b)
    local r=b.raider
    local p=b.pull
    if p and not r then
        note(b,p.boss,(p.zone or "Raid").."   •   "..when(p.at),"Click for the roster and equipment on this pull.")
        return
    end
    if not r or not GameTooltip then return end
    local g=GameTooltip
    g:SetOwner(b,"ANCHOR_LEFT")
    g:SetText(r.name,.75,.88,1)
    g:AddDoubleLine(buildName(r),"Item level  "..score(r),.85,.9,1,.6,.8,.97)
    g:AddDoubleLine("Flask",r.flask and (r.flask:gsub("Flask of ","")) or flask(r),.64,.77,.9,.94,.92,.76)
    if r.buffReason and (r.flaskStatus=="Unknown" or r.buffStatus=="Unknown") then
        g:AddDoubleLine("Buff check",r.buffReason,.64,.77,.9,1,.79,.49)
    elseif r.buffStatus=="Unknown" and r.buffSource=="Live" then
        g:AddDoubleLine("Buff check","Waiting for group data",.64,.77,.9,1,.79,.49)
    end
    if r.flaskExpires then g:AddDoubleLine("Expires",stamp(r.flaskExpires,p and p.serverOffsetMinutes),.64,.77,.9,.9,.93,1) end
    if r.missingBuffs then g:AddLine("Missing   "..r.missingBuffs,1,.67,.54,true) end
    g:AddDoubleLine("Tabard",tabard(r),.64,.77,.9,.9,.93,1)
    g:AddLine("Inspected   "..when(r.scanned,p and p.serverOffsetMinutes),.62,.75,.87)
    g:Show()
end
local function setPage(mode,pull,player)
    if root and root.picker then root.picker:Hide() end
    view,selected,focus,page=mode,pull,player,1
    if root then root.notice=nil end
    if mode=="review" then Review.reset() end
    A.paint()
end
local function choose(b)
    local box=root.picker
    if not box or not box:IsShown() then return end
    local apply=box.gearOnly and A.chooseGearBuild or A.chooseSpec
    if not apply(box.player,b.choice) then root.notice="Build available or roster changed. Check the player again." end
    box:Hide()
    A.paint()
end
local function pick(r)
    if view~="roster" or A.combat() or A.db.active or not A.builds[r.class] or A.db.roster[r.guid]~=r then return end
    local box=root.picker
    if not box then
        box=CreateFrame("Frame",nil,root)
        root.picker=box
        box:SetSize(344,264)
        box:SetPoint("CENTER")
        if box.SetFrameLevel then box:SetFrameLevel(root:GetFrameLevel()+12) end
        box:EnableMouse(true)
        G.panel(box,344,264,14)
        box.heading=G.label(box,16,15,283,"GameFontNormalLarge")
        G.close(box,305,10,function() box:Hide() end)
        box.note=G.label(box,16,47,318,small)
        box.options={}
        for i=1,4 do box.options[i]=G.button(box,16,68+(i-1)*35,312,"",choose,"tab",29) end
        box.reset=G.button(box,16,218,312,"Clear selection and use inspection",choose,nil,29)
    end
    box.player=r
    box.heading:SetText(r.name)
    local locked=r.spec and r.specSource~="Officer selection" and r.specSource~="Roster fallback"
    box.gearOnly=locked
    box.note:SetText(locked and ("Build override   •   Inspected "..r.spec) or "This group only   •   Inspection takes priority")
    for i,b in ipairs(box.options) do
        local name=A.builds[r.class][i]
        b.choice=name
        b:SetText(name or "")
        b:SetShown(name~=nil)
        b:SetEnabled(name~=(r.bisBuild or r.spec))
    end
    box.reset:SetEnabled(r.bisBuild~=nil or r.specSource=="Officer selection")
    box:Show()
end
local function rowClick(b,key)
    if key=="RightButton" then
        if b.raider and b.held==b.raider then leave(b) pick(b.raider) end
        b.held=nil
        return
    end
    if b.raider and not focus then leave(b) setPage("history",nil,b.raider)
    elseif b.pull then setPage("history",b.pull,nil) end
end
local function row(parent,i)
    local b=CreateFrame("Button",nil,parent)
    b:SetPoint("TOPLEFT",12,-(191+(i-1)*32))
    b:SetSize(W-24,30)
    b.shade=G.round(b,0,0,W-24,30,5,-3)
    b.shade:SetColorTexture(.52,.73,.95,i%2==1 and .066 or .022)
    G.hover(b,W-24,30,5)
    b.fields={}
    for j,x in ipairs(col) do b.fields[j]=G.label(b,x-12,8,wid[j],j==1 and "GameFontHighlight" or small) end
    b.gear=G.button(b,W-80,4,52,"Gear",function() if b.raider then Review.openGear(b.raider,b.pull or selected) end end,nil,22)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b:SetScript("OnMouseDown",function(self) self.held=self.raider end)
    b:SetScript("OnClick",rowClick)
    b:SetScript("OnEnter",showInfo)
    b:SetScript("OnLeave",leave)
    return b
end
local function updateRow(b,entry,history,ref)
    b.median=ref
    b.raider,b.pull=nil,nil
    if not entry then b:Hide() return end
    b:Show()
    b.gear:SetShown(not history)
    local content,color
    if history then
        local p=entry
        local n,count,_,_,yes,no=counts(p.players)
        local title=p.boss
        b.pull=p
        if focus then
            local r=Review.pullGear(p,p.players[focus.guid],focus.guid)
            b.raider=r
            content={title,result(p),shortDuration(p.duration),flask(r),score(r),tabard(r),r.affiliation,when(p.at,p.serverOffsetMinutes)}
        else
            content={title,result(p),shortDuration(p.duration),n,count.."/"..n,no.." missing",p.size or n,when(p.at,p.serverOffsetMinutes)}
        end
    else
        local r=entry
        b.raider=r
        color=(RAID_CLASS_COLORS or {})[r.class]
        local planned=r.specSource=="Roster fallback" or r.bisBasis=="Roster fallback"
        local build=(r.bisBuild or planned or r.specSource=="Officer selection") and tint(warm,"* "..buildName(r)) or buildName(r)
        content={r.name,flask(r),buffs(r),build or (LOCALIZED_CLASS_NAMES_MALE or {})[r.class] or r.class or "?",
            r.affiliation,tabard(r),score(r,ref),tostring(r.party or "—"),coverage(r),checkpoint(r)}
    end
    if color then b.fields[1]:SetTextColor(.23+.77*color.r,.23+.77*color.g,.23+.77*color.b)
    else b.fields[1]:SetTextColor(.9,.94,1) end
    for j,f in ipairs(b.fields) do f:SetText(content[j] or "—") end
end
local function turn(delta)
    if view=="review" then Review.turn(delta) return end
    page=math.max(1,math.min(page+delta,root.pages or 1))
    A.paint()
end
-- The ledger keeps dungeon captures separate. Only raid pulls enter raid views.
local function isRaidPull(p)
    return not p.dungeon and not p.test and p.kind~="dungeon" and p.kind~="test"
end
function A.paint()
    local d=A.db
    if not launch or not d then return end
    local log,active=A.logState()
    local locked=A.combat()
    if active then launch.light:SetVertexColor(.4,.98,.77)
    elseif active==false then launch.light:SetVertexColor(1,.65,.42)
    else launch.light:SetVertexColor(.5,.7,.94) end
    if not A.open then return end
    local p=root
    if p.picker and p.picker:IsShown() and (locked or d.active or d.roster[p.picker.player.guid]~=p.picker.player) then p.picker:Hide() end
    p.state:SetText(tint(active and teal or active==false and warm or muted,log))
    p.rescan:SetEnabled(not locked)
    p.logging:SetText(d.autoLog and "Auto log on" or "Auto log off")
    p.logging:SetEnabled(not locked and not d.active and not A.testing())
    p.report:SetEnabled(not locked and not d.active and not A.testing())
    p.days:SetEnabled(view~="review" or Review.sub~=nil)
    p.live:SetEnabled(view~="roster")
    p.past:SetEnabled(view~="history" or selected~=nil or focus~=nil)
    local total=0
    for _,pull in ipairs(d.pulls) do if isRaidPull(pull) then total=total+1 end end
    p.past:SetText("Pull history ("..total..")")
    p.body:SetShown(view~="review")
    if p.review then p.review:SetShown(view=="review") end
    if view=="review" then Review.paint(p) return end
    local history=view=="history" and not selected
    local players=selected and Review.pullPlayers(selected) or d.roster
    local n,ready,guild,pug,yes,no=counts(players)
    local expected=selected and n or math.max(A.expected or 0,n)
    local list,headers={},nil
    if history then
        for i=#d.pulls,1,-1 do
            local e=d.pulls[i]
            if isRaidPull(e) and (not focus or e.players[focus.guid]) then list[#list+1]=e end
        end
        table.sort(list,function(a,b) return a.at>b.at end)
        if focus then
            headers={"Encounter","Result","Time","Flask","Avg ilvl","Tabard","Group","Date"}
        else
            headers={"Encounter","Result","Time","Players","Scored","Tabards","Size","Date"}
        end
    else
        list=members(players)
        headers={"Player","Flask","Buff check","Build / class","Group","Tabard","Avg ilvl ±","Party","Slots","Status"}
    end
    local function card(i,label,value,note)
        p.kpi[i].label:SetText(label)
        p.kpi[i].value:SetText(value)
        p.kpi[i].note:SetText(note or "")
    end
    if history then
        card(1,"ATTEMPTS",#list,"")
        local win,loss,seen=0,0,0
        for _,e in ipairs(list) do
            if e.kill then win=win+1 elseif e.kill==false then loss=loss+1 end
            if e.meterStatus=="WoW meter" then seen=seen+1 end
        end
        card(2,"KILLS",tint(teal,win),"")
        card(3,"WIPES",tint(red,loss),tostring(#list-win-loss).." unconfirmed")
        card(4,"WOW METER",seen.." / "..#list,"pulls")
    else
        local fl,miss,bf,bmiss=0,0,0,0
        for _,r in pairs(players) do
            if r.flaskStatus=="Active" then fl=fl+1 elseif r.flaskStatus=="Missing" then miss=miss+1 end
            if r.buffStatus=="Ready" then bf=bf+1 elseif r.buffStatus=="Missing" then bmiss=bmiss+1 end
        end
        local function stat(i,name,y,m)
            card(i,name,tint(y==expected and teal or m>0 and warm or muted,y.." / "..expected),m.." missing   "..math.max(0,expected-y-m).." ?")
        end
        card(1,"INSPECTED",ready.." / "..expected,guild.." guild   "..pug.." PUG")
        stat(2,"FLASK ACTIVE",fl,miss)
        stat(3,"TABARD EQUIPPED",yes,no)
        stat(4,"CORE BUFFS",bf,bmiss)
    end
    Review.inline(p,not history and #list==1 and list[1] or nil,selected)
    p.detail:SetShown(not not (selected or focus))
    p.detail:SetText(focus and "Gear" or "Fight details")
    local context=selected and selected.boss.."   •   "..when(selected.at,selected.serverOffsetMinutes)
        or focus and focus.name.."   •   "..#list.." pulls"
        or history and "Click a pull for its roster"
        or d.active and d.active.boss
        or locked and "Gear inspection resumes after combat"
        or (A.currentSession() and "Tracking readiness   •   Right-click a build to compare" or "Click a name for history   •   Right-click to choose a build")
    p.context:SetText(context)
    p.pages=math.max(1,math.ceil(#list/10))
    page=math.min(page,p.pages)
    p.prev:SetEnabled(page>1)
    p.next:SetEnabled(page<p.pages)
    p.page:SetText(page.." / "..p.pages)
    p.empty:SetShown(#list==0)
    p.empty:SetText(history and "No matching raid pulls yet." or "Move close to the group and click Scan again.")
    if p.wasHistory~=history then
        layout(p.headers,history,0,169)
        for _,b in ipairs(p.rows) do layout(b.fields,history,12,8) end
        p.wasHistory=history
    end
    for j,f in ipairs(p.headers) do f:SetText(headers[j] or "") end
    local ref=not history and median(players) or nil
    for i,b in ipairs(p.rows) do updateRow(b,list[(page-1)*10+i],history,ref) end
    local help=locked and "Inspections and report saving resume after combat."
        or selected and "Snapshot at pull. Click Pull history to return."
        or history and "Select a boss to review the roster for that pull."
        or ((A.currentSession() and "Tracking buffs   •   " or "")..(ref and string.format("ilvl ± vs group median %.1f",ref) or "ilvl = average equipped level").."   •   ? = unknown")
    p.help:SetText(p.notice or help)
end
local function createPanel()
    local p=CreateFrame("Frame","SavagesRaidPanel",UIParent)
    root=p
    p:SetSize(W,H)
    p:SetPoint("CENTER",UIParent,"CENTER",0,0)
    p:SetFrameStrata("DIALOG")
    p:SetToplevel(true)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:SetMovable(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart",function(self) self:StartMoving() end)
    p:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel",function(_,delta) turn(delta>0 and -1 or 1) end)
    p:SetScript("OnHide",function() A.open=false if p.picker then p.picker:Hide() end end)
    if UISpecialFrames then table.insert(UISpecialFrames,"SavagesRaidPanel") end
    G.panel(p,W,H,16)
    p.body=CreateFrame("Frame",nil,p)
    p.body:SetSize(W,H)
    p.body:SetPoint("TOPLEFT",p,"TOPLEFT",0,0)
    p.body:EnableMouse(false)
    local body=p.body
    G.label(p,20,15,258,"GameFontNormalLarge"):SetText("SAVAGES   "..tint(muted,"Raid review"))
    p.state=G.label(p,W-233,18,179)
    p.state:SetJustifyH("RIGHT")
    G.close(p,W-37,10,function() p:Hide() end)
    p.live=G.button(p,14,49,112,"Roster",function() setPage("roster") end,"tab")
    p.past=G.button(p,134,49,155,"Pull history",function() setPage("history") end,"tab")
    p.days=G.button(p,297,49,123,"Raid days",function() setPage("review") end,"tab")
    tip(p.days,"In-game raid review","Browse raid sessions without a reload.")
    p.detail=G.button(body,429,49,120,"Fight details",function()
        if focus then Review.openGear(focus) elseif selected then Review.openPull(selected) end
    end,nil)
    p.context=G.label(p,556,56,W-578,small)
    p.context:SetJustifyH("RIGHT")
    p.kpi={}
    for j=1,4 do
        local x=14+(j-1)*251
        G.round(body,x,87,243,62,9,-3):SetColorTexture(.27,.48,.71,.16)
        p.kpi[j]={label=G.label(body,x+13,97,214,small),value=G.label(body,x+13,117,90,"GameFontNormalLarge"),note=G.label(body,x+104,121,135,small)}
    end
    p.headers,p.rows={},{}
    for j,x in ipairs(col) do p.headers[j]=G.label(body,x,169,wid[j],small) end
    for i=1,10 do p.rows[i]=row(body,i) end
    p.empty=G.label(body,40,284,W-80)
    p.empty:SetJustifyH("CENTER")
    p.help=G.label(body,18,528,W-258,small)
    p.prev=G.button(body,W-219,520,70,"Previous",function() turn(-1) end,nil,25)
    p.page=G.label(body,W-149,527,65,small)
    p.page:SetJustifyH("CENTER")
    p.next=G.button(body,W-84,520,70,"Next",function() turn(1) end,nil,25)
    p.rescan=G.button(p,14,562,116,"Scan again",function() p.notice=nil A.scan() A.paint() end,nil,31)
    p.logging=G.button(p,139,562,126,"Auto log",function() A.toggleAuto() A.paint() end,nil,31)
    tip(p.logging,"Automatic combat log","Starts in raids. Restores your previous logging settings on exit.")
    p.report=G.button(p,W-201,562,187,"Export raid",function()
        if not A.requestReport() then p.notice="Could not save. Leave combat and try again." A.paint() end
    end,"primary",31)
    tip(p.report,"Export raid","Reloads the UI to save raid data. Nothing is sent.","After the reload, log out and select both files at savagesraids.com/?view=upload.")
    G.label(p,280,572,W-492,small):SetText("Export reloads your UI. Then log out and visit savagesraids.com/?view=upload")
    return p
end
local function toggle(days)
    if A.open then root:Hide() return end
    local p=root or createPanel()
    A.open=true
    G.fit(p,W,H)
    p:Show()
    p:Raise()
    -- Reopen an existing scan without invalidating work already in progress.
    if not A.combat() then
        A.roster(false)
        A.inspectNext()
        if A.checkBuffs then A.checkBuffs(A.db.roster,A.units,false) end
    end
    setPage(days==true and "review" or "roster")
end
local function place(b)
    local pos=A.db.position
    b:ClearAllPoints()
    if type(pos)=="table" and type(pos.x)=="number" and type(pos.y)=="number" then
        b:SetPoint("CENTER",UIParent,"BOTTOMLEFT",pos.x*UIParent:GetWidth(),pos.y*UIParent:GetHeight())
    else
        b:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-48,-290)
    end
end
-- Keep the draggable button at its original size and position. The clock
-- updates independently of the roster panel, only once per elapsed second.
function A.bossClock(seconds)
    if not launch then return end
    local running=seconds~=nil
    if running~=launch.timing then
        launch.caption:SetShown(not running)
        launch.bossTitle:SetShown(running)
        launch.bossTime:SetShown(running)
        launch.timing=running
    end
    if running then
        launch.bossTime:SetText(string.format("%d:%02d",math.floor(seconds/60),seconds%60))
    else launch.bossTime:SetText("") end
end
function A.launch()
    local b=CreateFrame("Button","SavagesRaidButton",UIParent)
    launch=b
    b:SetSize(83,35)
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:EnableMouse(true)
    if b.SetDontSavePosition then b:SetDontSavePosition(true) end
    b:RegisterForDrag("LeftButton")
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    G.panel(b,83,35,14)
    G.hover(b,83,35,14)
    local light=b:CreateTexture(nil,"ARTWORK")
    light:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    light:SetSize(11,11)
    light:SetPoint("LEFT",13,0)
    b.light=light
    b.caption=G.label(b,31,11,50)
    b.caption:SetText("RAID")
    b.bossTitle=G.label(b,24,3,54,"GameFontHighlightSmall")
    b.bossTitle:SetJustifyH("CENTER")
    b.bossTitle:SetText("RAID")
    b.bossTime=G.label(b,24,16,54)
    b.bossTime:SetJustifyH("CENTER")
    b.bossTime:SetTextColor(.99,.90,.59)
    A.bossClock(nil)
    b:SetScript("OnMouseDown",function(self) self.moved=false end)
    b:SetScript("OnDragStart",function(self) self.moved=true leave(self) self:StartMoving() end)
    b:SetScript("OnDragStop",function(self)
        self:StopMovingOrSizing()
        local x,y=self:GetCenter()
        if x and y then
            A.db.position={x=x/UIParent:GetWidth(),y=y/UIParent:GetHeight()}
            place(self)
        end
    end)
    b:SetScript("OnEnter",function(self)
        note(self,"SAVAGES   •   Raid auditor",A.logState(),"Click to open the roster. Right-click to rescan.","Drag to move. Export raid reloads your UI.")
    end)
    b:SetScript("OnLeave",leave)
    b:SetScript("OnClick",function(self,key)
        leave(self)
        if self.moved then return end
        if key=="RightButton" then A.scan() if not A.open then toggle() end
        else toggle() end
    end)
    place(b)
    A.paint()
end

-- Keep the in-game review local. Use the encounter meter when it is available.
do
local tabs={"Readiness","Boss damage","Bosses","Deaths","DPS changes","Flasks","Tabards","Incoming"}
local metrics={{"Damage","damage"},{"Boss only","bossDamage"},{"DPS","dps"},{"Boss DPS","bossDps"},
    {"Eff. heals","healing"},{"HPS","hps"},{"Deaths","deaths"},{"Absorbs","absorbs"}}
local healers={DRUID=true,SHAMAN=true,PRIEST=true,PALADIN=true}
local dark="|cff88bcff"
local function num(n,dec)
    if type(n)~="number" then return muted.."—|r" end
    if dec then return string.format("%.1f",n) end
    local t=tostring(math.floor(n+.5))
    if #t>3 then t=t:reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,","") end
    return t
end
local function name(r)
    local c=(RAID_CLASS_COLORS or {})[r.class]
    local h=c and string.format("|cff%02x%02x%02x",60+195*c.r,60+195*c.g,60+195*c.b) or dark
    return tint(h,r.name or "Unknown")
end
local function change(v)
    if type(v)~="number" then return "—" end
    return tint(v<0 and red or v>0 and teal or muted,v==0 and "0%" or string.format("%+.1f%%",v))
end
local function details(r)
    return "Average item level   "..score(r).."   •   Slots   "..coverage(r)
end
local function item(r,slot)
    local raw=(r.items or {})[slot]
    local id=(r.itemIDs or {})[slot]
    local text=type(raw)=="string" and raw:match("%[(.-)%]") or id and ("Item "..id)
    return text or "—"
end
local equipment={1,2,3,15,5,9,10,6,7,8,11,12,13,14,16,17,18,19}
function Review.inline(p,r,source)
    if not r then if p.inside then p.inside:Hide() end return end
    local f=p.inside
    if not f then
        f=CreateFrame("Frame",nil,p.body)
        p.inside=f
        f:SetPoint("TOPLEFT",p.body,"TOPLEFT",15,-238)
        f:SetSize(W-30,270)
        G.round(f,0,0,W-30,270,11,-2):SetColorTexture(.16,.29,.44,.20)
        f.title=G.label(f,15,13,354,"GameFontNormalLarge")
        f.score=G.label(f,365,16,605)
        f.score:SetJustifyH("RIGHT")
        f.note=G.label(f,16,43,956,small)
        f.equip={}
        for i=1,18 do
            local x,y=i>9 and 508 or 16,70+(i-1)%9*21
            f.equip[i]={G.label(f,x,y,85,small),G.label(f,x+87,y,308),G.label(f,x+401,y,55,small)}
        end
    end
    f:Show()
    f.title:SetText(buildName(r))
    f.score:SetText(details(r))
    local status=r.buffList and ("Buffs   "..r.buffList) or "No visible core buffs"
    f.note:SetText("Inspected   "..when(r.scanned,source and source.serverOffsetMinutes).."      •      "..status)
    for i,slot in ipairs(equipment) do
        local row=f.equip[i]
        row[1]:SetText(slotNames[slot])
        row[2]:SetText(slot==19 and not (r.itemIDs and r.itemIDs[slot]) and tabard(r) or item(r,slot))
        row[3]:SetText(slot==19 and "" or num((r.levels or {})[slot]))
    end
end

function Review.pullGear(p,r,g) return r end
function Review.pullPlayers(p) return p.players end
local function attempt(p)
    local t={p=p,rows={},source=p.meterStatus or "Inspection only"}
    for g,r in pairs(p.players) do
        t.rows[g]={r=r,stats=r.meter or {},origin=p.at,source=r.meter and "WoW meter" or "No meter data"}
    end
    return t
end
local function refreshAttempt(a)
    -- A deferred WoW meter read can finish while a detail panel is open.
    local current=attempt(a.p)
    a.rows,a.source=current.rows,current.source
end
local function days()
    local out,byID={},{}
    local function add(s)
        local d={s=s,attempts={},index={},list={}}
        out[#out+1]=d
        byID[s.id]=d
        return d
    end
    for _,s in ipairs(A.db.sessions or {}) do
        if (s.kind==nil or s.kind=="raid") and not s.dungeon and not s.test then add(s) end
    end
    -- Preserve old or outdoor raid pulls even when their session has expired.
    for _,p in ipairs(A.db.pulls) do
        if isRaidPull(p) then
            local id=p.sessionId or ("old-"..math.floor((p.at+(p.serverOffsetMinutes or 0)*60)/86400)..(p.zone or ""))
            local d=byID[id] or add({id=id,zone=p.zone or "Recorded pulls",at=p.at,players={},serverOffsetMinutes=p.serverOffsetMinutes})
            d.attempts[#d.attempts+1]=p
        end
    end
    table.sort(out,function(a,b) return a.s.at>b.s.at end)
    return out
end
local function prepare(d)
    local function who(g,r)
        if not d.index[g] then
            local m={guid=g,r=r,events=r.events or {}}
            d.index[g]=m
            d.list[#d.list+1]=m
        end
    end
    for g,r in pairs(d.s.players) do who(g,r) end
    table.sort(d.attempts,function(a,b) return a.at<b.at end)
    local no={}
    for i,p in ipairs(d.attempts) do
        local a=attempt(p)
        no[p.boss]=(no[p.boss] or 0)+1
        a.number=no[p.boss]
        d.attempts[i]=a
        for g,r in pairs(p.players) do who(g,r) end
    end
    table.sort(d.list,function(a,b) return (a.r.name or "")<(b.r.name or "") end)
end
local function stats(m,d)
    local t={active=0,absent=0,unknown=0,checks=0,tabard=0,missing=0,unread=0,gains=0,loss=0,refresh=0,swaps=0,logGain=0,logRefresh=0,logKnown=false}
    local last
    local function check(e)
        t.checks=t.checks+1
        t.firstPull=t.firstPull or e
        if e.flaskStatus=="Active" then t.active=t.active+1 elseif e.flaskStatus=="Missing" then t.absent=t.absent+1 else t.unknown=t.unknown+1 end
        if e.tabard==true then t.tabard=t.tabard+1 elseif e.tabard==false then t.missing=t.missing+1 else t.unread=t.unread+1 end
    end
    for _,e in ipairs(m.events) do
        t.first=t.first or e
        if e.kind=="pull" or e.kind=="test" or e.kind=="combat" then check(e) end
        if e.kind=="resume" or e.kind=="gap" or e.kind=="join" or e.kind=="leave" or (last and e.at-(last.last or last.at)>12) then last=nil end
        if last then
            if e.tabard~=nil and last.tabard~=nil and last.tabard~=e.tabard then t.swaps=t.swaps+1 end
            if last.buffSource=="Live" and e.buffSource=="Live" then
                if last.flaskStatus=="Active" and e.flaskStatus=="Missing" then t.loss=t.loss+1 end
                if last.flaskStatus=="Missing" and e.flaskStatus=="Active" then t.gains=t.gains+1 end
                if e.flask and last.flask and (e.flask~=last.flask or e.kind=="refresh" or
                    (last.flaskExpires and e.flaskExpires and e.flaskExpires>last.flaskExpires+2)) then t.refresh=t.refresh+1 end
            end
        end
        last=e
    end
    for _,a in ipairs(d.attempts) do
        local row=a.rows[m.guid]
        if row then
            if #m.events==0 then check(row.r) end
        end
    end
    t.last=last or {}
    return t
end
local function label(t) return t and t~="" and t or "—" end
local function duration(s) return type(s)=="number" and shortDuration(math.max(0,s)) or "—" end
local function row(cells,click,tipText) return {cells=cells,click=click,tip=tipText} end
local function ratio(n,total) return total==0 and "—" or n.." / "..total end
local function miss(n) return tint(n>0 and red or muted,n) end
local function slotLabel(slot) return slotNames[slot] end
local function clock(e,d) return stamp(e.at,e.serverOffsetMinutes or d and d.s.serverOffsetMinutes) end
local S
local function refresh()
    if not S then return end
    S.page=1
    A.paint()
end
local function drill(sub)
    sub.parent=Review.sub
    sub.prevPage=S.page
    Review.sub=sub
    refresh()
end
local function back()
    local sub=Review.sub
    if not sub then return end
    if sub.home then
        Review.sub=nil
        setPage(sub.home,sub.pull,sub.focus)
        return
    end
    Review.sub=sub.parent
    S.page=sub.prevPage or 1
    A.paint()
end
function Review.reset()
    S={day=1,tab=1,metric=1,page=1,first=1}
    Review.sub=nil
end
local function open(sub)
    sub.home,sub.focus,sub.pull=view,focus,selected
    if root.picker then root.picker:Hide() end
    Review.reset()
    Review.sub=sub
    view="review"
    A.paint()
end
function Review.openGear(r,p) open({mode="gear",r=r,at=p and p.at}) end
function Review.openPull(p) open({mode="pull",a=attempt(p)}) end
function Review.turn(delta)
    if not S then return end
    S.page=math.max(1,math.min(S.page+delta,S.pages or 1))
    A.paint()
end
local function gearView(r,part)
    local list={}
    if part==1 then
        local function entry(a,b,c,d) list[#list+1]=row({a,tostring(b or "—"),c,tostring(d or "—")}) end
        entry("Build",buildName(r),"Class",r.class)
        entry("Avg item level",score(r),"Slots",coverage(r))
        entry("Tabard",tabard(r),"Guild",r.guild or r.affiliation)
        entry("Flask",r.flask or flask(r),"Expiry",r.flaskExpires and stamp(r.flaskExpires))
        entry("Buff check",r.buffStatus,"Missing",r.missingBuffs)
        entry("Inspected",when(r.scanned),"Spec source",r.specSource)
        entry("Group",r.party,"Status",r.status)
        return {"Inspection","Value","Comparison","Value"},{165,325,170,295},list,"Inspect gear in range. A dash means no reading."
    end
    for _,slot in ipairs(equipment) do
        local e=(r.enchants or {})[slot]
        list[#list+1]=row({slotLabel(slot),item(r,slot),num((r.levels or {})[slot]),e and (e==0 and "None" or tostring(e)) or "—",tostring((r.itemIDs or {})[slot] or "—")})
    end
    return {"Slot","Equipped item","Item level","Enchant ID","Item ID"},{148,405,120,135,132},list,"Equipped combat gear determines item level. Shirt and tabard are excluded."
end
-- Keep the meter separate. A shielded hit can be included in WoW's taken
-- total even though it caused no HP loss in the combat log.
local function tankRole(v)
    local role=v.r.role
    if role=="TANK" then return "Tank" end
    if not role or role=="NONE" then
        local spec=buildName(v.r)
        if spec=="Protection" or spec=="Guardian" or spec=="Feral (Bear)" then return "Tank spec" end
    end
end
local function survival(v)
    local m=v.stats or {}
    local lines={row({"Damage taken",num(m.taken),"Deaths",num(m.deaths)}),
                 row({"Role",tankRole(v) or v.r.role or "—","Source",v.source})}
    return {"Incoming","Amount","Detail","Value"},{215,216,218,310},lines,
        "In-game totals use the WoW meter. The website uses the combat log for hit details."
end
local function incoming(a)
    local list={}
    for guid,v in pairs(a.rows) do
        local g,m,tank=guid,v.stats or {},tankRole(v)
        local tag=tank and (tint(teal,tank).."  ") or ""
        local item=row({tag..name(v.r),num(m.taken),num(m.deaths),v.source},
            function() drill({mode="player",a=a,g=g,part=7}) end,
            v.source.."   •   Click for details")
        item.tank,item.total,item.player=tank~=nil,m.taken or -1,v.r.name or tostring(g)
        list[#list+1]=item
    end
    table.sort(list,function(l,r)
        if l.tank~=r.tank then return l.tank end
        if l.total~=r.total then return l.total>r.total end
        return l.player<r.player
    end)
    return {"Player","WoW taken","Deaths","Source"},{348,170,120,320},list,
        "WoW meter totals can differ from hit point loss in the combat log."
end
local function detailView(sub)
    local list,a,g=sub.list or {},sub.a,sub.g
    local r=a.rows[g]
    if not r then return {},{},{}, "Player unavailable." end
    local m=r.stats
    if sub.part==7 then return survival(r) end
    if sub.part==5 or sub.part==6 then return gearView(r.r,sub.part-4) end
    if sub.part==1 then
        local function pair(k,v,l,w)
            list[#list+1]=row({k,type(v)=="string" and v or num(v),l,type(w)=="string" and w or num(w)})
        end
        pair("Damage",m.damage,"DPS",m.dps)
        pair("Boss only",m.bossDamage,"Boss DPS",m.bossDps)
        pair("Poison included",m.poisonDamage,"Periodic included",m.periodicDamage)
        pair("Pet included",m.petDamage,"Overkill excluded",m.overkill)
        pair("Healing",m.healing,"HPS",m.hps)
        pair("Overhealing",m.overheal,"Absorbed",m.absorbs)
        pair("Damage taken",m.taken,"Deaths",m.deaths or r.r.seenDeaths)
        pair("Interrupts",m.interrupts,"Dispels",m.dispels)
        pair("Role",r.r.role,"vs prior",change(m.trend))
        return {"Metric","Amount","Metric","Amount"},{220,250,220,245},list,r.source.."   •   "..duration(a.p.duration).."   •   Poison, pet and periodic damage can overlap."
    end
    local sources=sub.part==2 and {"damageBy","targets"} or sub.part==3 and {"healingBy","absorbsBy"} or {"takenBy"}
    local labels={damageBy="Damage",targets="Target",healingBy="Healing",absorbsBy="Absorbed",takenBy="Incoming"}
    for _,kind in ipairs(sources) do
        local sorted={}
        for n,v in pairs(m[kind] or {}) do if type(v)=="number" then sorted[#sorted+1]={n,v} end end
        table.sort(sorted,function(x,y) return x[2]>y[2] end)
        for _,v in ipairs(sorted) do list[#list+1]=row({labels[kind],tostring(v[1]),num(v[2])}) end
    end
    return {"Metric","Ability or target","Amount"},{203,530,200},list,r.source.."   •   Up to 15 entries per category from the log. A blank means details are unavailable."
end
local function summary(d,tab)
    local list={}
    local function player(g,a) drill({mode="player",a=a,g=g,part=1}) end
    if tab==1 or tab==6 or tab==7 then
        for _,m in ipairs(d.list) do
            local who,t=m,stats(m,d)
            local cells
            if tab==1 then
                cells={name(m.r),flask(t.first or {}),flask(t.firstPull or {}),ratio(t.active,t.checks),miss(t.absent),
                    num(t.unknown),tabard(t.last),buffs(t.last)}
            elseif tab==6 then
                cells={name(m.r),flask(t.first or {}),num(t.gains),num(t.refresh),miss(t.loss),num(t.unknown),flask(t.last),
                       t.last.flaskExpires and stamp(t.last.flaskExpires,d.s.serverOffsetMinutes) or "—"}
            else
                cells={name(m.r),tabard(t.first or {}),tabard(t.firstPull or {}),ratio(t.tabard,t.checks),miss(t.missing),num(t.unread),num(t.swaps),tabard(t.last)}
            end
            list[#list+1]=row(cells,function() drill({mode="timeline",m=who,d=d,part=1}) end,"Open the observed timeline")
        end
        if tab==6 then return {"Player","First seen","Applied","Extended","Lost","Unknown","Latest","Last expiry"},{190,106,84,100,83,121,122,146},list,
            "Scans record visible changes only. A longer timer can indicate a refresh." end
        if tab==7 then return {"Player","First seen","First pull","Worn / pulls","Missing","Unknown","Changes","Latest"},{190,110,110,136,97,110,100,100},list,
            "Tabard status comes from gear inspections. A stale or unavailable slot stays unknown." end
        return {"Player","First flask","First pull","Flask / pulls","Missing","Unknown","Tabard","Core buffs"},{182,105,101,122,88,100,84,165},list,
              "Click a name for the timeline. First flask is the arrival scan. Missing and unknown count pull checks."
    elseif tab==2 then
        local metric=metrics[S.metric][2]
        local columns,widths={"Player"},{186}
        if #d.attempts>0 then
            for i=S.first,math.min(S.first+3,#d.attempts) do
                local a=d.attempts[i]
                columns[#columns+1]="#"..a.number.."  "..a.p.boss
                widths[#widths+1]=190
            end
            for _,m in ipairs(d.list) do
                local g=m.guid
                if (metric~="healing" and metric~="hps") or healers[m.r.class] then
                    local values,openers={name(m.r)},{}
                    local newest
                    for i=S.first,math.min(S.first+3,#d.attempts) do
                        local a=d.attempts[i]
                        local v=a.rows[g]
                        local score=v and v.stats[metric]
                        local symbol=a.p.kill==true and tint(teal,"K") or a.p.kill==false and tint(red,"W") or "?"
                        local source=v and v.source or ""
                        local marker=source=="Partial log" and "*" or source=="WoW meter" and " ~" or ""
                        values[#values+1]=v and symbol.."  "..num(score)..marker or "—"
                        if v then
                            local ref=a
                            newest=ref
                            openers[#values]=function() player(g,ref) end
                        end
                    end
                    if newest then
                        local entry=row(values,function() player(g,newest) end,"Click a value for that attempt")
                        entry.openers=openers
                        list[#list+1]=entry
                    end
                end
            end
        end
        return columns,widths,list,"K kill   W wipe   ~ WoW meter   — Unknown. Click a number for the player and pull."
    elseif tab==3 then
        local byBoss,ordered={},{}
        for _,a in ipairs(d.attempts) do
            local k=a.p.boss
            if not byBoss[k] then
                byBoss[k]={display=k,all={},w=0,k=0,deaths=0,known=0}
                ordered[#ordered+1]=byBoss[k]
            end
            local b=byBoss[k]
            b.all[#b.all+1]=a
            if a.p.kill==true then b.k=b.k+1 elseif a.p.kill==false then b.w=b.w+1 end
            for _,x in pairs(a.rows) do
                if x.stats.deaths then b.deaths=b.deaths+x.stats.deaths b.known=b.known+1 end
            end
        end
        table.sort(ordered,function(a,b) if a.w~=b.w then return a.w>b.w end return a.display<b.display end)
        for _,v in ipairs(ordered) do
            local b=v
            local a=b.all[#b.all]
            list[#list+1]=row({b.display,#b.all,miss(b.w),tint(teal,b.k),#b.all-b.w-b.k,b.known>0 and num(b.deaths) or "—",clock(a.p,d)},
                function() drill({mode="boss",b=b,d=d}) end,"See each attempt")
        end
        return {"Encounter","Pulls","Wipes","Kills","Partial","Deaths seen","Last attempt"},{260,86,92,95,106,145,165},list,
            "Most wipes first. Click a boss to see attempts, combat sources and player results."
    elseif tab==8 then
        for _,attemptRow in ipairs(d.attempts) do
            local a=attemptRow
            local count,known,tanks,loss,tankLoss=0,0,0,0,0
            for _,v in pairs(a.rows) do
                count=count+1
                if v.stats and type(v.stats.taken)=="number" then
                    known=known+1
                    loss=loss+v.stats.taken
                    if tankRole(v) then tanks=tanks+1 tankLoss=tankLoss+v.stats.taken end
                end
            end
            local full=known>0 and known==count and not a.p.incomplete
            list[#list+1]=row({a.p.boss,"#"..a.number,clock(a.p,d),result(a.p),duration(a.p.duration),
                  num(full and loss or nil),num(full and tanks>0 and tankLoss or nil),ratio(known,count)},
                  function() drill({mode="pull",a=a,part=2}) end,"See incoming damage for each player")
        end
        return {"Encounter","Pull","Start","Result","Duration","WoW taken","Tanks","Meter"},
            {218,64,137,93,104,119,119,108},list,
            "Totals require complete meter coverage. Select a pull to see individual readings."
    elseif tab==4 then
        for _,attemptRow in ipairs(d.attempts) do
            local a=attemptRow
            for _,m in ipairs(d.list) do
                local v=a.rows[m.guid]
                if v then
                    local log=v.stats.deathEvents or {}
                    if #log==0 and v.stats.deaths==nil then
                        log={}
                        for _,at in ipairs(v.r.seenDeathTimes or {}) do log[#log+1]={at=at,confidence="observed"} end
                    end
                    local function show(e)
                        local basis=e.confidence=="lethal" and "Killing blow" or e.confidence=="recent" and "Last hit" or
                            e.confidence=="observed" and "Observed" or v.source=="WoW meter" and "WoW meter" or "Unknown"
                        local entry=row({name(v.r),a.p.boss,e.at and stamp(v.origin+e.at,a.p.serverOffsetMinutes) or "—",duration(e.at),label(e.spell),basis},
                            function() drill({mode="death",a=a,r=v.r,e=e,origin=v.origin}) end,"Show last hits and heals")
                        entry.at=v.origin+(e.at or 0)
                        list[#list+1]=entry
                    end
                    for _,e in ipairs(log) do show(e) end
                    for i=#log+1,math.min(30,v.stats.deaths or 0) do show({at=i==1 and v.stats.firstDeath or nil}) end
                end
            end
        end
        table.sort(list,function(a,b) return a.at>b.at end)
        return {"Player","Encounter","Time of death","Into fight","Ability","Evidence"},{179,192,144,92,203,143},list,
            "Only an explicit killing blow confirms the cause. Open a death for the available lead-up."
    else
        local samples={}
        for _,a0 in ipairs(d.attempts) do
            local a=a0
            for _,m in ipairs(d.list) do
                local g=m.guid
                local v=a.rows[g]
                if v and type(v.stats.dps)=="number" and (v.stats.dpsEligible or v.r.role=="DAMAGER")
                    and not a.p.incomplete and not a.p.test then
                    local x=v.stats
                    local k=table.concat({g,a.p.id or a.p.boss,buildName(v.r),a.p.difficulty or "",a.p.size or "",v.source},"/")
                    local hist=samples[k] or {}
                    samples[k]=hist
                    local base,trend,n=x.prior,x.trend,x.samples
                    local seconds=a.p.duration or 0
                    if not trend and seconds>0 then
                        local prev={}
                        for j=#hist,1,-1 do
                            if hist[j].dur>=.7*seconds and hist[j].dur<=1.3*seconds then prev[#prev+1]=hist[j].dps end
                            if #prev==5 then break end
                        end
                        if #prev>=2 then
                            table.sort(prev)
                            n=#prev
                            base=(prev[math.ceil(n/2)]+prev[math.floor(n/2)+1])/2
                            if base>0 then trend=(x.dps/base-1)*100 end
                        end
                    end
                    if trend then list[#list+1]=row({name(v.r),a.p.boss,clock(a.p,d),num(x.dps),num(base),change(trend),n,num(x.deaths)},
                        function() player(g,a) end,"Review damage, role and deaths") end
                    hist[#hist+1]={dps=x.dps,dur=seconds}
                end
            end
        end
        return {"Player","Boss","Pull","DPS","Usual","Change","Prior pulls","Deaths"},{186,187,143,78,83,105,100,80},list,
            "DPS vs the same player’s median on 2–5 similar pulls. Check assignments, activity and deaths."
    end
end
local function subview(sub)
    local list={}
    if sub.mode=="gear" then return gearView(sub.r,sub.part or 1) end
    if sub.mode=="player" then return detailView(sub) end
    if sub.mode=="death" then
        local e=sub.e
        for _,hit in ipairs(e.timeline or {}) do
            list[#list+1]=row({string.format("%.2fs",math.max(0,(e.at or 0)-hit.at)),label(hit.source),label(hit.spell),
                tint(hit.kind=="heal" and teal or red,(hit.kind=="heal" and "+" or "-")..num(hit.amount)),hit.lethal and "Killing blow" or hit.kind=="heal" and "Heal" or "Hit"})
        end
        if #list==0 and e.spell then list[1]=row({"—",label(e.source),e.spell,num(e.damage),e.lethal and "Killing blow" or "Observed"}) end
        return {"Before death","Source","Ability","Effective HP","Evidence"},{142,229,265,153,160},list,"Last eight observed hits or heals within five seconds of death. See the website for combat log details."
    end
    if sub.mode=="timeline" then
        if sub.part==2 then
            for _,a in ipairs(sub.d.attempts) do
                local x=a.rows[sub.m.guid]
                for _,e in ipairs(x and x.stats.flaskEvents or {}) do
                    list[#list+1]=row({stamp(x.origin+e.at,a.p.serverOffsetMinutes),a.p.boss,e.event,e.name})
                end
            end
            return {"Server time","Encounter","Log event","Flask"},{165,244,171,365},list,"Only combat-log events appear here. The same refresh can also appear in the scans."
        end
        local titles={join="First seen",resume="Visible",change="Change",leave="Left",gap="Gap",pull="Pull",test="Test",refresh="Extended"}
        for _,e in ipairs(sub.m.events) do
            list[#list+1]=row({clock(e,sub.d),e.boss or titles[e.kind] or "Check",e.flask and (e.flask:gsub("Flask of ","")) or flask(e),
                e.flaskExpires and stamp(e.flaskExpires,sub.d.s.serverOffsetMinutes) or "—",buffs(e),tabard(e),e.buffSource or "—"},nil,
                (e.buffList or "No visible core buffs").."   •   Last matching scan "..stamp(e.last or e.at,sub.d.s.serverOffsetMinutes))
        end
        return {"Time","Event","Flask","Expiry","Buff check","Tabard","Source"},{136,174,175,134,148,78,106},list,"Hover to see all observed buffs. Gaps are never counted as missed checks."
    end
    if sub.mode=="boss" then
        for _,ref in ipairs(sub.b.all) do
            local a=ref
            local total,healing,deaths=0,0,0
            local n,h,m=0,0,0
            for _,v in pairs(a.rows) do
                if v.stats.damage then total=total+v.stats.damage n=n+1 end
                if v.stats.healing then healing=healing+v.stats.healing h=h+1 end
                if v.stats.deaths then deaths=deaths+v.stats.deaths m=m+1 end
            end
            list[#list+1]=row({"#"..a.number,clock(a.p,sub.d),result(a.p),duration(a.p.duration),num(n>0 and total or nil),num(h>0 and healing or nil),num(m>0 and deaths or nil),a.source},
                function() drill({mode="pull",a=a}) end,"Inspect this pull")
        end
        return {"Pull","Start","Result","Duration","Damage","Healing","Deaths","Source"},{63,137,88,100,132,125,83,223},list,"Choose a pull for the player breakdown."
    end
    local a=sub.a
    if sub.mode=="pull" and sub.part==2 then return incoming(a) end
    for guid,entry in pairs(a.rows) do
        local g,x=guid,entry.stats
        local rowData=row({name(entry.r),num(x.damage),num(x.bossDamage),num(x.dps),num(x.healing),num(x.hps),num(x.deaths),entry.source},
            function() drill({mode="player",a=a,g=g,part=1}) end,"Gear, damage, healing and targets")
        rowData.total=x.damage or -1
        list[#list+1]=rowData
    end
    table.sort(list,function(a,b) return a.total>b.total end)
    return {"Player","Damage","Boss only","DPS","Healing","HPS","Deaths","Source"},{189,112,113,95,115,77,83,171},list,
        "Choose a player for details. Unknown values stay blank until a matching source is available."
end
local function newUI(p)
    local f=CreateFrame("Frame",nil,p)
    f:SetPoint("TOPLEFT",p,"TOPLEFT",0,0)
    f:SetSize(W,H)
    f:EnableMouse(false)
    p.review=f
    f.title=G.label(f,22,95,644,"GameFontNormalLarge")
    f.time=G.label(f,654,98,258,small)
    f.time:SetJustifyH("RIGHT")
    f.back=G.button(f,915,88,91,"Back",back,nil,28)
    f.newer=G.button(f,923,88,37,"<",function() S.day=S.day-1 S.first=1 refresh() end)
    f.older=G.button(f,968,88,37,">",function() S.day=S.day+1 S.first=1 refresh() end)
    tip(f.newer,"Newer session")
    tip(f.older,"Older session")
    f.tabs,f.metrics={},{}
    local xs={16,147,301,413,523,670,784,902}
    local ws={125,148,106,104,141,108,112,103}
    for i=1,#tabs do
        local index=i
        f.tabs[i]=G.button(f,xs[i],125,ws[i],tabs[i],function()
            if Review.sub then Review.sub.part=index else S.tab=index S.first=1 end
            refresh()
        end,"tab",28)
    end
    for i,metric in ipairs(metrics) do
        local index=i
        f.metrics[i]=G.button(f,16+(i-1)*102,165,97,metric[1],function() S.metric=index refresh() end,"tab",25)
    end
    f.earlier=G.button(f,849,165,74,"Earlier",function() S.first=math.max(1,S.first-4) refresh() end,nil,25)
    f.later=G.button(f,929,165,76,"Later",function() S.first=S.first+4 refresh() end,nil,25)
    f.caption=G.label(f,23,171,973)
    f.header,f.rows={},{}
    G.round(f,14,201,W-28,26,6,-4):SetColorTexture(.22,.39,.56,.22)
    for i=1,8 do f.header[i]=G.label(f,20,209,50,small) end
    for i=1,10 do
        local b=CreateFrame("Button",nil,f)
        f.rows[i]=b
        b:SetSize(W-28,27)
        b:SetPoint("TOPLEFT",f,"TOPLEFT",14,-(229+(i-1)*28))
        G.round(b,0,0,W-28,27,4,-3):SetColorTexture(.47,.66,.89,i%2==0 and .022 or .07)
        G.hover(b,W-28,27,5)
        b.fields,b.links={},{}
        for j=1,8 do
            b.fields[j]=G.label(b,6,7,60,j==1 and "GameFontHighlight" or small)
            if j>=2 and j<=5 then
                local link=CreateFrame("Button",nil,b)
                b.links[j]=link
                link:SetSize(184,26)
                link:SetPoint("TOPLEFT",b,"TOPLEFT",11+186+(j-2)*190,0)
                G.hover(link,184,26,4)
                link:SetScript("OnClick",function(self) if self.run then self.run() end end)
                link:SetScript("OnEnter",function(self) if self.info then note(self,self.info,self.info2) end end)
                link:SetScript("OnLeave",leave)
            end
        end
        b:SetScript("OnClick",function(self) if self.dat and self.dat.click then leave(self) self.dat.click() end end)
        b:SetScript("OnEnter",function(self) if self.dat and self.dat.tip then note(self,self.dat.tip) end end)
        b:SetScript("OnLeave",leave)
    end
    f.empty=G.label(f,60,338,W-120)
    f.empty:SetJustifyH("CENTER")
    f.hint=G.label(f,20,528,W-257,small)
    f.prev=G.button(f,W-220,520,71,"Previous",function() Review.turn(-1) end,nil,25)
    f.page=G.label(f,W-148,527,63,small)
    f.page:SetJustifyH("CENTER")
    f.next=G.button(f,W-84,520,70,"Next",function() Review.turn(1) end,nil,25)
    return f
end
local function fill(f,h,w,lines,hint,empty,day)
    local x=25
    for i,head in ipairs(f.header) do
        head:SetShown(h[i]~=nil)
        if h[i] then
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT",x,-209)
            head:SetWidth(w[i]-6)
            head:SetText(h[i])
            x=x+w[i]
        end
    end
    S.pages=math.max(1,math.ceil(#lines/10))
    S.page=math.min(S.page,S.pages)
    f.page:SetText(S.page.." / "..S.pages)
    f.prev:SetEnabled(S.page>1)
    f.next:SetEnabled(S.page<S.pages)
    f.hint:SetText(hint or "")
    f.empty:SetShown(#lines==0)
    f.empty:SetText(empty or "Nothing recorded for this view.")
    for i,b in ipairs(f.rows) do
        local e=lines[(S.page-1)*10+i]
        b.dat=e
        b:SetShown(e~=nil)
        if e then
            local left=11
            for j,field in ipairs(b.fields) do
                field:SetShown(h[j]~=nil)
                if h[j] then
                    field:ClearAllPoints()
                    field:SetPoint("TOPLEFT",left,-7)
                    field:SetWidth(w[j]-6)
                    field:SetText(tostring(e.cells[j] or "—"))
                    left=left+w[j]
                end
                local link=b.links[j]
                if link then
                    link.run=e.openers and e.openers[j]
                    link:SetShown(link.run~=nil)
                    if link.run and day then
                        local a=day.attempts[S.first+j-2]
                        link.info=a.p.boss.."   •   "..clock(a.p,day)
                        link.info2=a.source.."   •   "..result(a.p).."   •   "..duration(a.p.duration)
                    end
                end
            end
        end
    end
end
local function setTabs(f,choices,chosen)
    for i,b in ipairs(f.tabs) do
        b:SetShown(choices[i]~=nil)
        if choices[i] then b:SetText(choices[i]) b:SetEnabled(chosen~=i) end
    end
end
function Review.paint(p)
    local f=p.review or newUI(p)
    local sub=Review.sub
    local matrix=not sub and S.tab==2
    p.context:SetText("In-game review   •   "..(A.db.serverOffsetMinutes and "Server time" or "Local time"))
    f.back:SetShown(sub~=nil)
    f.newer:SetShown(not sub)
    f.older:SetShown(not sub)
    f.caption:SetShown(not matrix)
    for j,b in ipairs(f.metrics) do b:SetShown(matrix) b:SetEnabled(S.metric~=j) end
    f.earlier:SetShown(matrix)
    f.later:SetShown(matrix)
    if sub then
        if sub.a then refreshAttempt(sub.a) end
        if sub.b then for _,a in ipairs(sub.b.all) do refreshAttempt(a) end end
        local mode=sub.mode
        local a=sub.a
        local r=sub.r or (sub.m and sub.m.r) or (a and sub.g and a.rows[sub.g].r)
        local at=a and a.p.at or sub.at or sub.d and sub.d.s.at
        f.title:SetText(r and name(r) or sub.b and sub.b.display or a and a.p.boss or "Review")
        f.time:SetText(at and when(at,a and a.p.serverOffsetMinutes or sub.d and sub.d.s.serverOffsetMinutes) or "")
        local choices=mode=="player" and {"Performance","Damage","Healing","Hit details","Gear","Items","Survival"}
            or mode=="pull" and {"Performance","Incoming"}
            or mode=="gear" and {"Overview","Equipment"} or mode=="timeline" and {"Scans","Flask log"} or {}
        setTabs(f,choices,sub.part or 1)
        f.caption:SetText(mode=="death" and ("Death   •   "..a.p.boss.."   •   "..(sub.e.at and stamp(sub.origin+sub.e.at,a.p.serverOffsetMinutes) or "Time unavailable"))
           or mode=="timeline" and "Readiness history" or mode=="gear" and details(r)
           or mode=="boss" and "Recorded attempts" or a and a.p.boss.."   •   "..result(a.p).."   •   "..duration(a.p.duration).."   •   "..a.source or "")
        local h,w,l,n=subview(sub)
        fill(f,h,w,l,n,mode=="death" and "No earlier hits or heals available. Check the uploaded report for more detail." or "No recorded details for this view.")
        return
    end
    local list=days()
    S.day=math.max(1,math.min(S.day,#list))
    f.newer:SetEnabled(S.day>1)
    f.older:SetEnabled(S.day<#list)
    local d=list[S.day]
    setTabs(f,tabs,S.tab)
    if not d then
        f.title:SetText("Raid days")
        f.time:SetText("")
        f.caption:SetText("No raid sessions recorded yet")
        f.earlier:Hide() f.later:Hide()
        fill(f,{},{},{},"Readiness starts when the group enters a raid.","Raid encounters will appear here after the first pull.")
        return
    end
    prepare(d)
    local s=d.s
    f.title:SetText(s.zone.."   "..tint(muted,when(s.at,s.serverOffsetMinutes)))
    f.time:SetText("Session "..S.day.." / "..#list)
    f.earlier:SetEnabled(S.first>1)
    f.later:SetEnabled(S.first+3<#d.attempts)
    local k,w,recorded=0,0,0
    for _,a in ipairs(d.attempts) do
        if a.p.kill then k=k+1 elseif a.p.kill==false then w=w+1 end
        if a.p.meterStatus=="WoW meter" then recorded=recorded+1 end
    end
    f.caption:SetText(#d.list.." players      "..#d.attempts.." attempts      "..tint(teal,k.." kills").."      "..tint(red,w.." wipes")..
        "      "..recorded.." with combat data"..(s.truncated and tint(warm,"      Some earlier checks unavailable") or ""))
    local h,widths,lines,hint=summary(d,S.tab)
    local empty=({[2]="No matching players or boss attempts.",[3]="No named encounters recorded.",[4]="No deaths recorded for this session.",
        [5]="Two earlier comparable pulls are needed for a DPS trend."})[S.tab]
    fill(f,h,widths,lines,hint,empty,d)
end
end
