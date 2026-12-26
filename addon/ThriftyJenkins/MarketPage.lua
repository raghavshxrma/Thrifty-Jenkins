-- Market page: the original addon's market snapshot of one item. The 7 day graph beside its listings or its sales.
local _,S=...
local HOUR,WEEK=3600,604800
local ROWS=15

local function price(n) return n and n>0 and S.money(n) or "--" end
local function when(at) return S.dayClock(at) end

-- Listings and sales from the item's own page, or nil until the service has downloaded it.
-- book is {price,units,...} cheapest first, trades is {time,price,units,...} newest first.
function S.itemPage(id)
    local d=S.market and S.data[S.market]
    if not d or not d.book then return end
    local _,at=d.book:find("\n"..id.."|",1,true)
    if not at then return end
    local stamp,more,book,trades=d.book:match("^(%d+)|(%d+)|([%d,]*)|([%d,]*)",at+1)
    if not stamp then return end
    local function numbers(str) local v={};for n in str:gmatch("%d+") do v[#v+1]=tonumber(n) end return v end
    return {stamp=tonumber(stamp),more=tonumber(more),book=numbers(book),trades=numbers(trades)}
end

-- Rows for the two tables: asks {price,units,running total}, sales {price,units,when,time=}.
-- Listing prices and estimated sale prices are never mixed. averaged means the sales are hourly averages.
function S.marketRows(id)
    local item,page,now=S.items[id],S.itemPage(id),S.now()
    local asks,sales,total,latest={},{},0,0
    for i=1,page and #page.book or 0,2 do
        total=total+page.book[i+1]
        asks[#asks+1]={price(page.book[i]),page.book[i+1],total}
    end
    local tiers=#asks>0
    if not tiers and item then
        for _,ask in ipairs({item.ask,item.ask2 or 0}) do if ask>0 then asks[#asks+1]={price(ask),"--","--"} end end
    end
    local trades=page and page.trades or {}
    for i=1,#trades,3 do
        local t=trades[i]
        if t>now-WEEK then sales[#sales+1]={price(trades[i+1]),trades[i+2],when(t),time=t,order=i};latest=math.max(latest,t) end
    end
    local averaged=false
    if #sales==0 then
        local hours,overview=S.chartPoints(id)
        for i,p in ipairs(not overview and hours or {}) do
            local sold,value=p[4],p[5]
            if sold>0 and value and value>0 and p[1]>now-WEEK then
                sales[#sales+1]={price(math.floor(value/sold+.5)),sold,when(p[1]),time=p[1],order=i}
                averaged=true
            end
        end
    end
    -- The snapshot itself may know a newer sale than the item's page.
    local last=item and item.lastSaleTime
    if not averaged and last and item.lastSale and last>latest and last>now-WEEK then
        sales[#sales+1]={price(item.lastSale),"--",when(last),time=last,order=0}
    end
    table.sort(sales,function(a,b) if a.time~=b.time then return a.time>b.time end return a.order<b.order end)
    return asks,sales,averaged,tiers and page or nil
end

-- Covers the window it belongs to. Returns the function that opens it for an item.
function S.buildMarketPage(parent,top)
    local ui=S.ui
    local text,para,button,color=ui.text,ui.para,ui.button,ui.color
    local p=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    p:SetPoint("TOPLEFT",0,top);p:SetSize(ui.W,ui.H);p:SetFrameStrata("DIALOG");p:EnableMouse(true)
    ui.backdrop(p,"bg","accent",true)
    p:Hide()
    -- Leaving the tab or closing the window also closes the page.
    p:SetScript("OnHide",function() p:Hide() end)
    local icon=ui.icon(p,14,-10,24)
    local title=text(p,46,-15,780,"","text","M")
    button(p,846,-10,100,"Close",function() p:Hide() end)
    local graph=S.pageChart(p,14,-46,1.2)

    local X=665
    local id,sold,offset
    local asks,sales,averaged,page
    local update
    local function pick(on) sold,offset=on,0;update() end
    local tabs=ui.segments(p,X,-46,{{"Sold",138},{"Listings",138}},function(i) pick(i==1) end)
    local stamp=text(p,X,-80,280,"","muted")
    local card=ui.panel(p,X,-98,281,338)
    ui.rect(card,1,-1,279,20,"raised","BORDER")
    local at,widths={10,104,154},{84,44,118}
    local heads,cells={},{}
    for col=1,3 do heads[col]=text(card,at[col],-6,widths[col],"","muted",nil,"RIGHT") end
    for i=1,ROWS do
        cells[i]={}
        for col=1,3 do cells[i][col]=text(card,at[col],-28-(i-1)*20.5,widths[col],"",nil,nil,"RIGHT") end
    end
    local summary=para(p,X,-444,280,42,"","muted")
    local pages=text(p,X,-496,280,"","muted")
    local details=text(p,16,-484,630,"","text","M")
    local note=para(p,16,-508,630,42,"","muted")
    local function move(step)
        local last=math.max(0,math.ceil(#(sold and sales or asks)/ROWS)-1)*ROWS
        offset=math.max(0,math.min(last,offset+step*ROWS))
        update()
    end
    local back=button(p,X,-516,138,"Previous",function() move(-1) end)
    local forward=button(p,X+142,-516,138,"Next",function() move(1) end)
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel",function(_,d) move(d>0 and -1 or 1) end)

    function update()
        local rows=sold and sales or asks
        tabs.set(sold and 1 or 2)
        heads[1]:SetText(sold and (averaged and "Avg. per unit" or "Est. sold each") or "Unit price")
        heads[2]:SetText("Units")
        heads[3]:SetText(sold and "When (local)" or "Total units")
        local listed=page and "Listing snapshot  /  "..when(page.stamp)
        if page and S.now()-page.stamp>6*HOUR then listed=color("warn",listed) end
        stamp:SetText(sold and (averaged and "Hourly averages  /  Last 7 days" or "Estimated sales  /  Last 7 days")
            or listed or "Top asks only  /  Quantities unavailable")
        for i,c in ipairs(cells) do
            local row=rows[i+offset]
            for col=1,3 do c[col]:SetText(row and row[col] or "") end
        end
        if #rows==0 then cells[1][3]:SetText(sold and "No priced sales" or "No listings") end
        back:SetEnabled(offset>0);forward:SetEnabled(offset+ROWS<#rows)
        pages:SetText(#rows.." rows  /  Page "..(offset/ROWS+1).." of "..math.max(1,math.ceil(#rows/ROWS)))
        summary:SetText(sold and (averaged and "Estimated hourly averages. Separate prices are not downloaded yet." or "Newest first. Sales are estimated. A missing quantity appears as --.")
            or "Asks are prices sellers listed. Select Sold to see estimated sale prices."..(page and page.more>0 and " "..page.more.." higher prices are not shown." or ""))
    end
    return function(c)
        id=c.id
        asks,sales,averaged,page=S.marketRows(id)
        S.hideChart();GameTooltip:Hide()
        icon.item(id)
        title:SetText(S.colorName(id,c.item.name,c.item.quality)..color("muted","    Market snapshot  /  "..S.marketTitle(S.market)))
        local latest=sales[1]
        local several=latest and sales[2] and sales[2].time==latest.time
        details:SetText("Lowest ask   "..color("price",price(c.item.ask)).."        "
            ..(averaged and "Latest hourly avg." or several and "Latest price group" or "Latest est. sale").."   "
            ..color("sold",latest and latest[1].." each   "..latest[3] or "--"))
        note:SetText(S.itemPage(id) and "Hover over the sales bars for prices and units."
            or color("warn","Listings and separate sale prices are not downloaded yet.").." The market service adds them for the busiest deals first. Click Reload prices later.")
        pick(true)
        p:Show()
        graph(id,c.item.name)
    end
end
