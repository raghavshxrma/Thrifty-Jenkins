-- Stock: remembers what you paid, checks COD mail against the deal, and relists.
local _,S=...
local A=C_AuctionHouse

function S.lots()
    S.db.lots[S.me]=S.db.lots[S.me] or {}
    return S.db.lots[S.me]
end
function S.recordBuy(id,name,cost,qty,from)
    local lots=S.lots()
    table.insert(lots,1,{id=id,name=name,cost=math.floor(cost/qty+.5),qty=qty,from=from,at=S.now()})
    while #lots>2000 do table.remove(lots) end
    local t=from and S.thread(from)
    if t and t.id==id then t.state,t.unread,t.intent,t.counter="bought",nil,nil,nil;S.touch(t) end
    S.historyChanged()
    S.print("Bought "..S.itemName(id,name)..(qty>1 and " x"..qty or "").." for "..S.money(cost)..". It is ready on the Sell tab.")
    S.refresh()
end
-- Purchases of the last 60 days with copies left, newest first. Sales use up the oldest purchase first, so what is still in the
-- bags is the newest: older copies are sold, or on the auction house.
local function unsold(id)
    local list={}
    for _,l in ipairs(S.lots()) do
        local left=l.id==id and S.now()-l.at<60*86400 and S.lotLeft(l) or 0
        if left>0 then list[#list+1]={lot=l,left=left} end
    end
    return list
end
-- What you paid for the newest copy you still have, or for the oldest, which is the one on the auction house. nil without a purchase.
function S.cost(id,oldest)
    local list=unsold(id)
    local p=list[oldest and #list or 1]
    return p and p.lot.cost
end

-- COD mail ------------------------------------------------------------------
local function idOf(link) return link and tonumber(link:match("item:(%d+)")) end
local function readCOD(i)
    local _,_,sender,_,_,cod=GetInboxHeaderInfo(i)
    if not sender or not cod or cod<=0 then return end
    local mail={sender=sender,cod=cod,qty=0}
    for slot=1,(ATTACHMENTS_MAX_RECEIVE or 16) do
        local name,_,_,count=GetInboxItem(i,slot)
        if name then
            local id=idOf(GetInboxItemLink(i,slot))
            if mail.id and mail.id~=id then mail.mixed=true end
            mail.id,mail.name,mail.qty=id,name,mail.qty+(count or 1)
        end
    end
    return mail
end
-- Compares every COD from someone you dealt with to what you agreed.
S.on("MAIL_INBOX_UPDATE",function()
    for _,t in ipairs(S.threads()) do t.mail=nil end
    for i=1,GetInboxNumItems() do
        local m=readCOD(i)
        local t=m and S.thread(m.sender)
        if t and not S.isBought(t) then
            local good=not m.mixed and m.id==t.id and m.qty>=1 and m.cod<=t.offer*m.qty
            t.mail={good=good,text=good and ("COD arrived and matches: "..S.money(m.cod).." for "..m.qty.."x "..m.name..".")
                or ("CAREFUL: the COD is "..S.money(m.cod).." for "..m.qty.."x "..(m.name or "nothing")..". You agreed "..S.money(t.offer).." for "..t.name..".")}
            local seen=t.mail.text
            if t.warned~=seen then t.warned=seen;S.print(S.shortName(t.seller)..": "..seen) end
        end
    end
    S.refresh()
end)
-- Watch the money leave before recording, because a COD can still be refused.
local paying
local function payCOD(i)
    local m=readCOD(i)
    if m and m.id and not m.mixed then paying={mail=m,money=GetMoney(),at=GetTime()} end
end
if hooksecurefunc and TakeInboxItem then hooksecurefunc("TakeInboxItem",payCOD) end

-- Trades --------------------------------------------------------------------
local trade
local function readTrade()
    local got,id,name,qty,mixed={},nil,nil,0,false
    for slot=1,(MAX_TRADABLE_ITEMS or 6) do
        if GetTradePlayerItemLink(slot) then return end
        local link=GetTradeTargetItemLink(slot)
        if link then
            local n,_,count=GetTradeTargetItemInfo(slot)
            local this=idOf(link)
            if id and id~=this then mixed=true end
            id,name,qty=this,n,qty+(count or 1)
        end
    end
    local paid=GetPlayerTradeMoney() or 0
    if not id or mixed or paid<=0 then return end
    got.id,got.name,got.qty,got.cost=id,name,qty,paid
    return got
end
-- What you give for gold alone: {items={{id,name,qty}...},gold}, one entry per item. Slot 7 is only shown, not traded.
local function readSale()
    local gold=tonumber(S.plain(GetTargetTradeMoney()) or 0) or 0
    if gold<=0 or (GetPlayerTradeMoney() or 0)>0 then return end
    local items,by={},{}
    for slot=1,(MAX_TRADABLE_ITEMS or 6) do
        if GetTradeTargetItemLink(slot) then return end
        local id=idOf(S.plain(GetTradePlayerItemLink(slot)))
        if id then
            local name,_,n=GetTradePlayerItemInfo(slot)
            local x=by[id]
            if not x then x={id=id,name=S.plain(name) or S.itemName(id),qty=0};by[id]=x;items[#items+1]=x end
            x.qty=x.qty+(S.plain(n) or 1)
        end
    end
    return items[1] and {items=items,gold=gold}
end
-- The name of the player in the trade window, as chats have it. On WoW Forever UnitName gives the surname in place of the realm.
local function partner()
    local names={}
    local function try(name) if name and name~="" then names[#names+1]=name end end
    local name,second=UnitName("NPC")
    name,second=S.plain(name),S.plain(second)
    if name and second and second~="" then try(name..(S.noRealms() and " " or "-")..second) end
    try(GetUnitName and S.plain((GetUnitName("NPC",true))))
    -- Without a second part, the title of the trade window may still have the full name.
    if not second or second=="" then
        local title=TradeFrameRecipientNameText and S.plain(TradeFrameRecipientNameText:GetText())
        try(title and title:gsub("%s*%(%*%)$",""))
        try(name)
    end
    for _,x in ipairs(names) do if S.thread(x) then return x end end
    return names[1]
end
S.on("TRADE_SHOW",function()
    trade={from=partner(),at=GetTime()}
    S.refresh()
end)
-- The name can arrive a moment after the window.
local nextLook=0
S.onTick(function(now)
    if not trade or trade.closed or now-trade.at>5 or now<nextLook or trade.from and S.thread(trade.from) then return end
    nextLook=now+.5
    trade.from=partner() or trade.from
    S.refresh()
end)
-- Purchases saved before the surname was understood.
S.on("PLAYER_LOGIN",function()
    if not S.noRealms() then return end
    for _,l in ipairs(S.lots()) do if l.from and not l.from:find(" ",1,true) then l.from=l.from:gsub("%-"," ",1) end end
end)
-- While the trade window is open: the chat with that player, if there is one, and what is in the trade as readTrade returns it.
function S.trading()
    local t=trade and not trade.closed and not trade.hidden and trade.from and S.thread(trade.from)
    if t then return t,readTrade() end
end
function S.hideTradeChat()
    if trade then trade.hidden=true end
    S.refresh()
end
local function checkTrade()
    if not trade then return end
    trade.offer,trade.sale=readTrade(),readSale()
    local t=trade.from and S.thread(trade.from)
    if t and t.state=="agreed" and trade.offer and not trade.warned and (trade.offer.id~=t.id or trade.offer.cost>t.offer*trade.offer.qty) then
        trade.warned=true
        S.print("|cffff5555CAREFUL|r  You agreed "..S.money(t.offer).." for "..t.name..". This trade is "..S.money(trade.offer.cost).." for "..trade.offer.name..".")
    end
end
-- The final 0,0 update can arrive after the slots are cleared, so keep the last accepted view.
S.on("TRADE_ACCEPT_UPDATE",function(mine,theirs) if mine==1 or theirs==1 then checkTrade() end end)
S.on("TRADE_TARGET_ITEM_CHANGED",checkTrade)
S.on("TRADE_CLOSED",function() if trade then trade.closed=GetTime();S.refresh() end end)
S.on("UI_INFO_MESSAGE",function(_,text)
    text=S.plain(text)
    if trade and text and text==ERR_TRADE_COMPLETE then
        local o=trade.offer
        if not (trade.closed and GetTime()-trade.closed>5) then
            if o then S.recordBuy(o.id,o.name,o.cost,o.qty,trade.from)
            elseif trade.sale then S.recordTrade(trade.sale.items,trade.sale.gold,trade.from) end
        end
        trade=nil
    end
end)

-- Auction house purchases, for sellers who relist at the agreed price ---------
local bid
if hooksecurefunc and A and A.PlaceBid then
    hooksecurefunc(A,"PlaceBid",function(auction,amount)
        local ok,info=pcall(A.GetAuctionInfoByID,auction)
        local id=ok and info and info.itemKey and S.plain(info.itemKey.itemID)
        bid=id and S.plain(info.buyoutAmount)==amount and {auction=auction,id=id,cost=amount} or nil
    end)
end
S.on("AUCTION_HOUSE_PURCHASE_COMPLETED",function(auction)
    if bid and bid.auction==auction then S.recordBuy(bid.id,S.itemName(bid.id),bid.cost,1);bid=nil end
end)

-- Selling -------------------------------------------------------------------
S.sale={rows={},all=false}
local prices={} -- item key text -> live result
local typed={}  -- copy -> your price
local bought={} -- copy -> its purchase
local function silver(price)
    if A.SupportsCopperValues and A.SupportsCopperValues() then return math.max(1,math.floor(price)) end
    return math.max(100,math.floor(price/100)*100)
end
-- Lowest price that returns your cost after the cut.
function S.floorPrice(cost) return cost and math.ceil(cost/.95/100)*100 end
-- The price to list for: just below the lowest listing of others, as soon as that is known. The usual price only counts when nobody
-- else is selling the item.
function S.salePrice(id,cost,live)
    if not live then return nil,"Looking up the lowest price" end
    if live.failed then return nil,"The lowest price could not be loaded" end
    local item=S.items[id]
    local floor=S.floorPrice(cost)
    local usual=item and (item.typical or item.average)
    local price,note
    if live.first then
        price=silver(live.first-1)
        note="Undercuts "..S.money(live.first)
        if live.own and live.own<=live.first then price,note=live.own,"Matches your own listing" end
        if usual and price>usual*1.5 then note=note..", usual price "..S.money(silver(usual)) end
    elseif usual then price,note=silver(usual*1.1),"No competition. Usual price plus 10%" end
    if price and floor and price<floor then return floor,"Market is below your cost. Consider waiting",true end
    return price,note
end

-- What you have listed, the most profit first: id, name, price for one, qty, and cost and profit for all of it. Those two are
-- missing without a purchase of every copy. sold is true for those whose gold you did not take yet, and ready once it is in the
-- mailbox. Also returns the profit of all others together, how many of those it leaves out, how many there are, the profit of the
-- sold ones, and how much of that is ready.
-- The oldest purchases are the ones on the auction house: first those that sold, then those whose time ends first.
function S.listed()
    local list,pools={},{}
    local function take(from,sold,order)
        for _,l in ipairs(from) do list[#list+1]={id=l.id,name=l.name,price=l.price,qty=l.qty,sold=sold,ready=sold and S.isDelivered(l),auction=l.auction,till=l.till,order=l[order],at=#list+1} end
    end
    take(S.sales(),true,"at");take(S.listings(),false,"till")
    table.sort(list,function(a,b)
        if a.sold~=b.sold then return a.sold end
        if a.order~=b.order then return a.order<b.order end
        return a.at<b.at
    end)
    -- The purchases of those in the mailbox are already used up.
    for _,e in ipairs(S.log()) do if e.mail then local l=S.saleRow(e,#list+1);l.sold,l.ready,l.done=true,true,true;list[#list+1]=l end end
    local total,unknown,count,coming,ready=0,0,0,nil,nil
    for _,l in ipairs(list) do
        if not l.done then
            pools[l.id]=pools[l.id] or unsold(l.id)
            local pool,need,cost=pools[l.id],l.qty,0
            while need>0 and pool[1] do
                local p=pool[#pool]
                local n=math.min(need,p.left)
                need,cost,p.left=need-n,cost+n*p.lot.cost,p.left-n
                if p.left==0 then table.remove(pool) end
            end
            if need==0 then l.cost=cost end
            l.profit=l.cost and l.price and S.net(l.price*l.qty)-l.cost or nil
        end
        if l.sold then
            coming=l.profit and (coming or 0)+l.profit or coming
            if l.ready then ready=l.profit and (ready or 0)+l.profit or ready end
        else
            count=count+1
            if l.profit then total=total+l.profit else unknown=unknown+1 end
        end
    end
    table.sort(list,function(a,b)
        if (a.profit~=nil)~=(b.profit~=nil) then return a.profit~=nil end
        if a.profit~=b.profit then return a.profit>b.profit end
        if a.price~=b.price then return (a.price or 0)>(b.price or 0) end
        return a.at<b.at
    end)
    return list,total,unknown,count,coming,ready
end

-- Gives each copy of an item its own purchase. A copy keeps the one it had, so listing one does not change what the others cost.
local function share(copies)
    local pool,rest,need=unsold(copies[1].id),{},0
    for _,g in ipairs(copies) do
        for _,p in ipairs(pool) do
            if g.qty==1 and p.lot==bought[g.copy] and p.left>0 then g.cost,p.left=p.lot.cost,p.left-1;break end
        end
        if not g.cost then rest[#rest+1]=g;need=need+g.qty end
    end
    local units={}
    for _,p in ipairs(pool) do
        while p.left>0 and #units<need do table.insert(units,1,p.lot);p.left=p.left-1 end
    end
    for _,g in ipairs(rest) do
        local total,n,lot=0,0,nil
        while n<g.qty and units[1] do lot=table.remove(units,1);total,n=total+lot.cost,n+1 end
        g.cost=n>0 and math.floor(total/n+.5) or nil
        bought[g.copy]=lot
    end
end
-- One row for each copy, so that each can have its own price.
function S.scanBags()
    local found,copies={},{}
    if S.atAH then
        for bag=0,(NUM_BAG_SLOTS or 4) do
            for slot=1,C_Container.GetContainerNumSlots(bag) do
                local info=C_Container.GetContainerItemInfo(bag,slot)
                if info and info.itemID and not info.isBound and not info.isLocked then
                    if S.sale.all or S.cost(info.itemID) then
                        local where=ItemLocation:CreateFromBagAndSlot(bag,slot)
                        if A.IsSellItemValid(where,false) and A.GetItemCommodityStatus(where)==Enum.ItemCommodityStatus.Item then
                            local key=A.GetItemKeyFromItem(where)
                            local text=S.itemKeyText(key)
                            if text then
                                -- The id of the copy itself stays the same when it moves to another slot.
                                local copy=C_Item and C_Item.GetItemGUID and C_Item.GetItemGUID(where) or info.itemID..":"..bag..":"..slot
                                local g={copy=copy,text=text,key=key,id=info.itemID,name=info.itemName,qty=info.stackCount or 1,bag=bag,slot=slot,at=#found+1}
                                found[g.at]=g
                                copies[g.id]=copies[g.id] or {}
                                table.insert(copies[g.id],g)
                            end
                        end
                    end
                end
            end
        end
    end
    for _,list in pairs(copies) do share(list) end
    local order={}
    for _,g in ipairs(found) do if g.cost or S.sale.all then order[#order+1]=g end end
    for _,g in ipairs(order) do
        local live=prices[g.text]
        g.live=live
        g.price,g.note,g.below=S.salePrice(g.id,g.cost,live)
        if typed[g.copy] then
            g.price,g.note=typed[g.copy],"Your price"
            g.below=g.cost and g.price<S.floorPrice(g.cost)
        end
    end
    -- Bought items first, then the most valuable.
    table.sort(order,function(a,b)
        if (a.cost~=nil)~=(b.cost~=nil) then return a.cost~=nil end
        if (a.price or 0)~=(b.price or 0) then return (a.price or 0)>(b.price or 0) end
        if a.text~=b.text then return a.text<b.text end
        return a.at<b.at
    end)
    S.sale.rows=order
    return order
end
-- Looks up live prices for the list, one item at a time, while the Sell tab is open.
-- first is the copy whose item goes before the others.
function S.pricePass(first)
    if not S.atAH or S.searching() or S.sending or S.bulk or S.sale.posting then return end
    local order={}
    for _,g in ipairs(S.sale.rows) do if g.copy==first then table.insert(order,1,g) else order[#order+1]=g end end
    for _,g in ipairs(order) do
        local p=prices[g.text]
        if not p or S.now()-p.at>120 then
            S.searchKey(g.key,function(r,reason)
                local own
                for _,x in ipairs(r and r.rows or {}) do if x.own then own=math.min(own or x.price,x.price) end end
                prices[g.text]={at=S.now(),first=r and r.first,own=own,rows=r and r.rows,failed=not r and reason or nil}
            end)
            return
        end
    end
end
function S.setSalePrice(g,price)
    typed[g.copy]=price and silver(price) or nil
    S.refresh()
end
function S.ready(g) return g.price and g.price>0 and (typed[g.copy] or (g.live and not g.live.failed and not g.below)) and true or false end
function S.nextSale()
    for _,g in ipairs(S.sale.rows) do if S.ready(g) and (g.cost or typed[g.copy]) then return g end end
end

-- Must run from a click. WoW requires one for every listing.
function S.post(g)
    local s=S.sale
    if s.posting and not s.posting.confirm then return end
    local where=ItemLocation:CreateFromBagAndSlot(g.bag,g.slot)
    local info=C_Container.GetContainerItemInfo(g.bag,g.slot)
    if not S.atAH or not info or info.itemID~=g.id or info.isLocked then s.status="Your bags changed. Try again.";return S.refresh() end
    local p=s.posting
    if p and (p.copy~=g.copy or p.price~=g.price) then s.posting,p=nil,nil end
    local qty=p and p.qty or math.max(1,math.min(g.qty,A.GetAvailablePostCount(where) or 1))
    local deposit=p and p.deposit or not p and S.deposit(g,qty) or nil
    local fn=p and A.ConfirmPostItem or A.PostItem
    local ok,confirm=pcall(fn,where,S.set.duration,qty,nil,g.price)
    if not ok then s.posting,s.status=nil,"WoW refused the listing. Check the price and try again.";return S.refresh() end
    s.posting={copy=g.copy,text=g.text,key=g.key,id=g.id,name=g.name,cost=g.cost,deposit=deposit,price=g.price,qty=qty,at=GetTime(),confirm=not p and confirm or nil}
    s.status=s.posting.confirm and "WoW wants you to confirm this price. Click again to list it." or "Listing "..g.name.."..."
    S.refresh()
end
function S.deposit(g,qty)
    local ok,cost=pcall(A.CalculateItemDeposit,ItemLocation:CreateFromBagAndSlot(g.bag,g.slot),S.set.duration,qty or g.qty)
    return ok and cost or nil
end
S.on("AUCTION_HOUSE_AUCTION_CREATED",function()
    local p=S.sale.posting
    if not p then return end
    S.recordListing(p)
    S.addListing(p)
    S.sale.status="Listed "..p.name..(p.qty>1 and " x"..p.qty or "").." for "..S.money(p.price)..(p.qty>1 and " each." or ".")
    typed[p.copy]=nil
    prices[p.text]=nil
    S.sale.posting=nil
    S.refresh()
end)
local function failed()
    if S.sale.posting then S.sale.posting,S.sale.status=nil,"WoW did not list the item. Check the error message and try again.";S.refresh() end
end
S.on("AUCTION_HOUSE_POST_ERROR",failed)
S.on("AUCTION_HOUSE_SHOW_ERROR",failed)
S.on("AUCTION_HOUSE_CLOSED",function() S.sale.posting=nil;prices={} end)
S.on("BAG_UPDATE_DELAYED",function() S.refresh() end)

S.onTick(function(now)
    if paying then
        if GetMoney()<=paying.money-paying.mail.cod then
            local m=paying.mail
            paying=nil
            S.recordBuy(m.id,m.name,m.cod,m.qty,m.sender)
        elseif now-paying.at>10 then paying=nil end
    end
    local p=S.sale.posting
    if p and not p.confirm and now-p.at>10 then
        S.sale.posting,S.sale.status=nil,"No answer from the auction house. Check your auctions before listing again."
        S.refresh()
    end
end)
