-- UI: the window with its tabs, the Deals, Sell and Undercuts pages, and the on-screen button.
-- Settings, Chats, History and the market snapshot of one item have their own files.
local _,S=...
local U=S.ui
local text,para,panel,button,hint,color,profit=U.text,U.para,U.panel,U.button,U.hint,U.color,U.profit
local W,H,TOP=U.W,U.H,U.TOP
local win,pages,tab

-- Deals ---------------------------------------------------------------------
local function buildDeals(p)
    local openMarket,view,searched
    local function adjust() S.show("Settings","Deal limits") end
    -- Above the list: what is in it, and what to do with the checked rows.
    local info=U.help(p,14,-11,"What this list shows",function()
        local lines={}
        if S.dealsView=="Favorites" then
            local items,left=S.favoriteItems()
            local n=#items
            lines[1]=n..(n==1 and " favorite" or " favorites")..", whatever your limits. Click a star to remove it."
            if left>0 then lines[2]="Hidden: "..left.." crafted. Turn on craftable BoE in Settings, Deal limits, to see "..(left==1 and "it" or "them").."." end
        else lines={S.hiddenLines()} end
        local note=S.scanNote
        if note then lines[#lines+1]="Last scan "..S.waitText(math.max(60,S.now()-note.at)).." ago: "..note.text end
        return lines
    end)
    local search=U.search(p,40,-8,190,"Search items",S.searchDeals)
    local scanned=text(p,240,-14,312,"","muted")
    function S.favoritesOpen() return p:IsVisible() and S.dealsView=="Favorites" end
    local auto=U.check(p,244,-12,"Auto scan",64,function(on) S.set.autoScan,S.auto.due=on,0;S.refresh() end)
    hint(auto,"Look for new sellers every 15 seconds",function()
        local a=S.auto
        return {"One search covers all favorites, also while you are on another tab, as long as this window is open and the first tab is on Favorites. If more are listed than before, the item gets a yellow ! at once. Then its sellers are read, and the mark goes away again if it is nobody new. It also updates Lowest ask.",
            a.took and ("The last search covered %d favorites in %.1f seconds."):format(a.total,a.took)..(a.queue and a.queue[1] and " Sellers of "..#a.queue.." still to read in the background." or "") or nil,not S.atAH and "Open the auction house first." or nil}
    end)
    local scan=button(p,W-398,-8,76,"Scan",function() if S.scan then S.stopScan("Stopped.") else S.startScan() end end)
    hint(scan,"Scan the lowest asks",function()
        return {"Updates Lowest ask for every item in this list with what the auction house shows now. It looks up 100 items at a time and does not load their sellers.",
            S.atAH and "Your offer and Profit change with it, so an item can stop being a deal." or "Open the auction house first."}
    end)
    local bulk=button(p,W-316,-8,186,"Whisper checked items")
    local limits=button(p,W-124,-8,114,"Adjust limits",adjust)
    hint(limits,"Adjust limits",function() return {"What counts as a good deal, and which item types to show."} end)

    local function ago(seconds)
        if seconds<3600 then return math.max(1,math.floor(seconds/60)).."m ago" end
        return seconds<86400 and math.floor(seconds/3600).."h ago" or math.floor(seconds/86400).."d ago"
    end
    local function newTip(c)
        local list,at,watch=S.newSellers(c.id)
        if not list then
            local n=S.moreListed(c.id) or 0
            return n.." more listed than before",{"Finding out who it is. The mark goes away if it is nobody new.","Click to see the sellers now."}
        end
        local lines={(watch and "Not there when Auto scan first saw this item, " or "Not there when you last whispered its sellers, ")..ago(S.now()-at)..":"}
        for i=1,math.min(#list,8) do lines[#lines+1]=S.shortName(list[i].seller).." asks "..S.money(list[i].price) end
        if #list>8 then lines[#lines+1]="and "..(#list-8).." more" end
        lines[#lines+1]="Click to see the sellers with only the new ones checked. Right-click to remove the mark."
        return #list..(#list==1 and " new seller" or " new sellers"),lines
    end
    local function openNew(c) search:ClearFocus();S.findSellers(c.item,c.offer,nil,true) end
    local deals=U.list(p,10,-40,268,{
        {"",24},
        {"",22,star={on=function(c) return S.isFavorite(c.id) end,toggle=function(c) S.toggleFavorite(c.item) end}},
        {"Item",222,function(c) return S.itemName(c.id,c.item.name):lower() end,icon=true},
        {"New Listings",76,function(c) local l=S.newSellers(c.id);return l and #l or S.moreListed(c.id) end,"A yellow mark shows that someone new lists the item since you last whispered its sellers. Those items are always at the top. Checked every 5 minutes at the auction house while this window is open, after each Scan, and every 15 seconds with Auto scan in Favorites.",
            alert={on=function(c) return S.newSellers(c.id) or S.moreListed(c.id) end,
                -- Not before it is known who it is, or the row would jump up and back down.
                top=function(c) return S.newSellers(c.id) end,tip=newTip,open=function(c) openNew(c) end,clear=function(c) S.clearNew(c.id) end}},
        {"Lowest ask",76,function(c) return c.ask end,right=true},
        {"3D low",64,function(c) return c.item.low3 end,"Lowest asking price in the last 3 days. Gray means fewer days are known so far.",right=true},
        {"7D low",64,function(c) return c.item.low7 end,"Lowest asking price in the last 7 days. Gray means fewer days are known so far.",right=true},
        {"7D avg",64,function(c) return c.item.avg7 end,"Average of the lowest asking price in each hour of the last 7 days. Gray means fewer days are known so far. Red means the price fell 10% or more in the last 2 days, which ranks the deal lower.",right=true},
        {"Your offer",70,function(c) return c.offer end,"The first offer to each seller. Change how it is set in Settings, under Offers. Gray means the item is not a deal by your limits.",right=true},
        {"Profit",72,function(c) return c.profit end,"What you make on each copy at that offer, after the 5% cut. It counts on a careful resale price, from recent sales and the second lowest ask.",right=true},
        {"Sold/day",64,function(c) return c.item.sold end,"Estimated sales per day.",right=true},
        {"Listed",52,function(c) return c.item.listed end,"Copies on the auction house now.",right=true},
        {"",56,nil,nil,{"Market",function(c) openMarket(c) end}}},
        function(c)
            -- Gray means the service has not collected that many days for this item yet.
            local function past(price,hours) return price and ((c.item.hours or 0)<hours and color("muted",S.money(price)) or S.money(price)) or "--" end
            return "","",S.colorName(c.id,c.item.name,c.item.quality)..(c.volatile and color("warn"," (swingy)") or ""),"",
                S.money(c.ask),past(c.item.low3,71),past(c.item.low7,167),
                c.falling and c.item.avg7 and color("bad",S.money(c.item.avg7)) or past(c.item.avg7,167),
                color(c.why and "muted" or "head",S.money(c.offer)),profit(c.profit),tostring(c.item.sold),tostring(c.item.listed)
        end,
        function(c) search:ClearFocus();S.findSellers(c.item,c.offer) end,
        function(c) return c.id,c.item.name end,
        {on=function(c) return S.checked[c.id] end,toggle=function(c) S.checkItem(c.id) end,all=S.checkAll,open=S.canCheck,
            locked=function() return S.bulk~=nil end,tip="Every item in this list with a checkbox, also those you have to scroll to."})
    openMarket=S.buildMarketPage(p,TOP)
    local none=U.empty(deals.card,170,-90,600)

    -- Before an item is picked: how this works.
    local guide=panel(p,10,-316,640,202)
    text(guide,18,-16,600,"Click an item to find its sellers","text","L")
    for i,s in ipairs({
        {"Pick a deal","Click a row above. Its sellers load from the live auction house."},
        {"Check the offer","Change the price if you like, and click a seller to skip them."},
        {"Whisper all","One click whispers every seller. Their replies appear in Chats."}}) do
        local y=-50-(i-1)*38
        local dot=panel(guide,18,y,26,26,"soft","accent")
        text(dot,0,-6,26,tostring(i),"head","M","CENTER")
        text(guide,56,y-1,560,s[1],"text","M")
        text(guide,56,y-16,560,s[2],"muted")
    end
    local tip=text(guide,18,-172,600,"","muted")

    -- The picked item and its sellers
    local chosen=CreateFrame("Frame",nil,p);chosen:SetPoint("TOPLEFT",10,-316);chosen:SetSize(640,202)
    local icon=U.icon(chosen,2,-1,28)
    local name=text(chosen,40,-1,430,"","text","M")
    local about=text(chosen,40,-17,430,"","muted")
    local hide=button(chosen,478,-2,162,"Hide this item for a day",function()
        if S.offer and not S.sending and not S.bulk then S.db.hidden[S.offer.id]=S.now();S.offer=nil;S.rerank() end
    end,"ghost")
    local function before(r) return S.offer and S.askedBefore(S.offer.id,r.seller) end
    local sellers=U.list(chosen,0,-34,168,{
        {"",24},
        {"Seller",124,function(r) return S.shortName(r.seller):lower() end},
        {"Asks",72,function(r) return r.price end,right=true},
        {"Has",36,function(r) return r.qty end,"Copies this seller has listed.",right=true},
        {"Wspr before",148,function(r) local x=before(r);return x and x.at end,"When you last whispered this seller about this item, your offer, and if they were online. An offline seller did not get the whisper. Whispers about other items do not count here.",indent=16},
        {"Declined",60,function(r) local x=before(r);return x and (x.no and 2 or 1) end,"Yes if they said no to your offer for this item. They are skipped for it. No if you whispered them and they did not say no, also when they never answered."},
        {"Status",162,function(r) return r.pick and "1" or r.skip and "3"..r.skip or r.off and "2" or "4" end,indent=16}},
        function(r)
            local asked=before(r)
            local note=r.pick and color("good","Will be whispered") or color("muted",r.skip or r.off and "Skipped by you" or "Over your limit per item")
            return "",r.skip and color("muted",S.shortName(r.seller)) or S.shortName(r.seller),S.money(r.price),tostring(r.qty),
                asked and color("warn",ago(S.now()-asked.at)..(asked.offer and ", "..S.money(asked.offer) or "")..", ")..(asked.offline and color("muted","offline") or color("good","online")) or S.offer and S.isNewSeller(S.offer.id,r.seller) and color("head","No, new seller") or color("muted","No"),
                asked and (asked.no and color("bad","Yes") or color("good","No")) or color("muted","--"),note
        end,
        function(r) S.toggleSeller(r) end,nil,
        {on=function(r) return r.pick end,toggle=function(r) S.toggleSeller(r) end,open=function(r) return not r.skip end,
            all=S.toggleSellers,set=function(r) return not r.off end,tip="Every seller with a checkbox. Those without one cannot be whispered now.",
            locked=function() return S.sending~=nil or S.bulk~=nil end})

    -- The offer
    local offer=panel(p,660,-316,290,202)
    text(offer,14,-16,130,"Offer each","text","M")
    local amount=U.edit(offer,146,-10,130,function(self)
        local v=S.parseMoney(self:GetText())
        if v and v>0 then S.setOffer(v) end
    end)
    local lowest=U.stat(offer,14,-42,86,"Lowest ask","The cheapest listing now. The two numbers beside it expect you to sell at this price.")
    local gain=U.stat(offer,102,-42,86,"Profit each","What you make on each copy if you sell it at the lowest ask, after the 5% auction house cut.")
    local most=U.stat(offer,190,-42,90,"Pay at most","The highest price that still meets your minimum profit and return if you sell at the lowest ask.")
    local bar=U.progress(offer,14,-81,262)
    local status=para(offer,14,-90,262,38,"","muted")
    text(offer,14,-134,130,"% of lowest ask","text")
    local percent=U.edit(offer,146,-128,130,function() end)
    percent:SetNumeric(true);percent:SetMaxLetters(3);percent:SetTextInsets(7,24,0,0)
    text(percent,106,-7,16,"%","muted",nil,"RIGHT")
    -- What was typed may not count, so show the real share again.
    percent.left=S.refresh
    percent:SetScript("OnTextChanged",function(self,user) if user then S.setPercent(tonumber(self:GetText())) end end)
    hint(percent,"Offer a share of the lowest ask",function() return {"Type 70 to offer 70%. Offer each changes with it, rounded down to an even price.","Empty the box to go back to the suggested offer."} end)
    local send=button(offer,14,-160,262,"Whisper all",U.guarded(amount,function() if S.sending then S.stopSending() else S.whisperAll() end end),"primary",32)
    hint(send,"Whisper every seller marked green",function()
        local o=S.offer
        if not o or not o.rows[1] then return {"Click an item first."} end
        local first=o.rows[1]
        for _,r in ipairs(o.rows) do if r.pick then first=r;break end end
        return {S.fill(S.set.msgOffer,{id=o.id,name=o.item.name,ask=first.price,seller=first.seller},o.amount),"Sent 2 seconds apart. "..S.cooldownNote()}
    end)
    bulk:SetScript("OnClick",U.guarded(amount,function() if S.bulk then S.stopBulk("Stopped.") else S.whisperChecked() end end))
    -- Checked items the search leaves out.
    local function away()
        if S.dealsQuery=="" or not next(S.checked) then return 0 end
        local n=#S.checkedItems()
        for _,c in ipairs(S.shownDeals()) do if S.checked[c.id] and S.canCheck(c) then n=n-1 end end
        return n
    end
    hint(bulk,"Whisper the sellers of every checked item",function()
        local n=away()
        return {"Finds the sellers of each item and whispers them, best deals first. Prices are checked live: "
            ..(S.dealsView=="Favorites" and "a favorite is whispered whatever your limits and gold, but skipped if the offer would lose money or there is no offer" or "an item that is no longer a good deal is skipped")
            ..", and nobody is offered more than Your offer shows now.",
            "At most "..S.set.maxSellers.." sellers per item, sent 2 seconds apart. "..S.cooldownNote(),
            n>0 and "Includes "..n.." checked "..(n==1 and "item" or "items").." that your search is hiding." or nil}
    end)
    return function()
        local o,data,starred=S.offer,S.shownDeals(),S.dealsView=="Favorites"
        if view~=S.dealsView or searched~=S.dealsQuery then view,searched,deals.offset=S.dealsView,S.dealsQuery,0 end
        deals.update(data,function(c) return o and c.id==o.id end)
        local age=S.snapshotAge()
        info:SetShown(age~=nil and age<=86400)
        local running,note,unseen,a=S.scan,S.scanNote,away(),S.auto
        scanned:SetText(running and "Checking lowest asks... "..running.found+running.missing.." of "..running.total or note and note.untilAt and note.text
            or unseen>0 and unseen.." more checked outside this search"
            or starred and S.set.autoScan and (not S.atAH and "Waits for the auction house" or a.last and "Checked at "..S.clock(a.last,true) or "Scanning...") or "")
        scanned:ClearAllPoints();scanned:SetPoint("TOPLEFT",starred and 342 or 240,-14);scanned:SetWidth(starred and 210 or 312)
        auto:SetShown(starred);auto.label:SetShown(starred);auto:SetChecked(S.set.autoScan)
        scan:SetText(running and "Stop" or "Scan")
        scan.style(running and "danger" or "normal")
        scan:SetEnabled(running~=nil or S.atAH and #data>0 and not S.bulk and not S.sending)
        if #data>0 then none.set()
        elseif not age then none.set("No prices yet","Run Install.cmd, pick your auction house, then restart WoW.")
        elseif age>86400 then none.set("Prices are over a day old","Check that the Thrifty Jenkins service is running, then click the round arrow at the top right to reload them.")
        elseif S.dealsQuery~="" and #S.allDeals()>0 then none.set("No "..(starred and "favorite" or "deal").." matches your search",
            starred and "Only items you starred are searched here." or "Items that your limits hide are not searched.","Clear search",function() search:SetText("");search:ClearFocus() end)
        elseif starred and next(S.db.favorites) then none.set("Your favorites are all crafted gear","Turn on craftable mid or high tier BoE to see them here.","Open limits",adjust)
        elseif starred then none.set("No favorites yet","Click the star in front of an item in the deals list to keep it here.","See all deals",function() S.show("Deals","Deals") end)
        else none.set("Nothing matches your limits right now","Lower the minimums or turn on more item types.","Open limits",adjust) end

        guide:SetShown(o==nil);chosen:SetShown(o~=nil)
        tip:SetText(S.atAH and "Or check several items and click Whisper checked items. A star adds an item to Favorites." or color("warn","Open the auction house to load sellers."))
        local q=o and S.askQuote(o.item,o.amount)
        local ask=o and S.lowestAsk(o.item)
        if o then
            icon.item(o.id)
            name:SetText(S.colorName(o.id,o.item.name,o.item.quality))
            local held=S.committed(o.id)
            about:SetText((#o.rows>0 and #o.rows..(#o.rows==1 and " seller" or " sellers")..", "..o.count.." to whisper" or o.busy and "Finding sellers..." or o.flippers>0 and "Only known flippers are selling this" or "No sellers to show")
                ..(held>0 and color("warn","    You already have "..held.." agreed or bought") or ""))
        end
        lowest.value:SetText(S.money(ask or nil))
        gain.value:SetText(q and profit(q.profit) or "--")
        most.value:SetText(q and (q.max>0 and S.money(q.max) or color("warn","No price")) or "--")
        if not o then U.show(amount,"") else U.show(amount,o.amount and S.money(o.amount) or "") end
        amount:SetEnabled(o~=nil and not S.sending and not S.bulk);amount:SetAlpha(o and 1 or .5)
        U.show(percent,tostring(S.percent() or ""))
        percent:SetEnabled(ask~=nil and ask~=false and not S.sending and not S.bulk);percent:SetAlpha(ask and 1 or .5)
        if sellers.of~=o then sellers.of,sellers.offset=o,0 end
        sellers.update(o and o.rows or {},function(r) return r.pick end)
        local s,b=S.sending,S.bulk
        if b then bar.set(math.max(0,b.at-1)+(s and s.done/#s.queue or 0),#b.queue) else bar.set(s and s.done or 0,s and #s.queue or nil) end
        status:SetText((b and "Item "..math.max(1,b.at).." of "..#b.queue..". " or "")..(s and "Sending "..s.done.." of "..#s.queue.."..." or b and "Finding sellers..." or S.bulkNote or o and (o.status or (o.hidden or 0)>0 and S.hiddenNote(o)) or ""))
        send:SetText(s and not b and "Stop" or o and o.count>0 and "Whisper all ("..o.count..")" or "Whisper all")
        send.style(s and not b and "danger" or "primary")
        send:SetEnabled(not b and (s~=nil or o~=nil and o.count>0))
        hide:SetShown(not starred);hide:SetEnabled(o~=nil and not s and not b)
        local n=#S.checkedItems()
        bulk:SetText(b and "Stop" or n>0 and "Whisper checked items ("..n..")" or "Whisper checked items")
        bulk.style(b and "danger" or n>0 and "primary" or "normal")
        bulk:SetEnabled(b~=nil or n>0 and not s)
    end
end

-- Sell ----------------------------------------------------------------------
-- On the left what you can list, on the right what you have listed.
local LEFT,RIGHT,RIGHTW=612,632,318
-- Notes that are too long for the list. The card below it has them in full.
local BRIEF={["Matches your own listing"]="Same as yours",["Looking up the lowest price"]="Checking",["The lowest price could not be loaded"]="Not loaded",
    ["No competition. Usual price plus 10%"]="No competition",["Market is below your cost. Consider waiting"]="Below your cost"}
local function buildListed(p)
    local collected,scrolled=false,nil
    local tabs=U.segments(p,RIGHT,-12,{{"All Items",157},{"Collected",157}},function(i) collected=i==2;scrolled();S.refresh() end,22)
    hint(tabs[1],"All Items",function() return {"What you have on the auction house, and what sold until you take its gold from the mailbox. A check mark means the gold is ready to collect."} end)
    hint(tabs[2],"Collected",function() return {"Sales whose gold you took from the mailbox today, and items you traded for gold today. Older ones are in History."} end)
    local list=U.list(p,RIGHT,-40,372,{
        {"Item",98,function(l) return (l.id and S.itemName(l.id,l.name) or l.name):lower() end,icon=true},
        {"Bought",60,function(l) return l.cost and l.cost/l.qty end,"What you paid for one. Copies listed first count as the ones you bought first.",right=true},
        {"Selling",60,function(l) return l.price end,"The price of one.",right=true},
        {"Profit",70,function(l) return l.profit end,"What it makes you: your price after the 5% auction house cut, less what you paid. For a stack, all of it.",right=true},
        {"",16,tick=function(l) return l.ready end}},
        function(l)
            return (l.qty>1 and color("muted",l.qty.."x ") or "")..(l.id and S.colorName(l.id,l.name) or l.name),l.cost and S.money(l.cost/l.qty) or color("muted","--"),
                l.sold and color("good","Sold") or l.price and S.money(l.price) or "--",l.profit and profit(l.profit,true) or color("muted","--")
        end,
        function() end,
        function(l) return l.id,l.name end,nil,
        function(l) return l.sold and 2 end) -- Sold: only "Sold" and the profit stay bright
    function scrolled() list.offset=0 end
    local none=U.empty(list.card,14,-110,RIGHTW-28)
    -- Two boxes below: what the listings can bring, and what already came in.
    local half=(RIGHTW-8)/2
    local function box(x,title,tip)
        local card=panel(p,RIGHT+x,-420,half,98)
        card:EnableMouse(true);hint(card,title,function() return {tip} end)
        text(card,11,-12,half-15,title,"text","M")
        return text(card,11,-34,half-15,"","good","XL"),para(card,11,-64,half-18,28,"","muted"),text(card,11,-40,half-15,"","muted","M")
    end
    -- idle takes the place of the big number when there is nothing to add up.
    local sum,note,idle=box(0,"Potential profit","What you make if everything listed sells at your price, after the 5% auction house cut and what you paid.")
    local got,from=box(half+8,"Profit collected today","From sales whose gold you got today, from the mailbox or in a trade, after what you paid and the 5% auction house cut. Trades have no cut. Sold items count once you take their gold.")
    return function()
        local rows,total,unknown,n,coming,ready=S.listed()
        local earned,sold,counted,taken=S.collected()
        tabs.set(collected and 2 or 1)
        tabs[1]:SetText("All Items"..(#rows>0 and " ("..#rows..")" or ""))
        tabs[2]:SetText("Collected"..(#taken>0 and " ("..#taken..")" or ""))
        list.heads[3].label:SetText(collected and "Sold for" or "Selling")
        list.update(collected and taken or rows)
        if #(collected and taken or rows)>0 then none.set()
        elseif collected then none.set("Nothing collected yet today","Sold items move here when you take their gold from the mailbox. Older sales are in History.")
        elseif S.atAH then none.set("Nothing listed","Items you list appear here with their profit.")
        else none.set("Nothing listed that I know of","Open the auction house to load your listings.") end
        local known=n-unknown
        sum:SetText(known>0 and profit(total,true) or n>0 and color("muted","--") or "")
        idle:SetText(n==0 and "No items on sale" or "")
        note:SetText(known==0 and (n>0 and "It is not known what you paid for these." or "")
            or unknown>0 and "If "..known.." of "..n.." sell. The cost of the rest is not known."
            or (n==1 and "If it sells" or "If all "..n.." sell")..", after the 5% cut.")
        got:SetText(counted>0 and profit(earned,true) or color("muted",sold>0 and "--" or "0g"))
        from:SetText((sold==0 and (coming and "" or "No sales yet today.") or counted==0 and "It is not known what you paid." or "From "..counted..(counted==1 and " sale." or " sales."))
            ..(coming and (sold>0 and " " or "")..profit(ready or coming,true)..(ready and " is ready to collect." or " is on its way.") or ""))
    end
end
local function buildSell(p)
    local picked
    local drawListed=buildListed(p)
    local count=text(p,14,-14,350,"","muted")
    local all=U.check(p,10+LEFT-240,-12,"Show everything I can sell, not only flips",214,function(on) S.sale.all=on;S.refresh() end)
    local rows=U.list(p,10,-40,134,{
        {"Item",160,function(g) return S.itemName(g.id,g.name):lower() end,icon=true},
        {"Qty",36,function(g) return g.qty end,right=true},
        {"You paid",68,function(g) return g.cost end,"What you paid for this copy. With several copies of an item, the newest purchases are the ones in your bags. Copies you already sold do not count.",right=true},
        {"Lowest now",76,function(g) return g.live and g.live.first end,"The cheapest listing on the auction house right now.",right=true},
        {"List for",68,function(g) return g.price end,right=true},
        {"Profit each",76,function(g) return g.cost and g.price and S.net(g.price)-g.cost end,"After the 5% auction house cut.",right=true},
        {"Note",114,function(g) return g.note end,indent=8}},
        function(g)
            local lowest=not g.live and color("muted","checking") or g.live.failed and color("bad","failed") or g.live.first and S.money(g.live.first) or "none"
            local brief=(g.note or ""):match("^[^,]*")
            return S.colorName(g.id,g.name),tostring(g.qty),g.cost and S.money(g.cost) or "--",lowest,color("head",S.money(g.price)),
                g.cost and g.price and profit(S.net(g.price)-g.cost) or "--",color(g.below and "warn" or "muted",BRIEF[brief] or brief)
        end,
        function(g) picked=g.copy end,
        function(g) return g.id,g.name end)
    local none=U.empty(rows.card,6,-40,600)

    -- Everyone else's listings of that item, cheapest first
    local current
    local market=text(p,14,-183,LEFT-8,"","muted")
    local listings=U.list(p,10,-200,160,{
        {"Seller",210,function(r) return r.own and "" or r.seller and S.shortName(r.seller):lower() end,"WoW does not always send the name."},
        {"Qty",50,function(r) return r.qty end,right=true},
        {"Price each",110,function(r) return r.price end,right=true},
        {"Note",228,function(r) return r.own and "0" or r.price end,indent=24}},
        function(r)
            local mine=current and current.price
            return r.own and color("head","You") or r.seller and S.shortName(r.seller) or color("muted","--"),tostring(r.qty),S.money(r.price),
                r.own and color("muted","Your listing") or mine and r.price<mine and color("warn","Cheaper than your price") or mine and r.price==mine and color("muted","Same as your price") or ""
        end,
        function() end)
    local nobody=U.empty(listings.card,6,-60,600)

    -- The item that is listed next
    local card=panel(p,10,-368,LEFT,150)
    local icon=U.icon(card,14,-12,28)
    local name=text(card,52,-11,272,"","text","M")
    local about=text(card,52,-27,272,"","muted")
    local paid=U.stat(card,332,-10,86,"You paid")
    local gain=U.stat(card,424,-10,86,"Profit each","After the 5% auction house cut.")
    local fee=U.stat(card,516,-10,84,"Deposit","You get it back when the item sells.")
    text(card,14,-61,60,"List for","muted")
    -- changed means that the button does not show the typed price yet.
    local changed,shown
    local price=U.coins(card,66,-54,function(copper)
        if not current then return end
        -- The list is sorted by price, so keep the item that is being priced.
        picked,changed=current.copy,true
        S.setSalePrice(current,copper)
    end)
    text(card,316,-61,60,"Duration","muted")
    local time_=U.segments(card,380,-54,{{AUCTION_DURATION_ONE or "Short",70},{AUCTION_DURATION_TWO or "Medium",70},{AUCTION_DURATION_THREE or "Long",70}},
        function(i) S.set.duration=i;S.refresh() end)
    local go=button(card,14,-88,LEFT-28,"",function() price.clearFocus();if current and not changed then S.post(current) end end,"primary",32)
    local status=para(card,14,-126,LEFT-28,20,"","muted")
    return function()
        drawListed()
        S.scanBags()
        S.pricePass(picked)
        local chosen
        for _,g in ipairs(S.sale.rows) do if g.copy==picked then chosen=g end end
        if not chosen then picked=nil end
        current=chosen or S.nextSale()
        rows.update(S.sale.rows,function(g) return current and g.copy==current.copy end)
        local n,ready=#S.sale.rows,0
        for _,g in ipairs(S.sale.rows) do if S.ready(g) then ready=ready+1 end end
        count:SetText(n>0 and n..(n==1 and " item" or " items").." in your bags, "..ready.." ready to list." or "")
        if n>0 then none.set()
        elseif not S.atAH then none.set("Open the auction house to list your items","Items you bought are priced against live listings here.")
        else none.set("Nothing to list","Items you buy by trade, COD or auction appear here.") end
        all:SetChecked(S.sale.all)
        -- Half a price for one item must not end up on the next.
        if shown~=(current and current.copy) then price.clearFocus();shown,listings.offset=current and current.copy,0 end
        price.set(current and current.price);price.enable(current~=nil)
        changed=false
        local live=current and current.live
        local sellers=live and live.rows or {}
        listings.update(sellers,function(r) return r.own end)
        market:SetText(current and "On the auction house now: "..S.colorName(current.id,current.name)
            ..(#sellers>0 and "    "..#sellers..(#sellers==1 and " listing" or " listings")..", checked "..(S.now()-live.at<60 and "just now" or math.floor((S.now()-live.at)/60).."m ago") or "") or "")
        if #sellers>0 or n==0 then nobody.set()
        elseif not current then nobody.set("Click an item to see what others ask for it")
        elseif not live then nobody.set("Looking up the listings...")
        elseif live.failed then nobody.set("The listings could not be loaded",live.failed)
        else nobody.set("Nobody is selling this right now") end
        time_.set(S.set.duration)
        icon:SetShown(current~=nil);if current then icon.item(current.id) end
        name:SetText(current and S.colorName(current.id,current.name) or "Click an item to list it")
        about:SetText(current and (current.note or "") or "The next item that is ready is picked for you.")
        paid.value:SetText(current and current.cost and S.money(current.cost) or "--")
        gain.value:SetText(current and current.cost and current.price and profit(S.net(current.price)-current.cost) or "--")
        local posting=S.sale.posting
        local ok=current and S.ready(current) and (not posting or posting.confirm)
        go:SetText(current and current.price and (posting and posting.confirm and "Confirm: list " or "List ")..current.name.." for "..S.money(current.price) or "Nothing ready to list")
        go:SetEnabled(ok and true or false)
        local deposit=current and S.deposit(current)
        fee.value:SetText(deposit and S.money(deposit) or "--")
        status:SetText(S.sale.status or (current and current.below and color("warn","Type a price to list it anyway, or keep it until the market recovers."))
            or current and "WoW needs one click for each listing. Click again after each one to work through the list." or "")
    end
end

-- Undercuts -------------------------------------------------------------------
local function buildUndercuts(p)
    local open={} -- the items whose sellers are shown
    local function count(n,word) return n.." "..word..(n==1 and "" or "s") end
    local about=text(p,14,-14,560,"","muted")
    local auto=U.check(p,W-262,-12,"Scan every minute",120,function(on) S.set.underScan=on;S.refresh() end)
    local scan=button(p,W-112,-8,102,"",S.scanUndercuts,"primary")
    hint(scan,"Scan now",function() return {"Looks up every item you have listed and shows who asks less than you.",not S.atAH and "Open the auction house first." or nil} end)
    local function status(g)
        if g.sellers>0 then
            if g.ties>0 then return color("bad","Undercut by "..count(g.sellers,"seller"))..color("warn",", "..g.ties.." at your price") end
            return color("bad","Undercut by "..(g.sellers==1 and g.rivals[1].seller and S.shortName(g.rivals[1].seller) or count(g.sellers,"seller")))
        end
        if not g.seen or not g.seen.rows then return g.seen and color("warn","Could not be checked") or color("muted",S.under.started and "Checking..." or "Not checked yet") end
        if g.ties>0 then return color("warn",count(g.ties,"other listing").." at your price") end
        return color("good",g.lowest and "You are the cheapest" or "Nobody else is selling this")
    end
    local list=U.list(p,10,-40,U.PAGE-50,{
        {"",22,fold=function(e) if e.group or not e.rivals[1] then return nil end return open[e.key] or false end},
        {"Item",244,icon=true},
        {"Qty",44,right=true},
        {"Your price",92,right=true},
        {"Their price",92,right=true},
        {"Cheaper by",92,right=true},
        {"Status",256,indent=20},
        {"",84,nil,nil,{"Cancel",S.cancelListing,function(e)
            if e.group then return nil end
            local c=S.pull
            if c and c.key==e.key then
                if c.sent then return "Cancelling","normal",false end
                return "Sure?","danger",S.atAH
            end
            return e.copies>1 and "Cancel one" or "Cancel","normal",S.atAH and not (c and c.sent) and true or false
        end}}},
        function(e)
            if e.group then
                local name=e.seller and S.shortName(e.seller) or color("muted",e.sellers and count(e.sellers,"seller") or "WoW does not show this seller")
                return "",name,tostring(e.qty),"",S.money(e.price),e.same and color("warn","Same price") or color("bad",S.money(e.group.price-e.price)),
                    e.seller and S.db.flippers[S.playerKey(e.seller)] and color("muted","Known flipper") or ""
            end
            return "",S.tint(S.colorName(e.id,e.name),"raised"),tostring(e.qty),color("head",S.money(e.price)),e.lowest and S.money(e.lowest) or "--",
                e.sellers>0 and color("bad",S.money(e.price-e.lowest)) or "--",status(e)
        end,
        function(e) if not e.group and e.rivals[1] then open[e.key]=not open[e.key] or nil end end,
        function(e) if not e.group then return e.id,e.name end end,nil,nil,{
            sub=function(e) return e.group~=nil end,
            -- Red while undercut, orange at the same price, green when you are the cheapest.
            mark=function(e)
                local g=e.group or e
                return g.sellers>0 and "bad" or g.ties>0 and "warn" or g.seen and g.seen.rows and "good" or "faint"
            end})
    local none=U.empty(list.card,170,-150,600)
    return function()
        local rows={}
        local groups,cut=S.undercuts()
        for _,g in ipairs(groups) do
            rows[#rows+1]=g
            for _,r in ipairs(open[g.key] and g.rivals or {}) do r.group=g;rows[#rows+1]=r end
        end
        list.update(rows)
        local u=S.under
        local done,total=S.underProgress()
        local ago=u.last and S.now()-u.last
        local c,note=S.pull,S.pullNote
        about:SetText(c and not c.sent and color("warn","Cancel "..(c.copies>1 and "1 of "..c.copies.." " or "")..c.name.." ("..S.money(c.price)..")? "
                ..(c.cost and "You lose the deposit and pay "..S.money(c.cost).." for the bid." or "You lose the deposit."))
            or note and color(note.good and "good" or "warn",note.text)
            or #groups==0 and "" or color(cut>0 and "bad" or "text",cut.." of "..#groups.." undercut")
            ..color("muted",".  "..(u.started and "Scanning..." or ago and "Checked "..(ago<60 and ago.."s" or S.waitText(ago)).." ago." or "Not checked yet.")
            ..(not S.atAH and "  Open the auction house to check again." or "")))
        scan:SetText(u.started and "Scanning "..math.min(done+1,total).."/"..total or "Scan now")
        scan:SetEnabled(S.atAH and not u.started and #groups>0)
        auto:SetChecked(S.set.underScan)
        if #groups>0 then none.set()
        elseif not S.atAH then none.set("Open the auction house to see your listings","Then this shows who asks less than you for each of them.")
        else none.set("You have nothing listed","Items you list appear here, with everyone who undercuts them.","Go to Sell",function() S.show("Sell") end) end
    end
end

-- Size ----------------------------------------------------------------------
-- Percent. Never larger than the screen fits, so the setting can always be reached to undo it.
local MIN_SCALE,MAX_SCALE=50,200
local function limitScale(n)
    local fits=math.floor(100*math.min(UIParent:GetWidth()/W,UIParent:GetHeight()/H))
    return math.max(MIN_SCALE,math.min(MAX_SCALE,fits,math.floor(n+.5)))
end
function S.scale() return limitScale(S.set.scale) end
-- x,y is the spot in the window that stays put on screen, so a button stays under the cursor.
local function applyScale(x,y)
    local old,new=win:GetScale(),S.scale()/100
    if math.abs(old-new)<.001 then return end
    x,y=x or W/2,y or -H/2
    local left,top=win:GetLeft(),win:GetTop()
    win:SetScale(new)
    if not left or not top then return end
    -- Offsets count in the window's own scale.
    win:ClearAllPoints()
    win:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",(left+x)*old/new-x,(top+y)*old/new-y)
end
function S.resize(n,x,y) S.set.scale=limitScale(n);applyScale(x,y);S.refresh() end

-- Window --------------------------------------------------------------------
-- All tabs are as wide as the longest name needs, with its arrow and number.
local TAB,BETWEEN=148,4
local TABS={
    {"Deals","Find items to flip and whisper their sellers."},
    {"Chats","Read the replies and agree on a price."},
    {"Sell","List what you bought."},
    {"Undercuts","See who asks less than you for the items you have listed."},
    {"History","See what you earned, and every purchase and sale."},
}
local SETTINGS="Limits, offers, messages and the look of this window."
local function badge(parent,x,y)
    local b=panel(parent,x,y,20,16,"accent",false)
    b.n=text(b,0,-3,20,"","onAccent",nil,"CENTER")
    function b.set(n) b:SetShown(n>0);b.n:SetText(n>99 and "99" or tostring(n)) end
    return b
end
local function tabButton(x,label,about)
    local b=CreateFrame("Button",nil,win)
    b.flat=true
    b:SetPoint("TOPLEFT",x,33-TOP);b:SetSize(TAB,32)
    -- The open tab is taller, has the color of the page and no line below it, so the two are one piece. The others lie behind it.
    local function shape(top,fill,see,edge)
        local tall=32-top
        return {U.rect(b,0,-top,TAB,tall,fill,"BACKGROUND",see),U.rect(b,0,-top,1,tall,"line","BORDER",edge),
            U.rect(b,TAB-1,-top,1,tall,"line","BORDER",edge),U.rect(b,0,-top,TAB,1,"line","BORDER",edge)}
    end
    local open,behind=shape(0,"bg",nil,1),shape(4,"raised",.45,.7)
    open[#open+1]=U.rect(b,0,0,TAB,2,"accent")
    local hi=b:CreateTexture(nil,"HIGHLIGHT");hi:SetPoint("TOPLEFT",0,-4);hi:SetSize(TAB,28);S.skin(hi,"text",.07)
    b.badge=badge(b,TAB-24,-8);b.badge:Hide()
    function b.pick(on)
        for _,t in ipairs(open) do t:SetShown(on) end
        for _,t in ipairs(behind) do t:SetShown(not on) end
        -- The line below the header stops at the open tab.
        if on then win.under(x) end
        b:SetNormalFontObject((select(2,S.font(on and "head" or "muted","M"))))
    end
    -- A button needs its font before its text.
    b.pick(false);b:SetText(label)
    b:SetScript("OnClick",function() S.show(label) end)
    hint(b,label,function() return {about} end)
    return b
end
-- Menus -----------------------------------------------------------------------
local closeMenu=function() end
-- Returns the function that opens the menu, or closes the one that is open. entries() returns {label,picked,run} for each line.
-- arrow is the chevron on the button that opens it.
local function dropdown(x,y,w,arrow,entries)
    local cover,menu,rows=nil,nil,{}
    return function()
        if cover and cover:IsShown() then return closeMenu() end
        closeMenu()
        local list=entries()
        if #list==0 then return end
        if not cover then
            -- A click anywhere else in the window only closes the menu.
            cover=CreateFrame("Button",nil,win)
            cover:SetAllPoints();cover:SetFrameStrata("DIALOG");cover:Hide()
            cover:SetScript("OnClick",function() closeMenu() end)
            cover:SetScript("OnShow",function() arrow.set("up","head") end);cover:SetScript("OnHide",function() arrow.set("down") end)
            menu=panel(cover,x,y,w,40,"raised","accent",true)
            menu:EnableMouse(true)
        end
        menu:SetHeight(#list*26+10)
        for i,e in ipairs(list) do
            local b=rows[i] or button(menu,5,-5-(i-1)*26,w-10,"",function() closeMenu();rows[i].run() end)
            rows[i],b.run=b,e[3]
            b:SetText(e[1]);b.style(e[2] and "picked" or "ghost");b:Show()
        end
        for i=#list+1,#rows do rows[i]:Hide() end
        closeMenu=function() cover:Hide() end
        cover:Show()
    end
end
-- Looks up where the sellers on screen are. Call only from a click.
local function locateChats() if tab=="Chats" and S.chatsView=="Chats" then S.locateShown() end end
-- Makes a tab a menu: a click opens the page, and one while it is open shows the menu. x is where the tab starts, about says
-- what the page is for and choice what the menu picks.
local function buildTabMenu(b,x,name,about,choice,entries)
    local label,arrow=b:GetFontString(),U.chevron(b,10)
    label:ClearAllPoints();label:SetPoint("CENTER",-8,0)
    arrow:SetPoint("LEFT",label,"RIGHT",6,-1)
    b.menu=true
    local open=dropdown(x,1-TOP,TAB,arrow,entries)
    hint(b,name,function() return {tab==name and "Click to pick "..choice.."." or about.." Click again to pick "..choice.."."} end)
    b:SetScript("OnClick",function()
        if tab==name then return open() end
        S.show(name)
        if name=="Chats" then locateChats() end
    end)
end
local function build()
    win=CreateFrame("Frame","ThriftyJenkinsWindow",UIParent,"BackdropTemplate")
    S.window=win
    win:SetSize(W,H);win:SetPoint("CENTER");win:SetScale(S.scale()/100);win:SetFrameStrata("HIGH");win:SetToplevel(true)
    U.backdrop(win,"bg","line")
    win:EnableMouse(true);win:SetMovable(true);win:SetClampedToScreen(true);win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart",win.StartMoving);win:SetScript("OnDragStop",win.StopMovingOrSizing)
    win:SetScript("OnMouseDown",locateChats)
    win:SetScript("OnShow",S.refresh);win:SetScript("OnHide",function() closeMenu();S.refresh() end)
    win:Hide()
    table.insert(UISpecialFrames,"ThriftyJenkinsWindow")
    U.rect(win,1,-1,W-2,TOP-2,"side","BORDER")
    local before,after=U.rect(win,1,-TOP+1,1,1,"line"),U.rect(win,1,-TOP+1,W-2,1,"line")
    -- x is where the open tab starts, nil when none is open.
    function win.under(x)
        before:SetShown(x~=nil)
        if x then before:SetWidth(x-1) end
        local from=x and x+TAB or 1
        after:ClearAllPoints();after:SetPoint("TOPLEFT",from,-TOP+1);after:SetWidth(W-1-from)
    end
    U.icon(win,12,-9,22):SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    text(win,42,-14,124,"Thrifty Jenkins","head","M")
    -- In the middle: the auction house and the age of its prices, over a menu of all the houses the service downloads.
    local wide=350
    win.market=button(win,(W-wide)/2,-8,wide,"",nil,nil,26)
    local arrow=U.chevron(win.market,10);arrow:SetPoint("TOPRIGHT",-12,-8)
    win.market:SetScript("OnClick",dropdown((W-wide)/2,-37,wide,arrow,function()
        local list={}
        for i,key in ipairs(S.markets()) do list[i]={S.marketTitle(key),key==S.market,function() S.useMarket(key) end} end
        return list
    end))
    hint(win.market,"Auction house",function() return {"Click to switch between the houses your service downloads. Match your realm type and faction.",
        "The dot is green while the prices are less than 3 hours old."} end)
    win.dot=U.light(win.market,14,-9)
    local function tool(i,symbol,title,fn,tip)
        local b=U.round(win,W-12-i*34,-7,28,fn,function() return {tip} end)
        b.set(symbol,"normal",title)
        return b
    end
    tool(3,"reload","Reload prices",function() (C_UI and C_UI.Reload or ReloadUI)() end,"Reloads the interface, because WoW only reads new prices while loading.")
    local gear=tool(2,"gear","Settings",function() S.show("Settings") end,SETTINGS)
    function gear.pick(on) gear.set("gear",on and "picked" or "normal","Settings") end
    tool(1,"close","Close",function() win:Hide() end,"Offers that are being sent go on.")
    pages={}
    -- Tabs first, so they stay above the pages.
    local at=10
    for i,t in ipairs(TABS) do
        pages[i]={title=t[1],button=tabButton(at,t[1],t[2])}
        if t[1]=="Deals" then
            buildTabMenu(pages[i].button,at,t[1],t[2],"all deals or your favorites",function()
                local function entry(label,view) return {label,S.dealsView==view,function() S.show("Deals",view) end} end
                return {entry("All deals","Deals"),entry("Favorites ("..#S.favoriteItems()..")","Favorites")}
            end)
        elseif t[1]=="Chats" then
            buildTabMenu(pages[i].button,at,t[1],t[2],"your chats or to find a portal",function()
                local function entry(view) return {view,S.chatsView==view,function() S.show("Chats",view) end} end
                return {entry("Chats"),entry("Find Portal")}
            end)
        elseif t[1]=="History" then
            buildTabMenu(pages[i].button,at,t[1],t[2],"your history or the ledger",function()
                local function entry(view) return {view,S.historyView==view,function() S.show("History",view) end} end
                return {entry("History"),entry("Ledger")}
            end)
        end
        at=at+TAB+BETWEEN
    end
    pages[#pages+1]={title="Settings",button=gear}
    for i,make in ipairs({buildDeals,S.buildChats,buildSell,buildUndercuts,S.buildHistory,S.buildSettings}) do
        local page=CreateFrame("Frame",nil,win)
        page:SetPoint("TOPLEFT",0,-TOP);page:SetSize(W,U.PAGE);page:Hide()
        pages[i].frame,pages[i].draw=page,make(page)
    end
    tab="Deals"
end
-- section is a part of Settings, or what Deals, Chats or History shows.
function S.show(name,section)
    tab=name
    closeMenu()
    if name=="Sell" then S.sale.status=nil end
    if section and name=="Deals" then S.setDealsView(section) elseif section and name=="Chats" then S.chatsView=section elseif section and name=="History" then S.historyView=section elseif section then S.settingsSection=section end
    S.refresh()
end
function S.open()
    if not win then build() end
    win:Show()
    if S.unread()>0 then S.show("Chats","Chats") end
end
function S.toggle()
    if win and win:IsShown() then win:Hide() else S.open() end
end
local launcher
function S.draw()
    S.drawTradeChat()
    S.drawPortalQuestion()
    if win and win:IsShown() then
        applyScale()
        for _,page in ipairs(pages) do
            local on=page.title==tab
            page.frame:SetShown(on)
            if on then page.draw() end
        end
        win.under()
        for _,page in ipairs(pages) do
            page.button.pick(page.title==tab)
            if page.title=="Deals" then page.button:SetText(S.dealsView);page.button.badge.set(S.newItems()) end
            if page.title=="History" then page.button:SetText(S.historyView) end
            if page.title=="Chats" then page.button:SetText(S.chatsView);page.button.badge.set(S.unread()) end
            if page.title=="Undercuts" then page.button.badge.set((select(2,S.undercuts()))) end
        end
        local age=S.snapshotAge()
        local role=(S.marketGuess or age and age>3*3600) and "warn" or "good"
        local c=S.theme[role];win.dot:SetColorTexture(c[1],c[2],c[3],1);win.dot:SetShown(S.marketGuess or age~=nil)
        local about=S.marketGuess and color("warn","Is this your realm type?")
            or age and color(role=="warn" and "warn" or "muted","Prices from "..(age<3600 and math.floor(age/60).."m" or math.floor(age/3600).."h").." ago")
        win.market:SetText(S.marketTitle(S.market)..(about and color("faint","  •  ")..about or ""))
    end
    if launcher then launcher.news(S.unread()) end
    S.drawToast(win and win:IsShown() and tab=="Chats" and S.chatsView=="Chats")
end

-- Launcher ------------------------------------------------------------------
-- A button outside the window. Click opens Chats or closes the window, drag moves it.
local BIG=44
-- A red circle with a number, on the top right corner of a button.
local function redBadge(parent,size)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",BIG-size*.65,size*.35);f:SetSize(size,size);f:SetFrameLevel(parent:GetFrameLevel()+10)
    for i,c in ipairs({{.10,.02,.02},{.89,.13,.13}}) do
        local t=f:CreateTexture(nil,i==1 and "BACKGROUND" or "BORDER")
        t:SetPoint("TOPLEFT",i-1,1-i);t:SetSize(size+2-2*i,size+2-2*i);t:SetColorTexture(c[1],c[2],c[3],1)
        local mask=f:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(t);t:AddMaskTexture(mask)
    end
    f.n=text(f,0,-math.floor((size-12)/2),size,"","text",nil,"CENTER")
    -- White in every theme.
    function f.set(n) f:SetShown(n>0);f.n:SetText(color("ffffff",n>9 and "9+" or tostring(n))) end
    f:Hide()
    return f
end
local function buildLauncher()
    local b=CreateFrame("Button",nil,UIParent)
    launcher=b
    -- Above the window, so it can also close a window that covers it.
    b:SetSize(BIG,BIG);b:SetFrameStrata("DIALOG");b:SetAlpha(.7)
    b:SetMovable(true);b:SetClampedToScreen(true);b:RegisterForDrag("LeftButton")
    local at=S.db.launcherAt
    if at then b:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",at.x,at.y) else b:SetPoint("LEFT",UIParent,"LEFT",12,0) end
    local edge=b:CreateTexture(nil,"BACKGROUND");edge:SetAllPoints();S.skin(edge,"accent",1)
    local icon=b:CreateTexture(nil,"ARTWORK")
    icon:SetPoint("TOPLEFT",1,-1);icon:SetSize(BIG-2,BIG-2)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01");icon:SetTexCoord(.08,.92,.08,.92)
    b.badge=redBadge(b,20)
    -- Something new is shown brightly, also without the mouse on it.
    local over,new=false,0
    local function shine() b:SetAlpha((over or new>0) and 1 or .7) end
    function b.news(n) new=n;b.badge.set(n);shine() end
    hint(b,"Thrifty Jenkins",function() return {"Click to open Chats or close the window. Drag to move.","The red circle counts chats with something new.","Hide this button in Settings."} end)
    local enter,leave=b:GetScript("OnEnter"),b:GetScript("OnLeave")
    b:SetScript("OnEnter",function(self) over=true;shine();if not self.moving then enter(self) end end)
    b:SetScript("OnLeave",function(self) over=false;shine();leave(self) end)
    b:SetScript("OnDragStart",function(self) self.moving=true;GameTooltip:Hide();self:StartMoving() end)
    local function drop(self)
        if not self.moving then return end
        self:StopMovingOrSizing()
        self.moving,self.dropped=nil,GetTime()
        S.db.launcherAt={x=self:GetLeft(),y=self:GetTop()}
    end
    b:SetScript("OnDragStop",drop);b:SetScript("OnHide",drop)
    b:SetScript("OnClick",function(self)
        -- Letting go after a drag is not a click.
        if self.moving or self.dropped==GetTime() then return end
        if win and win:IsShown() then win:Hide() else S.open();S.show("Chats","Chats");S.locateShown() end
    end)
end
function S.drawLauncher()
    if S.set.launcher and not launcher then buildLauncher() end
    if launcher then launcher:SetShown(S.set.launcher) end
end
S.on("PLAYER_LOGIN",S.drawLauncher)

-- Keeps ages and sale prices current while the window is open.
local last=0
S.onTick(function(now) if win and win:IsShown() and now-last>1 then last=now;S.refresh() end end)
