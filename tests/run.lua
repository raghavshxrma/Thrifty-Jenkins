-- Drives the real addon files against a small fake WoW client. Lua 5.1.
-- ROOT and SNAPSHOT are set by the runner.
local clock,server,gold=1000,1800000000,5000000
local events,chat,printed,mailbox,posted,browse,books,bags={}, {}, {}, {}, {}, {}, {}, {}
local frames={}
local passed,failed=0,0
local function check(name,ok,extra)
    if ok then passed=passed+1 else failed=failed+1;REPORT("FAIL  "..name..(extra~=nil and "  got: "..tostring(extra) or "")) end
end

-- Fake widgets: known state methods work, unknown methods fail the run.
local known={}
for m in ([[SetPoint SetSize SetWidth SetHeight SetJustifyH SetJustifyV SetWordWrap SetAutoFocus EnableMouse EnableMouseWheel
SetMovable SetClampedToScreen RegisterForDrag SetFrameStrata SetToplevel SetBackdrop SetBackdropColor SetBackdropBorderColor
SetAllPoints SetColorTexture SetFontObject SetFading SetMaxLines SetHyperlinksEnabled SetMaxLetters LockHighlight UnlockHighlight
SetNormalFontObject SetHighlightFontObject SetDisabledFontObject SetMultiLine SetMaxBytes SetFrameLevel SetFocus StartMoving StopMovingOrSizing SetTexture SetTexCoord SetOwner SetHyperlink SetPushedTextOffset SetMotionScriptsWhileDisabled SetHitRectInsets
SetNumeric SetTextInsets SetDesaturated SetShadowColor SetBlendMode RegisterForClicks]]):gmatch("%S+") do known[m]=function() end end
local meta={}
local function widget(kind,parent)
    local w={kind=kind,parent=parent,shown=true,script={},text="",enabled=true}
    w.lines={}
    frames[#frames+1]=w
    return setmetatable(w,meta)
end
-- Geometry and colors are kept so the page can be drawn. Text size is approximate.
local function strip(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|H.-|h(.-)|h","%1")) end
known.SetPoint=function(s,...) s.point={...} end
known.ClearAllPoints=function(s) s.point,s.all=nil end
known.SetAllPoints=function(s) s.all=true end
known.SetSize=function(s,w,h) s.w,s.h=w,h end
known.SetWidth=function(s,w) s.w=w end
known.SetHeight=function(s,h) s.h=h end
known.SetJustifyH=function(s,j) s.justify=j end
known.SetWordWrap=function(s,v) s.wrap=v end
known.SetBackdropColor=function(s,r,g,b,a) s.fill={r,g,b,a or 1} end
known.SetColorTexture=known.SetBackdropColor
-- Drawn in one color, halfway between the two.
function CreateColor(r,g,b,a) return {r,g,b,a} end
known.SetGradient=function(s,way,from,to) assert(way=="VERTICAL");s.gradient=(from[4]+to[4])/2;s.fill={to[1],to[2],to[3],s.gradient} end
-- A texture keeps its gradient when it gets another color.
known.SetColorTexture=function(s,r,g,b,a) s.fill={r,g,b,(a or 1)*(s.gradient or 1)} end
known.SetBackdropBorderColor=function(s,r,g,b,a) s.edge={r,g,b,a or 1} end
known.SetTextColor=function(s,r,g,b) s.color={r,g,b} end
known.SetVertexColor=known.SetTextColor
known.SetTexture=function(s,t) s.texture=t end
known.CreateMaskTexture=function(s) return widget("Mask",s) end
known.AddMaskTexture=function(s,m) assert(m.kind=="Mask" and m.texture and m.all);s.round=true end
known.SetFontObject=function(s,f) assert(type(f)=="table" and f.kind=="Font","font object");s.font=f.name end
known.SetNormalFontObject=known.SetFontObject
known.SetDisabledFontObject=function(s,f) assert(type(f)=="table" and f.kind=="Font","font object");s.offFont=f.name end
known.CopyFontObject=function(s,f) assert(type(f)=="table","base font");s.base=f.name end
known.GetFont=function() return "font.ttf",16,"" end
known.SetFont=function(s,file,size,flags) assert(file and size>0 and flags);s.tall=size end
known.SetCheckedTexture=function(s,t) s.checkMark=widget("Texture",s);s.checkMark.texture=t;s.checkMark.layer="CHECKED" end
known.GetCheckedTexture=function(s) return s.checkMark end
known.IsEnabled=function(s) return s.enabled end
known.SetScrollChild=function(s,c) s.child=c end
known.SetVerticalScroll=function(s,v) assert(v>=0 and v<1e6,"scroll "..tostring(v));s.scrolled=v end
known.GetFrameLevel=function() return 1 end
known.GetUnboundedStringWidth=function(s) return #strip(s.text)*6.6 end
known.GetStringHeight=function(s) return math.max(1,math.ceil(#strip(s.text)*6.9/(s.w or 1000)))*13 end
known.CreateLine=function(s,_,layer) local f=widget("Line",s);f.layer=layer;return f end
known.SetStartPoint=function(s,_,_,x,y) s.from={x,y} end
known.SetEndPoint=function(s,_,_,x,y) s.to={x,y} end
known.SetThickness=function() end
known.HasScript=function() return true end
known.HookScript=function(s,k,f) local old=s.script[k];s.script[k]=old and function(...) old(...);f(...) end or f end
known.SetScale=function(s,v) assert(v>0);s.scale=v end
known.GetScale=function(s) return s.scale or 1 end
known.GetEffectiveScale=function(s) return (s.scale or 1)*(s.parent and s.parent:GetEffectiveScale() or 1) end
-- Only for frames placed on UIParent, by the center or from its bottom left corner.
known.GetLeft=function(s) local p=s.point;return p[1]=="CENTER" and UIParent.w/2/s:GetScale()-s.w/2 or p[4] end
known.GetTop=function(s) local p=s.point;return p[1]=="CENTER" and UIParent.h/2/s:GetScale()+s.h/2 or p[5] end
known.GetRect=function(s) return unpack(s.rect or {}) end
known.RegisterEvent=function(s,e) events[e]=events[e] or {};table.insert(events[e],s) end
known.UnregisterEvent=function(s,e) for i,f in ipairs(events[e] or {}) do if f==s then table.remove(events[e],i);break end end end
function GetFramesRegisteredForEvent(e) return unpack(events[e] or {}) end
known.SetScript=function(s,k,f) s.script[k]=f end
known.GetScript=function(s,k) return s.script[k] end
known.SetAlpha=function(s,v) s.alpha=v end
known.CreateFontString=function(s,_,_,font) assert(_G[font] and _G[font].name==font,"no font "..tostring(font));local f=widget("FontString",s);f.font=font;return f end
known.CreateTexture=function(s,_,layer) local f=widget("Texture",s);f.layer=layer;return f end
known.SetText=function(s,t) assert(s.kind~="Button" or s.font,"button text before its font");assert(type(t)=="string" or type(t)=="number" or t==nil,"SetText "..type(t));s.text=t and tostring(t) or "" end
known.GetText=function(s) return s.text end
-- The label of a button, only as far as moving it goes.
known.GetFontString=function(s) return {owner=s,ClearAllPoints=function() end,SetPoint=function(_,side,x) if side=="CENTER" then s.shift=x else s.inset=x end end,SetJustifyH=function(_,j) s.justify=j end} end
known.Show=function(s) if not s.shown then s.shown=true;if s.script.OnShow then s.script.OnShow(s) end end end
known.Hide=function(s) if s.shown then s.shown=false;if s.script.OnHide then s.script.OnHide(s) end end end
known.SetShown=function(s,v) if v then s:Show() else s:Hide() end end
known.IsShown=function(s) return s.shown end
known.IsVisible=function(s) while s do if not s.shown then return false end;s=s.parent end;return true end
known.SetEnabled=function(s,v) assert(type(v)=="boolean","SetEnabled "..type(v))
    if s.enabled==v then return end
    s.enabled=v;local f=s.script[v and "OnEnable" or "OnDisable"];if f then f(s) end end
known.SetFocus=function(s) for _,f in ipairs(frames) do if f~=s and f.focus then f:ClearFocus() end end;s.focus=true;s.selected=true end
known.HighlightText=function(s,a,b) s.selected=not (a==0 and b==0) end
known.SetCursorPosition=function(s,n) s.cursor=n end
known.SetMaxLetters=function(s,n) s.max=n end
known.GetMaxLetters=function(s) return s.max end
known.GetNumLetters=function(s) return #s.text end
known.Insert=function(s,t) if s.selected then s.text,s.cursor,s.selected="",0,false end
    local c=s.cursor or #s.text;s.text=s.text:sub(1,c)..t..s.text:sub(c+1);s.cursor=c+#t end
known.HasFocus=function(s) return s.focus end
known.ClearFocus=function(s) if s.focus then s.focus=nil;if s.script.OnEditFocusLost then s.script.OnEditFocusLost(s) end end end
known.SetChecked=function(s,v) s.checked=v end
known.GetChecked=function(s) return s.checked end
known.Clear=function(s) s.lines={} end
known.AddMessage=function(s,t) table.insert(s.lines,t) end
known.AddLine=function(s,t) assert(type(t)=="string");table.insert(s.lines,t) end
meta.__index=function(w,k) if known[k] then return known[k] end if type(k)=="string" and k:match("^%u") then error("Unknown widget method "..k,2) end end
UIParent=widget("Frame");GameTooltip=widget("Tooltip")
UIParent.w,UIParent.h=1000,700
known.GetRight=function(s) return s.right end
known.GetWidth=function(s) return s.w end
known.GetHeight=function(s) return s.h end
local cursorX,cursorY=300,500
function GetCursorPosition() return cursorX,cursorY end
function CreateFrame(kind,_,parent) return widget(kind,parent) end
UISpecialFrames,SlashCmdList={}, {}
function CreateFont(name) local f=widget("Font");f.name=name;_G[name]=f;return f end
for _,name in ipairs({"GameFontHighlight","GameFontHighlightSmall","GameFontHighlightLarge"}) do CreateFont(name) end
RAID_CLASS_COLORS={PRIEST={r=1,g=1,b=1},SHAMAN={r=0,g=.44,b=.87}}
local class="SHAMAN"
function UnitClass() return "x",class end
function print(t) printed[#printed+1]=t end
date,time=os.date,os.time
AUCTION_EXPIRED_MAIL_SUBJECT="Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT="Auction cancelled: %s"

local function fire(e,...) for _,f in ipairs(events[e] or {}) do f.script.OnEvent(f,e,...) end end
local function step(seconds)
    for _=1,math.floor(seconds*10+.5) do
        clock=clock+.1;server=server+.1
        for i=1,#frames do local f=frames[i];if f.script.OnUpdate and f.shown then f.script.OnUpdate(f,.11) end end
    end
end
local function click(label)
    for _,f in ipairs(frames) do if f.kind=="Button" and f.text==label and f:IsVisible() and f.enabled then f.script.OnClick(f);step(.2);return true end end
    for _,f in ipairs(frames) do
        if f.kind=="Button" and f:IsVisible() and f.enabled and type(f.text)=="string" and f.text:find(label,1,true) then f.script.OnClick(f);step(.2);return true end
        if f.kind=="FontString" and f.parent.kind=="Button" and f:IsVisible() and f.text:find(label,1,true) then f.parent.script.OnClick(f.parent);step(.2);return true end
    end
    -- Round buttons only have a symbol.
    for _,f in ipairs(frames) do if f.kind=="Button" and f.title==label and f:IsVisible() then f.script.OnClick(f);step(.2);return true end end
    return false
end
local function visible(label)
    for _,f in ipairs(frames) do
        if f:IsVisible() and type(f.text)=="string" and f.text:find(label,1,true) then return f end
        for _,l in ipairs(f:IsVisible() and f.lines or {}) do if l:find(label,1,true) then return f end end
    end
end

-- Game API ------------------------------------------------------------------
function GetTime() return clock end
function GetServerTime() return math.floor(server) end
function GetMoney() return gold end
function GetRealmName() return "Test Realm" end
function GetNormalizedRealmName() return "TestRealm" end
local zone,channels,trade,grouped="Orgrimmar",{1,"General",false,2,"Trade - City",false},{},false
function GetChannelList() return unpack(channels) end
function IsInGroup() return grouped end
function GetRealZoneText() return zone end
function GetCurrentRegion() return 1 end
function UnitFactionGroup() return "Alliance" end
function UnitGUID() return "Player-1" end
local partner="Annie"
local surname
function UnitName() return partner,surname end
local names={[100]="Libram of Focus",[101]="Swift Boots of the Bear",[102]="Quiet Axe"}
local function itemLink(id) return "|cff0070dd|Hitem:"..id.."::::::::60|h["..names[id].."]|h|r" end
C_Item={GetItemInfo=function(id) if names[id] then return names[id],itemLink(id),3 end end,RequestLoadItemDataByID=function() end}
-- id = slot, class, subclass
local instant={[100]={"",9,8},[101]={"INVTYPE_FEET",4,2},[201]={"INVTYPE_SHIELD",4,6},[202]={"INVTYPE_FINGER",4,0},[203]={"INVTYPE_TRINKET",4,0},
    [204]={"INVTYPE_2HWEAPON",2,1},[205]={"",7,5},[206]={"",0,1},[207]={"",9,4},[208]={"",9,3},[209]={"",9,6},[210]={"",15,5},[211]={"INVTYPE_BAG",1,0},[212]={"",9,0},[213]={"",7,1}}
C_Item.GetItemInfoInstant=function(id) local v=instant[id];if v then return id,"","",v[1],1,v[2],v[3] end end
ITEM_QUALITY_COLORS={[1]={hex="|cffffffff"},[3]={hex="|cff0070dd"}}
ERR_CHAT_PLAYER_NOT_FOUND_S="No player named '%s' is currently playing."
CHAT_IGNORED="%s is ignoring you."
ERR_TRADE_COMPLETE="Trade complete."
ERR_AUCTION_SOLD_S="A buyer has been found for your auction of %s."
Enum={AuctionHouseNotification={AuctionSold=4},AuctionHouseSortOrder={Price=0,Buyout=4},ItemCommodityStatus={Unknown=0,Item=1,Commodity=2}}
local offline={}
local drawPage -- set once the first chats exist
local queue={}
local chatFilter;ChatFrameUtil={AddMessageEventFilter=function(event,fn) assert(event=="CHAT_MSG_SYSTEM");chatFilter=fn end}
C_ChatInfo={InChatMessagingLockdown=function() return false end,SendChatMessage=function(text,kind,_,to)
    if kind=="CHANNEL" then trade[#trade+1]={text=text,to=to} return end
    assert(kind=="WHISPER" and #text<=255)
    if offline[to] then queue[#queue+1]=function() fire("CHAT_MSG_SYSTEM","No player named '"..to.."' is currently playing.") end return end
    chat[#chat+1]={to=to,text=text,at=clock}
    queue[#queue+1]=function() fire("CHAT_MSG_WHISPER_INFORM",text,to:find("-",1,true) and to or to.."-TestRealm") end
end}
local function deliver() local q=queue;queue={};for _,f in ipairs(q) do f() end;step(.2) end
local who={sent={},results={}}
C_FriendList={SetWhoToUi=function(v) who.ui=v end,SendWho=function(q) who.sent[#who.sent+1]=q end,
    GetNumWhoResults=function() return #who.results,#who.results end,GetWhoInfo=function(i) return who.results[i] end}
local invited
C_PartyInfo={InviteUnit=function(n) invited=n end}
function hooksecurefunc(a,b,c)
    local t,k,f=_G,a,b
    if c then t,k,f=a,b,c end
    local old=t[k]
    t[k]=function(...) local r={old(...)};f(...);return unpack(r) end
end
local pages,copper=1,false
browse.asked,browse.lowest={},{}
local silent=false
C_AuctionHouse={
    IsThrottledMessageSystemReady=function() return true end,
    SendBrowseQuery=function(q) browse.last=q.searchString;if not silent then queue[#queue+1]=function() fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end end end,
    GetBrowseResults=function() return browse.results or {} end,
    HasFullBrowseResults=function() return true end,
    -- Finds an item only under its exact key, as the auction house does.
    SearchForItemKeys=function(keys) assert(#keys>0 and #keys<=100,#keys)
        browse.asked[#browse.asked+1]=keys
        if browse.refuse then error("no") end
        if not silent then queue[#queue+1]=function()
            local rows={}
            for _,k in ipairs(keys) do local x=browse.lowest[k.itemID];if x and x.level==k.itemLevel then rows[#rows+1]={itemKey=k,minPrice=x.price};if x.suffixed then rows[#rows+1]={itemKey={itemID=k.itemID,itemLevel=k.itemLevel,itemSuffix=9},minPrice=1} end end end
            local old=browse.results;browse.results=rows;fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED");browse.results=old
        end end end,
    GetItemKeyInfo=function() return {isCommodity=browse.commodity or false} end,
    SendSearchQuery=function(k) queue[#queue+1]=function() fire("ITEM_SEARCH_RESULTS_UPDATED",k) end end,
    GetNumItemSearchResults=function(k) return #(books[k.itemID] or {}) end,
    GetItemSearchResultInfo=function(k,i) return books[k.itemID][i] end,
    HasFullItemSearchResults=function() return true end,
    GetNumCommoditySearchResults=function(id) return #(books[id] or {}) end,HasFullCommoditySearchResults=function() return true end,
    GetCommoditySearchResultInfo=function(id,i) return books[id][i] end,
    SupportsCopperValues=function() return copper end,
    IsSellItemValid=function() return true end,
    GetItemCommodityStatus=function() return 1 end,
    GetItemKeyFromItem=function(w) return {itemID=bags[w.slot].itemID,itemLevel=0,itemSuffix=0} end,
    GetAvailablePostCount=function(w) return bags[w.slot].stackCount end,
    CalculateItemDeposit=function() return 500 end,
    PostItem=function(w,d,q,bid,buyout) posted[#posted+1]={slot=w.slot,duration=d,qty=q,bid=bid,price=buyout};return posted.confirm or false end,
    ConfirmPostItem=function(w,d,q,bid,buyout) posted[#posted+1]={slot=w.slot,qty=q,price=buyout,confirmed=true} end,
    PlaceBid=function() end,
    QueryOwnedAuctions=function(sorts) assert(type(sorts)=="table");queue[#queue+1]=function() fire("OWNED_AUCTIONS_UPDATED") end end,
    GetOwnedAuctions=function() return browse.owned or {} end,
    GetAuctionInfoByID=function(a) return {itemKey={itemID=102},buyoutAmount=777700} end,
}
ItemLocation={CreateFromBagAndSlot=function(_,b,s) return {bag=b,slot=s} end}
local bagsOpen,combat=false,false
function CloseAllBags() bagsOpen=false end
function InCombatLockdown() return combat end
C_Container={GetContainerNumSlots=function(b) return b==0 and #bags or 0 end,GetContainerItemInfo=function(_,s) return bags[s] end}
function GetInboxNumItems() return #mailbox end
function GetInboxHeaderInfo(i) local m=mailbox[i];return nil,nil,m.sender,m.subject or "x",m.money or 0,m.cod or 0,m.expires and (m.expires-server)/86400 or 30 end
function GetInboxInvoiceInfo(i) local m=mailbox[i];if m.sold then return m.kind or "seller",m.sold,"Buyer",m.bid,m.bid,m.deposit,m.fee,0,0,0,m.count or 1 end end
function GetInboxItem(i,s) local m=mailbox[i];if s==1 then return m.name,m.id,nil,m.count or 1 end end
function GetInboxItemLink(i,s) if s==1 and mailbox[i].id then return itemLink(mailbox[i].id) end end
function TakeInboxItem() end
local tradeBox={}
function GetTradePlayerItemLink(s) local m=tradeBox.mine and tradeBox.mine[s];return m and itemLink(m.id) end
function GetTradePlayerItemInfo(s) local m=tradeBox.mine and tradeBox.mine[s];if m then return m.name,1,m.qty or 1 end end
function GetTargetTradeMoney() return tradeBox.theirs or 0 end
function GetTradeTargetItemLink(s) return s==1 and tradeBox.id and itemLink(tradeBox.id) or nil end
function GetTradeTargetItemInfo(s) if s==1 then return tradeBox.name,1,1 end end
function GetPlayerTradeMoney() return tradeBox.gold end

-- Load ----------------------------------------------------------------------
C_AddOns={GetAddOnMetadata=function(name,field) return READ(ROOT.."/"..name..".toc"):match("## "..field..": ([^\r\n]+)") end}
local S={}
local function load(file) local f=assert(loadstring(READ(ROOT.."/"..file),file));f("ThriftyJenkins",S) end
local toc={}
for line in READ(ROOT.."/ThriftyJenkins.toc"):gmatch("[^\r\n]+") do if line:match("%.lua$") then toc[#toc+1]=(line:gsub("\\","/")) end end
for _,f in ipairs(toc) do
    load(f)
    if f:match("^Core") then
        S.data["us-2-110"]={stamp=server-3600,raw=table.concat({"",
            -- id|name|quality|ask|ask2|listed|sold24|avg24|typical|week|days|low|high
            "100|Libram of Focus|3|1000000|1100000|14|38|1150000|1120000|1100000|7|1000000|1200000|980000|910000|1080000|168|1100000|"..(server-3600-34*3600),
            "101|Swift Boots|2|500000|600000|5|10|600000|600000|600000|7|500000|600000",
            "102|Quiet Axe|2|900000|950000|5|0|0|950000|900000|7|900000|950000",
            "103|Spiky Thing|2|900000|2000000|5|10|2000000|2000000|400000|7|300000|2000000",
            "104|Glut Hat|2|900000|950000|900|10|1000000|950000|950000|7|900000|950000",
            "105|Pricey Orb|4|90000000|95000000|3|5|96000000|95000000|95000000|7|90000000|95000000","",},"\n"),
            chart=table.concat({"",
            "1001|5x168|0x168",
            "100|x24,1000000x40,1100000,1200000x9,x2,1150000,x,980000x50,1000000x40|x100,0x20,3,0x10,5,2x2,0x34|x100,14x40,28,14x27|x120,3000000,x10,6000000,2200000,2400000,x34",
            "101|500000x168|x168","",},"\n")}
        S.data["us-2-111"]={stamp=server-3600,raw=S.data["us-2-110"].raw}
        S.data["us-2-113"]={stamp=server-3600,raw=S.data["us-2-110"].raw}
    end
end
fire("ADDON_LOADED","ThriftyJenkins");fire("PLAYER_LOGIN");step(.3)

-- Money ---------------------------------------------------------------------
check("money g s",S.money(825000)=="82g 50s",S.money(825000))
check("money with even silver",S.money(320000,true)=="32g 00s" and S.money(-1090500,true)=="-109g 05s" and S.money(4750,true)=="47s 50c" and S.money(15000000,true)=="1500g")
check("money negative",S.money(-150)=="-1s 50c",S.money(-150))
for t,v in pairs({["82g 50s"]=825000,["82.5"]=825000,["82"]=820000,["50s"]=5000,["1g20c"]=10020,["1,000"]=10000000}) do check("parse "..t,S.parseMoney(t)==v,S.parseMoney(t)) end
for _,t in ipairs({"","abc","g","5x","-5"}) do check("reject "..t,S.parseMoney(t)==nil,S.parseMoney(t)) end
for _,v in ipairs({9999,123456,825000,43210000}) do check("round trip",math.abs(S.parseMoney(S.money(S.nice(v)))-S.nice(v))<1) end
check("same player",S.playerKey("Annie")==S.playerKey("Annie-Test Realm"))

-- Market --------------------------------------------------------------------
check("market picked",S.market=="us-2-110",S.market)
check("asks for realm type",S.marketGuess==true)
local c=S.candidates()
local ids={};for _,x in ipairs(c) do ids[x.id]=x end
check("good item listed",ids[100]~=nil);check("no sales skipped",ids[102]==nil);check("spike skipped",ids[103]==nil)
check("oversupply skipped",ids[104]==nil);check("over budget skipped",ids[105]==nil)
local q=ids[100]
check("resale capped by next ask",q.resale==1100000,q.resale)
check("offer within limit",q.offer<=q.max and q.offer<q.ask,q.offer)
check("profit after cut",q.profit==math.floor(1100000*.95)-q.offer,q.profit)
check("ROI target met",q.roi>=S.set.minROI,q.roi)

-- Settings only ever move the list the way they say -----------------------------
do
    local set,keep,money=S.set,{},gold
    for k,v in pairs(set) do keep[k]=v end
    local function reset() for k,v in pairs(keep) do set[k]=v end;gold=money end
    local function item(ask,resale) return {id=100,name="Thing",quality=3,ask=ask,listed=5,sold=10,average=resale,typical=resale,days=0} end
    -- Resells for 8g, asked 8g: a low return used to raise the offer until the profit was too small.
    for _,roi in ipairs({1,5,15}) do
        set.minROI=roi;local r=S.evaluate(item(80000,80000))
        check("low return keeps the deal "..roi,r and r.profit>=set.minProfit and r.roi>=roi,r and r.profit)
    end
    set.minROI=60;local r,_,why=S.evaluate(item(80000,80000));check("high return hides it",not r and why=="minimums",why)
    reset();set.minProfit=30000
    check("limit respects minimum profit",S.maxBuy(80000)==46000,S.maxBuy(80000))
    reset();gold=65000;r=S.evaluate(item(80000,100000));check("offer is lowered to the budget",r and r.offer==65000,r and r.offer)
    gold=40000;r,_,why=S.evaluate(item(80000,100000));check("far over budget is hidden",not r and why=="budget",why)
    reset();set.openPct,set.lowPct=60,60;r=S.evaluate(item(12345,90000))
    check("rounding stays above the lowest offer",r and r.offer>=12345*.6-1 and r.offer<=12345*.6,r and r.offer)
    -- Every looser value must keep every deal the stricter one had.
    local items={}
    for _,ask in ipairs({900,4321,12345,40000,80000,99999,250000,1234567}) do for pct=50,200,5 do items[#items+1]=item(ask,math.floor(ask*pct/100)) end end
    local function sweep(key,values)
        reset();local before,lost,sizes={},0,{}
        for _,v in ipairs(values) do
            if key=="gold" then gold=v else set[key]=v end
            local now,n={},0
            for i,x in ipairs(items) do
                local d=S.evaluate(x);now[i]=d~=nil;if d then n=n+1 end
                if before[i] and not d then lost=lost+1 end
                if d and (d.profit<set.minProfit or d.roi<set.minROI or d.offer>d.max or d.offer>d.ask*set.openPct/100) then lost=lost+1000 end
            end
            before=now;sizes[#sizes+1]=n
        end
        check("looser "..key.." never hides a deal",lost==0,lost)
        return sizes[1],sizes[#sizes]
    end
    for key,values in pairs({minProfit={100000,30000,10000,2000,1,0},minROI={200,100,50,30,15,5,1},lowPct={85,75,60,40,10},gold={1000,20000,60000,200000,5000000}}) do
        local a,b=sweep(key,values);check("and "..key.." does change the list",b>a,a.." "..b)
    end
    local a,b=sweep("openPct",{60,75,85,99});check("first offer does not change the list",a==b,a.." "..b)
    reset();S.rerank()
    check("hidden items are explained",S.hiddenText():find("^1 deal shown%. Hidden: ")~=nil and S.hiddenText():find("1 over budget",1,true)~=nil,S.hiddenText())
    S.db.hidden[100]=S.now();S.rerank();check("hidden by hand is counted",S.hiddenText():find("^0 deals.*1 by you")~=nil,S.hiddenText())
    S.db.hidden={};S.db.skipKinds.formulas=true;S.rerank();check("hidden by type is counted",S.hiddenText():find("by item type",1,true)~=nil,S.hiddenText())
    S.db.skipKinds.formulas=nil;S.rerank()
end

-- Falling prices ------------------------------------------------------------
do
    local d,item=S.data[S.market],S.items[100]
    local keep=d.chart
    local function with(asks) d.chart="\n100|"..asks.."|x168\n1001|5x168|0x168\n";return S.evaluate(item) end
    local flat=with("1000000x168")
    local mild,steep=with("1000000x120,900000x48"),with("1000000x120,600000x48")
    check("steady price keeps its score",S.trend(1001)==1 and not flat.falling and flat.score>0)
    check("falling price ranks lower",mild.falling and steep.falling and mild.score<flat.score and steep.score<mild.score,mild.score/flat.score)
    check("only the order changes",steep.offer==flat.offer and steep.profit==flat.profit)
    check("rising price gets no bonus",with("1000000x120,1500000x48").score==flat.score)
    check("one silly listing is no trend",with("1000000x80,90000000x20,1000000x68").score==flat.score)
    check("short dip is no trend",with("1000000x150,500000x18").score==flat.score)
    check("too little history is neutral",with("x120,900000x48").score==flat.score and with("1000000x120,x40,500000x8").score==flat.score)
    d.chart=nil;check("old price files have no trend",S.trend(100)==nil and S.evaluate(item).score==flat.score)
    -- The same item in a list: the drop alone must swap the order.
    local copy={};for k,v in pairs(item) do copy[k]=v end;copy.id=99;S.items[99]=copy
    S.watchCatalog[99]=S.watchCatalog[100]
    local class=instant[99];instant[99]=instant[100]
    local function first(chart) d.chart=chart;S.rerank();local l=S.candidates();return #l==2 and l[1].id end
    local a=first("\n99|1000000x168|x168\n100|1000000x168|x168\n")
    local b=first("\n99|1000000x120,800000x48|x168\n100|1000000x168|x168\n")
    check("falling deal drops down the list",a==99 and b==100,tostring(a).." "..tostring(b))
    S.items[99],instant[99],S.watchCatalog[99]=nil,class,nil
    d.chart=keep;S.rerank()
end

-- Replies -------------------------------------------------------------------
local offer=850000
for text,want in pairs({
    ["yes"]="yes",["Sure, cod me"]="yes",["ok"]="yes",["k"]="yes",["sold!"]="yes",["85g works"]="yes",["no problem, sending now"]="yes",["why not"]="yes",
    ["no"]="no",["nah too low"]="no",["sorry already sold"]="no",["sold it for 90g sorry"]="no",["no, 85g is too low"]="no",
    ["95g"]="price",["make it 95"]="price",["how about 92g 50s?"]="price",["no but I'd do 95g"]="price",["0.1k"]="price",
    ["what item?"]="question",["who is this?"]="question",["stop whispering me"]="stop",["dont whisper me"]="stop",
    [itemLink(100).." for 95g"]="price",[itemLink(100).." sure"]="yes",
}) do local got=S.readReply(text,offer);check("reply: "..text,got==want,got) end
check("reads 92g 50s",S.readPrice("how about 92g 50s?",offer)==925000,S.readPrice("how about 92g 50s?",offer))
check("reads 1.2k",S.readPrice("1.2k",9000000)==12000000,S.readPrice("1.2k",9000000))
check("ignores item link digits",S.readPrice(itemLink(100).." ok",offer)==nil)
check("ignores small talk numbers",S.readPrice("back in 5",offer)==nil)

-- Closed auction house --------------------------------------------------------
do
    -- An error while the rows are made must not leave the list empty for good.
    SlashCmdList.THRIFTYJENKINS()
    local bind,failed=S.bindChart,false
    S.bindChart=function(...) if not failed then failed=true;error("one bad moment") end return bind(...) end
    local ok,problem=pcall(step,.3);S.bindChart=bind
    check("the error is not hidden",failed and not ok and tostring(problem):find("one bad moment")~=nil,problem)
    step(1.5);check("rows come back after an error",visible("Libram of Focus")~=nil)
end
check("window opens",visible("Libram of Focus")~=nil)
check("deal row click",click("Libram of Focus"))
check("explains AH needed",visible("Open the auction house to find sellers")~=nil)

-- Find sellers ----------------------------------------------------------------
local function listing(id,item,price,owner,own,qty) return {auctionID=id,itemKey={itemID=item},buyoutAmount=price,quantity=qty or 1,owners=owner and {owner} or {},containsOwnerItem=own or false,containsAccountItem=false} end
books[100]={listing(1,100,1000000,"Annie"),listing(2,100,1100000,"Bob"),listing(3,100,1050000,"Annie"),listing(4,100,1200000,"Me",true),
    listing(5,100,1300000,nil),listing(6,100,700000,"Cheap"),listing(7,100,1150000,"Gone"),listing(8,100,1160000,"Zed")}
books[100][6].buyoutAmount=1000000
browse.results={{itemKey={itemID=100,itemLevel=0,itemSuffix=0}},{itemKey={itemID=999,itemLevel=0,itemSuffix=0}}}
fire("AUCTION_HOUSE_SHOW");step(.3)
click("Libram of Focus");deliver();deliver()
check("waits for a missing name",S.offer.busy and not S.offer.found)
for _=1,40 do step(.2);deliver() end
local o=S.offer
check("sellers found",o.found and #o.rows==5,o.status or #o.rows)
check("own listing left out",(function() for _,r in ipairs(o.rows) do if r.seller=="Me" then return false end end return true end)())
check("lowest ask per seller",(function() for _,r in ipairs(o.rows) do if r.seller=="Annie" then return r.price==1000000 and r.qty==2 end end end)())
check("hidden seller counted",o.hidden==1,o.hidden)
check("button counts",visible("Whisper all (5)")~=nil)
local first=o.amount
local box,share
for _,f in ipairs(frames) do if f.kind=="EditBox" and f:IsVisible() then if f.text==S.money(first) then box=f elseif f.text==tostring(S.percent()) then share=f end end end
do -- The offer as a share of the lowest ask, and what is left if you sell at that ask.
    local ask=S.lowestAsk(o.item)
    local function stat(title) for _,f in ipairs(frames) do if f.title and f.value and type(f.title)=="table" and f.title.text==title and f:IsVisible() then return strip(f.value.text) end end end
    local function type_(str) share.focus=true;share.text=str;share.script.OnTextChanged(share,true);step(.2) end
    check("the offer box has a share",box~=nil and share~=nil and ask==1000000 and S.percent()==math.floor(first/ask*100+.5),S.percent())
    type_("70");check("70 offers 70% of the lowest ask",o.amount==700000 and o.typed and box.text=="70g" and share.text=="70",o.amount)
    local limit=S.maxBuy(ask)
    check("profit and limit count on the lowest ask",stat("Lowest ask")=="100g" and stat("Profit each")=="+25g" and stat("Pay at most")==S.money(limit) and stat("Resells for")==nil,tostring(stat("Profit each")).." "..tostring(stat("Pay at most")))
    type_("700");check("more than 100 changes nothing",o.amount==700000 and box.text=="70g");share:ClearFocus();step(.2);check("and the box shows what counts",share.text=="70")
    type_("0");check("nor does 0",o.amount==700000)
    type_("7");check("it follows while typing",o.amount==70000 and box.text=="7g",o.amount)
    type_("");check("empty brings back the suggested offer",o.amount==first and not o.typed and box.text==S.money(first) and share.text=="",o.amount)
    share:ClearFocus();step(.2);check("and shows its share",share.text==tostring(S.percent()))
    box.focus=true;box.text="85g";box.commit();step(.2);check("a typed price changes the share",o.amount==850000 and share.text=="85",share.text)
    local live=S.live[100];S.live[100]={first=1230000,at=S.now()};type_("70");check("uneven prices are rounded down",o.amount==860000 and share.text=="70",o.amount)
    local r=S.row(o.item);check("the list keeps the careful estimate",r.resale==S.resale(o.item) and r.resale<1230000 and r.max==S.maxBuy(r.resale) and S.askQuote(o.item,o.amount).max>r.max,r.resale)
    share:ClearFocus();step(.2);S.live[100]=live
    S.setOffer(first);o.typed=nil;step(.2);GameTooltip:Hide()
end
box.focus=true;box.text="70g";click("Whisper all")
check("typed offer applies before sending",o.amount==700000 and not S.sending and #chat==0,o.amount)
box.focus=true;box.text="junk";click("Whisper all")
check("bad price sends nothing",o.amount==700000 and not S.sending)
S.setOffer(first)
S.toggleSeller(o.rows[#o.rows]);step(.2)
check("seller can be skipped",o.count==4,o.count)
check("nothing sent yet",#chat==0)

-- Whisper all -----------------------------------------------------------------
offline.Gone=true
check("whisper all",click("Whisper all"))
for _=1,60 do step(.2);deliver() end
check("one whisper each",#chat==3,#chat)
check("spaced out",chat[2].at-chat[1].at>=1.9 and chat[3].at-chat[2].at>=1.9)
check("message has link and price",chat[1].text:find("|Hitem:100",1,true) and chat[1].text:find(S.money(o.amount),1,true),chat[1].text)
check("offline marked",S.thread("Gone").state=="offline",S.thread("Gone").state)
check("offline has no cooldown",S.db.contacts[S.playerKey("Gone")]==nil)
check("sent marked",S.thread("Annie").state=="sent",S.thread("Annie").state)
-- Whispered before, per item
do
    local a=S.askedBefore(100,"Annie")
    check("whispers are remembered per item",a and a.offer==o.amount and S.now()-a.at<60 and S.askedBefore(101,"Annie")==nil)
    local g=S.askedBefore(100,"Gone");check("an offline seller is remembered as offline",g and g.offline==true and g.offer==o.amount and not a.offline)
    check("the list shows it",visible("Wspr before")~=nil and visible("Declined")~=nil and visible("1m ago, "..S.money(o.amount))~=nil)
    -- The first start with this version reads the saved chats, and old entries are dropped.
    local real,chats=S.db.asked,S.db.chats
    local t0=S.now()-7200
    S.db.asked,S.db.chats=nil,{other={{key="old-testrealm",id=101,offer=5,seller="Old",msgs={{me=true,at=t0-60,text="hi "..itemLink(100)},{at=t0,text=itemLink(102)},{me=true,at=t0,text="hi "..itemLink(101)},{me=true,at=t0+60,text="still there?"}}},
        {key="ancient-testrealm",id=100,seller="Ancient",msgs={{me=true,at=S.now()-91*86400,text="hi"}}}}}
    fire("PLAYER_LOGIN")
    local x,y=S.askedBefore(100,"Old"),S.askedBefore(101,"Old")
    check("earlier whispers are read from the chats",x and x.at==t0-60 and x.offer==nil and y and y.at==t0+60 and y.offer==5 and S.askedBefore(102,"Old")==nil)
    check("whispers over 90 days ago are dropped",S.askedBefore(100,"Ancient")==nil)
    -- Replies from before declines were remembered are read once.
    local function talk(key,state,...) local t={key=key.."-testrealm",id=100,offer=850000,seller=key,state=state,msgs={}}
        for i,text in ipairs({...}) do t.msgs[i]={me=i%2==1 or nil,at=t0+i,text=text} end return t end
    local ask="85g for "..itemLink(100).."?"
    S.db.asked,S.db.answersRead,S.db.chats=nil,nil,{other={talk("no","replied",ask,"no sorry"),talk("polite","closed",ask,"nah","all good","ok np"),talk("won","replied",ask,"no","90g?","ok deal"),
        talk("sold","replied",ask,"already sold"),talk("deal","bought",ask,"no"),talk("haggle","replied",ask,"no","why?","120g")}}
    fire("PLAYER_LOGIN")
    local function no(name) return S.askedBefore(100,name).no end
    check("old refusals are read from the chats",no("no")==850000 and no("polite")==850000 and no("won")==nil and no("sold")==nil and no("deal")==nil and no("haggle")==nil)
    S.db.asked[100]["no-testrealm"].no=nil;fire("PLAYER_LOGIN");check("but only once",no("no")==nil)
    S.db.asked,S.db.chats=real,chats
end
local before=#chat
S.findSellers(S.items[100],o.amount);step(.2);deliver();deliver()
for _=1,40 do step(.2);deliver() end
check("cooldown blocks repeats",S.offer.count==2,S.offer.count) -- Gone and the skipped seller
check("online or offline is shown",visible("offline|r")~=nil and visible("online|r")~=nil)
check("nobody declined yet",visible("No|r")~=nil and visible("Yes|r")==nil and visible(S.ink("good","No"))~=nil)
-- A no is remembered for the item, whatever the cooldown.
do
    local t=S.thread("Annie")
    local state,intent,cooldown,contacts=t.state,t.intent,S.set.cooldown,S.db.contacts
    local row={seller="Annie",price=9e9}
    local function says(text,was) t.state=was;S.db.contacts={};fire("CHAT_MSG_WHISPER",text,"Annie-TestRealm");t.state="closed";return S.sellerBlock(row,1,100) end
    S.set.cooldown=0
    check("no block before a reply",S.sellerBlock(row,1,100)==nil or t.state=="replied")
    local said="Said no to "..S.money(S.askedBefore(100,"Annie").offer)
    check("a no skips the seller",says("no thanks","sent")==said,says("no thanks","sent"))
    check("only for that item",S.sellerBlock(row,1,101)==nil)
    check("a polite ok does not undo it",says("ok","replied")==said and says("no problem","closed")==said)
    S.setOffer(first);step(.2)
    local skipped;for _,r in ipairs(S.offer.rows) do if S.shortName(r.seller)=="Annie" then skipped=r.skip and not r.pick end end
    check("the list skips them",skipped and visible(said)~=nil and visible("Yes|r")~=nil)
    local ok=S.offerAgain(t);deliver();check("another whisper keeps the no",ok and S.askedBefore(100,"Annie").no~=nil)
    check("a yes to a new offer lifts it",says("ok deal","sent")==nil)
    check("so does a price",says("no","sent")==said and says("120g","replied")==nil)
    check("a no with a higher price is a no",says("no, 120g","sent")==said and says("can't do less than 1k","sent")==said and says("120g","replied")==nil)
    check("sold is not a no",says("already sold","sent")==nil)
    for _,text in ipairs({"no","No.","NO!!","nooo","no ty","no thx","nty","nah","nahh","naw","nope","not interested","not for that price","I'll pass","hard pass","too low","way too low","lowball","low ball offer lol",
        "that's an insult","never","I wouldn't","cannot","I decline","keeping it","I'll keep it","can’t","won’t do it","no way","ill keep it, no"}) do
        check("understood as a no: "..text,S.readReply(text,850000)=="no",S.readReply(text,850000))
    end
    for text,want in pairs({["no problem"]="yes",["not a problem"]="yes",["no prob, cod it"]="yes",["sure"]="yes",["nvm, deal"]="yes",["never mind, ok"]="yes",["now ok"]="yes",["i know, sure"]="yes",["120g"]="price"}) do
        check("not a no: "..text,S.readReply(text,850000)==want,S.readReply(text,850000))
    end
    t.state,t.intent,t.unread,S.set.cooldown,S.db.contacts=state,intent,nil,cooldown,contacts
    for i=#t.msgs,2,-1 do table.remove(t.msgs) end
    S.setOffer(first);S.offer.rows[1].off=nil
end
S.offer.rows[1].off=nil

-- Conversations ---------------------------------------------------------------
fire("CHAT_MSG_WHISPER","hi there","Stranger-TestRealm")
check("strangers are no sellers",S.thread("Stranger")==nil and S.externals()[1].seller=="Stranger-TestRealm" and S.unread()==1);S.externals()[1]=nil
fire("CHAT_MSG_WHISPER","yes","Annie-TestRealm");step(.2)
local function unreadBadge() for _,f in ipairs(frames) do if f.kind=="Button" and f.text=="Chats" and f.badge and f:IsVisible() then return f.badge:IsShown() and f.badge.n.text or nil end end end
check("unread badge",unreadBadge()=="1",unreadBadge())
click("Chats");step(.3)
check("accept suggested",visible("Accept at")~=nil)
local n=#chat
check("accept clicked",click("Accept at"));deliver()
check("accept whispers",#chat==n+1 and chat[#chat].to=="Annie" and chat[#chat].text:find("COD",1,true)~=nil)
check("agreed",S.thread("Annie").state=="agreed");check("committed count",S.committed(100)==1)
local bob=S.thread("Bob")
fire("CHAT_MSG_WHISPER","95g","Bob");S.showThread(bob);step(.2)
check("counter over limit",(S.suggest(bob) or ""):find("Counter",1,true)~=nil or 950000<=bob.max,S.suggest(bob))
fire("CHAT_MSG_WHISPER","150g","Bob");step(.2)
local label,fn=S.suggest(bob)
check("never accepts above limit",label:find("Counter",1,true)~=nil,label)
fn();deliver()
check("counter stays in limit",bob.offer<=bob.max and bob.state=="sent",bob.offer)
fire("CHAT_MSG_WHISPER","150g","Bob");step(.2)
check("then declines",S.suggest(bob)=="No thanks",S.suggest(bob))
fire("CHAT_MSG_WHISPER","thanks","Bob")
check("small talk keeps price",bob.counter==1500000,bob.counter)
fire("CHAT_MSG_WHISPER","stop whispering me","Cheap-TestRealm");step(.2)
check("opt out honored",S.sellerBlock({seller="Cheap",price=9e9},1)=="Do not contact")

-- Messenger -------------------------------------------------------------------
local function edits() local l={};for _,f in ipairs(frames) do if f.kind=="EditBox" and f:IsVisible() then l[#l+1]=f end end return l end
click("Chats");S.showThread(bob);step(.2)
local searchBox,replyBox=edits()[1],edits()[2]
do
    local item=S.items[bob.id];local avg,hours=item.avg7,item.hours
    item.avg7,item.hours=950000,168;S.refresh();step(.2)
    -- The number under a title of the deal card.
    local function shows(title) for _,f in ipairs(frames) do if f.title and f.value and f.title.text==title and f:IsVisible() then return f.value.text end end end
    check("card shows the seller's listing",shows("Their listing")==S.money(bob.ask),shows("Their listing"))
    check("card shows 7D average",shows("7D avg")=="95g",shows("7D avg"))
    item.hours=50;S.refresh();step(.2);check("partial average is gray",shows("7D avg")==S.ink("muted","95g"),shows("7D avg"))
    S.items[bob.id]=nil;S.refresh();step(.2);check("unknown average is a dash",shows("7D avg")==S.ink("muted","--"),shows("7D avg"))
    S.items[bob.id],item.avg7,item.hours=item,avg,hours;S.refresh();step(.2)
end
check("bubble shown",(function() for _,f in ipairs(frames) do if f.t and f:IsVisible() and f.t.text=="150g" then return f end end end)()~=nil)
replyBox:SetText("half a thought");replyBox.script.OnTextChanged(replyBox,true)
S.showThread(S.thread("Annie"));step(.2);check("draft stays with its chat",replyBox.text=="",replyBox.text)
S.showThread(bob);step(.2);check("draft restored",replyBox.text=="half a thought",replyBox.text)
local sent=#chat
replyBox:SetText("Still\nthere?");replyBox.script.OnEnterPressed(replyBox);step(.2)
check("enter sends one line",#chat==sent+1 and chat[#chat].text=="Still there?",chat[#chat].text)
check("shown as sending",visible("Sending...")~=nil and #bob.outbox==1)
deliver();check("then delivered",#bob.outbox==0 and visible("Delivered")~=nil and bob.msgs[#bob.msgs].text=="Still there?")
check("box cleared",replyBox.text=="")
offline.Bob=true;replyBox:SetText("Hello?");replyBox.script.OnEnterPressed(replyBox);step(.2);deliver()
check("failure visible",visible("Not delivered, offline")~=nil and bob.outbox[1].failed~=nil)
offline.Bob=nil
for _,f in ipairs(frames) do if f.entry and f.entry.failed and f:IsVisible() then f.script.OnMouseUp(f);break end end
deliver();check("click retries",#bob.outbox==0 and bob.msgs[#bob.msgs].text=="Hello?",#bob.outbox)
C_ChatInfo.SendChatMessage,S.realSend=function() end,C_ChatInfo.SendChatMessage
S.whisper(bob,"lost");step(16);check("silence is not shown as sent",bob.outbox[1] and bob.outbox[1].failed=="Not confirmed")
bob.outbox={};C_ChatInfo.SendChatMessage=S.realSend
searchBox:SetText("annie");searchBox.script.OnTextChanged(searchBox,true);step(.2)
local rows=0;for _,f in ipairs(frames) do if f.thread and f.badge and f:IsVisible() then rows=rows+1 end end
check("search filters",rows==1,rows);searchBox.script.OnEscapePressed(searchBox);searchBox.script.OnTextChanged(searchBox,true)
click("Pinned");check("nothing pinned yet",visible("No pinned chats")~=nil and visible("Gone")==nil);for _,f in ipairs(frames) do if f.kind=="Button" and f.text=="All" then f.script.OnClick(f) end end;step(.2)
click("Deals");fire("CHAT_MSG_WHISPER","hello again","Gone-TestRealm");step(.2)
local pop=visible("hello again");check("toast away from chats",pop~=nil)
pop.parent.script.OnMouseUp(pop.parent);step(.2)
check("toast opens the chat",not S.thread("Gone").unread and visible("Message Gone")~=nil,S.unread())
-- Following up on a decline from the toast.
do
    local g=S.thread("Gone")
    local was={offer=g.offer,max=g.max,contact=S.db.contacts[g.key]}
    offline.Gone=nil
    local function reply(text)
        g.offer,g.max,g.state=800000,900000,"sent"
        click("Deals");fire("CHAT_MSG_WHISPER",text,"Gone-TestRealm");step(.2)
    end
    local function press(label,want,state,price)
        reply("no");step(.6)
        local n=#chat
        check("toast follow-up: "..label,click(label) and #chat==n+1 and chat[#chat].to:find("^Gone")~=nil and chat[#chat].text==S.fill(S.set[want],g,price),chat[#chat].text)
        check("toast follow-up state: "..label,g.state==state and g.offer==price and not g.unread,g.state)
        deliver();check("toast gone after "..label,visible("Offer 80g again")==nil)
    end
    press("Offer 80g again","msgOffer","sent",800000)
    press("Accept 80g","msgAccept","agreed",800000)
    press("Counter 90g","msgCounter","sent",900000)
    press("No thanks","msgClose","closed",800000)
    reply("no");local n=#chat;click("Counter 90g");check("a toast that just appeared ignores clicks",#chat==n and g.state=="replied")
    step(.6);local send=C_ChatInfo.SendChatMessage
    C_ChatInfo.SendChatMessage=function() error("no") end;click("Counter 90g");C_ChatInfo.SendChatMessage=send
    check("toast shows why it failed",visible("WoW refused the whisper")~=nil and g.unread~=nil and g.offer==800000)
    local b=visible("Counter 90g");b.script.OnEnter(b);b.script.OnLeave(b)
    reply("85g");check("counter never exceeds their price",visible("Accept 85g")~=nil and visible("Counter 85g")~=nil)
    reply("120g");check("asking for more counts as a decline",visible("Accept 120g")~=nil and visible("Counter 90g")~=nil)
    b=visible("Accept 120g");b.script.OnEnter(b);b.script.OnLeave(b)
    for _,text in ipairs({"yes","70g","what item?"}) do reply(text);check("no follow-ups for "..text,S.followUps(g)==nil and visible("Offer 80g again")==nil) end
    reply("no");S.db.blocked[g.key]=g.seller;check("no follow-ups when blocked",S.followUps(g)==nil);S.db.blocked[g.key]=nil
    g.offer,g.max,g.unread,g.intent,g.counter,g.outbox,S.db.contacts[g.key]=was.offer,was.max,nil,nil,nil,{},was.contact
    offline.Gone=true;click("Chats");step(.2)
end
S.thread("Gone").state="offline"
do
    if DUMP or SHOT then
    local a=S.thread("Annie")
    local msgs=a.msgs;local t0=S.now()-1500
    a.msgs={{me=true,text=S.fill(S.set.msgOffer,a,a.offer),at=t0},{text="hey, which one is that?",at=t0+400},{me=true,text="The Libram of Focus you have listed at 100g",at=t0+430},{text="oh right",at=t0+470},{text="hmm could you do 90g? been trying to sell it for a while and the deposit is killing me",at=t0+480}}
    local st,co,it=a.state,a.counter,a.intent;a.state,a.counter,a.intent="replied",900000,"price"
    S.showThread(a)
    fire("CHAT_MSG_WHISPER","yeah sure","Zed-TestRealm")
    step(.3)
    S.dumpState={a,msgs,st,co,it}
    end
    local function font(f) return _G[f.kind=="Button" and not f.enabled and f.offFont or f.font] end
    local function place(f)
        if f==UIParent then return 0,0,1000,700 end
        local px,py,pw,ph=place(f.parent)
        if f.all or not f.point then return px,py,pw,ph end
        local k,q=f:GetEffectiveScale(),{unpack(f.point)}
        local w,h=(f.w or 200)*k,(f.h or 14)*k
        for i,v in ipairs(q) do if type(v)=="number" then q[i]=v*k end end
        if q[1]=="TOPLEFT" and q[3]=="BOTTOMLEFT" then return px+q[4],py+ph-q[5],w,h end
        -- Right of the label of a button.
        if q[1]=="LEFT" and type(q[2])=="table" and q[2].owner then local b=q[2].owner;return px+pw/2+(b.shift or 0)*k+#strip(b.text)*3.6*k+q[4],py+(ph-h)/2-q[5],w,h end
        if q[1]=="LEFT" then return px+q[4],py+(ph-h)/2-q[5],w,h end
        if q[1]=="CENTER" then return px+(pw-w)/2,py+(ph-h)/2,w,h end
        if q[1]=="TOPRIGHT" then return px+pw-w+q[2],py-q[3],w,h end
        if q[1]=="BOTTOMRIGHT" then return px+pw-w+q[2],py+ph-h-q[3],w,h end
        if q[1]=="BOTTOMLEFT" then return px+q[4],py+ph-h-q[5],w,h end
        return px+q[2],py-q[3]-(f.parent.kind=="ScrollFrame" and f.parent.scrolled or 0),w,h
    end
    drawPage=function(out)
    if SHOT and out~=S.keepChart then S.hideChart() end
    for _,f in ipairs(frames) do if f.child then f.child.point={"TOPLEFT",0,0} end end
    -- Parents before children, in creation order.
    local kids={};for _,f in ipairs(frames) do if f.parent then kids[f.parent]=kids[f.parent] or {};table.insert(kids[f.parent],f) end end
    local function draw(f,clip)
        if not f.shown or f.kind=="Mask" then return end
        if f.kind=="Line" then
            local x,y=place(f.parent)
            local k=f.parent:GetEffectiveScale()
            out(table.concat({"line",x+f.from[1]*k,y-f.from[2]*k,x+f.to[1]*k,y-f.to[2]*k,f.fill[1],f.fill[2],f.fill[3],1,"","","",""},"\t"))
            return
        end
        local x,y,w,h=place(f)
        if f.kind=="ScrollFrame" then clip={x,y,w,h} end
        local function line(kind,c,str,extra) out(table.concat({kind,x,y,w,h,c[1],c[2],c[3],c[4] or 1,clip and table.concat(clip,",") or "",f.justify or (f.kind=="Button" and "CENTER") or "LEFT",f.wrap and 1 or 0,extra or "",str or ""},"\t")) end
        if f.alpha==.4 and f.kind=="CheckButton" then line("rect",{.3,.3,.3}) end
        if f.edge and f.edge[4]>0 then line("rect",f.edge);local k=f:GetEffectiveScale();x,y,w,h=x+k,y+k,w-2*k,h-2*k end
        if f.fill and f.layer~="HIGHLIGHT" then line(f.round and "dot" or "rect",f.fill) end
        if f.texture and f.layer~="HIGHLIGHT" and f.layer~="CHECKED" then line("rect",{.45,.40,.55}) end
        if f.layer=="CHECKED" and f.parent.checked then line("text",f.color,"x","M") end
        if f.kind=="Button" and f.text~="" and not f.flat then line("rect",f.enabled and {.35,.06,.05} or {.2,.2,.2}) end
        local function words() if (f.kind=="FontString" or f.kind=="Button" or f.kind=="EditBox") and f.text~="" then
            if f.kind=="FontString" and f.point and f.point[1]=="CENTER" then f.justify="CENTER" end
            local o=font(f)
            x=x+(f.shift or 0)*f:GetEffectiveScale()
            if f.inset or f.kind=="EditBox" and h<30 then local d=(f.inset or 7)*f:GetEffectiveScale();x,w,y=x+d,w-2*d,y+(h-12)/2;h=12 end
            line("text",f.color or o and o.color or {1,1,1},(f.text:gsub("\n"," ")),o and (o.tall and "XL" or o.base=="GameFontHighlightLarge" and "L" or o.base=="GameFontHighlightSmall" and "S") or "")
        end end
        if not f.flat then words() end
        for _,k in ipairs(kids[f] or {}) do draw(k,clip) end
        if f.flat then words() end
    end
    draw(UIParent)
    end
    if DUMP or SHOT then
        if DUMP then drawPage(DUMP) end
        if SHOT then
            drawPage(SHOT("chats"));S.setLook("theme","parchment");step(.2);drawPage(SHOT("chats-parchment"))
            S.setLook("theme","arcane");step(.2);drawPage(SHOT("chats-arcane"));S.setLook("theme","ledger");step(.2)
            click("Deals");fire("CHAT_MSG_WHISPER","nah too low","Zed-TestRealm");step(.3);drawPage(SHOT("toast"));for i=#S.externals(),1,-1 do S.externals()[i]=nil end;click("Chats");step(.2)
        end
        local d=S.dumpState
        d[1].msgs,d[1].state,d[1].counter,d[1].intent=d[2],d[3],d[4],d[5]
    end
end

-- Location ----------------------------------------------------------------------
do
    local bob,annie=S.thread("Bob"),S.thread("Annie")
    local opened,blizzard=0,CreateFrame("Frame")
    blizzard:RegisterEvent("WHO_LIST_UPDATE");blizzard:SetScript("OnEvent",function() opened=opened+1 end)
    S.showThread(annie);click("Deals");step(70);S.show("Chats");step(.3);step(9);local n=#who.sent
    S.showThread(bob);step(.2)
    check("opening a chat looks up the seller",#who.sent==n+1 and who.sent[#who.sent]=='n-"Bob"' and who.ui==true,who.sent[#who.sent])
    check("lookup shown",visible("Looking up location")~=nil)
    who.results={{fullName="Bobby",area="Orgrimmar"},{fullName="Bob-TestRealm",area="Ironforge"}}
    fire("WHO_LIST_UPDATE");step(.3)
    check("exact name gives the zone",visible("Ironforge")~=nil and visible("Orgrimmar")==nil)
    check("who window stays closed",opened==0 and who.ui==false)
    fire("WHO_LIST_UPDATE");check("who window works again",opened==1,opened)
    S.showThread(annie);step(.2);check("no lookup right after another",#who.sent==n+1 and visible("Click to find location")~=nil)
    step(6);click("Click to find location");check("click looks up",#who.sent==n+2)
    who.results={};fire("WHO_LIST_UPDATE");step(.3);check("not found is said",visible("Not found, may be offline")~=nil)
    step(6);S.showThread(bob);step(.2);check("a click takes the next chat that is due",#who.sent==n+3 and visible("Ironforge")~=nil,#who.sent-n)
    step(9);S.showThread(annie);step(6);S.showThread(annie);step(.2);n=#who.sent-2
    step(120);check("old place shows its age",visible("2m ago")~=nil)
    click("Ironforge");check("click refreshes",#who.sent==n+3)
    step(9);check("lost lookup gives up",visible("Looking up")==nil and visible("Ironforge")~=nil and who.ui==false)
    click("Ironforge");C_FriendList.SendWho("mage");opened=0;fire("WHO_LIST_UPDATE");check("own who is left alone",opened==1,opened)
    step(6);local real=C_FriendList.SendWho;C_FriendList.SendWho=function() error("no") end
    click("Ironforge");C_FriendList.SendWho=real;opened=0;fire("WHO_LIST_UPDATE");check("refused lookup cleans up",opened==1 and visible("Looking up")==nil)
    blizzard:UnregisterEvent("WHO_LIST_UPDATE")
end

-- Online ------------------------------------------------------------------------
do
    local bob,sent,gone,answers=S.thread("Bob"),{},{},true
    local line,shown=100,{}
    local function system(text) line=line+1
        -- Two chat windows ask about each line, one before and one after the addon sees it.
        local function window() if not chatFilter(nil,"CHAT_MSG_SYSTEM",text,"","","","","",0,0,"",0,line) then shown[#shown+1]=text end end
        window();fire("CHAT_MSG_SYSTEM",text,"","","","","",0,0,"",0,line);window()
    end
    click("Deals")
    C_ChatInfo.SendAddonMessage=function(prefix,text,kind,to)
        assert(#prefix<=16 and #text>0 and kind=="WHISPER")
        sent[#sent+1]={to=to,at=clock}
        if answers and (gone[to] or to:find("Thriftyzq")) then queue[#queue+1]=function() system("No player named '"..to.."' is currently playing.") end end
        return 0
    end
    local function count(name,from) local n=0;for i=(from or 0)+1,#sent do if sent[i].to==name then n=n+1 end end return n end
    local function wait(s) for _=1,s*2 do step(.5);deliver() end end
    answers=false;wait(65);check("nobody is checked while Chats is closed",#sent==0)
    S.show("Chats");S.showThread(bob);wait(20)
    check("silence means nothing before WoW answered once",#sent==1 and S.online(bob)==nil,#sent)
    answers=true;wait(70)
    check("a seller who is not reported missing is online",S.online(bob)==true)
    local from=#sent;wait(60);local last,odd;for i=from+1,#sent do if sent[i].to=="Bob" then if last and math.abs(sent[i].at-last-15)>1 then odd=sent[i].at-last end;last=sent[i].at end end
    check("checked every 15 seconds",last and not odd,odd)
    local listed=0;for _,f in ipairs(frames) do if f.thread and f.badge and f:IsVisible() then listed=listed+1;if count(f.thread.seller)==0 then listed=-99 end end end
    check("also everyone in the list",listed>1,listed)
    gone.Bob=true;wait(18);check("someone who left is offline",S.online(bob)==false and visible("Offline")~=nil)
    check("the chat window stays clean",#shown==0,shown[1])
    do
        local gale={key=S.playerKey("Gale"),seller="Gale",msgs={},id=100,name=names[100],ask=1000000,offer=800000,max=900000,resale=1100000,state="sent",at=S.now()}
        table.insert(S.threads(),1,gale);S.showThread(gale)
        fire("CHAT_MSG_WHISPER","nope sorry","Gale-TestRealm");fire("CHAT_MSG_WHISPER","sorry misstyped","Gale-TestRealm");step(.3)
        check("no bar for a no or small talk",visible("sorry misstyped")~=nil and visible("Accept 80g")==nil and visible("No thanks")==nil and visible("Counter ")==nil)
        fire("CHAT_MSG_WHISPER","ok sure","Gale-TestRealm");step(.3);check("a yes brings the bar",visible("Accept at 80g")~=nil)
        for i,t in ipairs(S.threads()) do if t==gale then table.remove(S.threads(),i);break end end
        S.showThread(bob);step(.3)
    end
    system("No player named 'Bob' is currently playing.");check("your own whisper still gets its answer",#shown==2,#shown)
    fire("CHAT_MSG_WHISPER","back","Bob-TestRealm");check("a whisper proves they are online",S.online(bob)==true)
    if SHOT then step(.3);drawPage(SHOT("online")) end
    gone.Bob=nil;click("Deals");wait(70);check("an old answer does not count",S.online(bob)==nil);S.show("Chats");step(.2)
    C_ChatInfo.SendAddonMessage=nil
end

-- COD ---------------------------------------------------------------------------
local annie=S.thread("Annie")
mailbox={{sender="Annie",cod=annie.offer*10,id=100,name=names[100]}};fire("MAIL_INBOX_UPDATE")
check("COD scam flagged",annie.mail and not annie.mail.good)
mailbox={{sender="Annie",cod=annie.offer,id=102,name=names[102]}};fire("MAIL_INBOX_UPDATE")
check("wrong item flagged",annie.mail and not annie.mail.good)
mailbox={{sender="Annie",cod=annie.offer,id=100,name=names[100]}};fire("MAIL_INBOX_UPDATE")
check("COD match",annie.mail and annie.mail.good)
TakeInboxItem(1,1);step(1)
check("not recorded before paying",#S.lots()==0)
gold=gold-annie.offer;step(.3)
check("purchase recorded",#S.lots()==1 and S.cost(100)==annie.offer,S.cost(100))
check("deal bought",annie.state=="bought",annie.state)
mailbox={};fire("MAIL_INBOX_UPDATE");check("mail note cleared",annie.mail==nil)

-- Trade -------------------------------------------------------------------------
bob.state,bob.offer="agreed",800000;partner="Bob"
fire("TRADE_SHOW");tradeBox={id=100,name=names[100],gold=900000};fire("TRADE_ACCEPT_UPDATE",0,1)
check("trade over agreed price warns",printed[#printed]:find("CAREFUL",1,true)~=nil)
tradeBox.gold=800000;fire("TRADE_ACCEPT_UPDATE",1,1);tradeBox={};fire("TRADE_ACCEPT_UPDATE",0,0);fire("TRADE_CLOSED");fire("UI_INFO_MESSAGE",1,"Trade complete.")
check("trade recorded",#S.lots()==2 and bob.state=="bought",#S.lots())
fire("TRADE_SHOW");tradeBox={id=100,name=names[100],gold=1};fire("TRADE_ACCEPT_UPDATE",1,0);fire("TRADE_CLOSED");step(6);fire("UI_INFO_MESSAGE",1,"Other")
check("cancelled trade ignored",#S.lots()==2)
-- The chat beside the trade window
do
    local keep={};for k,v in pairs(bob) do keep[k]=v end
    TradeFrame=CreateFrame("Frame",nil,UIParent);TradeFrame.right=400
    local function window() for _,f in ipairs(frames) do if f.talk and f.check then return f end end end
    local function offer(id,cost) tradeBox=id and {id=id,name=names[id],gold=cost} or {};step(1) end
    local function says(str) return window().check.text:find(str,1,true)~=nil end
    bob.state,bob.intent,bob.counter,bob.offer,bob.resale,bob.unread="agreed",nil,nil,800000,1100000,2
    tradeBox={};partner="Stranger";fire("TRADE_SHOW");step(.3);check("no chat for a stranger",not (window() and window():IsShown()));fire("TRADE_CLOSED")
    partner="Bob";fire("TRADE_SHOW");step(.3)
    local w=window()
    check("the chat opens beside the trade",w and w:IsShown() and w.point[1]=="TOPLEFT" and w.point[2]==TradeFrame and w.point[3]=="TOPRIGHT")
    check("with price and profit",w.name.text=="Bob" and w.price.title.text=="Agreed price" and w.price.value.text==S.ink("head","80g") and w.profit.value.text:find("+24g 50s",1,true)~=nil,w.profit.value.text)
    local seen=false;for _,f in ipairs(frames) do if f.t and f:IsVisible() and f.t.text=="150g" then local top=f;while top.parent and top~=w do top=top.parent end;if top==w then seen=true end end end
    check("and the whole conversation",seen);check("which is then read",bob.unread==nil)
    offer(100,800000);check("a matching trade is confirmed",says("This trade matches: 1x for 80g."),w.check.text)
    offer(100,900000);check("paying too much is flagged",says("CAREFUL: you are paying 90g for 1x, not 80g."),w.check.text)
    offer(102,800000);check("another item is flagged",says("CAREFUL: this trade is for "..names[102]),w.check.text);offer()
    fire("CHAT_MSG_WHISPER","one sec","Bob-TestRealm");step(.3);check("new whispers appear",bob.unread==nil and visible("one sec")~=nil)
    local n=#chat
    w.reply:SetText("take your time");w.reply.script.OnEnterPressed(w.reply);step(.2);check("replies can be sent",#chat==n+1 and chat[#chat].to=="Bob" and w.reply.text=="",#chat-n);deliver()
    if SHOT then S.toggle();step(.2);w.point={"TOPLEFT",560,-120};drawPage(SHOT("trade"));S.toggle();step(.2) end
    for _,x in ipairs({{"yes",nil,"They accept","80g"},{"price",850000,"They want","85g"},{"question",nil,"Your offer","80g"}}) do
        bob.state,bob.intent,bob.counter="replied",x[1],x[2];step(1)
        check("price while not agreed: "..x[1],w.price.title.text==x[3] and w.price.value.text==S.ink("head",x[4]),w.price.title.text)
    end
    TradeFrame.right=900;step(1);check("on the left when there is no room",w.point[1]=="TOPRIGHT" and w.point[3]=="TOPLEFT")
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    S.hideTradeChat();step(.3);check("it can be closed",not w:IsShown())
    fire("TRADE_CLOSED");fire("TRADE_SHOW");step(.3);check("and is back at the next trade",w:IsShown())
    fire("TRADE_CLOSED");step(.3);check("it closes with the trade",not w:IsShown())
    for k in pairs(bob) do bob[k]=nil end;for k,v in pairs(keep) do bob[k]=v end
    -- WoW Forever: no realms, and UnitName gives the surname as its second value.
    local list,realm,normal,lots=S.threads(),GetRealmName,GetNormalizedRealmName,{}
    local saved={};for i,t in ipairs(list) do saved[i]=t end
    for i=#list,1,-1 do list[i]=nil end
    for i,l in ipairs(S.lots()) do lots[i]=l end
    GetRealmName=function() return "" end;GetNormalizedRealmName=GetRealmName
    local avilla={key="avilla holyblade-",seller="Avilla Holyblade",id=100,name=names[100],offer=800000,max=900000,resale=1100000,ask=1000000,state="agreed",at=S.now(),msgs={{text="ok",at=S.now()}}}
    list[1]=avilla
    partner,surname="Avilla","Holyblade";fire("TRADE_SHOW");step(.3)
    check("a surname is not a realm",w:IsShown() and w.name.text=="Avilla Holyblade")
    tradeBox={id=100,name=names[100],gold=900000};fire("TRADE_ACCEPT_UPDATE",0,1)
    check("the trade is compared with the deal",printed[#printed]:find("You agreed 80g",1,true)~=nil)
    tradeBox.gold=800000;fire("TRADE_ACCEPT_UPDATE",1,1);tradeBox={};fire("TRADE_CLOSED");fire("UI_INFO_MESSAGE",1,"Trade complete.")
    check("the purchase has the full name",S.lots()[1].from=="Avilla Holyblade" and avilla.state=="bought",S.lots()[1].from)
    partner,surname="Avilla","Other";fire("TRADE_SHOW");step(.3);check("another surname is another player",not w:IsShown());fire("TRADE_CLOSED")
    partner,surname="Avilla",nil;TradeFrameRecipientNameText={GetText=function() return "Avilla Holyblade" end}
    fire("TRADE_SHOW");step(.3);check("the window title helps out",w:IsShown());fire("TRADE_CLOSED");TradeFrameRecipientNameText=nil
    partner=nil;fire("TRADE_SHOW");step(.3);check("no name yet",not w:IsShown());partner,surname="Avilla","Holyblade";step(1);check("a late name still opens it",w:IsShown());fire("TRADE_CLOSED");step(.3)
    S.lots()[1].from="Avilla-Holyblade";fire("PLAYER_LOGIN");check("old purchases are repaired",S.lots()[1].from=="Avilla Holyblade")
    -- Many whispers without an answer do not push out a chat with one.
    for i=1,530 do S.touch({key="q"..i.."-",seller="Q"..i,id=100,state="sent",msgs={{me=true,text="hi",at=S.now()}}}) end
    check("chats with a reply are kept",#list==501 and S.thread("Avilla Holyblade")==avilla and S.thread("Q530")~=nil and S.thread("Q31")~=nil and S.thread("Q30")==nil,#list)
    -- And many answered chats do not push out an offer that waits.
    for i=1,230 do S.touch({key="r"..i.."-",seller="R"..i,id=100,state=i==40 and "closed" or "replied",msgs={{text="hi",at=S.now()}}}) end
    check("offers waiting for a reply are kept",#list==700 and S.thread("Q31")~=nil and S.thread("R230")~=nil and S.thread("R1")==nil,#list)
    check("closed chats go first",S.thread("R40")==nil and S.thread("R30")~=nil and S.thread("R29")==nil)
    GetRealmName,GetNormalizedRealmName,partner,surname=realm,normal,"Bob",nil
    for i=#list,1,-1 do list[i]=nil end;for i,t in ipairs(saved) do list[i]=t end
    local now=S.lots();for i=#now,1,-1 do now[i]=nil end;for i,l in ipairs(lots) do now[i]=l end
    S.historyChanged();S.refresh();step(.2)
end
C_AuctionHouse.PlaceBid(55,777700);fire("AUCTION_HOUSE_PURCHASE_COMPLETED",55)
check("auction purchase recorded",S.cost(102)==777700,S.cost(102))

-- Closing chats ------------------------------------------------------------------
do
    local list=S.threads()
    local function row(t) for _,f in ipairs(frames) do if f.thread==t and f.badge and f:IsVisible() then return f end end end
    local function press(b) b.script.OnClick(b);step(.2) end
    local function tab(name) for _,f in ipairs(frames) do if f.kind=="Button" and f.text==name and f:IsVisible() then press(f);return end end error("no tab "..name) end
    local saved={};for i,t in ipairs(list) do saved[i]=t end
    for i=#list,1,-1 do list[i]=nil end
    local function new(name,state,age,unread)
        local t={key=S.playerKey(name),seller=name,msgs={{text="hi",at=S.now()-age}},id=100,name=names[100],ask=1000000,offer=800000,max=900000,resale=1100000,state=state,at=S.now()-age,unread=unread}
        list[#list+1]=t
        return t
    end
    local a,b,c=new("Ca","sent",60),new("Cb","sent",60),new("Cc","sent",60)
    -- Only sellers who replied are listed.
    local quiet=new("Quiet","sent",90000);quiet.msgs[1].me=true
    click("Chats");S.showThread(b);step(.2)
    check("no reply, not listed",row(quiet)==nil and row(a)~=nil)
    check("no reply, not counted as old",#S.oldChats()==0)
    searchBox:SetText("quiet");searchBox.script.OnTextChanged(searchBox,true);step(.2)
    check("search does not list it either",row(quiet)==nil)
    searchBox:SetText("");searchBox.script.OnTextChanged(searchBox,true)
    list[1],list[2],list[3]=nil,nil,nil;list[1],list[4]=quiet,nil;step(.2);S.refresh();step(.2)
    check("says nobody replied yet",visible("No replies yet.")~=nil)
    fire("CHAT_MSG_WHISPER","hm","Quiet-TestRealm");step(.2);check("a first reply lists it",row(quiet)~=nil)
    list[1],list[2],list[3]=a,b,c;S.showThread(b);step(.2)
    GameTooltip:Hide();check("no tidy button without old chats",visible("Close ")==nil)
    local n=#chat
    press(row(b).close)
    check("row x closes",b.state=="closed" and row(b)==nil and row(a)~=nil)
    check("next chat takes its place",visible("Message Cc")~=nil)
    press(row(a).close);check("closing another chat keeps yours open",visible("Message Cc")~=nil and a.state=="closed")
    local function tool(title) for _,f in ipairs(frames) do if f.kind=="Button" and f.title==title and f:IsVisible() then return f end end end
    tool("Close chat").script.OnClick();step(.2);check("all closed",visible("No open chats.")~=nil and visible("Sellers appear here")~=nil)
    check("closing sends nothing",#chat==n)
    click("Closed (");check("closed chats are behind a button below the list",row(a) and row(b) and row(c) and not row(a).close:IsVisible())
    press(row(b));local was=b.state
    press(tool("Add to known flippers"));check("a flipper is added from the chat",S.db.flippers[b.key]==b.seller and tool("Remove from known flippers")~=nil and b.state==was,S.db.flippers[b.key])
    check("and gets no offers",S.sellerBlock({seller=b.seller,price=100},50,b.id)=="Known flipper")
    if SHOT then drawPage(SHOT("chat-flipper")) end
    press(tool("Remove from known flippers"));check("and taken off again",S.db.flippers[b.key]==nil and tool("Add to known flippers")~=nil)
    press(tool("Pin"));tab("Pinned");check("pinning a closed chat opens it in its tab",b.pinned==true and b.state=="sent" and row(b)~=nil and row(a)==nil and tool("Unpin")~=nil)
    if SHOT then drawPage(SHOT("pinned")) end
    do
        local at=b.at;b.at,b.state=S.now()-90000,"sent";check("pinned chats are not tidied up",#S.oldChats()==0)
        b.pinned=nil;check("unpinned ones are",S.oldChats()[1]==b);b.pinned,b.at,b.state=true,at,"sent"
        -- A full list drops the oldest that is not pinned.
        local keep={};for i,t in ipairs(list) do keep[i]=t end
        for i=#list,1,-1 do list[i]=nil end
        for i=1,200 do new("Many"..i,"sent",60) end;list[200]=b
        local last=list[199];S.touch(new("Extra","sent",0))
        local has={};for _,t in ipairs(list) do has[t]=true end
        check("a full list keeps pinned chats",#list==200 and has[b] and not has[last])
        for i=#list,1,-1 do list[i]=nil end;for i,t in ipairs(keep) do list[i]=t end
        S.refresh();step(.2)
    end
    press(tool("Unpin"));check("unpinned again",not b.pinned and row(b)==nil and b.state=="sent");press(tool("Pin"))
    press(row(b).close);check("closing takes out the pin",not b.pinned and b.state=="closed" and row(b)==nil)
    b.pinned=true;a.pinned,a.state=true,"replied";fire("PLAYER_LOGIN");check("closed chats from before are unpinned too",not b.pinned and a.pinned);a.pinned,a.state=nil,"closed"
    click("Closed (");check("and it is with the closed chats",row(b)~=nil);press(row(b))
    press(tool("Reopen"));check("reopened",b.state=="sent" and row(b)==nil);tab("All");check("back in the list",row(b)~=nil)
    do -- Written off by hand.
        local d=new("Nerd","replied",60);S.showThread(d);step(.2)
        local line={seller="Nerd",price=9e9}
        local contacts,sent=S.db.contacts,#chat
        S.db.contacts={}
        GameTooltip:Hide();check("an unclear answer is no refusal",not S.declined(d) and visible("Declined")==nil and tool("Mark as declined")~=nil)
        local b1=tool("Mark as declined");b1.script.OnEnter(b1);check("the button explains itself",visible("Mark as declined")~=nil)
        press(b1)
        check("a seller can be marked as declined",S.declined(d) and visible("Declined")~=nil and tool("Not declined")~=nil and #chat==sent and d.state=="replied")
        check("they are skipped for that item",S.sellerBlock(line,1,100)=="Said no to "..S.money(800000) and S.sellerBlock(line,1,101)~="Said no to "..S.money(800000))
        if SHOT then drawPage(SHOT("declined")) end
        press(tool("Close chat"));check("also after the chat is closed",d.state=="closed" and S.sellerBlock(line,1,100)=="Said no to "..S.money(800000))
        S.showThread(d);step(.2);press(tool("Not declined"));check("and can be taken back",not S.declined(d) and S.sellerBlock(line,1,100)==nil)
        S.setDeclined(d,true);fire("CHAT_MSG_WHISPER","ok 120g","Nerd-TestRealm");step(.2);check("naming a price lifts it",not S.declined(d))
        d.state="agreed";S.setDeclined(d,true);check("a deal that fell through is not counted as agreed",d.state=="replied")
        press(tool("Block"));check("block from the chat",S.db.blocked[d.key]~=nil and tool("Unblock")~=nil);press(tool("Unblock"));check("unblock",S.db.blocked[d.key]==nil)
        S.db.asked[100][d.key]=nil;S.db.contacts=contacts
        for i,t in ipairs(list) do if t==d then table.remove(list,i);break end end
        S.showThread(b);step(.2)
    end
    fire("CHAT_MSG_WHISPER","yes","Ca-TestRealm");step(.2);check("a reply reopens",a.state=="replied" and row(a)~=nil)
    -- Bulk close
    local day=90000
    local old,off,read=new("Old","sent",day),new("Off","offline",day),new("Read","replied",day)
    local deal,unread,got=new("Deal","agreed",day),new("Unread","replied",day,1),new("Got","bought",day)
    local owned=S.committed(100)
    for i=1,4 do new("Fill"..i,"sent",60) end
    S.refresh();step(.2)
    local shownRows=0;for _,f in ipairs(frames) do if f.thread and f.badge and f:IsVisible() then shownRows=shownRows+1 end end
    check("list stays full beside the button",shownRows==7,shownRows)
    if DUMP_TIDY then drawPage(DUMP_TIDY) end
    if SHOT then drawPage(SHOT("tidy")) end
    S.showThread(old);step(.2);n=#chat
    check("bulk close counts",click("Close 4 old"))
    check("old chats closed",old.state=="closed" and off.state=="closed" and read.state=="closed" and got.state=="closed")
    check("deals, unread and recent chats stay",deal.state=="agreed" and unread.state=="replied" and b.state=="sent")
    check("bulk close sends nothing",#chat==n and visible("Close 4 old")==nil and visible("Message Old")==nil)
    check("closed purchases still count",S.committed(100)==owned,S.committed(100))
    fire("CHAT_MSG_WHISPER","thanks","Got-TestRealm");check("a bought chat reopens as bought",got.state=="bought")
    fire("CHAT_MSG_WHISPER","stop whispering me","Off-TestRealm");step(.2)
    check("closed but unread stays visible",off.state=="closed" and off.unread and visible("Off")~=nil)
    S.db.blocked[off.key]=nil
    for i=#list,1,-1 do list[i]=nil end
    for i,t in ipairs(saved) do list[i]=t end
    S.showThread(bob);step(.2)
end

-- Listings that are gone ----------------------------------------------------------
do
    local threads=S.threads();local saved={};for i,t in ipairs(threads) do saved[i]=t end;for i=#threads,1,-1 do threads[i]=nil end
    local at,keep,contacts=S.atAH,books[100],S.db.contacts
    local real,full,sent=C_AuctionHouse.SendSearchQuery,C_AuctionHouse.HasFullItemSearchResults,0
    C_AuctionHouse.SendSearchQuery=function(...) sent=sent+1;return real(...) end
    local function new(name,state,id)
        local t={key=S.playerKey(name.."-TestRealm"),seller=name.."-TestRealm",msgs={{text="uh was hoping for 200",at=S.now()-60}},id=id or 100,name=names[id or 100],ask=1000000,offer=800000,max=900000,resale=1200000,state=state,at=S.now()-60}
        threads[#threads+1]=t;return t
    end
    local function row(t) for _,f in ipairs(frames) do if f.thread==t and f.badge and f:IsVisible() then return f end end end
    -- Long enough for the next check. The house stays shut meanwhile, because nothing answers here while time passes.
    local function wait() local on=S.atAH;S.atAH=false;step(121);S.atAH=on;step(.3) end
    local function look() wait();for _=1,30 do deliver() end end
    local function up(...) books[100]={};for i,name in ipairs({...}) do books[100][i]=listing(i,100,1000000,name) end end
    local a,b,deal,yes=new("Ann","replied"),new("Ben","replied"),new("Dee","agreed"),new("Yve","replied");yes.intent="yes"
    S.atAH=false;up("Zed");click("Chats");S.showThread(a);look();check("listings are not checked away from the auction house",sent==0 and not S.listingSold(a))
    GameTooltip:Hide();S.atAH=true;up("Ann","Ben");look()
    check("a listing that is up keeps the prices",sent==1 and not S.listingSold(a) and visible("Their listing")~=nil and visible("Listing sold")==nil,sent)
    step(60);for _=1,3 do deliver() end;check("not checked again right away",sent==1,sent)
    up("Ben");look()
    check("a listing that is gone counts as sold",S.listingSold(a) and not S.listingSold(b))
    check("it replaces the prices",visible("Listing sold")~=nil and visible("Their listing")==nil and visible("Your limit")==nil and visible("7D avg")==nil)
    check("and the last message in the list",row(a).last.text==S.ink("warn","Listing sold") and row(b).last.text:find("hoping",1,true)~=nil,row(a).last.text)
    check("a deal or a yes keeps its prices",deal.gone and yes.gone and not S.listingSold(deal) and not S.listingSold(yes))
    if SHOT then drawPage(SHOT("gone")) end
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    a.unread=1;S.showThread(b);a.unread=1;step(.2);check("an unread message is shown first",row(a).last.text:find("hoping",1,true)~=nil and visible("Their listing")~=nil)
    S.showThread(a);step(.2);check("until it is read",row(a).last.text==S.ink("warn","Listing sold"))
    up("Ann","Ben");look();check("listed again brings the prices back",not S.listingSold(a) and visible("Their listing")~=nil)
    -- What cannot be known is not claimed.
    books[100]={listing(1,100,1000000,"Ben"),listing(2,100,1000000)};look();check("a listing without a seller could be theirs",not S.listingSold(a))
    C_AuctionHouse.HasFullItemSearchResults=function() return false end;C_AuctionHouse.RequestMoreItemSearchResults=function(k) queue[#queue+1]=function() fire("ITEM_SEARCH_RESULTS_ADDED",k) end end
    up("Ben");look();check("nor when there is more to read",not S.listingSold(a));C_AuctionHouse.HasFullItemSearchResults=full
    browse.commodity=true;look();check("nor for stackable items",not S.listingSold(a));browse.commodity=false
    -- Gear is kept under its item level. Under the wrong one nothing is found, which must not look like a sale.
    local info,count,asked=C_Item.GetItemInfo,C_AuctionHouse.GetNumItemSearchResults,{}
    names[204]="Big Axe";C_Item.GetItemInfo=function(id) local x,y,z=info(id);return x,y,z,id==204 and 60 or nil end
    C_AuctionHouse.GetNumItemSearchResults=function(k) if k.itemID==204 then asked[#asked+1]=k.itemLevel;return k.itemLevel==0 and #books[204] or 0 end return count(k) end
    local axe=new("Axel","replied",204);books[204]={listing(1,204,1000000,"Axel")};S.showThread(axe);look()
    check("the other item level is tried too",asked[1]==60 and asked[#asked]==0 and not S.listingSold(axe),table.concat(asked,","))
    books[204]={};look();check("gone under both levels",S.listingSold(axe))
    C_Item.GetItemInfo,C_AuctionHouse.GetNumItemSearchResults,names[204],books[204]=info,count,nil,nil;table.remove(threads)
    do -- Clean up
        local function no(t) S.db.asked[100]=S.db.asked[100] or {};S.db.asked[100][t.key]={at=S.now(),offer=800000,no=800000} end
        local all={}
        for _,n in ipairs({"Nay","Pin","Unr","Wait","Bot"}) do all[n]=new(n,n=="Wait" and "sent" or n=="Bot" and "bought" or "replied");no(all[n]) end
        all.Pin.pinned,all.Unr.unread=true,1
        up("Ben","Nay","Pin","Unr","Wait","Bot");S.showThread(a);look();check("one sold, one declined",S.listingSold(a) and #S.deadChats()==2,#S.deadChats())
        local before=#chat
        if SHOT then drawPage(SHOT("cleanup")) end
        b.at=S.now()-90000;S.refresh();step(.2);check("fits beside old chats",visible("Clean up (2)")~=nil and visible("Close 1 old")~=nil and visible("Closed")~=nil)
        if SHOT then drawPage(SHOT("cleanup-old")) end
        b.at=S.now()-60;S.refresh();step(.2)
        check("clean up closes them",click("Clean up (2)") and a.state=="closed" and all.Nay.state=="closed" and visible("Closed (2)")~=nil and visible("Message Ann")==nil)
        check("everything else stays",b.state=="replied" and deal.state=="agreed" and yes.state=="replied" and all.Pin.state=="replied" and all.Unr.state=="replied" and all.Wait.state=="sent" and all.Bot.state=="bought")
        check("nothing is sent and the button rests",#chat==before and visible("Clean up").text=="Clean up" and not click("Clean up"))
        for _,t in pairs(all) do S.db.asked[100][t.key]=nil;for i,x in ipairs(threads) do if x==t then table.remove(threads,i);break end end end
        S.reopen(a);step(.2)
    end
    -- Told by the seller, and a new offer starts over.
    up("Ann","Ben");S.showThread(a);look();fire("CHAT_MSG_WHISPER","sorry already sold","Ann-TestRealm");step(.2);check("the seller says it sold",S.listingSold(a))
    a.state,a.was="closed","replied";check("also when the chat is closed",S.listingSold(a));a.was="bought";check("not for what you bought",not S.listingSold(a));a.state,a.was="replied",nil
    S.db.contacts={};up("Ben");look();check("still gone",S.listingSold(a))
    browse.results={{itemKey={itemID=100,itemLevel=0,itemSuffix=0}}};up("Ann");S.findSellers(S.items[100],850000);step(.2);deliver();deliver();step(.2)
    check("a search in Deals tells too",not S.listingSold(a) and S.listingSold(b))
    C_AuctionHouse.SendSearchQuery,books[100],S.db.contacts,S.atAH,S.offer=real,keep,contacts,at,nil
    for i=#threads,1,-1 do threads[i]=nil end;for i,t in ipairs(saved) do threads[i]=t end
    S.showThread(saved[1]);step(.2)
end

-- Replies to an offer whose chat is gone ------------------------------------------
do
    local list,threads=S.externals(),S.threads()
    local asked,mine,lots,contacts=S.db.asked,S.db.mine[S.me],S.db.lots[S.me],S.db.contacts
    local savedE,savedT={},{};for i,t in ipairs(list) do savedE[i]=t end;for i,t in ipairs(threads) do savedT[i]=t end
    local function clear() for i=#list,1,-1 do list[i]=nil end;for i=#threads,1,-1 do threads[i]=nil end end
    local function key(name) return S.playerKey(name) end
    local function says(name,text) fire("CHAT_MSG_WHISPER",text,name.."-TestRealm");step(.2) end
    local function sell(id,price) S.db.mine[S.me]=id and {{id=id,name=names[id],price=price,qty=1,till=S.now()+9000}} or {} end
    local function offer(name,x) x.at,x.offer=S.now()-(x.ago or 240),x.offer or 800000;x.ago=nil;S.db.asked[x.id or 100]=S.db.asked[x.id or 100] or {};S.db.asked[x.id or 100][key(name)]=x;x.id=nil end
    clear();S.db.asked,S.db.lots[S.me]={},{};sell()
    offer("Dude",{ask=1000000,me=S.me});says("Dude","95g")
    local t=S.thread("Dude")
    check("the item and your price come back",t and not t.external and #list==0 and t.id==100 and t.name==names[100] and t.offer==800000 and t.ask==1000000 and t.state=="replied" and t.intent=="price" and t.counter==950000)
    check("with the limit and the next step",t.resale>0 and t.max>=t.offer and t.max<=t.ask and S.suggest(t)~=nil and S.followUps(t)~=nil)
    click("Chats");S.showThread(t);step(.2);check("the chat shows them",visible("Not about one of your auctions")==nil and visible("Their listing")~=nil and visible("80g")~=nil)
    -- Saved before their price was remembered.
    offer("Old",{});says("Old","no thanks");t=S.thread("Old");S.showThread(t);step(.2)
    check("works without their price",t and t.ask==nil and t.offer==800000 and S.declined(t) and S.stateLabel(t)=="Declined")
    S.noteListings(100,{rows={{seller="Old-TestRealm",price=990000},{seller="Old-TestRealm",price=1200000}},hidden=0});check("the auction house tells it",t.ask==990000)
    offer("Week",{ago=8*86400});says("Week","hi");check("not after a week",S.thread("Week")==nil and list[1].seller=="Week-TestRealm")
    offer("Alt",{me="other"});says("Alt","hi");check("not for another character",S.thread("Alt")==nil)
    offer("Off",{offline=true});says("Off","hi");check("not if it never arrived",S.thread("Off")==nil)
    S.db.blocked[key("Bad")]="Bad";offer("Bad",{});says("Bad","hi");check("not for blocked players",S.thread("Bad")==nil and #list==3);S.db.blocked[key("Bad")]=nil
    offer("Two",{id=101,ago=600,offer=300000});offer("Two",{ago=60});says("Two","ok");check("the last offer counts",S.thread("Two").id==100 and S.thread("Two").intent=="yes")
    -- They can also want something of yours.
    sell(102,5000000)
    offer("Buy",{});says("Buy","450g for "..itemLink(102).."?");check("a buyer of your auction stays one",S.thread("Buy")==nil and list[1].id==102 and list[1].external)
    offer("Buy2",{});says("Buy2","is the "..names[102]:lower().." for sale? 450g");check("also by name",S.thread("Buy2")==nil and list[1].id==102)
    offer("Vague",{});says("Vague","90g, saving for an axe");check("one short word is not enough",S.thread("Vague").id==100);table.remove(threads,1)
    says("Buy2","460g then");check("and in the next message",S.thread("Buy2")==nil and list[1].counter==4600000)
    offer("Both",{});says("Both","90g for the libram");check("naming your offer's item is an answer",S.thread("Both").id==100)
    local buyer=list[1];buyer.at=S.now()-900;offer("Buy2",{});says("Buy2","85g ok?");check("a later offer to a buyer is a chat of its own",S.thread("Buy2").id==100 and buyer.id==102 and buyer.external)
    -- What you typed in the normal chat meanwhile is there too.
    offer("Typed",{});fire("CHAT_MSG_WHISPER_INFORM","still there?","Typed-TestRealm");says("Typed","yes");t=S.thread("Typed");check("your own whispers come along",t and #t.msgs==2 and t.msgs[1].me and t.id==100)
    -- Chats that lost their offer already are repaired at login.
    clear();S.db.asked={};sell()
    local now=S.now()
    local function lost(name,state,...) local x={key=key(name),seller=name.."-TestRealm",external=true,state=state,at=now-10,msgs={}}
        for i,m in ipairs({...}) do x.msgs[i]={text=m:gsub("^> ",""),me=m:find("^> ") and true or nil,at=now-100+i} end list[#list+1]=x return x end
    local bought,price,shut,friend=lost("Dartok","replied","I'd do like 95g","> 90g?","Ok. I'm in Strath right now","call it 20 minutes","> take care!"),lost("Dude","replied","95"),lost("Shut","closed","no ty"),lost("Friend","replied","hey")
    bought.pinned,price.unread,price.at=true,1,now-5
    for _,n in ipairs({"Dartok","Dude","Shut"}) do offer(n,{}) end
    S.db.lots[S.me]={{id=100,name=names[100],cost=950000,qty=1,at=now-20,from="Dartok-TestRealm"}}
    fire("PLAYER_LOGIN");step(.2)
    check("lost chats are repaired",#list==1 and list[1]==friend and friend.external and #threads==3 and threads[1]==price and price.id==100 and price.state=="replied" and price.counter==950000 and price.unread==1 and not price.external)
    check("a purchase since then counts",bought.id==100 and bought.state=="bought" and bought.offer==950000 and bought.pinned and #bought.msgs==5)
    check("closed ones stay closed",shut.state=="closed" and shut.was=="replied" and shut.id==100 and S.declined(shut))
    fire("PLAYER_LOGIN");check("once is enough",#list==1 and #threads==3)
    S.showThread(bought);step(.2);S.showThread(price);step(.2);if SHOT then drawPage(SHOT("restored")) end
    clear();for i,t in ipairs(savedE) do list[i]=t end;for i,t in ipairs(savedT) do threads[i]=t end
    S.db.asked,S.db.mine[S.me],S.db.lots[S.me],S.db.contacts=asked,mine,lots,contacts;S.showThread(savedT[1]);step(.2)
end

-- Buyers of your auctions ---------------------------------------------------------
do
    local list,real=S.externals(),S.db.lots[S.me]
    local threads=S.threads();local saved={};for i,t in ipairs(threads) do saved[i]=t end;for i=#threads,1,-1 do threads[i]=nil end
    local function press(b) b.script.OnClick(b);step(.2) end
    local function tab(name) for _,f in ipairs(frames) do if f.kind=="Button" and f.text==name and f:IsVisible() then press(f);return true end end end
    local function row(t) for _,f in ipairs(frames) do if f.thread==t and f.badge and f:IsVisible() then return f end end end
    local function tool(title) for _,f in ipairs(frames) do if f.kind=="Button" and f.title==title and f:IsVisible() then return f end end end
    local function says(name,text) fire("CHAT_MSG_WHISPER",text,name.."-TestRealm");step(.2);return list[1] and list[1].seller==name.."-TestRealm" and list[1] or nil end
    -- The number on the External tab.
    local function news() for _,f in ipairs(frames) do if f.kind=="FontString" and f.parent.parent and f.parent.parent.text=="External" and f:IsVisible() then return f.text end end end
    S.db.mine[S.me]={};S.showThread(nil or saved[1]);click("Chats");tab("All")
    tab("External");check("says how to start",visible("Nobody has whispered you yet")~=nil and visible("Open the auction house once")~=nil)
    local e=says("Early","would you take 90g for the libram?");check("anyone who whispers is listed",e and e.external and not e.id and row(e)~=nil and visible(S.ink("muted","Whisper"))~=nil)
    press(row(e));check("without an item there are no prices",visible("Not about one of your auctions so far")~=nil and visible("Your listing")==nil and visible("After the cut")==nil)
    if SHOT then drawPage(SHOT("whisper")) end
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    searchBox:SetText("libram");searchBox.script.OnTextChanged(searchBox,true);step(.2);check("search copes without an item",row(e)==nil);searchBox:SetText("early");searchBox.script.OnTextChanged(searchBox,true);step(.2);check("and finds the name",row(e)~=nil)
    searchBox:SetText("");searchBox.script.OnTextChanged(searchBox,true);list[1]=nil;S.showThread(saved[1])
    -- The auction house tells which auctions are yours.
    browse.owned={{auctionID=1,itemKey={itemID=100},itemLink=itemLink(100),status=0,quantity=1,buyoutAmount=1000000,timeLeftSeconds=7200},
        {auctionID=2,itemKey={itemID=102},itemLink=itemLink(102),status=0,quantity=1,buyoutAmount=5000000,timeLeftSeconds=7200},
        {auctionID=3,itemKey={itemID=101},itemLink=itemLink(101),status=1,quantity=1,buyoutAmount=400000}}
    fire("AUCTION_HOUSE_CLOSED");fire("AUCTION_HOUSE_SHOW");for _=1,3 do step(.2);deliver() end
    check("your auctions are read, without the sold ones",#S.listings()==2 and S.listings()[1].id==100 and S.listings()[1].price==1000000 and S.listings()[1].name==names[100],#S.listings())
    click("Chats");tab("External");check("nobody yet",visible("Nobody has whispered you")~=nil and visible("Open the auction house once")==nil)
    local function about(text) local l,p=S.readOffer(text);return l and l.id,p end
    local function is(text,id,price) local a,b=about(text);check("buyer: "..text,a==id and b==price,tostring(a).." "..tostring(b)) end
    is("would you take 90g for the libram?",100,900000);is("hey is "..itemLink(100).." still up",100);is("80g for "..itemLink(100).."?",100,800000)
    is("400g for the axe",102,4000000);is("libram still for sale?",100);is("would you take 95 for your auction",100,950000);is("i'll give you 450g cod",102,4500000)
    is("nice axe");is("lfg deadmines");is("can you lend me 95g");is("WTS "..itemLink(100).." 90g");is("buy "..itemLink(101).."? 40g");is("want to join our guild?");is("want to buy a boost for 5g?");is("is it still on the ah")
    do -- Two listings with prices close together: only a link or a name changes the item.
        local mine,lots=S.db.mine[S.me],S.db.lots[S.me]
        names[301],names[302],names[303]="Jeweled Amulet of Cainwyn","Plans: Sageblade","Odd Sword"
        local function sell(...) S.db.mine[S.me]={};for i,l in ipairs({...}) do S.db.mine[S.me][i]={id=l[1],name=names[l[1]],price=l[2],qty=1,till=S.now()+9000} end end
        local function drop(t) for i,x in ipairs(list) do if x==t then table.remove(list,i);break end end end
        local later={"eh, sorry 150 is really the limit. ty for your time though!","i'd still take it for 150 if you dont sell it","what are your plans? i can offer 150","is it listed on the ah?"}
        sell({302,1430000},{301,1800000});S.db.lots[S.me]={}
        local t=says("Apples",itemLink(301).." give ya 150 for this!")
        check("a linked item is the one they mean",t.id==301 and t.counter==1500000 and t.ask==1800000)
        for _,m in ipairs(later) do says("Apples",m);check("still the amulet: "..m,t.id==301 and t.ask==1800000 and t.counter==1500000,t.name) end
        S.showThread(t);step(.2);check("the card shows the amulet",visible("Jeweled Amulet of Cainwyn")~=nil and visible("Sageblade")==nil)
        says("Apples","how about the sageblade for 120g?");check("naming another listing changes it",t.id==302 and t.counter==1200000)
        says("Apples","no wait, "..itemLink(301));check("so does a link",t.id==301 and t.counter==nil and t.ask==1800000);drop(t)
        -- The amulet is no longer listed.
        sell({302,1430000});S.db.lots[S.me]={{id=301,name=names[301],cost=1400000,qty=1,at=S.now()-60}}
        t=says("Apples",itemLink(301).." give ya 150 for this!");for _,m in ipairs(later) do says("Apples",m) end
        check("something you bought but did not list",t.id==301 and t.ask==nil and t.counter==1500000 and t.name==names[301],t.name)
        S.showThread(t);step(.2);check("shows without a listing price",visible("Your listing")~=nil and visible(S.ink("good","+10g"))~=nil);drop(t)
        t=says("Apples","buy my "..itemLink(303).."? 150g");for _,m in ipairs(later) do says("Apples",m) end
        check("something that is not yours is not mixed up either",t.id==nil and t.counter==nil,t.name)
        says("Apples","would you do 120 for the sageblade");check("until they name yours",t.id==302 and t.counter==1200000);drop(t)
        -- Chats that were wrong already.
        t=says("Apples",itemLink(301).." give ya 150 for this!");says("Apples",later[1]);t.id,t.name,t.ask=302,names[302],1430000
        local fine=says("Pears","150 for your sageblade?");S.db.linksRead=nil;fire("PLAYER_LOGIN");step(.2)
        check("a mixed up chat is repaired once",t.id==301 and t.name==names[301] and t.counter==1500000 and fine.id==302 and fine.counter==1500000 and S.db.linksRead[S.me])
        drop(t);drop(fine);S.db.mine[S.me],S.db.lots[S.me]=mine,lots;S.showThread(saved[1]);step(.2)
    end
    -- What was said before belongs to the chat too.
    local unread=S.unread()
    local t=says("Buyer","hello there");check("small talk opens a chat without an item",t and t.external and not t.id and S.unread()==unread+1)
    t=says("Buyer","would you take 90g for the libram?")
    check("an offer for your auction adds the item",t and t.external and #t.msgs==2 and t.msgs[1].text=="hello there" and t.id==100 and t.ask==1000000 and t.counter==900000 and t.unread==2)
    check("it is no seller",S.thread("Buyer")==nil and S.askedBefore(100,"Buyer")==nil and S.committed(100)==0 and S.suggest(t)==nil and S.followUps(t)==nil)
    check("the tab counts what is new",news()=="1" and row(t)~=nil and visible(S.ink("sold","Buyer"))~=nil)
    S.db.lots[S.me]={{id=100,name=names[100],cost=700000,qty=1,at=S.now()-60},{id=100,name=names[100],cost=750000,qty=1,at=S.now()-90}}
    press(row(t));check("the card is about your auction",visible("Your listing")~=nil and visible("Their offer")~=nil and visible("95g")~=nil and visible("75g")~=nil and visible(S.ink("good","+15g"))~=nil and visible("Your limit")==nil)
    check("no declined button",news()==nil and tool("Mark as declined")==nil and tool("Pin")~=nil)
    says("Buyer","ok 96g then");check("a higher offer is updated",t.counter==960000 and visible(S.ink("good","96g"))~=nil)
    if SHOT then drawPage(SHOT("external")) end
    local ok=S.whisper(t,"sure, come to org");deliver();check("you can answer",ok and t.msgs[#t.msgs].me and #t.outbox==0 and t.state=="replied" and S.askedBefore(100,"Buyer")==nil)
    offline[t.seller]=true;S.whisper(t,"there?");deliver();check("offline buyers are shown",t.outbox[1].failed~=nil and S.askedBefore(100,"Buyer")==nil);offline[t.seller]=nil;t.outbox={}
    -- Sellers and buyers together under All.
    local seller={key="shop-testrealm",seller="Shop",msgs={{text="yes",at=S.now()-5}},id=101,name=names[101],ask=500000,offer=400000,max=450000,resale=600000,state="replied",at=S.now()-5}
    threads[1]=seller;S.refresh();step(.2)
    check("External lists only buyers",row(seller)==nil and row(t)~=nil);tab("All");check("All lists both",row(seller)~=nil and row(t)~=nil and S.allChats()[1]==t)
    press(row(seller));check("a seller has their own card again",visible("Their listing")~=nil and visible("Your listing")==nil and tool("Mark as declined")~=nil)
    press(row(t).close);check("a closed buyer leaves the list",row(t)==nil and t.state=="closed" and visible("Closed (1)")~=nil)
    click("Closed (1)");check("the button shows closed chats",row(t)~=nil and row(seller)==nil);click("Closed (1)");check("and goes back",row(t)==nil and row(seller)~=nil)
    says("Buyer","still there?");check("a new whisper brings it back",t.state=="replied" and row(t)~=nil)
    -- Your own whisper to a friend is the start of the chat when they answer.
    fire("CHAT_MSG_WHISPER_INFORM","yo","Friend-TestRealm");check("your own whisper opens nothing",#list==1)
    local f=says("Friend","hey");check("but it is there when they answer",f and #f.msgs==2 and f.msgs[1].me and f.msgs[1].text=="yo");table.remove(list,1)
    S.block(t);says("Buyer","95g for the libram?");check("blocked players stay away",t.state=="closed" and not t.unread);S.db.blocked[t.key]=nil
    -- With the chat closed, the notification still tells you.
    click("Deals");says("Buyer","95g for the libram?");check("a buyer pops up",visible("95g for the libram?")~=nil and visible("Offer 80g again")==nil)
    click("Chats");S.recordListing({id=101,name=names[101],qty=1,price=600000});S.addListing({id=101,name=names[101],qty=1,price=600000})
    check("a new listing counts at once",about("55g for "..itemLink(101))==101)
    table.remove(S.log(),1);browse.owned=nil;for _=1,3 do step(.2);deliver() end;check("then the auction house is asked again",#S.listings()==0)
    for i=#list,1,-1 do list[i]=nil end;for i=#threads,1,-1 do threads[i]=nil end;for i,x in ipairs(saved) do threads[i]=x end
    S.db.lots[S.me]=real;tab("All");S.showThread(S.thread("Bob"));step(.2)
end
-- Sell --------------------------------------------------------------------------
do
    -- Sold copies say nothing about what the next one cost.
    local real,now=S.db.lots[S.me],S.now()
    local realBags,realBook=bags,books[100]
    local function lot(cost,ago,qty,sold,gone) return {id=100,name=names[100],cost=cost,qty=qty or 1,sold=sold,gone=gone,at=now-ago} end
    local function copy() return {itemID=100,itemName=names[100],stackCount=1,hyperlink=itemLink(100)} end
    local function paid(...) S.db.lots[S.me]={...};return S.cost(100) end
    check("a sold copy does not set the price paid",paid(lot(1200000,60),lot(1400000,86400,1,1))==1200000,S.cost(100))
    check("nor does one that is not in stock",paid(lot(1200000,60),lot(1400000,86400,1,nil,true))==1200000)
    check("one in the bags and an older one listed",paid(lot(1200000,60),lot(1400000,86400))==1200000)
    check("only what is left of a purchase counts",paid(lot(1000000,60,1,1),lot(2000000,90,3,2))==2000000)
    check("nothing left, nothing paid",paid(lot(1400000,60,1,1))==nil)
    S.db.lots[S.me]={lot(1200000,60),lot(1400000,86400,1,1)}
    bags={{itemID=100,itemName=names[100],stackCount=1,hyperlink=itemLink(100)}};books[100]={listing(1,100,1590000,"Bob")}
    click("Sell");for _=1,20 do step(.3);deliver() end
    local g=S.sale.rows[1]
    check("the sell tab shows what this copy cost",#S.sale.rows==1 and g.cost==1200000 and visible("120g")~=nil and visible("140g")==nil,g and g.cost)
    -- Two copies are two rows, each with its own purchase and price.
    S.db.lots[S.me]={lot(1200000,60),lot(1400000,86400)};bags[2]=copy()
    local realGUID=C_Item.GetItemGUID
    bags[1].guid,bags[2].guid="A","B";C_Item.GetItemGUID=function(w) return bags[w.slot].guid end
    S.refresh();step(.2)
    local function find(guid) for _,x in ipairs(S.sale.rows) do if x.copy==guid then return x end end end
    check("every copy has its own row",#S.sale.rows==2 and find("A").qty==1 and find("B").qty==1 and visible("2 items in your bags")~=nil,#S.sale.rows)
    check("and its own purchase",find("A").cost==1400000 and find("B").cost==1200000)
    S.setSalePrice(find("B"),1500000);step(.2)
    check("a price is for one copy",find("B").price==1500000 and find("B").note=="Your price" and find("A").price==1589900 and find("A").note~="Your price",find("A").price)
    if SHOT then drawPage(SHOT("sell-copies")) end
    bags[1],bags[2]=bags[2],bags[1];S.refresh();step(.2);check("it stays with the copy when that moves",find("B").price==1500000 and find("B").cost==1200000 and find("B").slot==1)
    for _,f in ipairs(frames) do if f.entry and f.entry.copy=="B" and f:IsVisible() then f.script.OnClick(f);break end end;step(.2)
    local n=#posted;check("the picked copy is listed",click("List Libram of Focus for 150g") and #posted==n+1 and posted[#posted].slot==1 and posted[#posted].qty==1 and posted[#posted].price==1500000,#posted-n)
    fire("AUCTION_HOUSE_AUCTION_CREATED",77);table.remove(bags,1);for _=1,10 do step(.3);deliver() end
    check("the other copy is next, with its own price and cost",#S.sale.rows==1 and S.nextSale() and S.nextSale().copy=="A" and S.nextSale().cost==1400000 and S.nextSale().price==1589900,#S.sale.rows)
    for i=#posted,n+1,-1 do posted[i]=nil end;table.remove(S.log(),1)
    -- A third copy that was not bought as a flip is left out, unless everything is shown.
    bags={copy(),copy(),copy()};for i,b in ipairs(bags) do b.guid=i end
    S.scanBags();check("copies without a purchase are not flips",#S.sale.rows==2)
    S.sale.all=true;S.scanBags();check("unless everything is shown",#S.sale.rows==3 and S.sale.rows[3].cost==nil);S.sale.all=false
    C_Item.GetItemGUID=realGUID;S.sale.status=nil
    S.db.lots[S.me]={lot(1400000,60,1,1)};S.scanBags();check("an item without a purchase left is not a flip",#S.sale.rows==0)
    S.db.lots[S.me],bags,books[100]=real,realBags,realBook;S.scanBags();step(121)
end
-- What is listed, and what it can earn
do
    local mine,lots,at,status=S.db.mine[S.me],S.db.lots[S.me],S.atAH,S.sale.status
    local now,sales,owned,seenMail=S.now(),S.db.sales[S.me],browse.owned,S.db.seen[S.me]
    names[205]="Enchanted Water";S.db.sales[S.me]={}
    local function has(id,price,qty,left) return {id=id,name=names[id],price=price,qty=qty or 1,till=now+left} end
    local function lot(id,cost,age,qty,sold) return {id=id,name=names[id],cost=cost,qty=qty or 1,sold=sold,at=now-age} end
    local function row(name) for _,f in ipairs(frames) do if f.entry and (f.entry.sold~=nil or f.entry.got) and f:IsVisible() and f.cells and strip(f.cells[1].text)==name then return f end end end
    local function big() for _,f in ipairs(frames) do if f.kind=="FontString" and f.font and _G[f.font].tall and f:IsVisible() then return strip(f.text),f.text end end end
    local function collected() local last;for _,f in ipairs(frames) do if f.kind=="FontString" and f.font and _G[f.font].tall and f:IsVisible() then last=f end end return strip(last.text),last.text end
    local logs=S.db.log[S.me];S.db.log[S.me]={};S.historyChanged()
    S.atAH=false;S.db.mine[S.me]={};S.db.lots[S.me]={};click("Sell");step(.2)
    check("nothing collected yet",collected()=="0g" and visible("Profit collected today")~=nil and visible("No sales yet today.")~=nil,collected())
    check("no listings known yet",visible("Nothing listed that I know of")~=nil and big()=="" and visible("No items on sale")~=nil,big())
    S.atAH=true;S.refresh();step(.2);check("nothing listed on the right",visible("Items you list appear here with their profit.")~=nil)
    -- Two librams bought at 140g and 120g, one more in the bags at 130g, a loss, a stack and something that was not bought.
    S.db.mine[S.me]={has(100,1500000,1,9000),has(100,1600000,1,5000),has(102,1000000,1,8000),has(205,10000,20,7000),has(101,500000,1,7000)}
    S.db.lots[S.me]={lot(100,1300000,60),lot(100,1200000,3600),lot(100,1400000,7200),lot(100,900000,9000,1,1),lot(102,1100000,60),lot(205,5000,60,15),lot(205,4000,90,5)}
    S.refresh();step(.2)
    local list,total,unknown=S.listed()
    local by={};for _,l in ipairs(list) do by[l.id.."@"..l.price]=l end
    check("the oldest purchase belongs to the oldest listing",by["100@1600000"].cost==1400000 and by["100@1500000"].cost==1200000,by["100@1600000"].cost)
    check("profit after the cut",by["100@1600000"].profit==120000 and by["100@1500000"].profit==225000 and by["102@1000000"].profit==-150000)
    check("a stack counts every unit and purchase",by["205@10000"].cost==95000 and by["205@10000"].profit==95000,by["205@10000"].cost)
    check("without a purchase there is none",by["101@500000"].profit==nil and unknown==1 and list[#list].id==101)
    check("the total is all of them",total==120000+225000-150000+95000 and list[1].price==1500000,total)
    local n,raw=big();check("a big green number",n=="+29g 00s" and raw==S.ink("good","+29g 00s") and visible("Potential profit")~=nil,n)
    check("it says what it leaves out",visible("If 4 of 5 sell. The cost of the rest is not known.")~=nil and visible("All Items (5)")~=nil and visible("Collected (")==nil)
    local function cells(name) local t={};for i=2,4 do t[i-1]=strip(row(name).cells[i].text) end return table.concat(t," ") end
    check("each listing has what it cost, its price and profit",cells(names[102])=="110g 100g -15g 00s" and cells("20x Enchanted Water")=="47s 50c 1g +9g 50s" and cells(names[101])=="-- 50g --",cells("20x Enchanted Water"))
    check("the columns are named",visible("Bought")~=nil and visible("Selling")~=nil and click("Bought") and click("Bought") and click("Bought"))
    if SHOT then drawPage(SHOT("sell-listed")) end
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter and f.entry and f.entry.sold~=nil then f.script.OnEnter(f);f.script.OnLeave(f) end end
    row(names[102]).script.OnClick(row(names[102]))
    S.db.mine[S.me]={has(102,1000000,1,8000)};S.refresh();step(.2);n,raw=big();check("a loss is not green",n=="-15g 00s" and raw==S.ink("bad","-15g 00s") and visible("If it sells, after the 5% cut.")~=nil,n)
    S.db.mine[S.me]={has(101,500000,1,8000)};S.refresh();step(.2);check("nothing to add up",big()=="--" and visible("No items on sale")==nil and visible("It is not known what you paid for these.")~=nil)
    do -- One sells: its row fades until the gold is in the mail.
        local function over(name) local r=row(name);return r and strip(r.cells[3].text)=="Sold" and cells(name) or nil end
        local function buyer(name) fire("CHAT_MSG_SYSTEM","A buyer has been found for your auction of "..name..".") step(.2) end
        local function up(id,price,auction,status,qty) return {auctionID=auction,itemKey={itemID=id},itemLink=itemLink(id),status=status or 0,quantity=qty or 1,buyoutAmount=price,timeLeftSeconds=7200} end
        local function later() for _,x in ipairs(S.sales()) do x.at=x.at-10 end end
        S.atAH=false;S.db.lots[S.me]={lot(100,1300000,60),lot(100,1200000,3600),lot(100,1400000,7200),lot(102,1100000,60)}
        browse.owned={up(100,1500000,1),up(100,1600000,2),up(102,1200000,3),up(101,500000,4)};fire("OWNED_AUCTIONS_UPDATED");step(.2)
        local _,before=S.listed();check("nothing sold yet",over(names[102])==nil and visible("Sold")==nil and #S.sales()==0)
        buyer(names[102])
        check("a sold item says what it brings",over(names[102])=="110g Sold +4g 00s" and #S.sales()==1 and #S.listings()==3,over(names[102]))
        local r=row(names[102]);check("in a faded row with a bright profit",r.cells[1].alpha==.55 and r.icon.alpha==.55 and r.cells[2].alpha==.55 and r.cells[3].alpha==1 and r.cells[4].alpha==1 and r.cells[3].text==S.ink("good","Sold") and r.cells[4].text==S.ink("good","+4g 00s"))
        r=row(names[101]);check("the others stay as they are",(r.cells[1].alpha or 1)==1 and (r.icon.alpha or 1)==1 and cells(names[101])=="-- 50g --")
        local _,after,_,left,coming=S.listed();check("it no longer counts as potential",after==before-40000 and left==3 and coming==40000 and collected()=="0g" and visible("+4g 00s")~=nil and visible("is on its way.")~=nil and visible("All Items (4)")~=nil and not r.tick:IsShown(),after)
        fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",4,names[102],3);step(.2);check("told twice, sold once",#S.sales()==1 and #S.listings()==3)
        if SHOT then drawPage(SHOT("sell-sold")) end
        for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter and f.entry and f.entry.sold then f.script.OnEnter(f);f.script.OnLeave(f) end end
        -- Two of the same: a message without a number picks the cheaper one, and the auction house knows better.
        later();buyer(names[100]);local s=S.sales()[2];check("the cheaper of two",s.price==1500000 and s.auction==1,s.price)
        browse.owned={up(100,1500000,1),up(100,1600000,2,1),up(102,1200000,3,1),up(101,500000,4)};fire("OWNED_AUCTIONS_UPDATED");step(.2)
        check("the auction house corrects it",#S.sales()==2 and S.sales()[2].auction==2 and S.sales()[2].price==1600000 and #S.listings()==2,#S.sales())
        local list=S.listed();local got;for _,l in ipairs(list) do if l.sold and l.id==100 then got=l end end
        check("a sold copy is the one bought first",got.cost==1400000 and got.profit==120000,got.cost)
        later();fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",4,names[101],4);fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",1,names[100],1);step(.2)
        check("without a purchase it is only sold",over(names[101])=="-- Sold --",over(names[101]))
        check("other notices are no sale",#S.sales()==3 and #S.listings()==1);buyer("Somebody Else's Hat");check("nor is an item you did not list",#S.sales()==3)
        -- The gold arrives.
        local logged,box=#S.log(),mailbox
        S.db.seen[S.me]={}
        mailbox={{sold=names[102],bid=1200000,deposit=500,fee=60000,money=1140500,expires=server+30*86400}};fire("MAIL_INBOX_UPDATE");step(.2)
        local function ticked(name) local x=row(name);return x and x.tick:IsShown() end
        check("gold in the mailbox is ready to collect",over(names[102])=="110g Sold +4g 00s" and ticked(names[102]) and S.log()[1].mail and not S.log()[1].got and collected()=="0g" and visible("is ready to collect.")~=nil)
        if SHOT then drawPage(SHOT("sell-ready")) end
        fire("MAIL_INBOX_UPDATE");step(.2);check("and stays until you take it",ticked(names[102]))
        click("Collected");step(.2);check("nothing on the other tab yet",visible("Nothing collected yet today")~=nil and row(names[102])==nil);click("All Items")
        mailbox[1].money=0;fire("MAIL_INBOX_UPDATE");step(.2)
        check("taking it ends the row",row(names[102])==nil and #S.sales()==2 and not S.log()[1].mail and #S.log()==logged+1 and S.log()[1].net-S.log()[1].cost==40000,#S.sales())
        local sum,raw=collected();check("and counts as collected",sum=="+4g 00s" and raw==S.ink("good","+4g 00s") and visible("From 1 sale.")~=nil and S.log()[1].got==S.now(),sum)
        do -- The day counts from when you got the gold, and other days and unknown costs do not add up.
            local log,sold=S.log(),S.log()[1]
            local midnight=date("*t",S.now());midnight.hour,midnight.min,midnight.sec,midnight.isdst=0,0,0,nil;midnight=time(midnight)
            sold.at=midnight-3600;check("sold last night, collected today",S.collected()==40000)
            table.insert(log,1,{kind="sold",name="Cloth",qty=2,net=5000,cut=250,at=sold.at,got=S.now()})
            table.insert(log,1,{kind="expired",id=102,name=names[102],qty=1,loss=500,at=S.now()})
            local a,b,c=S.collected();check("sales without a purchase and lost deposits add nothing",a==40000 and b==3 and c==1,a)
            log[#log+1]={kind="sold",id=102,name=names[102],qty=1,net=30000,cut=0,cost=10000,bought=1,at=midnight-7200,got=midnight-1}
            check("yesterday's do not count",S.collected()==40000)
            table.remove(log);sold.got=midnight-1;a,b,c=S.collected();check("nor does today's own when it came yesterday",a==0 and b==2 and c==0,a)
            sold.got,sold.at=nil,S.now();check("older versions kept only the day of the sale",S.collected()==40000)
            table.remove(log,1);table.remove(log,1);sold.got=S.now();S.historyChanged()
        end
        click("Collected");step(.2)
        local sold=row(names[102]);check("it moves to Collected",sold and cells(names[102])=="110g 120g +4g 00s" and (sold.cells[1].alpha or 1)==1 and not sold.tick:IsShown() and visible("Collected (1)")~=nil and visible("Sold for")~=nil and visible("Selling")==nil,sold and cells(names[102]))
        if SHOT then drawPage(SHOT("sell-collected")) end
        click("All Items");step(.2);check("and back",visible("Selling")~=nil and row(names[102])==nil)
        fire("MAIL_INBOX_UPDATE");check("only its own",#S.sales()==2)
        browse.owned={};fire("OWNED_AUCTIONS_UPDATED");step(.2);check("the gold can be on its way after the auction is gone",#S.sales()==2 and #S.listings()==0 and visible("Nothing listed")==nil and visible("No items on sale")~=nil)
        if SHOT then drawPage(SHOT("sell-none")) end
        for _,x in ipairs(S.sales()) do x.at=x.at-7300 end;mailbox={};fire("MAIL_INBOX_UPDATE");step(.2)
        check("mail that was emptied before ends it too",#S.sales()==0 and row(names[100])==nil)
        -- Sold while you were away: the time left tells when, and the mail is dated by that.
        S.db.lots[S.me]={lot(100,1200000,9000),lot(100,1200000,9000)};S.db.seen[S.me]={}
        local soldAt=S.now()-2000
        local function gone(price,auction,at) local o=up(100,price,auction,1);o.timeLeftSeconds=at+3600-S.now();o.itemLink="|cffa335ee|Hitem:100|h[]|h|r";return o end
        local function mail(price,at,money) return {sold=names[100],bid=price,deposit=500,fee=price*.05,money=money and 0 or price*.95+500,expires=at+30*86400} end
        browse.owned={gone(1600000,11,soldAt),gone(1600000,12,soldAt+900)};fire("OWNED_AUCTIONS_UPDATED");step(.2)
        check("a sale is dated by when it happened",#S.sales()==2 and S.sales()[1].at==soldAt and S.sales()[1].name==names[100] and not ticked(names[100]),S.sales()[1].at-soldAt)
        check("not ready within the hour",visible("is on its way.")~=nil and not S.isDelivered(S.sales()[1]))
        S.sales()[1].at,S.sales()[2].at=soldAt-1600,soldAt-700;step(.2);check("ready after an hour, without the mailbox",S.isDelivered(S.sales()[1]) and not S.isDelivered(S.sales()[2]) and visible("is ready to collect.")~=nil)
        S.sales()[1].at,S.sales()[2].at=soldAt+300,soldAt+1200;fire("OWNED_AUCTIONS_UPDATED");check("looking again gives the right time",S.sales()[1].at==soldAt and S.sales()[2].at==soldAt+900)
        fire("MAIL_SHOW");mailbox={mail(1600000,soldAt+900)};fire("MAIL_INBOX_UPDATE");step(.2)
        check("the mail finds its own sale",#S.sales()==1 and S.sales()[1].auction==11 and S.log()[1].auction==12 and S.log()[1].mail)
        fire("OWNED_AUCTIONS_UPDATED");check("which is not added again",#S.sales()==1)
        mailbox={};fire("MAIL_CLOSED");fire("MAIL_INBOX_UPDATE");check("a closed mailbox says nothing",S.log()[1].mail~=nil)
        fire("MAIL_SHOW");fire("MAIL_INBOX_UPDATE");check("nor does one that is loading",S.log()[1].mail~=nil)
        mailbox={mail(1600000,soldAt+900)};fire("MAIL_INBOX_UPDATE");mailbox={};fire("MAIL_INBOX_UPDATE");step(.2)
        check("gold and mail taken at once",S.log()[1].mail==nil and S.log()[1].got==S.now() and S.collected()==360000,S.collected())
        fire("OWNED_AUCTIONS_UPDATED");check("collected ones do not come back",#S.sales()==1)
        mailbox={mail(1600000,soldAt)};fire("MAIL_INBOX_UPDATE");fire("MAIL_CLOSED");fire("MAIL_SHOW");mailbox={};step(2.5);fire("MAIL_INBOX_UPDATE")
        check("an empty mailbox after a while is empty",S.log()[1].mail==nil and #S.sales()==0 and S.collected()==680000)
        local _,_,_,taken=S.collected();check("the list has both, with their price",#taken==3 and taken[1].price==1600000 and taken[1].cost==1200000)
        -- A sale without a purchase and without a known item.
        mailbox={{sold="Farmed Cloth",bid=20000,deposit=0,fee=1000,money=19000,count=5,expires=S.now()+30*86400}};fire("MAIL_INBOX_UPDATE");step(.2)
        check("unknown items show their name",cells("5x Farmed Cloth")=="-- Sold --" and ticked("5x Farmed Cloth"));click("Item");click("Item");click("Item")
        -- The auction house repeats an old list: the time left is from back then, so the sale seems later.
        S.db.sales[S.me]={};local sold=S.now()-600
        browse.owned={gone(1600000,31,sold)};fire("OWNED_AUCTIONS_UPDATED");step(193);fire("OWNED_AUCTIONS_UPDATED")
        check("an old list does not make the sale later",#S.sales()==1 and math.abs(S.sales()[1].at-sold)<=1,S.sales()[1].at-sold)
        browse.owned={};mailbox={mail(1600000,sold)};fire("MAIL_INBOX_UPDATE");check("so its mail ends it",#S.sales()==0,#S.sales())
        -- What the version before left behind.
        local log=S.log();for i=#log,1,-1 do table.remove(log,i) end
        log[1]={kind="sold",id=100,name=names[100],qty=1,net=1520000,cut=80000,cost=1200000,bought=1,at=soldAt,got=S.now()}
        S.db.sales[S.me]={{id=100,name="",price=1600000,qty=1,sure=true,auction=21,at=soldAt+800,till=soldAt+3600},{id=100,name="",price=1600000,qty=1,sure=true,auction=22,at=soldAt+800,till=soldAt+4300}}
        S.db.salesDated=nil;fire("PLAYER_LOGIN");check("a collected sale that stayed is removed",#S.sales()==1 and S.sales()[1].auction==22 and S.sales()[1].at==soldAt+700 and log[1].auction==21,#S.sales())
        log[1].auction=nil;fire("PLAYER_LOGIN");check("once",#S.sales()==1 and S.db.salesDated==2)
        for _=1,#S.log()-logged do table.remove(S.log(),1) end;S.historyChanged()
        S.db.log[S.me]=logs;S.historyChanged()
        mailbox=box;browse.owned=owned;S.db.sales[S.me],S.db.seen[S.me]=sales,seenMail
    end
    -- The left side ends before the right one begins.
    for _,f in ipairs(frames) do if f.kind=="Button" and f:IsVisible() and f.text:find("^Nothing ready to list") then check("the left side is narrower",f.w<=598) end end
    S.db.mine[S.me],S.db.lots[S.me],S.atAH,S.sale.status=mine,lots,at,status;names[205]=nil;S.refresh();step(.2)
end
-- Undercuts -----------------------------------------------------------------------
do
    local mine,at,owned,flips=S.db.mine[S.me],S.atAH,browse.owned,S.db.flippers
    local asked,met=S.db.asked,S.db.met;S.db.asked,S.db.met={},{} -- no looks for new sellers in between
    local keep={books[100],books[101],books[102],books[205]};names[205]="Enchanted Water"
    local real,info,sent=C_AuctionHouse.SendSearchQuery,C_AuctionHouse.GetItemKeyInfo,{}
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemID==205} end
    C_AuctionHouse.SendSearchQuery=function(k) sent[#sent+1]=k;queue[#queue+1]=function() if k.itemID==205 then fire("COMMODITY_SEARCH_RESULTS_UPDATED",205) else fire("ITEM_SEARCH_RESULTS_UPDATED",k) end end end
    local function auction(id,item,price,qty,level) return {auctionID=id,itemKey={itemID=item,itemLevel=level or 0,itemSuffix=0},itemLink=itemLink(item),status=0,quantity=qty or 1,buyoutAmount=price,timeLeftSeconds=7200} end
    local function run() for _=1,40 do deliver() end end
    local function pass(n) for _=1,n do step(1);deliver() end end
    local function row(what) for _,f in ipairs(frames) do if f.cells and f.entry and f:IsVisible() and strip(f.cells[2].text)==what then return f end end end
    local function cell(what,i) local r=row(what);return r and strip(r.cells[i].text) end
    local function badge() for _,f in ipairs(frames) do if f.kind=="Button" and f.text=="Undercuts" and f.badge then return f.badge:IsShown() and f.badge.n.text or nil end end end
    fire("AUCTION_HOUSE_CLOSED");S.db.mine[S.me]={};S.db.flippers={[S.playerKey("Cheap-TestRealm")]="Cheap"};S.set.underScan=false;S.under.last=nil
    click("Undercuts");check("undercuts start at the auction house",visible("Open the auction house to see your listings")~=nil and badge()==nil)
    browse.owned={};fire("AUCTION_HOUSE_SHOW");click("Undercuts");run();sent={};check("nothing listed",visible("You have nothing listed")~=nil);click("Go to Sell");check("leads to Sell",visible("Show everything I can sell")~=nil);click("Undercuts");run();sent={}
    browse.owned={auction(1,100,1000000),auction(2,102,5000000,1,60),auction(3,101,400000),auction(4,205,130,20),auction(5,100,1000000)}
    books[100]={listing(1,100,1000000,"Me",true),listing(5,100,1000000,"Me",true),listing(11,100,900000,"Cheap"),listing(12,100,950000,"Bob"),listing(13,100,950000,"Bob"),listing(14,100,800000),listing(15,100,2000000,"Rich")}
    books[101]={listing(3,101,400000,"Me",true),listing(16,101,400000,"Twin"),listing(17,101,300000,"MyAlt")};books[101][3].containsAccountItem=true
    books[102]={listing(2,102,5000000,"Me",true),listing(18,102,6000000,"Slow")}
    books[205]={{unitPrice=120,quantity=40,owners={"A","B"},auctionID=0},{unitPrice=125,quantity=5,owners={"C"},auctionID=0},{unitPrice=130,quantity=20,owners={"Me"},containsOwnerItem=true,auctionID=0}}
    fire("AUCTION_HOUSE_AUCTION_CREATED",1);run();click("Undercuts")
    check("each item is listed once, before any scan",row(names[100])~=nil and cell(names[100],3)=="2" and cell(names[102],7)=="Not checked yet" and #S.undercuts()==4 and #sent==0,table.concat({#S.undercuts(),#sent,tostring(cell(names[100],3)),tostring(cell(names[100],7))},"/"))
    step(70);run();check("no scan by itself when that is off",#sent==0)
    check("scan by hand",click("Scan now") and visible("Scanning 1/4")~=nil);run()
    -- One seller is blank, so that item is asked for twice.
    check("one search for each item, under its own level",#sent==5 and visible("Scan now")~=nil and visible("Scanning")==nil,#sent)
    for _,k in ipairs(sent) do if k.itemID==102 then check("the item level is used",k.itemLevel==60) end end
    local list,n=S.undercuts()
    check("two are undercut, and they come first",n==2 and badge()=="2" and visible("2 of 4 undercut")~=nil and list[1].id==100 and list[2].id==205,n)
    local g=list[1];check("cheapest first, copies of one seller together",#g.rivals==3 and g.lowest==800000 and g.rivals[1].seller==nil and g.rivals[2].seller=="Cheap" and g.rivals[3].seller=="Bob" and g.rivals[3].qty==2 and g.sellers==3,#g.rivals)
    check("the row tells",cell(names[100],4)=="100g" and cell(names[100],5)=="80g" and cell(names[100],6)=="20g" and cell(names[100],7)=="Undercut by 3 sellers",cell(names[100],7))
    check("same price is no undercut, nor is your other character",cell(names[101],7)=="1 other listing at your price",cell(names[101],7));check("the cheapest",cell(names[102],7)=="You are the cheapest" and cell(names[102],5)=="600g")
    check("stackable items work too",cell(names[205],7)=="Undercut by 3 sellers" and list[2].rivals[1].sellers==2 and list[2].rivals[2].seller=="C",cell(names[205],7))
    check("closed at first",row("Bob")==nil and row(names[100]).fold:IsShown() and not row(names[102]).fold:IsShown())
    row(names[100]).script.OnClick(row(names[100]));step(.2)
    check("a click opens the sellers",cell("Bob",5)=="95g" and cell("Bob",6)=="5g" and cell("Bob",3)=="2" and cell("Cheap",7)=="Known flipper" and row("WoW does not show this seller")~=nil and row("Rich")==nil)
    do -- Each item is a card, with its sellers hanging below it.
        local function looks(what,role) local c,m=S.theme[role],row(what).mark.fill;return m[1]==c[1] and m[2]==c[2] and m[3]==c[3] end
        check("the bar tells the status",looks(names[100],"bad") and looks("Bob","bad") and looks(names[101],"warn") and looks(names[102],"good"))
        check("sellers hang below their item",row("Bob").stem:IsShown() and not row(names[100]).stem:IsShown() and row("Cheap").stem.h>row("Bob").stem.h and row("Bob").cells[2].font~=row(names[100]).cells[2].font)
    end
    check("sellers have no icon",not row("Bob").icon:IsShown() and row(names[100]).icon:IsShown())
    row(names[101]).script.OnClick(row(names[101]));step(.2);check("so do those at your price",cell("Twin",5)=="40g" and cell("Twin",6)=="Same price" and cell(names[101],6)=="--" and row("MyAlt")==nil,cell("Twin",6));row(names[101]).script.OnClick(row(names[101]))
    do -- Undercut and matched at once.
        local l={listing(21,102,4999999,"Kriz"),listing(22,102,5000000,"Tie"),listing(23,102,5000000,"Tie"),listing(24,102,5000000,"Tie2"),listing(25,102,5009999,"More")}
        local was=books[102];books[102]={was[1]};for _,x in ipairs(l) do table.insert(books[102],x) end
        click("Scan now");run();local g;for _,x in ipairs(S.undercuts()) do if x.id==102 then g=x end end
        check("both are counted apart",g.sellers==1 and g.ties==3 and #g.rivals==3 and cell(names[102],7)=="Undercut by 1 seller, 3 at your price" and cell(names[102],6)=="1c" and badge()=="3",cell(names[102],7))
        row(names[102]).script.OnClick(row(names[102]));step(.2);check("and all of them are listed",cell("Kriz",6)=="1c" and cell("Tie",3)=="2" and cell("Tie",6)=="Same price" and cell("Tie2",6)=="Same price" and row("More")==nil)
        if SHOT then drawPage(SHOT("undercut-ties")) end
        row(names[102]).script.OnClick(row(names[102]));books[102]=was;click("Scan now");run();for i=#sent,6,-1 do sent[i]=nil end;step(.2)
    end
    row(names[205]).script.OnClick(row(names[205]));step(.2);check("several can be open",row("Bob")~=nil and row("2 sellers")~=nil)
    if SHOT then
        drawPage(SHOT("undercuts"));S.setLook("density","roomy");S.setLook("theme","parchment");step(.2);drawPage(SHOT("undercuts-parchment"))
        S.setLook("density","cozy");S.setLook("theme","ledger");step(.2)
    end
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end;GameTooltip:Hide()
    row("Bob").script.OnClick(row("Bob"));row(names[102]).script.OnClick(row(names[102]));step(.2);check("other rows do nothing",row("Rich")==nil and row("Slow")==nil and row("Bob")~=nil)
    row(names[100]).script.OnClick(row(names[100]));step(.2);check("a second click closes it",row("Bob")==nil and row("2 sellers")~=nil)
    do -- Cancelling, with one click to ask and one to do it.
        local A,asked,bid,can=C_AuctionHouse,{},0,true
        A.CanCancelAuction=function(id) assert(type(id)=="number");return can end
        A.GetCancelCost=function() return bid end
        A.CancelAuction=function(id) asked[#asked+1]=id end
        local function b(what) return row(what).action end
        local function press(what) assert(b(what):IsEnabled(),"button is off");b(what).script.OnClick(b(what));step(.2) end
        local all,was=browse.owned,S.db.mine[S.me]
        row(names[100]).script.OnClick(row(names[100]));step(.2)
        check("each item has a button, its sellers do not",b(names[102]):IsShown() and b(names[102]).text=="Cancel" and b(names[100]).text=="Cancel one" and not b("Bob"):IsShown())
        press(names[102]);check("the first click asks",#asked==0 and b(names[102]).text=="Sure?" and visible("Cancel "..names[102].." (500g)? You lose the deposit.")~=nil)
        if SHOT then drawPage(SHOT("undercuts-cancel")) end
        press(names[102]);check("a double-click does not cancel",#asked==0 and S.pull~=nil)
        step(7);check("the question goes away",S.pull==nil and b(names[102]).text=="Cancel" and visible("You lose the deposit")==nil)
        press(names[102]);press(names[100]);step(.5);check("another row asks again",#asked==0 and b(names[102]).text=="Cancel" and b(names[100]).text=="Sure?" and visible("Cancel 1 of 2 ")~=nil)
        press(names[100]);check("the second click cancels one",#asked==1 and asked[1]==1 and b(names[100]).text=="Cancelling" and not b(names[100]):IsEnabled() and not b(names[102]):IsEnabled())
        S.cancelListing(S.undercuts()[1]);check("one at a time",#asked==1)
        fire("AUCTION_CANCELED",1);step(.2);check("it leaves, the other copy stays",S.pull==nil and cell(names[100],3)=="1" and b(names[100]).text=="Cancel" and visible("You find it in your mailbox.")~=nil)
        run();check("an old list does not bring it back",#browse.owned==5 and cell(names[100],3)=="1",cell(names[100],3))
        step(11);check("the note goes away",visible("You find it in your mailbox.")==nil)
        bid=50000;press(names[102]);check("a bid costs",visible("You lose the deposit and pay 5g for the bid.")~=nil);step(.5);press(names[102])
        fire("AUCTION_HOUSE_SHOW_ERROR",1);step(.2);check("an error keeps it",S.pull==nil and row(names[102])~=nil and visible("WoW did not cancel the auction.")~=nil)
        bid=0;press(names[102]);step(.5);press(names[102]);step(11);check("no answer",S.pull==nil and b(names[102]):IsEnabled() and visible("No answer from the auction house.")~=nil)
        fire("AUCTION_CANCELED",0);step(.2);check("without a number nothing is guessed",row(names[102])~=nil)
        press(names[102]);step(.5);press(names[102]);fire("AUCTION_CANCELED",0);step(.2);check("unless one is on its way",row(names[102])==nil)
        can=false;press(names[100]);check("not loaded or sold",S.pull==nil and visible("still loading this auction, or it just sold")~=nil);can=true
        A.CancelAuction=function() error("no") end;press(names[100]);step(.5);press(names[100]);check("refused",S.pull==nil and visible("WoW refused to cancel")~=nil)
        press(names[100]);local due=#sent;S.scanUndercuts();step(2);check("a scan waits for the answer",#sent==due)
        step(6);run();check("and goes on",#sent>due and S.under.started==nil)
        press(names[100]);fire("AUCTION_HOUSE_CLOSED");step(.2);check("only at the auction house",S.pull==nil and b(names[100]).text=="Cancel" and not b(names[100]):IsEnabled());S.atAH=true
        row(names[100]).script.OnClick(row(names[100]));A.CanCancelAuction,A.GetCancelCost,A.CancelAuction=nil,nil,nil
        -- The same auctions again, under numbers that were not cancelled.
        for _,a in ipairs(all) do if a.auctionID<3 then a.auctionID=a.auctionID+50 end end
        browse.owned,S.db.mine[S.me]=all,was;fire("OWNED_AUCTIONS_UPDATED");run()
        for i=#sent,6,-1 do sent[i]=nil end;step(.2)
    end
    -- By itself, every minute.
    S.set.underScan=true;click("History");while #sent==5 and clock<S.under.due+5 do pass(1) end;pass(20);check("turned on, it starts",#sent==10,#sent);sent={}
    pass(20);check("not before the minute is over",#sent==0,#sent)
    table.remove(books[100],3);pass(40);check("again after a minute, on any tab",#sent==5 and select(2,S.undercuts())==2 and #S.undercuts()[1].rivals==2,#sent)
    S.window:Hide();sent={};pass(130);check("not while the window is closed",#sent==0);S.window:Show()
    step(.3);run();sent={};click("Undercuts")
    -- Something clicked in Deals goes first, and the scan goes on after it.
    click("Scan now");S.cancelSearches("Replaced");run();check("an interrupted scan goes on",#sent>=4 and S.under.started==nil and S.undercuts()[1].seen.failed==nil,#sent)
    -- Sold: the list of your auctions is read again.
    table.remove(books[102],1);table.remove(browse.owned,2);click("Scan now");run();check("a sold auction leaves",row(names[102])==nil and #S.undercuts()==3,#S.undercuts())
    S.set.underScan=false;C_AuctionHouse.SendSearchQuery=function() end;click("Scan now");step(80)
    check("no answer keeps the last result",S.under.started==nil and S.undercuts()[1].seen.failed~=nil and S.undercuts()[1].rivals[1]~=nil and badge()=="2")
    fire("AUCTION_HOUSE_CLOSED");step(.3);check("the results stay after leaving",S.under.started==nil and visible("Open the auction house to check again")~=nil and row(names[100])~=nil and not click("Scan now"))
    C_AuctionHouse.SendSearchQuery,C_AuctionHouse.GetItemKeyInfo=real,info;S.set.underScan=false
    books[100],books[101],books[102],books[205]=keep[1],keep[2],keep[3],keep[4];names[205]=nil;queue={}
    browse.owned,S.db.flippers=owned,flips;fire("AUCTION_HOUSE_SHOW");run();S.db.mine[S.me],S.atAH=mine,at;S.db.asked,S.db.met=asked,met;S.offer=nil;click("Sell");step(121)
end
local cost=S.cost(100)
bags={{itemID=100,itemName=names[100],stackCount=1,hyperlink=itemLink(100)},{itemID=102,itemName=names[102],stackCount=1,hyperlink=itemLink(102)}}
books[100]={listing(1,100,1100000,"Bob"),listing(2,100,1000000,"Me",true)}
books[102]={listing(3,102,500000,"Bob")}
click("Sell")
for _=1,20 do step(.3);deliver() end
local a,b
for _,g in ipairs(S.sale.rows) do if g.id==100 then a=g else b=g end end
check("matches own lowest",a.price==1000000,a.price)
check("never below cost by default",b.price==S.floorPrice(777700) and b.below and not S.ready(b),b.price)
if SHOT then drawPage(SHOT("sell")) end
check("floor breaks even",S.net(S.floorPrice(777700))>=777700,S.net(S.floorPrice(777700)))
books[100]={listing(1,100,1100000,"Bob")};step(121);for _=1,20 do step(.3);deliver() end
a=S.nextSale()
check("undercuts by one silver",a.price==1099900,a.price)
do
    -- The lowest listing counts, however far it is from the usual price.
    local usual=S.items[100].typical or S.items[100].average
    local high=math.floor(usual*3/100)*100
    local price,note,below=S.salePrice(100,nil,{first=high})
    check("undercuts a high price too",price==high-100 and note:find(", usual price ",1,true)~=nil and not below,price)
    price=S.salePrice(100,nil,{first=math.floor(usual/2/100)*100});check("and a low one",price==math.floor(usual/2/100)*100-100,price)
    check("no price before the lowest is known",S.salePrice(100,500000)==nil and S.salePrice(100,500000,{failed="x"})==nil)
    price,note=S.salePrice(100,nil,{});check("the usual price when nobody sells it",price==math.max(100,math.floor(usual*1.1/100)*100) and note:find("No competition",1,true)~=nil,price)
end
check("the listings of the item are shown",visible("On the auction house now: ")~=nil and visible("1 listing, checked")~=nil and visible("Bob")~=nil)
do
    local coin={};for _,f in ipairs(frames) do if f.kind=="EditBox" and f:IsVisible() then coin[#coin+1]=f end end
    local function row(id) for _,f in ipairs(frames) do if f.entry and f.entry.key and f.entry.id==id and f:IsVisible() then f.script.OnClick(f) end end end
    local function all() return coin[1].text.." "..coin[2].text.." "..coin[3].text end
    local function type_(i,str) coin[i]:SetFocus();coin[i].text=str;coin[i].script.OnTextChanged(coin[i],true) end
    check("a box each for gold, silver and copper",#coin==3 and all()=="109 99 0",all())
    type_(1,"105")
    for _,f in ipairs(frames) do if f.kind=="Button" and f:IsVisible() and f.text:find("^List Libram") then f.script.OnClick(f) end end
    check("a price the button does not show yet is not listed",#posted==0);step(.2)
    check("typing sets the price",S.nextSale().price==1059900 and all()=="105 99 0" and visible("List Libram of Focus for 105g 99s")~=nil,S.nextSale().price)
    coin[1].script.OnTabPressed(coin[1]);check("tab goes to the next box",coin[2].focus and not coin[1].focus)
    type_(2,"");step(.2);check("an empty box counts as zero",S.nextSale().price==1050000 and coin[2].text=="",S.nextSale().price)
    type_(1,"111");step(.2);check("cheaper listings are marked",visible("Cheaper than your price")~=nil)
    -- A lower price moves the item down the list, but it stays the one that is priced.
    type_(1,"1");step(.2);check("the item stays picked while typing",visible("List Libram of Focus for 1g")~=nil)
    for i=1,3 do type_(i,"") end;step(.2)
    for _,f in ipairs(coin) do f:ClearFocus() end;step(1.2)
    check("empty boxes bring back the suggested price",S.nextSale().price==1099900 and all()=="109 99 0",all())
    coin[1]:SetFocus();coin[1].text="5";row(102);step(.2)
    check("another item starts with its own price",all()==math.floor(b.price/10000).." "..math.floor(b.price/100)%100 .." 0" and not coin[1].focus,all())
    row(100);step(.2)
end
do
    -- On the page: others ask far more than usual.
    local high=math.floor((S.items[100].typical or S.items[100].average)*3/100)*100
    books[100]={listing(1,100,high,"Bob")};step(121);step(.3)
    for _=1,20 do step(.3);deliver() end
    check("the box has the price below a high listing",S.nextSale().price==high-100 and visible("List Libram of Focus for "..S.money(high-100))~=nil and visible(", usual price ")~=nil,S.nextSale() and S.nextSale().price)
    if SHOT then drawPage(SHOT("sell-high")) end
    books[100]={listing(1,100,1100000,"Bob")};step(121);for _=1,20 do step(.3);deliver() end
end
check("list click",click("List Libram"))
check("posted once",#posted==1 and posted[1].price==1099900 and posted[1].bid==nil,#posted)
check("double click guarded",not click("List Libram") and #posted==1,#posted)
fire("AUCTION_HOUSE_AUCTION_CREATED",9);table.remove(bags,1);step(.3)
check("listed status",visible("Listed Libram of Focus")~=nil)
check("below cost not offered",visible("Nothing ready to list")~=nil)
S.setSalePrice(S.sale.rows[1],700000);step(.3)
posted.confirm=true
check("typed price can list",click("List Quiet Axe"));check("confirmation asked",visible("Confirm: list")~=nil)
click("Confirm: list");check("confirmed",posted[#posted].confirmed and posted[#posted].price==700000)
fire("AUCTION_HOUSE_AUCTION_CREATED",10)

if SHOT then step(.3);drawPage(SHOT("sell-end")) end
-- History -----------------------------------------------------------------------
do
    local DAY=86400
    local function update() fire("MAIL_INBOX_UPDATE");step(.2) end
    local function sale(name,bid,ago,count) return {sold=name,bid=bid,deposit=500,fee=bid*.05,money=bid*.95+500,count=count,expires=server-(ago or 0)+30*DAY} end
    check("listing logged",S.log()[1].kind=="listed" and S.log()[1].id==102 and S.log()[1].deposit==500 and #S.log()==2,#S.log())
    local before=S.history()
    local function stock() local n,cost=0,0;for _,l in ipairs(S.lots()) do n,cost=n+S.lotLeft(l),cost+S.lotLeft(l)*l.cost end return n,cost end
    check("stock counted",stock()==3 and before.sold==0,stock())
    -- Two copies of 100 were bought, Annie's first. The older one sells first.
    local lots=S.lots()
    mailbox={sale(names[100],1100000)};update()
    local e=S.log()[1]
    check("sale recorded after the cut",e.kind=="sold" and e.net==1045000 and e.cut==55000,e.net)
    check("oldest purchase used",e.cost==annie.offer and lots[3].sold==1 and not lots[2].sold,e.cost)
    check("sale announced",printed[#printed]:find("1 sale added",1,true)~=nil,printed[#printed])
    local n=#S.log()
    for _=1,5 do step(20);update() end
    check("same mail counted once",#S.log()==n,#S.log())
    mailbox[1].money=0;update();check("emptied mail counted once",#S.log()==n,#S.log())
    mailbox[2]=sale(names[100],1100000);update()
    check("identical second sale counted",#S.log()==n+1 and S.log()[1].cost==800000,S.log()[1].cost)
    mailbox={sale("Farmed Cloth",20000,0,5)};update()
    check("sale without a purchase earns nothing",S.log()[1].cost==nil and S.gain(S.log()[1])==nil)
    mailbox={sale(names[102],900000)};mailbox[1].kind="seller_temp_invoice";n=#S.log();update()
    check("pending sale ignored",#S.log()==n)
    mailbox={{subject="Auction expired: Quiet Axe",id=102,name=names[102],expires=server+30*DAY}};update();update()
    check("expired auction costs the deposit once",S.log()[1].kind=="expired" and S.log()[1].loss==500 and #S.log()==n+1,S.log()[1].loss)
    local h=S.history()
    check("profit adds up",h.profit==2*1045000-annie.offer-800000-500,h.profit)
    check("today and week",h.days[S.DAYS].profit==h.profit and h.week==h.profit and h.sold==2 and h.wins==2)
    check("stock after sales",stock()==1 and select(2,stock())==777700,stock())
    -- One mail for more copies than were bought.
    S.recordBuy(100,names[100],1000001,2,nil)
    mailbox={sale(names[100],3000001,0,3)};mailbox[1].fee,mailbox[1].money=150000,2850501;update()
    local x,y=S.log()[2],S.log()[1]
    check("stack split by purchase",x.qty==2 and x.cost and y.qty==1 and not y.cost and x.net+y.net==2850001,x.net+y.net)
    mailbox={sale(names[102],1000000,3*DAY)};update()
    check("no match before the purchase",S.log()[1].cost==nil and S.log()[1].at<=server-3*DAY+1)
    mailbox={};update()

    S.db.log.Other={{kind="sold",id=100,name=names[100],qty=1,net=500000,cut=1,cost=600000,at=S.now()-2*DAY,bought=S.now()-3*DAY}}
    local mine=S.history(false).profit
    check("all characters",S.history(true).profit==mine-100000 and S.history(false).profit==mine)
    S.db.log.Other=nil;S.historyChanged()
    click("History")
    local function tab(name,last) local got;for _,f in ipairs(frames) do if f.kind=="Button" and f.text==name and f:IsVisible() then if not last then return f end;got=f end end return got end
    local function press(b) b.script.OnClick(b);step(.2) end
    check("history draws",visible("Total profit")~=nil and visible("Profit per day")~=nil and visible("Highlights")~=nil and visible("Top items")~=nil and visible("Farmed Cloth")~=nil and visible("No purchase recorded")==nil)
    local function bars() local n=0;for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter and f.kind=="Button" and f.h==146 then n=n+1 end end return n end
    check("two weeks at first",bars()==14,bars());press(tab("30 days"));check("a month",bars()==30,bars());press(tab("7 days"));check("a week",bars()==7 and visible("Today")~=nil,bars())
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end;press(tab("14 days"))
    check("best item and flip",visible("Best flip")~=nil and visible("Best item")~=nil)
    -- A click on a day lists its flips.
    do
        local function day(ago) local all={};for _,f in ipairs(frames) do if f:IsVisible() and f.kind=="Button" and f.h==146 then all[#all+1]=f end end return all[#all-ago] end
        local function rows() local n,sum=0,0;for _,f in ipairs(frames) do if f:IsVisible() and f.entry and f.entry.kind then n,sum=n+1,sum+(S.gain(f.entry) or 1e9) end end return n,sum end
        local log=S.db.log[S.me]
        table.insert(log,{kind="sold",id=101,name=names[101],qty=2,net=500000,cut=1,cost=300000,at=S.now()-2*DAY,bought=S.now()-3*DAY})
        S.historyChanged();step(.2)
        local d=S.history().days[S.DAYS]
        press(day(0));local n,sum=rows()
        check("a day lists its flips",n==#d.flips and n==3 and sum-d.lost==d.profit and visible("Top items")==nil and visible("Recent sales")==nil and visible("Sold at")~=nil,n)
        check("without sales that are not flips",visible("Farmed Cloth")==nil and visible("in lost deposits")~=nil)
        check("with what you paid and earned",visible(S.money(800000))~=nil and visible(S.ink("good","+"..S.money(1045000-800000)))~=nil)
        check("sold by the auction house",visible("Sold via")~=nil and visible("Auction house")~=nil and visible("Buyer")==nil)
        do
            local e=d.flips[1];e.trade,e.to=true,"Bartholomew Seymour";S.refresh();step(.2)
            check("or to a buyer",visible("Buyer: Bartholomew Seymour")~=nil and visible("Auction house")~=nil)
            if SHOT then drawPage(SHOT("history-day")) end
            e.to=nil;S.refresh();step(.2);check("whose name may be unknown",visible("Buyer")~=nil and visible("Buyer:")==nil)
            e.trade=nil;S.refresh();step(.2)
        end
        for _,f in ipairs(frames) do if f:IsVisible() and f.entry then f.script.OnEnter(f);f.script.OnLeave(f) end end
        press(day(2));n,sum=rows();check("another day",n==1 and sum==200000 and visible("in lost deposits")==nil,n)
        press(tab("7 days"));check("still open in a shorter graph",rows()==1)
        press(tab("14 days"));press(day(2));check("a second click closes it",rows()==0 and visible("Top items")~=nil and visible("Sold at")==nil)
        press(day(1));check("a day without flips",rows()==0 and visible("No flips sold on this day.")~=nil)
        press(tab("Close"));check("Close",visible("Top items")~=nil and visible("No flips sold on this day.")==nil)
        press(day(10));press(tab("7 days"));check("closes when the day leaves the graph",visible("Top items")~=nil);press(tab("14 days"));check("and stays closed",visible("Top items")~=nil)
        table.remove(log);S.historyChanged();step(.2)
    end
    -- The tab is a menu, like Deals.
    check("the menu is closed",tab("Ledger")==nil);press(tab("History"));check("a second click opens it",tab("Ledger")~=nil and tab("History",true)~=tab("History"))
    press(tab("Ledger"));check("Ledger opens and names the tab",S.historyView=="Ledger" and tab("Ledger")~=nil and tab("History")==nil and visible("Profit per day")==nil and visible("No purchase recorded")~=nil)
    press(tab("Ledger"));press(tab("History"));check("and back",S.historyView=="History" and visible("Profit per day")~=nil)
    press(tab("See all"));check("all top items are in the ledger",S.historyView=="Ledger" and visible("Last sold")~=nil);S.show("History","History");step(.2)
    press(tab("See all",true));check("and all sales",S.historyView=="Ledger" and visible("Last sold")==nil and visible("Deposit lost")==nil and visible("No purchase recorded")~=nil)
    for _,f in ipairs(frames) do if f.kind=="CheckButton" and f:IsVisible() and f.label and f.label.text=="All my characters" then f.checked=true;press(f);local on=f.checked;S.show("History","History");step(.2);check("all characters in both parts",on and f.checked and f:IsVisible());f.checked=false;press(f);S.show("History","Ledger");step(.2) end end
    press(tab("All"))
    check("only three tabs",tab("All") and tab("Sold") and tab("Sales") and not tab("Bought") and not tab("Listed") and not tab("Not sold"))
    check("all shows what did not sell",visible("Deposit lost")~=nil)
    click("Sold");check("filter",visible("Deposit lost")==nil and visible("Farmed Cloth")~=nil)
    tab("All").script.OnClick(tab("All"));step(.2)
    for _,f in ipairs(frames) do if f.entry and f.entry.lot and f.entry.id==102 and f:IsVisible() then f.script.OnClick(f);step(.2);break end end
    check("can mark as gone",click("Not in stock") and stock()==0,stock())
    check("and undo it",click("Back in stock") and stock()==1 and visible("Unsold stock")==nil)
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    if DUMP_HISTORY or SHOT then
        local log,old=S.log(),S.db.log[S.me]
        S.db.log[S.me]={}
        for i,v in ipairs(old) do S.db.log[S.me][i]=v end
        for i,g in ipairs({42,-18,0,75,120,31,-40,0,66,90,12,154,38}) do
            local at=S.now()-(14-i)*DAY
            if g~=0 then table.insert(S.db.log[S.me],{kind="sold",id=i%2==0 and 100 or 102,name="x",qty=1,cost=850000,net=850000+g*10000,cut=50000,at=at,bought=at-DAY*i/3}) end
        end
        for _,f in ipairs(frames) do if f.kind=="Button" and f.text=="All" and f:IsVisible() then f.script.OnClick(f) end end
        S.historyChanged();step(.3);if DUMP_HISTORY then drawPage(DUMP_HISTORY) end;if SHOT then
            drawPage(SHOT("ledger"));press(tab("Sold"));drawPage(SHOT("ledger-sold"));press(tab("Sales"));drawPage(SHOT("ledger-sales"));press(tab("All"));S.show("History","History");step(.2);drawPage(SHOT("history"));press(tab("30 days"));drawPage(SHOT("history-month"));press(tab("14 days"))
            press(tab("History"));drawPage(SHOT("history-menu"));press(tab("History",true))
            S.setLook("theme","daylight");step(.2);drawPage(SHOT("history-daylight"));S.setLook("theme","ledger");step(.2)
        end
        S.show("History","Ledger");step(.2)
        S.db.log[S.me]=old;S.historyChanged()
    end
    -- Speed and size with a long history.
    local real,realLots=S.db.log[S.me],S.db.lots[S.me]
    S.db.log[S.me],S.db.lots[S.me]={},{}
    for i=1,2000 do
        S.db.log[S.me][i]={kind="sold",id=100,name="a",qty=1,net=2,cost=i%2==0 and 1 or nil,cut=0,at=S.now()-i*600,bought=S.now()-i*700}
        S.db.lots[S.me][i]={id=100,name="a",qty=1,cost=1,at=S.now()-i*600}
    end
    S.recordListing({id=100,name="a",qty=1,price=5})
    check("history is capped, profit kept last",#S.log()==2000 and S.history(false).sold==1000,S.history(false).sold)
    S.historyChanged();local t=os.clock();S.history(false);t=os.clock()-t
    check("long history is quick",t<.2,t)
    S.db.log[S.me],S.db.lots[S.me]=real,realLots;S.historyChanged()
end

-- Selling to a player in a trade ----------------------------------------------------
do
    local log,lots=S.db.log[S.me],S.db.lots[S.me]
    local function reset(...) S.db.log[S.me]={};S.db.lots[S.me]={...};S.historyChanged() end
    local function lot(id,cost,age,qty) return {id=id,name=names[id],cost=cost,qty=qty or 1,at=S.now()-age} end
    local function give(items,theirs,more)
        fire("TRADE_SHOW");tradeBox={mine=items,theirs=theirs}
        for k,v in pairs(more or {}) do tradeBox[k]=v end
        fire("TRADE_ACCEPT_UPDATE",0,1);fire("TRADE_ACCEPT_UPDATE",1,1);tradeBox={};fire("TRADE_ACCEPT_UPDATE",0,0);fire("TRADE_CLOSED");fire("UI_INFO_MESSAGE",1,"Trade complete.");step(.2)
    end
    local function item(id,qty) return {id=id,name=names[id],qty=qty} end
    partner="Buyer";reset(lot(100,900000,60),lot(100,800000,600),lot(102,500000,600))
    give({item(100)},1000000)
    local e=S.log()[1]
    check("a direct sale is recorded without a cut",#S.log()==1 and e.kind=="sold" and e.net==1000000 and e.cut==0 and e.to=="Buyer" and e.trade and e.got>=S.now()-1)
    check("with the oldest purchase",e.cost==800000 and S.lots()[2].sold==1 and not S.lots()[1].sold,e.cost)
    check("and said",printed[#printed]:find("to Buyer for 100g. Profit 20g.",1,true)~=nil,printed[#printed])
    local h=S.history(false);check("it counts in the totals",h.days[S.DAYS].profit==200000 and h.sold==1 and h.cut==0 and h.items[1].gain==200000 and S.collected()==200000)
    S.show("History","History");step(.2);check("and in History",visible("+20g")~=nil);S.show("History","Ledger");step(.2);check("the ledger names the buyer",visible("Traded to Buyer")~=nil)
    S.show("Sell");step(.2);click("Collected");step(.2);check("and in Collected",visible("Collected (1)")~=nil and visible("+20g 00s")~=nil);click("All Items")
    give({item(100),nil,item(102)},2800000)
    check("different items share the gold by their cost",#S.log()==3 and S.log()[2].net==1800000 and S.log()[1].net==1000000 and S.log()[1].id==102,S.log()[2].net)
    -- Lost deposits belong to the next sale of the item, whoever bought it.
    do
        local t=S.now()
        local function entry(kind,id,ago,x) local e={kind=kind,id=id,name=names[id],qty=1,at=t-ago};for k,v in pairs(x) do e[k]=v end return e end
        local function sale(id,ago) return entry("sold",id,ago,{net=900000,cut=50000,cost=800000,bought=t-9000}) end
        S.db.lots[S.me]={}
        -- Not in the order of their times, because mail is read later.
        S.db.log[S.me]={sale(100,1000),entry("expired",100,500,{loss=7}),entry("cancelled",100,2000,{loss=1076}),entry("cancelled",102,2000,{loss=300}),entry("expired",100,3000,{loss=1076}),
            sale(100,4000),entry("cancelled",100,5000,{loss=44}),entry("cancelled",100,1500,{}),sale(102,2500),entry("sold",100,100,{net=5,cut=0})}
        S.historyChanged();local h=S.history(false);local l=S.log()
        check("each sale has the deposits lost before it",h.deposits[l[1]]==2152 and h.deposits[l[6]]==44 and h.deposits[l[9]]==nil and h.deposits[l[10]]==nil,h.deposits[l[1]])
        S.show("History","Ledger");step(.2)
        local function press(name) for _,f in ipairs(frames) do if f.kind=="Button" and f.text==name and f:IsVisible() then f.script.OnClick(f);step(.2);return end end end
        local function titles() -- left to right
            local list={}
            for _,f in ipairs(frames) do if f.label and f.arrow and f.kind=="Button" and f:IsVisible() and f.label.text~="" then list[#list+1]=f end end
            table.sort(list,function(a,b) return a.point[2]<b.point[2] end)
            for i,f in ipairs(list) do list[i]=f.label.text end return table.concat(list,", ")
        end
        press("Sold");check("order of Sold",titles()=="Item, Qty, Paid, Received, Profit, Deposits lost, Note, Held, When",titles())
        check("lost deposits are shown",visible(S.ink("bad","-21s 52c"))~=nil and visible("Not in stock")==nil)
        click("Deposits lost");local top;for _,f in ipairs(frames) do if f.entry and f.cells and f:IsVisible() then top=f break end end;check("and can be sorted",top.entry==l[1]);click("Deposits lost");click("Deposits lost")
        for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
        press("All");check("order of All",titles()=="Item, Qty, Paid, Received, Profit, What, Note, Held, When",titles())
        local function places() -- where the columns of the table on screen are
            local list={}
            for _,f in ipairs(frames) do if f.entry and f.cells and f:IsVisible() then for i,c in ipairs(f.cells) do list[i]=c.point[2]..":"..c.w end break end end
            for _,f in ipairs(frames) do if f.label and f.arrow and f.kind=="Button" and f:IsVisible() and f.label.text~="" then list[#list+1]=f.point[2]..":"..f.w end end
            return list
        end
        local all=places();press("Sold");local sold=places();press("Sales");local sales=places()
        check("order of Sales",titles()=="Item, Sold, Paid each, Received each, Profit each, Deposits lost, Total profit, Held, Last sold",titles())
        local same=#all==18 and #sold==18 and #sales==18
        for i=1,18 do if i~=6 and i~=7 and (all[i]~=sold[i] or all[i]~=sales[i]) then same=false end end
        check("columns stay in place between the tabs",same)
        check("an item adds up its lost deposits",h.items[1].id==100 and h.items[1].lost==2196 and visible(S.ink("bad","-21s 96c"))~=nil,h.items[1].lost)
        press("All")
    end
    -- What is no sale
    reset(lot(100,900000,60),lot(102,500000,600))
    give({item(100)},0);check("a gift",#S.log()==0)
    give({item(100)},500000,{id=102,name=names[102]});check("a swap",#S.log()==0 and #S.lots()==2)
    give({item(100)},500000,{gold=100});check("gold both ways",#S.log()==0)
    give({item(101)},500000);check("something never bought",#S.log()==0)
    give({item(100),item(101)},500000);check("a mix with something never bought is said",#S.log()==0 and printed[#printed]:find("not in History",1,true)~=nil)
    give({[7]=item(100)},500000);check("an item that is only shown",#S.log()==0)
    fire("TRADE_SHOW");tradeBox={mine={item(100)},theirs=900000};fire("TRADE_ACCEPT_UPDATE",0,1);tradeBox={};fire("TRADE_CLOSED");step(.2);check("a cancelled trade",#S.log()==0)
    S.recordListing({id=101,name=names[101],qty=1,price=600000});give({item(101)},500000)
    check("something you listed counts without a profit",#S.log()==2 and S.log()[1].id==101 and S.log()[1].cost==nil and S.log()[1].net==500000)
    give({item(100,1),item(100,2)},2700000);local n=0;for _,x in ipairs(S.log()) do if x.id==100 then n=n+x.qty end end;check("stacks add up",n==3,n)
    partner=nil;S.db.log[S.me],S.db.lots[S.me]=log,lots;S.historyChanged();S.show("Deals");step(.2)
end

-- Random suffixes and failures -----------------------------------------------------
click("Deals")
browse.results={{itemKey={itemID=101,itemLevel=0,itemSuffix=7}}};books[101]={listing(1,101,500000,"Bob")}
S.findSellers(S.items[101],400000);step(.2);deliver();deliver()
check("suffix item removed",S.db.variants[101]==true and S.offer.count==0)
S.offer=nil;browse.results={};S.findSellers(S.items[100],850000);step(.2);deliver()
check("no listings explained",S.offer.status=="Nobody else is selling this right now.",S.offer.status)
silent=true;S.findSellers(S.items[100],850000);step(20);silent=false
check("silent AH times out",S.offer.status:find("did not answer",1,true)~=nil and not S.offer.busy,S.offer.status)
S.findSellers(S.items[100],850000);fire("AUCTION_HOUSE_CLOSED");step(.3)
check("closing cancels",not S.searching())
click("Settings");check("settings draws",visible("Minimum profit")~=nil)
do
    local function box(value) for _,f in ipairs(frames) do if f.kind=="EditBox" and f:IsVisible() and f.text==value then return f end end end
    local function type_(b,str) b.focus=true;b:SetText(str);if b.script.OnTextChanged then b.script.OnTextChanged(b,true) end end
    click("Messages")
    local b,good=box(S.set.msgOffer),"Selling {item} for {offer}?"
    type_(b,good);step(3);check("typing is not replaced",b.text==good,b.text)
    b:ClearFocus();step(3);check("template saved on leaving the box",S.set.msgOffer==good and b.text==good,b.text)
    type_(b,"Hello there");b:ClearFocus();step(3)
    check("no parameters needed",S.set.msgOffer=="Hello there" and visible("Saved.")~=nil and not visible("Not saved"),S.set.msgOffer)
    type_(b,"For {price}?");b:ClearFocus();step(3)
    check("unknown parameter is pointed out",S.set.msgOffer=="For {price}?" and visible("{price} is not a parameter")~=nil,S.set.msgOffer)
    type_(b,good);b:ClearFocus();step(3)
    local chips={}
    for _,f in ipairs(frames) do if f.kind=="Button" and f:IsVisible() and tostring(f.text):find("^{%a+}$") then chips[#chips+1]=f end end
    check("every message shows its parameters",#chips==4*#S.params,#chips)
    local last=chips[#chips];check("parameters fit their card",last.point[2]+last.w<=last.parent.w-10,last.point[2]+last.w)
    chips[4].script.OnClick(chips[4]);step(3)
    check("parameter goes at the end",b.text==good.."{seller}" and b.focus and S.set.msgOffer==good,b.text)
    b.cursor=0;chips[3].script.OnClick(chips[3]);b:ClearFocus();step(3)
    check("parameter goes at the cursor and is saved",S.set.msgOffer=="{ask}"..good.."{seller}",S.set.msgOffer)
    type_(b,("x"):rep(198));b.cursor=nil;chips[1].script.OnClick(chips[1])
    check("parameter is never cut off",b.text==("x"):rep(198) and visible("No room for {item}")~=nil,b.text)
    type_(b,good);b:ClearFocus();step(3)
    for _,k in ipairs(S.params) do
        local out=S.fill("{"..k.."}",{id=100,name="Libram of Focus",ask=1000000,seller="Bob-Realm"},900000)
        check("parameter is filled in: "..k,out~="" and not out:find("{",1,true),out)
    end
    type_(b,"Selling |?");b:ClearFocus();step(3)
    check("refused template stays to be fixed",b.text=="Selling |?" and S.set.msgOffer==good and visible("Not saved")~=nil,b.text)
    b.focus=true;b.script.OnEscapePressed(b);step(.3);check("escape restores the saved template",b.text==good and not visible("Not saved"),b.text)
    type_(b,S.defaults.msgOffer);b.script.OnEnterPressed(b);step(3);check("enter saves",S.set.msgOffer==S.defaults.msgOffer and b.text==S.defaults.msgOffer,b.text)
    click("Offers")
    local r=box("85");type_(r,"80%");r:ClearFocus();step(2);check("number saved on leaving the box",S.set.openPct==80 and r.text=="80",r.text)
    type_(r,"abc");r:ClearFocus();step(2);check("bad number goes back",r.text=="80",r.text)
    local l=box("60");type_(l,"95");l:ClearFocus();step(2);check("lowest offer stops at the first offer",S.set.lowPct==80 and l.text=="80",l.text)
    type_(r,"70");r:ClearFocus();step(2);check("first offer takes the lowest with it",S.set.openPct==70 and S.set.lowPct==70 and l.text=="70",l.text)
    S.set.openPct,S.set.lowPct=S.defaults.openPct,S.defaults.lowPct;S.rerank();step(.3)
    for str,want in pairs({["6"]=21600,["6h"]=21600,["1.5h"]=5400,["30m"]=1800,["1h 30m"]=5400,["90 M"]=5400,["0"]=0,["0m"]=0,["999"]=604800}) do
        check("wait "..str,S.parseWait(str)==want,S.parseWait(str))
    end
    for _,str in ipairs({"","abc","h","m","-1","5x"}) do check("bad wait "..str,S.parseWait(str)==nil,S.parseWait(str)) end
    for _,v in ipairs({0,1800,3600,5400,604800}) do check("wait text round trip "..v,S.parseWait(S.waitText(v))==v,S.waitText(v)) end
    local offer,contacts=S.offer,S.db.contacts
    local seller={seller="Cooldowntest",price=1000000,qty=1}
    S.offer={id=100,item=S.items[100],amount=500000,all={seller},rows={seller},count=0}
    S.db.contacts={[S.playerKey("Cooldowntest")]=S.now()-7200}
    S.recheckSellers();check("default cooldown blocks",S.set.cooldown==21600 and seller.skip=="Contacted 2h ago",seller.skip)
    local c=box("6h");type_(c,"1h");c:ClearFocus();step(.5)
    check("shorter cooldown applies at once",S.set.cooldown==3600 and c.text=="1h" and not seller.skip and S.offer.count==1,seller.skip)
    type_(c,"3h");c:ClearFocus();step(.5);check("longer cooldown applies at once",seller.skip~=nil and S.offer.count==0)
    type_(c,"abc");c:ClearFocus();step(.5);check("bad cooldown goes back",S.set.cooldown==10800 and c.text=="3h",c.text)
    S.db.contacts[S.playerKey("Cooldowntest")]=S.now()
    type_(c,"0");c:ClearFocus();step(.5);check("zero means no wait",S.set.cooldown==0 and not seller.skip and S.cooldownNote():find("right away",1,true)~=nil,seller.skip)
    S.offer,S.db.contacts,S.set.cooldown=offer,contacts,S.defaults.cooldown;S.refresh();step(.3)
end
do
    for id,want in pairs({[100]="formulas",[101]="armor",[201]="shield",[202]="jewelry",[203]="trinket",[204]="weapon",[205]="rest",[206]="rest",
        [207]="plans",[208]="schematics",[209]="recipes",[210]="pets",[211]="rest"}) do
        local got=S.kind({id=id,name="Thing"});check("kind "..id,got==want,got)
    end
    check("kind by name",S.kind({id=212,name="Schematic: Thing"})=="schematics")
    check("name alone does not make a recipe",S.kind({id=213,name="Design: Thing"})=="rest")
    check("kind of an unknown item",S.kind({id=999,name="Plans: Thing"})=="plans" and S.kind({id=999,name="Thing"})=="rest")
    local function has(id) for _,c in ipairs(S.candidates()) do if c.id==id then return true end end return false end
    local function toggle(kind) for _,f in ipairs(frames) do if f.kind=="CheckButton" and f.kindName==kind and f:IsVisible() then
        f.checked=not f.checked;f.script.OnClick(f);step(.2);return f end end end
    click("Deal limits")
    check("types start on",has(100) and next(S.db.skipKinds)==nil)
    local b=toggle("formulas")
    check("type turned off",b and not b.checked and not has(100) and ThriftyJenkinsDB.skipKinds.formulas==true)
    toggle("formulas");check("type turned back on",has(100) and next(S.db.skipKinds)==nil)
    toggle("rest");check("other types stay",has(100) and not S.kindShown({id=205,name="Thing"}) and not S.kindShown({id=206,name="Thing"}));toggle("rest")
    local boxes=0;for _,f in ipairs(frames) do if f.kind=="CheckButton" and f.kindName and f:IsVisible() then boxes=boxes+1 end end
    check("one box per type and tier",boxes==20 and #S.kinds==16 and #S.tiers==4,boxes)
    -- Gear filters, with the original defaults.
    S.watchCatalog[901]="armor/g--";S.watchCatalog[902]="armor/b--";S.watchCatalog[903]="armor/e--";S.watchCatalog[904]="armor/b-c"
    S.watchCatalog[905]="armor/gr-";S.watchCatalog[906]="armor/---"
    for id=901,909 do instant[id]={"INVTYPE_FEET",4,2} end;instant[273884]=instant[901]
    local function shown(id,quality,name) return S.kindShown({id=id,name=name or "Thing",quality=quality or 3}) and true or false end
    check("gear defaults",not shown(901) and shown(902) and shown(903) and not shown(904) and not shown(905) and not shown(906) and not shown(907))
    check("gear filters leave other types alone",shown(205) and shown(100) and shown(999))
    toggle("armor");check("armor off hides it in every quality",not shown(902) and not shown(903) and shown(205));toggle("armor")
    -- Settings saved when crafting materials, consumables and the rest were separate.
    S.db.skipKinds.mats=true;fire("ADDON_LOADED","ThriftyJenkins");check("one old type off keeps the rest on",next(S.db.skipKinds)==nil)
    for _,k in ipairs({"mats","consumes","other"}) do S.db.skipKinds[k]=true end
    fire("ADDON_LOADED","ThriftyJenkins");check("all old types off turns the rest off",S.db.skipKinds.rest==true and S.db.skipKinds.mats==nil)
    fire("ADDON_LOADED","ThriftyJenkins");check("the rest stays off after a reload",S.db.skipKinds.rest==true);S.db.skipKinds.rest=nil
    toggle("gearGreen");check("fixed greens only",shown(901) and not shown(905));toggle("gearGreen")
    toggle("gearRare");check("rare off",not shown(902) and shown(903));toggle("gearRare")
    toggle("gearEpic");check("epic off",not shown(903) and shown(902));toggle("gearEpic")
    S.watchCatalog[908]="armor/g-c"
    toggle("gearGreen");check("crafted greens off",not shown(908,2));toggle("gearCrafted")
    check("crafted greens on, without crafted rares",shown(908,2) and not shown(904) and not shown(273884) and not shown(907));toggle("gearCrafted");toggle("gearGreen")
    toggle("craftMid");check("crafted rares on",shown(904) and shown(273884) and not shown(273884,4) and not shown(907));toggle("craftMid");S.watchCatalog[908]=nil
    toggle("gearUnknown");check("unknown source on",shown(907) and not shown(907,2) and not shown(907,1) and not shown(907,3,"Thing of the Bear") and not shown(273884));toggle("gearUnknown")
    for _,k in ipairs({"gearGreen","gearRare","gearEpic","gearCrafted","gearUnknown"}) do check("restored "..k,S.set[k]==S.defaults[k]) end
    if DUMP_SETTINGS then drawPage(DUMP_SETTINGS) end
end
-- Themes
do
    local T=S.theme
    check("themes are listed",#S.themes==10 and #S.accents==9,#S.themes)
    local worst,where=99,""
    local function need(name,a,b) local c=S.contrast(a,b);if c<worst then worst,where=c,name end end
    for _,who in ipairs({"SHAMAN","PRIEST"}) do
        class=who
        for _,t in ipairs(S.themes) do for _,a in ipairs(S.accents) do
            local c,name=S.resolveTheme(t.key,a.key),t.key.."/"..a.key.."/"..who.." "
            for _,on in ipairs({"bg","side","panel","raised"}) do for _,role in ipairs({"text","muted","head","good","bad","warn"}) do need(name..role.." on "..on,c[role],c[on]) end end
            for _,role in ipairs({"price","sold","listed"}) do need(name..role.." on panel",c[role],c.panel) end
            need(name.."button text",c.onAccent,c.accent);need(name.."picked",c.head,c.soft);need(name.."own bubble",c.text,c.mine);need(name.."input",c.text,c.input)
        end end
    end
    check("everything can be read in every theme and accent",worst>=4.5,where.." "..worst)
    class="SHAMAN"
    local function rgb(c) return string.format("%.3f,%.3f,%.3f",c[1],c[2],c[3]) end
    click("Appearance")
    local cards,dots={},{}
    for _,f in ipairs(frames) do if f:IsVisible() then if f.themeKey then cards[f.themeKey]=f elseif f.accentKey then dots[f.accentKey]=f end end end
    local win=cards.midnight.parent.parent.parent.parent
    local function press(b) b.script.OnClick(b);step(.2) end
    local before=rgb(win.fill)
    press(cards.midnight)
    check("a theme applies at once and is saved",rgb(win.fill)~=before and rgb(win.fill)==rgb(S.theme.bg) and ThriftyJenkinsDB.settings.theme=="midnight",rgb(win.fill))
    local label=visible("Row spacing");check("text follows the theme",rgb(_G[label.font].color)==rgb(S.theme.text))
    press(cards.parchment)
    check("item colors are adjusted on a light theme",S.contrast({tonumber(S.colorName(100):sub(5,6),16)/255,tonumber(S.colorName(100):sub(7,8),16)/255,tonumber(S.colorName(100):sub(9,10),16)/255},S.theme.panel)>=4.5,S.colorName(100))
    check("tint reads named colors",not S.tint("|cnIQ3:|Hitem:1|h[x]|h|r"):find("|cn",1,true) and S.tint("|cffffffffx|r")~="|cffffffffx|r")
    local own=rgb(S.theme.accent);press(dots.class)
    check("class accent",rgb(S.theme.accent)=="0.000,0.440,0.870" and S.set.accent=="class" and visible("Your class")~=nil,rgb(S.theme.accent))
    press(dots.theme);check("accent back to the theme",rgb(S.theme.accent)==own)
    press(cards.ledger);check("and back",rgb(win.fill)==before)
    S.set.theme="gone";S.repaint();check("an unknown saved theme falls back",S.theme and rgb(S.theme.bg)==before);S.setLook("theme","ledger")
    -- Opacity: the first of the two steppers.
    local minus,default
    for _,f in ipairs(frames) do if f.kind=="Button" and f:IsVisible() then if f.text=="-" and not minus then minus=f elseif f.text=="Default" and not default then default=f end end end
    press(minus);press(minus);check("window can be see-through",S.set.opacity==90 and win.fill[4]==.9,win.fill[4])
    for _=1,20 do press(minus) end;check("but never vanishes",S.set.opacity==50,S.set.opacity)
    press(default);check("solid again",S.set.opacity==100 and win.fill[4]==1)
    -- Row spacing
    local function rows(kind) click(kind);click("Deals");local n,h=0,nil;for _,f in ipairs(frames) do if f.cells and f.action and f:IsVisible() then n,h=n+1,f.h end end;click("Settings");return n,h end
    local real=S.candidates
    local one=S.candidates()[1];local many={};for i=1,40 do many[i]=one end
    S.candidates=function() return many end
    local small,h1=rows("Compact");local wide,h2=rows("Spacious");local usual=rows("Comfortable")
    check("row spacing changes how many fit",small>usual and usual>wide and h1<h2 and S.set.density=="cozy",small.." "..usual.." "..wide)
    -- Scrollbar: drag the list to its end.
    click("Deals")
    local list,bar
    for _,f in ipairs(frames) do if f.script.OnMouseDown and f.w==8 and f:IsVisible() then bar=bar or f end end
    check("a long list has a scrollbar",bar~=nil)
    rawset(bar,"GetTop",function() return 500 end)
    local cx,cy=cursorX,cursorY
    cursorY=495;bar.script.OnMouseDown(bar);cursorY=100;step(.2)
    many[40]={};for k,v in pairs(one) do many[40][k]=v end;many[40].ask=12340000;S.refresh();step(.2)
    check("dragging reaches the end",visible("1234g")~=nil)
    bar.script.OnMouseUp(bar);cursorX,cursorY=cx,cy
    check("dragging stops",bar.script.OnUpdate==nil)
    if SHOT then drawPage(SHOT("many")) end
    S.candidates=real;S.refresh();step(.2)
    check("a short list has none",not bar:IsVisible())
    -- The header
    do
        local function named(title) for _,f in ipairs(frames) do if f.kind=="Button" and f.title==title and f:IsVisible() then return f end end end
        for _,t in ipairs({"Reload prices","Settings","Close"}) do check(t.." is a round button",named(t)~=nil and named(t).text=="" and named(t).w==28) end
        local pill=visible(S.marketTitle(S.market));check("house and age are one button in the middle",pill.kind=="Button" and pill.point[2]*2+pill.w==960 and pill.text:find("•",1,true)~=nil,pill.text)
        local reloaded=0;C_UI={Reload=function() reloaded=reloaded+1 end};click("Reload prices");C_UI=nil;check("the arrow reloads",reloaded==1)
        click("Settings");check("the cogwheel opens Settings",visible("Appearance")~=nil);if SHOT then drawPage(SHOT("header")) end;click("Deals")
        if SHOT then drawPage(SHOT("header-deals")) end
    end
    -- Auction house menu
    local house=visible(S.marketTitle(S.market));local was=S.market
    house.script.OnClick(house);step(.2)
    local other=visible(S.marketTitle("us-2-111"));check("menu lists the auction houses",other~=nil and visible(S.marketTitle("us-2-113"))~=nil)
    if SHOT then drawPage(SHOT("menu")) end
    other.script.OnClick(other);step(.2)
    check("picking one switches and closes the menu",S.market=="us-2-111" and S.db.market[S.me]=="us-2-111" and visible(S.marketTitle("us-2-113"))==nil,S.market)
    S.useMarket(was);step(.2)
    -- From an empty list to the limits
    S.set.minROI=500;S.rerank();step(.2);check("empty list explains itself",visible("Nothing matches your limits")~=nil)
    if SHOT then drawPage(SHOT("empty")) end
    click("Open limits");check("and leads to the limits",visible("What counts as a good deal")~=nil and visible("0 deals shown")~=nil)
    S.set.minROI=S.defaults.minROI;S.rerank();step(.2)
    check("version and date in settings",visible("Version "..S.version)~=nil and visible(S.released and "Released "..S.released or "Not a release")~=nil,S.version)
    check("version is the one in the toc",S.version==C_AddOns.GetAddOnMetadata("ThriftyJenkins","Version"),S.version)
    -- Clearing asks twice
    local blocked=S.db.blocked;S.db.blocked={x="X"}
    click("General");click("Clear do-not-contact list (1)");check("clearing asks first",S.db.blocked.x~=nil and visible("Click again to clear 1")~=nil)
    step(6);check("and forgets after a while",visible("Click again to clear")==nil)
    click("Clear do-not-contact list");click("Click again");check("second click clears",next(S.db.blocked)==nil)
    S.db.blocked=blocked;S.refresh();step(.2)
    -- Known flippers
    do
        local old,offer,contacts,asked,realms=S.db.flippers,S.offer,S.db.contacts,S.db.asked,{GetNormalizedRealmName,GetRealmName}
        S.db.flippers,S.db.contacts,S.db.asked={},{},{}
        GetNormalizedRealmName=function() return "" end;GetRealmName=function() return "" end
        local box;for _,f in ipairs(frames) do if f.flippers and f.kind=="EditBox" then box=f end end
        local function names() local t={};for _,x in ipairs(S.flipperList()) do t[#t+1]=x.name end return table.concat(t,",") end
        local function add(text) box:SetText(text);box.script.OnEnterPressed(box);step(.2) end
        click("Settings");click("General");check("no flippers yet",visible("Nobody yet")~=nil)
        add("loogie  chugger , Bony-Britches,");check("flippers are added",names()=="Bony Britches,Loogie Chugger" and visible("Added 2.")~=nil and box:GetText()=="",names())
        check("and listed",visible("Loogie Chugger")~=nil and visible("Nobody yet")==nil)
        add("LOOGIE CHUGGER");check("nobody is added twice",names()=="Bony Britches,Loogie Chugger" and visible("Already on the list")~=nil)
        add("Loogie, Cara Triel");check("a name without its surname stays to be fixed",#S.flipperList()==3 and box:GetText()=="Loogie" and visible("Add the surname too: Loogie")~=nil)
        box:SetText("")
        if SHOT then drawPage(SHOT("flippers")) end
        S.removeFlipper("cara triel-")
        local old100,results,at=books[100],browse.results,S.atAH
        S.atAH=true
        browse.results={{itemKey={itemID=100,itemLevel=0,itemSuffix=0}}}
        local function find(...)
            books[100]={};for i,n in ipairs({...}) do books[100][i]=listing(600+i,100,1000000+i,n) end
            S.live={};S.findSellers(S.items[100],850000);for _=1,20 do step(.2);deliver() end
        end
        local function rows() local t={};for _,r in ipairs(S.offer.rows) do t[#t+1]=r.seller end return table.concat(t,",") end
        find("Loogie Chugger","Annie Oak","Bony Britches","Ben Elm")
        check("flippers are not among the sellers",rows()=="Annie Oak,Ben Elm" and S.offer.count==2,rows())
        check("their price still counts",S.offer.found and S.live[100].first==1000001)
        add("Ben Elm");check("one added now leaves at once",rows()=="Annie Oak" and S.offer.count==1,rows())
        S.removeFlipper("ben elm-");check("one removed is back at once",rows()=="Annie Oak,Ben Elm" and S.offer.count==2,rows())
        -- One added while whispers are being sent
        local before=#chat
        S.whisperAll();S.addFlippers("Ben Elm");for _=1,40 do step(.2) end
        local ben=false;for i=before+1,#chat do if tostring(chat[i].to):find("Ben") then ben=true end end
        check("nor whispered when added during a run",#chat==before+1 and not ben,#chat-before)
        find("Loogie Chugger","Bony Britches");click("Deals");step(.2)
        check("only flippers left",#S.offer.rows==0 and S.offer.count==0 and visible("Only known flippers are selling this")~=nil,S.offer.status)
        for i=#S.threads(),1,-1 do if S.threads()[i].seller=="Annie Oak" then table.remove(S.threads(),i) end end
        books[100],browse.results,S.atAH=old100,results,at
        S.db.flippers,S.offer,S.db.contacts,S.db.asked,S.live=old,offer,contacts,asked,{}
        GetNormalizedRealmName,GetRealmName=realms[1],realms[2]
        S.rerank();click("Settings");step(.2)
    end
    if SHOT then
        for _,name in ipairs({"Deal limits","Offers","Messages","Appearance","General","Beta"}) do click(name);drawPage(SHOT("settings-"..name:gsub(" ","-"):lower())) end
        click("Appearance")
        for _,t in ipairs({"parchment","stormwind","daylight","contrast"}) do S.setLook("theme",t);step(.2);drawPage(SHOT("appearance-"..t)) end
        S.setLook("theme","ledger");step(.2)
    end
    -- Hovering must work on every page.
    for _,name in ipairs({"Deal limits","Offers","Messages","Appearance","General","Beta"}) do click(name)
        for i=1,#frames do local f=frames[i];if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f);if f.script.OnLeave then f.script.OnLeave(f) end end end end
end
-- Closing the bags with the auction house
do
    click("General")
    local box;for _,f in ipairs(frames) do if f.settingKey=="closeBags" then box=f end end
    local other=CreateFrame("Frame",nil,UIParent);BetterBagsBagBackpack=other
    local function arrive() fire("AUCTION_HOUSE_CLOSED");bagsOpen=true;other:Show();fire("AUCTION_HOUSE_SHOW") end
    arrive();step(1);check("bags are left alone by default",S.defaults.closeBags==false and bagsOpen and other:IsShown())
    box.checked=true;box.script.OnClick(box);arrive()
    check("bags close with the auction house",not bagsOpen and not other:IsShown())
    bagsOpen=true;other:Show();step(.2);check("also those that open a moment later",not bagsOpen and not other:IsShown())
    step(1);bagsOpen=true;other:Show();step(1);check("opened by hand they stay open",bagsOpen and other:IsShown())
    combat=true;arrive();step(1);check("nothing is closed in combat",bagsOpen and other:IsShown());combat=false
    box.checked=false;box.script.OnClick(box);BetterBagsBagBackpack=nil;other:Hide();step(.2)
    click("Settings")
end
-- On-screen button
do
    click("General")
    local b,box,auto
    for _,f in ipairs(frames) do
        if f.settingKey=="autoUpdate" then auto=f end
        if f.kind=="Button" and f.parent==UIParent and f.script.OnDragStart then b=f end
        if f.settingKey=="launcher" then box=f end
    end
    check("on-screen button shown by default",b and b:IsVisible() and box and box.checked==true)
    local function tick(v) box.checked=v;box.script.OnClick(box);step(.2) end
    tick(false);check("button can be hidden",not b:IsVisible() and ThriftyJenkinsDB.settings.launcher==false and box.checked==false)
    tick(true);check("button can be shown again",b:IsVisible() and S.set.launcher==true)
    check("auto-update is on by default",auto and auto.checked==true and S.defaults.autoUpdate==true and visible("Enable Auto-Update")~=nil)
    auto.checked=false;auto.script.OnClick(auto);step(.2)
    check("auto-update can be turned off",ThriftyJenkinsDB.settings.autoUpdate==false and auto.checked==false)
    auto.checked=true;auto.script.OnClick(auto);step(.2);check("and on again",ThriftyJenkinsDB.settings.autoUpdate==true)
    local settings=box.parent.parent.parent
    local function open() return settings.parent:IsShown() end
    b.script.OnClick(b);step(.2);check("button closes the window",not open() and b:IsVisible())
    b.script.OnClick(b);step(.2);check("button opens Chats",open() and not settings:IsShown() and visible("Search name or item")~=nil)
    b.script.OnEnter(b);b.script.OnDragStart(b);b.point={"TOPLEFT",UIParent,"BOTTOMLEFT",321,456}
    b.script.OnDragStop(b);b.script.OnClick(b);step(.2)
    local at=S.db.launcherAt
    check("dragging saves the place and does not click",open() and at and at.x==321 and at.y==456)
    b.script.OnLeave(b)
    -- A new login puts the button back where it was dropped. Only the interface is loaded again, as the other files hook the client.
    local n,fonts=#frames,{}
    for k,v in pairs(_G) do if type(v)=="table" and rawget(v,"kind")=="Font" then fonts[k]=v end end
    local again={db=S.db,set=S.set,defaults=S.defaults,on=function(_,fn) fn() end,onTick=function() end,refresh=function() end}
    for _,file in ipairs({"Theme","Widgets","UI"}) do assert(loadstring(READ(ROOT.."/"..file..".lua")))("ThriftyJenkins",again) end
    for i=n+1,#frames do local f=frames[i];if f.kind=="Button" and f.parent==UIParent then again=f end end
    for k,v in pairs(fonts) do _G[k]=v end
    check("place is restored",again and again.point[4]==321 and again.point[5]==456)
    again:Hide();GameTooltip:Show()
    click("Settings")
end
-- The red circle on the button
do
    local b
    for _,f in ipairs(frames) do if f.kind=="Button" and f.parent==UIParent and f.badge and f:IsVisible() then b=f end end
    local externals,threads=S.db.external[S.me],S.db.chats[S.me]
    S.db.external[S.me],S.db.chats[S.me]={},{};S.refresh();step(.2)
    check("nothing new, no red circle",b.w==44 and not b.badge:IsShown() and b.alpha==.7)
    fire("CHAT_MSG_WHISPER","hello there","Somebody-TestRealm");step(.3)
    check("a whisper shows a red circle",b.badge:IsVisible() and b.badge.n.text:find("1",1,true)~=nil and b.alpha==1)
    b.script.OnEnter(b);b.script.OnLeave(b);check("it stays bright",b.alpha==1)
    S.externals()[1]=nil;S.refresh();step(.2);check("and goes when it is read",not b.badge:IsShown() and b.alpha==.7)
    S.db.external[S.me],S.db.chats[S.me]=externals,threads;S.refresh();step(.2)
end
-- Find Portal, the other part of Chats
do
    local externals,threads,faction=S.db.external[S.me],S.db.chats[S.me],UnitFactionGroup
    S.db.external[S.me],S.db.chats[S.me]={},{};step(10)
    check("the Alliance has its own cities",S.portals()[1][1]=="Stormwind");UnitFactionGroup=function() return "Horde" end
    -- The page is built once, so it still has the cities of the Alliance. Build it again for the Horde.
    local host=CreateFrame("Frame",nil,S.window);host:SetPoint("TOPLEFT",0,-74);host:SetSize(960,526)
    local draw=S.buildPortals(host)
    local function press(label) local ok=click(label);draw();return ok end
    local function pass(s) step(s);draw() end
    S.show("Chats","Find Portal");step(.2);check("the menu of Chats opens it",S.chatsView=="Find Portal" and visible("Find Portal")~=nil and visible("Port to SW")~=nil and visible("Search name or item")==nil)
    for _,f in ipairs(frames) do if f.menu and f:IsVisible() and f.text=="Find Portal" then f.script.OnClick(f);break end end;step(.2)
    check("with both parts",click("Chats") and S.chatsView=="Chats" and visible("Search name or item")~=nil);S.window:Hide();host.parent=UIParent;draw()

    -- Trade chat
    channels={1,"General - Orgrimmar",false};draw();check("no Trade chat, no post",visible("There is no Trade chat here")~=nil and not press("Port to TB") and S.postPortal(1)==false and #trade==0)
    channels={1,"General - Orgrimmar",false,2,"Trade - City",true};draw();check("also when it is only for cities",not press("Port to TB"))
    channels={1,"General",false,2,"Handel",false};check("the second channel in other languages",S.tradeChannel()==2)
    channels={1,"General - Orgrimmar",false,2,"Services",false,4,"Trade - City",false};draw()
    check("it says where it posts",visible("Posts once in Trade - City.")~=nil)
    check("a click posts once",press("Port to TB") and #trade==1 and trade[1].to==4 and trade[1].text=="WTB port to Thunder Bluff from Orgrimmar",trade[1] and trade[1].text)
    check("not again while waiting",not press("Port to TB") and not press("Port to Org") and S.postPortal(1)==false and #trade==1 and visible("Asked for Thunder Bluff.")~=nil and visible("Waiting ")~=nil)
    pass(9);check("nothing before 10 seconds",visible("10 seconds have passed")==nil)
    pass(1.5);check("then it asks",visible("10 seconds have passed")~=nil and visible("Would you like to find mages in the area?")~=nil and not S.window:IsShown())
    if SHOT then drawPage(SHOT("portal-question")) end
    local n=#who.sent;click("No");check("No closes it",visible("10 seconds have passed")==nil and #who.sent==n)
    press("Port to UC");grouped=true;pass(11);check("not when someone invited you",#trade==2 and S.portal.asking==nil and visible("10 seconds have passed")==nil);grouped=false
    press("Port to TB");pass(11)

    -- Yes looks for mages
    local blizzard,opened=CreateFrame("Frame"),0;blizzard:RegisterEvent("WHO_LIST_UPDATE");blizzard:SetScript("OnEvent",function() opened=opened+1 end)
    S.locate({key="x-testrealm",seller="X"},true);step(.3);check("Yes waits for the last search",visible("Yes, in ")~=nil and not click("Yes, in "))
    who.results={};fire("WHO_LIST_UPDATE");opened=0;step(6);n=#who.sent
    check("Yes searches here",click("Yes, find mages") and #who.sent==n+1 and who.sent[#who.sent]=='c-"Mage" z-"Orgrimmar" 40-60' and S.window:IsShown() and S.chatsView=="Find Portal",who.sent[#who.sent])
    draw();check("and says so",visible("Looking for mages...")~=nil and visible("10 seconds have passed")==nil);S.window:Hide()
    local function mage(name,level,class) return {fullName=name,level=level,filename=class or "MAGE",area="Orgrimmar"} end
    S.db.blocked[S.playerKey("Blocked")]="Blocked"
    who.results={mage("Zapper",45),mage("Frosty Bolt",60),mage("Young",39),mage("Stabby",60,"ROGUE"),mage((UnitName()),60),mage("Blocked",60)}
    fire("WHO_LIST_UPDATE");pass(.3);S.db.blocked[S.playerKey("Blocked")]=nil
    check("mages of the level are listed, 60 first",#S.mages.list==2 and S.mages.list[1].name=="Frosty Bolt" and visible("Mages in Orgrimmar")~=nil and visible("2 online")~=nil,#S.mages.list)
    check("without yourself, others and the blocked",visible("Young")==nil and visible("Stabby")==nil)
    check("the Who window stays closed",opened==0 and who.ui==false);blizzard:UnregisterEvent("WHO_LIST_UPDATE")
    local function pick(name) for _,f in ipairs(frames) do if f.mage and f.mage.name==name and f:IsVisible() then f.script.OnClick(f);return pass(.2) end end end
    check("the city of the post is picked",S.portal.city==3 and visible("a port to Thunder Bluff from you")~=nil and S.externals()[1]==nil)
    n=#chat;pick("Zapper");press("Undercity");check("another can be picked",S.portal.city==2 and visible("a port to Undercity from you")~=nil and #chat==n)
    press("Ask for an invite")
    check("the picked mage is asked",#chat==n+1 and chat[#chat].to=="Zapper" and chat[#chat].text=="Hi! I'd like to buy a port to Undercity from you. Could you please inv me?",chat[#chat].text)
    check("one click is one whisper",not press("Ask for an invite") and #chat==n+1)
    deliver();pass(.3);check("it shows as asked",visible("Asked")~=nil and visible("Delivered")~=nil and #S.externals()==1 and not S.hasReply(S.externals()[1]))
    -- An answer with a price is not about one of your auctions.
    local mine=S.db.mine[S.me];S.db.mine[S.me]={{id=100,name="Libram of Focus",price=10000,qty=1,till=S.now()+600}}
    fire("CHAT_MSG_WHISPER","sure, 1g for the deal","Zapper-TestRealm");pass(.3)
    local t=S.externals()[1]
    check("the answer is in the same chat",visible("sure, 1g for the deal")~=nil and visible("Replied")~=nil and t.id==nil and t.counter==nil and #t.msgs==2 and t.unread==nil);S.db.mine[S.me]=mine
    pass(6);n=#who.sent;who.results={mage("Frosty Bolt",60)};check("Refresh",press("Refresh") and #who.sent==n+1);fire("WHO_LIST_UPDATE");pass(.3)
    check("who you write with stays after leaving",#S.mages.list==2 and S.mages.list[2].name=="Zapper" and S.mages.list[2].left and visible("No longer here")~=nil and visible("sure, 1g")~=nil)
    check("one search at a time",not press("Refresh") and visible("Wait ")~=nil)
    offline["Frosty Bolt"]=true;pick("Frosty Bolt")
    press("Ask for an invite");deliver();pass(.3);check("an offline mage is said",visible("Not sent")~=nil and visible("Not delivered, offline")~=nil);offline["Frosty Bolt"]=nil
    -- A mage you also made an offer to: the two are kept apart.
    local seller={key=S.playerKey("Frosty Bolt"),seller="Frosty Bolt",id=100,name=names[100],offer=500000,ask=900000,max=600000,resale=900000,state="sent",msgs={{text="offer",me=true,at=S.now()-50}},at=S.now()-50}
    for i=#S.externals(),1,-1 do S.externals()[i]=nil end;S.threads()[1]=seller
    local asked=S.db.asked;S.db.asked={}
    S.writeMage(S.mages.list[1],S.portalText("Orgrimmar"));deliver()
    check("asking for a portal is no offer",S.askedBefore(100,"Frosty Bolt")==nil and #seller.msgs==2)
    fire("CHAT_MSG_WHISPER","yes","Frosty Bolt-TestRealm");step(.2);check("and a yes to it accepts none",seller.intent==nil and seller.state=="sent" and seller.unread==1,seller.state)
    seller.portal=S.now()-1801;fire("CHAT_MSG_WHISPER","yes","Frosty Bolt-TestRealm");step(.2);check("later a yes is about the offer again",seller.intent=="yes" and seller.state=="replied")
    S.db.asked=asked
    -- Nobody there, no answer, too soon
    step(6);zone="Durotar";who.results,S.mages.list={},{};draw();press("Refresh");check("another zone",who.sent[#who.sent]:find("Durotar",1,true)~=nil)
    fire("WHO_LIST_UPDATE");pass(.3);check("nobody there",visible("No mages here right now")~=nil and visible("Ask for an invite")==nil)
    step(6);draw();press("Refresh");pass(9);check("no answer is said",visible("WoW did not answer")~=nil and S.mages.busy==nil)
    S.locate({key="x-testrealm",seller="X"},true);S.findMages();draw();check("too soon is said",visible("Too soon.")~=nil)
    host:Hide();step(10)
    -- The real page
    zone="Orgrimmar";S.db.external[S.me],S.db.chats[S.me]={},{};S.mages.at,S.mages.problem,S.mages.list=nil,nil,{}
    S.open();S.show("Chats","Find Portal");step(.3);check("an empty page says what to do",visible("Click Find mages")~=nil and visible("Nobody picked")~=nil)
    if SHOT then
        drawPage(SHOT("portals-empty"))
        for i=1,14 do who.results[i]=mage("Mage Number"..i,i<4 and 60 or 62-i) end;click("Find mages");fire("WHO_LIST_UPDATE");step(.3)
        for _,f in ipairs(frames) do if f.mage and f.mage.name=="Mage Number2" and f:IsVisible() then f.script.OnClick(f);break end end;step(.2)
        click("Ask for an invite");deliver();fire("CHAT_MSG_WHISPER","sure! inv incoming, tips welcome","Mage Number2-TestRealm");step(.3)
        fire("CHAT_MSG_WHISPER","hi, is your axe still up?","Buyer-TestRealm");click("Port to IF");step(3)
        S.portal.asking=nil;drawPage(SHOT("portals"));S.setLook("theme","parchment");step(.2);drawPage(SHOT("portals-parchment"));S.setLook("theme","ledger");step(.2)
        step(10);click("No")
    end
    UnitFactionGroup=faction;who.results={};S.portal={city=1}
    S.db.external[S.me],S.db.chats[S.me]=externals,threads;S.show("Chats","Chats");step(.2);click("Settings");step(.2)
end
-- Phone alerts. The Windows service reads what is saved here, see tests/alerts.py.
do
    click("Beta")
    local at={};for _,f in ipairs(frames) do if f.alertKey then at[f.alertKey]=f end end
    local a=S.db.alerts
    fire("PLAYER_LOGOUT")
    do -- The steps to set it up, one at a time.
        -- Without the reply alert in front of it.
        local chats=S.allChats;S.allChats=function() return {} end;S.refresh();step(.2)
        check("the guide starts with the app",visible("search for ntfy")~=nil and visible("Back")==nil)
        for i,line in ipairs({"tap the + button","develop.battle.net in a browser","Open the auction house in game once","Your PC has to be on"}) do
            check("step "..i+1,click("Next: ") and visible(line)~=nil)
            if SHOT then drawPage(SHOT("guide-"..i+1)) end
        end
        check("the last one ends it",visible("Next: ")==nil and click("Back") and visible("Open the auction house in game once")~=nil)
        check("any step can be picked",click("1. Phone app") and visible("search for ntfy")~=nil)
        S.allChats=chats;S.refresh();step(.2)
    end
    check("alerts are off by default",visible("Off.")~=nil and not a.on and a.topic==nil and a.list==nil)
    local function tick(k,v) at[k].checked=v;at[k].script.OnClick(at[k]);step(.2) end
    local function enter(k,str) at[k].focus=true;at[k]:SetText(str);at[k].script.OnTextChanged(at[k],true);at[k].script.OnEnterPressed(at[k]);step(.2) end
    tick("on",true)
    check("turning them on makes a channel",a.on==true and a.topic:match("^jenkins%-%w+$") and #a.topic==22 and at.topic:GetText()==a.topic,a.topic)
    check("and says what is missing",visible("Still missing: the client ID, the client secret.")~=nil)
    local topic=a.topic
    enter("topic","short");check("a channel anyone could guess is refused",a.topic==topic and visible("Not saved.")~=nil)
    at.topic.script.OnEscapePressed(at.topic);step(.2)
    click("New name");check("another channel",a.topic~=topic and #a.topic==22)
    enter("topic"," my-own_channel ");check("your own channel",a.topic=="my-own_channel",a.topic)
    enter("client","0123456789abcdef0123456789abcdef")
    enter("secret","not a secret!");check("a broken secret is refused",a.secret==nil)
    enter("secret","SecretSecretSecretSecretSecretWXYZ")
    check("the key is saved",a.client=="0123456789abcdef0123456789abcdef" and a.secret=="SecretSecretSecretSecretSecretWXYZ" and visible("Ready.")~=nil)
    check("and not shown",at.secret:GetText()=="Saved, ends in WXYZ" and visible("SecretSecret")==nil,at.secret:GetText())
    at.secret.script.OnEnterPressed(at.secret);step(.2);check("Enter without a change keeps it",a.secret=="SecretSecretSecretSecretSecretWXYZ")
    tick("open",true);check("also while WoW is open",a.open==true);tick("open",false)

    local mine,lots,sales,log,me=S.db.mine,S.db.lots,S.db.sales,S.db.log,S.me
    S.db.lots={[me]={{id=100,name="Libram of Focus",cost=1000000,qty=1,at=S.now()}}}
    S.db.sales,S.db.log={},{}
    S.db.mine={[me]={{id=100,name="Libram of Focus",price=2000000,qty=1,auction=3747655013,till=S.now()+600},
            {id=101,name="Swift Boots",price=10000,qty=1,till=S.now()+600},{id=101,name="Ended",price=1,qty=1,auction=7,till=S.now()-5}},
        other={{id=102,name="Quiet Axe",price=500,qty=20,auction=42,till=S.now()+900}}}
    fire("PLAYER_LOGOUT")
    table.sort(a.list)
    check("auctions of all characters are saved",#a.list==2 and S.me==me,#a.list)
    check("with their profit",a.list[1]==("3747655013|%d|1|2000000|900000|Libram of Focus"):format(S.now()+600),a.list[1])
    check("or without it",a.list[2]==("42|%d|20|10000||Quiet Axe"):format(S.now()+900),a.list[2])
    tick("on",false);fire("PLAYER_LOGOUT");check("turned off, no auctions are saved",a.list==nil and a.on==false)
    S.db.mine,S.db.lots,S.db.sales,S.db.log=mine,lots,sales,log
    for k in pairs(a) do a[k]=nil end
    step(.2);click("Settings")
end
-- Window size
do
    click("Appearance")
    local win,plus,minus,default,box -- the last ones are for the size, after those for the opacity
    for _,f in ipairs(frames) do
        if f.kind=="Button" and f:IsVisible() then
            if f.text=="+" then plus=f elseif f.text=="-" then minus=f elseif f.text=="Default" then default=f end
        elseif f.kind=="EditBox" and f:IsVisible() and f.text=="100%" then box=f end
    end
    win=plus.parent.parent.parent.parent
    local function press(b) b.script.OnClick(b);step(.2) end
    local function enter(str) box.focus=true;box:SetText(str);box.script.OnTextChanged(box,true) end
    local function spot() return (win:GetLeft()+676)*win:GetScale(),(win:GetTop()-S.ui.TOP-448)*win:GetScale() end
    local place=win.point
    UIParent.w,UIParent.h=1920,1080
    local x,y=spot()
    press(plus);check("size up",S.set.scale==105 and win:GetScale()==1.05 and box.text=="105%",box.text)
    press(plus);press(minus);press(minus);press(minus);check("size down",S.set.scale==95 and win:GetScale()==.95,S.set.scale)
    local x2,y2=spot();check("size buttons stay under the cursor",math.abs(x-x2)<.01 and math.abs(y-y2)<.01,x2..","..y2)
    enter("123 %");box:ClearFocus();step(.2);check("typed size",S.set.scale==123 and box.text=="123%",box.text)
    press(plus);check("step from an odd size",S.set.scale==125,S.set.scale)
    enter("80");press(minus);check("typed size counts before a step",S.set.scale==75,S.set.scale)
    enter("abc");box:ClearFocus();step(.2);check("bad size goes back",S.set.scale==75 and box.text=="75%",box.text)
    enter("1");box:ClearFocus();step(.2);press(minus);check("smallest size",S.set.scale==50,S.set.scale)
    enter("999");box:ClearFocus();step(.2);check("largest size fits the screen",S.set.scale==175 and win.h*win:GetScale()<=1080 and win.w*win:GetScale()<=1920,S.set.scale)
    press(plus);check("no larger than fits",S.set.scale==175,S.set.scale)
    UIParent.w,UIParent.h=1000,700;S.refresh();step(.2)
    check("smaller screen shrinks the window, not the setting",win:GetScale()==1.04 and S.set.scale==175,win:GetScale())
    press(default);check("default size",S.set.scale==100 and win:GetScale()==1 and box.text=="100%",box.text)
    win.point=place
end
S.nextMarket();step(.2);check("market switch saved",S.market=="us-2-111" and S.db.market[S.me]=="us-2-111")

-- Hover graph ---------------------------------------------------------------------------
-- The bars of units sold on screen, and how many of them are see-through.
local function bars()
    local n,faint,c=0,0,S.theme.sale
    for _,f in ipairs(frames) do
        if f.kind=="Texture" and f.w==2 and f.fill and f.parent.w==532 and not f.round and f.fill[1]==c[1] and f.fill[2]==c[2] and f:IsVisible() then
            n=n+1
            if f.fill[4]<1 then faint=faint+1 end
        end
    end
    return n,faint
end
do
    S.nextMarket();S.nextMarket();step(.2);click("Deals")
    local a,s=S.series(100)
    check("graph has 168 hours",a and a[24]==nil and a[25]==1000000 and a[168]==1000000 and a[65]==1100000 and s[100]==nil and s[101]==0 and s[121]==3)
    check("graph finds the whole id",S.series(1001)==nil or S.series(1001)[1]==5)
    check("no graph for an unknown item",S.series(1)==nil and S.series(10)==nil)
    local row
    for _,f in ipairs(frames) do if f.entry and f.entry.id==100 and f:IsVisible() and f.script.OnEnter then row=f;break end end
    row.script.OnEnter(row);step(.2)
    check("row hover shows the graph",visible("Est. sold per hour")~=nil and visible("12 sold in 7 days, last at 110g")~=nil)
    check("the graph tells the profit at both prices",visible("Profit at ask |cff74d08c+4g 50s|r   at offer |cff74d08c+19g 50s")~=nil)
    -- 3 units for 300g, 5 for 600g, 2 for 220g, 2 for 240g. Only the last 48 hours count: 1060g over 9.
    check("sale average of 48 hours",visible("Avg sale (48h)")~=nil and visible("117g 77s")~=nil)
    local graph=visible("Est. sold per hour").parent.parent
    local function said(what) for _,f in ipairs(frames) do if f.parent==graph and f:IsVisible() and f.text==what then return f end end end
    check("graph axis has round prices",said("90g") and said("100g") and said("110g") and said("120g") and visible("max 28")~=nil and visible("max 5")~=nil)
    check("the price is compared with its week",visible("7% below")~=nil)
    check("the graph says how old its price is",visible("Lowest ask, "..math.floor(S.snapshotAge()/3600).."h ago")~=nil)
    check("graph has the original size",graph.w==532 and graph.h==344)
    local lines=0;for _,f in ipairs(frames) do if f.kind=="Line" and f.parent==graph and f:IsVisible() then lines=lines+1 end end
    -- Asks: four flat pieces, three steps and one single hour. Listings: two flat pieces and a peak.
    check("unknown hours leave gaps",lines==8+4,lines)
    local dots=0;for _,f in ipairs(frames) do if f.parent==graph and f.round and f:IsVisible() then dots=dots+1 end end
    check("a dot for each hour with sales, and the ringed newest price",dots==4+2,dots)
    if DUMP_GRAPH then drawPage(DUMP_GRAPH) end
    if SHOT then S.keepChart=SHOT("graph");drawPage(S.keepChart) end
    row.script.OnLeave(row)
    -- Market page
    do
        local d=S.data[S.market]
        local h1,h2=d.stamp-13*3600,d.stamp-2*3600
        check("no item page yet",S.itemPage(100)==nil)
        row.script.OnEnter(row.action);check("Market button shows the graph too",graph:IsVisible());row.script.OnLeave(row.action)
        local before=S.offer
        local function open() row.action.script.OnClick(row.action);step(.2) end
        open()
        check("Market opens the page",visible("Market snapshot")~=nil and S.offer==before)
        check("hourly averages without an item page",visible("Hourly averages")~=nil and visible("not downloaded yet")~=nil and visible("4 rows  /  Page 1 of 1")~=nil)
        click("Listings");check("two asks without an item page",visible("Top asks only")~=nil and visible("2 rows")~=nil and visible("110g")~=nil)
        click("Close");check("page closes",visible("Market snapshot")==nil)
        local list,trades={},{}
        local sold_
        for i=1,17 do list[#list+1]=(1000000+i*10000)..","..i end
        trades={h2..",1230000,1",h2..",1170000,2",h1..",1200000,2",(d.stamp-8*86400)..",990000,1"}
        d.book="\n1100|"..d.stamp.."|0|5,5|\n100|"..d.stamp.."|3|"..table.concat(list,",").."|"..table.concat(trades,",").."\n101|"..d.stamp.."|0||\n"
        local asks,sales,averaged,page=S.marketRows(100)
        check("listings with a running total",#asks==17 and asks[17][2]==17 and asks[17][3]==153 and page.more==3,#asks)
        check("sales of the last week, newest first",#sales==3 and not averaged and sales[1][1]=="123g" and sales[3][1]=="120g",#sales)
        asks,sales,averaged,page=S.marketRows(101)
        check("empty item page falls back",#asks==2 and asks[1][2]=="--" and #sales==0 and page==nil,#asks)
        open()
        check("sales shown first",visible("Estimated sales")~=nil and visible("123g")~=nil and visible("Hover over the sales bars")~=nil)
        if DUMP_MARKET then drawPage(DUMP_MARKET) end
        if SHOT then drawPage(SHOT(sold_ and "market-listings" or "market"));sold_=true end
        local bars={}
        for _,f in ipairs(frames) do if f.hour and f:IsVisible() then bars[#bars+1]=f end end
        check("every sales bar can be hovered",#bars==4,#bars)
        GameTooltip.lines={};bars[#bars].script.OnEnter(bars[#bars])
        check("bar explains the hour",table.concat(GameTooltip.lines,"\n"):find("Estimated sold: 2 units.*Lowest ask")~=nil,table.concat(GameTooltip.lines," / "))
        bars[#bars].script.OnLeave(bars[#bars])
        click("Listings");check("first page of listings",visible("17 rows  /  Page 1 of 2")~=nil and visible("101g")~=nil and visible("3 higher prices")~=nil)
        if DUMP_MARKET then drawPage(DUMP_MARKET) end
        if SHOT then drawPage(SHOT(sold_ and "market-listings" or "market"));sold_=true end
        click("Next");check("second page",visible("Page 2 of 2")~=nil and visible("117g")~=nil and visible("Next").enabled==false)
        click("Previous");check("back to the first",visible("Page 1 of 2")~=nil)
        click("Chats");click("Deals");
        click("Close");d.book=nil;GameTooltip:Show()
    end
    -- Beside the window, never over the row. Rects are x,y,w,h, with y from the bottom.
    do
        local win=S.window
        local keepW,keepH=UIParent.w,UIParent.h
        local function hover(part,screen,window,line)
            UIParent.w,UIParent.h=screen[1],screen[2]
            win.rect,row.rect,part.rect=window,line,part==row and line or {line[1]+4,line[2]+3,16,16}
            part.script.OnEnter(part);step(.2)
            local p,k=graph.point,graph:GetScale()
            local x,y,w,h=p[4]*k,p[5]*k,graph.w*k,graph.h*k
            check("row graph on screen",graph:IsVisible() and x>=7.99 and x+w<=screen[1]-7.99 and y>=7.99 and y+h<=screen[2]-7.99,x..","..y)
            check("row graph clear of the row",x+w<=line[1] or x>=line[1]+line[3] or y>=line[2]+line[4] or y+h<=line[2],x..","..y)
            part.script.OnLeave(part);check("row graph hides",not graph:IsVisible())
            return x,y,w,h,k
        end
        local x,y,w,h,k=hover(row,{2133,1200},{586,300,960,600},{598,700,900,21})
        check("graph left of the window",x+w==570 and y+h==900 and k==1,x..","..y..","..k)
        x,y,w,h,k=hover(row,{1484,834},{484,117,960,600},{496,500,900,21})
        check("graph shrinks to fit on the left",math.abs(x+w-468)<.01 and k<1 and k>.5,x..","..k)
        x=hover(row,{1920,1080},{0,240,960,600},{12,700,900,21});check("graph right of a window at the left edge",x==976,x)
        for _,line in ipairs({{178,560,900,21},{178,180,900,21}}) do
            for _,part in ipairs({row,row.check,row.action}) do
                x,y,w,h,k=hover(part,{1484,834},{166,57,1152,720},line)
                check("no room beside the window: left edge, off the row",x==8 and k==1 and (line[2]>400 and y+h<line[2] or line[2]<400 and y>line[2]+21),x..","..y)
            end
        end
        win.rect,row.rect,row.check.rect,row.action.rect=nil,nil,nil,nil
        UIParent.w,UIParent.h=keepW,keepH;S.refresh();step(.2)
    end
    row.script.OnEnter(row)
    S.rebindChart(row,101,"Swift Boots");check("scrolling changes the graph",visible("7 days of sales are not downloaded yet")~=nil and visible("50g")~=nil)
    row.script.OnLeave(row);check("graph hides on leave",not graph:IsVisible())
    row.script.OnEnter(row);row.script.OnHide(row);check("graph hides with its row",not graph:IsVisible())
    S.set.hoverChart=false;row.script.OnEnter(row);check("graph can be turned off",not graph:IsVisible());S.set.hoverChart=true
    -- Resting on a row asks for the price now.
    do
        -- A lookup that is still on its way goes first, as its answer would be lost with the queue below.
        for _=1,40 do if not S.searching() then break end;step(.3);deliver() end
        local at,keep,lives,send,sent=S.atAH,books[100],S.live,C_AuctionHouse.SendSearchQuery,0
        C_AuctionHouse.SendSearchQuery=function(...) sent=sent+1;return send(...) end
        S.live={};S.rerank();books[100]={listing(1,100,950000,"Annie"),listing(2,100,970000,"Bob")};queue={}
        local function rest(s) for _=1,math.ceil(s/.3) do step(.1);deliver() end end
        S.atAH=false;row.script.OnEnter(row);rest(1);check("no price check away from the auction house",sent==0);row.script.OnLeave(row)
        S.atAH=true;row.script.OnEnter(row);step(.2);row.script.OnLeave(row);rest(1);check("passing over a row asks nothing",sent==0,sent)
        row.script.OnEnter(row);step(.5);check("resting on it checks the price",S.checking==100 and visible("Checking the live price...")~=nil)
        rest(1)
        check("the graph shows the live price",sent==1 and visible("lowest ask, just now")~=nil and said("95g")~=nil and S.live[100].second==970000,sent)
        check("so does its row",row.entry.id==100 and row.entry.ask==950000)
        if SHOT then S.keepChart=SHOT("graph-live");drawPage(S.keepChart) end
        rest(4);check("one check per hover",sent==1,sent)
        row.script.OnLeave(row);row.script.OnEnter(row);rest(1);check("a price of a moment ago is used again",sent==1,sent)
        row.script.OnLeave(row);step(12);books[100][1].buyoutAmount=940000
        row.script.OnEnter(row);rest(1);check("the next hover checks again",sent==2 and said("94g")~=nil,sent)
        row.script.OnLeave(row);step(12);books[100]={};row.script.OnEnter(row);rest(1.5)
        check("nothing found keeps the price",S.checking==nil and S.live[100].first==940000)
        row.script.OnLeave(row);step(12);browse.commodity=true;sent=0;row.script.OnEnter(row);rest(1);check("stackable items are not asked for",sent==0 and S.checking==nil);browse.commodity=nil
        row.script.OnLeave(row);S.atAH,books[100],S.live,C_AuctionHouse.SendSearchQuery=at,keep,lives,send;S.rerank();step(.3)
    end
    -- Item tooltips count only at the auction house.
    local tip=GameTooltip
    rawset(tip,"GetItem",function() return "x",itemLink(100) end);rawset(tip,"GetOwner",function() end)
    S.atAH=false;tip.script.OnTooltipSetItem(tip);check("no graph away from the auction house",not graph:IsVisible())
    S.atAH=true
    for _,r in ipairs({{100,300,200,150},{780,300,200,150},{0,300,1000,150},{0,0,1000,700}}) do
        tip.rect=r;tip.script.OnTooltipSetItem(tip);step(.5)
        local p=graph.point
        check("tooltip graph on screen",graph:IsVisible() and p[4]>=0 and (p[4]+graph.w)*graph:GetScale()<=1000 and p[5]>=0 and (p[5]+graph.h)*graph:GetScale()<=700,p[4]..","..p[5])
        if r[3]==200 then check("graph beside the tooltip",p[4]*graph:GetScale()>=r[1]+r[3] or (p[4]+graph.w)*graph:GetScale()<=r[1],p[4]) end
    end
    for _,size in ipairs({60,104}) do
        S.set.scale=size
        for _,r in ipairs({{100,300,200,150},{780,300,200,150},{0,300,1000,150}}) do
            tip.rect=r;tip.script.OnTooltipSetItem(tip);step(.5)
            local p,k=graph.point,graph:GetScale()
            local x,y,w,h=p[4]*k,p[5]*k,graph.w*k,graph.h*k
            check("sized graph on screen",k<=size/100 and x>=0 and x+w<=1000.01 and y>=0 and y+h<=700.01,x..","..y)
            if r[3]==200 then check("sized graph beside the tooltip",x>=r[1]+r[3] or x+w<=r[1],x) end
        end
    end
    S.set.scale=100;S.refresh();step(.2)
    do -- The auction house builds its tooltip anew all the time. The graph must not notice.
        tip.rect={100,300,200,150};step(.5)
        local still,moves,hides,draws=graph.point,0,0,0
        local hide,setPoint=rawget(graph,"Hide"),rawget(graph,"SetPoint")
        rawset(graph,"Hide",function(s) hides=hides+1;s.shown=false end)
        rawset(graph,"SetPoint",function(s,...) moves=moves+1;s.point={...} end)
        for i=1,40 do
            -- Cleared, hidden, without a place for one refresh or several, or with only half its lines.
            tip.script.OnTooltipCleared(tip);tip.script.OnHide(tip)
            tip.rect=i%5==0 and {100,400,120,50} or i%3==0 and {} or i%7<2 and {} or {100,300,200,150}
            tip.script.OnTooltipSetItem(tip);step(.1)
            if not graph:IsVisible() or (graph.alpha or 1)<1 then draws=draws+1 end
        end
        check("the graph does not flicker",moves==0 and hides==0 and draws==0 and graph.point==still,moves.." moves, "..hides.." hides, "..draws.." unseen")
        tip.rect={};for _=1,20 do tip.script.OnTooltipSetItem(tip);step(.1) end
        check("also when the tooltip has no place for long",moves==0 and graph:IsVisible(),moves)
        tip.rect={500,300,200,150};step(.5);check("it still follows a tooltip that moves, in one go",moves==1,moves)
        -- Another item, whose tooltip has no place yet.
        rawset(tip,"GetItem",function() return "x",itemLink(101) end);tip.rect={};tip.script.OnTooltipCleared(tip);tip.script.OnTooltipSetItem(tip);step(.1)
        check("the next item shows where the last one was",graph:IsVisible() and moves==1 and visible("50g")~=nil,moves)
        tip.rect={100,300,200,150};step(.1);check("then beside its own tooltip",moves==2,moves)
        rawset(graph,"Hide",hide);rawset(graph,"SetPoint",setPoint)
        tip.script.OnHide(tip);step(.3);check("it leaves with the tooltip",not graph:IsVisible())
        -- The first one waits for the tooltip, and goes beside the cursor only if that takes too long.
        tip.rect={};tip.script.OnTooltipSetItem(tip);step(.1);check("unseen without a place",(graph.alpha or 1)==0)
        tip.rect={100,300,200,150};step(.1);check("seen once it has one",(graph.alpha or 1)==1 and graph.point[4]*graph:GetScale()>=300,graph.point[4])
        S.hideChart();tip.rect={};tip.script.OnTooltipSetItem(tip);step(.6);check("beside the cursor when it never gets one",graph:IsVisible() and (graph.alpha or 1)==1);S.hideChart()
        rawset(tip,"GetItem",function() return "x",itemLink(100) end);tip.rect={100,300,200,150};tip.script.OnTooltipSetItem(tip);step(.2)
    end
    tip.script.OnTooltipCleared(tip);step(.3);check("graph hides with the tooltip",not graph:IsVisible())
    rawset(tip,"GetItem",function() return "x","|Hitem:555|h" end);tip.script.OnTooltipSetItem(tip);check("no empty graph on tooltips",not graph:IsVisible())
    S.atAH=false
    local d=S.data[S.market];local keep=d.chart;d.chart=nil;S.series(1)
    row.script.OnEnter(row);check("missing history explained",visible("No price history for this item yet")~=nil);row.script.OnLeave(row);d.chart=keep;S.series(1)
    click("Settings");click("General");check("graph setting",visible("Show the 7 day graph")~=nil)
    S.nextMarket();step(.2)
end

-- Seller names that arrive late, and sorting -----------------------------------------
S.nextMarket();S.nextMarket();step(.2);check("back on the first market",S.market=="us-2-110",S.market)
fire("AUCTION_HOUSE_SHOW");step(.3);click("Deals")
browse.results={{itemKey={itemID=100,itemLevel=0,itemSuffix=0}}}
local function find() S.findSellers(S.items[100],850000);step(.2);deliver();deliver() end
local searches,realSearch=0,C_AuctionHouse.SendSearchQuery
local allAsked=S.db.asked;S.db.asked,S.db.met={},{} -- no looks for new sellers between these
C_AuctionHouse.SendSearchQuery=function(...) searches=searches+1;return realSearch(...) end
books[100]={listing(1,100,1000000,""),listing(2,100,1100000,"Early")};find()
check("blank name is not final",S.offer.busy==true)
books[100][1]=listing(1,100,1000000,"Late");fire("ITEM_SEARCH_RESULTS_UPDATED",{itemID=100,itemLevel=0,itemSuffix=0});step(.2)
check("late name by event",S.offer.found and #S.offer.rows==2 and S.offer.rows[1].seller=="Late" and S.offer.hidden==0,S.offer.status)
books[100]={listing(1,100,1000000,nil)};find();books[100][1]=listing(1,100,1000000,"Quiet");step(1)
check("late name without an event",S.offer.found and S.offer.rows[1].seller=="Quiet")
books[100]={listing(1,100,1000000,nil)};searches=0;find();step(3);books[100][1]=listing(1,100,1000000,"Second");deliver();step(.2)
check("asks a second time",searches==2 and S.offer.found and S.offer.rows[1].seller=="Second",searches)
books[100]={listing(1,100,1000000,nil)};searches=0;find();for _=1,40 do step(.2);deliver() end
check("gives up on a name that never comes",searches==2 and S.offer.found and S.offer.hidden==1 and visible("Click the item to try again")~=nil,S.offer.status)
local locked={};issecretvalue=function(v) return v==locked end
books[100]={listing(1,100,1000000,nil)};books[100][1].owners=locked;find();step(.2)
check("protected name is reported at once",S.offer.found and visible("does not let addons read")~=nil,S.offer.status)
issecretvalue=nil
do -- New sellers since the last whispers, and the checkbox for every seller.
    local chats,contacts,flips,most,n=S.db.chats[S.me],S.db.contacts,S.db.flippers,S.set.maxSellers,#chat
    S.db.chats[S.me],S.db.contacts,S.db.flippers={},{},{[S.playerKey("Flip")]="Flip"}
    local function run(k) for _=1,k do step(.2);deliver() end end
    local function row() for _,f in ipairs(frames) do if f.entry and f.alert and f.entry.id==100 and f:IsVisible() then return f end end end
    local function mark() return row().alert:IsShown() end
    local function names_() local l={};for _,x in ipairs(S.newSellers(100) or {}) do l[#l+1]=x.seller end;return table.concat(l,",") end
    local function at(...) local l={listing(90,100,1300000,"Me",true)};for i,x in ipairs({...}) do l[#l+1]=listing(i,100,x[2],x[1]) end;books[100]=l end
    local function whisper() S.db.contacts={};find();run(40);S.setOffer(700000);S.whisperAll();run(60) end
    local bob,ann,carl,dora={"Bob",1000000},{"Annie",1100000},{"Carl",900000},{"Dora",1200000}
    local starred=S.db.favorites;S.db.favorites={};for id=100,102 do S.toggleFavorite(S.items[id]) end -- they stay in the list at any price
    S.offer=nil;S.show("Deals","Favorites");step(.2);at(bob,ann,{"Flip",950000});find();run(3);S.setOffer(700000);step(.2)
    local every
    for _,f in ipairs(frames) do if f.kind=="CheckButton" and f:IsVisible() and f.script.OnEnter and not f.parent.entry then
        GameTooltip.lines={};f.script.OnEnter(f);if (GameTooltip.lines[1] or ""):find("^Every seller with a checkbox") then every=f end
    end end
    GameTooltip:Hide()
    check("a checkbox for every seller",every~=nil and every.checked and S.offer.count==2)
    every.script.OnClick(every);step(.2);check("it unchecks them all",S.offer.count==0 and not every.checked and visible("Skipped by you")~=nil)
    every.script.OnClick(every);step(.2);check("and checks them all",S.offer.count==2 and every.checked)
    S.toggleSeller(S.offer.rows[1]);step(.2);check("one skipped empties it",S.offer.count==1 and not every.checked);S.toggleSellers(true)
    S.set.maxSellers=1;S.recheckSellers();step(.2);check("the limit per item does not",S.offer.count==1 and every.checked);S.set.maxSellers=most;S.recheckSellers()
    step(301);run(10);check("no mark before the first whisper",S.newSellers(100)==nil and not mark() and next(S.db.met["us-2-110"] or {})==nil)
    S.whisperAll();run(60);check("those whispered are known",#chat==n+2 and not mark() and S.db.met["us-2-110"][100].known[S.playerKey("Flip")],#chat-n)
    at(bob,ann,carl,{"Flip",950000},{"Flop",100});S.db.flippers[S.playerKey("Flop")]="Flop"
    step(100);check("not looked at all the time",not mark());S.window:Hide();step(300);run(5);check("nor while the window is closed",S.newSellers(100)==nil);S.window:Show()
    step(2.2);run(10);check("someone new gets a mark",names_()=="Carl" and mark(),names_())
    GameTooltip.lines={};row().alert.script.OnEnter(row().alert)
    check("it tells who",GameTooltip.text=="1 new seller" and GameTooltip.lines[1]:find("^Not there when you last whispered its sellers, %d+m ago:$")~=nil and GameTooltip.lines[2]=="Carl asks 90g",GameTooltip.text);GameTooltip:Hide()
    S.db.contacts[S.playerKey("Carl")]=S.now();S.refresh();step(.2);check("not while they cannot be whispered",not mark());S.db.contacts={};S.refresh();step(.2)
    row().alert.script.OnClick(row().alert,"LeftButton");run(6);check("a click opens the sellers",S.offer.found and mark() and visible("No, new seller")~=nil)
    check("with only the new ones checked, at the top",S.offer.count==1 and S.offer.rows[1].seller=="Carl" and S.offer.rows[1].pick and S.offer.rows[2].off and S.offer.rows[3].off and visible("Whisper all (1)")~=nil,S.offer.count)
    if SHOT then drawPage(SHOT("new-seller")) end
    local key;for _,f in ipairs(frames) do if f.label and f.label.text=="New Listings" and f:IsVisible() then key=f end end
    key.script.OnEnter(key);check("the title explains it",GameTooltip.text=="New Listings");GameTooltip:Hide()
    key.script.OnClick(key);step(.2);check("sorting puts them first",(function() local first;for _,f in ipairs(frames) do if f.alert and f.entry and f:IsVisible() then first=first or f.entry.id end end;return first==100 end)());key.script.OnClick(key);key.script.OnClick(key);step(.2)
    at(bob,ann);S.findSellers(S.items[100],700000,nil,true);run(4);check("gone in the meantime",S.offer.count==0 and S.offer.status:find("^The new listings are gone")~=nil and not mark(),S.offer.status)
    at(ann,carl,dora);S.findSellers(S.items[100],700000,nil,true);run(4);check("several are all checked",S.offer.count==2 and S.offer.rows[1].seller=="Carl" and S.offer.rows[2].seller=="Dora")
    -- Several new ones, stopped before their turn.
    at(bob,ann,carl,dora);S.db.contacts={};find();run(3);check("two are new",names_()=="Carl,Dora",names_())
    S.setOffer(700000);S.whisperAll();run(3);S.stopSending();check("whoever was not reached stays new",names_()=="Dora",names_())
    whisper();check("whispering them ends it",S.newSellers(100)==nil and not mark(),names_())
    at(bob,ann,{"Eve",1250000});find();run(3);check("a right click clears it",mark());row().alert.script.OnClick(row().alert,"RightButton");step(.2);check("for good",not mark());find();run(3);check("also after another look",not mark())
    at(bob,{"Finn",1260000});find();run(3);local was=mark();at(bob);find();run(3);check("it ends with the listing",was and not mark())
    -- A name that WoW did not show back then is not new.
    at(bob,{nil,1270000});whisper();at(bob,{"Shy",1270000});find();run(3);check("a name that shows up later is not new",S.newSellers(100)==nil,names_())
    -- Right after a scan, and a scan does not wait for a look.
    at(bob,{"Gus",1280000});click("Scan");run(20);check("a scan looks for them too",S.scan==nil and names_()=="Gus",names_())
    step(301);check("a scan goes before a look",S.searching() and click("Scan") and S.scan~=nil and S.scan.busy==true);run(20)
    -- Each auction house has its own, and old whispers count as well.
    S.market="us-2-111";check("the other auction house is apart",S.newSellers(100)==nil);S.market="us-2-110"
    S.db.met={};at(bob,ann,{"Hal",1290000});find();run(3);check("earlier whispers make those there known",S.db.met["us-2-110"][100]~=nil and not mark())
    at(bob,ann,{"Hal",1290000},{"Ivy",1295000});find();run(3);check("and later ones new",names_()=="Ivy",names_())
    do -- Auto scan: every favorite, every 30 seconds, while Favorites is open.
        local keep,real,sent,starts={books[101],books[102]},C_AuctionHouse.SendSearchQuery,{},{}
        C_AuctionHouse.SendSearchQuery=function(k) sent[#sent+1]=k.itemID;if k.itemID==100 then starts[#starts+1]=clock end;return real(k) end
        local function box() for _,f in ipairs(frames) do if f.kind=="CheckButton" and f.label and f.label.text=="Auto scan" then return f end end end
        local function mark_(id) for _,f in ipairs(frames) do if f.entry and f.alert and f.entry.id==id and f:IsVisible() then return f.alert:IsShown(),f.alert end end end
        local mixed=S.db.variants;S.db.variants={}
        S.db.met,S.db.asked,S.offer,S.scanNote={},{},nil,nil;at(bob,ann);books[101]={listing(50,101,500000,"Uma")};books[102]={listing(51,102,900000,"Vic")};S.refresh();step(.2)
        check("no columns for resale and ROI",visible("Resells for")==nil and visible("ROI")==nil)
        check("off at first, and only in Favorites",box():IsVisible() and not box().checked);S.setDealsView("Deals");S.refresh();step(.2);check("not in Deals",not box():IsVisible() and not box().label:IsVisible());S.setDealsView("Favorites")
        run(5);check("nothing is looked up while it is off",#sent==0)
        -- What one search tells about many items: how many are listed, and the lowest price.
        local ask,asks,blind=C_AuctionHouse.SearchForItemKeys,0,false
        C_AuctionHouse.SearchForItemKeys=function(keys)
            asks=asks+1
            queue[#queue+1]=function()
                local rows={}
                for _,k in ipairs(keys) do
                    local b=k.itemLevel==0 and books[k.itemID]
                    if b and b[1] then
                        local low=math.huge;for _,l in ipairs(b) do low=math.min(low,l.buyoutAmount) end
                        rows[#rows+1]={itemKey=k,minPrice=low,totalQuantity=not blind and #b or nil}
                    end
                end
                local old=browse.results;browse.results=rows;fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED");browse.results=old
            end
        end
        local function bulk() sent,asks={},0;S.auto.due=0;step(.5);deliver() end
        local function round() bulk();run(12);return table.concat(sent,",") end
        local function m(id) return S.db.met["us-2-110"][id] end
        box().checked=true;box().script.OnClick(box());step(.5);check("it starts at once",S.set.autoScan and S.auto.on and visible("Scanning...")~=nil and asks==1)
        deliver();check("one search covers every favorite",visible("Checked at ")~=nil and S.auto.total==3 and S.auto.took<1 and m(100).n==3 and m(101).n==1 and #sent<=1,S.auto.took)
        if SHOT then drawPage(SHOT("auto-scan")) end
        GameTooltip.lines={};box().script.OnEnter(box());check("its tooltip tells how long",table.concat(GameTooltip.lines,"\n"):find("covered 3 favorites in 0%.%d seconds%. Sellers of %d still to read")~=nil,table.concat(GameTooltip.lines,"/"));GameTooltip:Hide();GameTooltip.lines={}
        run(12);check("the sellers are read in between",#sent==3 and not m(101).unread and m(101).known[S.playerKey("Uma")]==true,#sent);check("its first look marks nobody",not mark_(100) and not mark_(101) and m(101).watch==true)
        check("nothing changed, so one search is all",round()=="" and asks==1,table.concat(sent,","))
        books[101]={listing(50,101,500000,"Uma"),listing(52,101,480000,"Wes")}
        bulk();local early,b=mark_(101);GameTooltip.lines={};b.script.OnEnter(b)
        check("more listed gives the mark at once",early and S.newSellers(101)==nil and GameTooltip.text=="1 more listed than before",GameTooltip.text);run(12)
        check("only the changed item is read",table.concat(sent,",")=="101",table.concat(sent,","));round();check("and its price counts",S.live[101].first==480000)
        local on;on,b=mark_(101);check("a new seller without a whisper",on and S.moreListed(101)==nil and not mark_(100) and not mark_(102))
        GameTooltip.lines={};b.script.OnEnter(b);check("it tells since when",GameTooltip.lines[1]:find("^Not there when Auto scan first saw this item, ")~=nil and GameTooltip.lines[2]=="Wes asks 48g",GameTooltip.lines[1]);GameTooltip:Hide();GameTooltip.lines={}
        do -- At the top, however the list is sorted.
            local function order() local l={};for _,f in ipairs(frames) do if f.entry and f.alert and f:IsVisible() then l[#l+1]=f.entry.id end end;return table.concat(l,",") end
            local function title(str) for _,f in ipairs(frames) do if f.label and f.label.text==str and f:IsVisible() then f.script.OnClick(f) end end;step(.2) end
            local usual=order();title("Lowest ask");local high=order();title("Lowest ask");local low=order();title("Lowest ask")
            check("new listings come first in any order",usual:find("^101,")~=nil and high=="101,100,102" and low=="101,102,100" and order()==usual,usual.."/"..high.."/"..low)
            books[102]={listing(51,102,900000,"Vic"),listing(56,102,950000,"Vic")};S.auto.due=0;step(.5);deliver()
            check("not before it is known who it is",mark_(102) and order()==usual,order());books[102]={listing(51,102,900000,"Vic")};run(12);round()
        end
        books[102]={listing(51,102,900000,"Vic"),listing(56,102,950000,"Vic")};bulk();early=mark_(102);run(12);check("the mark goes when it is nobody new",early and not mark_(102))
        books[102]={listing(51,102,900000,"Vic")};check("one sold is no reason to look",round()=="" and m(102).n==1 and not mark_(102),table.concat(sent,","))
        -- Listed before anyone was read: newer auctions have higher numbers.
        S.db.met={};bulk();S.auto.queue={};books[102]={listing(51,102,900000,"Vic"),listing(70,102,990000,"Zoe"),listing(12,102,950000,"Old")};m(102).n=2;bulk();run(12)
        local l=S.newSellers(102);check("the newest auction is the new one",l and #l==1 and l[1].seller=="Zoe" and not m(102).bare,l and #l);S.clearNew(102)
        bulk();books[102][4]=listing(71,102,995000,"Ada");bulk();local was=mark_(102);S.clearNew(102);step(.2);check("a right click before it was read",was and not mark_(102));run(12);round();check("stays cleared",not mark_(102))
        books[102]={listing(51,102,900000,"Vic")};round()
        local times={};C_AuctionHouse.SearchForItemKeys=(function(f) return function(k) times[#times+1]=clock;return f(k) end end)(C_AuctionHouse.SearchForItemKeys)
        local most=0;S.auto.due=0;while #times<2 and most<300 do run(1);most=most+1 end;check("again after 15 seconds",times[2]-times[1]>=14.9 and times[2]-times[1]<16.5,times[2]-times[1]);run(12)
        -- One sold and one listed at the same time: the same number at the same price.
        books[102]={listing(53,102,900000,"Xan")};S.set.autoScan=false;step(61);run(10);S.set.autoScan=true
        round();check("two others are read each time",#sent==2,table.concat(sent,","));round();check("so a swap is found as well",mark_(102)==true,table.concat(sent,","))
        -- A name that WoW sends late.
        books[101][3]=listing(54,101,470000,"");round();local n=#(S.newSellers(101) or {});books[101][3]=listing(54,101,470000,"Yan");round();check("a late name is read next time",n==0 and #(S.newSellers(101) or {})==1,n)
        books[101][3]=listing(55,101,460000,"");for _=1,6 do round() end;check("but not forever",table.concat(sent,","):find("101")==nil and m(101).tries==4,m(101).tries)
        books[100]={};round();check("sold out",m(100).n==0 and #sent==0);at(bob,ann);check("and back",round():find("100")~=nil)
        -- Without a number only a lower price tells. Without an answer nothing changes.
        blind=true;round();books[102]={listing(53,102,900000,"Xan"),listing(57,102,880000,"Low")};round();check("without a count the price tells",table.concat(sent,","):find("102")~=nil and m(102).low==880000,table.concat(sent,","));blind=false;round()
        local works,last=C_AuctionHouse.SearchForItemKeys,S.auto.last;C_AuctionHouse.SearchForItemKeys=function() error("no") end;step(2);round();check("no answer, no change",#sent==0 and S.auto.last==last and S.auto.items==nil,#sent);C_AuctionHouse.SearchForItemKeys=works;round()
        -- A click goes first, and what it interrupted is done again.
        S.db.met={};bulk();step(.3);check("reading",#sent==1,#sent);local first=sent[1];find();run(20)
        check("a click interrupts it only for a moment",S.offer.found and S.auto.queue[1]==nil and not m(first).unread and not m(102).unread,first);S.offer=nil
        sent,asks={},0;S.auto.due=0;step(.3);find();run(20);check("also during the search",S.offer.found and S.auto.items==nil and asks>=2 and S.auto.last>last,asks);S.offer=nil
        -- After a reload it knows how many there were.
        S.auto={due=0};round();check("nothing is read again after a reload",#sent==0 or not table.concat(sent,","):find(",.*,"),table.concat(sent,","))
        local function bubble() for _,f in ipairs(frames) do if f.kind=="Button" and f.badge and f.badge.n and (f.text=="Favorites" or f.text=="Deals") and f:IsVisible() then return f.badge:IsShown() and f.badge.n.text or nil end end end
        for _,x in ipairs(S.favorites()) do S.clearNew(x.id) end;step(.2);check("no bubble without new sellers",bubble()==nil and S.newItems()==0,bubble())
        click("Chats");table.insert(books[102],listing(80,102,970000,"Kim"));m(101).unread=true;round()
        check("a bubble on the tab, also seen from another one",bubble()=="1" and S.newItems()==1 and S.newSellers(102)[1].seller=="Kim",bubble())
        check("there only changed items are read",table.concat(sent,",")=="102" and asks==1 and m(101).unread==true,table.concat(sent,","))
        if SHOT then drawPage(SHOT("bubble")) end
        click("Favorites");round();check("the rest follows on Favorites",not m(101).unread and bubble()=="1")
        table.insert(books[101],listing(81,101,990000,"Lea"));round();check("it counts items",bubble()=="2",bubble());S.clearNew(101);S.clearNew(102);step(.2);check("and goes away with the marks",bubble()==nil)
        S.show("Deals","Deals");step(.2);sent,asks={},0;step(40);check("all deals have no auto scan",asks==0 and not S.auto.on);S.window:Hide();S.show("Deals","Favorites");step(40);check("nor has a closed window",asks==0 and not S.auto.on,asks);S.window:Show()
        run(5);check("coming back starts it",asks==1,asks)
        -- An item that does not load does not hold up the others.
        local info=C_AuctionHouse.GetItemKeyInfo;C_AuctionHouse.GetItemKeyInfo=function(k) if k.itemID~=102 then return info(k) end end
        S.db.met={};round();check("an item that does not load does not stop it",not m(100).unread and not m(101).unread and m(102).unread==true);C_AuctionHouse.GetItemKeyInfo=info;round();check("it is read later",not m(102).unread)
        fire("AUCTION_HOUSE_CLOSED");step(.3);check("it waits for the auction house",visible("Waits for the auction house")~=nil);fire("AUCTION_HOUSE_SHOW");S.show("Deals","Favorites")
        C_AuctionHouse.SearchForItemKeys=ask
        S.set.autoScan=false;S.auto={due=0};run(10);C_AuctionHouse.SendSearchQuery=real;books[101],books[102]=keep[1],keep[2];S.db.variants=mixed
    end
    for i=#chat,n+1,-1 do chat[i]=nil end;GameTooltip.lines={}
    S.db.chats[S.me],S.db.contacts,S.db.flippers,S.db.asked,S.db.met,S.offer,S.scanNote=chats,contacts,flips,{},{},nil,nil;queue={};S.live={};S.db.favorites=starred;S.show("Deals","Deals");S.rerank();step(.2)
end
S.db.asked=allAsked

books[100]={listing(1,100,1000000,"Bob"),listing(2,100,1100000,"Annie"),listing(3,100,1200000,"Zed")};find()
S.db.contacts={};S.setOffer(850000);step(.2)
local function top(first,...) -- which of these labels is drawn highest
    local best,at
    for _,name in ipairs({first,...}) do
        for _,f in ipairs(frames) do
            if f.kind=="FontString" and f.parent.entry and f:IsVisible() and strip(f.text)==name then
                local y=f.parent.point[3]
                if not at or y>at then best,at=name,y end
            end
        end
    end
    return best
end
check("sellers start cheapest first",top("Bob","Annie","Zed")=="Bob")
click("Seller");check("sort by seller",top("Bob","Annie","Zed")=="Annie",top("Bob","Annie","Zed"))
click("Seller");check("reverse",top("Bob","Annie","Zed")=="Zed")
click("Seller");check("third click restores",top("Bob","Annie","Zed")=="Bob")
click("Asks");check("numbers start high",top("Bob","Annie","Zed")=="Zed")
check("whisper order unchanged",S.offer.rows[1].seller=="Bob")
click("Asks");click("Asks")
check("3D low shown",visible("98g")~=nil);check("7D low shown",visible("91g")~=nil);check("7D avg shown",visible("108g")~=nil)
check("old price files still load",S.items[101].low3==nil and S.items[101].hours==0)
local dealA,dealB="Libram of Focus","Swift Boots of the Bear"
S.watchCatalog[101]="armor/g--";S.set.gearGreen=true
S.db.variants={};S.set.minProfit=1;S.set.minROI=1;S.rerank();step(.2)
check("two deals to sort",#S.candidates()==2,#S.candidates())
click("Item");check("deals by name",top(dealA,dealB)==dealA);click("Item");check("deals by name reversed",top(dealA,dealB)==dealB)
click("Lowest ask");check("deals by ask",top(dealA,dealB)==dealA);click("Lowest ask");check("deals by ask reversed",top(dealA,dealB)==dealB)
click("7D low");check("known low first",top(dealA,dealB)==dealA);click("7D low");check("unknown stays last",top(dealA,dealB)==dealA)
click("7D low")
do
    local real=S.db.log[S.me]
    local function sold(id,name,qty,net,cost) return {kind="sold",id=id,name=name,qty=qty,net=net,cost=cost,cut=0,at=S.now(),bought=cost and S.now()} end
    S.db.log[S.me]={};S.historyChanged();step(.2)
    local realLots=S.db.lots[S.me];S.db.lots[S.me]={}
    S.show("History","History");step(.2)
    check("nothing sold yet is said",visible("Your best flips appear here once something sold.")~=nil and visible("The items that earn you the most appear here.")~=nil and visible("Sales appear when you open your mailbox or trade")~=nil and visible("No sales in this time")~=nil)
    if SHOT then drawPage(SHOT("history-empty")) end
    S.show("History","Ledger");step(.2);click("Sales")
    check("no sales yet",#S.history().items==0 and visible("No sales yet")~=nil and visible("Not in stock")==nil)
    S.db.log[S.me]={sold(100,names[100],1,900000,800000),sold(100,names[100],3,3000000,2300000),sold(nil,names[100],2,5000000),
        sold(101,names[101],1,100000,150000),{kind="expired",id=100,name=names[100],qty=1,loss=500,at=S.now()}}
    S.historyChanged();step(.2)
    local list=S.history().items
    check("own sales counted per copy, average only where the cost is known",#list==2 and list[1].id==100 and list[1].sold==6 and list[1].average==200000 and list[1].gain==800000 and list[1].cost==775000 and list[1].received==1483333,list[1].average)
    check("own sales shown in history",visible(S.ink("good","+20g"))~=nil and visible(S.ink("good","+80g"))~=nil and visible(S.ink("bad","-5g"))~=nil and visible("No sales yet")==nil)
    check("most profit first",top(dealA,dealB)==dealA);click("Profit each");check("best average first",top(dealA,dealB)==dealA);click("Profit each");check("worst average first",top(dealA,dealB)==dealB);click("Profit each")
    table.insert(S.db.log[S.me],1,sold(nil,"Something Else",1,5));S.db.log[S.me][5]=sold(nil,names[101],4,5)
    S.historyChanged();step(.2)
    list=S.history().items
    check("sales without a purchase have no average",#list==3 and list[2].name==names[101] and list[2].sold==4 and list[2].average==nil and list[2].gain==nil and list[3].name=="Something Else",#list)
    check("and still show the count",visible("Something Else")~=nil)
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    if SHOT then drawPage(SHOT("history-items")) end
    for _,f in ipairs(frames) do if f.kind=="Button" and f.text=="All" and f:IsVisible() then f.script.OnClick(f) end end;step(.2)
    check("the other tabs show single sales",visible("Not in stock")~=nil and visible("Received")~=nil and visible("Last sold")==nil)
    S.show("History","History");step(.2);local many=0;for _,f in ipairs(frames) do if f.kind=="FontString" and f:IsVisible() and strip(f.text)=="+80g" then many=many+1 end end;check("best item and top items agree",many==2,many)
    check("top items leave out losses and unknown costs",visible("6 sold")~=nil and visible("4 sold")==nil)
    S.db.log[S.me],S.db.lots[S.me]=real,realLots;S.historyChanged();click("Deals");step(.2)
    check("sales are not in deals",visible("Your sales")==nil)
    if DUMP_DEALS then drawPage(DUMP_DEALS) end
    if SHOT then local o=S.offer;S.offer=nil;S.refresh();step(.2);drawPage(SHOT("guide"));S.offer=o;S.refresh();step(.2)
        drawPage(SHOT("deals"));S.setLook("theme","midnight");step(.2);drawPage(SHOT("deals-midnight"));S.setLook("theme","parchment");step(.2);drawPage(SHOT("deals-parchment"));S.setLook("theme","ledger");step(.2) end
end
-- Search ------------------------------------------------------------------------
do
    local box=edits()[1]
    local function type_(str) box:SetText(str);box.script.OnTextChanged(box,true);step(.2) end
    local first,second=names[100],names[101]
    local function shown() local l=S.shownDeals();return #l,l[1] and l[1].id end
    check("search starts empty",box.text=="" and visible("Search items")~=nil and shown()==2)
    S.checked={};S.checkItem(101)
    type_(first:upper());local n,id=shown()
    check("search filters by name",n==1 and id==100 and visible("Search items")==nil and top(first,second)==first and visible("1 more checked outside this search")~=nil,n)
    local words={};for w in first:gmatch("%S+") do table.insert(words,1,w) end
    type_("  "..table.concat(words," ").." ");n,id=shown();check("words match in any order",n==1 and id==100,n)
    check("checked items stay checked while searching",#S.checkedItems()==1 and visible("Whisper checked items (1)")~=nil)
    S.checkAll(true);check("check all adds what was found",S.checked[100] and S.checked[101] and #S.checkedItems()==2)
    S.checkAll(false);check("uncheck all removes only that",not S.checked[100] and S.checked[101])
    if SHOT then drawPage(SHOT("search")) end
    type_("zzz");check("nothing found",shown()==0 and visible("No deal matches your search")~=nil and visible("Clear search")~=nil and visible("Scan").enabled==false)
    if SHOT then drawPage(SHOT("search-none")) end
    click("Clear search");box.script.OnTextChanged(box,false);step(.2);check("search cleared",box.text=="" and shown()==2 and visible("No deal matches")==nil)
    -- The same box searches favorites.
    S.toggleFavorite(S.items[100]);S.toggleFavorite(S.items[101]);type_(second);S.show("Deals","Favorites");step(.2)
    n,id=shown();check("search also covers favorites",n==1 and id==101 and box.text==second,n)
    type_("zzz");check("no favorite found",visible("No favorite matches your search")~=nil)
    box.script.OnEscapePressed(box);box.script.OnTextChanged(box,true);step(.2);check("escape clears the search",box.text=="" and shown()==2)
    S.toggleFavorite(S.items[100]);S.toggleFavorite(S.items[101]);S.show("Deals","Deals");S.checked={};S.refresh();step(.2)
end
-- Checked items in bulk -----------------------------------------------------------
do
    local realResults=C_AuctionHouse.GetBrowseResults
    C_AuctionHouse.GetBrowseResults=function()
        local id=browse.last==names[101] and 101 or 100
        return {{itemKey={itemID=id,itemLevel=0,itemSuffix=0}}}
    end
    local function run(n) for _=1,n or 150 do step(.2);deliver() end end
    local function boxes() -- the check-all box, then one per visible row
        local all,rows=nil,{}
        for _,f in ipairs(frames) do if f.kind=="CheckButton" and f:IsVisible() then if f.parent.entry then if f.parent.entry.item then rows[f.parent.entry.id]=f end else all=f end end end
        return all,rows
    end
    local function press(b) if b.enabled then b.checked=not b.checked;b.script.OnClick(b);step(.2) end end
    local function reset() S.db.contacts,S.db.variants,S.live,S.offer={},{},{},nil;S.rerank();step(.2) end
    local function to(name,from) local n=0;for i=from+1,#chat do if chat[i].to==name then n=n+1 end end return n end
    books[100]={listing(1,100,1000000,"Una"),listing(2,100,1100000,"Vic")}
    books[101]={listing(3,101,500000,"Una"),listing(4,101,600000,"Wes"),listing(5,101,600000,"Off")}
    offline.Off=true
    reset()
    local all,row=boxes()
    check("bulk needs a check",visible("Whisper checked items").enabled==false)
    press(row[100]);check("one item checked",S.checked[100] and not S.checked[101] and not all.checked and visible("Whisper checked items (1)")~=nil)
    check("checking does not open the item",S.offer==nil)
    press(all);check("check all",all.checked and row[100].checked and row[101].checked and visible("Whisper checked items (2)")~=nil)
    press(all);check("uncheck all",not all.checked and not row[100].checked and next(S.checked)==nil)
    press(all)
    local n=#chat
    click("Whisper checked items")
    check("bulk locks the list",S.bulk~=nil and not all.enabled and not row[100].enabled)
    S.findSellers(S.items[100],1);check("clicking a deal does not interrupt",S.offer==nil or S.offer.amount~=1)
    run()
    check("every seller of both items once",#chat==n+3 and to("Una",n)==1 and to("Vic",n)==1 and to("Wes",n)==1,#chat-n)
    local spaced=true;for i=n+2,#chat do if chat[i].at-chat[i-1].at<1.9 then spaced=false end end
    check("bulk is spaced out",spaced)
    check("done items are unchecked",not S.bulk and next(S.checked)==nil and row[100].enabled)
    check("bulk result shown",visible("Sent 4 offers for 2 items.")~=nil,S.bulkNote)
    -- Same sellers again: nothing to send.
    press(all);n=#chat;click("Whisper checked items");run()
    check("cooldown holds in bulk",to("Una",n)+to("Vic",n)+to("Wes",n)==0)
    -- An offline seller of two items is tried once per run.
    reset();books[100][2]=listing(2,100,1100000,"Off");press(all)
    local tries,realSend=0,C_ChatInfo.SendChatMessage
    C_ChatInfo.SendChatMessage=function(text,kind,x,who) if who=="Off" then tries=tries+1 end return realSend(text,kind,x,who) end
    click("Whisper checked items");run();C_ChatInfo.SendChatMessage=realSend
    check("offline seller tried once",tries==1,tries)
    offline.Off=nil
    -- Live prices: never above the shown offer, and bad deals are skipped.
    books[100]={listing(1,100,1050000,"Una"),listing(2,100,1100000,"Vic")};books[101]={listing(3,101,590000,"Wes"),listing(4,101,591000,"Yan")}
    reset();press(all)
    local shown={};for _,x in ipairs(S.candidates()) do shown[x.id]=x.offer end
    click("Whisper checked items");if SHOT then run(12);drawPage(SHOT("bulk")) end;run()
    check("never above the shown offer",S.thread("Una").offer<=shown[100] and S.thread("Wes").offer<=shown[101],S.thread("Una").offer)
    reset();S.checkItem(100);step(.2)
    books[100]={listing(1,100,3000000,"Una"),listing(2,100,3000000,"Vic")};n=#chat
    click("Whisper checked items");run()
    check("bad live price is skipped",#chat==n and visible("Skipped 1")~=nil and not S.checked[100],S.bulkNote)
    -- The open item keeps its typed price and skipped sellers.
    books[100]={listing(1,100,1000000,"Una"),listing(2,100,1100000,"Vic")}
    reset();S.findSellers(S.items[100],1);run(10);S.setOffer(700000);S.toggleSeller(S.offer.rows[1]);S.checkItem(100);step(.2);n=#chat
    click("Whisper checked items");run()
    check("typed price and skipped seller kept",#chat==n+1 and chat[#chat].to=="Vic" and S.thread("Vic").offer==700000,#chat-n)
    -- Stopping, a refused whisper and a closed auction house keep the rest checked.
    reset();press(all);n=#chat;click("Whisper checked items");for _=1,30 do if #chat==n then step(.2);deliver() end end
    click("Stop");run(40)
    check("stop ends the run",#chat==n+1 and not S.bulk and not S.sending and #S.checkedItems()==2,#chat-n)
    reset();n=#chat;C_ChatInfo.SendChatMessage=function() error("no") end
    click("Whisper checked items");run(40);C_ChatInfo.SendChatMessage=realSend
    check("refused whisper ends the run",not S.bulk and visible("WoW refused the whisper")~=nil and #S.checkedItems()==2,S.bulkNote)
    reset();click("Whisper checked items");fire("AUCTION_HOUSE_CLOSED");run(20)
    check("closing the auction house ends the run",not S.bulk and visible("The auction house closed.")~=nil and #S.checkedItems()==2,S.bulkNote)
    n=#chat;click("Whisper checked items");check("bulk needs the auction house",not S.bulk and #chat==n and visible("Open the auction house to find sellers")~=nil)
    fire("AUCTION_HOUSE_SHOW");click("Deals");step(.2)
    click("Whisper checked items");S.setMarket(S.market);run(10)
    check("changing market ends the run",not S.bulk and not S.sending and next(S.checked)==nil)
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    C_AuctionHouse.GetBrowseResults=realResults
end
-- BoE tiers and favorites --------------------------------------------------------
do
    local real,contacts=S.items,S.db.contacts
    local function gear(id,name,quality,ask,sold,resale)
        instant[id]={"INVTYPE_FEET",4,2}
        S.items[id]={id=id,name=name,quality=quality,ask=ask,listed=5,sold=sold,average=resale,typical=resale,days=0,hours=0}
    end
    S.items={};for id,x in pairs(real) do S.items[id]=x end
    gear(951,"Slow Blue Boots",3,1000000,0,2000000)
    gear(952,"Huge Epic Boots",4,900000000,5,1500000000)
    gear(953,"Losing Epic Boots",4,1000000,5,500000)
    gear(954,"Unsold Blue Boots",3,1000000,0,nil)
    gear(955,"Green Boots",2,1000000,0,2000000)
    gear(956,"Blue Boots of the Bear",3,1000000,5,2000000)
    S.items[957]={id=957,name="Blue Dust",quality=3,ask=1000000,listed=5,sold=0,days=0}
    instant[958]={"INVTYPE_FEET",4,2};S.watchCatalog[958]="armor/e--"
    S.items[958]={id=958,name="Item 958",quality=1,ask=1000000,listed=5,sold=0,days=0}
    S.setDealsView("Deals");S.offer,S.live,S.db.contacts=nil,{},{};S.rerank();click("Deals");S.show("Deals");step(.2)
    local function row(id) for _,c in ipairs(S.shownDeals()) do if c.id==id then return c end end end
    local function have(...) local want,n={...},0;for _,id in ipairs(want) do if row(id) then n=n+1 end end return n end
    check("tiers start off",S.set.boeMid==false and S.set.boeHigh==false and have(951,952,953,954,955,956,957,958)==0)
    local deals=#S.candidates()
    S.setKind("boeMid",true)
    check("mid tier shows every rare",have(951,954,956)==3 and have(952,953,955,957,958)==0)
    S.setKind("boeMid",false);S.setKind("boeHigh",true)
    check("high tier shows every epic, also one without a name",have(952,953,958)==3 and have(951,954,955,956,957)==0)
    S.setKind("boeMid",true);S.setKind("armor",false)
    check("both show all, whatever the types",have(951,952,953,954,956,958)==6 and have(955,957)==0);S.setKind("armor",true)
    check("they are counted apart from the deals",S.hiddenText():find("^"..deals.." deals? and 6 more BoE shown%.")~=nil,S.hiddenText())
    local list,late=S.candidates(),false
    for i,c in ipairs(list) do if c.why then late=true elseif late then check("deals come first",false,i) end end
    check("each says what is wrong",row(951).why=="Too few sales" and row(952).why=="Above your budget" and row(953).why=="Below your minimums" and row(954).why=="No recent sales" and row(956).why:find("suffixes")~=nil,row(952).why)
    check("a losing item shows the loss at the lowest offer",row(953).offer==600000 and row(953).profit==-125000,row(953).profit)
    check("no offer without a resale value",row(954).offer==nil and row(956).offer==nil and row(954).profit==nil)
    S.db.hidden[951]=S.now();S.rerank();check("hidden by hand stays hidden",have(951)==0);S.db.hidden={};S.rerank();step(.2)
    if SHOT then
        S.db.asked[100]=S.db.asked[100] or {}
        books[100]={}
        for i,x in ipairs({{"Anna Longname Seller"},{"Ben Deepsouth",3*3600,3480000},{"Cara Triel",26*3600,34825000,true},{"Dan Hornblack",9*3600,3480000,false,3480000}}) do
            books[100][i]=listing(500+i,100,1000000+i,x[1])
            if x[2] then S.db.asked[100][S.playerKey(x[1])]={at=S.now()-x[2],offer=x[3],offline=x[4] or nil,no=x[5]} end
        end
        local results=browse.results;browse.results={{itemKey={itemID=100,itemLevel=0,itemSuffix=0}}}
        S.findSellers(S.items[100],850000);for _=1,20 do step(.2);deliver() end;browse.results=results
        drawPage(SHOT("sellers"));S.offer,S.live=nil,{};S.rerank();step(.2)
    end
    -- The circle above the list tells what is in it.
    local function about(what)
        for _,f in ipairs(frames) do if f.kind=="FontString" and f.text=="?" and f:IsVisible() then
            GameTooltip:Clear();f.parent.script.OnEnter(f.parent)
            return table.concat(GameTooltip.lines,"/"):find(what,1,true)~=nil
        end end
    end
    -- Crafted gear is separate: known by its id, its catalog code or a recipe on the auction house.
    do
        local before=S.items
        S.items={};for id,x in pairs(before) do S.items[id]=x end
        gear(961,"Coded Blue Boots",3,1000000,9,2000000);S.watchCatalog[961]="armor/b-c"
        gear(252483,"Dawn Armor",4,1000000,9,2000000)
        gear(963,"Newly Made Boots",4,1000000,9,2000000);S.items[964]={id=964,name="Plans: Newly Made Boots",quality=3,ask=100,listed=1,sold=0,days=0}
        S.rerank()
        check("crafted gear stays out, also good deals",have(961,252483,963)==0 and have(951,952)==2 and S.evaluate(S.items[961])~=nil)
        for _,id in ipairs({961,252483,963}) do S.toggleFavorite(S.items[id]) end
        S.setDealsView("Favorites")
        local items,left=S.favoriteItems();check("also as favorites",#S.shownDeals()==0 and #items==0 and left==3,left)
        step(.2);check("the empty page says why",visible("Your favorites are all crafted gear")~=nil)
        S.checkAll(true);S.checked[961]=true;check("nor can they be whispered in bulk",#S.checkedItems()==0);S.checked={}
        S.setKind("craftMid",true);step(.2);check("mid tier brings back the rare one",have(961)==1 and #S.shownDeals()==1 and about("Hidden: 2 crafted."))
        S.setKind("craftHigh",true);check("high tier the epic ones",have(961,252483,963)==3 and not about("Hidden: "))
        S.setDealsView("Deals");S.setKind("boeMid",false);S.setKind("boeHigh",false)
        check("they work without the other tiers",have(961,252483,963)==3 and have(951,952,953)==0)
        S.setKind("craftMid",false);check("and one by one",have(961)==0 and have(252483,963)==2);S.setKind("craftHigh",false)
        check("off hides them all again",have(961,252483,963)==0)
        for _,id in ipairs({961,252483,963}) do S.toggleFavorite(S.items[id]);instant[id]=nil end;S.watchCatalog[961]=nil
        S.items=before;S.setKind("boeMid",true);S.setKind("boeHigh",true);step(.2)
    end
    -- The list: no checkbox unless it is a deal, and a star on every row.
    local function shownRow(id) for _,f in ipairs(frames) do if f.entry and f.star and f.entry.id==id and f:IsVisible() then return f end end end
    local bad,good=shownRow(952),shownRow(100)
    check("only deals can be checked",bad and good and not bad.check:IsShown() and good.check:IsShown())
    S.checkAll(true);S.checked[953]=true;check("checking all skips the rest",#S.checkedItems()==deals and not S.checked[952],#S.checkedItems());S.checkAll(false)
    if SHOT then drawPage(SHOT("deals-boe")) end
    -- Clicking one still finds its sellers, and says why it is not a deal.
    names[953],names[954]="Losing Epic Boots","Unsold Blue Boots"
    local results=C_AuctionHouse.GetBrowseResults
    C_AuctionHouse.GetBrowseResults=function() return {{itemKey={itemID=browse.last==names[954] and 954 or 953,itemLevel=0,itemSuffix=0}}} end
    books[953]={listing(1,953,1000000,"Una")};books[954]={listing(2,954,1000000,"Vic")}
    local function open(id) shownRow(id).script.OnClick(shownRow(id));for _=1,20 do step(.2);deliver() end end
    open(953);check("why it is not a deal",S.offer.found and S.offer.amount==600000 and visible("Not a deal: below your minimums.")~=nil,S.offer.status)
    open(954);local n=#chat
    check("sellers without an offer",S.offer.found and S.offer.amount==nil and #S.offer.rows==1,S.offer.status)
    click("Whisper all");check("nothing is sent without a price",#chat==n and not S.sending and visible("Enter an offer first.")~=nil)
    S.setOffer(700000);step(.2);check("until one is typed",visible("Enter an offer first.")==nil)
    click("Whisper all");for _=1,20 do step(.2);deliver() end;check("then it is sent",#chat==n+1 and chat[#chat].to=="Vic",#chat-n)
    C_AuctionHouse.GetBrowseResults=results;names[953],names[954]=nil,nil
    check("the circle counts the list",about("more BoE shown.") and about("Hidden: "),table.concat(GameTooltip.lines,"/"))
    -- Scan: the lowest ask of the whole list, 100 items per search.
    do
        local oldInfo,oldLevel=C_Item.GetItemInfo,{}
        for i=1,230 do
            local id=3000+i
            gear(id,"Scan Boots "..i,3,1000000,0,2000000);S.items[id].ask2=1100000
            names[id]="Scan Boots "..i;oldLevel[id]=40
            browse.lowest[id]={price=900000,level=40}
        end
        browse.lowest[3001].price=1050000;browse.lowest[3002].price=1000000;browse.lowest[3003]=nil
        browse.lowest[3004].level=0;browse.lowest[3005].suffixed=true
        oldLevel[3006]=nil -- not loaded yet
        C_Item.GetItemInfo=function(id) local n,l,q=oldInfo(id);return n,l,q,oldLevel[id] end
        S.live={};S.rerank();click("Deals");S.show("Deals");step(.2)
        local total=0;for _,c in ipairs(S.shownDeals()) do if not S.mixed(c.item) then total=total+1 end end
        -- Everything made here except 3003. A few of these ids are items with random suffixes in the catalog.
        local found=-1;for i=1,230 do if not S.mixed(S.items[3000+i]) then found=found+1 end end
        browse.asked={};click("Scan")
        check("a scan starts with 100 items",S.scan~=nil and S.scan.total==total and #browse.asked==1 and #browse.asked[1]==100 and visible("Checking lowest asks... 0 of "..total)~=nil and visible("Stop")~=nil,#browse.asked)
        oldLevel[3006]=40
        for _=1,10 do deliver() end
        check("a scan ends by itself",S.scan==nil and #browse.asked==4 and visible("Updated "..found.." of "..total.." lowest asks. "..(total-found).." not found.")~=nil,S.scanNote and S.scanNote.text)
        check("no item with random suffixes is looked up",S.live[956]==nil)
        check("the list shows the new asks",row(3010).ask==900000 and row(3001).ask==1050000 and row(3003).ask==1000000 and row(3003).why~=nil)
        check("found under the other level, or once its level is known",row(3004).ask==900000 and row(3006).ask==900000)
        check("a suffix does not count",row(3005).ask==900000)
        check("the next ask is never guessed too high",S.live[3010].second==1000000 and S.live[3001].second==1100000 and S.live[3002].second==1100000)
        check("the circle remembers the scan",found>200 and about("Last scan 1m ago: Updated "..found))
        if SHOT then click("Scan");drawPage(SHOT("scan"));click("Stop") end
        S.scanNote=nil;click("Scan");for _=1,10 do deliver() end;step(21);check("the note goes away",visible("Updated ")==nil or not (visible("Updated ").kind=="FontString"));check("but not from the circle",about("Last scan"))
        -- Above the known second lowest ask, the new lowest is the limit.
        browse.lowest[3001].price=1500000;click("Scan");for _=1,10 do deliver() end
        check("a sold out price raises both",S.live[3001].first==1500000 and S.live[3001].second==1500000)
        -- Clicking an item goes first, and its search does not read the scan's answer.
        local results=browse.results
        browse.results={{itemKey={itemID=3020,itemLevel=40,itemSuffix=0}}};books[3020]={listing(1,3020,870000,"Una")}
        browse.asked={};browse.lowest[3020].price=870000;browse.last=nil
        click("Scan");S.findSellers(S.items[3020],700000);step(.5)
        check("the search waits for the old answer",browse.last==nil and S.scan~=nil)
        for _=1,20 do deliver() end
        check("a click during a scan loads the sellers",S.offer.found and S.offer.rows[1].seller=="Una" and S.live[3020].first==870000,S.offer.status)
        check("and the scan goes on",S.scan==nil and S.scanNote.text:find("^Updated "..found)~=nil and #browse.asked==5,S.scanNote and S.scanNote.text)
        S.offer=nil;browse.results=results;books[3020]=nil
        -- Everything that ends one early
        click("Scan");click("Stop");check("a scan can be stopped",S.scan==nil and S.scanNote.text:find("^Stopped%. Updated 0")~=nil);for _=1,3 do deliver() end;step(3)
        browse.refuse=true;click("Scan");step(.3);browse.refuse=nil
        check("a refused scan says so",S.scan==nil and S.scanNote.text:find("refused",1,true)~=nil,S.scanNote and S.scanNote.text)
        silent=true;click("Scan");step(20);silent=false
        check("so does one without an answer",S.scan==nil and S.scanNote.text:find("did not answer",1,true)~=nil,S.scanNote and S.scanNote.text)
        click("Scan");S.setDealsView("Favorites");check("another view does not stop it",S.scan~=nil);S.setDealsView("Deals")
        fire("AUCTION_HOUSE_CLOSED");step(.3);check("leaving ends the scan",S.scan==nil and S.scanNote.text:find("^The auction house closed%.")~=nil)
        browse.asked={};S.startScan();click("Scan");check("a scan needs the auction house",S.scan==nil and #browse.asked==0)
        queue={};fire("AUCTION_HOUSE_SHOW");click("Deals");step(.2)
        click("Scan");S.checkItem(100);S.whisperChecked();check("whispering ends the scan",S.scan==nil and S.bulk~=nil);S.stopBulk();S.cancelSearches("x");S.checked={}
        for i=1,230 do local id=3000+i;S.items[id],names[id],instant[id],browse.lowest[id]=nil,nil,nil,nil end
        C_Item.GetItemInfo=oldInfo;queue={};step(3)
        S.live,S.scanNote,S.bulkNote,S.offer={},nil,nil,nil;S.rerank();step(.2)
    end
    -- Favorites
    S.offer=nil;S.refresh();step(.2)
    local tab;for _,f in ipairs(frames) do if f.menu and f.badge and not tab then tab=f end end
    local function press(f) f.script.OnClick(f);step(.2) end
    press(shownRow(953).star);press(shownRow(100).star)
    check("a star is saved",S.isFavorite(953) and S.isFavorite(100) and ThriftyJenkinsDB.favorites[953].name=="Losing Epic Boots" and shownRow(953).star.on and not shownRow(952).star.on)
    S.setKind("boeMid",false);S.setKind("boeHigh",false);S.checkItem(100)
    press(tab);check("the tab opens a menu",visible("All deals")~=nil and visible("Favorites (2)")~=nil)
    if SHOT then drawPage(SHOT("deals-menu")) end
    press(tab);check("and closes it",visible("All deals")==nil)
    press(tab);click("Favorites (2)")
    check("favorites ignore the limits",S.dealsView=="Favorites" and tab.text=="Favorites" and visible("All deals")==nil and #S.shownDeals()==2 and shownRow(953)~=nil and about("2 favorites, whatever your limits"))
    check("checks do not carry over",next(S.checked)==nil)
    check("every favorite has a checkbox",shownRow(953).check:IsShown() and shownRow(100).check:IsShown())
    S.checkAll(true);step(.2);check("and all of them can be checked",#S.checkedItems()==2 and visible("Whisper checked items (2)")~=nil);S.checkAll(false)
    -- Whispering favorites ignores the limits and the budget, but never loses money.
    do
        local results,money=C_AuctionHouse.GetBrowseResults,gold
        C_AuctionHouse.GetBrowseResults=function() local id=100;for i,name in pairs(names) do if name==browse.last then id=i end end return {{itemKey={itemID=id,itemLevel=0,itemSuffix=0}}} end
        for id,name in pairs({[951]="Slow Blue Boots",[952]="Huge Epic Boots",[953]="Losing Epic Boots",[954]="Unsold Blue Boots"}) do
            names[id]=name;books[id]={listing(id,id,S.items[id].ask,"Seller"..id)}
            if not S.isFavorite(id) then S.toggleFavorite(S.items[id]) end
        end
        S.live,S.db.contacts={},{};S.rerank();S.checkAll(true);S.checkItem(100);step(.2)
        check("limits do not matter for favorites",#S.checkedItems()==4 and row(951).why~=nil and row(952).why~=nil)
        local n,offer=#chat,row(952).offer
        click("Whisper checked items (4)");for _=1,200 do step(.2);deliver() end
        local to={};for i=n+1,#chat do to[chat[i].to]=chat[i].text end
        check("slow and over budget favorites are whispered",#chat==n+2 and to.Seller951~=nil and to.Seller952~=nil and to.Seller952:find(S.money(offer),1,true)~=nil and offer>gold,#chat-n)
        check("a loss or a missing offer is skipped",to.Seller953==nil and to.Seller954==nil and not S.bulk and S.bulkNote:find("Skipped 2",1,true)~=nil,S.bulkNote)
        -- A price typed for the open item counts, also without a known resale value.
        S.db.contacts={};S.findSellers(S.items[954],nil);for _=1,20 do step(.2);deliver() end;S.setOffer(300000)
        S.checkItem(954);step(.2);n=#chat;click("Whisper checked items (1)");for _=1,60 do step(.2);deliver() end
        check("a typed price is used",#chat==n+1 and chat[#chat].to=="Seller954" and chat[#chat].text:find("30g",1,true)~=nil,#chat-n)
        for id=951,954 do names[id]=nil;if id~=953 then S.toggleFavorite(S.items[id]) end end
        C_AuctionHouse.GetBrowseResults,gold=results,money
        S.live,S.db.contacts,S.offer={},{},nil;S.checked={};S.rerank();step(.2)
    end
    click("Chats");press(tab);check("the tab returns to favorites",about("2 favorites") and visible("All deals")==nil)
    S.items[953],S.live=nil,{};S.refresh();step(.2)
    check("a favorite nobody sells stays",row(953) and row(953).ask==nil and visible("Losing Epic Boots")~=nil and row(953).why=="Not in the latest prices")
    click("Losing Epic Boots");shownRow(953).action.script.OnClick(shownRow(953).action);step(.2);click("Close")
    for _,f in ipairs(frames) do if f:IsVisible() and f.script.OnEnter then f.script.OnEnter(f) end end
    if SHOT then S.offer=nil;S.refresh();step(.2);drawPage(SHOT("favorites")) end
    fire("ADDON_LOADED","ThriftyJenkins");check("favorites survive a reload",S.isFavorite(953))
    press(shownRow(953).star);press(shownRow(100).star)
    check("no favorites explains itself",next(S.db.favorites)==nil and visible("No favorites yet")~=nil)
    click("See all deals");check("and leads back",S.dealsView=="Deals" and tab.text=="Deals" and shownRow(100)~=nil)
    for id=951,958 do instant[id]=nil end;S.watchCatalog[958]=nil
    S.items,S.offer,S.live,S.db.contacts=real,nil,{},contacts;S.rerank();step(.2)
end
S.set.minProfit,S.set.minROI=S.defaults.minProfit,S.defaults.minROI

-- Live snapshot from the service, if there is one -----------------------------------
if SNAPSHOT then
    local d={data={}}
    assert(loadstring(SNAPSHOT))("x",d)
    for k,v in pairs(d.data) do
        S.data[k]=v;v.stamp=server-60;gold=50000000
        S.setMarket(k)
        local t=os.clock();local list=S.candidates();t=os.clock()-t
        local rows=0;for _ in pairs(S.items) do rows=rows+1 end
        check("live rows decode",rows>1000,rows);check("live candidates",#list>5,#list);check("ranking is quick",t<.25,t)
        for _,x in ipairs(list) do if x.offer>=x.ask or x.profit<S.set.minProfit or x.offer>x.max then check("live candidate sane",false,x.id) end end
        REPORT(string.format("live %s: %d items, %d candidates, ranked in %.0f ms",k,rows,#list,t*1000))
        for i=1,math.min(8,#list) do local x=list[i];REPORT(string.format("  %-34s ask %-10s offer %-10s profit %-9s sold/day %d",x.item.name,S.money(x.ask),S.money(x.offer),S.money(x.profit),x.item.sold)) end
        -- The game knows the kind of every item; here the catalog stands in for it.
        local slots={weapon={"INVTYPE_2HWEAPON",2,1},armor={"INVTYPE_FEET",4,2},shield={"INVTYPE_SHIELD",4,6},jewelry={"INVTYPE_FINGER",4,0},trinket={"INVTYPE_TRINKET",4,0}}
        for id,code in pairs(S.watchCatalog) do instant[id]=instant[id] or slots[code:match("^%a+")] end
        S.setKind("boeMid",true);S.setKind("boeHigh",true)
        S.candidates();S.rerank();t=os.clock();list=S.candidates();t=os.clock()-t
        local tiers={};for _,x in ipairs(list) do local tier=S.tier(x.item);if tier then tiers[tier]=(tiers[tier] or 0)+1 end end
        check("live tiers",(tiers.boeMid or 0)>100 and (tiers.boeHigh or 0)>10,tiers.boeMid);check("ranking tiers is quick",t<.25,t)
        REPORT(string.format("  %d mid and %d high tier, ranked in %.0f ms. %s",tiers.boeMid or 0,tiers.boeHigh or 0,t*1000,S.hiddenText()))
        S.show("Deals","Deals");step(.2);if SHOT then drawPage(SHOT("live-boe")) end
        -- Every graph of real prices must fit its frame.
        do
            local anchor,size=CreateFrame("Frame",nil,UIParent),S.set.scale;S.set.scale=100;GameTooltip:Hide();t=os.clock()
            local n,sold,pale=0,0,0
            for i,c in ipairs(list) do
                S.showChart(anchor,c.id,c.item.name);n=n+1
                if i%25==0 then local all,faint=bars();sold,pale=sold+all,pale+faint end
                if SHOT and (i==1 or i==4 or i==60 or i==#list) then S.setLook("theme",i==4 and "parchment" or i==60 and "midnight" or "ledger");S.hideChart();S.showChart(anchor,c.id,c.item.name);step(.1);S.keepChart=SHOT("live-graph-"..(i==#list and "last" or i));drawPage(S.keepChart) end
            end
            check("the bars of every graph can be seen",sold>0 and pale==0,pale.." of "..sold)
            REPORT(string.format("  %d graphs, %.1f ms each",n,(os.clock()-t)*1000/n))
            for _,f in ipairs(frames) do
                local p=f.kind=="Texture" and f:IsVisible() and f.point
                if p and p[1]=="TOPLEFT" and type(p[2])=="number" and f.w and f.parent.w==532 and (p[2]<0 or p[2]+f.w>532 or p[3]>0 or -p[3]+f.h>344) then check("mark inside the graph",false,p[2]..","..p[3]) end
            end
            S.setLook("theme","ledger");S.hideChart();S.set.scale=size
        end
        S.setKind("boeMid",false);S.setKind("boeHigh",false)
    end
end
REPORT(passed.." passed, "..failed.." failed")
return failed
