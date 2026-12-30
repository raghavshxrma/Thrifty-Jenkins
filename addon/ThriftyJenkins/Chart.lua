-- Hover graph: the last 7 days of one item. Lowest ask and sale prices, units sold and units listed, by the hour.
local _,S=...
local WHITE="Interface\\Buttons\\WHITE8x8"
local W,H,HOURS=532,344,168
local HOUR,DAY,WEEK=3600,86400,604800
local REST=.3 -- seconds
local chart,owner,shownID,shownMarket,shownName
local since,looked,drawnLive,drawnCheck
-- The auction house builds its tooltip anew several times a second, and meanwhile the tooltip is hidden or has no place. The
-- graph sits still through that: it leaves only once the tooltip stayed away for GRACE, moves only once its new place held for
-- SETTLE, and waits up to PATIENCE for a tooltip without a place before it goes beside the cursor.
local GRACE,SETTLE,PATIENCE=.1,.15,.3
local leaving -- since when the tooltip is away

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
-- Where things are, from the top left of the graph. Three small charts share one time axis, each with its own scale.
local PAD,X0,X1=16,16,460
local PRICE,SOLD,LISTED={126,212},{238,264},{284,298}
local GUTTER=X1+8 -- values of the scales, right of the charts

local function label(f,x,y,w,role,size,side)
    local t=f:CreateFontString(nil,"OVERLAY",(S.font(role,size)))
    t:SetPoint("TOPLEFT",x,-y);t:SetWidth(w);t:SetJustifyH(side or "LEFT");t:SetWordWrap(false)
    return t
end
local function rect(f,x,y,w,h,role,alpha)
    local t=f:CreateTexture(nil,"BACKGROUND")
    t:SetPoint("TOPLEFT",x,-y);t:SetSize(w,h);S.skin(t,role,alpha or 1)
    return t
end
local function round(f,layer,level)
    local t=f:CreateTexture(nil,layer,nil,level)
    local mask=f:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(t);t:AddMaskTexture(mask)
    return t
end
local function dotAt(t,x,y,size) t:ClearAllPoints();t:SetPoint("TOPLEFT",x-size/2,-(y-size/2));t:SetSize(size,size);t:Show() end
local STATS={"vs 7 day avg","Avg sale","7 day low","Est. sold / day","Listed"}
local function build(parent)
    local f=CreateFrame("Frame",nil,parent or UIParent,"BackdropTemplate")
    f:SetSize(W,H);f:EnableMouse(false)
    if not parent then f:SetFrameStrata("TOOLTIP");f:SetClampedToScreen(true) end
    f:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1})
    S.paint(function()
        local bg,edge=S.theme.panel,S.theme.line
        f:SetBackdropColor(bg[1],bg[2],bg[3],1);f:SetBackdropBorderColor(edge[1],edge[2],edge[3],1)
    end)
    rect(f,1,1,W-2,2,"accent")
    -- Which item, and what it costs now.
    f.icon=S.ui.icon(f,PAD,-14,30)
    f.title=label(f,56,14,300,"text","M");f.meta=label(f,56,32,250,"muted")
    f.ask=label(f,W-PAD-160,11,160,"text","L","RIGHT");f.askNote=label(f,W-PAD-200,32,200,"muted",nil,"RIGHT")
    rect(f,PAD,54,W-2*PAD,1,"line",.6)
    f.stats,f.heads={},{}
    for i,title in ipairs(STATS) do
        local x=PAD+(i-1)*102
        f.heads[i]=label(f,x,62,98,"muted");f.heads[i]:SetText(title)
        f.stats[i]=label(f,x,76,98,"text","M")
    end
    rect(f,PAD,97,W-2*PAD,1,"line",.6)
    -- What the marks mean.
    f.keys=CreateFrame("Frame",nil,f);f.keys:SetPoint("TOPLEFT",0,0);f.keys:SetSize(W,H)
    rect(f.keys,PAD,110,12,2,"ask")
    label(f.keys,PAD+18,106,80,"muted"):SetText("Lowest ask")
    f.keys.dot=round(f.keys,"ARTWORK");S.skin(f.keys.dot,"sale",1);dotAt(f.keys.dot,PAD+107,111,6)
    f.keys.sale=label(f.keys,PAD+115,106,100,"muted")
    for i=0,1 do rect(f.keys,PAD+216+i*8,110,5,1,"muted") end
    label(f.keys,PAD+234,106,120,"muted"):SetText("7 day average")
    f.keys.sold=label(f.keys,PAD,222,300,"muted");f.keys.listed=label(f.keys,PAD,269,200,"muted")
    rect(f.keys,X0,SOLD[2],X1-X0,1,"line")
    f.keys.soldMax=label(f.keys,GUTTER,SOLD[1]-2,W-PAD-GUTTER,"muted");f.keys.listedMax=label(f.keys,GUTTER,LISTED[1]-3,W-PAD-GUTTER,"muted")
    -- The newest price, ringed so it stands out on the line.
    f.ring,f.tip=round(f,"OVERLAY",1),round(f,"OVERLAY",2)
    S.skin(f.ring,"panel",1);S.skin(f.tip,"ask",1)
    f.none=label(f,PAD,176,W-2*PAD,"text","M","CENTER");f.noneNote=label(f,PAD,196,W-2*PAD,"muted",nil,"CENTER")
    f.left=label(f,PAD,324,250,"muted");f.right=label(f,W-PAD-250,324,250,"muted",nil,"RIGHT")
    -- Marks that depend on the item. Made when needed, then used again.
    f.pools={line={used=0},box={used=0},fade={used=0},dot={used=0},text={used=0}}
    f:Hide()
    return f
