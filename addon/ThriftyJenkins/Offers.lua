-- Offers: find everyone selling an item, then whisper them all with one click, for one item or every checked one.
local _,S=...
local GAP=2 -- seconds between whispers
local NO_PRICE="Enter an offer first."

-- Known flippers: sellers you listed in Settings, because they resell too. They are left out of every list of sellers.
-- Takes one name or several with commas. Returns how many were added and the names that cannot be right.
function S.addFlippers(text)
    local added,wrong=0,{}
    for name in text:gmatch("[^,;\n]+") do
        if S.noRealms() then name=name:gsub("%-"," ") end
        name=name:gsub("%s+"," "):match("^ ?(.-) ?$")
        if name~="" then
            -- Without a surname it would never match a seller.
            if S.noRealms() and not name:find(" ") then wrong[#wrong+1]=name
            else
                local key=S.playerKey(name)
                if not S.db.flippers[key] then
                    added=added+1
                    -- Typed in lower case it still reads like a name.
                    S.db.flippers[key]=name:gsub("^%l",string.upper):gsub(" %l",string.upper)
                end
            end
        end
    end
    S.recheckSellers()
    return added,wrong
end
function S.removeFlipper(key)
    S.db.flippers[key]=nil
    S.recheckSellers()
end
function S.flipperList()
    local list={}
    for key,name in pairs(S.db.flippers) do list[#list+1]={key=key,name=name} end
    table.sort(list,function(a,b) return a.key<b.key end)
    return list
end

-- Why this seller should not get an offer for the item, or nil.
function S.sellerBlock(row,offer,id)
    local key=S.playerKey(row.seller)
    if S.db.flippers[key] then return "Known flipper" end
    if S.db.blocked[key] then return "Do not contact" end
    local asked=S.askedBefore(id,row.seller)
    if asked and asked.no then return asked.no==true and "Said no before" or "Said no to "..S.money(asked.no) end
    local at=S.db.contacts[key]
    if at and S.now()-at<S.set.cooldown then
        return "Contacted "..S.waitText(math.max(60,S.now()-at)).." ago"
    end
    local t=S.thread(row.seller)
    if t and (t.state=="replied" or t.state=="agreed") then return "Conversation open" end
    if offer and row.price<=offer then return "Asks less than your offer" end
end

-- all keeps everyone found, so a flipper you take off the list is back at once.
local function sift(o)
    o.rows,o.flippers={},0
    for _,row in ipairs(o.all) do
        if S.db.flippers[S.playerKey(row.seller)] then o.flippers=o.flippers+1 else o.rows[#o.rows+1]=row end
    end
end
local function mark(o)
    sift(o)
    local n=0
    for _,row in ipairs(o.rows) do
        row.skip=S.sellerBlock(row,o.amount,o.id) or S.bulk and S.bulk.tried[S.playerKey(row.seller)] and "Already tried" or nil
        row.pick=not row.skip and not row.off and n<S.set.maxSellers
        if row.pick then n=n+1 end
    end
    o.count=n
end
-- After a setting changed. A run that is sending checks each seller again by itself.
function S.recheckSellers()
    if S.offer then if S.sending then sift(S.offer) else mark(S.offer) end end
    S.refresh()
end
function S.cooldownNote()
    if S.set.cooldown==0 then return "Sellers can get another offer right away. Change that in Settings." end
    return "Each seller gets one offer every "..S.waitText(S.set.cooldown)..". Change that in Settings."
end
function S.hiddenNote(o)
    if o.protected==o.hidden then return "WoW does not let addons read the seller of "..o.hidden.." listing(s)." end
    return "WoW has not sent the seller of "..o.hidden.." listing(s). Click the item to try again."
end
-- amount is nil for an item without a known resale value, until you type one.
-- plan is set when a bulk run asks: the price limit, the sellers you skipped by hand, and any for a favorite, which is
-- whispered whatever your limits as long as the offer does not lose money.
function S.findSellers(item,amount,plan)
    if S.sending or S.bulk and not plan then return end
    if not plan then S.bulkNote=nil end
    local localName=S.itemInfo(item.id)
    local o={id=item.id,item=item,amount=amount,all={},rows={},flippers=0,count=0,typed=plan and plan.typed}
    local before=S.row(item).why
    S.offer=o
    if S.db.variants[item.id] then o.status="This item has random suffixes, so its prices cannot be compared.";return S.refresh() end
    if not S.atAH then o.status="Open the auction house to find sellers.";return S.refresh() end
    if not localName and item.name:find("^Item %d+$") then o.status="Item name is still loading. Click the item again.";return S.refresh() end
    S.cancelSearches("Replaced")
    o.status,o.busy="Finding sellers...",true
    S.searchItem(item.id,localName or item.name,function(r,reason)
        o.busy=nil
        if S.offer~=o then return end
        if not r then o.status=reason;return end
        if r.variant then
            S.db.variants[item.id]=true
            S.rerank()
            o.status="This item has random suffixes, so its prices cannot be compared."
            return
        end
        S.live[item.id]={first=r.first,second=r.second,at=S.now()}
        S.noteListings(item.id,r)
        S.rerank()
        o.found,o.hidden,o.protected=true,r.hidden,r.protected
        local byKey={}
        for _,x in ipairs(r.rows) do
            if x.seller and not x.own then
                local k=S.playerKey(x.seller)
                -- Rows arrive cheapest first, so this keeps each seller's lowest ask.
                if not byKey[k] then
                    byKey[k]={seller=x.seller,price=x.price,qty=0,off=plan and plan.off[k]}
                    o.all[#o.all+1]=byKey[k]
                end
                byKey[k].qty=byKey[k].qty+x.qty
            end
        end
        -- The live prices replace the snapshot, unless you typed an amount.
        local q=S.row(item)
        -- A deal that no longer is one keeps the offer you clicked. A bulk run never offers more than the list showed then.
        if not o.typed then
            if plan then o.amount=plan.amount and q.offer and math.min(q.offer,plan.amount) or plan.amount
            elseif before or not q.why then o.amount=q.offer end
        end
        o.changed=q.why~=nil
        if plan and plan.any then
            local at=S.offerQuote(item,o.amount)
            o.changed=not o.typed and not (at and at.profit>=0)
        end
        mark(o)
        if #o.rows==0 then o.status=r.hidden>0 and S.hiddenNote(o) or o.flippers==0 and "Nobody else is selling this right now." or nil
        elseif q.why and before then o.status="Not a deal: "..q.why:lower()..". Check the numbers before sending."
        elseif q.why then o.status="Live prices no longer make this a good flip. Check the numbers before sending."
        else o.status=nil end
    end)
    S.refresh()
end
function S.setOffer(amount)
    local o=S.offer
    if not o or S.sending or S.bulk then return end
    o.amount,o.typed=amount,true
    if o.status==NO_PRICE then o.status=nil end
    mark(o)
    S.refresh()
end
-- The offer as a share of the lowest ask, in whole percent, or nil. nil in setPercent brings back the suggested offer.
function S.percent()
    local o=S.offer
    local ask=o and S.lowestAsk(o.item)
    return ask and o.amount and math.floor(o.amount/ask*100+.5) or nil
end
function S.setPercent(n)
    local o=S.offer
    local ask=o and S.lowestAsk(o.item)
    if not ask or S.sending or S.bulk then return end
    if n then
        if n>=1 and n<=100 then S.setOffer(math.max(100,S.nice(ask*n/100))) end
        return
    end
    o.amount,o.typed=S.row(o.item).offer,nil
    mark(o)
    S.refresh()
end
function S.toggleSeller(row)
    if S.sending or S.bulk or row.skip then return end
    row.off=row.pick or nil
    mark(S.offer)
    S.refresh()
end

-- What one copy sells for at the lowest ask and the most to pay for it, for a chat with an item, an offer and maybe their price.
function S.setLimits(t,item)
    local q=S.askQuote(item or S.items and S.items[t.id],t.offer)
    t.resale=q and q.resale or t.offer
    t.max=math.min(math.max(q and q.max or 0,t.offer),t.ask or math.huge)
end
local function start(o,row)
    local t=S.thread(row.seller)
    if not t then
        t={key=S.playerKey(row.seller),seller=row.seller,msgs={}}
        table.insert(S.threads(),1,t)
    end
    t.id,t.name,t.ask,t.offer=o.id,S.itemName(o.id,o.item.name),row.price,o.amount
    S.setLimits(t,o.item)
    t.state,t.was,t.intent,t.counter,t.unread="sending",nil,nil,nil,nil
    t.gone=nil
    local ok,why=S.whisper(t,S.fill(S.set.msgOffer,t,o.amount))
    if ok then S.db.contacts[t.key]=S.now() else t.state="closed" end
    S.touch(t)
    return ok,why
end

-- One click freezes the recipient list. Nobody is added while it is sending.
function S.whisperAll()
    local o=S.offer
    if S.sending or not o or not o.found then return end
    if not o.amount or o.amount<100 then o.status=NO_PRICE;return S.refresh() end
    if not S.bulk then S.bulkNote=nil end
    mark(o)
    local queue={}
    for _,row in ipairs(o.rows) do if row.pick then queue[#queue+1]=row end end
    if #queue==0 then return S.refresh() end
    S.sending={offer=o,queue=queue,at=0,done=0}
    S.refresh()
end
function S.stopSending(reason)
    if not S.sending then return end
    local s=S.sending
    S.sending=nil
    s.offer.status=reason or ("Stopped after "..s.done.." of "..#s.queue..".")
    mark(s.offer)
    S.refresh()
end
S.onTick(function(now)
    local s=S.sending
    if not s or now<s.at then return end
    local row=s.queue[s.done+1]
    if not row then return S.stopSending("Sent to "..s.done.." seller"..(s.done==1 and "" or "s")..". Replies show up in Chats.") end
    if not S.sellerBlock(row,s.offer.amount,s.offer.id) then
        local ok,why=start(s.offer,row)
        if not ok then
            S.stopSending(why.." Sent "..s.done.." of "..#s.queue..".")
            return S.stopBulk(why)
        end
        s.at=now+GAP
        if S.bulk then S.bulk.sent,S.bulk.tried[S.playerKey(row.seller)]=S.bulk.sent+1,true end
    end
    s.done=s.done+1
    S.refresh()
end)

-- Scan: the current lowest ask of every item in the list, 100 items per search ---
local BATCH,NOTE=100,20
-- The search only tells the lowest ask. The second lowest is what the resale value is held against, so it is never guessed too high.
local function setLowest(id,first)
    local item,live=S.items[id] or {},S.live[id]
    local was,after=live and live.first or item.ask,live and live.second or item.ask2
    S.live[id]={first=first,second=was and first<was and was or after and math.max(first,after) or nil,at=S.now()}
end
-- The auction house keeps gear under its item level and everything else under 0. The level is unknown until WoW has loaded the item.
local function levels(id)
    local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local class=get and select(6,get(id))
    local level=select(4,S.itemInfo(id)) or 0
    if class==2 or class==4 then return level,0 end
    return 0,level
end
local function plainKey(id,level) return {itemID=id,itemLevel=level,itemSuffix=0,battlePetSpeciesID=0} end
-- The price of one item for its graph. Unlike the scan this asks for the item itself, which leaves the results of your own
-- search in the auction house alone. Returns false when it has to be tried again in a moment.
local FRESH,triedAt=10,{}
function S.checkPrice(id)
    if not S.atAH then return true end
    if S.scan or S.bulk or S.sending or S.searching() then return false end
    local live,now=S.live[id],GetTime()
    if live and S.now()-live.at<FRESH or triedAt[id] and now-triedAt[id]<FRESH then return true end
    if S.mixed(S.items[id] or {id=id,name=S.itemInfo(id) or ""}) then return true end
    local level,other=levels(id)
    -- Not loaded yet. Asking for it loads it.
    local info=C_AuctionHouse.GetItemKeyInfo(plainKey(id,level))
    if not info then return false end
    if S.plain(info.isCommodity) then return true end
    triedAt[id],S.checking=now,id
    local prices=S.live
    local function read(r)
        if r and not r.first and other~=level then
            level=other
            return S.searchKey(plainKey(id,other),read)
        end
        S.checking=nil
        if r and r.first and S.live==prices then
            prices[id]={first=r.first,second=r.second,at=S.now()}
            S.redoRow(id)
        end
    end
    S.searchKey(plainKey(id,level),read)
    return true
end
-- Whether the sellers of the chats on screen still have their listing up, one item at a time, the open chat first.
local AGAIN,lookedAt=120,{}
S.onTick(function(now)
    if not S.atAH or S.scan or S.bulk or S.sending or S.searching() then return end
    for _,t in ipairs(S.watched and S.watched() or {}) do
        local id=t.id
        if id and not t.external and t.state~="agreed" and not S.isBought(t) and now-(lookedAt[id] or -AGAIN)>=AGAIN
            and not S.mixed(S.items[id] or {id=id,name=t.name or ""}) and S.itemInfo(id) then
            local level,other=levels(id)
            -- Without this the item is not loaded yet. Asking for it loads it, and meanwhile the next one goes first.
            local info=C_AuctionHouse.GetItemKeyInfo(plainKey(id,level))
            if info then
                lookedAt[id]=now
                -- Stackable items do not show their sellers.
                if S.plain(info.isCommodity) then return end
                local function read(r,reason)
                    -- Something you clicked went first.
                    if reason=="Replaced" then lookedAt[id]=nil end
                    if not r then return end
                    -- Nothing at all can also mean that it is kept under the other level.
                    if #r.rows==0 and other~=level then
                        level=other
                        return S.searchKey(plainKey(id,other),read,true)
                    end
                    S.noteListings(id,r)
                end
                return S.searchKey(plainKey(id,level),read,true)
            end
        end
    end
end)
function S.startScan()
    if S.scan or S.bulk or S.sending or not S.atAH then return end
    local todo={}
    for _,c in ipairs(S.shownDeals()) do
        -- One price says nothing about an item that comes with different random suffixes.
        if not S.mixed(c.item) then todo[#todo+1]={id=c.id} end
    end
    if #todo==0 then return end
    S.scanNote=nil
    S.scan={todo=todo,again={},at=0,total=#todo,found=0,missing=0}
    S.refresh()
end
function S.stopScan(reason)
    local s=S.scan
    if not s then return end
    S.scan=nil
    S.scanNote={at=S.now(),untilAt=GetTime()+NOTE,text=(reason and reason.." " or "").."Updated "..s.found.." of "..s.total.." lowest asks."
        ..(s.missing>0 and " "..s.missing.." not found." or "")}
    -- Sorted again only now, so that rows do not move under the cursor during the scan.
    S.rerank()
end
S.onTick(function(now)
    local note=S.scanNote
    if note and note.untilAt and now>note.untilAt then note.untilAt=nil;S.refresh() end
    local s=S.scan
    if not s then return end
    if not S.atAH then return S.stopScan("The auction house closed.") end
    if s.busy or S.searching() then return end
    -- What was not found is looked up once more under the other level.
    if s.at>=#s.todo and #s.again>0 then s.todo,s.again,s.at,s.second=s.again,{},0,true end
    if s.at>=#s.todo then return S.stopScan() end
    local keys,batch={},{}
    for i=s.at+1,math.min(s.at+BATCH,#s.todo) do
        local t=s.todo[i]
        local level,other=levels(t.id)
        if s.second and t.level==level then level=other end
        batch[#batch+1]=t
        if t.level~=level then
            t.next=level
            keys[#keys+1]={itemID=t.id,itemLevel=level,itemSuffix=0,battlePetSpeciesID=0}
        end
    end
    local function read(prices,reason)
        s.busy=nil
        if S.scan~=s then return end
        -- Clicking an item goes first. This batch is asked again after it.
        if reason=="Replaced" then return end
        if not prices then return S.stopScan(reason) end
        s.at=s.at+#batch
        for _,t in ipairs(batch) do
            t.level=t.next
            if prices[t.id] then s.found=s.found+1;setLowest(t.id,prices[t.id])
            elseif s.second then s.missing=s.missing+1
            else s.again[#s.again+1]=t end
        end
        S.refresh()
    end
    if #keys==0 then return read({}) end
    s.busy=true
    S.searchPrices(keys,read)
end)

-- Checked items, whispered one item after another ------------------------------
-- Items that dropped off the list or can no longer be checked do not count. Best deals first, because a seller gets only one offer.
-- Checked items stay checked while you search for the next one, so those the search leaves out count too.
function S.checkedItems()
    local list={}
    for _,c in ipairs(S.allDeals()) do if S.checked[c.id] and S.canCheck(c) then list[#list+1]=c end end
    return list
end
function S.checkItem(id)
    if not S.bulk then S.checked[id]=not S.checked[id] or nil end
    S.refresh()
end
function S.checkAll(on)
    if not S.bulk then
        -- With a search only the items it found change.
        if S.dealsQuery=="" then S.checked={} end
        for _,c in ipairs(S.shownDeals()) do S.checked[c.id]=on and S.canCheck(c) or nil end
    end
    S.refresh()
end

local function plural(n,word) return n.." "..word..(n==1 and "" or "s") end
function S.whisperChecked()
    if S.sending or S.bulk then return end
    if not S.atAH then S.bulkNote="Open the auction house to find sellers.";return S.refresh() end
    local queue={}
    for _,c in ipairs(S.checkedItems()) do
        local plan={item=c.item,amount=c.offer,off={},any=S.dealsView=="Favorites"}
        -- Keep the price you typed and the sellers you skipped for the item that is open.
        local o=S.offer
        if o and o.id==c.id then
            if o.typed then plan.amount,plan.typed=o.amount,true end
            for _,row in ipairs(o.rows) do if row.off then plan.off[S.playerKey(row.seller)]=true end end
        end
        queue[#queue+1]=plan
    end
    if #queue==0 then return end
    S.stopScan("Stopped.")
    S.bulkNote=nil
    S.bulk={queue=queue,at=0,sent=0,items=0,skipped=0,failed=0,tried={}}
    S.refresh()
end
-- Items not reached yet stay checked, so another click continues.
function S.stopBulk(reason)
    local b=S.bulk
    if not b then return end
    S.stopSending()
    S.bulk=nil
    S.bulkNote=(reason and reason.." " or "").."Sent "..plural(b.sent,"offer").." for "..plural(b.items,"item").."."
        ..(b.skipped>0 and " Skipped "..b.skipped.." without new sellers or a good price." or "")
        ..(b.failed>0 and " "..b.failed.." could not be searched and stayed checked." or "")
    S.refresh()
end
S.onTick(function()
    local b=S.bulk
    if not b then return end
    local o=b.offer
    if o and S.offer~=o then return S.stopBulk("Stopped because the market changed.") end
    if S.sending or o and o.busy then return end
    if o and not b.whispered then
        if o.found and not o.changed and o.count>0 then
            b.whispered,b.before=true,b.sent
            return S.whisperAll()
        end
        if o.found or S.db.variants[o.id] then b.skipped=b.skipped+1;S.checked[o.id]=nil
        else b.failed=b.failed+1 end
    elseif o then
        if b.sent>b.before then b.items=b.items+1 else b.skipped=b.skipped+1 end
        S.checked[o.id]=nil
    end
    local plan=b.queue[b.at+1]
    if not plan then return S.stopBulk() end
    if not S.atAH then return S.stopBulk("The auction house closed.") end
    b.at,b.whispered=b.at+1,nil
    S.findSellers(plan.item,plan.amount,plan)
    b.offer=S.offer
end)
