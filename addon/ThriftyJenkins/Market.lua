-- Market: reads the snapshot written by the Windows service and ranks candidates.
local _,S=...
local DAY=86400
local rules={
    [110]="PvP",[113]="PvP",[116]="PvP",[111]="Normal",[114]="Normal",[117]="Normal",
    [119]="RP",[120]="RP",[121]="RP",[123]="RP-PvP",[124]="RP-PvP",[125]="RP-PvP",
}
local sides={
    [110]="Alliance",[111]="Alliance",[119]="Alliance",[123]="Alliance",
    [113]="Horde",[114]="Horde",[120]="Horde",[124]="Horde",
}
function S.marketTitle(key)
    if not key then return "No market" end
    local region,house=key:match("^(%a+)%-2%-(%d+)$")
    house=tonumber(house)
    return region:upper().." "..rules[house].." "..(sides[house] or "Blackwater")
end

-- Markets the service has downloaded, own region first.
function S.markets()
    local list={}
    for key,d in pairs(S.data) do if d.stamp and d.raw then list[#list+1]=key end end
    table.sort(list)
    return list
end

local function characterMarkets()
    local region=({[1]="us",[3]="eu"})[S.plain(GetCurrentRegion and GetCurrentRegion())]
    local side=S.plain(UnitFactionGroup("player"))
    local fit={}
    for _,key in ipairs(S.markets()) do
        local r,house=key:match("^(%a+)%-2%-(%d+)$")
        if r==region and sides[tonumber(house)]==side then fit[#fit+1]=key end
    end
    return fit
end

-- The game does not expose the realm type, so ask only when it is ambiguous.
function S.pickMarket()
    local saved=S.db.market[S.me]
    local key
    if saved and S.data[saved] then key=saved
    else
        local fit=characterMarkets()
        key=fit[1]
        S.marketGuess=#fit>1
    end
    S.setMarket(key)
end
-- The player's own choice, remembered for this character.
function S.useMarket(key)
    S.db.market[S.me]=key
    S.marketGuess=nil
    S.setMarket(key)
end
function S.nextMarket()
    local list=S.markets()
    if #list==0 then return end
    local at=0
    for i,k in ipairs(list) do if k==S.market then at=i end end
    S.useMarket(list[at%#list+1])
end

function S.decode(raw)
    local items={}
    for line in raw:gmatch("[^\r\n]+") do
        local id,name,rest=line:match("^(%d+)|([^|]+)|([%d|]+)$")
        if id then
            local v={}
            for n in rest:gmatch("%d+") do v[#v+1]=tonumber(n) end
            if #v>=11 then
                local function some(n) return n>0 and n or nil end
                id=tonumber(id)
                items[id]={id=id,name=name,quality=v[1],ask=v[2],ask2=some(v[3]),listed=v[4],sold=v[5],
                    average=some(v[6]),typical=some(v[7]),week=some(v[8]),days=v[9],low=some(v[10]),high=some(v[11]),
                    low3=some(v[12] or 0),low7=some(v[13] or 0),avg7=some(v[14] or 0),hours=v[15] or 0,
                    lastSale=some(v[16] or 0),lastSaleTime=some(v[17] or 0)}
            end
        end
    end
    return items
end
function S.setMarket(key)
    S.market,S.items,S.live=key,{},{}
    if key then S.items=S.decode(S.data[key].raw) end
    S.offer,S.checked,S.scan,S.scanNote=nil,{},nil,nil
    S.rerank()
end
function S.snapshotAge()
    local d=S.market and S.data[S.market]
    return d and S.now()-d.stamp
end

-- What one copy should resell for. Every input can only lower the estimate.
function S.resale(item)
    if not item then return end
    local value
    local function cap(n) if n and n>0 then value=value and math.min(value,n) or n end end
    cap(item.average)
    cap(item.typical)
    if not value then return end
    -- A price well above the last week is probably a spike.
    if item.days>=3 and item.week then cap(math.floor(item.week*1.15)) end
    -- After buying the cheapest copy, the next one is the competition.
    local live=S.live[item.id]
    cap(live and live.second or item.ask2)
    return value
end
function S.net(price) return math.floor(price*.95) end
-- The most to pay so that both the minimum return and the minimum profit are met. Can be negative.
function S.maxBuy(resale)
    local net=S.net(resale)
    return math.floor(math.min(net/(1+S.set.minROI/100),net-S.set.minProfit))
end
local function quote(resale,offer)
    if not resale or not offer or offer<=0 then return end
    local profit=S.net(resale)-offer
    return {resale=resale,offer=offer,profit=profit,roi=profit/offer*100,max=S.maxBuy(resale)}
end
function S.offerQuote(item,offer) return quote(S.resale(item),offer) end
function S.lowestAsk(item)
    local live=item and S.live[item.id]
    return live and live.first or item and item.ask
end
-- The same if you sell at the lowest ask of now, for the item you are making an offer on. What counts as a deal uses the
-- careful estimate above.
function S.askQuote(item,offer) return quote(S.lowestAsk(item),offer) end

-- Returns a candidate, or nil, the reason the item was left out, and which setting did it (see S.hiddenText).
-- The offer starts at First offer % and goes down until it meets the minimums and the budget.
-- An item is left out when that would take it below Lowest offer %, so a looser setting never hides a deal.
function S.evaluate(item)
    if S.db.variants[item.id] then return nil,"Prices mix different random suffixes" end
    local resale=S.resale(item)
    if not resale then return nil,"No recent sales" end
    if item.sold<math.max(1,S.set.minSold) then return nil,"Too few sales","slow" end
    if item.listed>item.sold*14 then return nil,"More than two weeks of supply" end
    local ask=S.lowestAsk(item)
    local max=S.maxBuy(resale)
    local lowest=ask*S.set.lowPct/100
    -- Keep a little room below the limit for a counteroffer.
    local price=math.min(max*.96,ask*S.set.openPct/100)
    if price<lowest then return nil,"Below your minimums","minimums" end
    local budget=S.set.maxOffer>0 and S.set.maxOffer or GetMoney()
    if budget<lowest then return nil,"Above your budget","budget" end
    price=math.floor(math.min(price,budget))
    local offer=S.nice(price)
    -- Rounding down must not cross the lowest offer either.
    if offer<lowest then offer=price end
    if offer<100 then return nil,"Too cheap" end
    local fair=offer/ask
    local q=S.offerQuote(item,offer)
    q.id,q.item,q.ask,q.fair=item.id,item,ask,fair
    q.volatile=item.low and item.high and item.high>item.low*2.5 or false
    -- A falling price may drop further before the item resells: 10% down costs a quarter of the score, 20% half.
    local trend=S.trend(item.id)
    q.falling=trend and trend<=.9 or false
    local hold=trend and math.max(.05,math.min(1,trend)^3) or 1
    -- Expected value: profit, how soon it resells, how likely a yes is, and whether the price holds.
    q.score=q.profit*math.sqrt(math.min(item.sold,9))*math.max(.1,math.min(1,(fair-.5)/.4))*(q.volatile and .5 or 1)*hold
    return q
end
-- What Settings can show or hide: the original addon's categories, plus one for all it did not cover.
S.kinds={
    {"gearGreen","Fixed green gear"},{"gearRare","Rare gear"},{"gearEpic","Epic gear"},{"gearCrafted","Crafted green gear","Needs Fixed green gear too. Rare and epic crafted gear has its own boxes at the bottom."},
    {"weapon","Weapons"},{"armor","Armor"},{"shield","Shields"},{"jewelry","Rings & necklaces"},{"trinket","Trinkets"},
    {"recipes","Patterns & recipes"},{"plans","Smithing plans"},{"formulas","Formulas"},{"schematics","Schematics"},
    {"pets","Pets & mounts"},{"gearUnknown","Unknown source","Gear that is not in the item catalog. It may be crafted, so check material costs before buying."},
    {"rest","Everything else","Crafting materials, consumables, bags and the like."},
}
-- Gear that is listed in full, whatever the limits and the kinds above say. Anything on the auction house can be bound on equip only.
S.tiers={
    {"boeMid","Mid tier BoE","Every rare (blue) weapon, shield, trinket and piece of armor or jewelry on the auction house, except crafted ones."},
    {"boeHigh","High tier BoE","Every epic (purple) weapon, shield, trinket and piece of armor or jewelry on the auction house, except crafted ones."},
    {"craftMid","Craftable mid tier BoE","Include every rare (blue) piece of gear that a profession can make. Unchecked, none of them show up in Deals or Favorites, not even good deals."},
    {"craftHigh","Craftable high tier BoE","Include every epic (purple) piece of gear that a profession can make. Unchecked, none of them show up in Deals or Favorites, not even good deals."},
}
-- The gear entries are settings. The others are on unless S.db.skipKinds holds them.
function S.kindOn(key)
    if S.defaults[key]~=nil then return S.set[key] end
    return not S.db.skipKinds[key]
end
function S.setKind(key,on)
    if S.defaults[key]~=nil then S.set[key]=on else S.db.skipKinds[key]=not on or nil end
    S.rerank()
end
local byClass={[2]="weapon",[17]="pets"}
local bySlot={INVTYPE_SHIELD="shield",INVTYPE_TRINKET="trinket",INVTYPE_FINGER="jewelry",INVTYPE_NECK="jewelry"}
local byRecipe={[3]="schematics",[4]="plans",[8]="formulas"}
local byPrefix={Plans="plans",Formula="formulas",Schematic="schematics",Pattern="recipes",Recipe="recipes",Design="recipes"}
local kindOf={}
function S.kind(item)
    local kind=kindOf[item.id]
    if kind then return kind end
    -- Answers at once from the game's own item table, without waiting for the server.
    local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local id,slot,class,sub,_
    if get then id,_,_,slot,_,class,sub=get(item.id) end
    -- Snapshot names are always English.
    local prefix=byPrefix[item.name:match("^(%a+):")]
    if not id then return prefix or "rest" end
    if class==9 then kind=prefix or byRecipe[sub] or "recipes"
    elseif class==4 then kind=bySlot[slot] or "armor"
    elseif class==15 and (sub==2 or sub==5) then kind="pets"
    else kind=byClass[class] or "rest" end
    kindOf[item.id]=kind
    return kind
end
-- Catalog codes are type/quality, random suffix, crafted: "armor/gr-".
local gear={weapon=true,armor=true,shield=true,jewelry=true,trinket=true}
local craftedId={}
for _,r in ipairs({{273884,273951},{276538,276541},{279246,279257},{279259,279270},{279273,279273},{275604,275627},
    {210781,210781},{250598,250601},{250615,250615},{250617,250618},{252483,252486},{252561,252561},{252603,252606},{254021,254021}}) do
    for id=r[1],r[2] do craftedId[id]=true end
end
local foreverCode={[278991]="weapon/e--",[279513]="weapon/e--",[275607]="armor/b-c",[275608]="armor/b-c",[275609]="armor/b-c"}
local qualityKey={g="gearGreen",b="gearRare",e="gearEpic",[2]="gearGreen",[3]="gearRare",[4]="gearEpic"}
local function suffixed(name)
    name=name:lower()
    return name:find(" of the [a-z]+$") or name:find(" of [a-z]+ resistance$") or name:find(" of [a-z]+ wrath$")
end
-- An item is also crafted if the recipe for it is on the auction house: "Plans: Dawn Armor". That covers gear newer than the lists.
local recipeFor,recipesOf
function S.crafted(item)
    local code=foreverCode[item.id] or S.watchCatalog[item.id]
    if craftedId[item.id] or code and code:sub(-1)=="c" then return true end
    if recipesOf~=S.items then
        recipeFor,recipesOf={},S.items
        for _,x in pairs(S.items) do
            local prefix,made=x.name:match("^(%a+): (.+)$")
            if byPrefix[prefix] then recipeFor[made]=true end
        end
    end
    return recipeFor[item.name] or false
end
function S.kindShown(item)
    if S.craftHidden(item) then return false end
    local kind=S.kind(item)
    if not S.kindOn(kind) then return false end
    if not gear[kind] then return true end
    local code=foreverCode[item.id] or S.watchCatalog[item.id]
    local quality,roll
    if code then quality,roll=code:match("/(.)(.).$") else quality=item.quality end
    if S.crafted(item) then
        if not S.set.gearCrafted and not S.tier(item) then return false end
    elseif not code and not S.set.gearUnknown then return false end
    local key=qualityKey[quality]
    -- Random suffixes share one price, and so may any green gear the catalog does not know.
    if roll=="r" or suffixed(item.name) or (not code and key=="gearGreen") then return false end
    return key~=nil and S.set[key]
end
local tierOf={[3]="boeMid",[4]="boeHigh",[5]="boeHigh"}
local craftOf={boeMid="craftMid",boeHigh="craftHigh"}
local codeQuality={b=3,e=4}
-- The entry of S.tiers an item belongs to, or nil.
function S.tier(item)
    if not gear[S.kind(item)] then return end
    local quality=item.quality
    -- The snapshot does not know the quality of items it has no name for.
    if item.name:find("^Item %d+$") then
        local code=foreverCode[item.id] or S.watchCatalog[item.id]
        quality=select(3,S.itemInfo(item.id)) or code and codeQuality[code:match("/(.)")] or quality
    end
    local tier=tierOf[quality]
    return tier and S.crafted(item) and craftOf[tier] or tier
end
-- Rare and epic crafted gear is left out everywhere, also as a deal or a favorite, unless its tier is on.
function S.craftHidden(item)
    local tier=S.tier(item)
    return (tier=="craftMid" or tier=="craftHigh") and not S.set[tier]
end
local function tierOn(item)
    if not (S.set.boeMid or S.set.boeHigh or S.set.craftMid or S.set.craftHigh) then return false end
    local tier=S.tier(item)
    return tier~=nil and S.set[tier]
end

-- One price for several random suffixes says nothing about any of them.
function S.mixed(item)
    local code=S.watchCatalog[item.id]
    if S.db.variants[item.id] then return true end
    if code then return code:match("/.(.)")=="r" end
    return suffixed(item.name)~=nil
end
-- A row for any item: a deal as S.evaluate returns it, or one with why, the reason it is not a deal.
-- The offer of the latter ignores the budget but not Lowest offer %, so its profit can be negative.
-- It has no offer when the resale value is unknown.
function S.row(item)
    local c,why
    if not item.ask then why="Not in the latest prices"
    elseif S.mixed(item) then why="Prices mix different random suffixes"
    else c,why=S.evaluate(item) end
    if c then return c end
    local ask=S.lowestAsk(item)
    local resale=ask and not S.mixed(item) and S.resale(item)
    if resale then
        local lowest=ask*S.set.lowPct/100
        local price=math.max(lowest,math.min(S.maxBuy(resale)*.96,ask*S.set.openPct/100))
        local offer=S.nice(price)
        c=S.offerQuote(item,offer<lowest and math.ceil(price) or offer)
    end
    c=c or {}
    c.id,c.item,c.ask,c.why=item.id,item,ask,why
    c.volatile=item.low and item.high and item.high>item.low*2.5 or false
    local trend=S.trend(item.id)
    c.falling=trend and trend<=.9 or false
    return c
end
-- Deals first, by score. The others by profit, and those without a known profit last.
local function better(a,b)
    if (a.why==nil)~=(b.why==nil) then return a.why==nil end
    local x,y=a.score or a.profit,b.score or b.profit
    if x~=y then return x~=nil and (y==nil or x>y) end
    return a.id<b.id
end
-- Ranking reads thousands of rows, so it is reused until something changes.
local ranked,rankedAt
function S.rerank() ranked=nil;S.refresh() end
-- New numbers for one row, in its old place: a row must not move away from the cursor.
function S.redoRow(id)
    for _,c in ipairs(ranked or {}) do
        if c.id==id then
            local new=S.row(c.item)
            for k in pairs(c) do c[k]=nil end
            for k,v in pairs(new) do c[k]=v end
        end
    end
    S.refresh()
end
function S.candidates()
    if ranked and GetTime()-rankedAt<30 then return ranked end
    local list={}
    ranked,rankedAt=list,GetTime()
    local left={}
    S.leftOut=left
    local function count(why) left[why]=(left[why] or 0)+1 end
    local age=S.snapshotAge()
    if not age or age>DAY then return list end
    local hidden=S.db.hidden
    for id,item in pairs(S.items) do
        if hidden[id] and S.now()-hidden[id]>DAY then hidden[id]=nil end
        local all=tierOn(item)
        local c,_,why
        if not all then c,_,why=S.evaluate(item)
        elseif hidden[id] then count("you")
        else
            list[#list+1]=S.row(item)
        end
        if not all and (c or why) then
            local on=S.kindShown(item)
            -- Counted under a setting only if changing that setting could bring the item back.
            if not on then if c and not hidden[id] then count("types") end
            elseif not c then if not hidden[id] then count(why) end
            elseif hidden[id] then count("you")
            else list[#list+1]=c end
        end
    end
    table.sort(list,better)
    return list
end

-- Favorites are shared by all characters and auction houses. The name is kept for when nobody sells the item.
function S.isFavorite(id) return S.db.favorites[id]~=nil end
function S.toggleFavorite(item)
    S.db.favorites[item.id]=not S.isFavorite(item.id) and {name=item.name,quality=item.quality} or nil
    S.refresh()
end
-- The items of all favorites, and how many more are left out as crafted gear.
function S.favoriteItems()
    local items,left={},0
    for id,f in pairs(S.db.favorites) do
        local item=S.items[id] or {id=id,name=f.name,quality=f.quality,listed=0,sold=0}
        if S.craftHidden(item) then left=left+1 else items[#items+1]=item end
    end
    return items,left
end
-- Every favorite but those, whatever the limits.
function S.favorites()
    local list,age={},S.snapshotAge()
    if not age or age>DAY then return list end
    for _,item in ipairs(S.favoriteItems()) do list[#list+1]=S.row(item) end
    table.sort(list,better)
    return list
end
-- What the Deals tab shows: "Deals" or "Favorites".
S.dealsView="Deals"
function S.setDealsView(view)
    -- Checked rows that are out of sight must not be whispered.
    if view~=S.dealsView and not S.bulk then S.checked={} end
    if view~=S.dealsView then S.scanNote=nil end
    S.dealsView=view
end
-- Among all deals, rows that are not a deal cannot be checked. Favorites were picked by hand, so all of them can.
function S.canCheck(c) return not c.why or S.dealsView=="Favorites" end
function S.allDeals() return S.dealsView=="Favorites" and S.favorites() or S.candidates() end
-- The search above the list. Every word has to be in the name of the item, in any order. It stays when you switch the view.
S.dealsQuery=""
function S.searchDeals(str) S.dealsQuery=str;S.refresh() end
function S.shownDeals()
    local words={}
    for word in S.dealsQuery:gmatch("%S+") do words[#words+1]=word end
    if #words==0 then return S.allDeals() end
    local list={}
    for _,c in ipairs(S.allDeals()) do
        local name=(S.itemName(c.id,c.item.name).."\n"..(c.item.name or "")):lower()
        local all=true
        for _,word in ipairs(words) do if not name:find(word,1,true) then all=false;break end end
        if all then list[#list+1]=c end
    end
    return list
end
-- "12 deals shown.", "Hidden: 300 below your minimums, 9 over budget."
function S.hiddenLines()
    local n,others,parts=0,0,{}
    for _,c in ipairs(S.candidates()) do if c.why then others=others+1 else n=n+1 end end
    for _,w in ipairs({{"minimums","below your minimums"},{"slow","sell too slowly"},{"budget","over budget"},{"types","by item type"},{"you","by you"}}) do
        local k=S.leftOut[w[1]]
        if k then parts[#parts+1]=k.." "..w[2] end
    end
    return n..(n==1 and " deal" or " deals")..(others>0 and " and "..others.." more BoE" or "").." shown.",#parts>0 and "Hidden: "..table.concat(parts,", ").."." or nil
end
function S.hiddenText() return table.concat({S.hiddenLines()}," ") end
