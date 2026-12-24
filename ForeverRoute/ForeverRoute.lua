local _, FR = ...
FR = FR or {}
local db, running, index, oneOff, routeOwner
-- No saved preference means follow the text language of this client.
local detected=type(GetLocale)=="function" and GetLocale() or "zhCN"
local function clientLocale()
    local mode=db and db.language
    if mode=="zh" then return "zhCN" end
    if mode=="en" then return "enUS" end
    return detected
end
local activeCode,pack
local function L(zh,en)
    local code=clientLocale()
    if code=="zhCN" then return zh end
    if type(zh)~="string" then return code=="zhTW" and zh or en end
    if code~=activeCode then
        activeCode=code
        pack=FR.Locales and FR.Locales[code]
    end
    if code=="zhTW" then return pack and pack[zh] or zh end
    if not pack then return en end
    if pack[en] then return pack[en] end
    if en:sub(1,1)=="\n" and pack[en:sub(2)] then return "\n"..pack[en:sub(2)] end
    return en
end
FR.Text=L
FR.ClientLocale=clientLocale
local liftReached=false
local roadCache,questArea
local f = CreateFrame("Frame", "ForeverRoutePanel", UIParent)
f:SetSize(565, 130)
f:SetPoint("TOP", UIParent, "TOP", 0, -130)
f:EnableMouse(true)
f:SetMovable(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
label:SetAllPoints()
local toggle = CreateFrame("Button", "ForeverRoutePanelToggle", f, "UIPanelButtonTemplate")
toggle:SetSize(54, 20)
toggle:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 0)
local function applyPanelState()
    local collapsed = db and db.navPanelCollapsed == true
    if collapsed then label:Hide() else label:Show() end
    f:EnableMouse(not collapsed)
    toggle:SetText(collapsed and L("展开","Expand") or L("收起","Hide"))
end
toggle:SetScript("OnClick", function()
    if not db then return end
    db.navPanelCollapsed = not db.navPanelCollapsed
    applyPanelState()
end)
f:Hide()

local function tell(s) print(L("|cff79d9ff[无限路标]|r ","|cff79d9ff[ForeverRoute]|r ") .. s) end
local function usable(v) return not (issecretvalue and issecretvalue(v)) and v ~= nil end
local function position()
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetPlayerMapPosition then return end
    local ok, map, x, y = pcall(function()
        local m = C_Map.GetBestMapForUnit("player")
        if not usable(m) then return end
        local p = C_Map.GetPlayerMapPosition(m, "player")
        if not usable(p) then return end
        local a,b = p:GetXY()
        if usable(a) and usable(b) then return m, a*100, b*100 end
    end)
    if ok then return map,x,y end
end

local clearLines
local saveNav
local function stop()
    clearLines(0)
    running, index, oneOff, routeOwner = nil, nil, nil, nil
    roadCache,questArea=nil,nil
    if saveNav then saveNav() end
    f:Hide()
end

local function activeRoute()
    return oneOff or (running and db.routes[running])
end
local function outdoorOnly()
    if FR.IsInsideDungeon and FR.IsInsideDungeon() then f:Hide() else f:Show() end
end

local function stamp()
    if GetServerTime then return GetServerTime() end
    if time then return time() end
    return 0
end
saveNav=function()
    local route=activeRoute()
    if not route or not index or not route[index] then ForeverRouteSession=nil; return end
    if #route>120 then return end
    ForeverRouteSession={routeName=running,route=oneOff,index=index,owner=routeOwner,at=stamp(),lift=liftReached}
end


local function mapInfo(id)
    if not C_Map or not C_Map.GetMapInfo then return end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    if ok and usable(info) then return info end
end

local function mapName(id)
    local info = mapInfo(id)
    return info and info.name or tostring(id)
end

local function ordinaryNumber(v)
    return usable(v) and type(v) == "number"
end

local function taxiNodes(reader, map)
    if not reader then return {} end
    local ok, nodes = pcall(reader, map)
    if ok and usable(nodes) and type(nodes) == "table" then return nodes end
    return {}
end

local function nearestKnown(map, x, y, allowed)
    if not map or not C_TaxiMap then return end
    local group = UnitFactionGroup and UnitFactionGroup("player")
    local side = group == "Horde" and 1 or group == "Alliance" and 2 or nil
    local best, distance
    for _,n in ipairs(taxiNodes(C_TaxiMap.GetTaxiNodesForMap, map)) do
        if usable(n) and n.isUndiscovered == false
            and (n.faction == 0 or n.faction == side)
            and usable(n.position) and usable(n.name)
            and (not allowed or (ordinaryNumber(n.nodeID) and allowed[n.nodeID])) then
            local ok,a,b = pcall(function() return n.position:GetXY() end)
            if ok and ordinaryNumber(a) and ordinaryNumber(b) then
                local d = (a*100-x)^2 + (b*100-y)^2
                if not distance or d < distance then best,distance=n,d end
            end
        end
    end
    return best
end

local function flightAdvice(p, m, x, y)
    local start = m and nearestKnown(m,x,y)
    local goal = nearestKnown(p.map,p.x,p.y)
    if start and goal and start.nodeID ~= goal.nodeID then
        return L("已解锁：","Unlocked ") .. start.name .. " → " .. goal.name .. L("（是否直达以飞行地图为准）"," (check direct flights on the flight map)")
    elseif goal and not start then
        return L("目标附近已解锁：","Unlocked near your destination ") .. goal.name .. L("（未核实起点与航线）"," (connection unverified)")
    elseif start and m ~= p.map then
        return L("附近已解锁：","Nearby ") .. start.name .. L("（目标地图未查到已解锁航点）"," (no known flight point on the target map)")
    end
end

