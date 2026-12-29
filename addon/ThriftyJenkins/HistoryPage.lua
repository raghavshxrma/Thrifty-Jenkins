-- History page: totals, profit per day, and everything you bought, listed and sold.
local _,S=...
local U=S.ui
local text,panel,button,color,profit,W=U.text,U.panel,U.button,U.color,U.profit,U.W
local KINDS={sold="Sold",bought="Bought",listed="Listed",expired="Expired",cancelled="Cancelled"}

local function span(seconds)
    if seconds<3600 then return math.max(1,math.floor(seconds/60)).."m" end
    if seconds<86400 then return math.floor(seconds/3600).."h" end
    return string.format("%.1fd",seconds/86400)
end
local function percent(n,of) return of>0 and math.floor(100*n/of+.5).."%" or "--" end
local function count(n,word) return n.." "..word..(n==1 and "" or "s") end
local function note(e)
    if e.kind=="sold" then return e.cost and "Cut "..S.money(e.cut) or "No purchase recorded" end
    if e.kind=="listed" then return S.money(e.price)..(e.qty>1 and " each" or "") end
    if e.kind~="bought" then return e.loss and "Deposit lost" or "" end
    local left=S.lotLeft(e.lot)
    local state=e.lot.gone and "not in stock" or left==0 and "sold" or left<e.qty and left.." left" or "in stock"
    return (e.from and S.shortName(e.from)..", " or "")..state
end

