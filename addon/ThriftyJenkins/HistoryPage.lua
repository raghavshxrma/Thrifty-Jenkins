-- History page: totals, profit per day and best items, and the ledger with everything you bought, listed and sold.
local _,S=...
local U=S.ui
local text,panel,button,color,profit,W=U.text,U.panel,U.button,U.color,U.profit,U.W
local WAY="Sales appear when you open your mailbox or trade an item for gold."
local KINDS={sold="Sold",bought="Bought",listed="Listed",expired="Expired",cancelled="Cancelled"}

local function span(seconds)
    if seconds<3600 then return math.max(1,math.floor(seconds/60)).."m" end
    if seconds<86400 then return math.floor(seconds/3600).."h" end
    return string.format("%.1fd",seconds/86400)
end
local function percent(n,of) return of>0 and math.floor(100*n/of+.5).."%" or "--" end
local function count(n,word) return n.." "..word..(n==1 and "" or "s") end
local function note(e)
    if e.trade then return "Traded"..(e.to and " to "..S.shortName(e.to) or "") end
    if e.kind=="sold" then return e.cost and "Cut "..S.money(e.cut) or "No purchase recorded" end
    if e.kind=="listed" then return S.money(e.price)..(e.qty>1 and " each" or "") end
    if e.kind~="bought" then return e.loss and "Deposit lost" or "" end
    local left=S.lotLeft(e.lot)
    local state=e.lot.gone and "not in stock" or left==0 and "sold" or left<e.qty and left.." left" or "in stock"
    return (e.from and S.shortName(e.from)..", " or "")..state
end
-- How a sale was made: by the auction house, or straight to a player in a trade.
local function viaText(e)
    if not e.trade then return "Auction house" end
    return e.to and "Buyer: "..S.shortName(e.to) or "Buyer"
end
-- For lists of entries
local function itemKey(e) return (e.id and S.itemName(e.id,e.name) or e.name):lower() end
local function itemText(e) return e.id and S.colorName(e.id,e.name) or e.name end
local function item(e) return e.id,e.name end
local function profitText(e) local gain=S.gain(e);return gain and profit(gain) or "--" end
local function heldText(e) return e.bought and span(math.max(0,e.at-e.bought)) or "--" end

-- Which part of the page is open, "History" or "Ledger", like the menu of the tab names it.
S.historyView="History"
local all,filter=false,nil -- every character, and the picked tab of the ledger
local function showLedger(kind) filter=kind;S.show("History","Ledger") end

-- History: how much you earned, at a glance.
local GAP=8
local LEFT,SIDE=616,316 -- widths of the two columns
local RANGES={{"7 days",54,7},{"14 days",58,14},{"30 days",58,30}}
-- A round amount for the lines of the graph, so that about three of them fit.
local function roundStep(range)
    local least=range/3
    local ten=10^math.floor(math.log(least)/math.log(10))
    for _,n in ipairs({1,2,5}) do if n*ten>=least then return n*ten end end
    return 10*ten
end
-- A line about an item in a card: hover for its graph.
local function itemRow(card,x,y,w,h,size)
    local r=CreateFrame("Button",nil,card)
    r:SetPoint("TOPLEFT",x,y);r:SetSize(w,h)
    local hi=r:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.07)
    r.icon=U.icon(r,8,-math.floor((h-size)/2),size)
    S.bindChart(r,function() return r.id,r.label end)
    function r.set(id,name)
        r.id,r.label=id,name
        r:SetShown(name~=nil)
        if not name then return end
        r.icon.item(id);S.rebindChart(r,id,name)
        r.name:SetText(id and S.colorName(id,name) or name)
    end
    return r
