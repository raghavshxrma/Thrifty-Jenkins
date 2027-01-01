-- History: records sales and failed auctions from the mailbox and works out what you earned.
local _,S=...
local DAY=86400
local LIMIT=2000

-- Entries, newest first. kind is sold, listed, expired or cancelled. Purchases live in S.lots().
-- sold: net (after the cut), cut, mail while its gold is in the mailbox, got (when you took it), auction (its number), trade for a direct sale, to (its buyer), and cost and bought when the purchase is known.
-- expired, cancelled: loss, the deposit you did not get back, for flips listed here.
function S.log()
    S.db.log[S.me]=S.db.log[S.me] or {}
    return S.db.log[S.me]
end
local version=0
function S.historyChanged() version=version+1;S.refresh() end
local function add(e)
    local log=S.log()
    table.insert(log,1,e)
    if #log>LIMIT then
        -- Drop the oldest entry that does not count towards profit, so the totals last longer.
        local drop=#log
        for i=#log,2,-1 do if not S.gain(log[i]) then drop=i;break end end
        table.remove(log,drop)
    end
    S.historyChanged()
end
-- What an entry added to or took from your profit, or nil when that is unknown.
function S.gain(e)
    if e.kind=="sold" then return e.cost and e.net-e.cost end
    return e.loss and -e.loss
