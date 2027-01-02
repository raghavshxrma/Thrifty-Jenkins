-- Thrifty Jenkins.
-- Core: settings, events, money and names shared by every other file.
local ADDON,S=...
S.data={}

S.defaults={
    minProfit=10000,    -- copper per item after the auction house cut
    minROI=15,          -- percent
    minSold=2,          -- estimated sales per day
    maxOffer=0,         -- copper, 0 means whatever gold the character has
    openPct=85,         -- first offer as a percent of the lowest ask
    lowPct=60,          -- never offer less than this percent of the lowest ask, at most openPct
    maxSellers=10,      -- whispers per item
    cooldown=6*3600,    -- seconds before the same seller can get another offer, 0 means no wait
    duration=2,         -- auction duration index
    gearGreen=false,    -- which weapons, armor and jewelry to show; the original addon's defaults
    gearRare=true,
    gearEpic=true,
    gearCrafted=false,
    gearUnknown=false,  -- not in the item catalog, so it may be crafted
    boeMid=false,       -- every rare, and every epic, piece of gear, whatever the limits; see S.tiers
    boeHigh=false,
    craftMid=false,     -- the same for gear a profession makes, which is never listed while these are off
    craftHigh=false,
    sound=true,
    hoverChart=true,    -- price and sales graph when hovering over an item
    autoOpen=true,      -- open with the auction house
    closeBags=false,    -- close the bags that open with the auction house
    underScan=true,     -- look for undercuts every minute at the auction house, while the window is open
    autoScan=false,     -- look for new sellers of every favorite every 15 seconds, while Favorites is open at the auction house
    launcher=true,      -- small button on screen that opens and closes the window
    autoUpdate=true,    -- the Windows service installs new releases; it reads this from the SavedVariables file, see Updater.cs
    scale=100,          -- percent size of the window, reply alerts and graphs
    theme="ledger",     -- see Theme.lua for this and the next two
    accent="theme",
    density="cozy",     -- height of list rows
    opacity=100,        -- percent, how solid the window is
    msgOffer="Hi! Would you sell your {item} to me directly for {offer}? I can pay right away, by trade or COD.",
    msgAccept="Deal! {offer} for {item}. Please mail it to me COD for {offer}, or we can trade in person. Thank you!",
    msgCounter="The best I can do on {item} is {offer}. Would that work for you?",
    msgClose="No problem, thanks for getting back to me. Good luck with the sale!",
}

-- Chat and auction values can be protected in some situations. Treat those as missing.
function S.plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
function S.now() return GetServerTime() end
-- Times are shown on a 12 hour clock, such as 3:05 PM.
function S.clock(at,seconds) return (date(seconds and "%I:%M:%S %p" or "%I:%M %p",at):gsub("^0","")) end
function S.dayClock(at,seconds) return date("%b %d ",at)..S.clock(at,seconds) end
function S.print(text) print("|cffffd100Thrifty Jenkins|r  "..text) end

-- Events --------------------------------------------------------------------
local handlers,frame={},CreateFrame("Frame")
function S.on(event,fn)
    if not handlers[event] then handlers[event]={};frame:RegisterEvent(event) end
    table.insert(handlers[event],fn)