end
local MAKE={
    line=function(f) return f:CreateLine(nil,"ARTWORK") end,
    box=function(f) return f:CreateTexture(nil,"BORDER") end,
    -- Apart from the boxes, because a texture keeps its gradient: used again as a bar, it would be almost invisible.
    fade=function(f) return f:CreateTexture(nil,"BORDER") end,
    dot=function(f) return round(f,"OVERLAY",0) end,
    text=function(f) return label(f,0,0,60,"muted") end,
}
local function take(f,kind)
    local p=f.pools[kind]
    p.used=p.used+1
    local m=p[p.used]
    if not m then m=MAKE[kind](f);p[p.used]=m end
    m:Show()
    return m
end
local function line(f,x,y,x2,y2,role,width)
    local l,c=take(f,"line"),S.theme[role]
    l:SetStartPoint("TOPLEFT",f,x,-y);l:SetEndPoint("TOPLEFT",f,x2,-y2)
    l:SetColorTexture(c[1],c[2],c[3],1);l:SetThickness(width)
end
local function box(f,x,y,w,h,role,alpha,kind)
    local t,c=take(f,kind or "box"),S.theme[role]
    t:ClearAllPoints();t:SetPoint("TOPLEFT",x,-y);t:SetSize(w,h)
    t:SetColorTexture(c[1],c[2],c[3],alpha)
    return t
end
local function write(f,x,y,w,str,side)
    local t=take(f,"text")
    t:ClearAllPoints();t:SetPoint("TOPLEFT",x,-y);t:SetWidth(w);t:SetJustifyH(side or "LEFT");t:SetText(str)
end
-- Fades from the line down to nothing. The strip under a high price starts stronger, so neighbours match.
local function fade(f,x,y,w,bottom,tall,role)
    if bottom-y<1 or w<=0 then return end
    local top=.03+.25*(bottom-y)/tall
    local t,c=box(f,x,y,w,bottom-y,role,top/2,"fade"),S.theme[role]
    if CreateColor and t.SetGradient then
        t:SetColorTexture(1,1,1,1)
        t:SetGradient("VERTICAL",CreateColor(c[1],c[2],c[3],.03),CreateColor(c[1],c[2],c[3],top))
    end