end
-- The sales whose gold you took today: their profit, the copies sold, how many of them count towards the profit, and each of
-- them like an entry of S.listed, the last one taken first.
function S.collected()
    local d=date("*t",S.now())
    d.hour,d.min,d.sec,d.isdst=0,0,0,nil
    local start,profit,sold,known,list=time(d),0,0,0,{}
    for _,e in ipairs(S.log()) do
        -- Older versions did not keep when you took it.
        if e.kind=="sold" and not e.mail and (e.got or e.at)>=start then
            sold=sold+e.qty
            list[#list+1]=S.saleRow(e,#list)
            if e.cost then profit,known=profit+S.gain(e),known+e.qty end
        end
    end
    table.sort(list,function(a,b) if a.got~=b.got then return a.got>b.got end return a.at<b.at end)
    return profit,sold,known,list
end
function S.saleRow(e,at) return {id=e.id,name=e.name,price=math.floor((e.net+(e.cut or 0))/e.qty+.5),qty=e.qty,cost=e.cost,profit=S.gain(e),got=e.got or e.at,at=at} end
function S.lotLeft(l) return l.gone and 0 or l.qty-(l.sold or 0) end

function S.recordListing(p)
    add({kind="listed",id=p.id,name=p.name,qty=p.qty,price=p.price,flip=p.cost~=nil or nil,deposit=p.deposit,at=S.now()})
end
-- Uses up the oldest purchases first. Copies without a purchase are kept, but earn no profit.
-- sale is what the auction house told about it, and mail identifies the mail that still has the gold.
local function recordSale(name,qty,net,cut,at,sale,mail,to)
    local done,earned=0,0
    local function part(n,lot)
        local function share(total) return math.floor((done+n)*total/qty)-math.floor(done*total/qty) end
        local e={kind="sold",id=lot and lot.id or sale and sale.id,name=name,qty=n,net=share(net),cut=share(cut),at=at,mail=mail,got=not mail and S.now() or nil,auction=sale and sale.auction,trade=sale and sale.trade,to=to}
        if lot then
            e.cost,e.bought=lot.cost*n,lot.at
            lot.sold=(lot.sold or 0)+n
            earned=earned+e.net-e.cost
        end
        done=done+n
        add(e)
    end
    local lots=S.lots()
    for i=#lots,1,-1 do
        local l=lots[i]
        local left=S.lotLeft(l)
        -- A minute of slack, because the sale time is worked out from the mail's expiry.
        if done<qty and left>0 and l.at<=at+60 and (sale and sale.trade and l.id==sale.id or l.name==name or S.itemInfo(l.id)==name) then part(math.min(left,qty-done),l) end
    end
    if done<qty then part(qty-done) end
    return earned
end
-- You traded items for gold. No auction house cut. Several different items share the gold by what you paid for them.
-- Things you never bought or listed, such as food for a tip, are not recorded.
function S.recordTrade(items,gold,to)
    local paid,known,recent=0,true,{}
    for _,e in ipairs(S.log()) do if e.id and e.kind~="sold" and S.now()-e.at<60*DAY then recent[e.id]=true end end
    for _,x in ipairs(items) do
        local cost=S.cost(x.id,true)
        if not cost and (#items>1 or not recent[x.id]) then known=false end
        x.paid=(cost or 0)*x.qty;paid=paid+x.paid
    end
    local buyer=to and S.shortName(to) or "another player"
    if not known then
        if paid>0 then S.print("This trade is not in History, because it is not known what you paid for all of its items.") end
        return
    end
    local left,earned,names=gold,0,{}
    for i,x in ipairs(items) do
        local share=i==#items and left or math.floor(gold*(paid>0 and x.paid/paid or 1/#items))
        left=left-share
        earned=earned+recordSale(x.name,x.qty,share,0,S.now(),{id=x.id,trade=true},nil,to)
        names[i]=x.name..(x.qty>1 and " x"..x.qty or "")
    end
    S.print("Sold "..table.concat(names,", ").." to "..buyer.." for "..S.money(gold).."."..(paid>0 and " Profit "..S.money(earned).."." or "").." Added to History.")
end
local function recordReturn(kind,id,name,qty,at)
    local loss
    for _,e in ipairs(S.log()) do
        if e.kind=="listed" and e.id==id and e.at<=at+60 then
            loss=e.flip and e.deposit and math.floor(e.deposit*qty/e.qty) or nil
            break
        end
    end
    add({kind=kind,id=id,name=name,qty=qty,loss=loss,at=at})
end

-- Mailbox -------------------------------------------------------------------
-- The same mail is seen many times, and two mails can look identical. A mail is known by what is
-- in it and when it expires. The days left can stay frozen until WoW refreshes the inbox, so an
-- unchanged remaining time also counts as the same mail. Each record matches one visible mail.
local function isNew(seen,used,key,expires,now)
    local remaining=expires-now
    local found,best,bestFrozen
    for i,m in ipairs(seen) do
        if not used[i] and m.key==key then
            local drift=math.abs(m.expires-expires)
            local frozen=m.remaining~=nil and math.abs(m.remaining-remaining)<=1
            if (drift<=5 or frozen) and (not found or (frozen and not bestFrozen) or (frozen==bestFrozen and drift<best)) then
                found,best,bestFrozen=i,drift,frozen
            end
        end
    end
    local fresh=not found
    if fresh then found=#seen+1;seen[found]={key=key,expires=expires} end
    local m=seen[found]
    m.remaining,m.expires=remaining,math.min(m.expires,expires)
    used[found]=true
    return fresh,m
end
local function prefix(format) return format and format:match("^(.-)%s*%%s") end
local function returned(subject)
    if type(subject)~="string" then return end
    for kind,start in pairs({expired=prefix(AUCTION_EXPIRED_MAIL_SUBJECT),cancelled=prefix(AUCTION_REMOVED_MAIL_SUBJECT)}) do
        if start~="" and subject:sub(1,#start)==start then return kind end
    end
end
-- Returns a key that identifies the mail's content, a function that records it, and whether it holds the gold of a sale.
local function readMail(i,subject,money,cod)
    local kind,name,_,bid,buyout,deposit,fee,_,_,_,qty
    if GetInboxInvoiceInfo then kind,name,_,bid,buyout,deposit,fee,_,_,_,qty=GetInboxInvoiceInfo(i) end
    if kind=="seller" then
        name,bid,buyout,deposit,fee=S.plain(name),S.plain(bid),S.plain(buyout),S.plain(deposit) or 0,S.plain(fee)
        if not name or not fee then return end
        local gross=bid and bid>0 and bid or buyout
        -- The mail also pays back the deposit, which is not income.
        local net=money and money>0 and money-deposit or gross and gross-fee
        qty=math.max(1,S.plain(qty) or 1)
        if not net or net<=0 then return end
        return table.concat({"sold",name,net,qty},"|"),function(at,mail)
            return 1,recordSale(name,qty,net,fee,at,S.saleArrived(name,qty,net+fee,at),mail)
        end,money and money>0
    end
    local why=not kind and (cod or 0)==0 and returned(subject)
    if not why then return end
    local id=tonumber((GetInboxItemLink(i,1) or ""):match("item:(%d+)"))
    local item,_,_,count=GetInboxItem(i,1)
    if not id or not item then return end
    count=count or 1
    return table.concat({why,id,count},"|"),function(at) recordReturn(why,id,item,count,at) return 0,0 end
end
-- A sale is collected when its mail has no more gold or is gone from the mailbox.
local visit,opened,closed={},nil,nil -- the mails with gold seen since the mailbox was opened, and when that was
S.on("MAIL_SHOW",function() visit,opened,closed={},GetTime(),nil end)
S.on("MAIL_CLOSED",function() closed=true end)
local function collect(m)
    for _,e in ipairs(S.log()) do if e.mail==m.sale then e.mail,e.got=nil,S.now() end end
    m.sale=nil
    S.historyChanged()
end
S.on("MAIL_INBOX_UPDATE",function()
    local now=S.now()
    local seen=S.db.seen[S.me] or {}
    S.db.seen[S.me]=seen
    for i=#seen,1,-1 do if seen[i].expires<now-300 then if seen[i].sale then collect(seen[i]) end;table.remove(seen,i) end end
    local used,sales,earned={},0,0
    -- The oldest mail is last.
    local count,total=GetInboxNumItems()
    for i=count,1,-1 do
        local _,_,_,subject,money,cod,days=GetInboxHeaderInfo(i)
        days=S.plain(days)
        local key,record,gold=readMail(i,S.plain(subject),S.plain(money),S.plain(cod))
        if key and days then
            local expires=math.floor(now+days*DAY+.5)
            local fresh,m=isNew(seen,used,key,expires,now)
            if fresh then
                if gold then m.sale=now.."-"..i end
                -- Auction mail lasts 30 days, which tells when it was sent: at the sale, though the gold shows up an hour later.
                local n,gain=record(math.min(now,expires-30*DAY),m.sale)
                sales,earned=sales+n,earned+gain
            end
            if m.sale then if gold then visit[m]=true else collect(m) end end
        end
    end
    -- A collected mail must not claim a later one with the same time left.
    -- An empty mailbox can also be one that is still loading, and a full one does not show every mail.
    local loaded=count>0 and count>=(total or count) or count==0 and opened and not closed and GetTime()-opened>2
    for i,m in ipairs(seen) do
        if not used[i] then
            m.remaining=nil
            if m.sale and (loaded or visit[m] and (count>0 or not closed)) then collect(m) end
        end
    end
    if sales>0 then S.print(sales..(sales==1 and " sale" or " sales").." added to History. Profit on flips: "..S.money(earned)..".") end
end)

-- Totals --------------------------------------------------------------------
S.DAYS=30
-- What you sold, one entry per item, most profit first. earned counts every copy, paid and gain only those with a known purchase.
local function byItem(rows,deposits)
    local list,entries,ids={},{},{}
    -- Sales without a purchase have no item id, only the name from the mail.
    for _,e in ipairs(rows) do if e.id and not ids[e.id] then ids[e.id]=true;ids[S.itemName(e.id,e.name)]=e.id end end
    for _,e in ipairs(rows) do
        if e.kind=="sold" then
            local id=e.id or ids[e.name]
            local t=entries[id or e.name]
            if not t then
                t={id=id,name=e.name,sold=0,known=0,earned=0,paid=0,gain=0,held=0,lost=0,last=e.at}
                entries[id or e.name]=t;list[#list+1]=t
            end
            t.sold,t.earned,t.last=t.sold+e.qty,t.earned+e.net,math.max(t.last,e.at)
            t.lost=t.lost+(deposits[e] or 0)
            local gain=S.gain(e)
            if gain then t.known,t.paid,t.gain,t.held=t.known+e.qty,t.paid+e.cost,t.gain+gain,t.held+math.max(0,e.at-e.bought)*e.qty end
        end
    end
    for _,t in ipairs(list) do
        t.received=math.floor(t.earned/t.sold+.5)
        if t.known>0 then t.cost,t.average,t.wait=math.floor(t.paid/t.known+.5),math.floor(t.gain/t.known+.5),t.held/t.known else t.gain=nil end
    end
    table.sort(list,function(a,b)
        if a.gain~=b.gain then return b.gain==nil or a.gain~=nil and a.gain>b.gain end
        if a.sold~=b.sold then return a.sold>b.sold end
        return a.name<b.name
    end)
    return list
end
-- The deposits you lost on an item before it sold: each one belongs to the next sale of that item. Fills lost[sale].
local function depositsBySale(log,lost)
    local list,waiting={},{}
    for i,e in ipairs(log) do if e.id and (e.loss or e.kind=="sold" and e.cost) then list[#list+1]={e=e,i=i} end end
    table.sort(list,function(a,b) if a.e.at~=b.e.at then return a.e.at<b.e.at end return a.i>b.i end)
    for _,x in ipairs(list) do
        local e=x.e
        if e.loss then waiting[e.id]=(waiting[e.id] or 0)+e.loss else lost[e],waiting[e.id]=waiting[e.id],nil end
    end
end
local cache
-- all: every character on this account instead of only this one.
function S.history(all)
    local now=S.now()
    if cache and cache.version==version and cache.all==all and cache.market==S.market and now-cache.at<60 and cache.today==date("%Y%m%d",now) then return cache end
    local h={version=version,all=all,market=S.market,at=now,today=date("%Y%m%d",now),rows={},days={},deposits={},
        profit=0,week=0,weekSold=0,sold=0,wins=0,paid=0,cut=0,lost=0,held=0}
    -- Count back from noon, so a clock change cannot skip or repeat a day.
    local noon=date("*t",now)
    noon.hour,noon.min,noon.sec,noon.isdst=12,0,0,nil
    noon=time(noon)
    local calendar,dayOf={},{}
    for i=1,S.DAYS do
        local at=noon-(S.DAYS-i)*DAY
        h.days[i]={at=at,profit=0,sold=0,lost=0,flips={}}
        calendar[date("%Y%m%d",at)]=i
    end
    for who,log in pairs(S.db.log) do
        if all or who==S.me then
            depositsBySale(log,h.deposits)
            for _,e in ipairs(log) do
                h.rows[#h.rows+1]=e
                local gain=S.gain(e)
                if gain then
                    local day=calendar[date("%Y%m%d",e.at)]
                    local n=e.kind=="sold" and e.qty or 0
                    h.profit=h.profit+gain
                    if day then
                        local d=h.days[day]
                        d.profit,d.sold=d.profit+gain,d.sold+n
                        if e.kind=="sold" then dayOf[e]=d else d.lost=d.lost+e.loss end
                        if day>S.DAYS-7 then h.week,h.weekSold=h.week+gain,h.weekSold+n end
                    end
                    if e.kind=="sold" then
                        h.sold,h.paid,h.cut=h.sold+n,h.paid+e.cost,h.cut+(e.cut or 0)
                        h.held=h.held+math.max(0,e.at-e.bought)*n
                        if gain>0 then h.wins=h.wins+n end
                        if gain>0 and (not h.best or gain/n>h.best.gain) then h.best={gain=gain/n,id=e.id,name=e.name} end
                    else h.lost=h.lost+e.loss end
                end
            end
        end
    end
    h.items=byItem(h.rows,h.deposits)
    for who,lots in pairs(S.db.lots) do
        if all or who==S.me then
            for _,l in ipairs(lots) do
                h.rows[#h.rows+1]={kind="bought",id=l.id,name=l.name,qty=l.qty,cost=l.cost*l.qty,at=l.at,from=l.from,lot=l}
            end
        end
    end
    for i,e in ipairs(h.rows) do h.rows[i]={e=e,i=i} end
    table.sort(h.rows,function(a,b) if a.e.at~=b.e.at then return a.e.at>b.e.at end return a.i<b.i end)
    for i,r in ipairs(h.rows) do
        h.rows[i]=r.e
        -- The flips behind the profit of a day, newest first.
        local d=dayOf[r.e]
        if d then d.flips[#d.flips+1]=r.e end
    end
    cache=h
    return h
end
