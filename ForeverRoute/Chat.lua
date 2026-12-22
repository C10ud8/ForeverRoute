local _, FR = ...
local L=FR.Text or function(zh) return zh end
-- Label, draft, search terms. Drafts are never sent by the addon.
local phrases = {
    {"第一次打，麻烦带下路","First time here. Mind leading?","新手 第一次打这个本 newbie first time"},
    {"我迷路了，能带下路吗","I'm lost. Can you show me the way?","请带路 lead way"},
    {"等我一下","Hold up a sec.","等等 等一下 wait one sec"},
    {"先别开怪","Hold up, don't pull yet.","先别拉 别开 别拉 wait pull"},
    {"我没蓝了，喝口水","OOM, let me drink.","我没蓝了 等我回蓝 回蓝 喝水 mana oom"},
    {"等奶回蓝","Give the healer a sec to drink.","等治疗回蓝 奶妈 healer mana"},
    {"拉到拐角卡视野","Pull them around the corner for LoS.","卡视角 los corner"},
    {"下个读条谁能断","Can someone kick the next cast?","帮忙打断 kick interrupt"},
    {"先打骷髅","Skull first.","标记 集火 skull"},
    {"这波跳过","Let's skip this pack.","跳怪 跳过 skip pack"},
    {"这波能跳吗","Can we skip this pack?","跳怪 skip"},
    {"这个 Boss 要注意什么","Anything I should watch out for?","机制 怎么打 boss mechanics"},
    {"我还要做这里的任务","Mind stopping for my quest?","副本任务 quest"},
    {"我掉队了，等等我","I'm a bit behind. Wait up!","我掉队了 等我 behind"},
    {"我去修下装备","Gonna repair real quick.","修理 装备快坏了 repair"},
    {"别释放，我来救你","Don't release, I'll rez you.","复活 rez release"},
    {"先别释放","Don't release yet.","别跑尸 别放灵魂 don't release"},
    {"放了跑尸吧","Let's release and run back.","释放 跑尸 run back"},
    {"这趟辛苦了，谢谢大家","Thanks for the run!","谢谢 gg thx ty"},
    {"稍等，我马上回来","BRB, one sec.","暂离 brb afk"},
    {"我回来了","Back!","回来了 back"},
    {"我好了，可以开了","Ready, go ahead and pull.","准备好了 开怪 rdy ready"},
    {"等人齐再开","Let's wait for everyone before we pull.","等人 别开怪"},
    {"我断下一个","I've got next kick.","打断 我来打断 kick interrupt"},
    {"我打断还没好","My kick's on CD.","打断 冷却 cd kick"},
    {"拉回来打","Pull them back here.","拉回来 pull back"},
    {"别打羊","Don't break sheep.","变羊 控制 cc sheep"},
    {"我引到怪了","I pulled extra, sorry!","引怪 add aggro"},
    {"往我这里集合","Stack on me.","集合 站一起 stack"},
    {"分散站","Spread out.","分散 spread"},
    {"能组我吗","Can I get an invite?","求组 组我 能拉我一下吗 拉我 inv invite"},
    {"还能加一个吗","Got room for one more?","还有位置吗 缺人 进组 spot"},
    {"还差一个奶","Just need a healer.","缺治疗 奶妈 lfm healer"},
    {"还缺个坦克","Just need a tank.","缺坦 缺T lfm tank"},
    {"我能奶","I can heal.","治疗 heal"},
    {"我能扛怪","I can tank.","我能坦 我能扛 tank"},
    {"我在门口","I'm at the entrance.","副本门口 entrance"},
    {"我在路上","On my way!","马上到 omw"},
    {"能拉我过去吗","Can I get a summon?","求拉 能拉我一下吗 拉我 召唤 summon"},
    {"我跑过去，不用拉","I'll run there. No summon needed.","不用拉 不用拉我 我不需要拉 跑过去"},
    {"能再来一次吗","Up for another run?","再刷一次 again"},
    {"这把打完我就走","Last run for me.","最后一把 last run"},
    {"这个我能需求吗","Mind if I roll need on this?","需求 need roll"},
    {"我不要，你拿吧","I'll pass. It's yours.","放弃 pass"},
    {"这个多少钱一个","How much each?","单价 多少钱 price each"},
    {"能便宜点吗","Any chance you'd take a little less?","还价 便宜"},
    {"我在银行门口等你","I'll meet you outside the bank.","银行 交易 bank"},
    {"能共享下任务吗","Can you share the quest?","共享任务 分享 share quest"},
    {"我去交任务","Turning in my quest real quick.","交任务 turn in"},
    {"我去接任务","Let me grab the quest first.","接任务 grab quest"},
    {"还没准备好","Not ready yet.","没好 等一下 not ready"},
    {"这波我来拉","I'll pull this pack.","我来开 pull"},
    {"我要下线了","Gotta log off. Thanks, all!","我得下了 下线 log off"},
    {"你算任务进度了吗","Did you get credit?","任务没算 进度 credit"},
    {"我没算任务进度","I didn't get credit.","任务没算 进度 credit"},
    {"任务物品没掉","The quest item didn't drop.","没出任务物品 任务掉落"},
    {"我还没进本","I'm not inside yet.","还没进本 进本"},
    {"你断下一个","You take the next interrupt.","打断 kick interrupt"},
    {"这次我断不了","I can't interrupt this one.","我断不了 打断 interrupt"},
    {"有人需要拉吗","Anyone need a summon?","召唤 summon"},
    {"不用组我，谢谢","No invite needed, thanks!","不用拉我 我不需要拉 不用组我"},
    {"我已经有队了","I'm already in a group.","我已经进组了 有队"},
    {"抱歉，我的锅","My bad!","不好意思 sorry mb"},
    {"没事，慢慢来","No worries, take your time.","没关系 np no rush"},
}

