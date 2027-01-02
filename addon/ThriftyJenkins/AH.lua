-- AH: one queued reader for live auction house listings.
local _,S=...
local A=C_AuctionHouse
local jobs,job={},nil
local drain -- until when an answer to a dropped price search may still arrive
S.atAH=false

local function key(k)
    if not k or not S.plain(k.itemID) then return end
    return table.concat({k.itemID,S.plain(k.itemLevel) or 0,S.plain(k.itemSuffix) or 0,S.plain(k.battlePetSpeciesID) or 0},"/")
end
S.itemKeyText=key

local function finish(result,reason)
    local done=job
    job=nil
    if done then done.callback(result,reason,done.counts) end
    S.refresh()
end
local function wait(phase)
    job.phase=phase
    job.deadline=GetTime()+8
end

-- WoW often sends listings before it has looked up who posted them, so a seller can be
-- blank at first. Wait for the names, then ask once more before calling a seller hidden.
local NAME_WAIT,NAME_POLL,QUICK=2.5,.5,.8

-- Finds every listing of an item. callback(result) or callback(nil,reason).
-- result: rows={{seller,price,qty,own,auction}} cheapest first, hidden, protected, variant, first, second, and partial if there were too many to read
function S.searchItem(id,name,callback)
    jobs[#jobs+1]={id=id,name=name,callback=callback,names=true,keys={},seen={},auctions={},index=0,pages=0,phase="browse"}
end
-- Same, for one exact item, such as the one in a bag. names waits for the sellers too, or only a moment if it is "quick". stack is true for a stackable item, which
-- the auction house keeps apart. Its rows can hold several sellers at one price: then sellers is their number, without a name.
function S.searchKey(itemKey,callback,names,stack)
    jobs[#jobs+1]={id=itemKey.itemID,callback=callback,names=not stack and names or nil,stack=stack,keys={itemKey},seen={},auctions={},index=1,pages=0,phase="item"}
end
-- The lowest ask of up to 100 items at once, without their sellers. callback(prices) with prices[itemID], or callback(nil,reason).
-- An item that is not listed under exactly the given key is missing from prices. The third value has how many copies are listed of each,
-- or is nil if WoW does not say.
function S.searchPrices(keys,callback)
    jobs[#jobs+1]={ask=keys,prices={},callback=callback,keys={},pages=0,phase="prices"}
end
function S.cancelSearches(reason)
    local old=jobs
    jobs={}
    -- The next search must not take that answer for its own.
    if job and job.ask and job.phase=="waitBrowse" then drain=GetTime()+2 end
    if job then finish(nil,reason) end
    for _,j in ipairs(old) do j.callback(nil,reason) end
end
function S.searching() return job~=nil or #jobs>0 end

local function complete()
    local rows,hidden,protected={},0,0
    for id,l in pairs(job.auctions) do
        if job.stack and #l.sellers>1 then rows[#rows+1]={sellers=#l.sellers,price=l.price,qty=l.qty,own=l.own}
        else for _,name in ipairs(l.sellers) do rows[#rows+1]={seller=name,price=l.price,qty=l.qty,own=l.own,auction=id} end end
        if #l.sellers==0 then
            rows[#rows+1]={price=l.price,qty=l.qty,own=l.own,auction=id}
            if not l.own then
                hidden=hidden+1
                if l.protected then protected=protected+1 end
            end
        end
    end
    table.sort(rows,function(a,b)
        if a.price~=b.price then return a.price<b.price end
        return (a.seller or "")<(b.seller or "")
    end)
    local first,second
    for _,r in ipairs(rows) do
        if not r.own then
            if not first then
                first=r.price
                if r.qty>1 then second=r.price end
            elseif not second then second=r.price end
        end
    end
    finish({rows=rows,hidden=hidden,protected=protected,variant=job.variant,first=first,second=second,partial=job.partial})
end

local function send(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then finish(nil,"The auction house refused the search.") end
    return ok
end

local function readPrices()
    local prices,counts=job.prices,{}
    for _,r in ipairs(A.GetBrowseResults() or {}) do
        local k,price=r.itemKey,S.plain(r.minPrice)
        -- Random suffixes are different items, so their prices do not count.
        if key(k) and price and price>0 and (S.plain(k.itemSuffix) or 0)==0 then
            prices[k.itemID]=math.min(prices[k.itemID] or price,price)
            local n=S.plain(r.totalQuantity)
            if n then counts[k.itemID]=(counts[k.itemID] or 0)+n else job.uncounted=true end
        end
    end
    if not A.HasFullBrowseResults() and job.pages<5 then return wait("moreBrowse") end
    if not job.uncounted then job.counts=counts end
    finish(prices)
end
local function readBrowse()
    for _,r in ipairs(A.GetBrowseResults() or {}) do
        local k=r.itemKey
        local text=key(k)
        if text and k.itemID==job.id and not job.seen[text] then
            job.seen[text]=true
            if (S.plain(k.itemSuffix) or 0)~=0 then job.variant=true end
            local info=A.GetItemKeyInfo(k)
            if info and S.plain(info.isCommodity) then return finish(nil,"Stackable items do not show their sellers.") end
            job.keys[#job.keys+1]=k
        end
    end
    if not A.HasFullBrowseResults() and job.pages<5 then return wait("moreBrowse") end
    if not A.HasFullBrowseResults() then job.partial=true end
    if #job.keys==0 then return complete() end
    job.index,job.pages=1,0
    wait("item")
end

local function readSellers(r)
    local sellers={}
    local owners=S.plain(r.owners)
    local protected=owners==nil and r.owners~=nil
    for _,owner in ipairs(type(owners)=="table" and owners or {}) do
        local name=S.plain(owner)
        if name==nil then protected=true
        elseif type(name)=="string" and name:find("%S") then sellers[#sellers+1]=name end
    end
    return sellers,protected
end
-- The results of the search that is running, for a stackable item or any other.
local function resultCount(k) if job.stack then return A.GetNumCommoditySearchResults(k.itemID) end return A.GetNumItemSearchResults(k) end
local function allRead(k) if job.stack then return A.HasFullCommoditySearchResults(k.itemID) end return A.HasFullItemSearchResults(k) end
local function result(k,i)
    if not job.stack then
        local r=A.GetItemSearchResultInfo(k,i)
        return r,r and S.plain(r.auctionID),r and S.plain(r.buyoutAmount)
    end
    local r=A.GetCommoditySearchResultInfo(k.itemID,i)
    return r,r and i,r and S.plain(r.unitPrice)
end
-- Safe to repeat: a later read only adds what an earlier one was missing.
local function readListings(k)
    local missing=false
    for i=1,resultCount(k) do
        local r,id,price=result(k,i)
        if id and price and price>0 then
            local l=job.auctions[id]
            if not l then
                l={price=price,qty=S.plain(r.quantity) or 1,sellers={},
                    own=(S.plain(r.containsOwnerItem) or S.plain(r.containsAccountItem)) and true or false}
                job.auctions[id]=l
            end
            if #l.sellers==0 then l.sellers,l.protected=readSellers(r) end
            -- Protected names never become readable, so there is no point waiting for them.
            if #l.sellers==0 and not l.own and not l.protected then missing=true end
        end
    end
    return missing
end
local function nextKey()
    if not allRead(job.keys[job.index]) then job.partial=true end
    job.index,job.pages,job.nameEnd,job.asked=job.index+1,0,nil,nil
    if job.keys[job.index] then wait("item") else complete() end
end
local function readItem()
    local k=job.keys[job.index]
    local missing=readListings(k)
    if job.phase~="names" and not allRead(k) and job.pages<5 then return wait("moreItem") end
    if not missing or not job.names then return nextKey() end
    local now=GetTime()
    job.nameEnd=job.nameEnd or now+(job.names=="quick" and QUICK or NAME_WAIT)
    if now<job.nameEnd then
        wait("names")
        job.nextRead=now+NAME_POLL
    elseif not job.asked and job.names~="quick" then
        -- A second search is what clicking the item again by hand would do.
        job.asked,job.nameEnd,job.pages=true,nil,0
        wait("item")
    else nextKey() end
end

S.onTick(function(now)
    if not job then
        if not jobs[1] or drain and now<drain and S.atAH then return end
        if not S.atAH then return S.cancelSearches("Open the auction house first.") end
        job=table.remove(jobs,1)
        job.deadline=now+30
    end
    if now>job.deadline then
        if job.retried then return finish(nil,"The auction house did not answer. Try again.") end
        job.retried=true
        job.pages=0
        wait(job.ask and "prices" or #job.keys>0 and "item" or "browse")
    end
    local phase=job.phase
    if phase=="names" then
        if now>=job.nextRead then readItem() end
        return
    end
    if phase=="waitBrowse" or phase=="waitItem" or not A.IsThrottledMessageSystemReady() then return end
    if phase=="browse" then
        wait("waitBrowse")
        send(A.SendBrowseQuery,{searchString=job.name,filters={},itemClassFilters={},
            sorts={{sortOrder=Enum.AuctionHouseSortOrder.Price,reverseSort=false}}})
    elseif phase=="prices" then
        wait("waitBrowse")
        send(A.SearchForItemKeys,job.ask,{{sortOrder=Enum.AuctionHouseSortOrder.Price,reverseSort=false}})
    elseif phase=="moreBrowse" then
        job.pages=job.pages+1
        wait("waitBrowse")
        send(A.RequestMoreBrowseResults)
    elseif phase=="item" then
        wait("waitItem")
        send(A.SendSearchQuery,job.keys[job.index],{{sortOrder=Enum.AuctionHouseSortOrder.Buyout,reverseSort=false}},true)
    elseif phase=="moreItem" then
        job.pages=job.pages+1
        wait("waitItem")
        if job.stack then send(A.RequestMoreCommoditySearchResults,job.id) else send(A.RequestMoreItemSearchResults,job.keys[job.index]) end
    end
end)

local function onBrowse()
    drain=nil
    if job and job.phase=="waitBrowse" then if job.ask then readPrices() else readBrowse() end end
end
S.on("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",onBrowse)
S.on("AUCTION_HOUSE_BROWSE_RESULTS_ADDED",onBrowse)
local function onItem(k)
    if job and not job.stack and (job.phase=="waitItem" or job.phase=="names") and key(k)==key(job.keys[job.index]) then readItem() end
end
S.on("ITEM_SEARCH_RESULTS_UPDATED",onItem)
S.on("ITEM_SEARCH_RESULTS_ADDED",onItem)
local function onStack(id) if job and job.stack and job.phase=="waitItem" and id==job.id then readItem() end end
S.on("COMMODITY_SEARCH_RESULTS_UPDATED",onStack)
S.on("COMMODITY_SEARCH_RESULTS_ADDED",onStack)

-- Your own auctions, so that a whisper about one of them is recognized -------------
-- Kept for each character: id, name, price for one, qty, till, when the auction ends, key, what the auction house files it under,
-- and auction, its number, which a new one gets once the list is read again.
function S.listings()
    local list,now={},S.now()
    for _,l in ipairs(S.db.mine[S.me] or {}) do if l.till>now then list[#list+1]=l end end
    return list
end
local wantOwned=false
function S.addListing(p)
    local list=S.listings()
    table.insert(list,1,{id=p.id,name=p.name,price=p.price,qty=p.qty,key=p.key,till=S.now()+86400})
    S.db.mine[S.me]=list
    wantOwned=true
end
S.onTick(function()
    if not wantOwned or not S.atAH or S.searching() or not A.IsThrottledMessageSystemReady() then return end
    wantOwned=false
    if A.QueryOwnedAuctions then pcall(A.QueryOwnedAuctions,{}) end
end)
-- Also for auctions listed or cancelled in the game's own window.
local function changed() wantOwned=true end
S.on("AUCTION_HOUSE_AUCTION_CREATED",changed)
S.on("AUCTION_CANCELED",changed)
local pulled={} -- the numbers of auctions you cancelled, because WoW can repeat an old list that still has them
local function copyKey(k) return {itemID=S.plain(k.itemID),itemLevel=S.plain(k.itemLevel) or 0,itemSuffix=S.plain(k.itemSuffix) or 0,battlePetSpeciesID=S.plain(k.battlePetSpeciesID) or 0} end
-- Auctions that sold and whose gold was not seen in the mailbox yet, oldest first: like a listing, with at, when it sold,
-- sure if WoW named the auction and not only the item, and till, when its gold arrives.
local DELIVERY,ARRIVES,TWICE=3600,7200,5 -- seconds: gold is in the mail an hour after the sale, and one sale can be announced twice at once
function S.sales()
    S.db.sales[S.me]=S.db.sales[S.me] or {}
    return S.db.sales[S.me]
end
function S.isDelivered(s) return S.now()>=s.at+DELIVERY end
local delivered=0
S.onTick(function()
    local n=0
    for _,s in ipairs(S.sales()) do if S.isDelivered(s) then n=n+1 end end
    if n~=delivered then delivered=n;S.refresh() end
end)
local function isNamed(l,name) return l.name==name or S.itemInfo(l.id)==name end
local function noteSold(name,auction)
    local sales,now=S.sales(),S.now()
    for _,s in ipairs(sales) do
        if auction and s.auction==auction or isNamed(s,name) and now-s.at<TWICE and not (auction and s.sure) then return end
    end
    local list,best=S.listings(),nil
    -- Without a number the cheapest one is the likely one. The next look at the auction house corrects it.
    for i,l in ipairs(list) do
        if auction and l.auction==auction then best=i;break end
        if isNamed(l,name) and (not best or (l.price or 0)<(list[best].price or 0)) then best=i end
    end
    wantOwned=true
    if not best then return end
    local l=table.remove(list,best)
    l.at,l.till,l.sure=now,now+DELIVERY,auction~=nil and l.auction==auction or nil
    sales[#sales+1]=l
    S.db.mine[S.me]=list
    S.refresh()
end
S.on("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",function(kind,name,auction)
    local kinds=Enum.AuctionHouseNotification
    name=S.plain(name)
    if kinds and kinds.AuctionSold and S.plain(kind)==kinds.AuctionSold and type(name)=="string" then noteSold(name,S.plain(auction)) end
end)
local soldText=ERR_AUCTION_SOLD_S and "^"..ERR_AUCTION_SOLD_S:gsub("([%^%$%(%)%.%[%]%*%+%-%?])","%%%1"):gsub("%%s","(.+)").."$"
S.on("CHAT_MSG_SYSTEM",function(text)
    text=S.plain(text)
    local name=soldText and type(text)=="string" and text:match(soldText)
    if name then noteSold(name:match("|h%[(.-)%]|h") or name) end
end)
-- The gold of a sale made at that time is in the mail. gross is the price of all copies. Returns the sale, if it was known.
function S.saleArrived(name,qty,gross,at)
    local sales,best=S.sales(),nil
    for i,s in ipairs(sales) do
        if s.qty==qty and s.price and s.price*qty==gross and at>=s.at-120 and isNamed(s,name)
            and (not best or math.abs(at-s.at)<math.abs(at-sales[best].at)) then best=i end
    end
    return best and table.remove(sales,best)
end
-- Older versions could date a sale too late, so its mail did not end it. Done once after an update that fixes this.
S.on("PLAYER_LOGIN",function()
    if S.db.salesDated==2 then return end
    S.db.salesDated=2
    for who,sales in pairs(S.db.sales) do
        for i=#sales,1,-1 do
            local s=sales[i]
            if s.sure and s.till then s.at=math.min(s.at,s.till-DELIVERY) end
            for _,e in ipairs(S.db.log[who] or {}) do
                if e.kind=="sold" and not e.auction and e.qty==s.qty and s.price and e.net+(e.cut or 0)==s.price*s.qty and math.abs(e.at-s.at)<=120 and (e.id==s.id or isNamed(s,e.name)) then
                    e.auction=s.auction or true;table.remove(sales,i);break
                end
            end
        end
    end
end)
-- At the mailbox, what sold long enough ago has arrived, even if its mail was already emptied.
S.on("MAIL_INBOX_UPDATE",function()
    local sales=S.sales()
    for i=#sales,1,-1 do if S.now()-sales[i].at>ARRIVES then table.remove(sales,i) end end
    S.refresh()
end)
-- The auction house knows best which auctions sold. It can repeat an old list with the time left it had back then, which makes a sale
-- look later than it was. So the earliest time counts.
local function soldBy(s,at) s.at=math.min(s.at,at or s.at);s.till=s.at+DELIVERY end
local function readSales(owned,sold)
    local sales,up,known=S.sales(),{},{}
    for _,l in ipairs(owned) do up[l.auction or 0]=true end
    for i=#sales,1,-1 do
        local s=sales[i]
        if s.auction and up[s.auction] or S.now()-s.at>30*86400 then table.remove(sales,i) elseif s.auction then known[s.auction]=s end
    end
    -- Those whose gold was already in the mail.
    for _,e in ipairs(S.log()) do if e.auction then known[e.auction]=known[e.auction] or e end end
    for _,l in ipairs(sold) do
        local s=known[l.auction]
        if s then
            if not s.kind then soldBy(s,l.at) end -- not an entry of the log
        else
            local same
            for _,x in ipairs(sales) do if not x.auction and x.id==l.id and x.qty==l.qty and x.price==l.price then same=x;break end end
            if same then same.auction,same.sure=l.auction,true;soldBy(same,l.at)
            else l.at,l.sure=l.at or S.now(),true;sales[#sales+1]=l end
        end
    end
end
S.on("OWNED_AUCTIONS_UPDATED",function()
    if not A.GetOwnedAuctions then return end
    local list,gone,sold={},{},Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1
    for _,a in ipairs(A.GetOwnedAuctions() or {}) do
        local id=a.itemKey and S.plain(a.itemKey.itemID)
        local link,qty=S.plain(a.itemLink),S.plain(a.quantity) or 1
        if id and not pulled[S.plain(a.auctionID) or 0] then
            local price=S.plain(a.buyoutAmount) or S.plain(a.bidAmount)
            local to=S.plain(a.status)==sold and gone or list
            local name,left=link and link:match("|h%[(.-)%]|h"),S.plain(a.timeLeftSeconds)
            -- WoW can send a link without the name. The time left of a sold auction is until its gold arrives.
            to[#to+1]={id=id,auction=S.plain(a.auctionID),name=name and name~="" and name or S.itemName(id),at=to==gone and left and math.min(S.now(),S.now()+left-DELIVERY) or nil,price=price and price>0 and price or nil,qty=qty,key=copyKey(a.itemKey),
                till=S.now()+(left or 86400)}
        end
    end
    S.db.mine[S.me]=list
    readSales(list,gone)
    S.refresh()
end)

-- Undercuts: who asks less than you for the items you have listed ------------------
local EVERY,REST=60,10 -- seconds from one automatic scan to the next, and at least this long after one ends
local found={}         -- item key text -> {at,rows,failed}, the last look at that item
-- started while a scan runs, due is when the next one may start, last when the previous one ended.
S.under={due=0}
local function canScan() for _,l in ipairs(S.listings()) do if l.key and l.price then return true end end return false end
-- Items looked at during this scan, and all of them.
function S.underProgress()
    local seen,done,total={},0,0
    for _,l in ipairs(S.listings()) do
        local text=l.price and key(l.key)
        if text and not seen[text] then
            seen[text],total=true,total+1
            if S.under.started and found[text] and found[text].at>=S.under.started then done=done+1 end
        end
    end
    return done,total
end
function S.scanUndercuts()
    if S.under.started or not S.atAH then return end
    -- Something may have sold since.
    wantOwned=true
    if canScan() then S.under.started=GetTime() end
    S.refresh()
end
-- One entry for each item and price of yours, the undercut ones first: id, name, price, qty, seen (the last look at it), lowest
-- (what others ask), ties (listings at your price), rivals ({seller,sellers,price,qty,same} below your price, cheapest first,
-- then those at your price, which have same), sellers, how many different ones are below it, and auctions, the numbers of yours, the one
-- that ends first at the front. Also returns how many are undercut.
function S.undercuts()
    local cut,rest,by={},{},{}
    for _,l in ipairs(S.listings()) do
        local text=l.price and (key(l.key) or tostring(l.id))
        local name=text and text.."@"..l.price
        local g=by[name]
        if g then g.qty,g.copies=g.qty+l.qty,g.copies+1
        elseif text then
            g={key=name,id=l.id,name=l.name,price=l.price,qty=l.qty,seen=found[text],ties=0,rivals={},sellers=0,copies=1,auctions={}}
            by[name]=g
            local lines,known={},{}
            for _,r in ipairs(g.seen and g.seen.rows or {}) do
                if not r.own then
                    g.lowest=g.lowest or r.price
                    local same=r.price==g.price
                    if same then g.ties=g.ties+1 end
                    if r.price<=g.price then
                        local who=r.seller and S.playerKey(r.seller)
                        local line=who and lines[who..r.price]
                        if line then line.qty=line.qty+r.qty
                        else
                            line={seller=r.seller,sellers=r.sellers,price=r.price,qty=r.qty,same=same or nil}
                            g.rivals[#g.rivals+1]=line
                            if who then lines[who..r.price]=line end
                        end
                        if not same and (not who or not known[who]) then g.sellers=g.sellers+(r.sellers or 1) end
                        if who then known[who]=true end
                    end
                end
            end
            local to=g.sellers>0 and cut or rest
            to[#to+1]=g
        end
        if text and l.auction then
            local list,at=by[name].auctions,1
            while list[at] and list[at].till<=l.till do at=at+1 end
            table.insert(list,at,{id=l.auction,till=l.till})
        end
    end
    local n=#cut
    for _,g in ipairs(rest) do cut[#cut+1]=g end
    return cut,n
end
S.onTick(function(now)
    local u=S.under
    if not S.atAH then u.started=nil;return end
    if not u.started then
        if S.set.underScan and now>=u.due and S.window and S.window:IsShown() and canScan() then u.started=now;S.refresh() end
        return
    end
    -- What you clicked goes first.
    if S.scan or S.bulk or S.sending or S.sale.posting or S.pull or S.searching() then return end
    local l,info
    for _,x in ipairs(S.listings()) do
        local text=x.price and key(x.key)
        if text and not (found[text] and found[text].at>=u.started) then
            l,info=l or x,A.GetItemKeyInfo(x.key)
            if info then l=x;break end
        end
    end
    if not l then
        u.due,u.last,u.started=math.max(u.started+EVERY,now+REST),S.now(),nil
        return S.refresh()
    end
    local text=key(l.key)
    if not info then
        -- Not loaded yet. Asking for it loads it.
        if now-u.started>15 then found[text]={at=now,rows=found[text] and found[text].rows,failed="WoW did not load this item."} end
        return
    end
    S.searchKey(l.key,function(r,reason)
        if reason=="Replaced" or not S.atAH then return end
        if not r then found[text]={at=GetTime(),rows=found[text] and found[text].rows,failed=reason};return end
        found[text]={at=GetTime(),rows=r.rows}
        -- Yours is not among them, so it sold or ran out.
        for _,x in ipairs(r.rows) do if x.own then return end end
        wantOwned=true
    end,true,S.plain(info.isCommodity) and true or nil)
end)

-- Cancelling one of your auctions. WoW needs a click for each one, and the first click only asks.
-- S.pull is the one asked about or being cancelled: key of its entry, name, price, copies, auction, cost (what WoW takes when someone
-- has bid), asked, and sent once it is on its way. S.pullNote is how the last one went: text, good and at.
local ASK,DOUBLE,ANSWER,NOTE=6,.4,10,10 -- seconds to confirm, in which a click is still a double-click, to wait for WoW, to show how it went
local function tell(str,good) S.pull,S.pullNote=nil,{text=str,good=good,at=GetTime()};S.refresh() end
-- Must run from a click. g is an entry of S.undercuts().
function S.cancelListing(g)
    local p,now=S.pull,GetTime()
    if not S.atAH or p and p.sent then return end
    local same=p and p.key==g.key
    if same and now-p.asked<DOUBLE then return end
    -- The auction you were asked about, even if the list changed since.
    local id=same and p.auction or g.auctions[1] and g.auctions[1].id
    local ok,can=pcall(A.CanCancelAuction,id or 0)
    if not id or not ok or not can then
        wantOwned=true
        return tell("WoW is still loading this auction, or it just sold. Try again in a moment.")
    end
    if not same then
        local read,cost=pcall(A.GetCancelCost,id)
        cost=read and S.plain(cost)
        S.pull={key=g.key,name=g.name,price=g.price,copies=g.copies,auction=id,asked=now,cost=type(cost)=="number" and cost>0 and cost or nil}
        S.pullNote=nil
        return S.refresh()
    end
    p.sent=now
    if not pcall(A.CancelAuction,id) then return tell("WoW refused to cancel this auction.") end
    S.refresh()
end
S.on("AUCTION_CANCELED",function(auction)
    local p=S.pull
    auction=S.plain(auction)
    -- WoW does not always name the auction.
    if auction==0 then auction=nil end
    if not auction and p and p.sent then auction=p.auction end
    if not auction then return end
    pulled[auction]=true
    local list=S.listings()
    for i=#list,1,-1 do if list[i].auction==auction then table.remove(list,i) end end
    S.db.mine[S.me]=list
    if p and p.auction==auction then return tell("Cancelled "..p.name..". You find it in your mailbox.",true) end
    S.refresh()
end)
S.on("AUCTION_HOUSE_SHOW_ERROR",function() if S.pull and S.pull.sent then wantOwned=true;tell("WoW did not cancel the auction. Check the error message and try again.") end end)
S.on("AUCTION_HOUSE_CLOSED",function() S.pull,S.pullNote=nil,nil end)
S.onTick(function(now)
    local p,n=S.pull,S.pullNote
    if p and p.sent and now-p.sent>ANSWER then wantOwned=true;tell("No answer from the auction house. Check your auctions before you try again.")
    elseif p and not p.sent and now-p.asked>ASK then S.pull=nil;S.refresh()
    elseif n and now-n.at>NOTE then S.pullNote=nil;S.refresh() end
end)

-- The game and bag addons open the bags together with the auction house, some of them a frame later. So for a moment
-- every bag that shows up is closed. CloseAllBags does not reach these windows of BetterBags and EllesmereUI.
local BAG_WINDOWS={"BetterBagsBagBackpack","BetterBagsNextBackpack","EUI_MainBagFrame","EUI_ReagentBagFrame"}
local closer=CreateFrame("Frame")
closer:Hide()
local function closeBags()
    -- Bags hold protected buttons, which addons may not hide during combat.
    if InCombatLockdown() then return end
    CloseAllBags()
    for _,name in ipairs(BAG_WINDOWS) do
        local f=_G[name]
        if f and f:IsShown() then f:Hide() end
    end
end
closer:SetScript("OnUpdate",function(self,dt)
    self.left=self.left-dt
    if self.left<=0 then self:Hide() end
    closeBags()
end)
S.on("AUCTION_HOUSE_SHOW",function()
    S.atAH,wantOwned=true,true
    if S.set.closeBags then closer.left=.5;closer:Show();closeBags() end
    if S.set.autoOpen then S.open() end
    S.refresh()
end)
S.on("AUCTION_HOUSE_CLOSED",function()
    closer:Hide()
    S.atAH=false
    S.cancelSearches("The auction house closed.")
    S.refresh()
end)
