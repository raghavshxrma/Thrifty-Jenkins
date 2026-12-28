-- Chats: one conversation per seller, with the reply understood and the next step ready.
local _,S=...

S.states={ -- label, and its role in the theme
    sending={"Sending","muted"},sent={"Waiting","muted"},offline={"Offline","muted"},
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
-- Newest activity first. Keeps the most recent 100 conversations.
function S.touch(t)
    local list=S.threads()
    for i,x in ipairs(list) do if x==t then table.remove(list,i);break end end
    t.at=S.now()
    table.insert(list,1,t)
    while #list>100 do table.remove(list) end
    S.refresh()
end
function S.unread()
    local n=0
    for _,t in ipairs(S.threads()) do if t.unread then n=n+1 end end
    return n
end
-- True once the seller has written anything. Only these conversations are listed in Chats.
function S.hasReply(t)
    for _,m in ipairs(t.msgs) do if not m.me then return true end end
    return false
end
-- Closing remembers the previous state, so a chat can be reopened and a purchase still counts.
local function shut(t)
    if t.state~="closed" then t.was=t.state end
    t.state,t.unread="closed",nil
end
function S.isBought(t) return t.state=="bought" or t.state=="closed" and t.was=="bought" end
function S.reopen(t)
    if t.state~="closed" then return end
    -- An offer that never went out has nothing left to wait for.
    t.state=t.was and t.was~="sending" and t.was or "sent"
    t.was=nil
    S.touch(t)
end
-- Listed chats to tidy up: nothing happened for a day, and no unread reply or agreed deal is waiting.
local OLD=86400
function S.oldChats()
    local list={}
    for _,t in ipairs(S.threads()) do
        if S.hasReply(t) and t.state~="closed" and t.state~="agreed" and t.state~="sending" and not t.unread and S.now()-(t.at or 0)>=OLD then list[#list+1]=t end
    end
    return list
end
function S.closeOld()
    for _,t in ipairs(S.oldChats()) do shut(t) end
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
function S.readReply(text,offer)
    local s=strip(text):lower():gsub("[’`]","'")
    if has(s,{"stop whispering","stop messaging","don't whisper","dont whisper","stop spamming","reported","leave me alone"}) then return "stop" end
    if has(s,{"already sold","just sold","sold it","sold them"}) then return "no" end
    local price=S.readPrice(text,offer)
    if price and price~=offer then return "price",price end
    local plain=s:gsub("no problem",""):gsub("no worries",""):gsub("why not","")
    if has(plain,{"no","nah","nope","not","can't","cant","won't","wont","don't","dont","gone","too low","pass"}) then return "no" end
    if price or has(s,{"yes","yeah","yea","yep","yup","ya","sure","ok","okay","k","deal","sold","sounds good","cod","works","fine","done"}) or s~=plain then
        if s:find("%?") and not has(s,{"yes","yeah","yea","yep","sure","ok","okay","deal"}) then return "question" end
        return "yes"
    end
    if s:find("%?") then return "question" end
end

-- Who was whispered about which item --------------------------------------------
-- Kept apart from the chats, because a chat only knows the last item and old chats are dropped.
local KEEP=90*86400
local function remember(id,key,at,offer)
    local asked=S.db.asked
    asked[id]=asked[id] or {}
    asked[id][key]={at=at,offer=offer}
end
-- The last whisper to this seller about this item: at and offer, or nil. offer can be unknown.
function S.askedBefore(id,seller)
    local item=S.db.asked[id]
    return item and item[S.playerKey(seller)]
end
S.on("PLAYER_LOGIN",function()
    if not S.db.asked then
        -- The first time, read it from the saved chats. Offers contain the link of their item.
        S.db.asked={}
        for _,threads in pairs(S.db.chats) do for _,t in ipairs(threads) do
            local id
            for _,m in ipairs(t.msgs) do if m.me then
                id=tonumber(m.text:match("|Hitem:(%d+)")) or id or t.id
                if id then remember(id,t.key,m.at,id==t.id and t.offer or nil) end
            end end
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
function S.whisper(t,text)
    if text=="" then return false,"Write a message first." end
    if #text>255 then return false,"The message is longer than 255 characters." end
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return false,"Whispers are blocked here right now." end
    local ok=pcall(C_ChatInfo.SendChatMessage,text,"WHISPER",nil,t.seller)
    if not ok then return false,"WoW refused the whisper." end
    t.pendingAt=S.now()
    t.outbox=t.outbox or {}
    table.insert(t.outbox,{text=text,at=S.now(),id=t.id})
    S.refresh()
    return true
end
-- Messages WoW has not confirmed. failed holds the reason once we stop waiting.
local function settle(t,reason)
    for _,o in ipairs(t.outbox or {}) do o.failed=o.failed or reason end
end
function S.retry(t,entry)
    local ok,why=S.whisper(t,entry.text)
    if not ok then return false,why end
    for i,o in ipairs(t.outbox) do if o==entry then table.remove(t.outbox,i);break end end
    if t.state=="offline" then t.state="sending";S.db.contacts[t.key]=S.now() end
    t.notice=nil
    S.touch(t)
    return true
end
S.on("PLAYER_LOGIN",function() for _,t in ipairs(S.threads()) do settle(t,"Not confirmed") end end)
S.onTick(function()
    for _,t in ipairs(S.threads()) do
        if t.pendingAt and S.now()-t.pendingAt>15 then t.pendingAt=nil;settle(t,"Not confirmed");S.refresh() end
    end
end)

local function add(t,text,mine)
    t.msgs[#t.msgs+1]={text=text,me=mine or nil,at=S.now()}
    if #t.msgs>60 then table.remove(t.msgs,1) end
end

S.on("CHAT_MSG_WHISPER_INFORM",function(text,player)
    text,player=S.plain(text),S.plain(player)
    if not text or not player then return end
    local t=S.thread(player)
    if not t then return end
    add(t,text,true)
    -- Confirmations arrive in order. Prefer the exact text, else the oldest one waiting.
    local at
    for i,o in ipairs(t.outbox or {}) do if o.text==text then at=i;break end end
    if not at then for i,o in ipairs(t.outbox or {}) do if not o.failed then at=i;break end end end
    if at then
        -- Only what WoW delivered counts, and nothing typed in the normal chat.
        local id=table.remove(t.outbox,at).id or t.id
        if id then remember(id,t.key,S.now(),id==t.id and t.offer or nil) end
    end
    if not t.outbox or not t.outbox[1] then t.pendingAt=nil end
    t.notice=nil
    if t.state=="sending" or t.state=="offline" then t.state="sent" end
    S.touch(t)
end)

-- Only sellers you contacted appear here. Everyone else stays in normal chat.
S.on("CHAT_MSG_WHISPER",function(text,player)
    text,player=S.plain(text),S.plain(player)
    if not text or not player then return end
    local t=S.thread(player)
    if not t then return end
    add(t,text)
    local intent,price=S.readReply(text,t.offer)
    -- A follow-up like "thanks" should not erase a price or a yes that still needs an answer.
    if intent or t.state~="replied" then t.intent,t.counter=intent,price end
    if intent=="stop" then
        S.db.blocked[t.key]=t.seller
        local unread=t.unread
        shut(t)
        t.unread=unread
        S.print(S.shortName(t.seller).." asked not to be contacted. They will not be whispered again.")
    elseif S.isBought(t) then t.state="bought"
    elseif t.state~="agreed" then t.state="replied" end
    t.unread=(tonumber(t.unread) or 0)+1
    if S.set.sound and PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081) end
    S.touch(t)
end)

local function systemPattern(text)
    if not text then return end
    return "^"..text:gsub("([%^%$%(%)%.%[%]%*%+%-%?])","%%%1"):gsub("%%s","(.+)").."$"
end
local notFound,ignored=systemPattern(ERR_CHAT_PLAYER_NOT_FOUND_S),systemPattern(CHAT_IGNORED)
S.on("CHAT_MSG_SYSTEM",function(text)
    text=S.plain(text)
    if not text then return end
    local name=notFound and text:match(notFound)
    local t=name and S.thread(name)
    if t and t.pendingAt then
        t.pendingAt=nil
        settle(t,"Not delivered, offline")
        -- Nothing was delivered, so the seller can be tried again later.
        if t.state=="sending" then t.state="offline";S.db.contacts[t.key]=nil end
        t.notice="Offline. The last message was not delivered."
        S.refresh()
        return
    end
    name=ignored and text:match(ignored)
    t=name and S.thread(name)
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
    looking=nil
    for _,f in ipairs(muted or {}) do f:RegisterEvent("WHO_LIST_UPDATE") end
    muted=nil
    C_FriendList.SetWhoToUi(false)
    S.refresh()
end
-- Returns the last known place: area (nil when not found) and at. The second value is true during a lookup.
function S.place(t) return places[t.key],looking~=nil and looking.key==t.key end
-- Call only from a click or key press. Without force, a place from the last minute is good enough.
function S.locate(t,force)
    local known=places[t.key]
    if looking or GetTime()-lastWho<WHO_GAP or not force and known and S.now()-known.at<60 then return false end
    if not (C_FriendList and C_FriendList.SendWho and C_FriendList.SetWhoToUi) then return false end
    muted={}
    for _,f in ipairs({GetFramesRegisteredForEvent("WHO_LIST_UPDATE")}) do
        if f~=whoFrame then muted[#muted+1]=f;f:UnregisterEvent("WHO_LIST_UPDATE") end
    end
    looking,lastWho={key=t.key,at=GetTime()},GetTime()
    C_FriendList.SetWhoToUi(true)
    sendingWho=true
    local ok=pcall(C_FriendList.SendWho,'n-"'..S.shortName(t.seller)..'"',Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social)
    sendingWho=false
    if not ok then finishLookup() end
    S.refresh()
    return ok
end
-- Your own /who takes over, so its result shows as usual.
if C_FriendList and C_FriendList.SendWho then
    hooksecurefunc(C_FriendList,"SendWho",function() if looking and not sendingWho then finishLookup() end end)
end
whoFrame:SetScript("OnEvent",function()
    if not looking or looking.done then return end
    local place={at=S.now()}
    -- The name search also finds longer names that contain this one.
    for i=1,S.plain((C_FriendList.GetNumWhoResults())) or 0 do
        local info=C_FriendList.GetWhoInfo(i)
        local name=info and S.plain(info.fullName)
        if name and S.playerKey(name)==looking.key then place.area=S.plain(info.area);break end
    end
    places[looking.key]=place
    -- The other frames come back on the next tick, after this event has passed them by.
    looking.done=true
    S.refresh()
end)
S.onTick(function(now) if looking and (looking.done or now-looking.at>WHO_WAIT) then finishLookup() end end)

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
    if t.state~="replied" or S.db.blocked[t.key] then return end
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

-- The one action that most likely comes next: label, function, explanation.
function S.suggest(t)
    if t.state=="agreed" then return nil,nil,"Agreed at "..S.money(t.offer)..". Check the mailbox for a COD, or invite and trade." end
    if t.state~="replied" then return end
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
    elseif t.intent=="no" then
        if t.offer<max then
            return "Counter "..S.money(max),function() return S.counter(t,max) end,"They declined. You can still go up to "..S.money(max).."."
        end
        return "Thanks anyway",function() return S.close(t) end,"They declined, and you are already at your limit."
    end
    return nil,nil,"Read their message and reply below."
end