local function reachableAdvice(p)
    if not C_TaxiMap or not C_TaxiMap.GetAllTaxiNodes then return end
    local ids, seen = {}, {}
    local function add(id)
        if ordinaryNumber(id) and id > 0 and not seen[id] then
            seen[id] = true; ids[#ids+1] = id
        end
    end
    if FlightMapFrame and FlightMapFrame.GetMapID then
        local ok,id = pcall(FlightMapFrame.GetMapID, FlightMapFrame)
        if ok then add(id) end
    end
    local function addParents(id)
        for _=1,5 do
            if not ordinaryNumber(id) or id <= 0 then break end
            add(id)
            local info = mapInfo(id)
            id = info and info.parentMapID
        end
    end
    addParents(position())
    addParents(p.map)
    local allowed = {}
    local reachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Reachable or 1
    for _,id in ipairs(ids) do
        for _,n in ipairs(taxiNodes(C_TaxiMap.GetAllTaxiNodes,id)) do
            if usable(n) and usable(n.state) and n.state == reachable and ordinaryNumber(n.nodeID)
                and not n.isMapLayerTransition then
                allowed[n.nodeID] = true
            end
        end
    end
    return nearestKnown(p.map,p.x,p.y,allowed)
end

local function turnHint(p, nextPoint, dx, dy)
    if not nextPoint then return L("这是终点","Last waypoint") end
    if nextPoint.map ~= p.map then return L("到路标后，下一站在：","Next stop after this waypoint · ") .. mapName(nextPoint.map) end
    local nx, ny = nextPoint.x-p.x, nextPoint.y-p.y
    if nx*nx + ny*ny < 0.0001 then return L("下一路标就在附近","Next stop nearby") end
    local angle = math.atan2(dx*ny-dy*nx, dx*nx+dy*ny)*180/math.pi
    if math.abs(angle) < 24 then return L("到路标后继续直行","Continue straight at the waypoint") end
    if math.abs(angle) >= 150 then return L("到路标后掉头","Turn around at the waypoint") end
    return angle > 0 and L("到路标后右转 ↱","Turn right at the waypoint") or L("到路标后左转 ↰","Turn left at the waypoint")
end

local enDirs={"N ↑","NE ↗","E →","SE ↘","S ↓","SW ↙","W ←","NW ↖"}
local dirs = {"北 ↑", "东北 ↗", "东 →", "东南 ↘", "南 ↓", "西南 ↙", "西 ←", "西北 ↖"}
local sizes={}
local function vector(m,dx,dy)
    if FR.RouteDelta then
        local wx,wy=FR.RouteDelta(m,dx,dy)
        if wx then return wx,wy,true end
    end
    local size=sizes[m]
    if not size and C_Map and C_Map.GetMapWorldSize then
        local ok,w,h=pcall(C_Map.GetMapWorldSize,m)
        if ok and ordinaryNumber(w) and ordinaryNumber(h) and w>0 and h>0 then
            size={w,h}; sizes[m]=size
        end
    end
    if size then return dx*size[1]/100,dy*size[2]/100,true end
    return dx,dy,false
end
local function facing()
    if not GetPlayerFacing then return end
    local ok,value=pcall(GetPlayerFacing)
    if ok and ordinaryNumber(value) then return value end
end
local routeLines={}
local shownLines=0
local mapDraw="idle"
local backupLines={}
local drawFailed=false
clearLines=function(keep)
    for i=keep+1,shownLines do
        if routeLines[i] then routeLines[i]:Hide() end
        if backupLines[i] then for _,dot in ipairs(backupLines[i]) do dot:Hide() end end
    end
    shownLines=keep
end
local function drawSegment(i,x1,y1,x2,y2,road)
    if not Minimap then return false end
    local thickness=road and 3 or 2
    local alpha=road and .9 or .55
    local line=routeLines[i]
    if not drawFailed and Minimap.CreateLine then
        local ok=pcall(function()
            if not line then
                line=Minimap:CreateLine(nil,"OVERLAY",nil,7)
                routeLines[i]=line
            end
            line:SetThickness(thickness)
            line:SetColorTexture(.2,1,.52,alpha)
            line:SetStartPoint("CENTER",Minimap,x1,y1)
            line:SetEndPoint("CENTER",Minimap,x2,y2)
            line:Show()
        end)
        if ok then
            mapDraw="line"
            return true
        end
        if line and line.Hide then pcall(line.Hide,line) end
        drawFailed=true
    end
    -- Same clipped route, as spaced dots when the client rejects Line drawing.
    local dots=backupLines[i] or {}
    backupLines[i]=dots
    local ok=pcall(function()
        local dx,dy=x2-x1,y2-y1
        local n=math.min(48,math.max(1,math.ceil(math.sqrt(dx*dx+dy*dy)/4)))
        for j=1,n do
            local t=dots[j]
            if not t then
                t=Minimap:CreateTexture(nil,"OVERLAY",nil,7)
                dots[j]=t
            end
            local f=(j-.5)/n
            t:ClearAllPoints()
            t:SetPoint("CENTER",Minimap,"CENTER",x1+f*dx,y1+f*dy)
            t:SetSize(thickness,thickness)
            t:SetColorTexture(.2,1,.52,alpha)
            t:Show()
        end
        for j=n+1,#dots do dots[j]:Hide() end
    end)
    if not ok then for _,dot in ipairs(dots) do pcall(dot.Hide,dot) end end
    mapDraw=ok and "dotted-texture" or "draw-error"
    return ok
end
local function minimapRotation(face)
    local rotate=C_CVar and C_CVar.GetCVarBool or GetCVarBool
    if rotate then
        local ok,r=pcall(rotate,"rotateMinimap")
        if ok and usable(r) and r then return face end
    end
    return 0
end
local function setLine(bearing,face)
    if not bearing or not Minimap or not db.showBearingOnly then clearLines(0); return end
    local angle=minimapRotation(face)
    local radius=math.min(Minimap:GetWidth(),Minimap:GetHeight())*.39
    if not angle or radius<=0 then clearLines(0); return end
    bearing=bearing+angle
    local drawn=drawSegment(1,0,0,math.sin(bearing)*radius,math.cos(bearing)*radius,false)
    clearLines(drawn and 1 or 0)
end
-- Draw the visible part of a known route, at the client's current minimap scale.
local zoomOutside={[0]=233.3333,200,166.6667,133.3333,100,66.6667}
local zoomInside={[0]=150,120,90,60,40,25}
local function readViewRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local ok,yards=pcall(C_Minimap.GetViewRadius)
        if ok and ordinaryNumber(yards) and yards>0 then return yards end
    end
    if not Minimap or type(Minimap.GetZoom)~="function" then return end
    local ok,zoom=pcall(Minimap.GetZoom,Minimap)
    if not ok or not ordinaryNumber(zoom) then return end
    if type(IsIndoors)=="function" then
        local available,indoors=pcall(IsIndoors)
        if available and usable(indoors) and indoors==true then return zoomInside[zoom] end
    end
    return zoomOutside[zoom]
end
local function paintRoad(m,x,y,road,start,face)
    if not Minimap then return false end
    local yards=readViewRadius()
    if not yards then mapDraw="no-radius"; return false end
    local angle=minimapRotation(face)
    local radius=math.min(Minimap:GetWidth(),Minimap:GetHeight())*.5
    if not angle or radius<=0 then mapDraw="no-rotation-or-size"; return false end
    local cos,sin=math.cos(angle),math.sin(angle)
    local scale,edge=radius/yards,radius*.92
    mapDraw="outside-view"
    local x1,y1,count=0,0,0
    if road.projected then
        local a=road[math.max(1,start-1)]
        local wx,wy,metric=vector(m,a.x-x,a.y-y)
        if not metric then mapDraw="no-scale"; return false end
        local z=a.z
        if start>1 then
            local nextPoint=road[start]
            local dx,dy=vector(m,nextPoint.x-a.x,nextPoint.y-a.y)
            local len=dx*dx+dy*dy
            local t=len>0 and math.max(0,math.min(1,-(wx*dx+wy*dy)/len)) or 0
            wx,wy=wx+t*dx,wy+t*dy
            if z and nextPoint.z then z=z+t*(nextPoint.z-z) end
        else
            start=2
        end
        local height=z and FR.RouteHeight and FR.RouteHeight(m,x,y)
        if height and math.abs(height-z)>7 then mapDraw="height-mismatch"; return false end
        x1,y1=(wx*cos-wy*sin)*scale,(-wx*sin-wy*cos)*scale
    end
    for i=start,math.min(#road,start+47) do
        local wx,wy,metric=vector(m,road[i].x-x,road[i].y-y)
        if not metric then break end
        local x2,y2=(wx*cos-wy*sin)*scale,(-wx*sin-wy*cos)*scale
        local endOutside=x2*x2+y2*y2>edge*edge
        local startOutside=x1*x1+y1*y1>edge*edge
        local left,right=0,1
        local dx,dy=x2-x1,y2-y1
        local a=dx*dx+dy*dy
        if a>.25 then
            if startOutside or endOutside then
                local b=x1*dx+y1*dy
                local c=x1*x1+y1*y1-edge*edge
                local disc=b*b-a*c
                if disc<0 then left,right=1,0 else
                    local root=math.sqrt(disc)
                    left,right=math.max(0,(-b-root)/a),math.min(1,(-b+root)/a)
                end
            end
            if right>left and a*(right-left)^2>.25 then
                if not drawSegment(count+1,x1+left*dx,y1+left*dy,x1+right*dx,y1+right*dy,true) then break end
                count=count+1
            end
        end
        x1,y1=x2,y2
        if count>0 and endOutside then break end
    end
    if count==0 then return false end
    clearLines(count)
    return true
end
local function steer(m,dx,dy,road,vx,vy,step)
    local x,y,scaled=vector(m,dx,dy)
    local b,a=math.atan2(x,-y),facing()
    if not road then
        if routeOwner=="quest-bundle" or routeOwner=="dungeon-entrance" then clearLines(0)
        else setLine(b,a) end
    elseif not paintRoad(m,vx,vy,road,step,a) then clearLines(0) end
    if not road and not db.showBearingOnly then return L("尚未找到可用步行路线","No confirmed walking route") end
    local label
    if a then
        local d=((b+a+math.pi)%(2*math.pi)-math.pi)*180/math.pi
        local deg=math.floor(math.abs(d)/5+.5)*5
        if deg<=10 then label=L("↑ 直走","↑ Straight")
        elseif deg>=165 then label=L("↓ 掉头","↓ Turn around")
        elseif d>0 then label=L("→ 右转约 ","→ Right ")..deg.."°"
        else label=L("← 左转约 ","← Left ")..deg.."°" end
    else
        label=L("地图方向：","Compass · ")..L(dirs,enDirs)[(math.floor(b/(math.pi/4)+.5)%8)+1]
    end
    if scaled and road then
        -- Measure along known segments, not across terrain to the final marker.
        local length=0
        local previous=road[step-1] or road[step]
        if step>1 and previous then
            local wx,wy=vector(m,previous.x-vx,previous.y-vy)
            local dx,dy=vector(m,road[step].x-previous.x,road[step].y-previous.y)
            local d=dx*dx+dy*dy
            if d>0 then
                local f=math.max(0,math.min(1,-(wx*dx+wy*dy)/d))
                length=math.sqrt(d)*(1-f)
            end
        end
        if not road.remaining then
            local yards={[#road]=0}
            for i=#road-1,1,-1 do
                local dx,dy=vector(m,road[i+1].x-road[i].x,road[i+1].y-road[i].y)
                yards[i]=yards[i+1]+math.sqrt(dx*dx+dy*dy)
            end
            road.remaining=yards
        end
        length=length+(road.remaining[step] or 0)
        label=label..(L(" · 沿路约 %d 码"," · about %d yd by road")):format(math.floor(length+.5))
    elseif scaled and db.showBearingOnly then
        label=label..(L(" · 直线约 %d 码"," · about %d yd direct")):format(math.floor(math.sqrt(x*x+y*y)+.5))
    end
    return label
end
local function continent(m)
    for _=1,8 do
        if not ordinaryNumber(m) or m<=0 then return end
        if m==1414 or m==12 then return "K" end
        if m==1415 or m==13 then return "E" end
        local info=mapInfo(m)
        if not info or info.parentMapID==m then return end
        m=info.parentMapID
    end
end
-- Transport boarding points from https://foreverwowmap.com/transport/.
local zepp={vehicle="飞艇",
    K={map=1411,x=51,y=13.9,name="杜隆塔尔飞艇塔",platform=true,hub="奥格瑞玛",hubMap=1454,hubX=45.3,hubY=63.7},
    E={map=1420,x=60.6,y=58.9,name="提瑞斯法飞艇塔",hub="幽暗城",hubMap=1458,hubX=63.1,hubY=48.3}}
local boat={vehicle="客船",
    K={map=1413,x=63.8,y=38.8,name="棘齿城码头",hub="棘齿城",hubMap=1413,hubX=63.8,hubY=38.8},
    E={map=1434,x=25.7,y=73.1,name="藏宝海湾码头",hub="藏宝海湾",hubMap=1434,hubX=25.7,hubY=73.1}}
local grom={vehicle="飞艇",
    K={map=1411,x=50.5,y=12.7,name="杜隆塔尔飞艇塔（格罗姆高线）",platform=true,hub="奥格瑞玛",hubMap=1454,hubX=45.3,hubY=63.7},
    E={map=1434,x=31.2,y=30.4,name="格罗姆高飞艇塔",hub="格罗姆高",hubMap=1434,hubX=31.2,hubY=30.4}}
-- Both docks are on the actual boarding maps, not their neighbouring hubs.
-- Map IDs: QuestDB Forever client zone table. Positions: Forever travel guide
-- and ZoneInfo Forever's correction to its Leatrix-derived transport pins.
local riverBoat={vehicle="客船",
    K={map=1446,x=68.6,y=23.0,name="热砂港（Steamwheedle Port）",hub="热砂港",hubMap=1446,hubX=68.6,hubY=23.0},
    E={map=2548,x=80.6,y=54.6,name="Powderfuse Port",hub="Powderfuse Port",hubMap=2548,hubX=80.6,hubY=54.6}}
local northE={[1420]=true,[1421]=true,[1422]=true,[1423]=true,[1424]=true,[1425]=true,[1458]=true}
local southK={[1413]=true,[1441]=true,[1444]=true,[1445]=true,[1446]=true,[1448]=true,[1451]=true}
local southE={[1419]=true,[1430]=true,[1431]=true,[1432]=true,[1433]=true,[1434]=true,[1435]=true}
local function crossing(m,p)
    -- Prefer the local dock for this known pair. Don't guess it is faster
    -- from every Kalimdor/Eastern Kingdoms zone.
    local k,e=riverBoat.K,riverBoat.E
    if m==k.map and p.map==e.map then return k,e,riverBoat.vehicle end
    if m==e.map and p.map==k.map then return e,k,riverBoat.vehicle end
    local a,b=continent(m),continent(p.map)
    if not a or not b or a==b then return end
    local faction=UnitFactionGroup and UnitFactionGroup("player")
    local r=boat
    if usable(faction) and faction=="Horde" then
        if (a=="K" and p.map==1434 and not p.zoneOnly and p.y<54 and not southK[m])
            or (a=="E" and m==1434 and p.map==1454 and not southK[p.map]) then
            r=grom
        elseif a=="K" and (northE[p.map] or (not southE[p.map] and not southK[m])) then r=zepp
        elseif a=="E" and not southK[p.map] and not southE[m] then r=zepp end
    end
    return r[a],r[b],r.vehicle
end
local namesEN={["飞艇"]="zeppelin",["客船"]="boat",["杜隆塔尔飞艇塔"]="Durotar tower",["奥格瑞玛"]="Orgrimmar",
    ["幽暗城"]="Undercity",["提瑞斯法飞艇塔"]="Tirisfal tower",["棘齿城码头"]="Ratchet dock",["棘齿城"]="Ratchet",
    ["藏宝海湾码头"]="Booty Bay dock",["藏宝海湾"]="Booty Bay",["格罗姆高"]="Grom'gol",["格罗姆高飞艇塔"]="Grom'gol tower",
    ["杜隆塔尔飞艇塔（格罗姆高线）"]="Durotar tower (Grom'gol)",["热砂港"]="Steamwheedle Port",["热砂港（Steamwheedle Port）"]="Steamwheedle Port"}
local function place(name) if not name then return end; return L(name,namesEN[name] or name) end
local function plans(m,x,y,p)
    local a,b,vehicle=crossing(m,p)
    vehicle=place(vehicle)
    if a and m==a.map then
        return {name=place(a.name),x=a.x,y=a.y,tail=L("② 搭","② Take the ")..vehicle..L("到 "," to ")..place(b.name)..L("\n③ 下船后继续去 ","\n③ Continue to ")..mapName(p.map),
            board=true,platform=a.platform,vehicle=vehicle,arrival=place(b.name)}
    end
    if a and m==a.hubMap then
        local fx,fy
        if FR.ProjectRouteTarget then fx,fy=FR.ProjectRouteTarget(m,a.map,a.x,a.y) end
        if fx then
            return {name=place(a.name),x=fx,y=fy,board=true,vehicle=vehicle,arrival=place(b.name),
                tail=L("② 搭","② Take the ")..vehicle..L("到 "," to ")..place(b.name)..L("\n③ 下船后继续去 ","\n③ Continue to ")..mapName(p.map)}
        end
        return {tail=L("① 已在 ","① In ")..place(a.hub)..L("；出城去 ",". Leave for ")..place(a.name)..L("\n② 搭","\n② Take the ")..vehicle..L("到 "," to ")..place(b.name)..L("\n③ 下船后继续去 ","\n③ Continue to ")..mapName(p.map)}
    end
    -- Thousand Needles: the flight master is on a mesa. Approach the lift first.
    if m==1441 and (not a or a.hub=="棘齿城") then
        local atMaster=(x-45.1)^2+(y-49.1)^2<=.45^2
        if not liftReached and ((x-46.7)^2+(y-48.3)^2<=.52^2 or atMaster) then liftReached=true; saveNav() end
        local toNode=not a and not p.zoneOnly and nearestKnown(p.map,p.x,p.y) or nil
        local tail=a and L("② 在乱风岗问尼瑟能否飞棘齿城；不能就查十字路口，落地沿路往东。\n③ 棘齿城坐船到藏宝海湾，下船继续指路。","② Check flights to Ratchet or the Crossroads, then head east.\n③ Sail from Ratchet to Booty Bay.")
            or (L("② 上去找尼瑟打开飞行地图，查能否飞 ","② Go up and check flights to ")..(toNode and toNode.name or mapName(p.map))..L("。\n③ 落地后继续指路。",".\n③ Guidance resumes on landing."))
        if liftReached then
            return {name=L("乱风岗飞行管理员尼瑟（升降台上层）","Freewind Post flight master (upper level)"),x=45.1,y=49.1,tail=tail}
        end
        return {name=L("乱风岗升降台（到后先上去）","Freewind Post lift (go up)"),x=46.7,y=48.3,tail=tail}
    end
    local localNode=nearestKnown(m,x,y)
    local targetNode=not a and not p.zoneOnly and nearestKnown(p.map,p.x,p.y) or nil
    if not a and not p.zoneOnly and FR.ProjectRouteTarget then
        local fx,fy=FR.ProjectRouteTarget(m,p.map,p.x,p.y)
        if fx then
            local dx,dy,metric=vector(m,fx-x,fy-y)
            -- Crossing a zone boundary is not by itself a reason to detour to
            -- a flight master. Keep an alternate real taxi leg if available.
            local walkLimit=p.approach and 1550 or 1050
            if not targetNode or not localNode or (metric and dx*dx+dy*dy<=walkLimit^2) then
                local fallback
                if targetNode and localNode and localNode.position then
                    local ok,px,py=pcall(function() return localNode.position:GetXY() end)
                    if ok and ordinaryNumber(px) and ordinaryNumber(py) then
                        fallback={name=localNode.name,x=px*100,y=py*100,
                            tail=L("查能否飞 ","Check flights to ")..targetNode.name..L("；落地后接着走",". Continue on foot after landing.")}
                    end
                end
                return {name=p.name,x=fx,y=fy,walk=true,backup=fallback,tail=L("跨区步行；换区后会重新规划","Walk across the zone border to replan")}
            end
        end
    end
    if localNode and localNode.position then
        local ok,fx,fy=pcall(function() return localNode.position:GetXY() end)
        if ok and ordinaryNumber(fx) and ordinaryNumber(fy) then
            local tail=a and (L("② 查能否飞 ","② Check flights to ")..place(a.hub)..L("；去 ",". Go to ")..place(a.name)..L("搭"," and take the ")..vehicle..L("到 "," to ")..place(b.name)..L("\n③ 下船后继续去 ","\n③ Continue to ")..mapName(p.map))
                or (targetNode and (L("查能否飞 ","Check flights to ")..targetNode.name..L("；落地后接着走",". Continue on foot after landing.")) or L("未找到目标区域的已解锁航点；请核对航线。","No known flight path nearby. Check the flight map."))
            return {name=localNode.name,x=fx*100,y=fy*100,tail=tail}
        end
    end
    if a then
        local fx,fy
        if FR.ProjectRouteTarget then fx,fy=FR.ProjectRouteTarget(m,a.map,a.x,a.y) end
        local tail=L("② 搭","② Take the ")..vehicle..L("到 "," to ")..place(b.name)..L("\n③ 下船后继续去 ","\n③ Continue to ")..mapName(p.map)
        if fx then return {name=place(a.name),x=fx,y=fy,board=true,vehicle=vehicle,arrival=place(b.name),tail=tail} end
        return {tail=L("① 本区没查到已解锁飞行点；先去 ","① No local flight point. Go to ")..place(a.hub)..L(" 或步行至 "," or walk to ")..place(a.name).."\n"..tail}
    end
    if not p.zoneOnly and FR.ProjectRouteTarget then
        local fx,fy=FR.ProjectRouteTarget(m,p.map,p.x,p.y)
        if fx then return {name=p.name,x=fx,y=fy,walk=true,tail=L("跨区步行；换区后会重新规划","Walk across the zone border to replan")} end
    end
    return {tail=targetNode and (L("目标附近航点：","Flight point near destination · ")..targetNode.name..L("；本区没查到已解锁航点。",". No known local flight point.")) or L("未找到可靠接驳；请先到达目标地图。","No verified connection. Reach the target map first.")}
end
local elapsed=0
local planner=CreateFrame("Frame","ForeverRouteBackgroundPlanner")
planner:Hide()
local function pumpRoad(c)
    local done,steps=FR.StepRoadCalculation(c.job)
    if not done then return end
    c.error,c.job,c.steps=c.job.error,nil,steps
    c.nextCheck=(GetTime and GetTime() or 0)+.65
    planner:Hide()
end
planner:SetScript("OnUpdate",function()
    local c=roadCache
    if not c or not c.job or (FR.IsInsideDungeon and FR.IsInsideDungeon()) then
        planner:Hide()
        return
    end
    pumpRoad(c)
    -- Run the normal map, task, area and height guards on the next HUD
    -- update. The planner itself must never publish a line.
    if not c.job then elapsed=.1 end
end)
-- Compare against the segment being walked, not the distance to the next point.
-- One noisy position update near a junction must not change routes.
-- Keep a validated line visible through a short background recalculation of
-- the SAME leg. Never reuse it on a different target, map, or floor.
local function paintPreview(m,x,y,c)
    local now=GetTime and GetTime() or 0
    local old=c and c.preview
    if not old or now>old.untilTime or old.map~=m then return false end
    local steps,i=old.steps,old.index
    local a,b=steps[math.max(1,i-1)],steps[math.max(2,i)]
    if not a or not b then return false end
    local ax,ay,metric=vector(m,a.x-x,a.y-y)
    local dx,dy=vector(m,b.x-a.x,b.y-a.y)
    if not metric then return false end
    local sq=dx*dx+dy*dy
    local f=sq>0 and math.max(0,math.min(1,-(ax*dx+ay*dy)/sq)) or 0
    if (ax+f*dx)^2+(ay+f*dy)^2>26^2 then return false end
    local height=FR.RouteHeight and FR.RouteHeight(m,x,y)
    local z=a.z and b.z and a.z+f*(b.z-a.z)
    if height and z and math.abs(height-z)>8 then return false end
    local face=0
    if GetPlayerFacing then
        local ok,r=pcall(GetPlayerFacing)
        if ok and ordinaryNumber(r) then face=r end
    end
    return paintRoad(m,x,y,steps,i,face)
end
local function roadStep(m,x,y,p,gx,gy)
    if p.corner or not FR.RoadPath then return end
    local now=GetTime and GetTime() or 0
    local c=roadCache
    local height=FR.RouteHeight and FR.RouteHeight(m,x,y)
    if FR.RouteHeight and not height and type(IsIndoors)=="function" then
        local ok,indoors=pcall(IsIndoors)
        if ok and usable(indoors) and indoors==true then
            roadCache=nil
            clearLines(0)
            return nil,{floorUnknown=true}
        end
    end
    local refresh=not c or c.p~=p or c.map~=m or c.gx~=gx or c.gy~=gy
    local function gap(a,b)
        local ax,ay,metric=vector(m,a.x-x,a.y-y)
        local d=ax*ax+ay*ay
        if b then
            local dx,dy=vector(m,b.x-a.x,b.y-a.y)
            local len=dx*dx+dy*dy
            if len>0 then
                local t=math.max(0,math.min(1,-(ax*dx+ay*dy)/len))
                return (ax+t*dx)^2+(ay+t*dy)^2,metric,t
            end
        end
        return d,metric
    end
    -- An exit can cross the incoming heading on a switchback. Give an
    -- observed position on that exit priority over both rollback tests.
    local function onSelectedExit(planned,after,tolerance)
        if not planned or not after then return false end
        local near,metric,along=gap(planned,after)
        return metric and near<=tolerance*tolerance and along and along>0 and along<=1 and (not height or
            (planned.z and after.z and math.abs(height-planned.z-along*(after.z-planned.z))<=4))
    end
    -- A noisy projection onto a parallel arm is inconclusive when the
    -- player has just crossed the end of the selected leg dead ahead.
    -- Keep its bend for this fix. An actual arm hit still wins immediately.
    local function overshotSelected(vertex,b,d,other)
        if other<=1 or c.steps.grid or not d or b.fork or c.observedFork~=vertex
           or now-c.observedTime>3 or not vertex.z or not b.z or not d.z
           or math.abs(vertex.z-b.z)>5 or math.abs(b.z-d.z)>5
           or (height and math.abs(height-b.z)>4) then return false end
        local ix,iy=vector(m,b.x-vertex.x,b.y-vertex.y)
        local dx,dy=vector(m,d.x-b.x,d.y-b.y)
        local px,py=vector(m,x-b.x,y-b.y)
        local len,out=ix*ix+iy*iy,dx*dx+dy*dy
        if len<8^2 or out<10^2 or px*ix+py*iy<=0 or px*px+py*py>6^2
           or (px*iy-py*ix)^2>.20^2*len or gap(b,d)<=2.5^2
           or math.abs(ix*dx+iy*dy)>.8*math.sqrt(len*out) then return false end
        for _,v in ipairs(vertex.fork) do
            if v.x==b.x and v.y==b.y and v.z==b.z and v.exit
               and v.exit.x==d.x and v.exit.y==d.y and v.exit.z==d.z then return true end
        end
        return false
    end
    -- A sparse fix beyond B can be closer to a different branch of A.
    -- Keep B pending only on the measured A-B heading and never on an
    -- actual arm centreline. This is a cursor test, not an extra segment.
    local function pendingBend(a,b,d)
        if c.steps.grid or c.observedFork~=a or now-c.observedTime>3
           or not d or not a.z or not b.z or not d.z
           or math.abs(a.z-b.z)>5 or math.abs(b.z-d.z)>5
           or (height and math.abs(height-b.z)>4) then return false end
        local ix,iy=vector(m,b.x-a.x,b.y-a.y)
        local dx,dy=vector(m,d.x-b.x,d.y-b.y)
        local px,py=vector(m,x-b.x,y-b.y)
        local len,out=ix*ix+iy*iy,dx*dx+dy*dy
        local dist=px*px+py*py
        if len<8^2 or out<10^2 or dist<3^2 or dist>5^2 or px*ix+py*iy<=0
           or (px*iy-py*ix)^2>.1^2*len or gap(b,d)<=2.5^2
           or math.abs(ix*dx+iy*dy)>.8*math.sqrt(len*out) then return false end
        local signed=false
        for _,v in ipairs(a.fork) do
            if v.x==b.x and v.y==b.y and v.z==b.z then
                if v.exit and v.exit.x==d.x and v.exit.y==d.y and v.exit.z==d.z then signed=true end
            elseif gap(a,v)<=.35^2 or (v.exit and gap(v,v.exit)<=.35^2) then
                return false
            end
        end
        return signed
    end
    -- Once the ambiguous fix clears, allow walking beside the recorded
    -- exit only if no arm of either junction is a competing explanation.
    local function clearBendExit(a,b,d)
        if onSelectedExit(b,d,.35) then return true end
        if c.steps.grid or c.observedFork~=a or now-c.observedTime>3
           or not onSelectedExit(b,d,.65+1e-8) or gap(b)<=4^2 then return false end
        local function clear(origin,chosen,limit)
            for _,arm in ipairs(origin.fork or {}) do
                if arm.x~=chosen.x or arm.y~=chosen.y or arm.z~=chosen.z then
                    if gap(origin,arm)<=limit or (arm.exit and gap(arm,arm.exit)<=limit) then return false end
                end
            end
            return true
        end
        if not clear(a,b,2^2) then return false end
        -- A parallel exit of B can be even closer. Keep B until the
        -- next position separates the two, without sending the player to A.
        if b.fork and not clear(b,d,gap(b,d)+1) then return false,true end
        return true
    end
    local function onOtherArm(vertex,planned,after)
        if not vertex or not vertex.fork or not planned then return false end
        local offset,metric=gap(vertex,planned)
        if not metric or offset<=1 or gap(vertex)>24^2 then return false end
        if height and vertex.z and math.abs(vertex.z-height)>7 then return false end
        if onSelectedExit(planned,after,1) then return false end
        -- Allow lateral noise only when the selected road and its next
        -- segment are well clear. Require a projection inside a real arm.
        local beyond=after and gap(planned,after) or math.huge
        local separate=offset>=3^2 and beyond>2^2
        -- A shorter exit can diverge more slowly. Require a sustained
        -- departure and more clearance from the next leg in that case.
        local diverged=offset>=2.5^2 and beyond>3^2 and gap(vertex)>=5^2
        for _,arm in ipairs(vertex.fork) do
            local other,_,along=gap(vertex,arm)
            -- Apply the height test to precise as well as noisy XY matches.
            -- The second arm segment still gets its own projection below.
            if height and vertex.z and arm.z and along and
               math.abs(height-vertex.z-along*(arm.z-vertex.z))>4 then
                other=math.huge
            end
            if along and along>0 and along<1 and
               ((separate and other<=1.35^2) or (diverged and other<=1.25^2))
               and (not height or (vertex.z and arm.z))
               and not overshotSelected(vertex,planned,after,other) then return true end
            if arm.exit and (arm.x~=planned.x or arm.y~=planned.y) then
                local tail,_,f=gap(arm,arm.exit)
                -- On the outside of a bend both projections can clamp to
                -- the same recorded vertex. Neither segment interior wins.
                -- Require a real turn and the same clearance and elevation
                -- as for a noisy match on the second segment.
                if along==1 and f==0 and other<=1.25^2 and arm.first>0 and arm.second>0
                   and after and offset>3.5^2 and beyond>3.5^2 and gap(vertex)>3^2
                   and (not height or (arm.z and math.abs(height-arm.z)<=4)) then
                    local ux,uy=vector(m,arm.x-vertex.x,arm.y-vertex.y)
                    local vx,vy=vector(m,arm.exit.x-arm.x,arm.exit.y-arm.y)
                    local length=math.sqrt((ux*ux+uy*uy)*(vx*vx+vy*vy))
                    if length>0 and ux*vx+uy*vy<.99875*length then return true end
                end
                -- World/map round trips can turn an exact 18+6 yard
                -- boundary into 24.0000000000006. Allow roundoff only.
                if f and f>0 and arm.first+f*arm.second<=24+1e-8 and tail<other and (not height
                    or math.abs(height-(arm.z+f*(arm.exit.z-arm.z)))<=4) then
                    -- The first edge can be very short. Accept lateral
                    -- error on the next recorded edge only when its
                    -- interior is clearly separate from both chosen legs.
                    if f<1 and tail<=1.25^2 and offset>3.5^2 and beyond>3.5^2
                       and after and gap(vertex)>3^2 then return true end
                    other=tail
                end
            end
            -- At shallow forks the two arms can still be only a yard
            -- apart. Require a much closer match before correcting early.
            if offset<=1.5^2 then
                if other<=.35^2 and other+1<offset then return true end
            elseif other<=1 and other+1<offset then return true end
        end
        return false
    end
    -- A player can follow a documented wrong arm beside its centreline.
    -- Only use motion immediately after passing a fork. A single noisy fix
    -- or a crossing near another branch cannot establish which arm won.
    -- Map/yard round trips can shift a two-yard projection by a few
    -- trillionths. Use the same tolerance as the recorded arm limit.
    local progressLimit=2-1e-8
    local lateralLimit=.65+1e-8
    local driftLimit=.35+1e-8
    local function leavingOnBranch(vertex,planned,after,incoming)
        local last=c.branchArm
        c.branchArm=nil
        if c.steps.grid or not vertex.fork or not planned or not after or not vertex.z
           or not planned.z or not after.z then return false end
        local d,metric=gap(vertex)
        if not metric or d<6^2 or d>24^2 or gap(vertex,planned)<=4.5^2
           or gap(planned,after)<=4.5^2 or (incoming and gap(incoming,vertex)<=4.5^2)
           or (height and math.abs(height-vertex.z)>7) then return false end
        local arm,t,selected,origin
        for _,v in ipairs(vertex.fork) do
            local near,_,u=gap(vertex,v)
            if v.x==planned.x and v.y==planned.y and v.z==planned.z then
                selected=true
            elseif near<=4.5^2 then
                if arm or not v.z or near>1.75^2 or not u or u<=0 or u>=1
                   or math.abs(v.z-vertex.z)>7
                   or (height and math.abs(height-vertex.z-u*(v.z-vertex.z))>4) then return false end
                arm,t,origin=v,u,vertex
            elseif v.exit then
                -- A short arm can turn before we get two position updates.
                -- Measure on its recorded successor, never across the corner.
                -- Require clearance from the first leg and every other arm.
                local tail,_,f=gap(v,v.exit)
                if tail<=4.5^2 then
                    if arm or not v.z or not v.exit.z or not v.first or not v.second
                       or v.first<=0 or v.second<=0 or not f or f<=0 or f>=1
                       or tail>1.75^2 or f*v.second<4.5 or v.first+f*v.second>24+1e-8
                       or math.abs(v.z-vertex.z)>7 or math.abs(v.exit.z-vertex.z)>7
                       or math.abs(v.exit.z-v.z)>7
                       or (height and math.abs(height-v.z-f*(v.exit.z-v.z))>4) then return false end
                    arm,t,origin=v.exit,f,v
                end
            end
        end
        if not arm or not selected then return false end
        local ex,ey=vector(m,arm.x-origin.x,arm.y-origin.y)
        local px,py=vector(m,x-origin.x,y-origin.y)
        local length=math.sqrt(ex*ex+ey*ey)
        local along=t*length
        if along<(origin==vertex and 6 or 4.5) or length-along<2 then return false end
        local side=(px*ey-py*ex)/length
        c.branchArm=arm
        if last==arm and c.branchFork==vertex and now>c.branchTime
           and now-c.branchTime<=1.5 and along>=c.branchLast
           and math.abs(side-c.branchSide)<=.4 then
            c.branchLast=along
            return along-c.branchStart>=progressLimit
        end
        c.branchFork,c.branchTime,c.branchSide=vertex,now,side
        c.branchStart,c.branchLast=along,along
        return false
    end
    -- Straight travel just beyond a bend can project several yards onto
    -- the exit despite the player never turning. The old heading is only
    -- a test for a missed turn, never a drawable segment.
    local function missedTurn(previous,vertex,planned,after)
        -- A terrain junction can also be a bend. Its arms may not include
        -- the straight overshoot, so check the incoming heading here too.
        if not previous or not vertex or not planned then return false end
        local d,metric=gap(vertex)
        if not metric or d<=1.5^2 or d>8^2 then return false end
        local offset=gap(vertex,planned)
        if offset<=1.5^2 then return false end
        if height and vertex.z and math.abs(height-vertex.z)>7 then return false end
        -- A straight overshoot can graze a nearby return leg. Only a
        -- precise match can override the observed incoming direction.
        if onSelectedExit(planned,after,.35) then return false end
        local ix,iy=vector(m,vertex.x-previous.x,vertex.y-previous.y)
        local dx,dy=vector(m,planned.x-vertex.x,planned.y-vertex.y)
        local len=ix*ix+iy*iy
        local out=dx*dx+dy*dy
        -- Straight overshoots also occur at right and obtuse angles.
        -- Leave near reversals alone where both branches can overlap.
        if len<8^2 or out<10^2 then
            -- Short fork approaches still give a heading close to the
            -- vertex. Do not extend it past the shorter link, or use it
            -- to override an adjacent bend on a tiny connector.
            if not vertex.fork or len<4^2 or d>4^2 then return false end
            if out<7^2 then
                -- Two close junctions can share a short connector. Never
                -- pull back across the second junction or its chosen exit.
                if not planned.fork or not after or out<4.5^2 or d>3.5^2
                   or gap(planned,after)<=1.5^2 then return false end
            end
        end
        if ix*dx+iy*dy<=-.8*math.sqrt(len*out) then return false end
        local px,py=vector(m,x-vertex.x,y-vertex.y)
        if px*ix+py*iy<=0 then return false end
        local lateral=(px*iy-py*ix)^2
        if lateral<=.6^2*len then return true end
        -- A noisy heading needs clearance from both legs. On short
        -- connectors keep the tighter geometry and fork tests above.
        if lateral>.95^2*len then return false end
        if len<8^2 or out<10^2 then
            return d>=3^2 and offset>=2.5^2 and after and gap(planned,after)>3^2
        end
        if d<4^2 then return false end
        if vertex.fork then
            return offset>=3^2 and (not after or gap(planned,after)>2^2)
        end
        -- Only use the incoming heading away from a junction on a
        -- recorded walk or marked road. Never infer a terrain link.
        return (vertex.road or not c.steps.grid) and offset>=3.5^2
            and after and gap(planned,after)>3^2
    end
    -- A sparse HUD update can skip the entire close-turn window. Require
    -- an observed vertex followed by continued motion on its incoming
    -- heading. This heading is evidence only and is never drawn.
    local function continuedStraight(previous,vertex,planned,after)
        local start=c.straightStart
        c.straightStart=nil
        if vertex~=c.visitedBend or not previous or not planned or not after
           or previous.fork or planned.fork or (c.steps.grid and not vertex.road)
           or not vertex.z or not previous.z or not planned.z
           or now<=c.visitTime or now-c.visitTime>3
           or math.abs(previous.z-vertex.z)>5 or math.abs(planned.z-vertex.z)>5
           or (height and math.abs(height-vertex.z)>4) then return false end
        local d,metric=gap(vertex)
        if not metric or d<=8^2 or d>12^2 or gap(vertex,planned)<=4.5^2
           or gap(planned,after)<=4.5^2 then return false end
        local ux,uy=vector(m,vertex.x-previous.x,vertex.y-previous.y)
        local vx,vy=vector(m,planned.x-vertex.x,planned.y-vertex.y)
        local len,out=math.sqrt(ux*ux+uy*uy),math.sqrt(vx*vx+vy*vy)
        if len<14 or out<14 then return false end
        local cos=(ux*vx+uy*vy)/(len*out)
        if cos<=-.65 or cos>=.8 then return false end
        local px,py=vector(m,x-vertex.x,y-vertex.y)
        local along,side=(px*ux+py*uy)/len,(px*uy-py*ux)/len
        if along<=8 or math.abs(side)>lateralLimit then return false end
        if start and now>c.straightTime and now-c.straightTime<=1.5
           and along>=c.straightLast and math.abs(side-c.straightSide)<=driftLimit then
            if along-start>=progressLimit then return true end
        else
            start=along
            c.straightTime,c.straightSide=now,side
        end
        c.straightStart,c.straightLast=start,along
        return false
    end
    -- A sparse position update may miss the bend just beyond a fork.
    -- After a rollback, accept an unambiguous rejoin on that same recorded
    -- exit. Never use the shortcut for an unseen fork or a terrain tile.
    local function rejoinedExit(vertex,planned,after,previous)
        local start=c.rejoinDistance
        -- A missing or ambiguous sample breaks the series.
        c.rejoinDistance=nil
        if c.steps.grid or not planned or not after or planned.fork
           or not vertex.z or not planned.z or not after.z
           or not onSelectedExit(planned,after,.9)
           or gap(vertex,planned)<=3.5^2 or (previous and gap(previous,vertex)<=3.5^2)
           or (height and (math.abs(height-vertex.z)>7 or math.abs(height-planned.z)>7)) then return false end
        local _,_,t=gap(planned,after)
        local dx,dy=vector(m,planned.x-vertex.x,planned.y-vertex.y)
        local ex,ey=vector(m,after.x-planned.x,after.y-planned.y)
        local along=t*math.sqrt(ex*ex+ey*ey)
        -- Projection at the four-yard threshold can round down in map space.
        if t>=1 or along<4-1e-8 or math.sqrt(dx*dx+dy*dy)+along>24 or dx*ex+dy*ey<=0 then return false end
        local verified=false
        for _,arm in ipairs(vertex.fork) do
            if arm.x==planned.x and arm.y==planned.y and arm.z==planned.z and arm.exit
               and arm.exit.x==after.x and arm.exit.y==after.y and arm.exit.z==after.z then
                verified=true
            elseif gap(vertex,arm)<=3.5^2 or (arm.exit and gap(arm,arm.exit)<=3.5^2) then
                return false
            end
        end
        if not verified then return false end
        if gap(planned,after)<=.35^2 then return true end
        -- A player walking beside the centreline may never touch it.
        -- Require recent progress on the same side of this exact exit.
        -- Several small forward ticks may add up, but a reversal resets it.
        local px,py=vector(m,x-planned.x,y-planned.y)
        local side=(px*ey-py*ex)/math.sqrt(ex*ex+ey*ey)
        if start and now>c.rejoinTime and now-c.rejoinTime<=1.5
           and along>=c.rejoinLast and math.abs(side-c.rejoinSide)<=.4 then
            if along-start>=1.5-1e-8 then return true end
        else
            start=along
            c.rejoinTime,c.rejoinSide=now,side
        end
        c.rejoinDistance,c.rejoinLast=start,along
        return false
    end
    -- A wrong-arm correction at A can leave the cursor before two close
    -- junctions A and B. Only rejoin beyond C when both forks independently
    -- record the exact chosen successors and the player has cleared all arms.
    local function rejoinedPair(a,b,corner,exit,previous)
        local start=c.pairStart
        c.pairStart=nil
        if c.steps.grid or not b or not b.fork or not corner or corner.fork or not exit
           or c.observedFork~=a
           -- Let a sequence started inside the observation window finish.
           -- Never start a new sequence on an expired fork.
           or (now-c.observedTime>3 and (not start or now-c.observedTime>3.5))
           or not a.z or not b.z or not corner.z or not exit.z
           or math.abs(a.z-b.z)>4 or math.abs(b.z-corner.z)>4 or math.abs(corner.z-exit.z)>4
           or not onSelectedExit(corner,exit,lateralLimit) or gap(a,b)<=3.5^2 or gap(b,corner)<=3.5^2
           or (previous and gap(previous,a)<=3.5^2)
           or (height and (math.abs(height-a.z)>7 or math.abs(height-b.z)>7)) then return false end
        local _,metric,t=gap(corner,exit)
        if not metric or not t or t>=1 then return false end
        local ax,ay=vector(m,b.x-a.x,b.y-a.y)
        local bx,by=vector(m,corner.x-b.x,corner.y-b.y)
        local dx,dy=vector(m,exit.x-corner.x,exit.y-corner.y)
        local len=math.sqrt(dx*dx+dy*dy)
        local along=t*len
        if ax*ax+ay*ay>10^2 or bx*dx+by*dy<=0 or along<4
           or math.sqrt(bx*bx+by*by)+along>24 then return false end
        local function onlyExit(p,q,r)
            local found=false
            for _,v in ipairs(p.fork) do
                if v.x==q.x and v.y==q.y and v.z==q.z and v.exit
                   and v.exit.x==r.x and v.exit.y==r.y and v.exit.z==r.z then
                    found=true
                elseif gap(p,v)<=3.5^2 or (v.exit and gap(v,v.exit)<=3.5^2) then
                    return false
                end
            end
            return found
        end
        if not onlyExit(a,b,corner) or not onlyExit(b,corner,exit) then return false end
        local px,py=vector(m,x-corner.x,y-corner.y)
        local side=(px*dy-py*dx)/len
        if start and now>c.pairTime and now-c.pairTime<=1.5
           and along>=c.pairLast and math.abs(side-c.pairSide)<=driftLimit then
            if along-start>=progressLimit then return true end
        else
            if now-c.observedTime>3 then return false end
            start=along
            c.pairTime,c.pairSide=now,side
        end
        c.pairStart,c.pairLast=start,along
        return false
    end
    local function pastShortBend(previous,vertex,nextPoint,exit)
        if not previous or not exit or vertex.fork or nextPoint.fork then return false end
        local offset,_,fraction=gap(nextPoint,exit)
        if not fraction or fraction<=0 or fraction>=1 or offset>.75^2 then return false end
        if gap(previous,vertex)<=offset+1 or gap(vertex,nextPoint)<=offset+1 then return false end
        if height then
            if not nextPoint.z or not exit.z or math.abs(nextPoint.z-height)>7 then return false end
            local level=nextPoint.z+fraction*(exit.z-nextPoint.z)
            if math.abs(height-level)>7 then return false end
        end
        return true
    end
    local entry
    -- At an unresolved stop, a new height alone never authorizes a join.
    local atStop=c and (c.stopped or (c.finished and c.steps and c.steps.partial))
    local heightChanged=false
    if not refresh and not atStop and height and not c.height then
        -- Reconsider an unmeasured start as soon as live height arrives,
        -- even if the player has not moved and a job is still running.
        heightChanged=true
        refresh=true
    end
    if not refresh and not atStop and height and c.height and math.abs(height-c.height)>7 then
        local movement,metric=gap({x=c.lastX,y=c.lastY})
        heightChanged=movement<=(metric and 1.5^2 or .02^2)
        refresh=heightChanged
    end
    if not refresh and c.job then
        local d,metric=gap(c)
        refresh=d>(metric and 50^2 or .65^2) and now-c.started>.7
    elseif not refresh and not c.steps and c.waitForTerrain then
        if now>=c.nextCheck and FR.RoadReadiness and FR.RoadReadiness(m,x,y) then
            refresh=true
        elseif now>=c.nextCheck then
            c.nextCheck=now+1.5
            local d,metric=gap(c)
            refresh=d>(metric and 17^2 or .3^2)
        end
    elseif not refresh and c.finished and c.steps and c.steps.partial then
        local endpoint=c.steps[#c.steps]
        local d,metric=gap(endpoint)
        refresh=now>=c.nextCheck and d>(metric and 15^2 or .24^2)
        if not refresh and metric and d>1 and d<=15^2 and now>=c.nextCheck
           and not c.steps.ambiguousGoal and FR.ResumeAnchor then
            c.nextCheck=now+.25
            entry=FR.ResumeAnchor(m,x,y,endpoint)
            if entry and c.lastEntry~=entry then
                c.lastEntry=entry
                refresh=true
            end
        end
    elseif not refresh and not c.finished then
        if c.steps then
            local first=c.steps[math.max(1,c.index-1)]
            local second=c.steps[math.max(2,c.index)]
            local near,metric=gap(first,second)
            local threshold=metric and (c.steps.grid and 17^2 or 21^2) or .38^2
            if near>threshold then
                c.offSince=c.offSince or now
                refresh=now>=c.nextCheck and now-c.offSince>=.45
            else c.offSince=nil end
        elseif now>=c.nextCheck then
            local d,metric=gap(c)
            refresh=d>(metric and 17^2 or .3^2)
        end
    end
    if refresh then
        local preview
        if not heightChanged and c and c.p==p and c.map==m and c.gx==gx and c.gy==gy and c.steps
           and not c.finished and c.steps.projected and not c.steps.partial then
            preview={map=m,steps=c.steps,index=c.index,untilTime=now+1.6}
        end
        local stopped=entry and c or nil
        c={p=p,map=m,gx=gx,gy=gy,x=x,y=y,height=height,stopped=stopped,index=1,nextCheck=now+1.4,started=now,preview=preview}
        c.waitForTerrain=FR.RoadReadiness and not FR.RoadReadiness(m,x,y)

        if not entry and FR.KnownRoadCorridor then c.steps=FR.KnownRoadCorridor(m,x,y,gx,gy) end
        if not c.steps then
            if FR.BeginRoadCalculation and FR.StepRoadCalculation then
                c.job=FR.BeginRoadCalculation(m,x,y,gx,gy,entry)
            else
                c.steps=FR.RoadPath(m,x,y,gx,gy,nil,entry)
            end
        end
        roadCache=c
        if c.job then
            planner:Show()
            pumpRoad(c)
        end
    end
    if height then c.lastX,c.lastY,c.height=x,y,height end
    if c.job then return nil,c end
    if c.stopped then
        local old=c.stopped
        c.stopped=nil
        if FR.ResumeAnchor(m,x,y,old.steps[#old.steps])~=old.lastEntry then
            old.lastEntry=nil
            roadCache=old
            return nil,old
        end
        if not c.steps or c.steps.partial or not c.steps.grid or c.steps.sourceGap>1.5
           or c.steps.goalGap+5>=old.steps.goalGap or gap(c)>5^2 then
            roadCache=old
            return nil,old
        end
    end
    if not c.steps then return nil,c end
    if FR.RouteStages then FR.RouteStages(m,c.steps) end
    local holdCurrent
    -- A position update right on the junction may have advanced the cursor
    -- before the player actually picked a branch.
    if c.index>1 then
        local previous,step,following=c.steps[c.index-1],c.steps[c.index],c.steps[c.index+1]
        local wrong=onOtherArm(previous,step,following)
            or leavingOnBranch(previous,step,following,c.steps[c.index-2])
        -- Defer an ambiguous rollback for one distinct position. Keep
        -- the original recovery checks if the next fix is not on B-C.
        local held=step and c.heldBend==step
        c.heldBend=nil
        if wrong and (not held or (x==c.holdX and y==c.holdY)) and pendingBend(previous,step,following) then
            c.heldBend,c.holdX,c.holdY=step,x,y
            wrong=false
        elseif held and gap(step)>1 and gap(previous,step)>1 then
            local clear,ambiguous=clearBendExit(previous,step,following)
            -- If the player leaves B on another recorded arm, return to
            -- B, not A. Keep the same freshness and elevation checks.
            local branch=not clear and not wrong and step.fork and c.observedFork==previous
                and now-c.observedTime<=3 and not c.steps.grid
                and onOtherArm(step,following,c.steps[c.index+2])
            if (ambiguous or branch) and not wrong then
                c.heldBend,holdCurrent=step,step
            elseif not clear then wrong=true end
        end
        if wrong or missedTurn(c.steps[c.index-2],previous,step,following)
           or continuedStraight(c.steps[c.index-2],previous,step,following) then
            c.visitedBend,c.straightStart=nil,nil
            c.index=c.index-1
            c.branchArm=nil
            c.returnFork=wrong and previous or nil
            c.returnTime=now
            c.rejoinDistance,c.pairStart=nil,nil
        end
    end
    if c.returnFork and c.returnFork==c.steps[c.index] and now-c.returnTime<=3
       and rejoinedExit(c.returnFork,c.steps[c.index+1],c.steps[c.index+2],c.steps[c.index-1]) then
        c.index=c.index+1
    elseif c.returnFork and c.returnFork==c.steps[c.index] and now-c.returnTime<=3
       and rejoinedPair(c.returnFork,c.steps[c.index+1],c.steps[c.index+2],
                        c.steps[c.index+3],c.steps[c.index-1]) then
        c.index=c.index+3
    end
    if c.returnFork and (c.returnFork~=c.steps[c.index] or now-c.returnTime>3) then c.returnFork=nil end
    while c.steps[c.index] do
        local step=c.steps[c.index]
        local bx,by,metric=vector(m,step.x-x,step.y-y)
        local threshold=metric and 4^2 or .06^2
        local correctHeight=not height or not step.z or math.abs(height-step.z)<=7
        local passed=false
        local approached=c.approachIndex==c.index and now-c.approachTime<=1.5
        c.approachIndex=nil
        local previous,following=c.steps[c.index-1],c.steps[c.index+1]
        if following and correctHeight then
            local dx,dy=vector(m,following.x-step.x,following.y-step.y)
            local len=dx*dx+dy*dy
            local t=len>0 and -(bx*dx+by*dy)/len or 0
            local near=(bx+t*dx)^2+(by+t*dy)^2
            local onNextLevel=not height or not step.z or not following.z
                or math.abs(height-(step.z+t*(following.z-step.z)))<=7
            -- A valid outgoing link can absorb a slightly overshot bend, but
            -- not a far-away branch on the other side of a hairpin.
            passed=t>0 and t<=1 and near<=threshold and onNextLevel
                and bx*bx+by*by<=(metric and 24^2 or .42^2)
            if previous and len>0 then
                local ix,iy=vector(m,step.x-previous.x,step.y-previous.y)
                local incoming=ix*ix+iy*iy
                -- At four yards even a gentle bend can leave the outgoing
                -- road over half a yard to one side. Retain that vertex.
                if incoming>0 and (step.fork or ix*dx+iy*dy < .99*math.sqrt(incoming*len)) then
                    local u=math.max(0,math.min(1,(bx*ix+by*iy)/incoming))
                    local nearIncoming=(bx-u*ix)^2+(by-u*iy)^2
                    if metric and len>4^2 and len<=8^2 and ix*dx+iy*dy>0
                       and u>0 and u<1 and bx*bx+by*by<=4^2 and nearIncoming<=.75^2 then
                        c.approachIndex,c.approachTime=c.index,now
                    end
                    -- Bends need vertex arrival or evidence that the player
                    -- is on the outgoing edge rather than its nearby approach.
                    threshold=metric and 1^2 or .015^2
                    passed=passed and near+threshold<nearIncoming and not missedTurn(previous,step,following,c.steps[c.index+2])
                end
            end
            -- A sparse update can land on the exit of a two-turn sequence.
            -- Advance only over a short, unbranched, already recorded link.
            if not passed and metric and len>0 and len<=8^2 then
                local exit=c.steps[c.index+2]
                if len<=4^2 and bx*bx+by*by<=9^2 then
                    passed=pastShortBend(previous,step,following,exit)
                elseif approached and exit and bx*bx+by*by<=11^2 then
                    -- Longer gaps require a recent approach on this same
                    -- edge, and a forward exit. Never skip a hairpin.
                    local ex,ey=vector(m,exit.x-following.x,exit.y-following.y)
                    if dx*ex+dy*ey>0 then passed=pastShortBend(previous,step,following,exit) end
                end
            end
            if step.fork then
                threshold=metric and 1 or .015^2
                if step==holdCurrent or (passed and onOtherArm(step,following,c.steps[c.index+2])) then passed=false end
            end
        end
        if not correctHeight or (bx*bx+by*by>threshold and not passed) then
            -- Match the minimap's projected height, including slopes. Do
            -- not give a turn instruction for a line hidden on another level.
            if height and c.steps.projected then
                local level=step.z
                if previous then
                    local _,_,fraction=gap(previous,step)
                    level=previous.z
                    if level and step.z and fraction then level=level+fraction*(step.z-level) end
                end
                if level and math.abs(height-level)>7 then
                    setLine(nil)
                    return nil,{floorMismatch=true}
                end
            end
            return step,c
        end
        c.straightStart=nil
        c.visitedBend=nil
        if metric and step.fork and bx*bx+by*by<=1 then
            c.observedFork,c.observedTime=step,now
        end
        if metric and previous and following and bx*bx+by*by<=1 then
            c.visitedBend,c.visitTime=step,now
        end
        c.index=c.index+1
    end
    c.finished=true
    return nil,c
end
local function travelText(m,x,y,p,plan,draw)
    local q=plan or plans(m,x,y,p)
    if not q.x then
        if draw then setLine(nil) end
        return q.tail
    end
    local dx,dy=q.x-x,q.y-y
    local vx,vy,metric=vector(m,dx,dy)
    local near=q.board and (metric and vx*vx+vy*vy<=26^2 or not metric and dx*dx+dy*dy<=.55^2)
        or not q.board and dx*dx+dy*dy<=.3^2
    if near then
        if draw then setLine(nil) end
        if q.platform then
            local height
            if UnitPosition then
                local ok,_,_,z,world=pcall(UnitPosition,"player")
                if ok and ordinaryNumber(z) and ordinaryNumber(world) and world==1 then height=z end
            end
            if height and height<50 then
                return L("到飞艇塔附近了。沿塔内斜坡上到顶层，不要跟平面箭头走。\n","Near the zeppelin tower. Take the ramp to the top.\n")..q.tail
            end
            if not height then
                return L("到飞艇塔附近了。在顶层就等去 ","Go upstairs and wait for the zeppelin to ")..q.arrival..L(" 的飞艇；在塔下先上楼。\n落地后自动接着导航。",".\nGuidance resumes on arrival.")
            end
        end
        if q.board and q.arrival then
            return L("已到 ","At ")..q.name..L("。等开往 ",". Check the destination before boarding for ")..q.arrival..L(" 的"," by ")..q.vehicle..L("，确认方向再上。\n落地后自动接着导航。",".\nGuidance resumes on arrival.")
        end
        if q.walk and p.approach then return L("已到沿路核对过的路标。","Confirmed waypoint reached.")..(p.hint or q.tail) end
        return L("① 已到 ","① Near ")..q.name..L(" 附近"," ")..(q.board and L("，确认船/飞艇目的地",". Check the destination.") or (q.walk and L("，请核对任务目标",". Check your objective.") or L("，请打开飞行地图",". Open the flight map."))).."\n"..q.tail
    end
    local heading
    if draw then
        local step,c=roadStep(m,x,y,p,q.x,q.y)
        if c and c.floorMismatch then return L("当前位置与路线高度不符，已暂停指引。","Height mismatch. Guidance paused.") end
        if c and c.floorUnknown then return L("室内楼层暂时无法确认，等待高度数据。","Waiting for indoor floor data.") end
        if c and not c.job and q.backup and (not c.steps or (q.walk and c.steps.partial)) then
            return nil,q.backup,c.waitForTerrain==true
        end
        if c and c.job then
            if not paintPreview(m,x,y,c) then setLine(nil) end
            return L("① 正在规划去 ","① Planning a walk to ")..q.name..L(" 的步行路线…\n","…\n")..q.tail
        end
        heading=step and steer(m,step.x-x,step.y-y,c.steps,x,y,c.index) or steer(m,dx,dy)
    else heading=("%.1f, %.1f"):format(q.x,q.y) end
    if draw and not (roadCache and roadCache.p==p and roadCache.steps and not roadCache.finished) then
        heading=heading..L("（未确认到下一站的步行路线）"," (walk to the next stop unconfirmed)")
    end
    return L("① 去 ","① Go to ")..q.name.."："..heading.."\n"..q.tail
end
local nextFlightRefresh, flightText = 0, nil
local recheck=0
local objectiveCheck,nextObjectiveCheck
local insideQuestArea=false
local function replacePoint(route,nextPoint)
    route[index]=nextPoint
    nextFlightRefresh,flightText,roadCache=0,nil,nil
    recheck=0
    setLine(nil)
    saveNav()
end
local function advance(route,p,skip)
    setLine(nil)
    index=index+1
    roadCache=nil
    nextFlightRefresh,flightText=0,nil
    local nextPoint=route[index]
    if not nextPoint then
        tell(skip and L("已跳过最后一站。","Last stop skipped.") or (L("已完成导航：","Route complete · ")..p.name))
        stop()
        return
    end
    saveNav()
    if routeOwner=="quest-bundle" and nextPoint.questID and not nextPoint.noWatch and FR.TrackStep then FR.TrackStep(nextPoint.questID) end
    tell(L("下一站：","Next stop · ")..nextPoint.name)
end

f:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed < 0.1 then return end
    elapsed = 0
    local route = activeRoute()
    local p = route and route[index]
    insideQuestArea=false
    if not p then stop(); return end
    if FR.IsInsideDungeon and FR.IsInsideDungeon() then clearLines(0); f:Hide(); return end
    local m,x,y = position()
    if routeOwner=="quest-bundle" and p.questID and FR.IsStepDone and FR.IsStepDone(p) then
        if p.followDelivery and not p.waitForTurnIn and FR.DeliveryPoint then
            local nextPoint=FR.DeliveryPoint(p.questID,m or p.map)
            if nextPoint then
                nextPoint.noWatch=p.noWatch
                replacePoint(route,nextPoint)
                tell(L("目标完成，接着导航交付：","Objective complete. Turn in · ")..nextPoint.name:gsub("^交付：",""))
                return
            end
        end
        advance(route,p,false); return
    end
    if p.unknownTurnIn and FR.DeliveryPoint and GetTime and GetTime()>=recheck then
        recheck=GetTime()+4
        local found=FR.DeliveryPoint(p.questID,m or p.map)
        if found and not found.unknownTurnIn then
            found.noWatch=p.noWatch
            replacePoint(route,found); return
        end
    end
    if p.unknownTurnIn then
        setLine(nil)
        label:SetText(p.name..L("\n正在查找交付 NPC，暂无确切坐标。","\nLooking for the turn-in NPC. No confirmed position yet."))
        return
    end
    if not m then setLine(nil); label:SetText(L("当前无法读取地图坐标","Map coordinates unavailable")); return end
    if questArea and (questArea.point~=p or questArea.map~=m) then questArea=nil end
    if UnitOnTaxi then
        local ok,r=pcall(UnitOnTaxi,"player")
        if ok and usable(r) and r then setLine(nil); label:SetText(L("飞行途中，落地后继续导航\n目的地：","In flight. Guidance resumes on landing.\nDestination · ")..p.name); return end
    end
    if p.questID and not p.waitForTurnIn and not p.dungeonKey then
        local inArea
        if FR.QuestAreaState then inArea=FR.QuestAreaState(p.questID) end
        if inArea==true then
            questArea=questArea or {point=p,map=m}
        elseif inArea==false then
            questArea=nil
        end
        if questArea then
            insideQuestArea=true
            roadCache=nil
            flightText,nextFlightRefresh=nil,0
            setLine(nil)
            label:SetText(p.name..L("\n已到任务区域，按游戏原生范围寻找目标。","\nQuest area reached. Follow the in-game objective area.")..(p.approach and p.hint and "\n"..p.hint or "")..(p.goal and "\n"..p.goal or ""))
            return
        end
        local now=GetTime and GetTime() or 0
        if FR.QuestObjectiveUpdate and (objectiveCheck~=p or now>=(nextObjectiveCheck or 0)) then
            objectiveCheck,nextObjectiveCheck=p,now+1.25
            local update=FR.QuestObjectiveUpdate(p,m)
            if update then replacePoint(route,update); p=update end
        end
    end
    if m ~= p.map then
        local now = GetTime and GetTime() or 0
        if not flightText or flightText.map~=m or now >= nextFlightRefresh then
            local same=flightText and flightText.map==m and flightText.p==p
            local plan=plans(m,x,y,p)
            flightText={map=m,p=p,plan=plan,alternate=same and flightText.alternate,
                checkTerrain=same and flightText.checkTerrain}
            if flightText.alternate and flightText.checkTerrain and plan.walk
                and FR.RoadReadiness and FR.RoadReadiness(m,x,y) then
                -- Our earlier failure was only provisional. Once terrain
                -- arrives, try the original short walk once, not every tick.
                flightText.alternate,flightText.checkTerrain=nil,nil
            end
            nextFlightRefresh=now+1
        end
        local overview,nextLeg,waitTerrain=travelText(m,x,y,p,flightText.alternate or flightText.plan,true)
        if nextLeg then
            flightText.alternate,flightText.checkTerrain=nextLeg,waitTerrain
            overview=travelText(m,x,y,p,nextLeg,true)
        end
        label:SetText(L("目的地：","Destination · ")..p.name.." · "..mapName(p.map).."\n"..overview)
        return
    end
    if p.zoneOnly then
        setLine(nil)
        label:SetText(L("已到任务区域：","Quest area reached · ")..mapName(p.map).."\n"..p.name..L(" · 无确切坐标，请查看任务目标。"," · Check your quest log for the objective."))
        return
    end
    local dx,dy = p.x-x,p.y-y
    local sx,sy,scale=vector(m,dx,dy)
    if p.dungeonKey and sx*sx+sy*sy<=(scale and 9^2 or .18^2) then
        setLine(nil)
        local level=FR.EntranceLevel and FR.EntranceLevel(m,x,y,p.x,p.y)
        if level=="mismatch" then
            roadCache=nil
            label:SetText(p.name..L("\n与副本外门高度不符，请核对所在楼层。","\nEntrance height mismatch. Check your floor."))
        elseif level=="unknown" then
            label:SetText(p.name..L("\n已靠近外门，楼层未确认。进门读条后切到副本内路线。","\nNear the gate. Floor uncertain. Enter to switch routes."))
        else
            label:SetText(p.name..L("\n到副本门口了。你进门读条后会自动切到副本内路线。","\nAt the gate. Enter the instance to switch routes."))
        end
        return
    end
    if p.approach and (scale and sx*sx+sy*sy<=24^2 or not scale and dx*dx+dy*dy<=.35^2) then
        roadCache=nil
        setLine(nil)
        label:SetText(p.name..L("\n已到沿路核对过的路标。","\nConfirmed waypoint reached.")..(p.hint or L("按游戏原生范围寻找剩余目标。","Check the in-game objective area."))
            ..(p.goal and "\n"..p.goal or ""))
        return
    end
    local step,c=roadStep(m,x,y,p,p.x,p.y)
    if c and c.floorMismatch then
        label:SetText(p.name..L("\n当前位置与路线高度不符，已暂停指引。","\nHeight mismatch. Guidance paused."))
        return
    end
    if c and c.floorUnknown then
        label:SetText(p.name..L("\n室内楼层暂时无法确认，等待高度数据。","\nWaiting for indoor floor data."))
        return
    end
    if c and c.job then
        if not paintPreview(m,x,y,c) then setLine(nil) end
        label:SetText(p.name..L("\n正在规划沿路步行路线…","\nPlanning a walking route…"))
        return
    end
    if step then
        local roadHint=(c.steps.corridor and L("入口道路 · 路点 %d/%d","Entrance road · waypoint %d/%d") or c.steps.grid and L("步行路线 · 路点 %d/%d","Walk · waypoint %d/%d") or L("参考道路 · 路点 %d/%d","Road · waypoint %d/%d")):format(c.index,#c.steps)
        local stage=c.steps.stages
        if c.steps.partial then
            roadHint=c.steps.ambiguousGoal and L("沿主路到目标附近，目标楼层未确认","Follow the road nearby. Target floor unknown.") or L("先沿主路到目标附近；最后一段未确认","Follow the road nearby. Final stretch unverified.")
        elseif stage and stage.straight and c.index>=stage.straight then
            roadHint=L("最后一段：沿已确认的小路直走","Final stretch · go straight on the verified path")
        elseif stage and stage.mainStart and c.index<=stage.mainStart then
            roadHint=roadHint..L(" · 先接上主路"," · Join the main road")
        elseif stage and stage.mainLast and c.index<=stage.mainLast then
            roadHint=roadHint..L(" · 沿主路走，到岔口再下主路"," · Stay on the road until the fork")
        elseif c.steps.grid and c.steps[c.index].road==false then
            roadHint=roadHint..L(" · 走已确认的小路"," · Follow the verified path")
        end
        if p.hint then roadHint=roadHint.."\n"..p.hint end
        label:SetText(("%s  |  %d/%d\n%s\n%s"):format(
            steer(m,step.x-x,step.y-y,c.steps,x,y,c.index),index,#route,p.name,roadHint))
        return
    end
    if c and c.finished and c.steps and c.steps.partial then
        setLine(nil)
        local reason=c.steps.ambiguousGoal and L("目标楼层未确认","target floor unknown") or L("最后一段未确认","final stretch unverified")
        label:SetText(p.name..L("\n可靠路线到此为止，","\nEnd of known road, ")..reason..L("。请查看原生任务标记。",". Check the quest marker."))
        return
    end
    local arrival=scale and (p.dungeonKey and 9 or (p.questID and 55 or 18)) or (p.dungeonKey and .18 or (p.questID and .9 or .4))
    if sx*sx+sy*sy <= arrival*arrival then
        setLine(nil)
        if routeOwner=="quest-bundle" and p.questID then
            label:SetText((L("%d/%d  ·  已到任务点附近\n%s\n%s；完成后自动去下一站。/frnav skip 可跳过。","%d/%d · Near quest objective\n%s\n%s. Next stop on completion. /frnav skip to skip.")):format(
                index,#route,p.name,(p.hint or (p.waitForTurnIn and L("请手动找 NPC 交任务","Talk to the NPC to turn in") or L("请手动完成任务目标","Complete the objective")))))
            return
        end
        advance(route,p,false)
        return
    end
    label:SetText(("%s  |  %d/%d\n%s   %.1f, %.1f\n%s"):format(
        steer(m,dx,dy),index,#route,p.name,p.x,p.y,
        ((p.hint and p.hint.."\n") or "")..
            (roadCache and roadCache.finished and L("前方路段尚未确认，导航到此结束。","End of known road. Final stretch unmapped.") or
            ((p.corner and L("自定义路标；方向和坐标仅供参考","Custom waypoint. Approximate direction only.")) or L("这段没有可靠的沿路路线；仅显示目标坐标","No verified route. Destination coordinates only.")))))
end)

f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, name)
    if event=="PLAYER_ENTERING_WORLD" then
        roadCache,questArea=nil,nil
        nextFlightRefresh,flightText=0,nil
        setLine(nil)
        if not activeRoute() and type(ForeverRouteSession)=="table" then
            local h=ForeverRouteSession
            local elapsedSince=type(h.at)=="number" and stamp()-h.at
            local kept=type(h.route)=="table" and h.route or (h.routeName and db.routes[h.routeName])
            if elapsedSince and elapsedSince>=0 and elapsedSince<=7200 and type(h.index)=="number"
                and type(kept)=="table" and type(kept[h.index])=="table" then
                running,index,oneOff,routeOwner=h.routeName,h.index,h.route,h.owner
                liftReached=h.lift==true
                label:SetText(L("读条结束，正在更新路线…","Loading complete. Updating route…"))
                outdoorOnly()
            else ForeverRouteSession=nil end
        end
        if activeRoute() then
            label:SetText(L("正在按当前位置更新路线…","Updating route from your position…"))
            outdoorOnly()
        end
        if FR.WorldRefresh then FR.WorldRefresh() end
        return
    end
    if event == "TAXIMAP_OPENED" then
        local route = activeRoute()
        local p = route and route[index]
        if not p then return end
        C_Timer.After(0, function()
            local current = activeRoute()
            if not current or current[index] ~= p then return end
            local m=position()
            local board=crossing(m,p)
            local target=board and {map=board.hubMap,x=board.hubX,y=board.hubY} or p
            local node = (board or not p.zoneOnly) and reachableAdvice(target) or nil
            if node then tell(L("从当前飞行管理员可飞：","Available flights · ") .. node.name .. L("（靠近下一路标）"," (near the next waypoint)")) end
        end)
        return
    end
    if event ~= "ADDON_LOADED" or name ~= "ForeverRoute" then return end
    ForeverRouteDB = ForeverRouteDB or {routes = {}, current = "默认"}
    db = ForeverRouteDB
    applyPanelState()
    db.corners = db.corners or {}
    self:UnregisterEvent("ADDON_LOADED")
    self:RegisterEvent("TAXIMAP_OPENED")
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
end)

local function begin(name, single)
    local route = single or db.routes[name]
    if not route or #route == 0 then tell(L("没有这条路线，或路线为空。用 /frnav routes 查看。","Missing or empty route. Try /frnav routes.")); return end
    running, index, elapsed, oneOff, routeOwner = name, 1, .1, single, nil
    liftReached=false
    recheck=0
    roadCache,questArea=nil,nil
    clearLines(0)
    nextFlightRefresh, flightText = 0, nil
    label:SetText(L("正在读取坐标…","Reading position…"))
    outdoorOnly()
    saveNav()
end

FR.Say = tell
FR.StartPoint = function(map,x,y,name,owner,hint)
    if not db or not ordinaryNumber(map) or not ordinaryNumber(x) or not ordinaryNumber(y)
        or map <= 0 or x < 0 or x > 100 or y < 0 or y > 100 then return false end
    begin(nil, {{map=map,x=x,y=y,name=name or L("目的地","Destination"),hint=hint}})
    routeOwner = owner
    saveNav()
    return true
end

FR.BeginEntrance=function(p)
    if not db or type(p)~="table" or type(p.dungeonKey)~="string" then return false end
    begin(nil,{p})
    routeOwner="dungeon-entrance"
    saveNav()
    return true
end
FR.DungeonBoundary=function(inside,id)
    questArea=nil
    clearLines(0)
    local route=activeRoute()
    local p=route and route[index]
    if inside then
        f:Hide()
        if routeOwner=="dungeon-entrance" and p and id and p.dungeonInstance==id then stop() end
    elseif p then
        roadCache,nextFlightRefresh,flightText=nil,0,nil
        label:SetText(L("已离开副本，正在更新户外路线…","Left the instance. Updating outdoor route…"))
        outdoorOnly()
    end
end

FR.BeginQuestPlan = function(route)
    if not db or type(route)~="table" or not route[1] then return false end
    begin(nil,route)
    routeOwner="quest-bundle"
    saveNav()
    if route[1].questID and not route[1].noWatch and FR.TrackStep then FR.TrackStep(route[1].questID) end
    return true
end

FR.BundleEnabled=function()
    return db and db.bundleEnabled~=false
end
FR.ToggleBundle=function()
    if db then db.bundleEnabled=not FR.BundleEnabled() end
    return FR.BundleEnabled()
end

FR.StartZone=function(map,name,owner)
    if not db or not ordinaryNumber(map) or map<=0 then return false end
    begin(nil,{{map=map,x=50,y=50,name=name or L("任务区域","Quest area"),zoneOnly=true}})
    routeOwner=owner
    saveNav()
    return true
end
FR.ActiveQuestZone=function()
    local route=activeRoute(); local p=route and route[index]
    if p and p.zoneOnly and type(routeOwner)=="string" then return tonumber(routeOwner:match("^quest:(%d+)$")) end
end
FR.Position = position
FR.StopOwned = function(owner) if owner and owner==routeOwner then stop() end end
SLASH_FOREVERROUTE1 = "/frnav"
SlashCmdList.FOREVERROUTE = function(input)
    if not db then return end
    local cmd,arg = input:match("^%s*(%S*)%s*(.-)%s*$")
    if cmd=="lang" or cmd=="language" then
        arg=arg:lower()
        if arg=="zh" or arg=="en" or arg=="auto" then
            db.language=arg
            applyPanelState()
            tell(L("语言已保存。输入 /reload 更新全部面板。","Language saved. Use /reload to refresh all panels."))
        else
            tell("/frnav lang zh | en | auto  ·  "..(db.language or "auto").." · "..clientLocale())
        end
        return
    elseif cmd=="feedback" or cmd=="rate" then
        local url="https://github.com/C10ud8/ForeverRoute/issues/new?template="..L("zh","en")..".yml"
        if not FR.feedbackBox then
            local box=CreateFrame("EditBox","ForeverRouteFeedback",UIParent,"InputBoxTemplate")
            box:SetSize(590,32)
            box:SetPoint("CENTER",UIParent,"CENTER",0,80)
            box:SetAutoFocus(false)
            box:SetScript("OnEscapePressed",function(self) self:ClearFocus(); self:Hide() end)
            box:SetScript("OnEnterPressed",function(self) self:ClearFocus(); self:Hide() end)
            FR.feedbackBox=box
        end
        local box=FR.feedbackBox
        box:SetText(url)
        box:Show()
        box:SetFocus()
        box:HighlightText()
        tell(L("Ctrl+C 复制评价链接，Esc 关闭。GitHub 留言公开，请勿附上个人信息。","Ctrl+C copies the feedback link. Esc closes it. GitHub posts are public. Omit private information."))
        return
    end
    if cmd=="report" then
        local m,x,y=position()
        local route=activeRoute()
        local p=route and route[index]
        local c=roadCache
        local phase=(c and (c.job and "planning" or c.error and "planner-error" or c.steps and (c.steps.corridor and "known-entrance" or c.steps.grid and ("walk"..(c.steps.detail or "?")) or "road") or "no-path")) or "idle"
        local here=m and ("%d:%.2f,%.2f"):format(m,x,y) or "?"
        local target=p and ("%d:%.2f,%.2f"):format(p.map,p.x,p.y) or "?"
        local leg=c and ("%d:%.2f,%.2f"):format(c.map,c.gx,c.gy) or "?"
        local count=c and c.steps and ("%d/%d"):format(c.index,#c.steps) or "-"
        tell((L("FR 0.10.51 | 任务 %s | 起点 %s | 目标 %s | 当前一段 %s | %s %s","FR 0.10.51 | Quest %s | Start %s | Goal %s | Leg %s | %s %s")):format(
            p and p.questID and tostring(p.questID) or "-",here,target,leg,phase,count))
        if m and FR.RoadDiagnostic then tell(FR.RoadDiagnostic(m,x,y)) end
        tell((L("小地图 %d 段 | %s | 目标来源 %s%s","Minimap %d segments | %s | Source %s%s")):format(
            shownLines,(p and not p.waitForTurnIn and insideQuestArea) and "inside-quest-area" or (shownLines==0 and not(c and c.steps) and "no-route-to-draw" or mapDraw),
            p and p.source or "-",p and p.waitForTurnIn and L(" | 交付"," | Turn-in") or ""))
        if c and c.steps and c.steps.roadRefined then tell((L("主路细化新增 %d 个路线点","Added %d verified road points")):format(c.steps.roadRefined)) end
    elseif (cmd == "dungeon" or cmd == "d") and FR.Dungeon then
        FR.Dungeon(arg)
    elseif (cmd == "quest" or cmd == "q" or cmd == "next") and FR.Quest then
        FR.Quest(cmd == "next" and "next" or arg)
    elseif cmd == "autosort" and FR.AutoSort then
        FR.AutoSort(arg)
    elseif cmd == "status" and FR.Status then
        FR.Status()
    elseif cmd == "chat" and FR.Chat then
        FR.Chat(arg)
    elseif cmd == "route" and arg ~= "" then
        stop()
        db.current = arg
        db.routes[arg] = db.routes[arg] or {}
        tell(L("已选路线：","Selected route · ") .. arg)
    elseif cmd == "add" or cmd == "here" then
        local map,x,y = position()
        if not map then tell(L("当前地图没有可读坐标。","Map coordinates unavailable.")); return end
        if cmd == "add" then
            local a,b,rest = arg:match("^(%S+)%s+(%S+)%s*(.*)$")
            x,y,arg = tonumber(a),tonumber(b),rest
            if not x or not y or not (x >= 0 and x <= 100 and y >= 0 and y <= 100) then
                tell(L("用法：/frnav add 45.2 63.7 山口（使用当前地图）","Usage /frnav add 45.2 63.7 Pass")); return
            end
        end
        local route = db.routes[db.current] or {}
        db.routes[db.current] = route
        local name = arg ~= "" and arg or ("路标 " .. (#route+1))
        route[#route+1] = {map=map, x=x, y=y, name=name}
        tell((L("已添加：%s (%.1f, %.1f)","Added %s (%.1f, %.1f)")):format(name,x,y))
    elseif cmd == "start" then
        begin(db.current)
    elseif cmd == "go" and arg ~= "" then
        if db.routes[arg] then
            db.current = arg
            begin(arg)
        else
            local a,b,name = arg:match("^(%S+)%s+(%S+)%s*(.*)$")
            local x,y = tonumber(a),tonumber(b)
            local m = position()
            if m and x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
                begin(nil, {{map=m,x=x,y=y,name=name ~= "" and name or "目的地"}})
            else
                tell(L("用法：/frnav go 路线名 或 /frnav go 45.2 63.7 地点名","Usage /frnav go NAME or /frnav go 45.2 63.7 PLACE"))
            end
        end
    elseif cmd == "routes" then
        local names = {}
        for name,route in pairs(db.routes) do
            if #route > 0 then names[#names+1]=name end
        end
        table.sort(names)
        tell(#names > 0 and (L("已保存路线：","Routes · ") .. table.concat(names,"、")) or L("暂无路线。","No routes saved."))
    elseif cmd == "fly" then
        local route = activeRoute()
        local p = route and route[index]
        if not p then tell(L("请先选择目的地。","Select a destination first.")); return end
        local m,x,y = position()
        if m and m~=p.map then tell(travelText(m,x,y,p,nil,false))
        elseif p.zoneOnly then tell(L("只知道目标地图，不猜具体落点。","Only the map is known. Exact location unavailable."))
        else tell(flightAdvice(p,m,x,y) or L("没有读到能推荐的航点，请以游戏飞行地图为准。","No flight point found. Check the flight map.")) end
    elseif cmd == "bundle" then
        tell(FR.ToggleBundle() and L("顺路任务：开","Bundle on") or L("顺路任务：关（只指路到所选任务）","Bundle off"))
    elseif cmd == "skip" then
        local route=activeRoute()
        if route and route[index] then advance(route,route[index],true) else tell(L("没有正在导航的路标。","No active waypoint.")) end
    elseif cmd == "corner" and arg ~= "" then
        local m,x,y=position()
        if not m then tell(L("当前坐标不可读，无法记路口。","Cannot save a junction without coordinates.")); return end
        if db.corners[arg] then tell(L("这个路口名已存在；取个新名字，不覆盖旧坐标。","Junction name in use. Choose another.")); return end
        db.corners[arg]={map=m,x=x,y=y,name=L("路口：","Junction · ")..arg,corner=arg}
        tell((L("已记路口：%s（%.1f, %.1f）","Saved junction %s (%.1f, %.1f)")):format(arg,x,y))
    elseif cmd == "corners" then
        local names={}
        for name in pairs(db.corners) do names[#names+1]=name end
        table.sort(names)
        tell(#names>0 and (L("已记路口：","Junctions · ")..table.concat(names,"、",1,math.min(20,#names))) or L("还没标过路口。","No saved junctions."))
    elseif cmd == "via" and arg ~= "" then
        local m=position()
        local corner=db.corners[arg]
        local route=activeRoute()
        local p=route and route[index]
        if not p then tell(L("先选一个任务或路线，再插入经由路口。","Select a quest or route first.")); return end
        if not corner or corner.map~=m then tell(L("这个路口没记录，或不在当前地图。","Unknown junction or wrong map.")); return end
        if p.corner==arg then tell(L("已经在前往这个路口。","Already heading to this junction.")); return end
        local reroute={corner}
        for i=index,#route do reroute[#reroute+1]=route[i] end
        local owner=routeOwner
        begin(nil,reroute)
        routeOwner=owner
        saveNav()
        tell(L("先走 ","Go to ")..corner.name..L("，再接回原路线。"," then resume the route."))
    elseif cmd == "stop" then
        stop()
    elseif cmd == "undo" then
        local route = db.routes[db.current]
        if not route or #route == 0 then tell(L("没有可撤销的路标。","No waypoint to undo.")); return end
        stop()
        local p = table.remove(route)
        tell(L("已移除最后一个路标：","Removed last waypoint · ") .. p.name)
    elseif cmd == "list" then
        for i,p in ipairs(db.routes[db.current] or {}) do
            tell(("%d. %s (%.1f, %.1f)"):format(i,p.name,p.x,p.y))
        end
        tell(L("当前路线：","Route · ") .. db.current)
    else
        tell(L("/frnav route 路线名 | here 路标名 | add X Y 路标名 | start | go | routes | fly | stop | list | undo | dungeon | chat | quest | next | bundle | corner | via | skip | status | lang zh/en/auto | feedback","/frnav route NAME | here NAME | add X Y NAME | start | go | routes | fly | stop | list | undo | dungeon | chat | quest | next | bundle | corner | via | skip | status | lang zh/en/auto | feedback"))
    end
end
