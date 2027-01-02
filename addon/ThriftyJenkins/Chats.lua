-- Chats: one conversation per seller, with the reply understood and the next step ready.
local _,S=...

S.states={ -- label, and its role in the theme
    sending={"Sending","muted"},sent={"Waiting","muted"},offline={"Not sent","muted"},
    replied={"Replied","warn"},agreed={"Agreed","good"},bought={"Bought","sold"},closed={"Closed","muted"},
}
function S.threads()
    S.db.chats[S.me]=S.db.chats[S.me] or {}
    return S.db.chats[S.me]
end
function S.thread(seller)
    local key=S.playerKey(seller)
    for i,t in ipairs(S.threads()) do if t.key==key then return t,i end end
end
-- Chats with everyone who whispered you without an offer from you, about one of your auctions or anything else. An item in them
-- is yours, so nothing here counts as an offer to buy. Someone who has a chat above stays there.
function S.externals()
    S.db.external[S.me]=S.db.external[S.me] or {}
    return S.db.external[S.me]
end
local function anyChat(player)
    local t=S.thread(player)
    if t then return t end
    local key=S.playerKey(player)
    for _,x in ipairs(S.externals()) do if x.key==key then return x end end
end
-- Both kinds, newest activity first.
function S.allChats()
    local a,b=S.threads(),S.externals()
    if not b[1] then return a end
    local list,i,j={},1,1
    while a[i] or b[j] do
        if not b[j] or a[i] and (a[i].at or 0)>=(b[j].at or 0) then list[#list+1]=a[i];i=i+1 else list[#list+1]=b[j];j=j+1 end
    end
    return list
end
-- Newest activity first. Chats with a reply and offers still waiting for one have a limit each, so a long day of whispers
-- never costs you the offer someone is about to answer. The oldest go first: closed chats before open ones, pinned ones last.
local ANSWERED,WAITING=200,500
local function trim(list)
    local answered,waiting=0,0
    for _,t in ipairs(list) do if S.hasReply(t) then answered=answered+1 else waiting=waiting+1 end end
    while waiting>WAITING do
        for i=#list,1,-1 do if not S.hasReply(list[i]) then table.remove(list,i);break end end
        waiting=waiting-1
    end
    while answered>ANSWERED do
        local closed,open,last
        for i=#list,2,-1 do
            local t=list[i]
            if S.hasReply(t) then
                last=last or i
                if not t.pinned then open=open or i end
                if t.state=="closed" then closed=i;break end
            end
        end
        table.remove(list,closed or open or last)
        answered=answered-1
    end
end
function S.touch(t)
    local list=t.external and S.externals() or S.threads()
    for i,x in ipairs(list) do if x==t then table.remove(list,i);break end end
    t.at=S.now()
    table.insert(list,1,t)
    trim(list)
    S.refresh()
end
function S.unread()
    local n=0
    for _,t in ipairs(S.allChats()) do if t.unread then n=n+1 end end
    return n
end
-- True once the seller has written anything. Only these conversations are listed in Chats.
function S.hasReply(t)
    for _,m in ipairs(t.msgs) do if not m.me then return true end end
    return false
end
-- Closing remembers the previous state, so a chat can be reopened and a purchase still counts. It also takes out the pin.
local function shut(t)
    if t.state~="closed" then t.was=t.state end
    t.state,t.unread,t.pinned="closed",nil,nil
end
function S.isBought(t) return t.state=="bought" or t.state=="closed" and t.was=="bought" end
function S.reopen(t)
    if t.state~="closed" then return end
    -- An offer that never went out has nothing left to wait for.
    t.state=t.was and t.was~="sending" and t.was or "sent"
    t.was=nil
    S.touch(t)
end
-- Listed chats to tidy up: nothing happened for a day, not pinned, and no unread reply or agreed deal is waiting.
local OLD=86400
function S.oldChats()
    local list={}
    for _,t in ipairs(S.allChats()) do
        if S.hasReply(t) and t.state~="closed" and t.state~="agreed" and t.state~="sending" and not t.unread and not t.pinned and S.now()-(t.at or 0)>=OLD then list[#list+1]=t end
    end
    return list
end
-- Listed chats that lead nowhere: the seller declined or their listing is gone. Pinned and unread ones stay here too.
function S.deadChats()
    local list={}
    for _,t in ipairs(S.threads()) do
        if S.hasReply(t) and t.state~="closed" and not t.unread and not t.pinned and (t.state=="replied" and S.declined(t) or S.listingSold(t)) then list[#list+1]=t end
    end
    return list
end
-- Moves these chats to Closed without sending anything.
function S.closeAll(list)
    for _,t in ipairs(list) do shut(t) end
    S.refresh()
end
-- Copies already promised or bought lately, so you do not take more than the market absorbs.
function S.committed(id)
    local n=0
    for _,t in ipairs(S.threads()) do
        if t.id==id and (t.state=="agreed" or S.isBought(t)) and S.now()-t.at<3*86400 then n=n+1 end
    end
    return n
end

-- Understanding replies -----------------------------------------------------
local function strip(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|cn[^:]*:",""):gsub("|r",""):gsub("|H.-|h.-|h"," "))
end
-- A price written in chat. Bare numbers count only when they are near the offer.
function S.readPrice(text,offer)
    local s=strip(text):lower():gsub(",","")
    local g,sv=s:match("(%d+)%s*g%a*%s*(%d+)%s*s")
    if g then return tonumber(g)*10000+tonumber(sv)*100 end
    g=s:match("(%d+%.?%d*)%s*k%f[%A]")
    if g then return math.floor(tonumber(g)*10000000+.5) end
    g=s:match("(%d+%.?%d*)%s*g%f[%A]") or s:match("(%d+%.?%d*)%s*gold")
    if g then return math.floor(tonumber(g)*10000+.5) end
    sv=s:match("(%d+)%s*s%f[%A]") or s:match("(%d+)%s*silver")
    if sv and (not offer or tonumber(sv)*100>=offer*.3) then return tonumber(sv)*100 end
    for n in s:gmatch("%d+%.?%d*") do
        local copper=math.floor(tonumber(n)*10000+.5)
        if offer and copper>=offer*.5 and copper<=offer*3 then return copper end
    end
end
local function has(s,words)
    for _,w in ipairs(words) do if s:find("%f[%a]"..w.."%f[%A]") then return true end end
    return false
end
-- Returns stop, price, no, yes, question or nil. price also returns the amount.
-- The third value is true for a no because the item was just sold, and for a higher price that came with a no: "no, 500g".
local NO={"no+","na+h+","naw+","nope+","nop","nty","negative","not","never","can't","cant","cannot","won't","wont","don't","dont","wouldn't","wouldnt",
    "couldn't","couldnt","ain't","aint","isn't","isnt","gone","too low","so low","very low","way low","low ?ball%a*","too cheap","too little","pass","decline%a*","refuse%a*",
    "keeping","i'll keep","ill keep","insult%a*"}
function S.readReply(text,offer)
    local s=strip(text):lower():gsub("’","'"):gsub("`","'")
    if has(s,{"stop whispering","stop messaging","don't whisper","dont whisper","stop spamming","reported","leave me alone"}) then return "stop" end
    if has(s,{"already sold","just sold","sold it","sold them"}) then return "no",nil,true end
    local price=S.readPrice(text,offer)
    local plain=s:gsub("not? a? ?problem",""):gsub("no prob%f[%A]",""):gsub("no worries",""):gsub("why not",""):gsub("never ?mind","")
    if price and price~=offer then return "price",price,offer~=nil and price>offer and has(plain,NO) or nil end
    if has(plain,NO) then return "no" end
    if price or has(s,{"yes","yeah","yea","yep","yup","ya","sure","ok","okay","k","deal","sold","sounds good","cod","works","fine","done"}) or s~=plain then
        if s:find("%?") and not has(s,{"yes","yeah","yea","yep","sure","ok","okay","deal"}) then return "question" end
        return "yes"
    end
    if s:find("%?") then return "question" end
end

-- Who was whispered about which item --------------------------------------------
-- Kept apart from the chats, because a chat only knows the last item and old chats are dropped.
local KEEP=90*86400
-- me is the character that whispered. With it and the prices, a chat that was dropped can be put back.
local function remember(id,t,at,me,offline)
    local asked,same=S.db.asked,id==t.id
    asked[id]=asked[id] or {}
    local last=asked[id][t.key]
    asked[id][t.key]={at=at,offer=same and t.offer or nil,ask=same and t.ask or nil,me=me,offline=offline,no=last and last.no}
end
-- A no, also one with a higher price, holds for that item until the seller only names a price or says yes to a new offer. "ok" after your "no worries" is no yes.
-- Someone who sold theirs did not refuse.
local function answered(id,key,intent,flag,offered)
    local x=S.db.asked[id] and S.db.asked[id][key]
    if not x then return end
    if intent=="stop" or intent=="no" and not flag or intent=="price" and flag then x.no=x.offer or true
    elseif intent=="price" or intent=="yes" and offered then x.no=nil end
end
-- The last whisper to this seller about this item, or nil: at, offer and ask (can be unknown), me, offline if it did not reach them,
-- and no if they declined: the price they said no to, or true if that is unknown.
function S.askedBefore(id,seller)
    local item=S.db.asked[id]
    return item and item[S.playerKey(seller)]
end
-- True if this seller declined the item of the chat.
function S.declined(t)
    local x=t.id and not t.external and S.askedBefore(t.id,t.seller)
    return x and x.no and true or false
end
-- Whether the listing you whispered about is still up. A search of the auction house tells, and so does a seller who says it sold.
-- t.gone is when it was found missing. WoW does not say why, so it can also have run out or been taken down.
function S.noteListings(id,r)
    S.noteSellers(id,r)
    local up={}
    -- Rows arrive cheapest first.
    for _,x in ipairs(r.rows) do if x.seller then local k=S.playerKey(x.seller);up[k]=up[k] or x.price end end
    for _,t in ipairs(S.threads()) do
        if t.id==id then
            if up[t.key] then t.gone,t.ask=nil,t.ask or up[t.key]
            -- A listing without a readable seller could be theirs.
            elseif r.hidden==0 and not r.partial then t.gone=t.gone or S.now() end
        end
    end
end
-- Someone who agreed takes the listing down to sell it to you, so that does not count.
function S.listingSold(t)
    local state=t.state=="closed" and t.was or t.state
    return t.gone and t.id and not t.external and state~="agreed" and state~="bought" and t.intent~="yes" and true or false
end
-- For an answer that means no without saying so. Counts like a no they wrote, until it is taken back or they name a price.
function S.setDeclined(t,on)
    if not t.id then return end
    if on and not S.askedBefore(t.id,t.seller) then remember(t.id,t,t.at or S.now(),S.me) end
    local x=S.askedBefore(t.id,t.seller)
    if x then x.no=on and (t.offer or x.offer or true) or nil end
    -- A deal that fell through is no longer promised to you.
    if on and t.state=="agreed" then t.state="replied" end
    S.recheckSellers()
    S.refresh()
end
-- The label of a chat and its role in the theme.
function S.stateLabel(t)
    if t.state=="replied" and S.declined(t) then return "Declined","bad" end
    if t.external and t.state~="closed" then if t.id then return "Buyer","sold" end return "Whisper","muted" end
    local st=S.states[t.state] or S.states.closed
    return st[1],st[2]
end
S.on("PLAYER_LOGIN",function()
    if not S.db.asked then
        -- The first time, read it from the saved chats. Offers contain the link of their item.
        S.db.asked={}
        for me,threads in pairs(S.db.chats) do for _,t in ipairs(threads) do
            local id
            for _,m in ipairs(t.msgs) do if m.me then
                id=tonumber(m.text:match("|Hitem:(%d+)")) or id or t.id
                if id then remember(id,t,m.at,me) end
            end end
        end end
    end
    if S.db.answersRead~=2 then
        -- Once, for replies from before declines were remembered.
        S.db.answersRead=2
        for _,threads in pairs(S.db.chats) do for _,t in ipairs(threads) do
            local id,offered
            for _,m in ipairs(t.state~="agreed" and not S.isBought(t) and t.msgs or {}) do
                if m.me then
                    id=tonumber(m.text:match("|Hitem:(%d+)")) or id or t.id
                    offered=offered or S.readPrice(m.text)~=nil
                elseif id then
                    local intent,_,flag=S.readReply(m.text,id==t.id and t.offer or nil)
                    answered(id,t.key,intent,flag,offered)
                    offered=false
                end
            end
        end end
    end
    for id,sellers in pairs(S.db.asked) do
        for key,x in pairs(sellers) do if S.now()-x.at>KEEP then sellers[key]=nil end end
        if not next(sellers) then S.db.asked[id]=nil end
    end
end)

-- Messages ------------------------------------------------------------------
function S.link(id,name)
    local _,link=S.itemInfo(id)
    return link or "["..S.itemName(id,name).."]"
end
-- What a message template can contain. None are required.
S.params={"item","offer","ask","seller"}
function S.fill(template,t,offer)
    local function build(item)
        local values={item=item,offer=S.money(offer),ask=S.money(t.ask),seller=S.shortName(t.seller)}
        return (template:gsub("{(%a+)}",function(k) return values[k] end))
    end
    local text=build(S.link(t.id,t.name))
    if #text>255 then text=build("["..S.itemName(t.id,t.name).."]") end
    return text
end
-- Returns true, or false and the reason. The conversation updates when WoW confirms the whisper.
-- portal is true for a message to a mage, which has nothing to do with the item of the chat.
function S.whisper(t,text,portal)
    if text=="" then return false,"Write a message first." end
    if #text>255 then return false,"The message is longer than 255 characters." end
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return false,"Whispers are blocked here right now." end
    local ok=pcall(C_ChatInfo.SendChatMessage,text,"WHISPER",nil,t.seller)
    if not ok then return false,"WoW refused the whisper." end
    t.pendingAt=S.now()
    t.outbox=t.outbox or {}
    table.insert(t.outbox,{text=text,at=S.now(),id=not portal and t.id or nil,portal=portal})
    S.refresh()
    return true
end
-- The item a message on its way is about.
local function itemOf(t,entry) return not entry.portal and (entry.id or t.id) or nil end
-- Messages WoW has not confirmed. failed holds the reason once we stop waiting.
local function settle(t,reason)
    for _,o in ipairs(t.outbox or {}) do o.failed=o.failed or reason end
end
function S.retry(t,entry)
    local ok,why=S.whisper(t,entry.text,entry.portal)
    if not ok then return false,why end
    for i,o in ipairs(t.outbox) do if o==entry then table.remove(t.outbox,i);break end end
    if t.state=="offline" then t.state="sending";S.db.contacts[t.key]=S.now() end
    S.touch(t)
    return true
end
S.on("PLAYER_LOGIN",function()
    for _,t in ipairs(S.allChats()) do
        settle(t,"Not confirmed")
        -- Closed chats could stay pinned before.
        if t.state=="closed" then t.pinned=nil end
    end
end)
S.onTick(function()
    for _,list in ipairs({S.threads(),S.externals()}) do for _,t in ipairs(list) do
        if t.pendingAt and S.now()-t.pendingAt>15 then t.pendingAt=nil;settle(t,"Not confirmed");S.refresh() end
    end end
end)

local function systemPattern(text)
    if not text then return end
    return "^"..text:gsub("([%^%$%(%)%.%[%]%*%+%-%?])","%%%1"):gsub("%%s","(.+)").."$"
end
local notFound,ignored=systemPattern(ERR_CHAT_PLAYER_NOT_FOUND_S),systemPattern(CHAT_IGNORED)

-- Who is online -------------------------------------------------------------
-- WoW cannot be asked whether a player is online. But an addon message, which players never see, is answered with
-- "No player named ..." when they are not. Without that answer they are online. The answers are kept out of the chat window.
-- First a name nobody has is tried: only if WoW answers that one does silence mean anything.
local PREFIX,EVERY,SILENCE,LATE,STALE="ThriftyJenkins",15,3,12,60
local presence,pings,asked,hidden={},{},{},{}
local works,nextPing,nextTry=false,0,0
local function seen(key,on) presence[key]={on=on,at=S.now()};S.refresh() end
-- true, false, or nil when that is not known.
function S.online(t)
    local p=presence[t.key]
    if p and S.now()-p.at<=STALE then return p.on end
end
-- True if this line only answers a check. Every chat window asks about the same line.
local function isAnswer(text,line)
    text,line=S.plain(text),S.plain(line)
    if type(text)~="string" then return false end
    local id=type(line)=="number" and line>0 and line or text
    if hidden[id] and (id~=text or GetTime()-hidden[id]<1) then return true end
    local name=notFound and text:match(notFound)
    local key=name and S.playerKey(name)
    local ping=key and pings[key]
    if not ping or GetTime()-ping.at>LATE then return false end
    pings[key],hidden[id],works=nil,GetTime(),true
    if not ping.probe then seen(key,false) end
    return true
end
local addFilter=ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
if addFilter then addFilter("CHAT_MSG_SYSTEM",function(_,_,text,...) return isAnswer(text,(select(10,...))) end) end
local function ping(key,name,probe)
    pings[key]={at=GetTime(),probe=probe}
    local ok,a,b=pcall(C_ChatInfo.SendAddonMessage,PREFIX,"?","WHISPER",name)
    local result=b or a
    local codes=Enum.SendAddonMessageResult or {}
    if ok and result==(codes.TargetOffline or 12) then
        works=true
        if not probe then pings[key]=nil;seen(key,false) end
    elseif not ok or result~=true and result~=(codes.Success or 0) then pings[key]=nil end
end
S.onTick(function(now)
    for key,p in pairs(pings) do
        if now-p.at>LATE then pings[key]=nil
        elseif now-p.at>SILENCE and not p.probe and not p.quiet then p.quiet=true;seen(key,true) end
    end
    if now<nextPing or S.sending or not addFilter or not C_ChatInfo.SendAddonMessage then return end
    local list=S.watched and S.watched() or {}
    if not list[1] or C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
    if not works then
        if now>=nextTry then
            nextTry=now+60
            local nobody=S.noRealms() and "Thriftyzq Nobodyzq" or "Thriftyzqno"
            ping(S.playerKey(nobody),nobody,true)
        end
        return
    end
    for _,t in ipairs(list) do
        -- A whisper on its way tells the same, and its answer must be shown.
        if not t.pendingAt and now-(asked[t.key] or -EVERY)>=EVERY then
            asked[t.key],nextPing=now,now+.3
            return ping(t.key,t.seller)
        end
    end
end)

local function add(t,text,mine)
    t.msgs[#t.msgs+1]={text=text,me=mine or nil,at=S.now()}
    if #t.msgs>60 then table.remove(t.msgs,1) end
end

-- What you whispered in the last minutes to people without a chat here. Not saved. If they answer, their chat starts with it.
local RECENT=600
local recent={}
local function overhear(player,text)
    for k,r in pairs(recent) do if S.now()-r.at>RECENT then recent[k]=nil end end
    local key=S.playerKey(player)
    local r=recent[key] or {msgs={}}
    recent[key],r.at=r,S.now()
    add(r,text,true)
end
-- Which of your listings a whisper is about, and the price in it. nil when it does not look like an offer.
-- about is the item the chat is about so far. Only a link or the name of another listing changes that, never a price that happens to fit.
local DEAL={"offer%a*","take","sell","buy","buying","wtb","accept","cod","auctions?","ah","listed","listing","price","lower","less","cheaper","discount",
    "deal","interested","pay","give","trade","available"}
local COMMON={["the"]=true,["and"]=true,["for"]=true,["with"]=true,["your"]=true,["from"]=true}
-- How many words of an item name are in this text, and the length of the longest.
local function named(name,s)
    local n,longest=0,0
    for word in name:lower():gmatch("%a+") do
        if #word>=3 and not COMMON[word] and has(s,{word}) then n,longest=n+1,math.max(longest,#word) end
    end
    return n,longest
end
function S.readOffer(text,about)
    local mine=S.listings()
    local s=strip(text):lower():gsub("’","'")
    if has(s,{"wts","selling"}) then return end
    local linked
    for id,name in text:gmatch("|Hitem:(%d+).-|h%[(.-)%]|h") do
        id=tonumber(id)
        for _,l in ipairs(mine) do if l.id==id then return l,S.readPrice(text,l.price) end end
        -- Not listed, or no longer, but you bought one.
        linked=linked or {id=id,name=name,cost=S.cost(id,true)}
    end
    if linked then
        if linked.cost then return linked,S.readPrice(text,linked.cost) end
        return
    end
    local dealing=has(s,DEAL)
    local best,most,long=nil,0,0
    for _,l in ipairs(mine) do
        local n,longest=named(l.name,s)
        if n>most or n>0 and n==most and l.id==about then best,most,long=l,n,longest end
    end
    if best then
        local price=S.readPrice(text,best.price)
        -- One short word of the name, like axe, is not enough by itself.
        if (dealing or price) and (not about or about==best.id) or most>1 or long>=6 then return best,price end
    end
    if about or not dealing then return end
    -- No item named: the listing whose price is closest to theirs, or the only item you sell.
    local near,off,offer
    for _,l in ipairs(mine) do
        local price=l.price and S.readPrice(text,l.price)
        local share=price and price/l.price
        if share and share>=.4 and share<=1.1 and (not off or math.abs(1-share)<off) then near,off,offer=l,math.abs(1-share),price end
    end
    if near then return near,offer end
    if not mine[1] or not has(s,{"auctions?","ah","listed","listing"}) then return end
    for _,l in ipairs(mine) do if l.id~=mine[1].id then return end end
    return mine[1]
end
local function readItem(t,text)
    local l,price=S.readOffer(text,t.id or t.about)
    if l then
        if t.id~=l.id then t.counter=nil end
        t.id,t.name,t.ask=l.id,l.name,l.price
    elseif t.id then price=S.readPrice(text,t.ask or S.cost(t.id,true))
    -- A link to something that is not yours. What follows is about that.
    else t.about=tonumber(text:match("|Hitem:(%d+)")) or t.about end
    t.counter=price or t.counter
end
-- Once, for chats that switched to another item because a price happened to fit it.
S.on("PLAYER_LOGIN",function()
    S.db.linksRead=S.db.linksRead or {}
    if S.db.linksRead[S.me] then return end
    S.db.linksRead[S.me]=true
    for _,t in ipairs(S.externals()) do
        local other,same
        for _,m in ipairs(t.id and t.msgs or {}) do
            for id in (m.me and "" or m.text):gmatch("|Hitem:(%d+)") do if tonumber(id)==t.id then same=true else other=true end end
        end
        if other and not same then
            local again={}
            for _,m in ipairs(t.msgs) do if not m.me then readItem(again,m.text) end end
            t.id,t.name,t.ask,t.counter,t.about=again.id,again.name,again.ask,again.counter,again.about
        end
    end
end)
-- True while what someone writes is most likely about the portal you asked them for, so "sure, 1g" is no answer to an offer.
-- t.portal is when you last wrote them about one.
function S.askedPortal(t) return t.portal~=nil and S.now()-t.portal<1800 end
-- What a seller's message means for the offer in their chat.
local function hear(t,text)
    local intent,price,flag=S.readReply(text,t.offer)
    if t.id and t.state~="agreed" and not S.isBought(t) then answered(t.id,t.key,intent,flag,t.state=="sent") end
    -- A follow-up like "thanks" should not erase a price or a yes that still needs an answer.
    if intent or t.state~="replied" then t.intent,t.counter=intent,price end
    if intent=="no" and flag then t.gone=S.now() end
    if intent=="stop" then
        S.db.blocked[t.key]=t.seller
        local unread=t.unread
        shut(t)
        t.unread=unread
        S.print(S.shortName(t.seller).." asked not to be contacted. They will not be whispered again.")
    elseif S.isBought(t) then t.state="bought"
    elseif t.state~="agreed" then t.state="replied" end
end

-- Replies to an offer whose chat is gone ------------------------------------
-- The list of who was whispered still knows the item and the price, so the chat gets them back.
local ANSWER=7*86400
-- The last offer this character made them before that moment: the item and its entry.
local function lastOffer(key,at)
    local id,last
    for item,sellers in pairs(S.db.asked) do
        local x=sellers[key]
        if x and x.offer and not x.offline and x.at<=at and at-x.at<=ANSWER and (not x.me or x.me==S.me) and (not last or x.at>last.at) then id,last=item,x end
    end
    return id,last
end
local function nameOf(id) return S.itemName(id,S.items and S.items[id] and S.items[id].name) end
-- True if this is about one of your auctions instead: it links one, or names it better than the item you made an offer for.
local function aboutMine(text,id)
    local l=S.readOffer(text,id)
    if not l or l.id==id then return false end
    if text:find("|Hitem:"..l.id.."%f[%D]") then return true end
    local s=strip(text):lower():gsub("’","'")
    return named(l.name,s)>named(nameOf(id),s)
end
-- Turns t into the chat about that offer.
local function restore(t,id,x)
    t.external,t.about,t.gone=nil,nil,nil
    t.id,t.name,t.ask,t.offer=id,nameOf(id),x.ask,x.offer
    t.state,t.was,t.intent,t.counter="sent",nil,nil,nil
    S.setLimits(t)
end
-- A chat for this whisper if it answers an offer of yours, otherwise nil. Someone who asked about one of your auctions stays a buyer.
local function revive(player,text)
    local key=S.playerKey(player)
    if S.db.blocked[key] then return end
    local old,at=nil,nil
    for i,x in ipairs(S.externals()) do if x.key==key then old,at=x,i;break end end
    local id,x=lastOffer(key,S.now())
    if not id or old and (old.id and (old.at or 0)>=x.at or S.askedPortal(old)) or aboutMine(text,id) then return end
    -- What they asked about your auction before that stays a chat of its own.
    local t=old and not old.id and old or nil
    if t then table.remove(S.externals(),at)
    else
        local r=recent[key]
        t={key=key,seller=player,msgs=r and S.now()-r.at<=RECENT and r.msgs or {}}
        recent[key]=nil
    end
    restore(t,id,x)
    return t
end
-- Chats that lost their offer before it was kept long enough. What the seller wrote since then is read again.
S.on("PLAYER_LOGIN",function()
    local list,threads=S.externals(),S.threads()
    for i=#list,1,-1 do
        local t,at=list[i],nil
        for _,m in ipairs(t.msgs) do if not m.me then at=m.at end end
        local id,x
        if at and not t.id and not t.portal and not S.thread(t.seller) and not S.db.blocked[t.key] then id,x=lastOffer(t.key,at) end
        for _,m in ipairs(id and t.msgs or {}) do if not m.me and m.at>=x.at and aboutMine(m.text,id) then id=nil;break end end
        if id then
            local closed,offered=t.state=="closed",x.at
            table.remove(list,i)
            restore(t,id,x)
            for _,m in ipairs(t.msgs) do if not m.me and m.at>=offered then hear(t,m.text) end end
            for _,l in ipairs(S.lots()) do
                if l.id==id and l.from and S.playerKey(l.from)==t.key and l.at>=offered then t.state,t.offer,t.intent,t.counter="bought",l.cost,nil,nil;break end
            end
            if closed then shut(t) end
            local to=#threads+1
            for j,o in ipairs(threads) do if (o.at or 0)<=(t.at or 0) then to=j;break end end
            table.insert(threads,to,t)
        end
    end
end)
-- Someone you made no offer to. The chat gets an item once they talk about one of your auctions.
local function external(player,text)
    local key=S.playerKey(player)
    if S.db.blocked[key] then return end
    local t=anyChat(player)
    if not t then
        local r=recent[key]
        t={key=key,seller=player,external=true,msgs=r and S.now()-r.at<=RECENT and r.msgs or {}}
        recent[key]=nil
    end
    seen(key,true)
    add(t,text)
    if not S.askedPortal(t) or text:find("|Hitem:",1,true) then readItem(t,text) end
    t.state,t.was="replied",nil
    t.unread=(tonumber(t.unread) or 0)+1
    if S.set.sound and PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081) end
    S.touch(t)
end

S.on("CHAT_MSG_WHISPER_INFORM",function(text,player)
    text,player=S.plain(text),S.plain(player)
    if not text or not player then return end
    local t=anyChat(player)
    if not t then overhear(player,text) return end
    seen(t.key,true)
    add(t,text,true)
    -- Confirmations arrive in order. Prefer the exact text, else the oldest one waiting.
    local at
    for i,o in ipairs(t.outbox or {}) do if o.text==text then at=i;break end end
    if not at then for i,o in ipairs(t.outbox or {}) do if not o.failed then at=i;break end end end
    if at then
        -- WoW confirms only what it delivered, so the seller is online. Whispers typed in the normal chat do not count.
        local id=itemOf(t,table.remove(t.outbox,at))
        if id and not t.external then remember(id,t,S.now(),S.me) end
    end
    if not t.outbox or not t.outbox[1] then t.pendingAt=nil end
    if t.state=="sending" or t.state=="offline" then t.state="sent" end
    S.touch(t)
end)

-- Whispers also stay in the normal chat.
S.on("CHAT_MSG_WHISPER",function(text,player)
    text,player=S.plain(text),S.plain(player)
    if not text or not player then return end
    local t=S.thread(player) or revive(player,text)
    if not t then return external(player,text) end
    seen(t.key,true)
    add(t,text)
    if not S.askedPortal(t) or S.readReply(text)=="stop" then hear(t,text) end
    t.unread=(tonumber(t.unread) or 0)+1
    if S.set.sound and PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081) end
    S.touch(t)
end)

S.on("CHAT_MSG_SYSTEM",function(text,...)
    text=S.plain(text)
    if not text or isAnswer(text,(select(10,...))) then return end
    local name=notFound and text:match(notFound)
    local t=name and anyChat(name)
    if t and t.pendingAt then
        t.pendingAt=nil
        seen(t.key,false)
        for _,o in ipairs(t.outbox or {}) do
            local id=itemOf(t,o)
            if not o.failed and id and not t.external then remember(id,t,S.now(),S.me,true) end
        end
        settle(t,"Not delivered, offline")
        -- Nothing was delivered, so the seller can be tried again later.
        if t.state=="sending" then t.state="offline";S.db.contacts[t.key]=nil end
        S.refresh()
        return
    end
    name=ignored and text:match(ignored)
    t=name and anyChat(name)
    if t then shut(t);S.db.blocked[t.key]=t.seller;S.refresh() end
end)

-- Where a seller is ----------------------------------------------------------
-- WoW tells a player's zone only through /who, which must be sent from a click or key press and
-- silently drops requests that come too fast. Nothing here is saved.
local WHO_GAP,WHO_WAIT=5,8
local places,looking,muted,lastWho,sendingWho={},nil,nil,-math.huge,false
-- The game opens its Who window for every result, so the frames that listen are paused meanwhile.
local whoFrame=CreateFrame("Frame")
whoFrame:RegisterEvent("WHO_LIST_UPDATE")
local function finishLookup()
    local was=looking
    looking=nil
    for _,f in ipairs(muted or {}) do f:RegisterEvent("WHO_LIST_UPDATE") end
    muted=nil
    C_FriendList.SetWhoToUi(false)
    if was and not was.done and was.lost then was.lost() end
    S.refresh()
end
-- Sends a /who. job has use(), which runs once the results are there, and optionally lost(), for when none came. False if WoW cannot do it.
local function lookUp(query,job)
    if not (C_FriendList and C_FriendList.SendWho and C_FriendList.SetWhoToUi) then return false end
    muted={}
    for _,f in ipairs({GetFramesRegisteredForEvent("WHO_LIST_UPDATE")}) do
        if f~=whoFrame then muted[#muted+1]=f;f:UnregisterEvent("WHO_LIST_UPDATE") end
    end
    job.at=GetTime()
    looking,lastWho=job,job.at
    C_FriendList.SetWhoToUi(true)
    sendingWho=true
    local ok=pcall(C_FriendList.SendWho,query,Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social)
    sendingWho=false
    if not ok then finishLookup() end
    S.refresh()
    return ok
end
-- Seconds until WoW takes the next one.
function S.whoWait() return math.max(looking and 1 or 0,math.ceil(WHO_GAP-(GetTime()-lastWho))) end
-- Returns the last known place: area (nil when not found) and at. The second value is true during a lookup.
function S.place(t) return places[t.key],looking~=nil and looking.key==t.key end
-- Call only from a click or key press. Without force, a place from the last seconds is good enough.
function S.locate(t,force)
    local known=places[t.key]
    if looking or GetTime()-lastWho<WHO_GAP or not force and (S.online(t)==false or known and S.now()-known.at<EVERY) then return false end
    local key=t.key
    return lookUp('n-"'..S.shortName(t.seller)..'"',{key=key,use=function()
        local place={at=S.now()}
        -- The name search also finds longer names that contain this one.
        for i=1,S.plain((C_FriendList.GetNumWhoResults())) or 0 do
            local info=C_FriendList.GetWhoInfo(i)
            local name=info and S.plain(info.fullName)
            if name and S.playerKey(name)==key then place.area=S.plain(info.area);seen(key,true);break end
        end
        places[key]=place
    end})
end
-- Your own /who takes over, so its result shows as usual.
if C_FriendList and C_FriendList.SendWho then
    hooksecurefunc(C_FriendList,"SendWho",function() if looking and not sendingWho then finishLookup() end end)
end
whoFrame:SetScript("OnEvent",function()
    if not looking or looking.done then return end
    looking.use()
    -- The other frames come back on the next tick, after this event has passed them by.
    looking.done=true
    S.refresh()
end)
S.onTick(function(now) if looking and (looking.done or now-looking.at>WHO_WAIT) then finishLookup() end end)

-- Mages for a portal --------------------------------------------------------
-- The mages where you are, from a /who like above. Not saved, but the chats with those you write to are.
local LOW,HIGH=40,60
S.mages={list={}} -- also zone, at, total (how many WoW found), busy, and problem: why there is no result
-- The chat with a mage. It only joins the others once you write to them.
function S.mageChat(m)
    local t=anyChat(m.name)
    if t then return t end
    if not m.chat then
        local r=recent[m.key]
        m.chat={key=m.key,seller=m.name,external=true,state="sent",msgs=r and S.now()-r.at<=RECENT and r.msgs or {}}
    end
    return m.chat
end
-- Call only from a click or key press.
function S.findMages()
    local g=S.mages
    if g.busy then return end
    if S.whoWait()>0 then g.problem="Too soon. Try again in a moment.";return S.refresh() end
    local zone=S.plain(GetRealZoneText and GetRealZoneText())
    if zone=="" then zone=nil end
    local class=LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE.MAGE or "Mage"
    g.busy,g.problem=true,nil
    local ok=lookUp('c-"'..class..'"'..(zone and ' z-"'..zone..'"' or "").." "..LOW.."-"..HIGH,{
        lost=function() g.busy,g.problem=nil,"WoW did not answer. Try again." end,
        use=function()
            local first,last=UnitName("player")
            local me=first and S.playerKey(last and last~="" and S.noRealms() and first.." "..last or first)
            local list,has={},{}
            local n,total=C_FriendList.GetNumWhoResults()
            for i=1,S.plain(n) or 0 do
                local info=C_FriendList.GetWhoInfo(i)
                local name,level=info and S.plain(info.fullName),info and S.plain(info.level) or 0
                local key=name and S.playerKey(name)
                if key and key~=me and not has[key] and not S.db.blocked[key] and (info.filename==nil or S.plain(info.filename)=="MAGE") and level>=LOW and level<=HIGH then
                    has[key]=true
                    list[#list+1]={key=key,name=name,level=level,area=S.plain(info.area)}
                    places[key]={at=S.now(),area=S.plain(info.area)}
                    seen(key,true)
                end
            end
            -- Who you are writing with stays, also when they left.
            for _,m in ipairs(g.list) do
                if not has[m.key] and S.askedPortal(S.mageChat(m)) then m.left=true;list[#list+1]=m end
            end
            for _,m in ipairs(list) do m.talking=S.askedPortal(S.mageChat(m)) end
            table.sort(list,function(a,b)
                if (a.left or false)~=(b.left or false) then return not a.left end
                if a.level~=b.level then return a.level>b.level end
                if a.talking~=b.talking then return a.talking end
                return a.name<b.name
            end)
            g.list,g.zone,g.at,g.busy,g.total=list,zone,S.now(),nil,S.plain(total)
        end})
    if not ok then g.busy,g.problem=nil,"WoW refused the search. Try again." end
    S.refresh()
end
-- Returns true, or false and the reason.
function S.writeMage(m,text)
    local t=S.mageChat(m)
    local ok,why=S.whisper(t,text,true)
    if ok then t.portal=S.now();S.touch(t) end
    return ok,why
end
-- The cities your faction has portals to: name and what the button says.
function S.portals()
    if UnitFactionGroup("player")=="Alliance" then return {{"Stormwind","Port to SW"},{"Ironforge","Port to IF"},{"Darnassus","Port to Darn"}} end
    return {{"Orgrimmar","Port to Org"},{"Undercity","Port to UC"},{"Thunder Bluff","Port to TB"}}
end
function S.portalText(city) return "Hi! I'd like to buy a port to "..city.." from you. Could you please inv me?" end
-- The same in Trade chat, for everyone. asking is true once WAIT seconds have passed without an invite, until it is answered.
local WAIT=10
S.portal={city=1} -- also posted (the city that was asked for), due and asking
function S.tradeText(city)
    local zone=S.plain(GetRealZoneText and GetRealZoneText())
    return "WTB port to "..city..(zone and zone~="" and zone~=city and " from "..zone or "")
end
-- The number and name of the Trade channel, or nil where there is none. In other languages than English it is the second one.
function S.tradeChannel()
    local list={GetChannelList()}
    local second
    for i=1,#list,3 do
        local id,name,off=S.plain(list[i]),S.plain(list[i+1]),S.plain(list[i+2])
        if id and type(name)=="string" and not off then
            if name:find("^Trade") then return id,name end
            if id==2 then second=name end
        end
    end
    if second then return 2,second end
end
-- Call only from a click, WoW requires one. i is the place of the city in S.portals(). Returns true, or false and the reason.
function S.postPortal(i)
    local p=S.portal
    if p.due then return false,"You just posted." end
    local id=S.tradeChannel()
    if not id then return false,"There is no Trade chat here. Go to a city first." end
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return false,"Messages are blocked here right now." end
    local city=S.portals()[i][1]
    if not pcall(C_ChatInfo.SendChatMessage,S.tradeText(city),"CHANNEL",nil,id) then return false,"WoW refused the message." end
    p.city,p.posted,p.at,p.due,p.asking,p.grouped=i,city,S.now(),GetTime()+WAIT,nil,IsInGroup() and true or false
    S.refresh()
    return true
end
S.onTick(function(now)
    local p=S.portal
    if not p.due or now<p.due then return end
    p.due=nil
    -- Someone already invited you.
    p.asking=(p.grouped or not IsInGroup()) and true or nil
    S.refresh()
end)

-- Next steps ----------------------------------------------------------------
function S.accept(t,price)
    local ok,why=S.whisper(t,S.fill(S.set.msgAccept,t,price))
    if ok then t.offer,t.state,t.counter,t.intent,t.unread=price,"agreed",nil,nil,nil;S.touch(t) end
    return ok,why
end
function S.counter(t,price)
    local ok,why=S.whisper(t,S.fill(S.set.msgCounter,t,price))
    if ok then t.offer,t.state,t.counter,t.intent,t.unread=price,"sent",nil,nil,nil;S.touch(t) end
    return ok,why
end
-- Asks again with the offer message, at the price already offered.
function S.offerAgain(t)
    local ok,why=S.whisper(t,S.fill(S.set.msgOffer,t,t.offer))
    if ok then t.state,t.counter,t.intent,t.unread="sent",nil,nil,nil;S.db.contacts[t.key]=S.now();S.touch(t) end
    return ok,why
end
function S.close(t,silent)
    if not silent then
        local ok,why=S.whisper(t,S.fill(S.set.msgClose,t,t.offer))
        if not ok then return false,why end
    end
    shut(t)
    S.refresh()
    return true
end
function S.block(t)
    S.db.blocked[t.key]=t.seller
    shut(t)
    S.refresh()
end

-- Follow-ups for a seller who said no or asked for more than you offered, one per message
-- template: label, message, function, price. Nil when the last reply was not a decline.
function S.followUps(t)
    if t.external or t.state~="replied" or S.db.blocked[t.key] then return end
    if t.intent~="no" and not (t.intent=="price" and t.counter>t.offer) then return end
    local price=t.counter or t.offer
    -- Never counter above what they asked for.
    local best=math.max(t.offer,math.min(S.nice(t.max),t.counter or math.huge))
    return {
        {"Offer "..S.money(t.offer).." again",S.fill(S.set.msgOffer,t,t.offer),function() return S.offerAgain(t) end,t.offer},
        {"Accept "..S.money(price),S.fill(S.set.msgAccept,t,price),function() return S.accept(t,price) end,price},
        {"Counter "..S.money(best),S.fill(S.set.msgCounter,t,best),function() return S.counter(t,best) end,best},
        {"No thanks",S.fill(S.set.msgClose,t,t.offer),function() return S.close(t) end},
    }
end

-- What to do with a yes or a price: label, function, explanation. Nil for anything else.
function S.suggest(t)
    if t.external or t.state~="replied" then return end
    local max=S.nice(t.max)
    if t.intent=="yes" then
        return "Accept at "..S.money(t.offer),function() return S.accept(t,t.offer) end,
            "They said yes. Profit about "..S.money(S.net(t.resale)-t.offer).."."
    elseif t.intent=="price" then
        local gain=S.net(t.resale)-t.counter
        if t.counter<=t.max then
            return "Accept at "..S.money(t.counter),function() return S.accept(t,t.counter) end,
                "They want "..S.money(t.counter)..". Profit about "..S.money(gain).."."
        elseif t.offer<max then
            return "Counter "..S.money(max),function() return S.counter(t,max) end,
                "They want "..S.money(t.counter)..", above your limit ("..(gain>=0 and "profit only " or "a loss of ")..S.money(math.abs(gain)).."). Your limit is "..S.money(max).."."
        end
        return "No thanks",function() return S.close(t) end,"They want "..S.money(t.counter)..", above your limit of "..S.money(t.max).."."
    end
end
