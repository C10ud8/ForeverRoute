local _, FR = ...
local L=FR.Text or function(zh) return zh end
local function backend()
    local b = _G.ForeverDungeonRoutes
    if type(b) == "table" and b.db and type(b.Dungeons) == "table" then return b end
end
local function safe(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local function call(object, method, ...)
    if type(object) ~= "table" or type(object[method]) ~= "function" then return end
    local ok, a, b, c = pcall(object[method], object, ...)
    if ok then return safe(a),safe(b),safe(c) end
end
local hordeIntro = {ragefire=true, wailingcaverns=true, shadowfangkeep=true}
local function displayName(d)
    if d.nameCN and d.nameCN ~= d.name then return d.nameCN .. "  /  " .. (d.name or d.key) end
    return d.name or d.key
end
local function collect(list, query, level, suggested)
    local out = {}
    query = string.lower(query or "")
    for _,d in ipairs(list) do
        local lo, hi = d.levels and d.levels[1], d.levels and d.levels[2]
        local gap = level and lo and hi and math.max(lo-level, level-hi, 0) or 100
        local cityDetour = d.instanceID == 34 or d.instanceID == 36
        local match = string.lower(displayName(d) .. " " .. d.key):find(query, 1, true)
        if match and (not suggested or (not cityDetour and not d.raid and gap <= 3)) then
            out[#out+1] = {data=d,gap=gap,rank=hordeIntro[d.key] and 0 or 1}
        end
    end
    table.sort(out,function(a,b)
        if not not a.data.raid ~= not not b.data.raid then return not a.data.raid end
        if a.gap ~= b.gap then return a.gap < b.gap end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return (a.data.name or a.data.key) < (b.data.name or b.data.key)
    end)
    return out
end
local MAX = 7
local page, recommended, selected, choices = 1, false, nil, {}
local panel, search, header, info, rows, mode, pager
local paint
local function map(key)
    local b = backend()
    if not b then return FR.Say(L("请先安装并启用 Forever Dungeon Routes。","Enable Forever Dungeon Routes first.")) end
    if not b.Window or type(b.Window.Open) ~= "function" then
        return FR.Say(L("请用 /fdr 打开副本地图，在顶部选副本。","Open /fdr and choose a dungeon at the top."))
    end
    local ok = pcall(b.Window.Open,b.Window,key)
    if not ok then FR.Say(L("地图接口不可用。请用 /fdr 手动打开。","Map unavailable. Open /fdr manually.")); return end
    panel:Hide()
end
local function entrance(key)
    local b=backend()
    if not b or not key then return end
    local e=call(b,"GetEntrance",key)
    local d=call(b,"GetDungeon",key)
    if not d or type(e)~="table" or type(e.map)~="number" or type(e.x)~="number" or type(e.y)~="number" then return end
    return {map=e.map,x=e.x*100,y=e.y*100,name=(call(b,"GetKeyName",key) or key)..L(" 入口"," entrance"),
        dungeonKey=key,dungeonInstance=d.instanceID}
end
local function go(key)
    local p=entrance(key)
    if not p then return FR.Say(L("没有可用的副本入口坐标。","Entrance coordinates unavailable.")) end
    if not FR.BeginEntrance(p) then return end
    panel:Hide()
end

FR.DungeonEntranceForQuest=function(id,objectiveMap)
    local b=backend()
    if not b or type(b.QuestData)~="table" then return end
    local candidates,exact={},{}
    for key,quests in pairs(b.QuestData) do
        if type(quests)=="table" and type(quests[id])=="table" then
            local p=entrance(key)
            if p then
                candidates[#candidates+1]=p
                local d=call(b,"GetDungeon",key)
                for _,floor in ipairs(d.floors or {}) do
                    if floor==objectiveMap then exact[#exact+1]=p; break end
                end
            end
        end
    end
    if #exact==1 then return exact[1] end
    if #candidates==1 then return candidates[1] end
end

local function instance()
    if type(IsInInstance)~="function" then return end
    local ok,inside,kind=pcall(IsInInstance)
    if not ok or safe(inside)~=true then return end
    kind=safe(kind)
    if kind=="party" or kind=="raid" then
        local _,_,id=call(backend(),"CurrentInstance")
        if type(id)~="number" and type(GetInstanceInfo)=="function" then
            local okInfo,_,_,_,_,_,_,_,value=pcall(GetInstanceInfo)
            id=okInfo and safe(value) or nil
        end
        return true,id
    end
end
FR.IsInsideDungeon=instance

-- Only open our compact map after positive instance identification. Closing a
-- user-opened or enlarged map is not part of the automatic handoff.
local wasInside,attempted,owned
local auto=CreateFrame("Frame","ForeverRouteDungeonHandoff")
local function sync()
    local inside,id=instance()
    local b=backend()
    local w=b and b.Window
    if inside then
        if FR.DungeonBoundary then FR.DungeonBoundary(true,id) end
        if not wasInside and panel then panel:Hide() end
        wasInside=true
        local key=b and safe(b.currentKey)
        local d=type(key)=="string" and call(b,"GetDungeon",key)
        if not d or type(id)~="number" or d.instanceID~=id or not w or attempted==id then return end
        local shown=call(w,"IsShown")
        if shown==false and type(w.OpenMini)=="function" then
            local ok=pcall(w.OpenMini,w,key)
            if ok and call(w,"IsMini")==true then owned=id; attempted=id end
        elseif shown==true then attempted=id end
    elseif wasInside then
        if owned and w and call(w,"IsMini")==true then call(w,"CloseMini") end
        wasInside,owned,attempted=nil,nil,nil
        if FR.DungeonBoundary then FR.DungeonBoundary(false) end
    end
end
for _,event in ipairs({"PLAYER_ENTERING_WORLD","ZONE_CHANGED_NEW_AREA","PLAYER_DIFFICULTY_CHANGED"}) do auto:RegisterEvent(event) end
auto:SetScript("OnEvent",function()
    sync()
    -- The game and the map add-on can populate the instance ID at different times.
    if C_Timer and C_Timer.After then
        C_Timer.After(.5,sync)
        C_Timer.After(2.5,sync)
    end
end)

local function progress(b)
    local key = safe(b.currentKey)
    if not key then return L("进本后会显示当前房间和下一站（游戏提供时）。","Enter the instance for room and route details when available.") end
    local room = GetSubZoneText and safe(GetSubZoneText()) or nil
    local current = call(b,"GetKeyName",key) or key
    local route = call(b,"GetActiveRoute",key)
    local i = route and call(b,"GetNextStopIndex",key,route)
    local stop = i and route.stops and route.stops[i]
    local nextName = stop and (call(b,"GetStopName",stop) or stop.name)
    local summary = (L("当前：%s%s","Current · %s%s")):format(current,(room and room~="") and " · "..room or "")
    if nextName then return summary..L("\n下一站：","\nNext · ")..nextName end
    return summary..L("\n无可显示的下一站，可打开地图确认本次进度。","\nNo next stop. Check the map for progress.")
end
local function button(parent, title, w, x, y, fn)
    local b = CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(w,25); b:SetPoint("TOPLEFT",parent,"TOPLEFT",x,y); b:SetText(title)
    b:SetScript("OnClick",fn)
    return b
end
local function build()
    if panel then return end
    panel = CreateFrame("Frame","ForeverRouteDungeonPanel",UIParent,"BackdropTemplate")
    panel:SetSize(552,415); panel:SetPoint("CENTER"); panel:SetFrameStrata("DIALOG")
    panel:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    panel:SetBackdropColor(.07,.08,.12,.98); panel:SetBackdropBorderColor(.73,.40,.21,1)
    panel:SetMovable(true); panel:EnableMouse(true); panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart",function(self) self:StartMoving() end)
    panel:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    panel:SetClampedToScreen(true)
    if UISpecialFrames then table.insert(UISpecialFrames,"ForeverRouteDungeonPanel") end
    header = panel:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    header:SetPoint("TOPLEFT",17,-17)
    info = panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    info:SetPoint("BOTTOMLEFT",16,55); info:SetWidth(516); info:SetJustifyH("LEFT")
    search = CreateFrame("EditBox",nil,panel,"InputBoxTemplate")
    search:SetSize(270,28); search:SetPoint("TOPLEFT",20,-49)
    search:SetAutoFocus(false); search:SetMaxLetters(80)
    search:SetScript("OnTextChanged",function() page,selected=1,nil; paint() end)
    search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    mode = button(panel,L("全部 / 按等级","All / By level"),124,308,-50,function()
        recommended=not recommended; page,selected=1,nil; paint()
    end)
    button(panel,L("关闭","Close"),70,464,-12,function() panel:Hide() end)
    rows={}
    for i=1,MAX do
        local row=i
        rows[i]=button(panel,"",515,17,-87-(i-1)*28,function()
            local entry=choices[(page-1)*MAX+row]
            if entry then selected=entry.data.key; paint() end
        end)
    end
    pager = panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    pager:SetPoint("BOTTOM",panel,"BOTTOM",0,101)
    button(panel,L("上一页","Back"),78,17,-286,function() page=math.max(1,page-1); paint() end)
    button(panel,L("下一页","Next"),78,454,-286,function() page=math.min(math.max(1,math.ceil(#choices/MAX)),page+1); paint() end)
    button(panel,L("当前副本","Current"),103,17,-371,function() 
        local b=backend(); if b and b.currentKey then map(b.currentKey) else FR.Say(L("当前不在已识别的副本里。","No recognized instance.")) end
    end)
    button(panel,L("打开路线","Open route"),103,130,-371,function()
        if selected then map(selected) else FR.Say(L("先选一个副本。","Select a dungeon first.")) end
    end)
    button(panel,L("导航到入口","Entrance"),111,243,-371,function() go(selected) end)
    button(panel,L("双语喊话","Phrases"),96,364,-371,function() if FR.Chat then FR.Chat("") end end)
    local t=0
    panel:SetScript("OnUpdate",function(_,dt)
        t=t+dt; if t<1 then return end; t=0
        local b=backend(); if b then info:SetText(progress(b)) end
    end)
    panel:Hide()
end
paint = function()
    local b=backend()
    local level = UnitLevel and safe(UnitLevel("player")) or nil
    if type(level)~="number" or level<=0 then level=nil end
    header:SetText((L("部落副本导航%s","Horde dungeons%s")):format(level and ("  ·  Lv."..level) or ""))
    mode:SetText(recommended and L("按等级推荐","By level") or L("全部副本","All dungeons"))
    choices = b and collect(b.Dungeons,search:GetText(),level,recommended and level~=nil) or {}
    local pages=math.max(1,math.ceil(#choices/MAX))
    page=math.min(page,pages)
    pager:SetText((L("%d / %d  ·  %d 个结果","%d / %d · %d results")):format(page,pages,#choices))
    for i=1,MAX do
        local item=choices[(page-1)*MAX+i]
        local row=rows[i]
        if item then
            local d=item.data
            local span=d.levels and ("  Lv."..d.levels[1].."–"..d.levels[2]) or ""
            local flag=d.raid and L("[团本] ","[Raid] ") or ""
            row:SetText((d.key==selected and "› " or "")..flag..displayName(d)..span); row:Show()
        else row:Hide() end
    end
    info:SetText(b and progress(b) or L("请先安装并启用 Forever Dungeon Routes。\n副本地图、路线和首领数据由它提供。","Enable Forever Dungeon Routes for dungeon maps, routes and boss data."))
end
FR.Dungeon = function(query)
    build()
    local b=backend()
    selected=b and b.currentKey or nil
    if query and query~="" then search:SetText(query); page=1 end
    paint(); panel:Show()
end
