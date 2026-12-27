-- Hover graph: the original addon's 7 day chart. Hourly sale price, units sold and units listed.
local _,S=...
local WHITE="Interface\\Buttons\\WHITE8x8"
local W,H,HOURS=532,344,168
local HOUR,DAY,WEEK=3600,86400,604800
local chart,owner,shownID,shownMarket

-- "2500x7" is a value repeated 7 times, an empty value is an unknown hour.
local function expand(str)
    local list,n={},0
    for part in (str..","):gmatch("([^,]*),") do
        local v,times=part:match("^(%d*)x?(%d*)$")
        for _=1,tonumber(times) or 1 do n=n+1;list[n]=tonumber(v) end
    end
    return list,n
end
-- Asks, units sold, units listed and sales value by hour, 1 is the oldest.
-- Nil when the service has no history for the item. Older services wrote only the first two.
local function read(id)
    local d=S.market and S.data[S.market]
    if not d or not d.chart then return end
    local _,at=d.chart:find("\n"..id.."|",1,true)
    if not at then return end
    local asks,sold,listed,value=d.chart:match("^([%d,x]*)|([%d,x]*)|?([%d,x]*)|?([%d,x]*)",at+1)
    if not asks then return end
    local a,n=expand(asks)
    local s,m=expand(sold)
    if n~=HOURS or m~=HOURS then return end
    local l,j=expand(listed)
    local v,k=expand(value)
    if j~=HOURS or k~=HOURS then l,v={},{} end
    return a,s,d.stamp,l,v
end
-- Tooltips ask several times a second for the same item, and the text is a few megabytes.
local lastID,lastMarket
local last={}
function S.series(id)
    if id~=lastID or S.market~=lastMarket then
        lastID,lastMarket=id,S.market
        last={read(id)}
    end
    return last[1],last[2],last[3],last[4],last[5]
end

-- How the lowest ask of the last 2 days compares with the days before: .8 is a fifth cheaper.
-- Medians, so a few hours with one silly listing do not look like a trend. Nil when too few hours are known.
local RECENT=48
local rows,rowsOf,trends
local function median(list)
    table.sort(list)
    local n=#list
    return (list[math.floor((n+1)/2)]+list[math.floor(n/2)+1])/2
end
function S.trend(id)
    local d=S.market and S.data[S.market]
    local chart=d and d.chart
    if not chart then return end
    -- Ranking asks for hundreds of items, so find where every row starts just once.
    if chart~=rowsOf then
        rows,rowsOf,trends={},chart,{}
        for row,at in chart:gmatch("\n(%d+)|()") do rows[tonumber(row)]=at end
    end
    if trends[id]==nil then
        trends[id]=false
        local asks,n=expand(rows[id] and chart:match("^[%d,x]*",rows[id]) or "")
        if n==HOURS then
            local before,recent={},{}
            for h=1,HOURS do
                local list=h>HOURS-RECENT and recent or before
                list[#list+1]=asks[h]
            end
            if #before>=24 and #recent>=12 then trends[id]=median(recent)/median(before) end
        end
    end
    return trends[id] or nil
end

local function gold(c)
    if not c or c<=0 then return "—" end
    local silver=math.floor(c/100)
    if silver==0 then return "<1s" end
    local g=math.floor(silver/100)
    silver=silver%100
    if silver==0 then return g.."g" end
    if g==0 then return silver.."s" end
    return g.."g "..silver.."s"
end
local function label(f,x,y,w,role,size)
    local t=f:CreateFontString(nil,"OVERLAY",(S.font(role,size)))
    t:SetPoint("TOPLEFT",x,-y);t:SetWidth(w);t:SetJustifyH("LEFT")
    return t
end
local function rect(f,x,y,w,h,role,alpha)
    local t=f:CreateTexture(nil,"BACKGROUND")
    t:SetPoint("TOPLEFT",x,-y);t:SetSize(w,h);S.skin(t,role,alpha or 1)
end
local function build(parent)
    local f=CreateFrame("Frame",nil,parent or UIParent,"BackdropTemplate")
    f:SetSize(W,H);f:EnableMouse(false)
    if not parent then f:SetFrameStrata("TOOLTIP");f:SetClampedToScreen(true) end
    f:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1})
    S.paint(function()
        local bg,edge=S.theme.panel,S.theme.line
        f:SetBackdropColor(bg[1],bg[2],bg[3],1);f:SetBackdropBorderColor(edge[1],edge[2],edge[3],1)
    end)
    f.title=label(f,14,12,505,"text","M");f.meta=label(f,14,33,510,"muted")
    f.title:SetWordWrap(false);f.meta:SetWordWrap(false)
    f.metrics={}
    for i,title in ipairs({"EST. SALE AVG · 48H","LISTED","EST/DAY","7D LOW"}) do
        local x=12+(i-1)*128
        rect(f,x,56,124,43,"raised")
        local heading=label(f,x+6,61,116,"muted");heading:SetWordWrap(false);heading:SetText(title)
        if i==1 then f.saleHeading=heading end
        f.metrics[i]=label(f,x+6,78,116,"text","M")
    end
    f.legend=label(f,14,109,510)
    for _,y in ipairs({135,170,205,221,257}) do rect(f,83,y,432,1,"line",.6) end
    f.days={}
    for day=1,6 do
        local x=83+day*432/7
        rect(f,x,135,.6,122,"line",.5)
        f.days[day]=label(f,x-26,263,52,"muted")
        f.days[day]:SetJustifyH("CENTER")
    end
    f.single=label(f,10,165,72,"muted")
    f.high=label(f,10,132,72,"muted");f.low=label(f,10,198,72,"muted")
    f.volume=label(f,10,221,72)
    f.left=label(f,83,263,155,"muted");f.right=label(f,390,263,125,"muted");f.right:SetJustifyH("RIGHT")
    f.profit=label(f,14,322,510)
    f.live=label(f,14,302,510,"muted");f.footer=label(f,14,282,510,"muted")
    f.pool,f.used={},0
    f:Hide()
    return f