-- Additional whole expressions for the optional zhCN pack. Keep ambiguous
-- fragments (e.g. 拉我 may mean invite or summon) out of automatic translation.
local outgoing={
    ["能组我一下吗"]="can I get an invite",["组我一下"]="invite me, please",
    ["我还在路上"]="I'm still on my way",["稍等我一下"]="give me a sec",
    ["我还没进本"]="I'm not inside yet",["我不知道路"]="I don't know the way",
    ["我去修一下"]="I'll go repair",["我断不了"]="I can't interrupt",
    ["你断下一个"]="you take the next interrupt",["别引怪了"]="stop pulling",
    ["我没拿到"]="I didn't get it",["任务没完成"]="my quest isn't done",
    ["没出任务物品"]="the quest item didn't drop",["能再打一次吗"]="can we run it again",
    ["下次再一起玩"]="let's play again sometime",["等我两分钟"]="give me two minutes",
    ["我玩治疗"]="I play a healer",["任务没算"]="I didn't get credit",
    ["我没算进度"]="I didn't get credit",["我没做完"]="I'm not done yet",
    ["我已经进组了"]="I'm already in a group",["我进不去"]="I can't get in",
    ["等人齐再开"]="wait for everyone before pulling",["还没准备好"]="not ready yet",
    ["我还没到"]="I'm not there yet",["我在副本门口"]="I'm by the entrance",
    ["能等我一下吗"]="can you wait for me",["能帮我一下吗"]="can you give me a hand",
    ["这波我来拉"]="I'll pull this pack",["我去引怪"]="I'll pull",
    ["我需要回蓝"]="I need to drink",["别打醒羊"]="don't break sheep",
    ["下一个我断"]="I've got next kick",["我没打断"]="I don't have an interrupt",
    ["我去交任务"]="turning in my quest",["我去接任务"]="grabbing the quest",
    ["我任务做完了"]="I'm done with the quest",["能共享任务吗"]="can you share the quest",
    ["再来一把吗"]="up for another run",["我得下了"]="I gotta log off",
    ["我掉队了"]="I'm a bit behind",["先别开怪"]="don't pull yet",
    ["先别拉怪"]="don't pull yet",["等我回蓝"]="let me drink",
    ["等奶回蓝"]="let the healer drink",["等治疗回蓝"]="let the healer drink",
    ["我去修下装备"]="I'll go repair",["我去修装备"]="I'll go repair",
    ["我来打断"]="I'll kick",["我断下一个"]="I've got next kick",
    ["我打断还没好"]="my kick's on CD",["我在门口"]="I'm at the entrance",
    ["先别释放"]="don't release yet",["先别跑尸"]="don't run back yet",
    ["我来救你"]="I've got you",["我来复活你"]="I'll rez you",
    ["这波能跳吗"]="can we skip this pack",["这波跳过"]="skip this pack",
    ["我第一次打"]="it's my first time running",["拉回来打"]="pull them back here",
    ["我能奶"]="I can heal",["我能坦"]="I can tank",["还差一个奶"]="just need a healer",
    ["还差一个坦"]="just need a tank",["能组我吗"]="can I get an invite",
    ["能拉我过去吗"]="can I get a summon",["我引到怪了"]="I pulled extra",
    ["别打羊"]="don't break sheep",["这把打完我走"]="last run for me",
    ["我快到了"]="almost there",["不用等我"]="don't wait for me",
    ["我马上回来"]="be right back",["我在跑尸"]="running back",
    ["我卡住了"]="I'm stuck",["这个多少钱"]="how much for this",
    ["多少钱一个"]="how much each",["能便宜点吗"]="can you go a bit lower",
}
local incoming={
    ["are you still looking"]="还缺人吗",["are you full"]="你们满员了吗",
    ["are we good to go"]="大家都准备好了吗",["let him drink"]="等他回蓝",
    ["let her drink"]="等她回蓝",["kick is on cooldown"]="打断还没好",
    ["i got next"]="下个我来",["i can rez"]="我能复活",
    ["run it back"]="再来一把",["can you share it"]="能分享一下吗",
    ["did you get credit"]="你算进度了吗",["i didn't get credit"]="我没算进度",
    ["i need that for a quest"]="我做任务要用这个",["anyone need a summon"]="有人需要拉吗",
    ["pass on this"]="这个点放弃",["i'll pass on this"]="这个我放弃",
    ["any room left"]="还有位置吗",["i'm still on my way"]="我还在路上",
    ["i can't get in"]="我进不去",["can we run it again"]="能再打一趟吗",
    ["wait for everyone"]="等人齐",["i need to drink"]="我得回下蓝",
    ["out of mana"]="没蓝了",["healer needs mana"]="奶要回蓝",
    ["i'll pull"]="我来开怪",["i got next interrupt"]="下一个我断",
    ["can you share the quest"]="能共享一下任务吗",["share the quest"]="共享一下任务",
    ["anyone need this"]="有人要这个吗",["mind if i need"]="我能点需求吗",
    ["one more run"]="再打一趟",["on my way"]="我在路上",
    ["i'm running back"]="我在跑尸",["i'm stuck"]="我卡住了",
    ["can you summon me"]="能拉我过去吗",["can you invite me"]="能组我吗",
    ["i need repairs"]="我得修下装备",["i'll be right back"]="我马上回来",
    ["pull them back"]="把怪拉回来",["pull back here"]="拉回这里打",
    ["my kick is down"]="我打断还没好",["my kick's on cd"]="我打断还在冷却",
    ["i got next kick"]="下一个我断",["i've got next kick"]="下一个我断",
    ["kick next cast"]="打断下一次读条",["don't pull yet"]="先别开怪",
    ["dont pull yet"]="先别开怪",["can i get a summon"]="能拉我过去吗",
    ["can i get an invite"]="能组我吗",["need one more healer"]="还差一个奶",
    ["need one more tank"]="还差一个坦克",["skip this pack"]="跳过这波怪",
    ["can we skip this pack"]="这波能跳吗",["can you tank"]="你能坦吗",
    ["can you heal"]="你能奶吗",["i can heal"]="我能奶",["i can tank"]="我能坦",
    ["how much each"]="多少钱一个",["i pulled extra"]="我多引了一波怪",
    ["don't break sheep"]="别打醒羊",["dont break sheep"]="别打醒羊",
    ["i'm at the entrance"]="我在门口",["i'm a bit behind"]="我掉队了",
    ["last run for me"]="这把打完我就走",["thanks for the run"]="谢啦，辛苦了",
    ["let the healer drink"]="等奶回蓝",["give me a sec"]="稍等我一下",
    ["i'll rez you"]="我来复活你",["no summon needed"]="不用拉我",
}
local function supplement()
    local data=ChatTranslator and ChatTranslator.Data
    if type(data)~="table" or type(data.Get)~="function" then return end
    local D=data.Get("zhCN")
    if type(D)~="table" or type(D.phrases)~="table" or type(D.enPhrases)~="table" then return end
    for k,v in pairs(outgoing) do
        if not D.phrases[k] and not (D.slang and D.slang[k]) then D.phrases[k]=v end
    end
    for k,v in pairs(incoming) do
        if not D.enPhrases[k] and not (D.enSlang and D.enSlang[k]) then D.enPhrases[k]=v end
    end