end
-- Draws list {time,value} as a line. Hours that are unknown leave a gap, and a price that stays the same is one piece.
local function trace(f,list,x,y,role,width,bottom,tall)
    local piece
    local function flush()
        if not piece then return end
        local x1,y1,x2,y2=piece[1],piece[2],piece[3],piece[4]
        line(f,x1,y1,x2,y2,role,width)
        if bottom then fade(f,x1,(y1+y2)/2,x2-x1,bottom,tall,role) end
        piece=nil
    end
    local pt,px,py
    for i,p in ipairs(list) do
        local cx,cy=x(p[1]),y(p[2])
        local joined=pt and p[1]-pt<2*HOUR
        if joined then
            if piece and piece[2]==piece[4] and piece[4]==cy then piece[3]=cx
            else flush();piece={px,py,cx,cy} end
        else
            flush()
            local after=list[i+1]
            -- A single known hour is a short dash.
            if not after or after[1]-p[1]>=2*HOUR then line(f,cx-1.5,cy,cx+1.5,cy,role,width) end
        end
        pt,px,py=p[1],cx,cy
    end
    flush()
end
-- Round numbers to put on the price scale: the lowest, the highest and the step between them.
local function scale(low,high)
    if high-low<high*.02 then low,high=low*.9,high*1.1 end
    local rough=(high-low)/3
    local power=10^math.floor(math.log10(rough))
    local step=10*power
    for _,m in ipairs({1,2,2.5,5}) do if m*power>=rough then step=m*power;break end end
    return math.floor(low/step)*step,math.ceil(high/step)*step,step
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
    bar:ClearAllPoints();bar:SetPoint("TOPLEFT",x-width/2,-SOLD[1]+4);bar:SetSize(width,SOLD[2]-SOLD[1]+4);bar:Show()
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

local function ago(at)
    local s=math.max(0,math.floor(S.now()-at))
    if s<10 then return "just now" end
    if s<60 then return s.."s ago" end
    return s<HOUR and math.floor(s/60).."m ago" or s<2*DAY and math.floor(s/HOUR).."h ago" or math.floor(s/DAY).."d ago"
end
-- The time axis: a line at every midnight with the day between them, or every 6 hours for the 24 hour view.
local function days(f,x,first,last,overview)
    local d=date("*t",last)
    local at=last-d.hour*HOUR-d.min*60-d.sec
    if overview then
        at=at+math.floor(d.hour/6)*6*HOUR
        while at>first do
            local cx=x(at)
            box(f,cx,PRICE[1],1,LISTED[2]-PRICE[1],"line",.35)
            if cx>X0+24 and cx<X1-24 then write(f,cx-30,304,60,S.clock(at),"CENTER") end
            at=at-6*HOUR
        end
        return
    end
    local right=X1
    while true do
        local cx=math.max(X0,x(at))
        if at>first then box(f,cx,PRICE[1],1,LISTED[2]-PRICE[1],"line",.35) end
        -- Half a day at either end has room for its name only when it is wide enough.
        if right-cx>=38 then write(f,(cx+right)/2-30,304,60,(date("%a %d",at+HOUR):gsub(" 0"," ")),"CENTER") end
        if at<=first then return end
        right,at=cx,at-DAY
    end
end

