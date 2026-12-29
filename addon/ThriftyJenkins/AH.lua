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
    if done then done.callback(result,reason) end
    S.refresh()
end
local function wait(phase)
    job.phase=phase
    job.deadline=GetTime()+8
end

-- WoW often sends listings before it has looked up who posted them, so a seller can be
-- blank at first. Wait for the names, then ask once more before calling a seller hidden.
local NAME_WAIT,NAME_POLL=2.5,.5

-- Finds every listing of an item. callback(result) or callback(nil,reason).
-- result: rows={{seller,price,qty,own}} cheapest first, hidden, protected, variant, first, second
function S.searchItem(id,name,callback)
    jobs[#jobs+1]={id=id,name=name,callback=callback,names=true,keys={},seen={},auctions={},index=0,pages=0,phase="browse"}
end
-- Same, for the exact item in a bag. Used for pricing a sale.
function S.searchKey(itemKey,callback)
    jobs[#jobs+1]={id=itemKey.itemID,callback=callback,keys={itemKey},seen={},auctions={},index=1,pages=0,phase="item"}
end
-- The lowest ask of up to 100 items at once, without their sellers. callback(prices) with prices[itemID], or callback(nil,reason).
-- An item that is not listed under exactly the given key is missing from prices.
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
    for _,l in pairs(job.auctions) do
        for _,name in ipairs(l.sellers) do rows[#rows+1]={seller=name,price=l.price,qty=l.qty,own=l.own} end
        if #l.sellers==0 then
            rows[#rows+1]={price=l.price,qty=l.qty,own=l.own}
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
    finish({rows=rows,hidden=hidden,protected=protected,variant=job.variant,first=first,second=second})
end

local function send(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then finish(nil,"The auction house refused the search.") end
    return ok
end

local function readPrices()
    local prices=job.prices
    for _,r in ipairs(A.GetBrowseResults() or {}) do
        local k,price=r.itemKey,S.plain(r.minPrice)
        -- Random suffixes are different items, so their prices do not count.
        if key(k) and price and price>0 and (S.plain(k.itemSuffix) or 0)==0 then
            prices[k.itemID]=math.min(prices[k.itemID] or price,price)
        end
    end
    if not A.HasFullBrowseResults() and job.pages<5 then return wait("moreBrowse") end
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
-- Safe to repeat: a later read only adds what an earlier one was missing.
local function readListings(k)
    local missing=false
    for i=1,A.GetNumItemSearchResults(k) do
        local r=A.GetItemSearchResultInfo(k,i)
        local id=r and S.plain(r.auctionID)
        local price=r and S.plain(r.buyoutAmount)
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
    job.index,job.pages,job.nameEnd,job.asked=job.index+1,0,nil,nil
    if job.keys[job.index] then wait("item") else complete() end
end
local function readItem()
    local k=job.keys[job.index]
    local missing=readListings(k)
    if job.phase~="names" and not A.HasFullItemSearchResults(k) and job.pages<5 then return wait("moreItem") end
    if not missing or not job.names then return nextKey() end
    local now=GetTime()
    job.nameEnd=job.nameEnd or now+NAME_WAIT
    if now<job.nameEnd then
        wait("names")
        job.nextRead=now+NAME_POLL
    elseif not job.asked then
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
        send(A.RequestMoreItemSearchResults,job.keys[job.index])
    end
end)

local function onBrowse()
    drain=nil
    if job and job.phase=="waitBrowse" then if job.ask then readPrices() else readBrowse() end end
end
S.on("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",onBrowse)
S.on("AUCTION_HOUSE_BROWSE_RESULTS_ADDED",onBrowse)
local function onItem(k)
    if job and (job.phase=="waitItem" or job.phase=="names") and key(k)==key(job.keys[job.index]) then readItem() end
end
S.on("ITEM_SEARCH_RESULTS_UPDATED",onItem)
S.on("ITEM_SEARCH_RESULTS_ADDED",onItem)

-- Your own auctions, so that a whisper about one of them is recognized -------------
-- Kept for each character: id, name, price for one, qty and till, when the auction ends.
function S.listings()
    local list,now={},S.now()
    for _,l in ipairs(S.db.mine[S.me] or {}) do if l.till>now then list[#list+1]=l end end
    return list
end
local wantOwned=false
function S.addListing(p)
    local list=S.listings()
    table.insert(list,1,{id=p.id,name=p.name,price=p.price,qty=p.qty,till=S.now()+86400})
    S.db.mine[S.me]=list
    wantOwned=true
end
S.onTick(function()
    if not wantOwned or not S.atAH or S.searching() or not A.IsThrottledMessageSystemReady() then return end
    wantOwned=false
    if A.QueryOwnedAuctions then pcall(A.QueryOwnedAuctions,{}) end
end)
S.on("OWNED_AUCTIONS_UPDATED",function()
    if not A.GetOwnedAuctions then return end
    local list,sold={},Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1
    for _,a in ipairs(A.GetOwnedAuctions() or {}) do
        local id=a.itemKey and S.plain(a.itemKey.itemID)
        local link,qty=S.plain(a.itemLink),S.plain(a.quantity) or 1
        if id and S.plain(a.status)~=sold then
            local price=S.plain(a.buyoutAmount) or S.plain(a.bidAmount)
            list[#list+1]={id=id,name=link and link:match("|h%[(.-)%]|h") or S.itemName(id),price=price and price>0 and price or nil,qty=qty,
                till=S.now()+(S.plain(a.timeLeftSeconds) or 86400)}
        end
    end
    S.db.mine[S.me]=list
    S.refresh()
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