function S.buildHistory(p)
    local all,filter,picked=false,nil,nil
    -- Totals
    local cards={}
    for i,c in ipairs({
        {"Today","Profit on flips sold today, after the 5% cut and lost deposits."},
        {"Last 7 days","Profit on flips over the last 7 days, today included."},
        {"Total profit","Every recorded flip. Sales without a recorded purchase are not counted."},
        {"Return","Total profit divided by what you paid for the copies that sold."},
        {"Win rate","The share of sold copies that made a profit."},
        {"Unsold stock","What you paid for copies with no recorded sale yet. The estimate uses current resale prices after the 5% cut."}}) do
        local f=panel(p,10+(i-1)*158,-10,150,66)
        f:EnableMouse(true)
        if i==1 then U.rect(f,0,0,150,2,"accent") end
        U.hint(f,c[1],function() return {c[2]} end)
        text(f,11,-10,130,c[1],"muted")
        cards[i]={value=text(f,11,-25,134,"","text","L"),sub=text(f,11,-47,134,"","muted")}
    end
    local function card(i,value,sub) cards[i].value:SetText(value);cards[i].sub:SetText(sub) end

    -- Profit per day
    local plot=panel(p,10,-84,582,130)
    local TOP,TALL,STEP=-32,66,40
    text(plot,12,-10,300,"Profit per day, last "..S.DAYS.." days","muted")
    local zero=plot:CreateTexture(nil,"ARTWORK");S.skin(zero,"line")
    local h
    local bars={}
    for i=1,S.DAYS do
        local f=CreateFrame("Frame",nil,plot)
        f:SetPoint("TOPLEFT",11+(i-1)*STEP,-26);f:SetSize(STEP,100);f:EnableMouse(true)
        local hi=f:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.06)
        U.hint(f,function() return date("%A, %b %d",h.days[i].at) end,function()
            local d=h.days[i]
            return {"Profit "..(d.profit>0 and "+" or "")..S.money(d.profit),count(d.sold,"flip").." sold"}
        end)
        local bar=plot:CreateTexture(nil,"ARTWORK")
        bars[i]={bar=bar,label=text(plot,11+(i-1)*STEP,-111,STEP,"","muted",nil,"CENTER"),x=11+(i-1)*STEP}
    end
    local peak=text(plot,310,-10,260,"","muted",nil,"RIGHT")
    local function chart()
        local high,low,best=0,0,nil
        for _,d in ipairs(h.days) do
            if d.profit>high then high,best=d.profit,d end
            low=math.min(low,d.profit)
        end
        local range=math.max(1,high-low)
        local base=TOP-TALL*(high==0 and low==0 and 1 or high/range)
        zero:ClearAllPoints();zero:SetPoint("TOPLEFT",11,base);zero:SetSize(S.DAYS*STEP,1)
        for i,b in ipairs(bars) do
            local d=h.days[i]
            local tall=math.max(2,TALL*math.abs(d.profit)/range)
            b.bar:SetShown(d.profit~=0)
            b.bar:ClearAllPoints()
            b.bar:SetPoint("TOPLEFT",b.x+9,d.profit>0 and base+tall or base-1)
            b.bar:SetSize(STEP-18,tall)
            local c=S.theme[d.profit>0 and "good" or "bad"]
            b.bar:SetColorTexture(c[1],c[2],c[3],1)
            b.label:SetText(i==S.DAYS and "Today" or date("%a",d.at))
        end
        peak:SetText(best and "Best day "..S.money(best.profit) or "")
    end

    -- Details
    local facts=panel(p,600,-84,350,130)
    local details={}
    for i,name in ipairs({"Best flip","Best item","Average time to sell","Auction house cut","Lost deposits"}) do
        text(facts,12,-12-(i-1)*23,120,name,"muted")
        details[i]=text(facts,136,-12-(i-1)*23,204)
    end

    -- Everything that happened
    local kinds={{"All",60},{"Sold",60,"sold"},{"Bought",64,"bought"},{"Listed",60,"listed"},{"Not sold",70,"failed"},{"Sales by item",100,"items"}}
    local tabs=U.segments(p,10,-222,kinds,function(i) filter=kinds[i][3];S.refresh() end)
    local everyone=U.check(p,466,-226,"All my characters",110,function(on) all=on;S.refresh() end)
    local stock=button(p,W-170,-222,160,"Not in stock",function()
        if picked and picked.lot then picked.lot.gone=not picked.lot.gone or nil;S.historyChanged() end
    end)
    U.hint(stock,"Not in stock",function() return {"For a purchase you used, traded or sold another way. It stops counting as unsold stock. Click a purchase in the list first."} end)
    local rows=U.list(p,10,-252,266,{
        {"When",116,function(e) return e.at end},
        {"Item",220,function(e) return (e.id and S.itemName(e.id,e.name) or e.name):lower() end,icon=true},
        {"What",66,function(e) return KINDS[e.kind] end},
        {"Qty",42,function(e) return e.qty end,right=true},
        {"Paid",82,function(e) return e.cost end,right=true},
        {"Received",82,function(e) return e.net end,"What the mail paid you, after the cut and without your deposit.",right=true},
        {"Profit",82,function(e) return S.gain(e) end,right=true},
        {"Held",56,function(e) return e.bought and e.at-e.bought end,"Time from purchase to sale.",right=true},
        {"Note",180,note,indent=16}},
        function(e)
            local gain=S.gain(e)
            return S.dayClock(e.at),e.id and S.colorName(e.id,e.name) or e.name,KINDS[e.kind],tostring(e.qty),
                S.money(e.cost),S.money(e.net),gain and profit(gain) or "--",e.bought and span(math.max(0,e.at-e.bought)) or "--",color("muted",note(e))
        end,
        -- Rows are rebuilt when something changes, so a purchase is remembered by its lot.
        function(e) picked=e end,
        function(e) return e.id,e.name end)
    local none=U.empty(rows.card,170,-90,600)
    -- The same place, for the sales of each item added up
    local sales=U.list(p,10,-252,266,{
        {"Item",260,function(t) return (t.id and S.itemName(t.id,t.name) or t.name):lower() end,icon=true},
        {"Sold",60,function(t) return t.sold end,"Copies sold, also those without a recorded purchase.",right=true},
        {"Paid each",100,function(t) return t.cost end,"Average price you paid. Copies without a recorded purchase are left out.",right=true},
        {"Received each",100,function(t) return t.received end,"Average the mail paid you for a copy, after the cut and without your deposit.",right=true},
        {"Profit each",100,function(t) return t.average end,"Average profit after the 5% cut. Copies without a recorded purchase are left out.",right=true},
        {"Total profit",110,function(t) return t.gain end,"Profit on all copies with a recorded purchase, after the 5% cut. Lost deposits are not taken off.",right=true},
        {"Held",80,function(t) return t.wait end,"Average time from purchase to sale.",right=true},
        {"Last sold",116,function(t) return t.last end,indent=16}},
        function(t)
            return t.id and S.colorName(t.id,t.name) or t.name,tostring(t.sold),S.money(t.cost),S.money(t.received),profit(t.average),profit(t.gain),
                t.wait and span(t.wait) or "--",S.dayClock(t.last)
        end,
        function() end,
        function(t) return t.id,t.name end)
    local noSales=U.empty(sales.card,170,-90,600)

    return function()
        h=S.history(all)
        local today=h.days[S.DAYS]
        card(1,profit(today.profit),count(today.sold,"flip").." sold")
        card(2,profit(h.week),count(h.weekSold,"flip").." sold")
        card(3,profit(h.profit),count(h.sold,"flip").." sold")
        card(4,percent(h.profit,h.paid),"on "..S.money(h.paid).." spent")
        card(5,percent(h.wins,h.sold),h.wins.." of "..h.sold.." made a profit")
        card(6,S.money(h.stockCost),count(h.stock,"item")..(h.priced>0 and (h.priced<h.stock and ", "..h.priced.." worth " or ", worth ")..S.money(h.worth) or ""))
        chart()
        local function named(x,gain) return x and profit(math.floor(gain)).."  "..S.colorName(x.id,x.name) or "--" end
        details[1]:SetText(named(h.best,h.best and h.best.gain))
        details[2]:SetText(named(h.top,h.top and h.top.gain))
        details[3]:SetText(h.sold>0 and span(h.held/h.sold) or "--")
        details[4]:SetText(S.money(h.cut))
        details[5]:SetText(S.money(h.lost))

        local grouped=filter=="items"
        rows.card:SetShown(not grouped);sales.card:SetShown(grouped);stock:SetShown(not grouped)
        if grouped then
            sales.update(h.items)
            if #h.items>0 then noSales.set() else noSales.set("No sales yet","Sales appear when you open your mailbox.") end
        end
        local data={}
        for _,e in ipairs(h.rows) do
            if not filter or e.kind==filter or filter=="failed" and (e.kind=="expired" or e.kind=="cancelled") then data[#data+1]=e end
        end
        rows.update(data,function(e) return picked and (e==picked or e.lot~=nil and e.lot==picked.lot) end)
        if #data>0 then none.set() elseif #h.rows>0 then none.set("Nothing of this kind yet")
        else none.set("Nothing recorded yet","Purchases appear right away. Sales appear when you open your mailbox.") end
        for i,k in ipairs(kinds) do if k[3]==filter then tabs.set(i) end end
        everyone:SetChecked(all)
        local lot=picked and picked.lot
        stock:SetText(lot and lot.gone and "Back in stock" or "Not in stock")
        stock:SetEnabled(lot~=nil and (lot.gone or S.lotLeft(lot)>0) and true or false)
    end
end