local function render(f,id,name)
    for _,p in pairs(f.pools) do
        for i=1,p.used do p[i]:Hide() end
        p.used=0
    end
    if f.bars then
        for _,bar in ipairs(f.bars) do bar:Hide() end
        f.barCount=0
    end
    local now,item,live=S.now(),S.items[id],S.live[id]
    local a,overview,stamp=points(id)
    local asks,units=S.series(id)
    local span=overview and 23*HOUR or WEEK
    -- A price checked just now continues the line after the last hour that was downloaded.
    local last=stamp and math.max(stamp,live and live.at or 0)
    if last and last>stamp+DAY then last=stamp end
    local first=last and last-span
    local function x(t) return X0+(X1-X0)*(t-first)/(last-first) end

    -- Numbers -----------------------------------------------------------------
    local soldMax,listedMax,weekUnits,known,lastListed=0,0,0,0
    local daySold,dayHours,recentValue,recentUnits=0,0,0,0
    local prices,sales,counts={},{},{}
    for _,p in ipairs(a or {}) do
        local t,n,v,value=p[1],p[3],p[4],p[5]
        if v>=0 then
            known,weekUnits,soldMax=known+1,weekUnits+v,math.max(soldMax,v)
            if t>stamp-DAY then daySold,dayHours=daySold+v,dayHours+1 end
        end
        if not overview and v>0 and value and value>0 then
            p.price=value/v
            sales[#sales+1]={t,p.price,v,value}
            if t>now-2*DAY and stamp>=now-DAY then recentValue,recentUnits=recentValue+value,recentUnits+v end
        end
        if n>=0 then counts[#counts+1]={t,n};listedMax,lastListed=math.max(listedMax,n),n end
    end
    local total,hours,weekLow=0,0
    for h=1,stamp and HOURS or 0 do
        local t=stamp-(HOURS-h)*HOUR
        if asks[h] then
            if t>now-WEEK then weekLow=math.min(weekLow or asks[h],asks[h]) end
            total,hours=total+asks[h],hours+1
            if t>=first then prices[#prices+1]={t,asks[h]} end
        end
        if overview and h>HOURS-24 and units[h] then daySold,dayHours=daySold+units[h],dayHours+1 end
    end
    -- The feed itself trusts a day's sales from 18 observed hours on.
    if overview and dayHours<18 then dayHours=0 end
    local ask=live and live.first or item and item.ask
    if live and live.first and last and last>stamp then prices[#prices+1]={last,live.first} end
    for _,n in ipairs({item and item.ask or 0,live and live.first or 0}) do if n>0 then weekLow=math.min(weekLow or n,n) end end
    local average=item and item.avg7 or hours>0 and total/hours or nil

    -- Header ------------------------------------------------------------------
    f.icon.item(id)
    f.title:SetText(S.colorName(id,name or item and item.name,item and item.quality))
    local snapshot=S.data[S.market].stamp
    f.meta:SetText(S.marketTitle(S.market).."  •  "..S.ink(now-snapshot>DAY and "warn" or "muted","Prices from "..ago(snapshot)))
    f.ask:SetText(ask and gold(ask) or "Not listed")
    f.askNote:SetText(S.checking==id and "Checking the live price..." or live and live.first and S.ink("good","Live").." lowest ask, "..ago(live.at)
        or ask and "Lowest ask, "..ago(snapshot) or "In the latest prices")
    local off=ask and average and math.floor((ask/average-1)*100+.5)
    f.stats[1]:SetText(not off and "—" or off==0 and "Same" or off<0 and S.ink("good",(-off).."% below") or off.."% above")
    local sale,period
    if recentUnits>0 then sale,period=math.floor(recentValue/recentUnits+.5),"48h"
    elseif item and item.average and now-snapshot<=DAY then sale,period=item.average,"24h" end
    f.heads[2]:SetText(period and STATS[2].." ("..period..")" or STATS[2]);f.stats[2]:SetText(gold(sale))
    f.stats[3]:SetText(gold(weekLow))
    f.stats[4]:SetText(item and item.sold>0 and item.sold or dayHours>0 and daySold or "—")
    f.stats[5]:SetText(item and item.listed or lastListed or "—")

    -- Charts --------------------------------------------------------------------
    local shown=#prices>0 or #sales>0
    f.keys:SetShown(shown);f.ring:SetShown(false);f.tip:SetShown(false)
    f.none:SetText(shown and "" or "No price history for this item yet.")
    f.noneNote:SetText(shown and "" or "The service downloads it for the busiest items first.")
    if shown then
        days(f,x,first,last,overview)
        -- Many sales are averaged per 3 hours, or their dots would run together.
        local dots=sales
        if #sales>56 then
            local bins,order={},{}
            for _,s in ipairs(sales) do
                local k=math.floor((last-s[1])/(3*HOUR))
                if not bins[k] then bins[k]={0,0,0,0};order[#order+1]=bins[k] end
                local b=bins[k]
                b[1],b[3],b[4]=b[1]+s[1]*s[3],b[3]+s[3],b[4]+s[4]
            end
            for _,b in ipairs(order) do b[1],b[2]=b[1]/b[3],b[4]/b[3] end
            dots=order
        end
        -- A few silly listings must not flatten everything else: the highest 3 in 100 may be cut off at the top.
        local all={}
        for _,p in ipairs(prices) do all[#all+1]=p[2] end
        for _,s in ipairs(dots) do all[#all+1]=s[2] end
        table.sort(all)
        local newest=prices[#prices]
        local least,most=all[1],math.max(math.min(all[#all],all[math.ceil(#all*.97)]*1.05),newest and newest[2] or 0)
        local low,high,step=scale(least,most)
        local top,bottom=PRICE[1],PRICE[2]
        local function y(v) return bottom-(bottom-top)*(math.min(v,high)-low)/(high-low) end
        for i=0,math.floor((high-low)/step+.5) do
            local v=low+i*step
            box(f,X0,y(v),X1-X0,1,"line",.5)
            write(f,GUTTER,y(v)-5,W-PAD-GUTTER,v>0 and gold(math.floor(v+.5)) or "0")
        end
        if average and not overview and average>=low and average<=high then
            for at=X0,X1-6,12 do box(f,at,y(average),6,1,"muted",.8) end
        end
        trace(f,prices,x,y,"ask",2,bottom,bottom-top)
        for _,s in ipairs(dots) do
            local d,c=take(f,"dot"),S.theme.sale
            d:SetColorTexture(c[1],c[2],c[3],.95);dotAt(d,x(s[1]),y(s[2]),6)
        end
        if newest and last-newest[1]<2*HOUR then dotAt(f.ring,x(newest[1]),y(newest[2]),11);dotAt(f.tip,x(newest[1]),y(newest[2]),7) end
        f.keys.sale:SetText(dots==sales and "Est. sale price" or "Est. sale, per 3h")
        f.keys.sold:SetText(overview and "7 days of sales are not downloaded yet" or "Est. sold per hour")
        f.keys.listed:SetText(overview and "" or "Listed")
        f.keys.soldMax:SetText(soldMax>0 and "max "..soldMax or "");f.keys.listedMax:SetText(listedMax>0 and "max "..listedMax or "")
        for i,p in ipairs(a) do
            local v=p[4]
            if v>0 then
                local cx,tall=x(p[1]),math.max(3,(SOLD[2]-SOLD[1])*v/soldMax)
                box(f,cx-1,SOLD[2]-tall,2,tall,"sale",1)
                -- Easier to hit than the bar itself, without covering a neighbour.
                if f.bars then
                    local room=3*HOUR
                    for _,k in ipairs({-2,-1,1,2}) do
                        local near=a[i+k]
                        if near and near[4]>0 then room=math.min(room,math.abs(near[1]-p[1])) end
                    end
                    bindBar(f,id,p,cx,math.min(8,(X1-X0)*room/span))
                end
            end
        end
        if listedMax>0 then
            trace(f,counts,x,function(n) return LISTED[2]-(LISTED[2]-LISTED[1])*n/listedMax end,"listed",1)
        end
    end

    -- The newest sale: from the snapshot, or the last priced hour when the item is no longer listed. ---
    local saleTime,salePrice=item and item.lastSaleTime,item and item.lastSale
    local latest=sales[#sales]
    if latest and (not saleTime or latest[1]>saleTime) then saleTime,salePrice=latest[1],math.floor(latest[2]+.5) end
    -- Silver does not matter in a large amount, and the line is short.
    local function short(n) return gold(n>=1000000 and math.floor(n/10000+.5)*10000 or n) end
    local counted=not overview and known>0
    f.left:SetText((counted and weekUnits.." sold in 7 days" or "")
        ..(salePrice and saleTime and (counted and ", last " or "Last sale ").."at "..short(salePrice)..", "..ago(saleTime) or ""))
    local row=item and S.row(item)
    local function gain(title,n) return n and title.." "..S.ink(n>=0 and "good" or "bad",(n>0 and "+" or n<0 and "-" or "")..(n==0 and "0g" or short(math.abs(n)))) or "" end
    f.right:SetText(row and row.resale and gain("Profit at ask",S.net(row.resale)-row.ask).."   "..gain("at offer",row.profit) or "")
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
-- Returns x, y and size, and true unless this is only a guess because what it belongs to has no place right now.
local function target(f)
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
    local sure=edges(owner)~=nil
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
    return clamp(x,margin,w-margin-W*size),clamp(y,margin,h-margin-H*size),size,sure
end
-- f.fresh is when it got another item, until it has a place for that one.
local function place(f)
    local x,y,size,sure=target(f)
    if not x then return end
    local now=GetTime()
    local function near(a,b,c) return a and math.abs(a-x)<1 and math.abs(b-y)<1 and math.abs(c-size)<.005 end
    if f.fresh then
        if not sure and owner==GameTooltip and now-f.fresh<PATIENCE then return end
    else
        if not sure or near(f.px,f.py,f.size) then f.nx=nil;return end
        if not near(f.nx,f.ny,f.nsize) then f.nx,f.ny,f.nsize,f.nextAt=x,y,size,now;return end
        if now-f.nextAt<SETTLE then return end
    end
    f.fresh,f.nx=nil,nil
    f:SetAlpha(1)
    if near(f.px,f.py,f.size) then return end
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
    if chart and (not anchor or anchor==owner) then owner,shownID,leaving=nil,nil,nil;chart:Hide() end
end
local function tooltipGone() if owner==GameTooltip then leaving=leaving or GetTime() end end
local function draw()
    drawnLive,drawnCheck=S.live[shownID],S.checking
    render(chart,shownID,shownName)
end
-- Every hover over an item of our own window asks the auction house for its price now, once the mouse rests on it.
-- Whatever changes the price meanwhile, also a scan, shows at once.
S.onTick(function(now)
    if not owner or shownMarket~=S.market then return end
    if drawnLive~=S.live[shownID] or drawnCheck~=S.checking then draw() end
    if not looked and owner~=GameTooltip and now-since>=REST then looked=S.checkPrice(shownID) end
end)
function S.showChart(anchor,id,name)
    if not S.set or not S.set.hoverChart or not id or not S.market then return S.hideChart(anchor) end
    leaving=nil
    if owner==anchor and shownID==id and shownMarket==S.market then return end
    if not chart then
        chart=build()
        -- Comparison tooltips can appear a moment after the item's own.
        chart:SetScript("OnUpdate",function(f,dt)
            if leaving and GetTime()-leaving>=GRACE then return S.hideChart() end
            f.wait=f.wait-dt
            if f.wait<=0 and owner then f.wait=.05;place(f) end
        end)
    end
    if owner~=anchor then chart.cx,chart.cy=GetCursorPosition() end
    owner,shownID,shownMarket,shownName=anchor,id,S.market,name
    since,looked=GetTime(),false
    draw()
    chart.fresh,chart.wait=GetTime(),0
    -- A tooltip is still being built here, so its graph gets a place with the next frame. Until then it stays unseen, or where
    -- it was for the item before.
    if anchor~=GameTooltip then place(chart) elseif not chart:IsShown() then chart:SetAlpha(0) end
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
    if id and S.series(id) then S.showChart(tip,id) else tooltipGone() end
end
if GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnHide",tooltipGone)
    if GameTooltip:HasScript("OnTooltipCleared") then GameTooltip:HookScript("OnTooltipCleared",tooltipGone) end
    if GameTooltip:HasScript("OnTooltipSetItem") then GameTooltip:HookScript("OnTooltipSetItem",onItem)
    elseif TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,onItem)
    end
end
S.on("AUCTION_HOUSE_CLOSED",function() S.hideChart(GameTooltip) end)