end
local function line(f,x,y,x2,y2,role,width)
    f.used=f.used+1
    local l=f.pool[f.used]
    if not l then l=f:CreateLine(nil,"ARTWORK");f.pool[f.used]=l end
    l:SetStartPoint("TOPLEFT",f,x,-y);l:SetEndPoint("TOPLEFT",f,x2,-y2)
    local c=S.theme[role]
    l:SetColorTexture(c[1],c[2],c[3],1);l:SetThickness(width);l:Show()
end

-- On the Market page, hovering over a sales bar shows what sold in that hour.
local function showBar(bar)
    local p=bar.hour
    GameTooltip:SetOwner(bar,"ANCHOR_RIGHT")
    GameTooltip:SetText(S.dayClock(p[1]).." local")
    GameTooltip:AddLine("Estimated sold: "..p[4]..(p[4]==1 and " unit" or " units"),1,1,1)
    GameTooltip:AddLine("Average per unit: "..gold(p.price and math.floor(p.price+.5)),1,1,1)
    local page,counts,prices,matched=S.itemPage(bar.id),{},{},0
    local trades=page and page.trades or {}
    for i=1,#trades,3 do
        if math.floor(trades[i]/HOUR)==math.floor(p[1]/HOUR) then
            local price,n=trades[i+1],trades[i+2]
            if not counts[price] then counts[price]=0;prices[#prices+1]=price end
            counts[price]=counts[price]+n;matched=matched+n
        end
    end
    table.sort(prices)
    for i,price in ipairs(prices) do
        if i>12 then GameTooltip:AddLine("More prices in the Sold list.",.64,.86,.76);break end
        GameTooltip:AddLine(counts[price].." × "..gold(price).." each",.64,.86,.76)
    end
    GameTooltip:AddLine("Lowest ask: "..gold(p[2]).." each",1,1,1)
    if matched<p[4] then GameTooltip:AddLine("Separate prices are known for "..matched.." of "..p[4].." units.",1,1,1) end
    GameTooltip:Show()
end
local function bindBar(f,id,point,x,width)
    f.barCount=f.barCount+1
    local bar=f.bars[f.barCount]
    if not bar then
        bar=CreateFrame("Frame",nil,f);bar:EnableMouse(true)
        bar:SetScript("OnEnter",showBar)
        bar:SetScript("OnLeave",function() GameTooltip:Hide() end)
        f.bars[f.barCount]=bar
    end
    bar.id,bar.hour=id,point
    bar:ClearAllPoints();bar:SetPoint("TOPLEFT",x-width/2,-219);bar:SetSize(width,38);bar:Show()
end

-- The chart as a list of {t,ask,listed,sold,value}, listed and sold -1 when unknown.
-- The second result is true for the 24 hour fallback, used until the item's own history is in.
local function points(id)
    local asks,sold,stamp,listed,value=S.series(id)
    if not asks or stamp<S.now()-WEEK or stamp>S.now()+300 then return end
    local known=0
    for h=1,HOURS do if listed[h] then known=known+1 end end
    local overview=known<=24
    local a={}
    for h=overview and HOURS-23 or 1,HOURS do
        local t=stamp-(HOURS-h)*HOUR
        if overview then a[#a+1]={t,asks[h] or 0,-1,-1}
        elseif asks[h] or listed[h] or sold[h] then a[#a+1]={t,asks[h] or 0,listed[h] or -1,sold[h] or -1,value[h]} end
    end
    return a,overview,stamp
end
S.chartPoints=points

local function render(f,id,name)
    for i=1,f.used do f.pool[i]:Hide() end
    f.used=0
    if f.bars then
        for _,bar in ipairs(f.bars) do bar:Hide() end
        f.barCount=0
    end
    local item=S.items[id]
    local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local class=get and select(6,get(id))
    f.title:SetText(S.colorName(id,name or item and item.name,item and item.quality)..(class==9 and "  /  ID "..id or ""))
    local title=S.marketTitle(S.market):upper()
    local a,overview,stamp=points(id)
    local span=overview and 23*HOUR or WEEK
    local now=S.now()
    local priceLow,priceHigh,lastListed
    local volumeMax,soldMax,sold,soldSamples,weekUnits,active,knownIntervals=1,1,0,0,0,0,0
    local recentValue,recentUnits,weekLow=0,0
    if a then
        for _,p in ipairs(a) do
            local t,ask,n,v,value=p[1],p[2],p[3],p[4],p[5]
            if v>=0 then knownIntervals=knownIntervals+1 end
            if v>0 then weekUnits=weekUnits+v;active=active+1 end
            if overview then p.price=ask>0 and ask or nil
            elseif v>0 and value and value>0 then
                p.price=value/v
                if t>now-2*DAY and stamp>=now-DAY then recentValue=recentValue+value;recentUnits=recentUnits+v end
            end
            if p.price then priceLow=math.min(priceLow or p.price,p.price);priceHigh=math.max(priceHigh or p.price,p.price) end
            volumeMax=math.max(volumeMax,n);soldMax=math.max(soldMax,v)
            if t>stamp-DAY and v>=0 then sold=sold+v;soldSamples=soldSamples+1 end
            lastListed=n
        end
        local px,py,pl,pt
        for i,p in ipairs(a) do
            local t,n,v=p[1],p[3],p[4]
            local x=83+432*(t-stamp+span)/span
            local y=p.price and (priceHigh==priceLow and 170 or 205-70*(p.price-priceLow)/(priceHigh-priceLow)) or nil
            local ly=n>=0 and 257-36*n/volumeMax or nil
            local adjacent=pt and t-pt<7200
            if y then
                if adjacent and py then line(f,px,py,x,y,"price",1.5) end
                local radius=overview and .8 or 1.45
                line(f,x-radius,y,x+radius,y,"price",2*radius)
            end
            if ly then line(f,adjacent and pl and px or x-2,adjacent and pl or ly,x,ly,"listed",1) end
            if v>0 then
                line(f,x,257,x,257-math.max(3,36*v/soldMax),"sold",2.05)
                -- Easier to hit than the bar itself, without covering a neighbour.
                if f.bars then
                    local room=3*HOUR
                    for _,k in ipairs({-2,-1,1,2}) do
                        local near=a[i+k]
                        if near and near[4]>0 then room=math.min(room,math.abs(near[1]-t)) end
                    end
                    bindBar(f,id,p,x,math.min(8,432*room/span))
                end
            end
            px,py,pl,pt=x,y,ly,t
        end
        local asks,units=S.series(id)
        if overview then
            for h=HOURS-23,HOURS do if units[h] then sold=sold+units[h];soldSamples=soldSamples+1 end end
            -- The feed itself trusts a day's sales from 18 observed hours on.
            if soldSamples<18 then soldSamples=0 end
        end
        for h=1,HOURS do if asks[h] and stamp-(HOURS-h)*HOUR>now-WEEK then weekLow=math.min(weekLow or asks[h],asks[h]) end end
    end
    local average,period
    if recentUnits>0 then average,period=math.floor(recentValue/recentUnits+.5),"48H"
    elseif item and item.average and (S.snapshotAge() or DAY+1)<=DAY then average,period=item.average,"24H" end
    f.saleHeading:SetText(period and "EST. SALE AVG · "..period or "EST. SALE AVG")
    f.metrics[1]:SetText(gold(average))
    local listed=item and item.listed or lastListed
    f.metrics[2]:SetText(listed and listed>=0 and listed or "—")
    f.metrics[3]:SetText(item and item.sold>0 and item.sold or soldSamples>0 and sold or "—")
    local live=S.live[id]
    for _,ask in ipairs({item and item.ask or 0,live and live.first or 0}) do
        if ask>0 then weekLow=math.min(weekLow or ask,ask) end
    end
    f.metrics[4]:SetText(gold(weekLow))
    if overview or not a then
        f.legend:SetText((overview and S.ink("price","Min buyout · 24h").."     " or "").."7-day sales history not loaded")
    else
        f.legend:SetText("Last 7 days     "..S.ink("price",priceHigh and "Hourly est. sale price" or "No priced sales reported").."     "..S.ink("sold","Est. sold").."     "..S.ink("listed","Listed"))
    end
    f.high:SetText(priceHigh and priceLow~=priceHigh and gold(priceHigh) or "")
    f.single:SetText(priceHigh and priceHigh==priceLow and gold(priceHigh) or "")
    f.low:SetText(priceLow and priceLow~=priceHigh and gold(priceLow) or "")
    f.volume:SetText(a and not overview and S.ink("listed","Listed "..volumeMax).."\n"..S.ink("sold","Sold "..soldMax) or "")
    local function tick(at) return overview and S.dayClock(at) or date("%b %d",at) end
    f.left:SetText(stamp and tick(stamp-span) or "")
    f.right:SetText(stamp and tick(stamp) or "")
    for day,mark in ipairs(f.days) do
        mark:SetText(stamp and not overview and date("%b %d",stamp-WEEK+day*DAY) or "")
    end
    if not a then f.footer:SetText("No price history for this item yet.")
    elseif overview then f.footer:SetText("The market service adds 7-day history to the busiest deals first.")
    else
        local totals=knownIntervals>0 and weekUnits.." est. sold in "..active.." intervals" or "Sold volume unavailable"
        f.footer:SetText("7 days    •    "..totals.."    •    "..#a.." snapshots"..(now-stamp>DAY and "   "..S.ink("warn","History only") or ""))
    end
    -- The newest sale: from the snapshot, or the last priced hour when the item is no longer listed.
    local saleTime,salePrice,saleUnits=item and item.lastSaleTime,item and item.lastSale,1
    if a and not overview then
        for i=#a,1,-1 do
            local p=a[i]
            if p.price then
                local same=saleTime and math.floor(saleTime/HOUR)==math.floor(p[1]/HOUR)
                if not saleTime or same or p[1]>saleTime then saleTime,salePrice,saleUnits=same and saleTime or p[1],math.floor(p.price+.5),p[4] end
                break
            end
        end
    end
    local snapshot=S.data[S.market].stamp
    if salePrice and saleTime then
        f.meta:SetText(title.."   •   "..(saleUnits>1 and "Latest hour avg." or "Last est. sale")..": "..gold(salePrice).." each   •   "..S.dayClock(saleTime))
    elseif overview then
        f.meta:SetText(title.."   •   No sale price reported in this snapshot   •   "..S.dayClock(stamp))
    else
        f.meta:SetText("auctionhouse.tk.gg  /  "..title.."     •     "..(snapshot and "Market snapshot "..S.dayClock(snapshot) or "No market snapshot"))
    end
    local seen=live and live.first and live.at
    f.live:SetText(seen and "Last AH scan   "..gold(live.first).."   •   "..S.dayClock(live.at,true) or "")
    local resale=seen and S.resale(item)
    local text=""
    if resale then
        local profit=S.net(resale)-live.first
        text="Est. profit: "..(profit==0 and "0g" or (profit<0 and "-" or "")..gold(math.abs(profit))).."   •   Based on "..gold(resale)
        local units=recentUnits>0 and recentUnits or item.sold
        if units<5 then text=text.."   •   Limited sales data" end
    end
    f.profit:SetText(text)
end

local function clamp(v,a,b) return math.max(a,math.min(v,b)) end
-- Left, right, bottom and top of a visible frame, in the units of the screen. Nil when it has no place yet.
local function edges(t)
    if not t or not t:IsVisible() then return end
    local x,y,w,h=t:GetRect()
    x,y,w,h=S.plain(x),S.plain(y),S.plain(w),S.plain(h)
    if not x or not y or not w or not h or w<=0 or h<=0 then return end
    local ratio=t:GetEffectiveScale()/UIParent:GetEffectiveScale()
    return x*ratio,(x+w)*ratio,y*ratio,(y+h)*ratio
end
-- For a row of our window: left of the window, smaller if it has to be. Right of it when only that side has room.
-- With no room on either side it covers the left of the window, but never the row under the cursor.
local SMALLEST=.5
local function besideWindow(size,w,h,margin,gap)
    local left,right,_,top=edges(S.window)
    local low,high=select(3,edges(owner.chartRow or owner))
    if not left or not low then return end
    local l,r=math.min(size,(left-gap-margin)/W),math.min(size,(w-margin-right-gap)/W)
    if l>=SMALLEST then return left-gap-W*l,top-H*l,l end
    if r>=SMALLEST then return right+gap,top-H*r,r end
    local below,above=low-gap-margin,h-margin-high-gap
    size=math.min(size,math.max(below,above)/H)
    if size<=0 then return end
    return margin,below>=above and low-gap-H*size or high+gap,size
end
-- For an item tooltip: beside every open one, on the side with room, or beside the cursor when there is none.
local function place(f)
    local scale=UIParent:GetEffectiveScale()
    local w,h=UIParent:GetWidth(),UIParent:GetHeight()
    local margin,gap=8,16
    local left,right,bottom,top
    local function include(t)
        local l,r,b,u=edges(t)
        if not l or r<=0 or l>=w or b>=h or u<=0 then return end
        left=math.min(left or l,l);right=math.max(right or r,r)
        bottom=math.min(bottom or b,b);top=math.max(top or u,u)
    end
    include(GameTooltip)
    include(ShoppingTooltip1);include(ShoppingTooltip2);include(ShoppingTooltip3)
    include(ItemRefTooltip);include(ItemRefShoppingTooltip1);include(ItemRefShoppingTooltip2)
    if GameTooltip and type(GameTooltip.shoppingTooltips)=="table" then
        for _,tip in ipairs(GameTooltip.shoppingTooltips) do include(tip) end
    end
    -- Window size in Settings also sizes the graph, as far as it fits.
    local size=math.min(S.scale()/100,(w-2*margin)/W,(h-2*margin)/H)
    if size<=0 then return end
    local x,y,s
    if owner~=GameTooltip then x,y,s=besideWindow(size,w,h,margin,gap) end
    if x then size=s
    elseif right then
        -- Prefer the right side, then the largest unobstructed alternative.
        local best,side=0
        local function fit(which,room,dimension)
            local fits=math.min(size,room/dimension)
            if fits>best then best,side=fits,which end
        end
        fit("right",w-margin-right-gap,W)
        if best<size*.9 then
            fit("left",left-gap-margin,W)
            fit("below",bottom-gap-margin,H)
            fit("above",h-margin-top-gap,H)
        end
        if side then
            size=best
            x=side=="right" and right+gap or side=="left" and left-gap-W*size or right-W*size
            y=side=="above" and top+gap or side=="below" and bottom-gap-H*size or top-H*size
        else
            x,y=w-margin-W*size,top-H*size
        end
    else
        local cx,cy=f.cx/scale,f.cy/scale
        x=cx+gap
        if x+W*size>w-margin and cx-gap-W*size>=margin then x=cx-gap-W*size end
        y=cy>h/2 and cy-12-H*size or cy+12
    end
    x=clamp(x,margin,w-margin-W*size)
    y=clamp(y,margin,h-margin-H*size)
    if x==f.px and y==f.py and size==f.size then return end
    f.px,f.py,f.size=x,y,size
    f:ClearAllPoints();f:SetScale(size)
    f:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",x/size,y/size)
end

-- A graph that stays in a page. Returns the function that fills it.
function S.pageChart(parent,x,y,scale)
    local f=build(parent)
    f.bars,f.barCount={},0
    f:SetScale(scale);f:SetPoint("TOPLEFT",x/scale,y/scale);f:Show()
    return function(id,name) render(f,id,name) end
end
function S.hideChart(anchor)
    if chart and (not anchor or anchor==owner) then owner,shownID=nil,nil;chart:Hide() end
end
function S.showChart(anchor,id,name)
    if not S.set or not S.set.hoverChart or not id or not S.market then return S.hideChart(anchor) end
    if owner==anchor and shownID==id and shownMarket==S.market then return end
    if not chart then
        chart=build()
        local wait=0
        -- Comparison tooltips can appear a moment after the item's own.
        chart:SetScript("OnUpdate",function(f,dt)
            wait=wait-dt
            if wait<=0 and owner then wait=.05;place(f) end
        end)
    end
    if owner~=anchor then chart.cx,chart.cy=GetCursorPosition() end
    owner,shownID,shownMarket=anchor,id,S.market
    render(chart,id,name)
    place(chart)
    chart:Show()
end
-- item(frame) returns the id and name the frame shows right now. A button in a row also gives its row.
function S.bindChart(frame,item,row)
    frame.chartRow=row
    frame:SetScript("OnEnter",function(self) S.showChart(self,item(self)) end)
    frame:SetScript("OnLeave",S.hideChart)
    frame:SetScript("OnHide",S.hideChart)
end
-- Lists scroll and refresh under a still cursor.
function S.rebindChart(frame,id,name)
    if owner==frame then S.showChart(frame,id,name) end
end

-- Item tooltips at the auction house: listings, bags and links.
-- Auction rows and bag slots know their own item, which is safer than the tooltip link.
local function source(tip)
    local o=tip.GetOwner and tip:GetOwner()
    if not o then return end
    local d=o.GetElementData and o:GetElementData()
    local k=type(d)=="table" and (d.itemKey or d.itemKeyInfo and d.itemKeyInfo.itemKey)
    if k and k.itemID then return k.itemID end
    if o.GetBagID and C_Container and C_Container.GetContainerItemID then
        local bag,slot=o:GetBagID(),o.GetSlotID and o:GetSlotID() or o:GetID()
        if type(bag)=="number" and type(slot)=="number" then return C_Container.GetContainerItemID(bag,slot) end
    end
end
local function onItem(tip)
    if tip~=GameTooltip or not S.atAH or not tip.GetItem then return end
    local _,link=tip:GetItem()
    link=S.plain(link)
    local ok,id=pcall(source,tip)
    id=ok and S.plain(id) or link and tonumber(link:match("item:(%d+)"))
    -- Only items the market sells one at a time have a history. Others get no empty graph.
    if id and S.series(id) then S.showChart(tip,id) else S.hideChart(tip) end
end
if GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnHide",S.hideChart)
    if GameTooltip:HasScript("OnTooltipCleared") then GameTooltip:HookScript("OnTooltipCleared",S.hideChart) end
    if GameTooltip:HasScript("OnTooltipSetItem") then GameTooltip:HookScript("OnTooltipSetItem",onItem)
    elseif TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,onItem)
    end
end
S.on("AUCTION_HOUSE_CLOSED",function() S.hideChart(GameTooltip) end)