end
local function buildOverview(p)
    local h
    -- Totals
    local cards={}
    for i,c in ipairs({
        {"Today","Profit on flips sold today, after the 5% cut and lost deposits."},
        {"Last 7 days","Profit on flips over the last 7 days, today included."},
        {"Total profit","Every recorded flip. Sales without a recorded purchase are not counted."},
        {"Return","Total profit divided by what you paid for the copies that sold."},
        {"Win rate","The share of sold copies that made a profit."}}) do
        local f=panel(p,10+math.floor((i-1)*(181.6+GAP)),-10,181,78)
        f:EnableMouse(true)
        U.hint(f,c[1],function() return {c[2]} end)
        text(f,11,-11,160,c[1],"muted")
        cards[i]={value=text(f,11,-28,166,"","text","XL"),sub=text(f,11,-58,166,"","muted")}
    end
    local function card(i,value,sub) cards[i].value:SetText(value);cards[i].sub:SetText(sub) end

    -- Profit per day
    local MID,TALL=-96,208
    local plot=panel(p,10,MID,LEFT,TALL)
    local X,WIDE,TOP,HIGH=56,548,-60,116 -- the area of the bars
    local days=14
    local opened -- the day whose flips are listed below the graph
    local function key(d) return date("%Y%m%d",d.at) end
    text(plot,12,-12,200,"Profit per day","text","M")
    local about=text(plot,12,-31,340,"","muted")
    local ranges=U.segments(plot,LEFT-12-178,-10,RANGES,function(i) days=RANGES[i][3];S.refresh() end,20)
    local grid={}
    for i=1,7 do
        local line=plot:CreateTexture(nil,"BORDER");S.skin(line,"line",.55)
        grid[i]={line=line,label=text(plot,4,0,X-12,"","muted",nil,"RIGHT")}
    end
    local zero=plot:CreateTexture(nil,"ARTWORK",nil,1);S.skin(zero,"muted",.7)
    local bars={}
    for i=1,S.DAYS do
        local f=CreateFrame("Button",nil,plot)
        local hi=f:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.06)
        local pick=f:CreateTexture(nil,"BACKGROUND");pick:SetAllPoints();S.skin(pick,"accent",.16)
        f:SetScript("OnClick",function() local day=key(h.days[i]);opened=opened~=day and day or nil;S.refresh() end)
        U.hint(f,function() return date("%A, %b %d",h.days[i].at) end,function()
            local d=h.days[i]
            return {"Profit "..(d.profit>0 and "+" or "")..S.money(d.profit),count(d.sold,"flip").." sold",
                opened==key(d) and "Click to close the list." or d.sold>0 and "Click to see what you sold." or nil}
        end)
        bars[i]={area=f,pick=pick,bar=plot:CreateTexture(nil,"ARTWORK"),label=text(plot,0,0,60,"","muted",nil,"CENTER")}
    end
    local function chart()
        local first=S.DAYS-days+1
        local high,low,sum,best=0,0,0,nil
        for i=first,S.DAYS do
            local d=h.days[i]
            if d.profit>high then high,best=d.profit,d end
            low,sum=math.min(low,d.profit),sum+d.profit
        end
        local any=high>low
        local step=any and roundStep(high-low) or 1
        local floor=math.floor(low/step)
        local lines=math.max(1,math.ceil(high/step)-floor)
        local function at(v) return TOP-HIGH+HIGH*(v/step-floor)/lines end
        for i,g in ipairs(grid) do
            local on=any and i<=lines+1
            g.line:SetShown(on);g.label:SetShown(on)
            if on then
                local v=(floor+i-1)*step
                g.line:ClearAllPoints();g.line:SetPoint("TOPLEFT",X,at(v));g.line:SetSize(WIDE,1)
                g.label:ClearAllPoints();g.label:SetPoint("TOPLEFT",4,at(v)+5);g.label:SetText(v==0 and "0g" or S.money(v))
            end
        end
        zero:ClearAllPoints();zero:SetPoint("TOPLEFT",X,at(0));zero:SetSize(WIDE,1)
        local wide=WIDE/days
        local thick=math.floor(math.min(34,wide*.68))
        for i,b in ipairs(bars) do
            local d,on=h.days[i],i>=first
            local x=X+(i-first)*wide
            b.area:SetShown(on);b.bar:SetShown(on and d.profit~=0);b.pick:SetShown(opened==key(d))
            -- With many days only every fifth has a name, counted back from today.
            b.label:SetShown(on and (days<=14 or (S.DAYS-i)%5==0))
            if on then
                b.area:ClearAllPoints();b.area:SetPoint("TOPLEFT",x,TOP+6);b.area:SetSize(wide,HIGH+30)
                local tall=math.max(2,math.abs(at(d.profit)-at(0)))
                b.bar:ClearAllPoints();b.bar:SetPoint("TOPLEFT",x+(wide-thick)/2,d.profit>0 and at(0)+tall or at(0)-1);b.bar:SetSize(thick,tall)
                local c=S.theme[d.profit>0 and "good" or "bad"]
                b.bar:SetColorTexture(c[1],c[2],c[3],1)
                b.label:ClearAllPoints();b.label:SetPoint("TOPLEFT",x+wide/2-30,TOP-HIGH-9)
                b.label:SetText(i==S.DAYS and color("text","Today") or date(days<=14 and "%a" or "%b %d",d.at))
            end
        end
        for i,r in ipairs(RANGES) do if r[3]==days then ranges.set(i) end end
        about:SetText(any and (best and "Best day "..profit(best.profit).."  •  " or "").."Average "..profit(math.floor(sum/days)).." a day" or "No sales in this time")
    end

    -- Highlights
    local facts=panel(p,10+LEFT+GAP,MID,SIDE,TALL)
    text(facts,12,-12,200,"Highlights","text","M")
    local function highlight(y,title)
        local r=itemRow(facts,4,y,SIDE-8,38,26)
        r.name=text(r,42,-6,172,"")
        text(r,42,-21,172,title,"muted")
        r.value=text(r,SIDE-8-98,-13,90,"","text",nil,"RIGHT")
        return r
    end
    local bestFlip,bestItem=highlight(-34,"Best flip"),highlight(-74,"Best item")
    local nothing=U.para(facts,12,-40,SIDE-24,30,"Your best flips appear here once something sold.","muted")
    U.rect(facts,12,-119,SIDE-24,1,"line")
    local details={}
    for i,name in ipairs({"Average time to sell","Auction house cut","Lost deposits"}) do
        text(facts,12,-108-i*23,160,name,"muted")
        details[i]=text(facts,172,-108-i*23,SIDE-184,"","text",nil,"RIGHT")
    end

    -- Below: the items that earned the most, and the last sales. Each leads to its full list in the ledger.
    local LOW,ROWS,EACH=-312,5,30
    local function lower(x,w,title,kind,without)
        local f=panel(p,x,LOW,w,204)
        text(f,12,-12,200,title,"text","M")
        button(f,w-68,-7,62,"See all",function() showLedger(kind) end,"ghost",22)
        return f,U.para(f,12,-46,w-24,30,without,"muted")
    end
    local items,noItems=lower(10,LEFT,"Top items","items","The items that earn you the most appear here.")
    local sold,noSold=lower(10+LEFT+GAP,SIDE,"Recent sales","sold",WAY)
    local ranked,recent={},{}
    local BAR,LONG=304,200
    for i=1,ROWS do
        local y=-42-(i-1)*EACH
        local r=itemRow(items,4,y,LEFT-8,EACH-1,20)
        r.name=text(r,38,-9,190,"")
        r.sold=text(r,232,-9,60,"","muted",nil,"RIGHT")
        U.rect(r,BAR,-11,LONG,8,"raised","BACKGROUND")
        r.bar=U.rect(r,BAR,-11,1,8,"good")
        r.value=text(r,LEFT-8-98,-9,90,"","text",nil,"RIGHT")
        ranked[i]=r
        r=itemRow(sold,4,y,SIDE-8,EACH-1,20)
        r.name=text(r,38,-9,138,"")
        r.ago=text(r,178,-9,44,"","muted",nil,"RIGHT")
        r.value=text(r,SIDE-8-82,-9,74,"","text",nil,"RIGHT")
        recent[i]=r
    end

    -- In their place: the flips of the day you clicked in the graph.
    local WHOLE=LEFT+GAP+SIDE
    local daily=panel(p,10,LOW,WHOLE,204)
    local dayName=text(daily,12,-12,200,"","text","M")
    local daySum=text(daily,212,-14,WHOLE-212-80,"","muted")
    button(daily,WHOLE-68,-7,62,"Close",function() opened=nil;S.refresh() end,"ghost",22)
    local flips=U.list(daily,0,-38,166,{{"Item",236,itemKey,icon=true},
        {"Sold via",170,viaText,"Auction house, or the player you traded it to.",indent=8},{"Qty",40,function(e) return e.qty end,right=true},
        {"Paid",95,function(e) return e.cost end,"What you bought it for, all copies of the row together.",right=true},
        {"Received",100,function(e) return e.net end,"What you got, after the cut and without your deposit.",right=true},
        {"Profit",95,function(e) return S.gain(e) end,right=true},
        {"Held",80,function(e) return e.at-e.bought end,"Time from purchase to sale.",right=true},{"Sold at",110,function(e) return e.at end,indent=16}},
        function(e) return itemText(e),color(e.trade and "text" or "muted",viaText(e)),tostring(e.qty),S.money(e.cost),S.money(e.net),profitText(e),heldText(e),S.clock(e.at) end,
        function() end,item)
    local noFlips=U.para(flips.card,12,-36,WHOLE-24,30,"No flips sold on this day.","muted")
    local listed -- the day in the list
    local function drawDay()
        local d
        for i=S.DAYS-days+1,S.DAYS do if opened==key(h.days[i]) then d=h.days[i] end end
        -- It can be out of the graph now.
        if not d then opened=nil end
        daily:SetShown(d~=nil);items:SetShown(not d);sold:SetShown(not d)
        if not d then return end
        if listed~=opened then listed,flips.offset=opened,0 end
        dayName:SetText(date("%A, %b %d",d.at))
        daySum:SetText("Profit "..profit(d.profit).."  •  "..count(d.sold,"flip").." sold"..(d.lost>0 and "  •  "..color("bad","-"..S.money(d.lost)).." in lost deposits" or ""))
        flips.update(d.flips)
        noFlips:SetShown(#d.flips==0)
    end

    return function()
        h=S.history(all)
        local today=h.days[S.DAYS]
        card(1,profit(today.profit),count(today.sold,"flip").." sold")
        card(2,profit(h.week),count(h.weekSold,"flip").." sold")
        card(3,profit(h.profit),count(h.sold,"flip").." sold")
        card(4,percent(h.profit,h.paid),"on "..S.money(h.paid).." spent")
        card(5,percent(h.wins,h.sold),h.wins.." of "..h.sold.." made a profit")
        drawDay()
        chart()
        local top=h.items[1]
        if top and (top.gain or 0)<=0 then top=nil end
        for r,x in pairs({[bestFlip]=h.best or false,[bestItem]=top or false}) do
            r.set(x and x.id,x and x.name or nil)
            if x then r.value:SetText(profit(math.floor(x.gain))) end
        end
        nothing:SetShown(not h.best and not top)
        details[1]:SetText(h.sold>0 and span(h.held/h.sold) or "--")
        details[2]:SetText(S.money(h.cut))
        details[3]:SetText(S.money(h.lost))
        local most=top and top.gain or 0
        for i,r in ipairs(ranked) do
            local t=h.items[i]
            if t and not (t.gain and t.gain>0) then t=nil end
            r.set(t and t.id,t and t.name)
            if t then r.sold:SetText(t.sold.." sold");r.bar:SetWidth(math.max(2,LONG*t.gain/most));r.value:SetText(profit(t.gain)) end
        end
        noItems:SetShown(most<=0)
        local n=0
        for _,e in ipairs(h.rows) do
            if n==ROWS then break end
            if e.kind=="sold" then
                n=n+1
                local r=recent[n]
                r.set(e.id,e.name)
                r.ago:SetText(span(math.max(0,S.now()-e.at)));r.value:SetText(profit(S.gain(e)))
            end
        end
        for i=n+1,ROWS do recent[i].set() end
        noSold:SetShown(n==0)
    end
end

-- Ledger: everything that happened, line by line.
local function buildLedger(p)
    local picked,h
    local kinds={{"All",60},{"Sold",60,"sold"},{"Sales",60,"items"}}
    local tabs=U.segments(p,10,-10,kinds,function(i) filter=kinds[i][3];S.refresh() end)
    for i,tip in ipairs({"Every purchase, listing and sale, and auctions that did not sell.","Every sale on its own.","The sales of each item added up."}) do
        U.hint(tabs[i],kinds[i][1],function() return {tip} end)
    end
    local stock=button(p,W-170,-10,160,"Not in stock",function()
        if picked and picked.lot then picked.lot.gone=not picked.lot.gone or nil;S.historyChanged() end
    end)
    U.hint(stock,"Not in stock",function() return {"For a purchase you used or gave away. Later sales of that item no longer count it as the one you sold. Click a purchase in the list first."} end)
    -- One table for each tab. Their columns have the same places, so that nothing moves when you switch:
    -- item, copies, paid, received, profit, two that differ, time held and date.
    local WIDE={212,42,82,88,82,94,148,56,122}
    local function ledger(columns,...)
        for i,c in ipairs(columns) do
            table.insert(c,2,WIDE[i])
            c.icon=i==1;c.right=i>1 and i<9 and not c.indent
        end
        columns[9].indent=16
        local l=U.list(p,10,-42,U.PAGE-52,columns,...)
        return l,U.empty(l.card,170,-170,600)
    end
    local function lostText(n) return n and n>0 and color("bad","-"..S.money(n)) or "--" end
    local function single(what,whatText,tip)
        return {{"Item",itemKey},{"Qty",function(e) return e.qty end},{"Paid",function(e) return e.cost end},
            {"Received",function(e) return e.net end,"What you got, after the cut and without your deposit."},
            {"Profit",function(e) return S.gain(e) end,tip},what,{"Note",note,indent=16},
            {"Held",function(e) return e.bought and e.at-e.bought end,"Time from purchase to sale."},{"When",function(e) return e.at end}},
        function(e)
            return itemText(e),tostring(e.qty),S.money(e.cost),S.money(e.net),profitText(e),whatText(e),color("muted",note(e)),heldText(e),S.dayClock(e.at)
        end
    end
    local columns,fill=single({"What",function(e) return KINDS[e.kind] end,indent=16},function(e) return KINDS[e.kind] end)
    -- Rows are rebuilt when something changes, so a purchase is remembered by its lot.
    local rows,none=ledger(columns,fill,function(e) picked=e end,item)
    columns,fill=single({"Deposits lost",function(e) return h.deposits[e] end,"Deposits you lost on this item before it sold, from auctions you cancelled or that expired. Each one counts for the next sale of the item."},
        function(e) return lostText(h.deposits[e]) end,"What you got less what you paid. Lost deposits are not taken off.")
    local sold,noSold=ledger(columns,fill,function() end,item)
    -- The sales of each item added up
    local sales,noSales=ledger({{"Item",itemKey},
        {"Sold",function(t) return t.sold end,"Copies sold, also those without a recorded purchase."},
        {"Paid each",function(t) return t.cost end,"Average price you paid. Copies without a recorded purchase are left out."},
        {"Received each",function(t) return t.received end,"Average you got for a copy, after the cut and without your deposit."},
        {"Profit each",function(t) return t.average end,"Average profit after the 5% cut. Copies without a recorded purchase are left out."},
        {"Deposits lost",function(t) return t.lost end,"Deposits you lost on this item before its copies sold, from auctions you cancelled or that expired."},
        {"Total profit",function(t) return t.gain end,"Profit on all copies with a recorded purchase, after the 5% cut. Lost deposits are not taken off."},
        {"Held",function(t) return t.wait end,"Average time from purchase to sale."},{"Last sold",function(t) return t.last end}},
        function(t)
            return itemText(t),tostring(t.sold),S.money(t.cost),S.money(t.received),profit(t.average),lostText(t.lost),profit(t.gain),
                t.wait and span(t.wait) or "--",S.dayClock(t.last)
        end,
        function() end,item)

    return function()
        h=S.history(all)
        rows.card:SetShown(not filter);sold.card:SetShown(filter=="sold");sales.card:SetShown(filter=="items");stock:SetShown(not filter)
        if filter=="items" then
            sales.update(h.items)
            if #h.items>0 then noSales.set() else noSales.set("No sales yet",WAY) end
        elseif filter=="sold" then
            local data={}
            for _,e in ipairs(h.rows) do if e.kind=="sold" then data[#data+1]=e end end
            sold.update(data)
            if #data>0 then noSold.set() else noSold.set("No sales yet",WAY) end
        else
            rows.update(h.rows,function(e) return picked and (e==picked or e.lot~=nil and e.lot==picked.lot) end)
            if #h.rows>0 then none.set() else none.set("Nothing recorded yet","Purchases appear right away. "..WAY) end
        end
        for i,k in ipairs(kinds) do if k[3]==filter then tabs.set(i) end end
        local lot=picked and picked.lot
        stock:SetText(lot and lot.gone and "Back in stock" or "Not in stock")
        stock:SetEnabled(lot~=nil and (lot.gone or S.lotLeft(lot)>0) and true or false)
    end
end

function S.buildHistory(p)
    -- Beside the tabs of the window, because it counts for both parts.
    local everyone=U.check(p,W-146,24,"All my characters",112,function(on) all=on;S.refresh() end)
    local parts={}
    for name,make in pairs({History=buildOverview,Ledger=buildLedger}) do
        local f=CreateFrame("Frame",nil,p)
        f:SetPoint("TOPLEFT",0,0);f:SetSize(W,U.PAGE);f:Hide()
        parts[name]={frame=f,draw=make(f)}
    end
    return function()
        everyone:SetChecked(all)
        for name,part in pairs(parts) do part.frame:SetShown(name==S.historyView) end
        parts[S.historyView].draw()
    end
end