end
frame:SetScript("OnEvent",function(_,event,...)
    for _,fn in ipairs(handlers[event] or {}) do fn(...) end
end)
local ticks,dirty={},false
function S.onTick(fn) ticks[#ticks+1]=fn end
function S.refresh() dirty=true end
local elapsed=0
frame:SetScript("OnUpdate",function(_,dt)
    elapsed=elapsed+dt
    if elapsed<.1 then return end
    elapsed=0
    if not S.db then return end
    for _,fn in ipairs(ticks) do fn(GetTime()) end
    if dirty and S.draw then dirty=false;S.draw() end
end)

-- Money ---------------------------------------------------------------------
-- With even, gold always has two digits of silver, so the amounts in a column line up: 32g 00s.
function S.money(copper,even)
    if not copper then return "--" end
    local sign=copper<0 and "-" or ""
    copper=math.floor(math.abs(copper)+.5)
    local g,s,c=math.floor(copper/10000),math.floor(copper/100)%100,copper%100
    if even and g>0 and g<1000 then return sign..("%dg %02ds"):format(g,s) end
    if g>=1000 or (s==0 and c==0 and g>0) then return sign..g.."g" end
    if g>0 then return sign..g.."g"..(s>0 and " "..s.."s" or "") end
    if s>0 then return sign..s.."s"..(c>0 and " "..c.."c" or "") end
    return sign..c.."c"
end

-- Text typed by the user in an edit box: 82g 50s, 82.5, 82, 50s, 20c.
function S.parseMoney(text)
    local s=(text or ""):lower():gsub("[%s,]","")
    if s=="" then return end
    if s:match("^%d+%.?%d*g?$") then return math.floor(tonumber((s:gsub("g","")))*10000+.5) end
    local total,rest=0,s
    for _,unit in ipairs({{"g",10000},{"s",100},{"c",1}}) do
        local n,tail=rest:match("^(%d+)"..unit[1].."(.*)$")
        if n then total=total+tonumber(n)*unit[2];rest=tail end
    end
    if rest=="" then return total end
end

-- A wait typed by the user: 6, 6h, 1.5h, 30m, 1h 30m. A plain number is hours. Returns seconds, in whole minutes.
function S.parseWait(text)
    local s=(text or ""):lower():gsub("%s","")
    local h,m=s:match("^(%d+%.?%d*)h?$"),nil
    if not h then h,m=s:match("^(%d+)h(%d+)m$") end
    if not h then h,m=0,s:match("^(%d+)m$") end
    if not h or h==0 and not m then return end
    return math.min(S.MAX_COOLDOWN,math.floor(tonumber(h)*60+tonumber(m or 0)+.5)*60)
end
function S.waitText(seconds)
    local h,m=math.floor(seconds/3600),math.floor(seconds/60)%60
    if h==0 then return m==0 and "0" or m.."m" end
    return h.."h"..(m>0 and " "..m.."m" or "")
end

-- Offers read better as round numbers. Always rounds down.
function S.nice(copper)
    local step=copper>=1000000 and 10000 or copper>=100000 and 5000 or copper>=10000 and 1000 or 100
    return math.floor(copper/step)*step
end

-- Names ---------------------------------------------------------------------
local requested={}
function S.itemInfo(id)
    local get=C_Item and C_Item.GetItemInfo or GetItemInfo
    local name,link,quality,level=get(id)
    if not name and not requested[id] then
        requested[id]=true
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    end
    return name,link,quality,level
end
function S.itemName(id,fallback)
    return S.itemInfo(id) or fallback or ("Item "..id)
end
function S.colorName(id,fallback,quality)
    local name,_,q=S.itemInfo(id)
    local c=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or quality or 1]
    name=name or fallback or ("Item "..id)
    return c and c.hex and S.tint(c.hex..name.."|r") or name
end
S.on("GET_ITEM_INFO_RECEIVED",function(id) if requested[id] then S.refresh() end end)

-- Same-realm names arrive with and without the realm. Compare one form only.
function S.playerKey(name)
    local player,realm=name:match("^([^%-]+)%-(.+)$")
    player=player or name
    realm=realm or (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or ""
    return player:lower().."-"..realm:lower():gsub("[%s%-']","")
end
-- WoW Forever has no realms in names. Players have a surname instead: "Avilla Holyblade".
function S.noRealms() return S.playerKey("x")=="x-" end
function S.shortName(name) return name:match("^([^%-]+)") or name end

-- Startup -------------------------------------------------------------------
S.on("ADDON_LOADED",function(name)
    if name~=ADDON then return end
    ThriftyJenkinsDB=ThriftyJenkinsDB or {}
    local db=ThriftyJenkinsDB
    db.settings=db.settings or {}
    for k,v in pairs(S.defaults) do if db.settings[k]==nil then db.settings[k]=v end end
    for _,k in ipairs({"chats","contacts","blocked","variants","lots","log","seen","hidden","skipKinds","market","favorites","flippers","external","mine","sales","alerts","met"}) do db[k]=db[k] or {} end
    S.db,S.set=db,db.settings
    -- These three types are now one, which starts off only if all of them were off.
    local skip=db.skipKinds
    if skip.mats and skip.consumes and skip.other then skip.rest=true end
    skip.mats,skip.consumes,skip.other=nil,nil,nil
    S.set.lowPct=math.min(S.set.lowPct,S.set.openPct)
    -- Kept for the longest cooldown Settings allows, so raising it still counts earlier offers.
    for k,t in pairs(db.contacts) do if S.now()-t>S.MAX_COOLDOWN then db.contacts[k]=nil end end
end)
S.on("PLAYER_LOGIN",function()
    S.me=UnitGUID("player") or "player"
    S.pickMarket()
    S.refresh()
end)

SLASH_THRIFTYJENKINS1="/thrifty"
SLASH_THRIFTYJENKINS2="/jenkins"
SlashCmdList.THRIFTYJENKINS=function() S.toggle() end
function ThriftyJenkins_Toggle() S.toggle() end
S.MAX_COOLDOWN=7*24*3600
