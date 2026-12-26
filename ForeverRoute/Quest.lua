local _, FR = ...
local L=FR.Text or function(zh) return zh end
local panel, summary, rows, navigator, details, modeButton, pagesLabel, bundleButton
local mode, list, selectedID, page, dirty, waiting = "near", {}, nil, 1, true, 0
local LIMIT = 6
local addonInterface = 16001

local function clean(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local function api(fn, ...)
    if type(fn) ~= "function" then return end
    local ok,a,b,c,d,e = pcall(fn,...)
    if ok then return clean(a),clean(b),clean(c),clean(d),clean(e) end
end
local function n(v)
    v=clean(v)
    if type(v)=="number" and v==v then return v end
end
local function coordinate(x,y)
    x,y=n(x),n(y)
    return x and y and x>=0 and x<=1 and y>=0 and y<=1 and (x~=0 or y~=0)
end
local function poimap(map)
    local points={}
    if not map then return points end
    local raw = api(C_QuestLog.GetQuestsOnMap,map)
    if type(raw)~="table" then return points end
    for _,p in ipairs(raw) do
        if type(clean(p))=="table" then
            local id,m=n(p.questID),n(p.mapID)
            if id and (not m or m==0 or m==map) and clean(p.isQuestStart)~=true and coordinate(p.x,p.y)
                and not points[id] then
                points[id]={map=map,x=p.x,y=p.y,approx=true,source="map-pin"}
            end
        end
    end
    return points
end
-- Hand-checked Forever quests: see README for data sources.
local catchOfDay={
    work={map=1443,x=.2245,y=.7312,who="葬影村 · 吉纳泽林",hint="沿村路到岸边找吉纳泽林，拿两条血肚鱼；不用下海钓。"},
    finish={map=1443,x=.5541,y=.5581,who="鬼魂岗哨 · 纳塔卡",hint="回鬼魂岗哨，把两条血肚鱼交给纳塔卡·长角。"}
}
local checked={
    [1115]={map=1434,x=.270,y=.772,who="藏宝海湾 · 克拉兹",approx=true,hint="从码头进城找克拉兹；目标是听传闻，不需要击杀。"},
    [1112]={map=1441,x=.778,y=.773,who="克拉维尔",approx=true,hint="闪光平原赛道营地，把零件交给克拉维尔。"},
}
-- Recorded overworld approach landmarks (QuestDB Forever Paths 23 and 759).
-- Stop at the mapped landmark; an NPC spawn below ground isn't a road target.
local approachSites={
    [544]={map=1416,x=.2015476,y=.8426786,who="洛丹米尔收容所路标",approx=true,approach=true,
        source="verified-road-landmark",hint="按原生任务范围找剩余目标。Kegan Darkmar 在西边相邻的建筑；另外三人在收容所附近。"},
    [539]={map=1424,x=.2889583,y=.5746875,who="碧玉矿洞沿路路标",approx=true,approach=true,
        source="verified-road-landmark",hint="沿原生任务区进矿洞找矿工和工头；室内岔道没有确认，不画穿墙线。"}
}
FR.OutdoorApproach=function(id) return approachSites[id] end
local election={}
local function qdb(id,turn)
    if not (Questie and Questie.API and Questie.API.isReady and QuestieLoader and QuestieLoader.ImportModule) then return end
    local now=api(GetTime) or 0
    local cached=election[id]
    if cached and cached.turn==turn and now-cached.time<8 then return cached.point end
    local point
    local ok,result=pcall(function()
        local D=QuestieLoader:ImportModule("DistanceUtils")
        local E=QuestieLoader:ImportModule("TrackerMapEligibility")
        local Z=QuestieLoader:ImportModule("ZoneDB")
        local q,caps=E.RefreshAndGetCapabilities(id)
        if not caps or not caps.canNavigateQuest or not q then return end
        local xy,area,who=D.GetNearestSpawnForQuest(q)
        if type(xy)~="table" or not n(area) then return end
        local map=Z:GetUiMapIdByAreaId(area)
        local x,y=n(xy[1]),n(xy[2])
        if n(map) and map>0 and x and y and coordinate(x/100,y/100) then
            return {map=map,x=x/100,y=y/100,approx=true,db=true,who=type(who)=="string" and who or nil}
        end
    end)
    if ok then point=result end
    election[id]={time=now,turn=turn,point=point}
    return point
end
local function coords(id,map,localPoints,turn,verifiedDelivery)
    if id==5386 then return turn and catchOfDay.finish or catchOfDay.work end
    if not turn and approachSites[id] then return approachSites[id] end
    if turn then
        if checked[id] then return checked[id] end
        local dbPoint=FR.GuidePoint and FR.GuidePoint(id,true,map)
        if dbPoint then return dbPoint end
        local qPoint=qdb(id,true)
        if qPoint then return qPoint end
        -- An objective waypoint or blob pin can still be present at completion.
        if verifiedDelivery or approachSites[id] then return end
    end
    -- A next waypoint may be an intermediate gate or an overlapping parent zone.
    -- An exact local waypoint always wins; a native local marker wins over a foreign leg.
    if not turn and not checked[id] and map then
        local lx,ly=api(C_QuestLog.GetNextWaypointForMap,id,map)
        if coordinate(lx,ly) then return {map=map,x=lx,y=ly,source="local-waypoint"} end
    end
    local m,x,y=api(C_QuestLog.GetNextWaypoint,id)
    if not turn and not checked[id] and m~=map and localPoints[id] then return localPoints[id] end
    if n(m) and m>0 and coordinate(x,y) then
        return {map=m,x=x,y=y,source="waypoint"}
    end
    if checked[id] then return checked[id] end
    if map then
        x,y=api(C_QuestLog.GetNextWaypointForMap,id,map)
        if coordinate(x,y) then return {map=map,x=x,y=y} end
    end
    return localPoints[id] or qdb(id,turn) or (FR.GuidePoint and FR.GuidePoint(id,turn,map))
end
local function objectives(id)
    local raw=api(C_QuestLog.GetQuestObjectives,id)
    if type(raw)~="table" then return nil,nil end
    local done,total,first=0,0,nil
    for _,o in ipairs(raw) do
        if type(clean(o))=="table" then
            local a,b=n(o.numFulfilled),n(o.numRequired)
            local finished=clean(o.finished)
            local txt=clean(o.text)
            if finished~=true and not first and type(txt)=="string" and txt~="" then first=txt end
            if finished==true then total,done=total+1,done+1
            elseif a and b and b>0 then total,done=total+1,done+math.min(1,math.max(0,a/b))
            elseif finished==false then total=total+1 end
        end
    end
    return total>0 and done/total or nil,first
end
local function distance(ax,ay,bx,by)
    local dx,dy=ax-bx,ay-by
    return math.sqrt(dx*dx+dy*dy)
end
local function worldPoint(map,x,y)
    if not map or not CreateVector2D or not C_Map or not C_Map.GetWorldPosFromMapPos then return end
    local pos=api(CreateVector2D,x,y)
    if not pos then return end
    local cont,p=api(C_Map.GetWorldPosFromMapPos,map,pos)
    if not n(cont) or not p then return end
    local ax,ay=api(p.GetXY,p)
    if n(ax) and n(ay) then return {id=cont,x=ax,y=ay} end
end
local function worldGap(a,b)
    if a and b and a.id==b.id then return distance(a.x,a.y,b.x,b.y) end
end

local function summarize(q)
    local s={}
    if q.turn then s[#s+1]="可交付"
    elseif q.progress and q.progress>0 then s[#s+1]=("目标进度约 %d%%"):format(math.floor(q.progress*100)) end
    if q.where==3 then
        s[#s+1]=q.dist<=.12 and "离你较近" or "同地图"
    elseif q.where==2 then s[#s+1]="本区任务，未取得坐标"
    elseif q.where==1 then s[#s+1]="跨地图"
    else s[#s+1]="地点未知" end
    if q.neighbors>0 then s[#s+1]="可一起做 "..q.neighbors.." 个附近目标" end
    if q.needsGroup and not q.turn then s[#s+1]=q.party and "组队/副本任务" or "建议组队" end
    if q.high then s[#s+1]="等级偏高" end
    return table.concat(s," · ")
end
local function score(q)
    if mode=="near" then
        local location
        if q.overseas then location=-155
        elseif q.yards then
            location=215/(1+q.yards/1550)+(q.where==3 and 18 or 0)
        elseif q.where==3 then location=195-142*math.min(q.dist,1)
        elseif q.where==2 then location=45
        elseif q.where==1 then location=8
        else location=-8 end
        local efficient=q.neighbors>0 and math.min(q.neighbors,3)*17 or 0
        local progress=q.turn and 13 or ((q.progress or 0)*9)
        local level=(q.high and -31 or 0)+(q.low and not q.turn and -10 or 0)
        local group=q.needsGroup and not q.turn and (q.party and -8 or -150) or 0
        return location+efficient+progress+level+group
    end
    local v=0
    if q.where==3 then v=92-65*math.min(q.dist,.85)
    elseif q.where==2 then v=39
    elseif q.where==1 then v=9
    end
    if q.turn then v=v+(q.where>=2 and 34 or 14)
    elseif q.progress then v=v+q.progress*19 end
    v=v+math.min(q.neighbors,4)*5
    if q.high then v=v-28 end
    if q.needsGroup and not q.turn then
        if q.party then v=v-5 else v=v-75 end
    end
    if q.low and not q.turn then v=v-16 end
    return v
end
local function collect(deliveryID)
    mode=ForeverRouteDB and ForeverRouteDB.rankingMode=="smart" and "smart" or "near"
    if not C_QuestLog then return {}, "客户端没有可读的任务日志接口。" end
    local count=n(api(C_QuestLog.GetNumQuestLogEntries))
    if not count then return {}, "当前无法读取任务日志。" end
    local m,px,py=FR.Position()
    if not m then
        m=n(api(C_Map and C_Map.GetBestMapForUnit,"player"))
    end
    local localPoints=poimap(m)
    local origin=m and px and py and worldPoint(m,px/100,py/100)
    local w,h=api(C_Map and C_Map.GetMapWorldSize,m)
    if not n(w) or not n(h) or w<=0 or h<=0 then w,h=nil,nil end
    local playerLevel=n(api(UnitLevel,"player"))
    local party=api(IsInGroup)==true
    local result,seen={},{}
    for i=1,math.min(count,300) do
        local a=api(C_QuestLog.GetInfo,i)
        if type(a)=="table" then
            local id=n(a.questID)
            local title=clean(a.title)
            if id and id>0 and not seen[id] and type(title)=="string" and clean(a.isHeader)~=true and clean(a.isHidden)~=true then
                seen[id]=true
                local ready=api(C_QuestLog.ReadyForTurnIn,id)
                local complete=api(C_QuestLog.IsComplete,id)
                local turning=ready==true or ready==1 or complete==true or complete==1
                local loc=coords(id,m,localPoints,turning,id==deliveryID)
                local localArea=false
                local zone=not loc and n(api(C_TaskQuest and C_TaskQuest.GetQuestZoneID,id))
                if not loc and (not zone or zone<=0) and Questie and Questie.API and Questie.API.isReady then
                    local C=api(QuestieLoader and QuestieLoader.ImportModule,QuestieLoader,"QuestieCompat")
                    if type(C)=="table" then zone=n(api(C.GetQuestUiMapID,id)) end
                end
                if m then
                    local onMap, hasLocalPOI=api(C_QuestLog.IsOnMap,id)
                    local loadedMap=n(api(C_QuestLog.GetMapForQuestPOIs))
                    localArea=zone==m or (loadedMap==m and (onMap==true or hasLocalPOI==true))
                end
                local where=loc and (loc.map==m and 2 or 1) or (localArea and 2 or (zone and zone>0 and 1 or 0))
                local dist
                if loc and loc.map==m and px and py then
                    dist=distance(px/100,py/100,loc.x,loc.y)
                    where=3
                end
                local world=loc and worldPoint(loc.map,loc.x,loc.y)
                local yards=worldGap(origin,world)
                if not yards and dist and w then yards=distance(px*w/100,py*h/100,loc.x*w,loc.y*h) end
                local overseas=origin and world and origin.id~=world.id
                local progress,goal=objectives(id)
                local tag=api(C_QuestLog.GetQuestTagInfo,id)
                local tagID=type(tag)=="table" and n(tag.tagID) or nil
                local suggested=n(a.suggestedGroup) or n(api(C_QuestLog.GetSuggestedGroupSize,id)) or 0
                local group=suggested>1 or tagID==1 or tagID==62 or tagID==81 or tagID==85 or tagID==88 or tagID==89
                    or (type(tag)=="table" and clean(tag.isElite)==true)
                local level=n(a.level)
                result[#result+1]={id=id,title=title,turn=turning,loc=loc,zone=zone,where=where,dist=dist,world=world,yards=yards,overseas=overseas,progress=progress,
                    goal=goal,needsGroup=group,party=party,neighbors=0,
                    high=level and level>0 and playerLevel and level-playerLevel>=4,
                    low=level and level>0 and playerLevel and playerLevel-level>=7}
            end
        end
    end
    for i,a in ipairs(result) do
        if a.loc and a.loc.map==m then
            for j=i+1,#result do
                local b=result[j]
                if b.loc and a.loc.map==b.loc.map
                    and not (a.high or b.high)
                    and (a.turn or not a.needsGroup or a.party)
                    and (b.turn or not b.needsGroup or b.party) then
                    local sameTrip
                    local delta=worldGap(a.world,b.world)
                    if not delta and w then
                        delta=distance(a.loc.x*w,a.loc.y*h,b.loc.x*w,b.loc.y*h)
                    end
                    if delta then sameTrip=delta<=350
                    else sameTrip=distance(a.loc.x,a.loc.y,b.loc.x,b.loc.y)<.07 end
                    if sameTrip then a.neighbors,b.neighbors=a.neighbors+1,b.neighbors+1 end
                end
            end
        end
        a.score=score(a)
    end
    table.sort(result,function(a,b)
        if a.score~=b.score then return a.score>b.score end
        if a.where~=b.where then return a.where>b.where end
        return a.id<b.id
    end)
    return result
end
local function lookup(id)
    if id then for _,q in ipairs(list) do if q.id==id then return q end end end
    return list[1]
end
local questOwner
local endedHere={}
local function track(id)
    local watch=api(C_QuestLog.GetQuestWatchType,id)
    if watch==nil then
        api(C_QuestLog.AddQuestWatch,id,Enum and Enum.QuestWatchType and Enum.QuestWatchType.Manual or 1)
    end
    api(C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID,id)
end
FR.TrackStep=track
FR.IsStepDone=function(stop)
    local id=stop.questID
    local on=api(C_QuestLog.IsOnQuest,id)
    if on==false or endedHere[id] then return true end
    if stop.waitForTurnIn then return false end
    local ready=api(C_QuestLog.ReadyForTurnIn,id)
    local complete=api(C_QuestLog.IsComplete,id)
    return ready==true or ready==1 or complete==true or complete==1
end
local function point(q,followDelivery)
    return {map=q.loc.map,x=q.loc.x*100,y=q.loc.y*100,
        name=(q.turn and "交付：" or "")..(q.loc.who and (q.title.." · "..q.loc.who) or q.title)..(q.loc.approx and "（目标附近）" or ""),
        questID=q.id,waitForTurnIn=q.turn,hint=q.loc.hint,followDelivery=followDelivery==true,
        title=q.title,goal=q.goal,progress=q.progress,approach=q.loc.approach,source=q.loc.source or (q.loc.db and "guide" or "checked")}
end
-- Read-only: do not select any map, change native tracking, or touch Blizzard pins.
FR.QuestAreaState=function(id)
    local inside=api(C_Minimap and C_Minimap.IsInsideQuestBlob,id)
    if inside==nil then inside=api(Minimap and Minimap.IsInsideQuestBlob,Minimap,id) end
    if type(inside)=="boolean" then return inside end
end
FR.QuestObjectiveUpdate=function(p,map)
    if not C_QuestLog or p.questID==5386 or checked[p.questID] then return end
    local progress,goal=objectives(p.questID)
    local changed=(progress~=nil and p.progress~=nil and progress~=p.progress)
        or (goal~=nil and p.goal~=nil and goal~=p.goal)
    local loc
    if p.map~=map then
        local onMap=poimap(map)
        loc=coords(p.questID,map,onMap,false)
        if loc and (loc.map~=map or (loc.source~="map-pin" and loc.source~="local-waypoint"
            and loc.source~="waypoint")) then loc=nil end
    end
    if changed and not loc then
        election[p.questID]=nil
        loc=coords(p.questID,map,poimap(map),false)
    end
    p.progress,p.goal=progress or p.progress,goal or p.goal
    if loc and (loc.map~=p.map or math.abs(loc.x*100-p.x)>.015 or math.abs(loc.y*100-p.y)>.015) then
        local fresh=point({id=p.questID,title=p.title or p.name,loc=loc,goal=p.goal,progress=p.progress},p.followDelivery)
        fresh.noWatch=p.noWatch
        return fresh
    end
end
local function bundle(q)
    local m,x,y=FR.Position()
    if not m or not x or not y or not q.loc or q.loc.map~=m then return end
    local px,py=x/100,y/100
    local gx,gy=q.loc.x,q.loc.y
    local base=distance(px,py,gx,gy)
    if base<.025 then return end
    local budget=math.min(.06,base*.24)
    local picked,seen={},{}
    for _=1,2 do
        local best,bestCost
        local direct=distance(px,py,gx,gy)
        local ax,ay=gx-px,gy-py
        if direct<.018 then break end
        for _,o in ipairs(list) do
            if o.id~=q.id and not seen[o.id] and o.loc and o.loc.map==m
                and not (o.high or (o.needsGroup and not o.party and not o.turn)) then
                local bx,by=o.loc.x-px,o.loc.y-py
                local fraction=(ax*bx+ay*by)/(direct*direct)
                local added=distance(px,py,o.loc.x,o.loc.y)+distance(o.loc.x,o.loc.y,gx,gy)-direct
                if fraction>.08 and fraction<.96 and added<=budget then
                    local cost=added+fraction*.013-(o.turn and .007 or 0)
                    if not bestCost or cost<bestCost then best,bestCost=o,cost end
                end
            end
        end
        if not best then break end
        budget=budget-(distance(px,py,best.loc.x,best.loc.y)+distance(best.loc.x,best.loc.y,gx,gy)-direct)
        px,py=best.loc.x,best.loc.y
        seen[best.id]=true; picked[#picked+1]=point(best)
    end
    if #picked==0 then return end
    picked[#picked+1]=point(q,true)
    return picked
end
local function unknownTurnIn(q,map)
    return {map=q.zone and q.zone>0 and q.zone or map, x=50,y=50,zoneOnly=true,
        name="交付："..q.title,questID=q.id,waitForTurnIn=true,unknownTurnIn=true}
end
FR.DeliveryPoint=function(id,map)
    election[id]=nil
    local choices=collect(id)
    for _,q in ipairs(choices) do
        if q.id==id and q.turn then
            return q.loc and point(q) or unknownTurnIn(q,map)
        end
    end
end
local function guide(q,forceSolo,detailsAlreadyOpen,noWatch)
    if not q then FR.Say("没有可推荐的任务。"); return end
    if questOwner then FR.StopOwned(questOwner) end
    FR.StopOwned("quest-bundle")
    questOwner=nil
    local function openPlan(stops)
        if noWatch then for _,p in ipairs(stops) do p.noWatch=true end end
        return FR.BeginQuestPlan(stops)
    end
    if not q.turn and FR.DungeonEntranceForQuest then
        local p=FR.DungeonEntranceForQuest(q.id,q.loc and q.loc.map)
        if p then
            p.name=q.title.." · "..p.name
            p.questID,p.followDelivery=q.id,true
            if openPlan({p}) then
                if panel then panel:Hide() end
                return
            end
        end
    end
    if q.id==5386 then
        local plan={point(q)}
        if not q.turn then
            plan[2]=point({id=q.id,title=q.title,loc=catchOfDay.finish,turn=true})
        end
        if openPlan(plan) then
            if panel then panel:Hide() end
            FR.Say(q.turn and "去鬼魂岗哨找纳塔卡交鱼。" or "先去葬影村找吉纳泽林拿两条鱼，再回鬼魂岗哨找纳塔卡。")
            return
        end
    end
    local plan=not forceSolo and FR.BundleEnabled() and bundle(q)
    if plan and openPlan(plan) then
        if panel then panel:Hide() end
        local names={}
        for i,p in ipairs(plan) do names[i]=p.name end
        FR.Say("顺路 "..(#plan-1).." 个："..table.concat(names," → ").."。/frnav skip 可跳过当前一站。")
        return
    end
    local owner="quest:"..q.id
    if q.loc and openPlan({point(q,true)}) then
        if panel then panel:Hide() end
        FR.Say((q.turn and "去交任务：" or "下一步：")..q.title.." · "..summarize(q))
    elseif q.turn and q.zone and q.zone>0 and openPlan({unknownTurnIn(q,q.zone)}) then
        if panel then panel:Hide() end
        FR.Say("暂未找到交付 NPC 的确切坐标，已暂停路线。")
    elseif q.zone and q.zone>0 and FR.StartZone(q.zone,q.title,owner) then
        questOwner=owner
        if not noWatch then track(q.id) end
        if panel then panel:Hide() end
        FR.Say("已开始导航到任务区域；游戏没有返回确切目标点。")
    else
        if not noWatch then track(q.id) end
        local open=QuestMapFrame_OpenToQuestDetails
        if open and not detailsAlreadyOpen then api(open,q.id) end
        FR.Say(L("已选择 ","Selected ")..q.title..L("；客户端未给出可指路的坐标。",". No confirmed position available."))
        if UIErrorsFrame and UIErrorsFrame.AddMessage then
            pcall(UIErrorsFrame.AddMessage,UIErrorsFrame,L("已选择任务，但没有可用坐标","Quest selected. No coordinates."),1,.78,.28,1)
        end
    end
end
local refresh, render
local function button(p,t,w,x,y,fn)
    local b=CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    b:SetSize(w,26); b:SetPoint("TOPLEFT",p,"TOPLEFT",x,y); b:SetText(t)
    b:SetScript("OnClick",fn); return b
end
local function build()
    if panel then return end
    panel=CreateFrame("Frame","ForeverRouteQuestPanel",UIParent,"BackdropTemplate")
    panel:SetSize(635,408); panel:SetPoint("CENTER")
    panel:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    panel:SetBackdropColor(.06,.10,.11,.98); panel:SetBackdropBorderColor(.45,.70,.44,1)
    panel:SetFrameStrata("DIALOG")
    panel:SetMovable(true); panel:EnableMouse(true); panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart",function(self) self:StartMoving() end)
    panel:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    panel:SetClampedToScreen(true)
    if UISpecialFrames then table.insert(UISpecialFrames,"ForeverRouteQuestPanel") end
    local title=panel:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    title:SetPoint("TOPLEFT",17,-17); title:SetText(L("下一步任务 | Quest Planner","Quest Planner"))
    button(panel,L("关闭","Close"),70,547,-13,function() panel:Hide() end)
    summary=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    summary:SetPoint("TOPLEFT",18,-56); summary:SetWidth(599); summary:SetJustifyH("LEFT")
    details=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    details:SetPoint("BOTTOMLEFT",18,57); details:SetWidth(599); details:SetJustifyH("LEFT")
    rows={}
    for i=1,LIMIT do
        local row=i
        rows[i]=button(panel,"",598,18,-102-(i-1)*29,function()
            local q=list[(page-1)*LIMIT+row]
            if q then selectedID=q.id; render(); guide(q) end
        end)
    end
    pagesLabel=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    pagesLabel:SetPoint("TOP",0,-286)
    button(panel,L("上一页","Back"),85,18,-269,function() page=math.max(1,page-1); render() end)
    button(panel,L("下一页","Next"),85,530,-269,function() page=page+1; render() end)
    navigator=button(panel,L("指路","Navigate"),158,18,-365,function() refresh(); guide(lookup(selectedID)) end)
    modeButton=button(panel,L("均衡","Balanced"),124,194,-365,function()
        mode=mode=="smart" and "near" or "smart"; if ForeverRouteDB then ForeverRouteDB.rankingMode=mode end; page=1; selectedID=nil; refresh()
    end)
    button(panel,L("刷新","Refresh"),85,338,-365,function() refresh() end)
    button(panel,L("副本导航","Dungeons"),100,443,-365,function() if FR.Dungeon then FR.Dungeon("") end end)
    bundleButton=button(panel,L("顺路开","Group on"),70,548,-365,function() FR.ToggleBundle(); render() end)
    panel:SetScript("OnUpdate",function(_,dt)
        waiting=waiting+dt
        if waiting >= (dirty and .25 or 2.5) then waiting=0; refresh() end
    end)
    panel:Hide()
end
render=function(message)
    summary:SetText(list[1] and (L("推荐：%s\n%s","Suggested · %s\n%s")):format(list[1].title,summarize(list[1]))
        or (message or L("没有能读取的已接任务。","No active quests available.")))
    local pages=math.max(1,math.ceil(#list/LIMIT))
    page=math.min(page,pages)
    pagesLabel:SetText((L("%d / %d · %d 项","%d / %d · %d quests")):format(page,pages,#list))
    for i=1,LIMIT do
        local q=list[(page-1)*LIMIT+i]
        local row=rows[i]
        if q then
            row:SetText((q.id==selectedID and "› " or "")..(q.turn and L("[交] ","[Turn in] ") or "")..q.title)
            row:Show()
        else row:Hide() end
    end
    local q=lookup(selectedID)
    if q and selectedID and q.id~=selectedID then selectedID=nil end
    details:SetText(q and (L("当前选中：%s\n%s","Selected · %s\n%s")):format(q.title,q.goal and (q.turn and summarize(q) or q.goal) or summarize(q))
        or L("只排序已接任务，不会自动接、交或打怪。","Active quests only. Complete objectives and turn in manually."))
    if q then navigator:Enable() else navigator:Disable() end
    modeButton:SetText(mode=="smart" and L("模式：均衡","Balanced") or L("模式：少折返","Less backtracking"))
    bundleButton:SetText(FR.BundleEnabled() and L("顺路开","Group on") or L("顺路关","Group off"))
end
refresh=function()
    dirty=false
    local why
    list,why=collect()
    if panel then render(why) end
end
FR.WorldRefresh=function()
    dirty=true
    election={}
    local function updated()
        local id=FR.ActiveQuestZone and FR.ActiveQuestZone()
        if not id then return end
        refresh()
        for _,q in ipairs(list) do
            if q.id==id and q.loc then
                local p=point(q)
                FR.StartPoint(p.map,p.x,p.y,p.name,"quest:"..id,p.hint)
                break
            end
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(1.5,updated) else updated() end
end
FR.Quest=function(arg)
    if arg=="next" then refresh(); guide(list[1]); return end
    build(); refresh(); panel:Show()
end

FR.Status=function()
    local version,build,_,toc=api(GetBuildInfo)
    local functions={
        {"任务日志",C_QuestLog and C_QuestLog.GetInfo},
        {"任务坐标",C_QuestLog and (C_QuestLog.GetNextWaypoint or C_QuestLog.GetQuestsOnMap)},
        {"追踪",C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID},
        {"飞行点",C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap}
    }
    local out={}
    for _,p in ipairs(functions) do out[#out+1]=p[1]..(type(p[2])=="function" and "✓" or "缺失") end
    FR.Say(("v0.10.53 | 客户端 %s (%s) | Interface %s / 目标 %d"):format(version or "?",build or "?",toc or "?",addonInterface))
    FR.Say(table.concat(out," · ").."（检查接口是否存在，不代表每个任务都有坐标。）")
    if toc and toc~=addonInterface then FR.Say("客户端接口版本已变，建议核对兼容性后再用。") end
end
local events=CreateFrame("Frame")
for _,e in ipairs({"QUEST_LOG_UPDATE","QUEST_POI_UPDATE","QUEST_ACCEPTED","QUEST_TURNED_IN","QUEST_REMOVED","ZONE_CHANGED_NEW_AREA","PLAYER_LEVEL_UP","GROUP_ROSTER_UPDATE"}) do
    pcall(events.RegisterEvent,events,e)
end
events:SetScript("OnEvent",function(_,e,id)
    dirty=true
    if n(id) then
        election[id]=nil
        if e=="QUEST_ACCEPTED" then endedHere[id]=nil end
        if e=="QUEST_TURNED_IN" or e=="QUEST_REMOVED" then endedHere[id]=true end
    end
    if (e=="QUEST_TURNED_IN" or e=="QUEST_REMOVED") and n(id) then
        FR.StopOwned("quest:"..id)
    end
end)

-- Follow a real player click without replacing Blizzard's existing click handler.
-- WoW Forever UI: Blizzard_ObjectiveTracker/Blizzard_QuestObjectiveTracker.lua.
local hooked, shortcut, layoutHook, hookedQuestie
local hookedPins=setmetatable({}, {__mode='k'})
local function clickFromTracker(_,block,mouseButton)
    if mouseButton~="LeftButton" or not clean(block) then return end
    if api(InCombatLockdown)==true or api(IsShiftKeyDown)==true or api(IsControlKeyDown)==true
        or api(IsAltKeyDown)==true or api(IsModifiedClick,"CHATLINK")==true
        or api(IsModifiedClick,"QUESTWATCHTOGGLE")==true then return end
    local id=n(block.id)
    if not id or id<=0 then return end
    refresh()
    for _,q in ipairs(list) do
        if q.id==id then
            guide(q,true,true)
            return
        end
    end
end

local function maybeHookPin(native,block)
    if not block then return end
    local pin=block.poiButton
    if not pin or hookedPins[pin] or type(pin.HookScript)~="function" then return end
    if api(InCombatLockdown)==true then return end
    local ok=pcall(pin.HookScript,pin,"OnClick",function(self,button)
        local parent=type(self.GetParent)=="function" and api(self.GetParent,self)
        if parent and parent.parentModule==native then clickFromTracker(native,parent,button) end
    end)
    if ok then hookedPins[pin]=true end
end

local function scanPins(native)
    local block=native.firstBlock
    for _=1,80 do
        if not block then break end
        maybeHookPin(native,block)
        block=block.nextBlock
    end
end

local function installClick()
    local native = _G.QuestObjectiveTracker
    if not hooked and native and type(native.OnBlockHeaderClick)=="function" and type(hooksecurefunc)=="function" then
        hooked=pcall(hooksecurefunc,native,"OnBlockHeaderClick",clickFromTracker)
    end
    if native and not layoutHook and type(native.UpdateSingle)=="function" and type(hooksecurefunc)=="function" then
        layoutHook=pcall(hooksecurefunc,native,"UpdateSingle",function(self,quest)
            if type(quest)=="table" and type(quest.GetID)=="function" and type(self.GetExistingBlock)=="function" then
                local id=n(api(quest.GetID,quest))
                if id and id>0 then maybeHookPin(self,api(self.GetExistingBlock,self,id)) end
            end
        end)
        scanPins(native)
    end
    if not hookedQuestie and type(hooksecurefunc)=="function" and QuestieLoader and QuestieLoader.ImportModule then
        local U=api(QuestieLoader.ImportModule,QuestieLoader,"TrackerUtils")
        if type(U)=="table" and type(U.FocusQuest)=="function" then
            hookedQuestie=pcall(hooksecurefunc,U,"FocusQuest",function(_,id,expectedQuest)
                if type(expectedQuest)=="table" then clickFromTracker(nil,{id=id},"LeftButton") end
            end)
        end
    end
    if not shortcut and Minimap and not (ForeverRouteDB and ForeverRouteDB.navigationOnly) then
        shortcut=CreateFrame("Button","ForeverRouteMinimapQuestButton",Minimap,"UIPanelButtonTemplate")
        shortcut:SetSize(50,23)
        shortcut:SetPoint("TOPRIGHT",Minimap,"BOTTOMLEFT",31,10)
        shortcut:SetText(L("任务","Quests"))
        shortcut:RegisterForClicks("LeftButtonUp","RightButtonUp")
        shortcut:SetScript("OnClick",function(_,button)
            if button=="RightButton" then FR.Quest("next")
            elseif panel and panel:IsShown() then panel:Hide()
            else FR.Quest("") end
        end)
        shortcut:SetScript("OnEnter",function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self,"ANCHOR_LEFT")
            GameTooltip:SetText(L("无限路标 · 任务","ForeverRoute · Quests"))
            GameTooltip:AddLine("左键：打开任务列表  /  右键：导航到首选任务",1,1,1,true)
            GameTooltip:Show()
        end)
        shortcut:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
    end
end
local clickEvents=CreateFrame("Frame","ForeverRouteQuestClickEvents")
clickEvents:RegisterEvent("PLAYER_LOGIN")
clickEvents:RegisterEvent("ADDON_LOADED")
clickEvents:SetScript("OnEvent",function(self)
    if api(IsLoggedIn)~=true then return end
    installClick()
    if hooked and (shortcut or (ForeverRouteDB and ForeverRouteDB.navigationOnly)) and (not Questie or hookedQuestie) then self:UnregisterEvent("ADDON_LOADED") end
end)

-- The client owns the native quest order. Never remove/re-add watches
-- to simulate ordering: rejection is not atomic and can affect selection.
-- The existing recommendation panel refreshes while open and shares the
-- same ranking with /frnav next. The compatibility command touches no watches.
FR.AutoSort=function(arg)
    if not ForeverRouteDB then return end
    ForeverRouteDB.nativeAutoSort=false
    if arg=="on" then
        FR.Quest("")
        FR.Say("推荐列表会随位置和任务状态刷新。原生任务栏顺序保持不变。")
    elseif arg=="off" then
        FR.Say("原生任务栏不由插件重排。已追踪任务保持不变。")
    else
        FR.Say("任务排序：/frnav quest 查看推荐；/frnav next 指路首选。原生任务栏不重排。")
    end
end

-- QuestDB's read-only directed walk graph (same outdoor area only).
-- Require close, plausible first/last joins; never pretend it is a full navigation mesh.
local maps={}
local function roadDistance(ax,ay,bx,by)
    local dx,dy=ax-bx,ay-by
    return math.sqrt(dx*dx+dy*dy)
end
local bounds={
    -- (continent, north, west, width, height). Pinned zone geometry, not quest routes.
    [1421]={0,1666.67,3450,4200,2800},
    -- UiMapAssignment #46734, map 1424 (Hillsbrad Foothills).
    [1424]={0,400,1066.6666,3200,2133.3333},
    -- UiMapAssignment #46726, map 1416 (Alterac Mountains).
    [1416]={0,1500,783.3333,2800,1866.66666},
}
local function axisMap(c,north,west,w,h,source)
    return {continent=c,source=source,
        world=function(x,y) return north-y*h/100,west-x*w/100 end,
        map=function(x,y) return (west-y)*100/w,(north-x)*100/h end}
end
local function readAnchor(map)
    if not C_Map or not FR.Position or api(IsInInstance)==true then return end
    local info=api(C_Map.GetMapInfo,map)
    local zone=Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    if type(info)~="table" or n(info.mapType)~=zone then return end
    local current,u,v=FR.Position()
    if current~=map or not n(u) or not n(v) then return end
    local north,west,_,c=api(UnitPosition,"player")
    if not n(north) or not n(west) or (c~=0 and c~=1) then return end
    return c,u,v,north,west
end
local function calibration(map)
    if not C_Map then return end
    local cached=maps[map]
    if cached and cached.source~="anchor" then return cached end
    local w,h=api(C_Map.GetMapWorldSize,map)
    local b=bounds[map]
    local fallback
    if b and n(w) and n(h) and math.abs(w-b[4])<=15 and math.abs(h-b[5])<=15 then
        fallback=axisMap(b[1],b[2],b[3],b[4],b[5],"bounds")
    end
    local ac,au,av,an,aw=readAnchor(map)
    local function anchor()
        if not ac or not n(w) or not n(h) or w<350 or h<350 or w>26000 or h>26000 then return end
        if cached and cached.continent==ac then
            local nx,wy=cached.world(au,av)
            if roadDistance(nx,wy,an,aw)<=12 then return cached end
        end
        return axisMap(ac,an+av*h/100,aw+au*w/100,w,h,"anchor")
    end
    local function recover()
        local state=fallback or anchor()
        if state then maps[map]=state end
        return state
    end
    if cached and cached==anchor() then return cached end
    if not CreateVector2D or not C_Map.GetWorldPosFromMapPos then return recover() end
    local function at(x,y)
        local id,p=api(C_Map.GetWorldPosFromMapPos,map,CreateVector2D(x,y))
        if not p or not n(id) then return end
        local a,b=api(p.GetXY,p)
        if n(a) and n(b) then return id,a,b end
    end
    local c,ox,oy=at(.25,.25)
    local ce,ex,ey=at(.75,.25)
    local cs,sx,sy=at(.25,.75)
    if not c or c~=ce or c~=cs or (c~=0 and c~=1) then return recover() end
    ex,ey,sx,sy=2*(ex-ox),2*(ey-oy),2*(sx-ox),2*(sy-oy)
    local det=ex*sy-ey*sx
    if math.abs(det)<10000 then return recover() end
    local swap=math.abs(ex)>math.abs(ey)
    local north=sx
    local west=ey
    if swap then north,west=sy,ex end
    local function sign(x) return x<0 and 1 or -1 end
    if north==0 or west==0 then return recover() end
    if not swap and (math.abs(ex)>.03*math.abs(ey) or math.abs(sy)>.03*math.abs(sx)) then return recover() end
    if swap and (math.abs(ey)>.03*math.abs(ex) or math.abs(sx)>.03*math.abs(sy)) then return recover() end
    local ns,ws=sign(north),sign(west)
    local state={continent=c,source="map-api"}
    state.world=function(x,y)
        local u,v=x/100-.25,y/100-.25
        local ax,ay=ox+ex*u+sx*v,oy+ey*u+sy*v
        if swap then return ay*ns,ax*ws end
        return ax*ns,ay*ws
    end
    state.map=function(x,y)
        local ax,ay=x*ns,y*ws
        if swap then ax,ay=ay,ax end
        local a,b=ax-ox,ay-oy
        return 100*((a*sy-b*sx)/det+.25),100*((b*ex-a*ey)/det+.25)
    end
    if fallback then
        for _,q in ipairs({{25,25},{75,75}}) do
            local wx,wy=state.world(q[1],q[2])
            local fx,fy=fallback.world(q[1],q[2])
            if c~=fallback.continent or roadDistance(wx,wy,fx,fy)>25 then return recover() end
        end
    elseif ac then
        local nx,wy=state.world(au,av)
        if c~=ac or roadDistance(nx,wy,an,aw)>35 then return recover() end
    end
    maps[map]=state
    return state
end
local function getlib()
    if type(LibStub)=="table" then return api(LibStub.GetLibrary,LibStub,"LibQuestDB-1.0",true) end
    if type(LibStub)=="function" then return api(LibStub,"LibQuestDB-1.0",true) end
end
local continents={}
local function graph(lib,map,pulse)
    local t=calibration(map)
    if not t then return end
    local net=continents[t.continent]
    if not net then
        local g=api(lib.GetPathGraph,lib,t.continent)
        if type(g)~="table" or type(g.links)~="table" or type(g.nodes)~="table" or type(g.path)~="function" then return end
        local walk=lib.PATH_TYPE and lib.PATH_TYPE.WALK or 1
        local edges,all={},{}
        -- Validate all three public coordinates together on the cold path.
        -- Secret fields must be rejected before any comparison or math.
        local kind,secret=type,issecretvalue
        local sqrt=math.sqrt
        for i=1,#g.links do
            local e=g.links[i]
            if pulse and i%48==0 then pulse(48) end
            local a,b=g.nodes[e.from],g.nodes[e.to]
            -- No boats, lifts or water shortcuts on a land polyline.
            if e.type==walk and a and b and a.continent==t.continent and b.continent==t.continent
                    and (e.swim or 0)==0 then
                local ok,pts=pcall(g.path,e.from,e.to)
                if ok and type(clean(pts))=="table" and #pts>=2 then
                    local length=0
                    local minX,maxX,minY,maxY=math.huge,-math.huge,math.huge,-math.huge
                    -- Keep one length per edge. Only nearby polylines need
                    -- segment offsets, computed during projection below.
                    local valid=true
                    local lastX,lastY
                    for i=1,#pts do
                        local point=pts[i]
                        local px,py,pz=point.x,point.y,point.z
                        if (secret and (secret(px) or secret(py) or secret(pz)))
                           or kind(px)~="number" or px~=px or kind(py)~="number" or py~=py
                           or (pz~=nil and (kind(pz)~="number" or pz~=pz)) then
                            valid=false
                            break
                        end
                        if lastX then
                            local dx,dy=px-lastX,py-lastY
                            length=length+sqrt(dx*dx+dy*dy)
                        end
                        if px<minX then minX=px end
                        if px>maxX then maxX=px end
                        if py<minY then minY=py end
                        if py>maxY then maxY=py end
                        lastX,lastY=px,py
                    end
                    if valid and length>0 and roadDistance(a.x,a.y,pts[1].x,pts[1].y)<=9
                       and roadDistance(b.x,b.y,pts[#pts].x,pts[#pts].y)<=9 then
                        local rec={from=e.from,to=e.to,pts=pts,len=length,
                            minX,maxX,minY,maxY}
                        local list=edges[e.from] or {}
                        list[#list+1]=rec; edges[e.from]=list
                        all[#all+1]=rec
                    end
                end
            end
        end
        net={edges=edges,all=all,nodes=g.nodes}
        continents[t.continent]=net
    end
    return {t=t,net=net}
end
-- Snap to the closest point ON a recorded road, not to its potentially distant intersection.
local function joins(net,x,y,radius,height,pulse,atStart)
    local found={}
    -- Empty bounding-box probes cost much less than projection. Retain
    -- the timer check every 96 edges and charge actual segments separately.
    local work=0
    local left,right,bottom,top=x-radius,x+radius,y-radius,y+radius
    local radius2,sqrt=radius*radius,math.sqrt
    -- The four array slots hold minX, maxX, minY and maxY.
    local all=net.all
    for i=1,#all do
        local e=all[i]
        if pulse and i%96==0 then pulse(8) end
        if right>=e[1] and left<=e[2] and top>=e[3] and bottom<=e[4] then
            local best,at,overlap=nil,0,false
            for i=1,#e.pts-1 do
                if pulse then
                    work=work+1
                    if work==96 then work=0; pulse(48) end
                end
                local a,b=e.pts[i],e.pts[i+1]
                local dx,dy=b.x-a.x,b.y-a.y
                local l=dx*dx+dy*dy
                if l>0 then
                    local nextAt=at+sqrt(l)
                    local t=((x-a.x)*dx+(y-a.y)*dy)/l
                    if t<0 then t=0 elseif t>1 then t=1 end
                    local px,py=a.x+t*dx,a.y+t*dy
                    local rx,ry=x-px,y-py
                    local d2=rx*rx+ry*ry
                    -- Skip distant projections before interpolating height.
                    -- Keep the original distance check at the cutoff.
                    if d2<=radius2+1e-8 then
                        local d=sqrt(d2)
                        local z=a.z and b.z and a.z+t*(b.z-a.z) or nil
                        local rise=height and z and math.abs(height-z) or 0
                        local score=d+2*rise
                        -- A folded polyline may pass the goal twice. Keep
                        -- that ambiguity even though only one projection per
                        -- directed walk survives into the candidate list.
                        if not atStart and d<=2 and best and best.gap<=2 and
                           (not best.z or not z or math.abs(best.z-z)>1 or
                            roadDistance(best.x,best.y,px,py)>.1) then overlap=true end
                        if d<=radius and rise<=12 and (not best or score<best.gap) then
                            best=best or {edge=e}
                            best.seg,best.x,best.y,best.z=i,px,py,z
                            best.gap,best.at,best.segStart=score,at+t*(nextAt-at),at
                        end
                    end
                    at=nextAt
                end
            end
            if best then
                if overlap then best.overlap=true end
                found[#found+1]=best
            end
        end
    end
    table.sort(found,function(a,b) return a.gap<b.gap end)
    -- A player already on a recorded arm should follow that arm back to
    -- its junction. Do not trade a real return edge for a lateral snap.
    if atStart and found[1] and found[1].gap<=1.5 then
        local limit=found[1].gap+1
        while found[#found].gap>limit do found[#found]=nil end
    elseif not atStart and found[1] and found[1].gap<=1 then
        local nearest=found[1]
        local tolerance=.5
        -- A destination beside the road can still have one unmistakable
        -- projection. Require an interior point and check competing roads
        -- before pruning an incoming edge. Opposite directions can share it.
        if nearest.gap>.5 and not nearest.overlap and nearest.z and nearest.at>0 and nearest.at<nearest.edge.len then
            tolerance=nearest.gap+1e-8
            for i=2,#found do
                local other=found[i]
                if other.gap>nearest.gap+1 then break end
                if other.overlap or not other.z or math.abs(nearest.z-other.z)>1
                   or roadDistance(nearest.x,nearest.y,other.x,other.y)>.1 then
                    tolerance=.5
                    break
                end
            end
        end
        -- A goal just beyond a junction can be cheaper to approach by
        -- stopping on its incoming arm. Keep the recorded turn when both
        -- directed edges actually meet there at the same elevation.
        for _,target in ipairs(found) do
            if target.gap>tolerance then break end
            if target.at<=24 then
                local start=target.edge.pts[1]
                for i=#found,2,-1 do
                    local alt=found[i]
                    if alt.gap<=target.gap+1 then break end
                    local edge=alt.edge
                    if edge.to==target.edge.from and edge.len-alt.at<=24
                       and target.z and alt.z and math.abs(target.z-alt.z)<=4 then
                        local finish=edge.pts[#edge.pts]
                        if finish.z and start.z and math.abs(finish.z-start.z)<=1
                           and roadDistance(finish.x,finish.y,start.x,start.y)<=.1 then
                            table.remove(found,i)
                        end
                    end
                end
            end
        end
    end
    while #found>10 do found[#found]=nil end
    return found
end
-- QuestDB's walkable terrain cells. Restrict links to documented neighbours;
-- no straight-line bridge is ever added to the displayed route.
-- Full-detail tiles can contain several times as many vertices as the
-- coarse tiles. Trim by vertex count only between searches. Node identity
-- must remain stable for the open set and predecessor map during a search.
local tileCache,cachedNodes,touch={},0,0
-- Only reclaim detached vertices between searches. Suspended jobs still
-- hold identities in their heap, so overlapping searches skip eviction.
local active=setmetatable({},{__mode="k"})
local spare,spareCount={},0
-- Tile arrays are separate from vertex objects. Keep a small number of
-- empty containers, without retaining a graph, flags or packed iterators.
local freeTiles={}
-- Detached cross-tile adjacency lists hold triples of integers. Never
-- recycle a published list or retain unusual high-degree allocations.
local freeCross={}
local function sharedTiles(pulse)
    for owner in pairs(active) do
        if owner~=pulse then return true end
    end
end
-- Mesh vertices use a contiguous header and a variable neighbour tail.
-- False keeps the header dense for Lua 5.1 and 5.4 length semantics.
-- Recorded paths and exported route points retain their named fields.
-- Only dry vertices can be visited. A wet mark always wins over road.
local MX,MY,MZ,MKIND,MSLOT=1,2,3,4,5
-- Only border vertices need a list of tile crossings. Keys are weak so
-- tiles dropped outside the recycling pool cannot leave a graph behind.
local crossings=setmetatable({},{__mode="k"})
local LAND,ROAD,WATER=0,1,2
-- A repeated trip can be followed by a series of one-off area changes.
-- Keep only a time range, never a reference to a tile or a cached route.
local recent={serial=0}
local function noteTrip(c,ax,ay,bx,by,detail,pulse)
    local r=recent
    r.serial=r.serial+1
    r.returning=false
    if detail~="full" or sharedTiles(pulse) then
        r.c,r.untilTrip=nil,nil
        return
    end
    if r.pending then r.last=touch; r.pending=nil end
    if r.untilTrip and r.serial<=r.untilTrip and r.home==c and r.c~=nil
        and math.abs(ax-r.hx)<=2 and math.abs(ay-r.hy)<=2
        and math.abs(bx-r.gx)<=2 and math.abs(by-r.gy)<=2 then
        r.returning=true
    end
    if r.c==c and math.abs(ax-r.ax)<=2 and math.abs(ay-r.ay)<=2
        and math.abs(bx-r.bx)<=2 and math.abs(by-r.by)<=2 then
        r.home,r.hx,r.hy,r.gx,r.gy=c,ax,ay,bx,by
        r.first,r.last,r.untilTrip,r.pending=r.begin,touch,r.serial+10,true
    end
    r.c,r.ax,r.ay,r.bx,r.by,r.begin=c,ax,ay,bx,by,touch
end
-- Detached tiles count against the same spare capacity, and are not
-- queryable. Only a complete tile may be deferred. Remove it from the
-- queue before any pulse so concurrent jobs cannot recycle it twice.
local retired,retiredCount={},0
local function recycleTile(old,detail,spareLimit,pulse)
    local total=#old
    local recycle=math.min(total,spareLimit-spareCount-retiredCount)
    -- Cache only empty tile arrays. A full-detail eviction can retire
    -- more than twelve tiles while all their vertices still fit the pool.
    local keep=detail=="full" and #freeTiles<36 and total==recycle
    for i=1,recycle do
        local p=old[i]
        if keep then old[i]=nil end
        if p[6] then
            -- Every vertex has at least four preallocated neighbour
            -- slots. Clear the common case without a length scan.
            if p[10] then
                for j=#p,10,-1 do p[j]=nil end
            end
            p[6],p[7],p[8],p[9]=nil,nil,nil,nil
        end
        local cross=crossings[p]
        if cross and #cross<=24 and #freeCross<4096 then
            for j=#cross,1,-1 do cross[j]=nil end
            freeCross[#freeCross+1]=cross
        end
        if cross then crossings[p]=nil end
        p[MKIND]=LAND
        spareCount=spareCount+1
        spare[spareCount]=p
        if pulse and i%512==0 then
            pulse(12)
            -- Another search may have started while we yielded.
            if sharedTiles(pulse) then return false end
        end
    end
    if keep then
        old.edges,old.links,old.used=nil,nil,nil
        freeTiles[#freeTiles+1]=old
    end
    return true
end
local function trimTiles(pulse,detail)
    if cachedNodes<=48000 or sharedTiles(pulse) then return end
    -- One full-resolution trip can replace more than 24k vertices at once.
    -- Reuse up to one cacheful on that detail only. Never preallocate it.
    local spareLimit=detail=="full" and 48000 or 24000
    -- Keep nearby full-detail tiles warm without raising the eviction trigger.
    local retain=detail=="full" and 40000 or 32000
    local keys={}
    for key in pairs(tileCache) do keys[#keys+1]=key end
    local first,last
    if recent.untilTrip and recent.serial<=recent.untilTrip then
        local size=0
        for _,key in ipairs(keys) do
            local tile=tileCache[key]
            if tile.used>recent.first and tile.used<=recent.last then size=size+#tile end
        end
        if size<=retain*.5 then first,last=recent.first,recent.last end
    end
    table.sort(keys,function(a,b)
        local x,y=tileCache[a].used,tileCache[b].used
        if first then
            local keepX=x>first and x<=last
            local keepY=y>first and y<=last
            if keepX~=keepY then return keepY end
        end
        return x<y
    end)
    for _,key in ipairs(keys) do
        if cachedNodes<=retain then break end
        local old=tileCache[key]
        cachedNodes=cachedNodes-#old
        tileCache[key]=nil
        if first and recent.returning and retiredCount+spareCount+#old<=spareLimit and #retired<36 then
            -- Already detached from tileCache. A hit-only return never
            -- needs to unpack these vertices before showing its line.
            retired[#retired+1]=old
            retiredCount=retiredCount+#old
        elseif not recycleTile(old,detail,spareLimit,pulse) then return end
    end
end
local noLinks={}
local function tileIndex(v) return math.floor(32-v/533.3333333333) end
-- Packed vertex indices recur across every tile. Share the conversion,
-- keeping unusual and zero-padded encodings on the normal parser.
-- Coordinates and vertex IDs are captured as signed decimal strings.
-- Intern repeated values once. Never cache zero-padded or negative-zero
-- aliases, so a malformed tile cannot grow the table without bound.
local worldNumbers=setmetatable({}, {__index=function(t,token)
    local v=tonumber(token)
    if v and v>=-17067 and v<=17067 and (token=="0" or
        (token:byte(1)~=48 and (v>0 or (v<0 and token:byte(2)~=48)))) then
        t[token]=v
    end
    return v
end})
-- Height and endpoint checks only need positions and flags. Delay edges
-- until a tile is entered. The shared iterators advance one complete link
-- before yielding, so a second job can safely finish the same tile.
local function ensureEdges(out,pulse)
    local work,ids=0,worldNumbers
    -- Endpoint-only scans need flags but no adjacency. Create each
    -- iterator on first expansion, publishing it before any yield.
    if out.edges then
        if type(out.edges)=="string" then out.edges=out.edges:gmatch("(%d+),(%d+);?") end
        for a,b in out.edges do
            local p,q=out[ids[a]],out[ids[b]]
            if p and q and p~=q then
                p[#p+1]=q
                q[#q+1]=p
            end
            if pulse then
                work=work+1
                if work==256 then work=0; pulse(12) end
            end
        end
        out.edges=nil
    end
    if out.links then
        if type(out.links)=="string" then out.links=out.links:gmatch("(%d+):(%d+):(%d+):(%d+)") end
        for a,row,col,b in out.links do
            local p=out[ids[a]]
            if p then
                -- Store row, column and destination index together in source
                -- order. A triple is complete before the next coroutine yield.
                local links=crossings[p] or table.remove(freeCross) or {}
                local i=#links
                links[i+1],links[i+2],links[i+3]=ids[row],ids[col],ids[b]
                crossings[p]=links
            end
            if pulse then
                work=work+1
                if work==256 then work=0; pulse(12) end
            end
        end
        out.links=nil
    end
end
local function markTile(out,packed,kind,pulse,work)
    if not packed or packed=="" then return work end
    local ids=worldNumbers
    for a in packed:gmatch("%d+") do
        local p=out[ids[a]]
        if p and kind>p[MKIND] then p[MKIND]=kind end
        if pulse then
            work=work+1
            if work==256 then work=0; pulse(12) end
        end
    end
    return work
end
local function tilePositions(lib,c,r,k,pulse)
    -- World grid indices are integers in [0,63]. Keep the original
    -- key outside that range so boundary probes cannot alias a tile.
    local key
    if r>=0 and r<64 and k>=0 and k<64 then
        key=(c*64+r)*64+k
    else
        key=c..":"..r..":"..k
    end
    touch=touch+1
    local cached=tileCache[key]
    if cached then cached.used=touch; return cached end
    local ns,es,cs,wet,rs=api(lib.GetWalkTile,lib,c,r,k)
    if type(ns)~="string" or ns=="" then return end
    -- Yield while unpacking dense tiles. Never publish a partial tile:
    -- another position check can read it while the planner is suspended.
    local out,count=table.remove(freeTiles) or {},0
    local tonumber=tonumber
    local coord=worldNumbers
    local dense=api(lib.GetWalkDetail,lib)=="full"
    for x,y,z in ns:gmatch("(-?%d+),(-?%d+),(-?%d+);?") do
        -- The array part of each node holds its neighbours in source order.
        if spareCount==0 and retiredCount>0 and dense then
            local chunk=table.remove(retired)
            retiredCount=retiredCount-#chunk
            recycleTile(chunk,"full",48000,pulse)
        end
        local p=spare[spareCount]
        if p then
            spare[spareCount]=nil
            spareCount=spareCount-1
            p[MX],p[MY],p[MZ]=coord[x],coord[y],coord[z]
        elseif dense then
            -- Leave room for six neighbours on dense tiles. Recycled
            -- vertices can then take a higher degree without resizing.
            p={coord[x],coord[y],coord[z],LAND,0,nil,nil,nil,nil,nil,nil}
        else
            p={coord[x],coord[y],coord[z],LAND,0,nil,nil,nil,nil}
        end
        count=count+1
        out[count]=p
        if pulse and count%256==0 then pulse(12) end
    end
    local work=count%256
    out.edges=es~="" and es or nil
    out.links=cs~="" and cs or nil
    work=markTile(out,wet,WATER,pulse,work)
    markTile(out,rs,ROAD,pulse,work)
    if tileCache[key] then return tileCache[key] end
    cachedNodes=cachedNodes+#out
    out.used=touch
    tileCache[key]=out
    return out
end
-- One bounded set of dense ranking columns. A suspended scan owns its
-- columns exclusively. Only numeric keys and scores may survive a return.
local freeRank
local function nearWalk(lib,c,x,y,radius,z,roadOnly,maxCandidates,pulse)
    -- Broad endpoint scans usually discard all but six records. Narrow
    -- height, resumption and road-only searches keep most matches and
    -- need no parallel arrays.
    local out,points,tiles,gaps,scores,columns
    if not roadOnly and radius>=42 and (maxCandidates or 6)<=6 then
        columns=freeRank or {{},{},{},{},{}}
        freeRank=nil
        out,points,tiles,gaps,scores=columns[1],columns[2],columns[3],columns[4],columns[5]
    else
        out={}
    end
    local low,high=x-radius,x+radius
    local limit,sqrt,abs=radius*radius,math.sqrt,math.abs
    for r=tileIndex(x+radius),tileIndex(x-radius) do
        for k=tileIndex(y+radius),tileIndex(y-radius) do
            local tile=tilePositions(lib,c,r,k,pulse)
            for i=1,tile and #tile or 0 do
                local p=tile[i]
                if pulse and i%512==0 then pulse(8) end
                -- Test one coordinate before reading flags and the second
                -- coordinate. The circular cutoff and ranking are unchanged.
                local px=p[MX]
                if px>=low and px<=high and p[MKIND]~=WATER and (not roadOnly or p[MKIND]==ROAD) then
                    local dx,dy=px-x,p[MY]-y
                    local d2=dx*dx+dy*dy
                    if d2<=limit then
                        local dz=z and abs(p[MZ]-z) or 0
                        if dz<=16 then
                            local d=sqrt(d2)
                            local n=#out+1
                            if scores then
                                out[n],points[n],tiles[n]=n,p,tile
                                gaps[n],scores[n]=d,d+dz*2
                            else
                                out[n]={p=p,tile=tile,gap=d,score=d+dz*2}
                            end
                        end
                    end
                end
            end
        end
    end
    if scores then
        table.sort(out,function(a,b) return scores[a]<scores[b] end)
        local result={}
        local count=#out
        for i=1,math.min(count,maxCandidates or 6) do
            local j=out[i]
            result[i]={p=points[j],tile=tiles[j],gap=gaps[j],score=scores[j]}
        end
        if not freeRank and count<=512 then
            for i=count,1,-1 do out[i],points[i],tiles[i]=nil,nil,nil end
            freeRank=columns
        end
        return result
    else
        table.sort(out,function(a,b) return a.score<b.score end)
    end
    for i=#out,(maxCandidates or 6)+1,-1 do out[i]=nil end
    return out
end
local floorIndex=math.floor
-- Compact queue entries use [1] for the node or next free slot,
-- [2] for path cost and [3] for priority. Ties remain left-first.
local function push(heap,node,g,f)
    local i=heap.size+1
    heap.size=i
    while i>1 do
        local j=floorIndex(i*.5)
        local parent=heap[j]
        if parent[3]<=f then break end
        heap[i]=parent; i=j
    end
    local slot=heap.free
    if slot then
        heap.free=slot[1]
        slot[1],slot[2],slot[3]=node,g,f
    else
        heap.allocated=heap.allocated+1
        slot={node,g,f}
    end
    heap[i]=slot
end
local function pop(heap)
    local best=heap[1]
    local size=heap.size
    local last=heap[size]
    heap[size]=nil
    size=size-1
    heap.size=size
    local node=best[1]
    best[1]=heap.free
    heap.free=best
    if size==0 then return node,best[2],best[3] end
    -- Read child slots once. Preserve left-first ties and stop on equality.
    local i,j,limit=1,2,last[3]
    while j<size do
        local child,right=heap[j],heap[j+1]
        if right[3]<child[3] then j,child=j+1,right end
        if child[3]>=limit then break end
        heap[i]=child
        i=j
        j=j+j
    end
    -- An even heap has one possible left-only child.
    if j==size and heap[j][3]<limit then heap[i]=heap[j]; i=j end
    heap[i]=last
    return node,best[2],best[3]
end
-- Two nearly superimposed surfaces require more than a nearest-XY vote.
-- Check this before pruning candidates, including on the sparser 16 yd mesh.
local function stacked(cells)
    local a=cells[1]
    if not a or a.gap>6 then return false end
    for i=2,#cells do
        local b=cells[i]
        if b.gap>a.gap+2 then break end
        if math.abs(a.p[MZ]-b.p[MZ])>7 and roadDistance(a.p[MX],a.p[MY],b.p[MX],b.p[MY])<=3 then return true end
    end
    return false
end
-- Planning and drawing can query the same outdoor reading several times
-- per frame. Keep only one confirmed correction, never a tile or candidate.
local zero={}
local function getHeight(continent,wx,wy,pulse)
    local ax,ay,h,world=api(UnitPosition,"player")
    if not n(h) or not n(world) or world~=continent or not n(wx) or not n(wy)
       or not n(ax) or not n(ay)
       or math.min(roadDistance(ax,ay,wx,wy),roadDistance(ay,ax,wx,wy))>50 then
        zero.time=nil
        return
    end
    if h~=0 or api(IsInInstance)==true or api(IsIndoors)==true then
        zero.time=nil
        return h
    end
    local lib=getlib()
    if not lib then zero.time=nil;return h end
    local now,detail=api(GetTime),api(lib.GetWalkDetail,lib)
    if zero.time and n(now) and now>=zero.time and now-zero.time<=.25
       and zero.lib==lib and zero.detail==detail and zero.world==world
       and zero.ax==ax and zero.ay==ay and zero.wx==wx and zero.wy==wy then
        return zero.height,"mesh-zero"
    end
    zero.time=nil
    -- Preserve real sea-level points and ambiguous stacked layers.
    local ground=nearWalk(lib,continent,wx,wy,24,nil,false,24,pulse)
    if not ground[1] or ground[1].gap>17 then return h end
    local lo,hi=math.huge,-math.huge
    for _,q in ipairs(ground) do
        lo,hi=math.min(lo,q.p[MZ]),math.max(hi,q.p[MZ])
    end
    if not stacked(ground) and hi-lo<=10 and (lo>16 or hi< -16) then
        local corrected=ground[1].p[MZ]
        if n(now) and detail then
            zero.lib,zero.detail,zero.world=lib,detail,world
            zero.ax,zero.ay,zero.wx,zero.wy=ax,ay,wx,wy
            zero.time,zero.height=now,corrected
        end
        return corrected,"mesh-zero"
    end
    return h
end
FR.RouteHeight=function(map,x,y)
    local t=calibration(map)
    if t and x and y then
        local wx,wy=t.world(x,y)
        return getHeight(t.continent,wx,wy)
    end
end
-- A close match on the terrain graph is a routing constraint. Otherwise
-- the cost of walking around a fork can exceed the penalty for jumping it.
local function anchorNearby(candidates)
    local first=candidates[1]
    if not first or first.score>3 then return end
    for i=#candidates,2,-1 do
        local other=candidates[i]
        if other.score>first.score+1 then
            candidates[i]=nil
        elseif math.abs(first.p[MZ]-other.p[MZ])>7 then
            -- The two levels cannot be distinguished at this position.
            return false
        end
    end
    return true
end
-- Keep only coordinates for branch comparisons, never a reference to a
-- terrain tile or an extra point in the drawable path.
local function addArm(arms,t,origin,p,following)
    if not p or p.wet or not origin.z or not p.z or math.abs(origin.z-p.z)>7 then return end
    local x,y=t.map(p.x,p.y)
    local arm={x=x,y=y,z=p.z}
    arms[#arms+1]=arm
    -- Only recorded walks have a definite successor past a short bend.
    -- Retain the real segment for comparison, never a chord or extra line.
    local first=following and roadDistance(origin.x,origin.y,p.x,p.y)
    if first and first<24 and following.z
       and math.abs(following.z-origin.z)<=7 and math.abs(following.z-p.z)<=7 then
        local ex,ey=t.map(following.x,following.y)
        arm.exit={x=ex,y=ey,z=following.z}
        arm.first=first
        arm.second=roadDistance(p.x,p.y,following.x,following.y)
    end
end
-- When there is no measured player height, a coincident recorded land
-- junction can identify the start of a route. Require independent outgoing
-- walks with the same height, and a dry cell on that surface.
local function recordedSurface(c,x,y,cells)
    local net=continents[c]
    if not net or api(IsIndoors)~=false or api(IsInInstance)~=false then return end
    local level,count=nil,0
    for id,edges in pairs(net.edges) do
        local node=net.nodes[id]
        if roadDistance(node.x,node.y,x,y)<.5 then
            local seen={}
            for _,edge in ipairs(edges) do
                local p=edge.pts[1]
                if p.z and roadDistance(p.x,p.y,x,y)<.5 then
                    if level and math.abs(level-p.z)>1 then return end
                    level=p.z
                    if not seen[edge.to] then count=count+1; seen[edge.to]=true end
                end
            end
        end
    end
    if count<2 then return end
    for _,cell in ipairs(cells) do
        if cell.gap<=3 and math.abs(level-cell.p[MZ])<=1 then return level end
    end
end
local function measuredOutside(c,ax,ay)
    if api(IsIndoors)~=false or api(IsInInstance)~=false then return end
    local u,v,z,world=api(UnitPosition,"player")
    if c~=world or not n(z) or z==0 or not n(u) or not n(v) then return end
    if math.min(roadDistance(u,v,ax,ay),roadDistance(v,u,ax,ay))<=2 then return z end
end
-- A recorded walk can end near a disconnected terrain chain. Only
-- a fresh player observation on that chain can start a separate leg.
FR.ResumeAnchor=function(map,x,y,endpoint)
    local lib=getlib()
    local t=lib and calibration(map)
    if not t or not endpoint.z then return end
    local detail=api(lib.GetWalkDetail,lib)
    if detail~="16" and detail~="full" then return end
    local ax,ay=t.world(x,y)
    local c=t.continent
    local z=measuredOutside(c,ax,ay)
    if not z or math.abs(z-endpoint.z)>4 then return end
    local nearest=nearWalk(lib,c,ax,ay,1.5,z)[1]
    if nearest and math.abs(nearest.p[MZ]-z)<=2 then
        return ("%d,%d,%d"):format(nearest.p[MX],nearest.p[MY],nearest.p[MZ])
    end
end
-- A running job owns its search maps. Recycle one empty pair only after
-- path reconstruction so a second job can never observe stale distances.
local freeArmKeys,freeArmValues,freeBack
local freeDist,freePrev,freeHeap,freeSeen
-- Only one live search owns the numeric hints on mesh vertices. The
-- weak value cannot keep an abandoned coroutine or its graph alive.
local slotOwner=setmetatable({},{__mode="v"})
-- Mesh exit hints are read only. Keep their three values in the array
-- part, with the same coordinate access as recorded exits. Actual route
-- points retain their named fields and can still be serialized normally.
local armMeta={__index=function(a,k)
    if k=="x" then return rawget(a,1) end
    if k=="y" then return rawget(a,2) end
    if k=="z" then return rawget(a,3) end
end}
local function gridRoute(lib,t,ax,ay,bx,by,pulse,entry,incumbent)
    if type(lib.GetWalkTile)~="function" then return end
    local c=t.continent
    local detail=api(lib.GetWalkDetail,lib)
    local fine=detail=="16" or detail=="full"
    noteTrip(c,ax,ay,bx,by,detail,pulse)
    trimTiles(pulse,detail)
    local span=roadDistance(ax,ay,bx,by)
    if span<12 or span>16000 then return end
    local z=getHeight(c,ax,ay,pulse)
    local starts=nearWalk(lib,c,ax,ay,fine and 42 or 58,z,nil,nil,pulse)
    local surface
    if entry then
        local match
        for _,candidate in ipairs(starts) do
            local node=candidate.p
            if candidate.gap<=1.5 and z and math.abs(z-node[MZ])<=2
               and ("%d,%d,%d"):format(node[MX],node[MY],node[MZ])==entry then
                match=candidate
                break
            end
        end
        if not match then return end
        starts={match}
    elseif fine and z and z~=0 and span<=55 then
        -- Avoid snapping a short walk onto another level at the first step.
        for i=#starts,1,-1 do
            if math.abs(starts[i].p[MZ]-z)>7 then table.remove(starts,i) end
        end
    elseif fine and not z and stacked(starts) then
        surface=recordedSurface(c,ax,ay,starts)
        if not surface then return end
        starts=nearWalk(lib,c,ax,ay,3,surface,nil,nil,pulse)
        for i=#starts,1,-1 do
            if math.abs(starts[i].p[MZ]-surface)>1 then table.remove(starts,i) end
        end
    end
    if #starts==0 then return end
    local goals=nearWalk(lib,c,bx,by,fine and 52 or 68,nil,nil,nil,pulse)
    local ambiguousGoal
    if fine then
        if anchorNearby(starts)==false then return end
        ambiguousGoal=stacked(goals) or anchorNearby(goals)==false
        if ambiguousGoal then goals={} end
    end
    -- A nearby cell can be stranded across a wall or on another level.
    -- Consider connected paved approaches independently of those goal cells.
    local shortApproach=ambiguousGoal and span<=230
    if shortApproach then
        -- A reload near a stacked goal can recover the paved approach only.
        -- Never infer the destination level from the player's current level.
        local start=starts[1]
        local live=measuredOutside(c,ax,ay)
        if span<=55 or not live or start.p[MKIND]~=ROAD or start.gap>1.5 or math.abs(start.p[MZ]-live)>2 then return end
        starts={start}
    end
    -- When a safe goal exists, paved staging is only a fallback. Avoid
    -- loading neighbouring tiles just to rank unused fallback candidates.
    local function approaches()
        if span<=230 and not shortApproach then return noLinks end
        return nearWalk(lib,c,bx,by,shortApproach and 55 or 160,nil,true,24,pulse)
    end
    -- A partial terrain approach never replaces a recorded route. Use
    -- the same comparison as solveRoad to bound searches for improvements.
    local ceiling=math.huge
    if incumbent then
        if #goals==0 then return end
        ceiling=incumbent.weightedCost*.88-26
        if (incumbent.goalGap>=30 or incumbent.sourceGap>=24)
           and goals[1].gap+14<incumbent.goalGap+incumbent.sourceGap then
            ceiling=incumbent.weightedCost*1.08
        end
        ceiling=ceiling+.000001
    end
    local fallback=not incumbent and #goals>0 and span>230 and {}
    local initial=#goals==0 and approaches() or noLinks
    if #goals==0 and #initial==0 then return end
    local heap,targets,staging=freeHeap or {size=0,allocated=0},{},{}
    freeHeap=nil
    -- A second job uses private node keys, never changing the first
    -- job's slots. A slot left over from a cancelled search is only a
    -- hint: the current reverse mapping must identify the same vertex.
    local seen,dist,prev,count=nil,nil,nil,0
    if not slotOwner[1] then
        seen,dist,prev=freeSeen or {},freeDist or {},freePrev or {}
        freeSeen,freeDist,freePrev=nil,nil,nil
        slotOwner[1]=seen
    else
        dist,prev={},{}
    end
    -- Bound the graph traversal separately from the endpoint ranking.
    -- The residual distance is not a walked edge. Keep its full penalty
    -- for comparisons, including when a longer walk ends closer to the goal.
    local budget=math.min(span*4+620,27000)
    local best,bestCost=nil,math.huge
    local stage,stageCost
    local sqrt,min=math.sqrt,math.min
    local maxLink,offRoad=fine and 62 or 110,fine and 2.45 or 2.1
    local function heuristic(p)
        local dx,dy=p[MX]-bx,p[MY]-by
        return sqrt(dx*dx+dy*dy)
    end
    for _,e in ipairs(goals) do targets[e.p]=e.gap end
    for _,e in ipairs(initial) do
        if not shortApproach or e.gap+10<span then staging[e.p]=e.gap end
    end
    local incomingTiles={}
    for _,e in ipairs(starts) do
        incomingTiles[e.p]=e.tile
        local id=seen and e.p[MSLOT] or e.p
        if seen and seen[id]~=e.p then
            count=count+1
            id=count
            seen[id],e.p[MSLOT]=e.p,id
        end
        dist[id]=e.score*4
        push(heap,e.p,dist[id],dist[id]+heuristic(e.p))
    end
    -- The heap bound includes a single copy of the remaining distance.
    -- Every goal pays four copies. Even the nearest possible goal must
    -- therefore pay at least another three times its residual distance.
    local residual=goals[1] and 3*goals[1].gap or 0
    -- A cross-tile neighbour can be rejected by cost, height or water.
    -- Only expand its tile's adjacency when that node is actually popped.
    local before
    local maxLink2=maxLink*maxLink
    local function relax(p,g,q,known,id,tile)
        if q[MKIND]==WATER or (shortApproach and q[MKIND]~=ROAD) then return end
        local dx,dy=q[MX]-p[MX],q[MY]-p[MY]
        local d2=dx*dx+dy*dy
        if d2>maxLink2 then return end
        local d=sqrt(d2)
        local dz=p[MZ]-q[MZ]
        local length=dz==0 and d or sqrt(d*d+dz*dz)
        if length<1 then length=1 end
        local alt=g+(p[MKIND]==ROAD and q[MKIND]==ROAD and length or length*offRoad)
        if known and alt>=known then return end
        -- Discourage reversing along the incoming direction at a fork.
        -- A documented hairpin remains usable when it is the only exit.
        if before and d>0 then
            local ux,uy=p[MX]-before[MX],p[MY]-before[MY]
            local dot=ux*dx+uy*dy
            if dot<0 then
                alt=alt+min(1,-dot/d)
            end
        end
        if not known or alt<known then
            local hx,hy=q[MX]-bx,q[MY]-by
            local f=alt+sqrt(hx*hx+hy*hy)
            if f<budget and f<bestCost then
                if tile and (tile.edges or tile.links) then incomingTiles[q]=tile end
                if seen and not known then
                    count=count+1
                    id=count
                    seen[id],q[MSLOT]=q,id
                end
                prev[id],dist[id]=p,alt
                push(heap,q,alt,f)
            end
        end
    end
    for step=1,(fine and 26000 or 13000) do
        if pulse and step%36==0 then pulse(36) end
        if heap.size==0 then break end
        local p,g,f=pop(heap)
        if f>=budget or f+residual>=bestCost or f+residual>ceiling then break end
        local pid=seen and p[MSLOT] or p
        if g==dist[pid] then
            before=prev[pid]
            if incomingTiles[p] then ensureEdges(incomingTiles[p],pulse) end
            if targets[p] then
                local cost=g+targets[p]*4
                if cost<bestCost then best,bestCost=p,cost end
            end
            if fallback and p[MKIND]==ROAD and math.abs(p[MX]-bx)<=160 and math.abs(p[MY]-by)<=160 then
                fallback[#fallback+1]=p
            end
            if staging[p] then
                local cost=g+6*staging[p]
                if not stageCost or cost<stageCost then
                    stage,stageCost=p,cost
                    -- With no safe goal floor, no later candidate can improve
                    -- this approach once the lower bound reaches its cost.
                    if #goals==0 then bestCost=cost end
                end
            end
            -- Every link costs at least one. Skip dominated neighbours
            -- before entering the geometry and height checks, including
            -- cross-tile links. Preserve the original enqueue order.
            local lower=g+1
            for i=6,#p do
                local q=p[i]
                -- Returning to our immediate predecessor cannot reduce its cost.
                if q~=before then
                    local id=seen and q[MSLOT] or q
                    local known=(not seen or seen[id]==q) and dist[id] or nil
                    if not known or known>lower then relax(p,g,q,known,id) end
                end
            end
            local links=crossings[p]
            if links then
                for i=1,#links,3 do
                    local other=tilePositions(lib,c,links[i],links[i+1],pulse)
                    local q=other and other[links[i+2]]
                    if q then
                        local id=seen and q[MSLOT] or q
                        local known=(not seen or seen[id]==q) and dist[id] or nil
                        if not known or known>lower then relax(p,g,q,known,id,other) end
                    end
                end
            end
        end
    end
    if not best and fallback and #fallback>0 then
        for _,e in ipairs(approaches()) do staging[e.p]=e.gap end
        -- Preserve expansion order on tied costs. Never use an unvisited
        -- frontier node when the search budget was exhausted.
        for _,node in ipairs(fallback) do
            if staging[node] then
                local cost=dist[seen and node[MSLOT] or node]+6*staging[node]
                if not stageCost or cost<stageCost then stage,stageCost=node,cost end
            end
        end
    end
    local partial=false
    if not best and stage then
        best,bestCost=stage,stageCost
        partial=true
    end
    local back,p=freeBack or {},best
    freeBack=nil
    while p and #back<800 do
        back[#back+1]=p
        p=prev[seen and p[MSLOT] or p]
    end
    -- The frontier can be nonempty on a budget or early goal exit.
    -- Link its entries into the same free list used by pop, dropping all
    -- node references before another job can acquire the heap.
    if not freeHeap and heap.allocated<=2048 then
        for i=heap.size,1,-1 do
            local slot=heap[i]
            slot[1],heap.free,heap[i]=heap.free,slot,nil
            if pulse and i%512==0 then pulse(8) end
        end
        heap.size=0
        freeHeap=heap
    end
    if seen then
        -- Clear all references before another job can acquire the arrays.
        if count<=32768 then
            for i=count,1,-1 do
                seen[i],dist[i],prev[i]=nil,nil,nil
                if pulse and i%512==0 then pulse(8) end
            end
            freeSeen,freeDist,freePrev=seen,dist,prev
        end
        slotOwner[1]=nil
    end
    if p or #back<2 then
        for j=#back,1,-1 do back[j]=nil end
        if not freeBack then freeBack=back end
        return
    end
    local result={
        projected=true,grid=true,calibrated=true,startSurface=surface,detail=detail,
        partial=partial,ambiguousGoal=ambiguousGoal,goalGap=partial and staging[best] or targets[best],
        sourceGap=roadDistance(ax,ay,back[#back][MX],back[#back][MY]),weightedCost=bestCost,
    }
    -- Several junctions can refer to one vertex. Share read-only coordinates
    -- only within this result. No graph references escape through its arms.
    local armKeys,armValues=freeArmKeys or {},freeArmValues or {}
    freeArmKeys,freeArmValues=nil,nil
    local function meshArm(arms,origin,v)
        if not v or v[MKIND]==WATER or math.abs(origin[MZ]-v[MZ])>7 then return end
        -- A collision only causes another allocation. Never merge by XY.
        local slot=(v[MX]+v[MY]*3)%32+1
        local arm=armKeys[slot]==v and armValues[slot]
        if not arm then
            local x,y=t.map(v[MX],v[MY])
            arm=setmetatable({x,y,v[MZ]},armMeta)
            armKeys[slot],armValues[slot]=v,arm
        end
        arms[#arms+1]=arm
    end
    local function put(q)
        local mx,my=t.map(q[MX],q[MY])
        local links=crossings[q] or noLinks
        local point
        local degree=#q-5+#links/3
        if degree>2 then
            -- Reserve the usual fan-out, but append only verified arms.
            local arms
            if degree==3 then arms={nil,nil,nil}
            elseif degree==4 then arms={nil,nil,nil,nil}
            elseif degree==5 then arms={nil,nil,nil,nil,nil}
            else arms={} end
            point={x=mx,y=my,z=q[MZ],road=q[MKIND]==ROAD,fork=arms}
            for j=6,#q do meshArm(point.fork,q,q[j]) end
            for i=1,#links,3 do
                local other=tilePositions(lib,c,links[i],links[i+1],pulse)
                meshArm(point.fork,q,other and other[links[i+2]])
            end
        else
            point={x=mx,y=my,z=q[MZ],road=q[MKIND]==ROAD}
        end
        result[#result+1]=point
    end
    -- If the character is already midway along the first connected edge, start
    -- there instead of pulling them back to the mesh node behind them.
    local first,second=back[#back],back[#back-1]
    local dx,dy=second[MX]-first[MX],second[MY]-first[MY]
    local sq=dx*dx+dy*dy
    local f=sq>0 and ((ax-first[MX])*dx+(ay-first[MY])*dy)/sq or -1
    if f>0 and f<1 then
        local jx,jy=first[MX]+f*dx,first[MY]+f*dy
        local jz=first[MZ]+f*(second[MZ]-first[MZ])
        if roadDistance(ax,ay,jx,jy)<=12 and (not z or math.abs(z-jz)<=8) then
            put({jx,jy,jz,first[MKIND]==ROAD and second[MKIND]==ROAD and ROAD or LAND,0})
            result.sourceGap=roadDistance(ax,ay,jx,jy)
            back[#back]=nil
        end
    end
    local detailRoads=detail=="16" and FR.RoadFine
    local function sig(q) return ("%d,%d,%d"):format(q[MX],q[MY],q[MZ]) end
    local i=#back
    while i>=1 do
        if pulse and i%24==0 then pulse(24) end
        put(back[i])
        local matched
        if detailRoads and back[i][MKIND]==ROAD then
            local high,low={sig(back[i])},{sig(back[i])}
            for j=i-1,math.max(1,i-4),-1 do
                if back[j][MKIND]~=ROAD then break end
                local a=sig(back[j])
                high[#high+1]=a
                table.insert(low,1,a)
                local isForward=back[j][MX]>back[i][MX] or (back[j][MX]==back[i][MX] and
                    (back[j][MY]>back[i][MY] or (back[j][MY]==back[i][MY] and back[j][MZ]>back[i][MZ])))
                local packed=detailRoads[c..":"..table.concat(isForward and high or low,":")]
                if packed then matched={last=j,packed=packed,forward=isForward} end
            end
        end
        if matched then
            local finer={}
            for fx,fy,fz in matched.packed:gmatch("(-?%d+),(-?%d+),(-?%d+)") do
                finer[#finer+1]={tonumber(fx),tonumber(fy),tonumber(fz),ROAD,false}
            end
            if matched.forward then for j=1,#finer do put(finer[j]) end
            else for j=#finer,1,-1 do put(finer[j]) end end
            result.roadRefined=(result.roadRefined or 0)+#finer-(i-matched.last-1)
            i=matched.last
        else i=i-1 end
    end
    -- Jobs can overlap or be cancelled at a pulse. Only publish cleared
    -- scratch arrays after a completed emission, never references to results.
    if not freeArmKeys then
        for j=1,32 do armKeys[j],armValues[j]=nil,nil end
        freeArmKeys,freeArmValues=armKeys,armValues
    end
    if not freeBack then
        for j=#back,1,-1 do back[j]=nil end
        freeBack=back
    end
    return result
end
-- Use the same coordinate transform for planning and rendering: a zone map's
-- nominal world size can differ from the scale of its usable coordinate area.
FR.RouteDelta=function(map,dx,dy)
    local t=calibration(map)
    if not t then return end
    local on,ow=t.world(50,50)
    local n,w=t.world(50+dx,50+dy)
    return ow-w,on-n,true
end
FR.ProjectRouteTarget=function(map,targetMap,x,y)
    local from,to=calibration(map),calibration(targetMap)
    if not from or not to or from.continent~=to.continent then return end
    local wx,wy=to.world(x,y)
    return from.map(wx,wy)
end

-- Use the same six-yard neighbourhood as stacked terrain for short walks.
-- The extra radius can only disqualify a landing, never add a connection.
local landingRadius=6.000001
local function conflictingLanding(net,goals,bx,by,z)
    local function conflicts(id,tip)
        local v=net.nodes[id]
        return v and n(v.z) and tip.z and math.abs(v.z-tip.z)<=1
            and math.abs(v.z-z)>12
            and roadDistance(tip.x,tip.y,v.x,v.y)<=1
            and roadDistance(v.x,v.y,bx,by)<=landingRadius
    end
    for _,g in ipairs(goals) do
        if g.gap>landingRadius then break end
        local e=g.edge
        if conflicts(e.from,e.pts[1]) or conflicts(e.to,e.pts[#e.pts]) then
            return true
        end
    end
    return false
end

local function compactRoad(map,x,y,gx,gy,pulse,allowPartial,originScan)
    local lib=getlib()
    local info=lib and graph(lib,map,pulse)
    if not info then return end
    local net,t=info.net,info.t
    local ax,ay=t.world(x,y)
    local bx,by=t.world(gx,gy)
    local direct=roadDistance(ax,ay,bx,by)
    if direct<(allowPartial and 210 or 12) then return end
    -- The fallback widens only the destination. Recheck live height after
    -- the terrain search and reuse the start projections only within this job.
    local height=getHeight(t.continent,ax,ay,pulse)
    local starts
    if originScan and originScan.net==net and originScan.x==ax and originScan.y==ay
       and originScan.height==height then
        starts=originScan.starts
    else
        starts=joins(net,ax,ay,35,height,pulse,true)
    end
    -- A short route may start directly over a recorded landing. Use
    -- the same vertical tolerance as terrain starts before ranking it.
    if direct<=55 and height and height~=0 then
        for i=#starts,1,-1 do
            local a=starts[i]
            if a.z and math.abs(a.z-height)>7 then table.remove(starts,i) end
        end
    end
    if #starts==0 then return nil,{net=net,x=ax,y=ay,height=height,starts=starts} end
    local goals=joins(net,bx,by,allowPartial and 145 or 45,nil,pulse)
    if #goals==0 then return nil,{net=net,x=ax,y=ay,height=height,starts=starts} end
    local open,dist,root,prev,incoming={}, {}, {}, {}, {}
    local best
    local penalty=allowPartial and 5 or 4
    local maxCost=allowPartial and (direct*2.1+530) or math.max(230,direct*2.6+110)
    local function consider(cost,start,goal,edgeEnd)
        if cost<=maxCost and (not best or cost<best.cost) then
            best={cost=cost,start=start,goal=goal,edgeEnd=edgeEnd}
        end
    end
    for _,a in ipairs(starts) do
        for _,b in ipairs(goals) do
            if a.edge==b.edge and b.at>a.at+.1 then consider(b.at-a.at+4*a.gap+penalty*b.gap,a,b) end
        end
        local node=a.edge.to
        local cost=a.edge.len-a.at+4*a.gap
        if cost<=maxCost and (not dist[node] or cost<dist[node]) then
            dist[node],open[node],root[node]=cost,true,a
        end
    end
    for _,b in ipairs(goals) do
        local ns=incoming[b.edge.from] or {}
        ns[#ns+1]=b; incoming[b.edge.from]=ns
    end
    for step=1,900 do
        if pulse and step%36==0 then pulse(36) end
        local pick,low
        for id in pairs(open) do if not low or dist[id]<low then pick,low=id,dist[id] end end
        if not pick or low>maxCost or (best and low>=best.cost) then break end
        open[pick]=nil
        for _,b in ipairs(incoming[pick] or noLinks) do consider(low+b.at+penalty*b.gap,root[pick],b,pick) end
        for _,e in ipairs(net.edges[pick] or noLinks) do
            local alt=low+e.len
            if alt<=maxCost and (not dist[e.to] or alt<dist[e.to]) then
                dist[e.to],open[e.to],root[e.to],prev[e.to]=alt,true,root[pick],e
            end
        end
    end
    if not best then return end
    -- A nearby branch can win on length yet finish short of the recorded
    -- junction. Only prefer a complete directed walk with both endpoints
    -- anchored in XYZ, and respect the existing approach detour limit.
    if not allowPartial and direct>55 and best.goal.gap>landingRadius and goals[1].gap<=.01 then
        local exact
        for _,g in ipairs(goals) do
            if g.gap>.01 then break end
            local e=g.edge
            local head,tail=net.nodes[e.from],net.nodes[e.to]
            if e.len-g.at<=.01 and not g.overlap and g.z and n(tail.z)
               and math.abs(tail.z-g.z)<=1 and roadDistance(bx,by,tail.x,tail.y)<=.01
               and e.len<=math.min(maxCost,direct*1.8+120) then
                for _,a in ipairs(starts) do
                    if a.edge==e and a.gap<=.01 and a.at<=.01 and a.z and n(head.z)
                       and math.abs(head.z-a.z)<=1 and roadDistance(ax,ay,head.x,head.y)<=.01 then
                        local cost=g.at-a.at+4*a.gap+penalty*g.gap
                        if cost<=maxCost and (not exact or cost<exact.cost) then
                            exact={cost=cost,start=a,goal=g}
                        end
                    end
                end
            end
        end
        if exact then
            for _,other in ipairs(goals) do
                if other.gap>2.000001 then break end
                if not other.z or math.abs(other.z-exact.goal.z)>4 then exact=nil;break end
            end
            if exact then best=exact end
        end
    end
    -- An inexpensive XY projection may stop below a climb. Require a
    -- recorded endpoint, consistent nearby heights and a forward WALK
    -- from the actual start before preferring the longer ascent.
    local floorRoute,floorConflict
    if best.goal.gap>2 and goals[1].gap<=2.000001 and best.goal.z and goals[1].z
       and math.abs(best.goal.z-goals[1].z)>12 then
        local target=goals[1].z
        local certain=true
        for _,g in ipairs(goals) do
            if g.gap>2.000001 then break end
            if not g.z or math.abs(g.z-target)>4 then certain=false end
        end
        floorConflict=true
        if certain then
            for _,g in ipairs(goals) do
                if g.gap>1.000001 then break end
                local e=g.edge
                local node=net.nodes[e.to]
                local endpoint=e.len-g.at<=1 and node and n(node.z) and math.abs(node.z-target)<=1
                   and roadDistance(node.x,node.y,bx,by)<=1
                -- A ramp can contain the exact destination before its final
                -- landing. Only accept a measured start and a unique recorded
                -- vertex on that same directed walk. No XY interpolation.
                local interior=false
                if not endpoint and height and height~=0 and direct<=55
                   and g.gap<=.01 and not g.overlap then
                    for j=g.seg,g.seg+1 do
                        local tip=e.pts[j]
                        if j>1 and j<#e.pts and tip.z and math.abs(tip.z-target)<=1
                            and roadDistance(tip.x,tip.y,bx,by)<=.01 then interior=true end
                    end
                end
                if endpoint or interior then
                    for _,a in ipairs(starts) do
                        if a.edge==e and a.gap<=1 and g.at>a.at+.1 and (endpoint or (a.at<=.01 and a.gap<=.01)) then
                            local cost=g.at-a.at+4*a.gap+penalty*g.gap
                            if cost<=maxCost and (not floorRoute or cost<floorRoute.cost) then
                                floorRoute={cost=cost,start=a,goal=g}
                            end
                        end
                    end
                end
            end
        end
        if floorRoute then best=floorRoute end
    end
    -- A folded walk can project almost exactly under an upper landing.
    -- Near a recorded endpoint this is evidence of ambiguity only, not
    -- permission to extend the route or choose a floor from XY alone.
    if direct<=55 and not floorRoute and not floorConflict and best.goal.z then
        floorConflict=conflictingLanding(net,goals,bx,by,best.goal.z)
    end
    local result={partial=allowPartial and best.goal.gap>45 or nil,goalGap=best.goal.gap,sourceGap=roadDistance(ax,ay,best.start.x,best.start.y), weightedCost=best.cost}
    if floorRoute then
        result.recordedFloor=true
    elseif floorConflict then
        -- A lower landing is an approach only. Do not silently restore a
        -- complete XY-only route when the ascent cannot be verified.
        result.partial,result.ambiguousGoal=true,true
    end
    local lx,ly
    local function put(px,py,z)
        if not lx or roadDistance(lx,ly,px,py)>.1 then
            local mx,my=t.map(px,py)
            result[#result+1]={x=mx,y=my,z=z}
            lx,ly=px,py
        end
    end
    local function markFork(node,origin)
        local edges=net.edges[node]
        if not edges or #edges<2 then return end
        local arms={}
        for _,branch in ipairs(edges) do
            local start=branch.pts[1]
            if roadDistance(start.x,start.y,origin.x,origin.y)<=.1 then
                addArm(arms,t,origin,branch.pts[2],branch.pts[3])
            end
        end
        if #arms>=2 then result[#result].fork=arms end
    end
    -- Several directed walks can share a street before separating inside
    -- a polyline. Only annotate the last identical XYZ of a shared prefix.
    -- Do not split the graph or splice an alternative into the route.
    local function sharedTurns(edge)
        if edge.turns then return edge.turns end
        local turns={}
        local pts=edge.pts
        for _,alt in ipairs(net.edges[edge.from]) do
            if alt~=edge then
                local other=alt.pts
                local j=1
                while pts[j] and other[j] and pts[j].z and pts[j].z==other[j].z
                    and pts[j].x==other[j].x and pts[j].y==other[j].y do j=j+1 end
                if j>=3 and pts[j] and other[j] and (pts[j].x~=other[j].x or pts[j].y~=other[j].y) then
                    local list=turns[j-1] or {}
                    list[#list+1]=other
                    turns[j-1]=list
                end
            end
        end
        edge.turns=turns
        return turns
    end
    local function markShared(edge,i)
        local alternatives=sharedTurns(edge)[i]
        if not alternatives then return end
        local pts=edge.pts
        local arms={}
        addArm(arms,t,pts[i],pts[i+1],pts[i+2])
        if #arms==0 then return end
        for _,other in ipairs(alternatives) do
            addArm(arms,t,pts[i],other[i+1],other[i+2])
        end
        if #arms>1 then result[#result].fork=arms end
    end
    local function portion(edge,first,last)
        for i=first,last do
            local p=edge.pts[i]
            put(p.x,p.y,p.z)
            if i==1 then markFork(edge.from,p)
            elseif i==#edge.pts then markFork(edge.to,p)
            else markShared(edge,i) end
        end
    end
    local a,b=best.start,best.goal
    put(a.x,a.y,a.z)
    -- The initial projection is emitted separately from the edge's interior.
    if a.at<=.1 then markFork(a.edge.from,a)
    elseif a.at-a.segStart<=.1 then markShared(a.edge,a.seg) end
    if best.edgeEnd then
        local chain,node={},best.edgeEnd
        while prev[node] do
            if #chain>=100 then return end
            local edge=prev[node]
            chain[#chain+1]=edge; node=edge.from
        end
        portion(a.edge,a.seg+1,#a.edge.pts)
        for i=#chain,1,-1 do portion(chain[i],1,#chain[i].pts) end
        portion(b.edge,1,b.seg)
    else
        portion(a.edge,a.seg+1,b.seg)
    end
    put(b.x,b.y,b.z)
    if #result<2 or #result>550 or (result.partial and not (best.cost-penalty*best.goal.gap <= direct*1.8+120)) then return end
    result.projected=true
    result.calibrated=true
    return result
end

-- Local Silverpine ingress evidence from the MIT QuestDB 0.2.3 walking data.
-- These recorded walks terminate at the exterior Shadowfang portal. They are
-- bounded to the matching destination and never connect over unknown terrain.
local silverpineTracksRaw={
    '46.225,42.376,131.6;47.000,42.095,131.0;47.619,42.774,131.0;47.952,42.274,121.0;48.714,42.381,114.0;48.738,42.024,107.0;49.643,42.453,97.0;50.429,44.417,81.0;50.548,45.988,79.0;51.786,46.560,80.0;52.571,47.988,81.0;52.071,50.310,77.0;52.357,52.988,72.0;52.929,52.845,70.0;55.286,54.345,72.0;55.929,55.203,78.0;56.167,57.988,73.0;57.405,60.345,67.0;59.286,61.453,68.0;60.929,63.238,64.0;59.643,63.560,68.0;56.691,63.345,65.0;55.691,62.524,67.0;53.905,62.845,64.0;53.191,62.560,60.0;51.548,64.738,51.0;50.024,65.167,45.0;50.214,66.060,41.0;48.548,67.167,31.0;48.095,68.560,43.0;47.476,69.738,37.0;47.024,68.810,49.0;47.238,67.845,58.0;47.024,67.274,68.0;45.786,68.131,77.0;44.809,67.845,77.0;44.619,67.703,75.0',
    '52.119,38.667,87.0;52.214,39.167,86.0;52.429,39.810,87.0;52.976,39.881,87.0;53.048,40.274,87.0;52.952,40.988,89.0;53.024,41.488,89.0;53.048,42.024,89.0;52.905,42.667,89.0;52.833,43.024,88.0;52.976,43.774,87.0;52.619,44.167,86.0;52.619,44.953,84.0;52.619,45.488,83.0;52.595,46.060,82.0;52.595,46.560,82.0;52.571,47.131,82.0;52.595,47.774,81.0;52.524,48.345,80.0;52.429,48.453,80.0;52.333,48.988,78.0;52.024,49.167,78.0;52.191,49.345,78.0;51.762,49.631,77.0;51.857,49.917,77.0;51.929,50.667,77.0;51.833,51.274,76.0;51.833,51.845,75.0;52.286,52.274,73.0;52.214,52.953,72.0;52.167,53.453,71.0;52.548,53.631,71.0;52.762,54.238,71.0;52.667,54.595,70.0;52.595,55.310,70.0;52.571,55.703,69.0;52.619,56.274,68.0;52.786,56.988,66.0;53.048,57.453,66.0;53.452,57.703,65.0;53.191,58.203,66.0;53.095,58.274,66.0;53.429,58.667,65.0;53.476,59.095,65.0;53.809,59.345,65.0;54.024,59.560,66.0;54.024,60.345,65.0;54.143,61.095,64.0;54.048,61.595,64.0;54.167,62.131,64.0;54.071,62.667,64.0;54.071,63.345,63.0;54.191,63.917,63.0;54.167,64.381,64.0;54.238,65.060,65.0;54.238,65.381,65.0;54.167,66.095,64.0;53.643,66.774,59.0;53.905,67.274,62.0;54.167,67.310,64.0;53.714,67.667,64.0;53.691,68.453,65.0;53.643,69.060,64.0;53.667,69.453,64.0;53.762,70.131,64.0;53.762,70.667,64.0;53.833,71.024,64.0;53.738,71.703,64.0;53.381,71.881,63.0;53.309,72.274,62.0;53.048,72.417,58.0;52.500,72.453,51.0;52.167,72.417,46.0;51.905,71.774,43.0;51.500,71.953,40.0;50.976,72.060,36.0;50.667,71.845,34.0;50.286,71.881,33.0;49.976,71.845,32.0;49.929,72.167,33.0;49.500,71.560,32.0;49.167,71.881,32.0;48.833,71.274,31.0;48.524,71.274,31.0;47.952,70.738,32.0;47.809,70.095,35.0;47.309,70.024,36.0;47.238,69.453,42.0;47.309,68.953,47.0;47.262,68.238,53.0;47.262,67.774,59.0;47.286,67.131,64.0;46.857,67.203,69.0;46.595,67.274,71.0;46.119,67.810,75.0;45.762,68.453,78.0;45.452,68.310,77.0;45.024,67.953,77.0;44.762,67.810,77.0;44.595,67.703,78.0',
    '54.070,66.221,63.1;53.643,66.774,59.0;53.905,67.274,62.0;54.167,67.310,64.0;53.714,67.667,64.0;53.691,68.453,65.0;53.643,69.060,64.0;53.667,69.453,64.0;53.762,70.131,64.0;53.762,70.667,64.0;53.833,71.024,64.0;53.738,71.703,64.0;53.381,71.881,63.0;53.309,72.274,62.0;53.048,72.417,58.0;52.500,72.453,51.0;52.167,72.417,46.0;51.905,71.774,43.0;51.500,71.953,40.0;50.976,72.060,36.0;50.667,71.845,34.0;50.286,71.881,33.0;49.976,71.845,32.0;49.929,72.167,33.0;49.500,71.560,32.0;49.167,71.881,32.0;48.833,71.274,31.0;48.524,71.274,31.0;47.952,70.738,32.0;47.809,70.095,35.0;47.309,70.024,36.0;47.238,69.453,42.0;47.309,68.953,47.0;47.262,68.238,53.0;47.262,67.774,59.0;47.286,67.131,64.0;46.857,67.203,69.0;46.595,67.274,71.0;46.119,67.810,75.0;45.762,68.453,78.0;45.452,68.310,77.0;45.024,67.953,77.0;44.762,67.810,77.0;44.595,67.703,78.0'
}
local silverpineTracks
local function exteriorTracks(map,gx,gy)
    if map~=1421 or (gx-44.6)^2*42^2+(gy-67.67)^2*28^2>15^2 then return end
    if not silverpineTracks then
        silverpineTracks={}
        for k,packed in ipairs(silverpineTracksRaw) do
            local track={}
            for px,py,h in packed:gmatch("([%d.]+),([%d.]+),(-?[%d.]+)") do
                track[#track+1]={x=tonumber(px),y=tonumber(py),z=tonumber(h)}
            end
            silverpineTracks[k]=track
        end
    end
    return silverpineTracks
end
-- Only the recorded ends of the exterior walks identify the portal level.
-- Matching XY alone cannot distinguish the ground below the ramp.
FR.EntranceLevel=function(map,x,y,gx,gy)
    local tracks=exteriorTracks(map,gx,gy)
    if not tracks then return end
    local height=FR.RouteHeight and FR.RouteHeight(map,x,y)
    if not height or height==0 then return "unknown" end
    for _,track in ipairs(tracks) do
        local last=track[#track]
        if math.abs(height-last.z)<=7 then return "match" end
    end
    return "mismatch"
end
FR.KnownRoadCorridor=function(map,x,y,gx,gy)
    local tracks=exteriorTracks(map,gx,gy)
    if not tracks then return end
    local height=FR.RouteHeight and FR.RouteHeight(map,x,y)
    local best
    for _,track in ipairs(tracks) do
        for i=1,#track-1 do
            local a,b=track[i],track[i+1]
            local ax,ay=(a.x-x)*42,(a.y-y)*28
            local dx,dy=(b.x-a.x)*42,(b.y-a.y)*28
            local sq=dx*dx+dy*dy
            if sq>0 then
                local t=math.max(0,math.min(1,-(ax*dx+ay*dy)/sq))
                local n=(ax+t*dx)^2+(ay+t*dy)^2
                local z=a.z+t*(b.z-a.z)
                local rise=height and math.abs(height-z) or 0
                local score=n+rise^2*4
                if n<=26^2 and rise<=10 and (not best or score<best.score) then
                    best={score=score,track=track,i=i,point={x=a.x+t*(b.x-a.x),y=a.y+t*(b.y-a.y),z=z}}
                end
            end
        end
    end
    if not best then return end
    local result={projected=true,corridor=true}
    result[1]=best.point
    for i=best.i+1,#best.track do
        local p=best.track[i]
        local prev=result[#result]
        if math.abs(prev.x-p.x)+math.abs(prev.y-p.y)>.001 then result[#result+1]=p end
    end
    if #result>=2 then return result end
end

-- Make stages explicit without guessing a line from an unmapped position.
-- A short final straight may replace only a chain with almost no lateral
-- deviation, no backwards travel, and no steep height changes.
FR.RouteStages=function(map,r)
    if not r or not r.calibrated or #r<2 or r.stages then return r end
    local t=calibration(map)
    if not t then return r end
    local bestStart,bestLast,bestLength=nil,nil,0
    local runStart,runLength
    local function road(a,b)
        return r.corridor or not r.grid or (a.road and b.road)
    end
    for i=2,#r do
        if road(r[i-1],r[i]) then
            if not runStart then runStart,runLength=i-1,0 end
            local ax,ay=t.world(r[i-1].x,r[i-1].y)
            local bx,by=t.world(r[i].x,r[i].y)
            runLength=runLength+roadDistance(ax,ay,bx,by)
            if runLength>bestLength then bestStart,bestLast,bestLength=runStart,i,runLength end
        else runStart,runLength=nil,nil end
    end
    local straight
    if not r.partial and n(r.goalGap) and r.goalGap<=9 and bestLast and bestLast<#r and bestLength>=55 then
        local last=#r
        local en,ew=t.world(r[last].x,r[last].y)
        for first=bestLast,last-1 do
            local an,aw=t.world(r[first].x,r[first].y)
            local dn,dw=en-an,ew-aw
            local sq=dn*dn+dw*dw
            local za,zb=r[first].z,r[last].z
            local allowed=sq>=8^2 and sq<=58^2 and n(za) and n(zb) and math.abs(za-zb)<=math.max(3,.20*math.sqrt(sq))
            local speed=0
            if allowed then
                for k=first+1,last-1 do
                    local pn,pw=t.world(r[k].x,r[k].y)
                    local dot=((pn-an)*dn+(pw-aw)*dw)/sq
                    local z=r[k].z
                    if r[k].fork or dot<=speed or dot>=1 or roadDistance(pn,pw,an+dot*dn,aw+dot*dw)>.8
                        or not n(z) or math.abs(z-(za+dot*(zb-za)))>1.5 then
                        allowed=false
                        break
                    end
                    speed=dot
                end
            end
            if allowed then
                straight=first+1
                r[straight]=r[last]
                for n=last,straight+1,-1 do r[n]=nil end
                break
            end
        end
    end
    r.stages={mainStart=bestLength>=55 and bestStart or nil,
              mainLast=bestLength>=55 and bestLast or nil,straight=straight}
    return r
end

local function solveRoad(map,x,y,gx,gy,pulse,entry)
    local lib=getlib()
    local t=lib and calibration(map)
    if not t then return end
    local ax,ay=t.world(x,y)
    local bx,by=t.world(gx,gy)
    local direct=roadDistance(ax,ay,bx,by)
    if api(IsIndoors)==true and not getHeight(t.continent,ax,ay,pulse) then return end
    if entry then return gridRoute(lib,t,ax,ay,bx,by,pulse,entry) end
    local roads,originScan=compactRoad(map,x,y,gx,gy,pulse)
    -- Keep precise recorded streets by default. Compare the fine terrain graph
    -- when the recorded road makes a large detour or leaves a poor endpoint join.
    if roads and (roads.recordedFloor or roads.ambiguousGoal) then return roads end
    -- A coarse ground shortcut can start underneath an upper landing.
    -- Preserve a precisely anchored directed walk across distinct floors.
    if roads and not roads.partial and roads.sourceGap<=.1 and roads.goalGap<=.1
       and roads[1].z and roads[#roads].z and math.abs(roads[1].z-roads[#roads].z)>12
       and direct<=55 then return roads end
    if roads and roads.sourceGap<=15 and roads.goalGap<=20
            and roads.weightedCost<=1.27*direct+55 then return roads end
    local grid=gridRoute(lib,t,ax,ay,bx,by,pulse,nil,roads)
    if grid and not grid.partial and direct<=55 and grid[#grid].z then
        local net=continents[t.continent]
        if net and conflictingLanding(net,joins(net,bx,by,landingRadius,nil,pulse),bx,by,grid[#grid].z) then
            grid.partial,grid.ambiguousGoal=true,true
        end
    end
    if not roads then
        if grid then return grid end
        -- Fall back to a documented approach only, not a direct goal vector.
        -- This also works when the fine terrain layer has a genuine hole.
        return (compactRoad(map,x,y,gx,gy,pulse,true,originScan))
    end
    if grid and not grid.partial and (grid.weightedCost+26<roads.weightedCost*.88
        or ((roads.goalGap>=30 or roads.sourceGap>=24)
            and grid.goalGap+grid.sourceGap+14<roads.goalGap+roads.sourceGap
            and grid.weightedCost<=roads.weightedCost*1.08)) then return grid end
    return roads
end
FR.RoadPath=solveRoad

-- Diagnostics stay local in the player's chat. Do not log user positions
-- automatically or assume on-disk dependencies have finished loading.
FR.RoadDiagnostic=function(map,x,y)
    local lib=getlib()
    if not lib then return "no-db" end
    local d=api(lib.GetWalkDetail,lib) or "off"
    local t=calibration(map)
    if not t then return "no-transform / mesh "..d end
    local nx,wy=t.world(x,y)
    local row,col=tileIndex(nx),tileIndex(wy)
    local tile=type(api(lib.GetWalkTile,lib,t.continent,row,col))=="string"
    local z,origin=getHeight(t.continent,nx,wy)
    return ("%s / mesh %s tile %s / %d,%d z=%s%s"):format(
        t.source or "?",d,tile and "yes" or "no",row,col,z and ("%.1f"):format(z) or "?",origin and " ("..origin..")" or "")
end
FR.RoadReadiness=function(map,x,y)
    local lib=getlib()
    local t=lib and calibration(map)
    if not t then return false end
    local nx,wy=t.world(x,y)
    local cells=api(lib.GetWalkTile,lib,t.continent,tileIndex(nx),tileIndex(wy))
    return type(cells)=="string" and #cells>0
end

-- Background work yields between batches; the UI never waits for a whole
-- continent or a long cross-tile path in one paint update.
FR.BeginRoadCalculation=function(map,x,y,gx,gy,entry)
    local job={}
    job.thread=coroutine.create(function()
        local function pulse(work)
            job.work=job.work+work
            if job.work>=job.quota or (job.deadline and debugprofilestop()>=job.deadline) then
                coroutine.yield()
            end
        end
        active[pulse]=true
        local result=solveRoad(map,x,y,gx,gy,pulse,entry)
        active[pulse]=nil
        return result
    end)
    return job
end
FR.StepRoadCalculation=function(job,quota)
    if not job or not job.thread then return true,nil end
    job.work=0
    job.deadline=type(debugprofilestop)=="function" and debugprofilestop()+4 or nil
    -- Cheap bounding-box scans used to spend a whole frame's quota in
    -- well under a millisecond. Keep a hard work cap even with the timer.
    job.quota=quota or (job.deadline and 1680 or 420)
    local ok,result=coroutine.resume(job.thread)
    if not ok then job.error=true; return true,nil end
    if coroutine.status(job.thread)=="dead" then return true,result end
    return false,nil
end

-- Additional offline guide positions when neither Blizzard nor Questie has one.
FR.GuidePoint=function(id,turn,map)
    local lib=getlib()
    if not lib or type(lib.GetUiMapId)~="function" then return end
    local _,px,py=FR.Position()
    local best,score
    local function consider(area,x,y,who)
        local m=n(api(lib.GetUiMapId,lib,area))
        x,y=n(x),n(y)
        if not m or m<=0 or not x or not y or not coordinate(x/100,y/100) then return end
        local penalty=m==map and ((px and py) and distance(px,py,x,y) or 0) or 200
        if not score or penalty<score then
            score=penalty
            best={map=m,x=x/100,y=y/100,who=who,approx=true,db=true}
        end
    end
    if turn then
        local q=api(lib.GetQuest,lib,id)
        local finish=q and q.finishedBy
        if type(finish)=="table" then
            for _,kind in ipairs({"npcs","objects"}) do
                local getSpawns=kind=="npcs" and lib.GetNPCSpawns or lib.GetObjectSpawns
                local getEntity=kind=="npcs" and lib.GetNPC or lib.GetObject
                for _,entity in ipairs(finish[kind] or {}) do
                    local info=api(getEntity,lib,entity)
                    local name=type(info)=="table" and type(info.name)=="string" and info.name or nil
                    local positions=api(getSpawns,lib,entity)
                    for area,points in pairs(positions or {}) do
                        for _,xy in ipairs(points) do consider(area,xy[1],xy[2],name) end
                    end
                end
            end
        end
    else
        local parts=api(C_QuestLog.GetQuestObjectives,id)
        local spots=api(lib.GetObjectivePlaces,lib,id)
        for _,p in ipairs(spots or {}) do
            local o=type(parts)=="table" and parts[p.objective]
            if type(clean(o))=="table" and clean(o.finished)~=true then consider(p.areaId,p.x,p.y,nil) end
        end
    end
    return best
end

-- The native world map has a different handler from the right-side quest tracker.
-- Post-hooks leave Blizzard's quest detail/pin handling, skin, and tracking alone.
local mapTitleHook,mapPinHook,mapShowHook
local function fromWorldMap(id,button)
    if button~="LeftButton" or not n(id) or id<=0 or api(InCombatLockdown)==true
        or api(IsShiftKeyDown)==true or api(IsControlKeyDown)==true or api(IsAltKeyDown)==true
        or api(IsModifiedClick,"CHATLINK")==true or api(IsModifiedClick,"QUESTWATCHTOGGLE")==true then return end
    if api(C_QuestLog and C_QuestLog.IsQuestDisabledForSession,id)==true then return end
    local inLog=api(C_QuestLog and C_QuestLog.IsOnQuest,id)
    if inLog==false then return end
    refresh()
    for _,q in ipairs(list) do
        if q.id==id then
            guide(q,true,true,true)
            return
        end
    end
end
local function installMapHooks()
    if type(hooksecurefunc)~="function" then return end
    if not mapTitleHook and type(QuestMapLogTitleButton_OnClick)=="function" then
        mapTitleHook=pcall(hooksecurefunc,"QuestMapLogTitleButton_OnClick",function(row,button)
            if row and clean(row) then fromWorldMap(n(row.questID),button) end
        end)
    end
    if not mapPinHook and type(POIButtonMixin)=="table" and type(POIButtonMixin.OnClick)=="function" then
        -- QuestPinMixin:OnMouseClickAction dispatches to this table method in the Forever UI.
        mapPinHook=pcall(hooksecurefunc,POIButtonMixin,"OnClick",function(pin,button)
            if pin and clean(pin) and WorldMapFrame and type(pin.GetMap)=="function"
                and api(pin.GetMap,pin)==WorldMapFrame and type(pin.GetQuestID)=="function" then
                fromWorldMap(n(api(pin.GetQuestID,pin)),button)
            end
        end)
    end
    if not mapShowHook and WorldMapFrame and type(WorldMapFrame.HookScript)=="function" then
        mapShowHook=pcall(WorldMapFrame.HookScript,WorldMapFrame,"OnShow",installMapHooks)
    end
end
local mapEvents=CreateFrame("Frame","ForeverRouteWorldMapEvents")
mapEvents:RegisterEvent("PLAYER_LOGIN")
mapEvents:RegisterEvent("ADDON_LOADED")
mapEvents:SetScript("OnEvent",function(self)
    if api(IsLoggedIn)~=true then return end
    installMapHooks()
    if mapTitleHook and mapPinHook then self:UnregisterEvent("ADDON_LOADED") end
end)