end
supplement()
local loader=CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent",function(_,_,name)
    if name=="ChatTranslator_zhCN" then supplement() end
end)

local function normalize(s)
    return (s:lower():gsub("。"," "):gsub("？"," "):gsub("！"," "):gsub("，"," "):gsub("[%p%s]+"," "):gsub("^ +",""):gsub(" +$",""))
end
-- Keep the normal list short. If no curated line is an exact match,
-- also accept complete expressions from the bundled translation tables.
-- Only fixed dictionary text may become a draft, never the search input.
local function glossary(text)
    local key=text:lower():gsub("’","'"):gsub("。"," "):gsub("？"," "):gsub("！"," ")
    key=key:gsub("%s+"," "):gsub("^ +",""):gsub("[ .!?]+$","")
    local cn,en=incoming[key],outgoing[key]
    if not cn and not en then return end
    -- Equality to a fixed table key is required before using this spelling.
    if cn then en=key else cn=key end
    en=en:gsub("^%l",string.upper)
    if cn:sub(-#"吗")=="吗" then en=en.."?" end
    return {cn,en}
end
local function search(text)
    local word=normalize(text)
    local exact,other={},{}
    for _,p in ipairs(phrases) do
        local terms=normalize(table.concat(p," "))
        local match=true
        for token in word:gmatch("%S+") do
            -- Short English calls must match words (OOM is not "room", LoS is not "lost").
            if token:match("^[a-z0-9]+$") and #token<=4 then
                if not (" "..terms.." "):find(" "..token.." ",1,true) then match=false; break end
            elseif not terms:find(token,1,true) then match=false; break end
        end
        if match then
            local top=word~="" and (normalize(p[1])==word or normalize(p[2])==word or (" "..normalize(p[3]).." "):find(" "..word.." ",1,true))
            local dst=top and exact or other
            dst[#dst+1]=p
        end
    end
    if #exact==0 and word~="" then
        local p=glossary(text)
        if p then exact[1]=p end
    end
    for _,p in ipairs(other) do exact[#exact+1]=p end
    return exact
end
local panel, query, footer, rows
local results, page = {}, 1
local SIZE=7
local function draft(p)
    if type(ChatFrame_OpenChat) ~= "function" then
        FR.Say(L("复制到小队聊天：","Copy to party chat · ") .. p[2]); return
    end
    local channel=IsInRaid and IsInRaid() and "/raid " or "/p "
    ChatFrame_OpenChat(channel .. p[2])
    panel:Hide()
end
local refresh
local function makeButton(parent,text,w,x,y,fn)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(w,25); b:SetPoint("TOPLEFT",parent,"TOPLEFT",x,y); b:SetText(text)
    b:SetScript("OnClick",fn)
    return b
end
local function build()
    if panel then return end
    panel=CreateFrame("Frame","ForeverRoutePhrasePanel",UIParent,"BackdropTemplate")
    panel:SetSize(610,380); panel:SetPoint("CENTER",UIParent,"CENTER",40,-20)
    panel:SetFrameStrata("DIALOG")
    panel:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    panel:SetBackdropColor(.06,.10,.14,.98); panel:SetBackdropBorderColor(.30,.62,.70,1)
    panel:EnableMouse(true); panel:SetMovable(true); panel:SetClampedToScreen(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart",function(self) self:StartMoving() end)
    panel:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    if UISpecialFrames then table.insert(UISpecialFrames,"ForeverRoutePhrasePanel") end
    local title=panel:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    title:SetPoint("TOPLEFT",16,-17); title:SetText(L("双语副本喊话 · 点击填入，回车发送","Party phrases · Click to draft, Enter to send"))
    makeButton(panel,L("关闭","Close"),70,524,-12,function() panel:Hide() end)
    query=CreateFrame("EditBox",nil,panel,"InputBoxTemplate")
    query:SetSize(315,28); query:SetPoint("TOPLEFT",20,-47)
    query:SetAutoFocus(false); query:SetMaxLetters(80)
    query:SetScript("OnTextChanged",function() page=1; refresh() end)
    query:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    query:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    makeButton(panel,L("翻译设置 /ct","Settings /ct"),122,358,-48,function()
        local t=SlashCmdList
        if t then
            for k,fn in pairs(t) do
                if type(fn)=="function" and (_G["SLASH_"..k.."1"]=="/ct" or _G["SLASH_"..k.."2"]=="/ct") then
                    local ok=pcall(fn,"panel"); if ok then return end
                end
            end
        end
        FR.Say(L("未找到 /ct，请安装并启用 Chat-Translator；常用喊话不依赖它。","/ct unavailable. Chat-Translator is optional for these phrases."))
    end)
    rows={}
    for i=1,SIZE do
        local row=i
        rows[i]=makeButton(panel,"",575,17,-86-(i-1)*28,function()
            local p=results[(page-1)*SIZE+row]; if p then draft(p) end
        end)
    end
    footer=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    footer:SetPoint("BOTTOM",0,67)
    makeButton(panel,L("上一页","Back"),82,17,-284,function() page=math.max(1,page-1); refresh() end)
    makeButton(panel,L("下一页","Next"),82,510,-284,function() page=math.min(math.max(1,math.ceil(#results/SIZE)),page+1); refresh() end)
    local note=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    note:SetPoint("BOTTOMLEFT",17,16); note:SetWidth(570); note:SetJustifyH("LEFT")
    note:SetText(L("可搜缩写或整句，如 OOM、My kick is down。只填入英文草稿。","Search OOM or a full phrase. English drafts only. Press Enter to send."))
    panel:Hide()
end
refresh=function()
    results=search(query:GetText() or "")
    local pages=math.max(1,math.ceil(#results/SIZE))
    page=math.min(page,pages)
    footer:SetText((L("%d / %d · %d 条","%d / %d · %d phrases")):format(page,pages,#results))
    for i=1,SIZE do
        local b=rows[i]
        local p=results[(page-1)*SIZE+i]
        if p then b:SetText(p[1].."  |  "..p[2]); b:Show() else b:Hide() end
    end
end
FR.Chat=function(word)
    build()
    query:SetText(word or "")
    page=1; refresh(); panel:Show()
end
