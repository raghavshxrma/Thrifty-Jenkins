-- Messenger: the Chats page. Conversation list, chat bubbles, deal card and reply box.
local _,S=...
local ui=S.ui
local text,para,panel,button,hint,color=ui.text,ui.para,ui.panel,ui.button,ui.hint,ui.color
local LEFT,RIGHT,WIDE=10,280,ui.W-290     -- left pane x, right pane x and width
local VIEW,BUBBLE=358,380                 -- message area height, widest bubble text
-- Item links read as plain names in one-line previews.
local function flat(s) return (s:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|cn[^:]*:",""):gsub("|r",""):gsub("|H.-|h(.-)|h","%1")) end
local function when(at)
    local age=S.now()-at
    if age<60 then return "now" end
    if date("%Y%j",at)==date("%Y%j",S.now()) then return S.clock(at) end
    return age<6*86400 and date("%a",at) or date("%b %d",at)
end
local function lastLine(t)
    local o=t.outbox and t.outbox[#t.outbox]
    local m=t.msgs[#t.msgs]
    if o and (not m or o.at>=m.at) then return o.failed and color("bad",o.failed) or "Sending: "..flat(o.text) end
    return m and (m.me and "You: " or "")..flat(m.text) or ""
end
-- unknown is shown when nobody looked yet.
local function placeText(t,unknown)
    local place,busy=S.place(t)
    local online=S.online(t)
    if online==false then return color("muted","Offline") end
    if not place then return color("muted",busy and "Looking up location..." or unknown) end
    local age=S.now()-place.at
    return (place.area and color("text",place.area) or color("muted",online and "Location not found" or "Not found, may be offline"))
        ..(age>=60 and color("muted","  "..(age<3600 and math.floor(age/60).."m" or math.floor(age/3600).."h").." ago") or "")
end
local LETTER="Interface\\Icons\\INV_Letter_15" -- for a chat without an item
local function itemText(t) return t.id and S.colorName(t.id,t.name) or "" end
local function waiting(t) return t.unread or t.state=="replied" or t.state=="agreed" end
-- Label, width, test. Closed chats leave the first list once read, but a search there still finds them.
local filters={
    {"All",79,function(t,query) return t.state~="closed" or t.unread or query~="" end},
    {"Pinned",79,function(t) return t.pinned end},
    {"External",79,function(t,query) return t.external and (t.state~="closed" or t.unread or query~="") end},
}
-- Not in the row of tabs, but behind a button below the list.
local CLOSED=#filters+1
local closedFilter={"Closed",0,function(t) return t.state=="closed" end}

-- The messages of a chat, as bubbles that scroll. widest is the widest bubble text, and retry(entry) runs at a click on a
-- message that was not delivered. Frames are reused, and rebuilt only when something changed.
local function conversation(parent,x,top,wide,tall,widest,retry)
    local scroll=CreateFrame("ScrollFrame",nil,parent)
    scroll:SetPoint("TOPLEFT",x,top);scroll:SetSize(wide,tall);scroll:EnableMouseWheel(true)
    local inner=CreateFrame("Frame",nil,scroll);inner:SetSize(wide,tall);scroll:SetScrollChild(inner)
    local bubbles,labels,at,range={},{},0,0
    local latest=button(parent,x+wide/2-75,top-tall+30,150,"Jump to latest",function() at=range;scroll:SetVerticalScroll(at);S.refresh() end,"primary")
    local track=ui.scrollbar(parent,x+wide-4,top-2,tall-4,function(to) at=to;scroll:SetVerticalScroll(at);S.refresh() end)
    latest:SetFrameLevel(scroll:GetFrameLevel()+20)
    scroll:SetScript("OnMouseWheel",function(_,d) at=math.max(0,math.min(range,at-d*45));scroll:SetVerticalScroll(at);S.refresh() end)
    local function bubble(i)
        if bubbles[i] then return bubbles[i] end
        local b=panel(inner,0,0,10,10,"panel",false)
        b.t=b:CreateFontString(nil,"OVERLAY",(S.font("text","M")))
        b.t:SetPoint("TOPLEFT",10,-7);b.t:SetJustifyH("LEFT");b.t:SetWordWrap(true)
        b:SetHyperlinksEnabled(true)
        b:SetScript("OnHyperlinkEnter",function(self,link) GameTooltip:SetOwner(self,"ANCHOR_CURSOR");GameTooltip:SetHyperlink(link);GameTooltip:Show() end)
        b:SetScript("OnHyperlinkLeave",function() GameTooltip:Hide() end)
        b:SetScript("OnMouseUp",function() if b.entry and b.entry.failed then retry(b.entry) end end)
        bubbles[i]=b
        return b
    end
    local function layout(t,room)
        local y,nb,nl=8+room,0,0
        local function label(str,side)
            nl=nl+1
            local l=labels[nl] or text(inner,0,0,wide-36,"","muted")
            labels[nl]=l
            l:ClearAllPoints();l:SetPoint("TOPLEFT",12,-y);l:SetJustifyH(side);l:SetText(str);l:Show()
            y=y+15
        end
        local function put(str,mine,entry)
            nb=nb+1
            local b=bubble(nb)
            b.entry=entry
            local role=entry and entry.failed and "failed" or mine and "mine" or "raised"
            str=S.tint(str,role)
            b.t:SetWidth(widest);b.t:SetText(str)
            local w=math.min(widest,math.ceil(b.t:GetUnboundedStringWidth())+2)
            b.t:SetWidth(w)
            local h=math.ceil(b.t:GetStringHeight())+14
            b:ClearAllPoints();b:SetSize(w+20,h)
            b:SetPoint("TOPLEFT",mine and wide-w-44 or 12,-y)
            local c=S.theme[role]
            b:SetBackdropColor(c[1],c[2],c[3],entry and not entry.failed and .55 or 1)
            b:EnableMouse(true);b:Show()
            y=y+h+3
        end
        local day,side,last
        local out,done=t.outbox or {},0
        -- Undelivered messages keep their place in time.
        local function pending(before)
            while out[done+1] and (not before or out[done+1].at<before) do
                done=done+1
                local o=out[done]
                put(o.text,true,o)
                label(o.failed and color("bad",o.failed..". Click the message to try again.") or "Sending...","RIGHT")
                side=nil
            end
        end
        for _,m in ipairs(t.msgs) do
            pending(m.at)
            local d,mine=date("%Y%j",m.at),m.me and true or false
            if d~=day then
                label(d==date("%Y%j",S.now()) and "Today" or date("%A, %b %d",m.at),"CENTER")
                day,side=d,nil
            end
            -- One heading per burst of messages, like other messengers.
            if side~=mine or m.at-last>300 then
                y=y+5
                label((mine and "" or S.shortName(t.seller).."  ")..S.clock(m.at),mine and "RIGHT" or "LEFT")
            end
            put(m.text,mine)
            side,last=mine,m.at
        end
        pending()
        if t.msgs[1] and t.msgs[#t.msgs].me and not (t.outbox and t.outbox[1]) then label("Delivered","RIGHT") end
        for i=nb+1,#bubbles do bubbles[i]:Hide() end
        for i=nl+1,#labels do labels[i]:Hide() end
        inner:SetHeight(math.max(tall,y+6))
        return math.max(0,y+6-tall)
    end
    local drawn,stamp
    local v={}
    function v.toEnd() at=math.huge end
    -- Puts a frame above the bubbles.
    function v.over(f) f:SetFrameLevel(scroll:GetFrameLevel()+20) end
    -- room is kept free at the top.
    function v.update(t,room)
        room=room or 0
        local out={}
        for _,o in ipairs(t.outbox or {}) do out[#out+1]=o.text..(o.failed or "") end
        local m=t.msgs[#t.msgs]
        local now=table.concat({#t.msgs,m and m.at or 0,m and m.text or "",date("%j",S.now()),S.set.theme,S.set.accent,table.concat(out,"\n"),room},"/")
        if drawn~=t or stamp~=now then
            local follow=drawn~=t or at>=range-4
            range=layout(t,room)
            at=follow and range or math.min(at,range)
            scroll:SetVerticalScroll(at)
            drawn,stamp=t,now
        end
        latest:SetShown(at<range-40)
        track.set(at,tall,tall+range)
    end
    return v
end

function S.buildMessenger(p)
    local current,problem,filter,query,offset=nil,nil,1,"",0
    local drafts=setmetatable({},{__mode="k"})
    local shown,rows={},{}
    -- The chats on screen, the open one first.
    local function watched()
        local list={current}
        for _,r in ipairs(rows) do if r.thread and r.thread~=current and r:IsShown() then list[#list+1]=r.thread end end
        return list
    end
    -- Whose online status is kept up to date: nobody while this page is closed.
    function S.watched() return p:IsVisible() and watched() or nil end
    -- WoW allows one location lookup per click, so each click takes the next one that is due.
    local function locate() for _,t in ipairs(watched()) do if S.locate(t) then return end end end
    local function pick(t) current=t;t.unread=nil;problem=nil;locate();S.refresh() end
    S.showThread=pick
    local function act(fn)
        if not current or not fn then return end
        local ok,why=fn()
        problem=not ok and why or nil
        locate()
        S.refresh()
    end

    -- Closes without a message. If it was the open chat, the next one in the list takes its place.
    local function finish(t)
        if t==current then
            local after
            for i,x in ipairs(shown) do if x==t then after=shown[i+1] or shown[i-1];break end end
            S.close(t,true)
            current,problem=after,nil
            locate()
        else S.close(t,true) end
    end

    -- Conversation list -----------------------------------------------------
    local side=panel(p,1,0,268,ui.PAGE-1,"side",false)
    ui.rect(side,267,0,1,ui.PAGE-1,"line")
    ui.search(side,LEFT,-10,247,"Search name or item",function(str) query=str;S.refresh() end)
    local tabs=ui.segments(side,LEFT,-40,filters,function(i) filter,offset=i,0;locate();S.refresh() end,22,5)
    for i,symbol in ipairs({"chat","pin","person"}) do tabs[i].mark(symbol) end
    hint(tabs[3],"External",function() return {"Everyone who whispered you without an offer from you, about one of your auctions or anything else."} end)
    -- How many of them have something new, on the corner of the tab.
    local fresh=panel(tabs[3],65,5,18,14,"accent",false)
    fresh.n=text(fresh,0,-2,18,"","onAccent",nil,"CENTER")
    local area=CreateFrame("Frame",nil,side)
    area:SetPoint("TOPLEFT",0,-70);area:SetSize(267,424);area:EnableMouseWheel(true)
    local bar=ui.scrollbar(side,258,-72,418,function(to) offset=math.floor(to+.5);S.refresh() end)
    area:SetScript("OnMouseWheel",function(_,d) offset=offset-d;S.refresh() end)
    for i=1,7 do
        local r=CreateFrame("Button",nil,area)
        r:SetPoint("TOPLEFT",0,-(i-1)*60);r:SetSize(257,59)
        r.bg=r:CreateTexture(nil,"BACKGROUND");r.bg:SetAllPoints()
        r.mark=ui.rect(r,0,0,3,59,"accent")
        local hi=r:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.06)
        r.icon=ui.icon(r,11,-14,30)
        r.light=ui.light(r,50,-9)
        r.name=text(r,63,-6,107,"","text","M")
        r.time=text(r,170,-8,56,"","muted",nil,"RIGHT")
        r.item=text(r,50,-22,176,"")
        r.last=text(r,50,-34,176,"","muted")
        r.place=text(r,50,-46,176,"","muted")
        r.badge=panel(r,230,-29,22,16,"accent",false)
        r.badge.n=text(r.badge,0,-3,22,"","onAccent",nil,"CENTER")
        r.close=button(r,232,-4,20,"x",function() if r.thread then finish(r.thread) end end,"ghost",20)
        hint(r.close,"Close chat",function() return {"Moves it to Closed without sending anything. A new reply brings it back."} end)
        r:SetScript("OnClick",function() if r.thread then pick(r.thread) end end)
        S.bindChart(r,function() if r.thread then return r.thread.id,r.thread.name end end)
        rows[i]=r
    end
    local function tidy(list)
        S.closeAll(list)
        if current and current.state=="closed" then current,problem=nil,nil end
        S.refresh()
    end
    local clean=button(side,LEFT,-498,121,"",function() tidy(S.deadChats()) end,nil,22)
    hint(clean,"Clean up",function() return {"Moves every chat marked Declined or Listing sold to Closed, without sending anything.",
        "Unread replies and pinned chats stay open. A new reply brings a chat back."} end)
    local archive=button(side,LEFT+126,-498,121,"",function() filter,offset=filter==CLOSED and 1 or CLOSED,0;locate();S.refresh() end,nil,22)
    hint(archive,"Closed chats",function() return {filter==CLOSED and "Click to go back to all chats." or "Shows the chats you closed. Open one to reopen it."} end)
    -- Only there while there are old chats.
    local sweep=button(side,LEFT+84,-498,79,"",function() tidy(S.oldChats()) end,nil,22)
    hint(sweep,"Close old chats",function() return {"Closes every chat with no activity for 24 hours, without sending anything.",
        "Unread replies, agreed deals and pinned chats stay open."} end)
    local noneLeft=para(area,16,-20,230,90,"","muted",nil,"CENTER")

    -- Conversation ------------------------------------------------------------
    local none=ui.empty(p,RIGHT+40,-200,WIDE-80)
    local body=CreateFrame("Frame",nil,p);body:SetPoint("TOPLEFT",0,0);body:SetSize(ui.W,ui.PAGE)
    local lit=ui.light(body,RIGHT,-13)
    local name=text(body,RIGHT+15,-9,ui.W-245-RIGHT,"","text","L")
    local state=text(body,RIGHT,-31,60)
    local where=CreateFrame("Button",nil,body)
    where:SetPoint("TOPLEFT",RIGHT+62,-27);where:SetSize(ui.W-230-RIGHT-62,18)
    where.t=text(where,0,-4,ui.W-230-RIGHT-62)
    where:SetScript("OnClick",function() if current then S.locate(current,true) end end)
    hint(where,"Location",function() return {"Where this player was when last looked up. The dot is green while they are online, and is checked every 15 seconds.",
        "WoW looks up a location only when you click. Any click on this page updates one that is older than 15 seconds."} end)
    -- What to do with this seller, from left to right.
    local function tool(i,fn,tip) return ui.round(body,ui.W-218+(i-1)*36,-11,28,function() if current then fn(current) end end,tip) end
    local decline=tool(1,function(t) S.setDeclined(t,not S.declined(t)) end,function()
        if current and S.declined(current) then return {"They count as a no for this item and are skipped. Click if that is wrong, so they can get an offer again."} end
        return {"For an answer that means no without saying so. They are skipped for this item from now on, like after a no. Nothing is sent."}
    end)
    local pin=tool(2,function(t)
        t.pinned=not t.pinned or nil
        if t.pinned then S.reopen(t) end
        S.refresh()
    end,function() return {"Keeps this chat in the Pinned tab until you unpin or close it."} end)
    local flipper=tool(3,function(t)
        if S.db.flippers[t.key] then S.removeFlipper(t.key) else S.addFlippers(t.seller) end
    end,function() return {"Known flippers are left out of the sellers of every item and never get another offer. You can still chat here.",
        "The whole list is in Settings, General."} end)
    local invite=tool(4,function(t) (C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit)(t.seller) end,function() return {"Makes it easier to meet up and trade."} end)
    invite.set("invite","normal","Invite to group")
    local done=tool(5,function(t) if t.state=="closed" then S.reopen(t) else finish(t) end end,function()
        return {current and current.state=="closed" and "Moves it back to your open chats." or "Moves it to Closed without sending anything. A new reply brings it back."}
    end)
    local block=tool(6,function(t)
        if S.db.blocked[t.key] then S.db.blocked[t.key]=nil;S.refresh() else S.block(t) end
    end,function() return {current and current.external and "Whispers from blocked players no longer appear here."
        or "Blocked sellers never get another offer from you, for any item."} end)

    -- The deal at a glance
    local card=panel(body,RIGHT,-52,WIDE,50)
    local cardIcon=ui.icon(card,10,-10,30)
    local cardItem=para(card,50,-12,172,28,"")
    local plain=para(card,50,-12,WIDE-70,28,"Not about one of your auctions so far. When they name an item you have listed, its price and your profit show up here.","muted")
    local prices={}
    local SELLER={{"Their listing","What they ask on the auction house."},
        {"7D avg","Average of the lowest ask in each hour of the last 7 days. Gray means fewer days are known so far."},
        {"Your offer","The last price you offered or agreed to."},{"Your limit","The most to pay and still meet your minimum profit and return."},
        {"Profit","What you make at your offer, after the 5% cut."}}
    local BUYER={{"Your listing","Your price on the auction house."},{"After the cut","What the auction house would pay you, after its 5% cut."},
        {"Their offer","The last price they named. Green means it is at least what the auction house would pay you."},
        {"You paid","What you paid for the copy on the auction house."},
        {"Profit","What you make at their offer. There is no cut when you trade directly, but cancel your auction first: its deposit is lost."}}
    for i,c in ipairs(SELLER) do
        prices[i]=ui.stat(card,236+(i-1)*86,-9,84,c[1],c[2])
    end
    -- Takes the place of the prices once their listing is gone.
    local gone=CreateFrame("Frame",nil,card)
    gone:SetPoint("TOPLEFT",236,-9);gone:SetSize(WIDE-246,34);gone:EnableMouse(true)
    text(gone,0,-9,WIDE-246,"Listing sold","warn","L")
    hint(gone,"Listing sold",function() return {"Their listing is no longer on the auction house, or they told you it sold. WoW does not say why a listing is gone, so it can also have expired or been taken down.",
        "Checked every 2 minutes while the auction house and this page are open. The prices come back if they list it again."} end)

    local talk=conversation(body,RIGHT,-106,WIDE,VIEW,BUBBLE,function(e) act(function() return S.retry(current,e) end) end)

    -- Only there when they said yes or named a price, or when something is wrong.
    local step=panel(body,RIGHT,-106,WIDE-8,44,"raised","accent")
    talk.over(step)
    local advice=para(step,12,-9,WIDE-310,28)
    local nextFn
    local primary=button(step,WIDE-150,-10,132,"",function() act(nextFn) end,"primary")
    local accept=button(step,WIDE-286,-10,130,"",function() act(function() return S.accept(current,current.counter) end) end)

    -- Reply box. Enter sends and keeps typing. Drafts are kept per conversation.
    local box=panel(body,RIGHT,-470,WIDE-78,48,"input")
    local reply=CreateFrame("EditBox",nil,box)
    reply:SetPoint("TOPLEFT",9,-7);reply:SetSize(WIDE-96,36)
    reply:SetMultiLine(true);reply:SetFontObject((select(2,S.font("text","M"))));reply:SetAutoFocus(false);reply:SetMaxBytes(256)
    local placeholder=text(box,10,-8,WIDE-100,"","faint","M")
    box:EnableMouse(true);box:SetScript("OnMouseDown",function() reply:SetFocus() end)
    local function edge(role) local c=S.theme[role];box:SetBackdropBorderColor(c[1],c[2],c[3],1) end
    reply:SetScript("OnEditFocusGained",function() edge("accent") end)
    reply:SetScript("OnEditFocusLost",function() edge("line") end)
    local function send()
        act(function()
            local message=reply:GetText():gsub("[\r\n]+"," "):match("^%s*(.-)%s*$")
            local ok,why=S.whisper(current,message)
            if ok then drafts[current]=nil;reply:SetText("");talk.toEnd() end
            return ok,why
        end)
    end
    button(body,RIGHT+WIDE-72,-470,72,"Send",send,"primary",48)
    reply:SetScript("OnEnterPressed",send)
    reply:SetScript("OnEscapePressed",reply.ClearFocus)
    reply:SetScript("OnTextChanged",function(self,user)
        if user and current then drafts[current]=self:GetText() end
        placeholder:SetShown(self:GetText()=="")
    end)

    local drawn
    local function drawList()
        local first,rest,replied,closed,buyers={},{},false,0,0
        local test=(filters[filter] or closedFilter)[3]
        for _,t in ipairs(S.allChats()) do
            local answered=S.hasReply(t)
            replied=replied or answered
            if answered and t.state=="closed" then closed=closed+1 end
            if t.external and t.unread then buyers=buyers+1 end
            local found=query=="" or t.seller:lower():find(query,1,true) or t.id and S.itemName(t.id,t.name):lower():find(query,1,true)
            if answered and found and test(t,query) then table.insert(waiting(t) and first or rest,t) end
        end
        -- Chats that need you stay above the ones waiting for the seller.
        for _,t in ipairs(rest) do first[#first+1]=t end
        shown=first
        if not current and filter==1 and query=="" then current=shown[1] end
        local old=filter==1 and query=="" and #S.oldChats() or 0
        local fit=#rows
        sweep:SetShown(old>0)
        local dead=#S.deadChats()
        clean:SetWidth(old>0 and 79 or 121);clean:SetText(dead>0 and "Clean up ("..dead..")" or "Clean up");clean:SetEnabled(dead>0)
        archive:ClearAllPoints();archive:SetPoint("TOPLEFT",old>0 and LEFT+168 or LEFT+126,-498);archive:SetWidth(old>0 and 79 or 121)
        sweep:SetText("Close "..old.." old")
        offset=math.max(0,math.min(offset,#shown-fit))
        bar.set(offset,fit,#shown)
        for i,r in ipairs(rows) do
            local t=shown[i+offset]
            r.thread=t
            r:SetShown(t~=nil)
            if t then S.rebindChart(r,t.id,t.name) end
            if t then
                local label,role=S.stateLabel(t)
                local c=S.theme.accent
                r.bg:SetColorTexture(c[1],c[2],c[3],t==current and .16 or 0);r.mark:SetShown(t==current)
                r.icon.item(t.id,LETTER)
                r.name:SetText(t.unread and color("head",S.shortName(t.seller)) or S.shortName(t.seller))
                r.time:SetText(when(t.at or S.now()))
                r.light.set(S.online(t));r.place:SetText(placeText(t,"Location unknown"))
                r.item:SetText(color(role,label).."  "..itemText(t))
                r.last:SetText(S.listingSold(t) and not t.unread and color("warn","Listing sold") or lastLine(t))
                r.close:SetShown(t.state~="closed")
                r.badge:SetShown(t.unread and true or false)
                r.badge.n:SetText(tostring(tonumber(t.unread) or 1))
            end
        end
        noneLeft:SetText(#shown==0 and (query~="" and "No matches." or filter==1 and (replied and "No open chats." or S.threads()[1] and "No replies yet." or "")
            or filter==2 and "No pinned chats. Open a chat and click the pin."
            or filter==CLOSED and "No closed chats."
            or "Nobody has whispered you yet. Everyone who does without an offer from you appears here."
                ..(S.listings()[1] and "" or " Open the auction house once, so the addon knows your auctions.")) or "")
        fresh:SetShown(buyers>0);fresh.n:SetText(buyers>99 and "99" or tostring(buyers))
        archive:SetText(closed>0 and "Closed ("..closed..")" or "Closed");archive.style(filter==CLOSED and "picked" or "normal")
        tabs.set(filter)
    end

    -- For the click on the Chats tab, which shows a chat without picking one.
    function S.locateShown()
        if not current then drawList() end
        locate()
    end

    return function()
        if current and p:IsVisible() then current.unread=nil end
        drawList()
        body:SetShown(current~=nil)
        if current then none.set()
        elseif shown[1] then none.set("Select a chat on the left")
        elseif S.allChats()[1] then none.set("Sellers appear here when they reply","Replies also pop up on screen while you do something else.")
        else none.set("No conversations yet","Whisper sellers from the Deals tab. Their replies appear here.","Find deals",function() S.show("Deals","Deals") end) end
        if not current then return end
        local t=current
        local who=S.shortName(t.seller)
        name:SetText(who);lit.set(S.online(t))
        local now,role=S.stateLabel(t)
        state:SetText(color(role,now))
        where.t:SetText(placeText(t,"Click to find location"))
        local no,known,blocked=S.declined(t),S.db.flippers[t.key],S.db.blocked[t.key]
        decline.set("decline",no and "bad" or "normal",no and "Not declined" or "Mark as declined")
        pin.set("pin",t.pinned and "picked" or "normal",t.pinned and "Unpin" or "Pin")
        flipper.set("flipper",known and "picked" or "normal",known and "Remove from known flippers" or "Add to known flippers")
        block.set("block",blocked and "bad" or "normal",blocked and "Unblock" or "Block")
        if t.state=="closed" then done.set("reopen","normal","Reopen") else done.set("close","normal","Close chat") end
        cardIcon.item(t.id,LETTER);cardItem:SetText(itemText(t))
        plain:SetShown(not t.id)
        local sold=S.listingSold(t)
        gone:SetShown(sold)
        for _,f in ipairs(prices) do f:SetShown(t.id~=nil and not sold) end
        decline:SetShown(not t.external)
        for i,c in ipairs(t.external and BUYER or SELLER) do prices[i].title:SetText(c[1]);prices[i].tip=c[2] end
        local gain=not t.external and S.net(t.resale)-t.offer
        -- Gray means fewer than seven days are known, as on the Deals page.
        local item=S.items and S.items[t.id]
        local avg=item and item.avg7
        prices[1].value:SetText(S.money(t.ask))
        if t.external then
            local net,cost=t.ask and S.net(t.ask),S.cost(t.id,true)
            prices[2].value:SetText(S.money(net))
            prices[3].value:SetText(t.counter and color(net and t.counter>=net and "good" or "head",S.money(t.counter)) or "--")
            prices[4].value:SetText(S.money(cost))
            prices[5].value:SetText(ui.profit(t.counter and cost and t.counter-cost))
        else
            prices[2].value:SetText(avg and (item.hours or 0)>=167 and S.money(avg) or color("muted",S.money(avg)))
            prices[3].value:SetText(color("head",S.money(t.offer)))
            prices[4].value:SetText(S.money(t.max))
            prices[5].value:SetText(ui.profit(gain))
        end

        if drawn~=t then reply:SetText(drafts[t] or "");drawn=t end
        placeholder:SetText("Message "..who);placeholder:SetShown(reply:GetText()=="")

        local label,fn,why=S.suggest(t)
        nextFn=fn
        primary:SetShown(label~=nil);if label then primary:SetText(label) end
        local say=problem and color("bad",problem) or t.mail and color(t.mail.good and "good" or "bad",t.mail.text) or why
        advice:SetText(say or "")
        step:SetShown(say~=nil)
        accept:SetText("Accept "..S.money(t.counter))
        accept:SetShown(label~=nil and t.counter~=nil and t.intent=="price" and label~="Accept at "..S.money(t.counter))
        talk.update(t,say and 46 or 0)
    end
end

-- Notification ----------------------------------------------------------------
-- Shows the newest unread reply while you are not looking at Chats. Click to open it.
-- A decline also gets one button per message template, so you can answer without opening Chats.
local toast,dismissed
local function buildFollowUps()
    toast.follow={}
    for i=1,4 do
        local b
        b=button(toast,14+(i-1)%2*150,-74-math.floor((i-1)/2)*28,146,"",function()
            -- A click meant for the previous reply must not answer the one that just replaced it.
            if not b.step or GetTime()<toast.ready then return end
            local ok,why=b.step[3]()
            if ok then toast:Hide() else toast.problem=why;S.refresh() end
        end)
        hint(b,function() return b.step and b.step[1] or "" end,function()
            local s=b.step
            if not s then return end
            local lines={s[2]}
            if s[4] then
                local gain=S.net(toast.thread.resale)-s[4]
                lines[2]=(gain>=0 and "Profit about " or "Loss of about ")..S.money(math.abs(gain)).."."
                if s[4]>toast.thread.max then lines[3]=color("ff7777","Above your limit of "..S.money(toast.thread.max)..".") end
            end
            return lines
        end)
        toast.follow[i]=b
    end
end
function S.drawToast(reading)
    local newest
    for _,t in ipairs(S.allChats()) do if t.unread and (not newest or t.at>newest.at) then newest=t end end
    local id=newest and newest.key..tostring(newest.unread)..newest.at
    if reading or not newest or dismissed==id then if toast then toast:Hide() end return end
    if not toast then
        toast=panel(UIParent,0,0,324,72,"panel","accent",true)
        toast:ClearAllPoints();toast:SetPoint("BOTTOMRIGHT",-40,220);toast:SetFrameStrata("DIALOG");toast:EnableMouse(true)
        toast.icon=ui.icon(toast,14,-14,36)
        toast.name=text(toast,60,-11,226,"","head","M")
        toast.last=text(toast,60,-29,252);toast.item=text(toast,60,-46,252,"","muted")
        local hi=toast:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.04)
        local x=button(toast,298,-4,22,"x",function() dismissed=toast.id;toast:Hide() end,"ghost",22)
        hint(x,"Dismiss",function() return {"The reply stays unread in Chats."} end)
        toast:SetScript("OnMouseUp",function() local t=toast.thread;S.open();S.show("Chats","Chats");S.showThread(t) end)
        buildFollowUps()
    end
    toast:SetScale(S.scale()/100)
    local n=S.unread()
    if toast.id~=id then toast.problem,toast.ready=nil,GetTime()+.5 end
    toast.id,toast.thread=id,newest
    local steps=S.followUps(newest)
    toast:SetHeight(steps and 136 or 72)
    for i,b in ipairs(toast.follow) do
        b.step=steps and steps[i]
        b:SetShown(b.step~=nil)
        if b.step then b:SetText(b.step[1]) end
    end
    toast.name:SetText(S.shortName(newest.seller)..(n>1 and color("muted","  and "..(n-1).." more") or ""))
    toast.last:SetText(toast.problem and color("bad",toast.problem) or lastLine(newest));toast.icon.item(newest.id,LETTER);toast.item:SetText(newest.id and S.itemName(newest.id,newest.name) or "Whisper")
    toast:Show()
end

-- Beside the trade window -------------------------------------------------------
-- The chat with the seller you are trading with, the price and the profit. Only for sellers you whispered.
-- Which price counts: its label and the price for one copy.
local function deal(t)
    if t.state=="agreed" or S.isBought(t) then return "Agreed price",t.offer end
    if t.state=="replied" and t.intent=="yes" then return "They accept",t.offer end
    if t.state=="replied" and t.counter then return "They want",t.counter end
    return "Your offer",t.offer
end
local box
local function buildTradeChat()
    local w,h=320,440
    box=panel(UIParent,0,0,w,h,"panel","accent",true)
    box:SetFrameStrata("HIGH");box:SetToplevel(true);box:EnableMouse(true);box:SetClampedToScreen(true)
    box.w=w
    box.name=text(box,14,-12,200,"","text","M")
    box.state=text(box,206,-13,70,"",nil,nil,"RIGHT")
    local x=button(box,w-28,-6,22,"x",S.hideTradeChat,"ghost",22)
    hint(x,"Close",function() return {"Until the next trade. The chat stays in Chats."} end)
    box.icon=ui.icon(box,14,-36,28)
    box.item=para(box,50,-37,256,28,"")
    box.price=ui.stat(box,14,-74,96,"","For one copy.")
    box.resale=ui.stat(box,114,-74,96,"Sells for","What one copy should sell for, before the 5% cut: the lowest ask when you made the offer.")
    box.profit=ui.stat(box,214,-74,92,"Profit","What you make on one copy at that price, after the 5% cut.")
    box.check=para(box,14,-112,w-28,28)
    ui.rect(box,1,-144,w-2,1,"line")
    box.talk=conversation(box,0,-146,w-6,250,220,function(e) S.retry(box.thread,e) end)
    local reply=ui.edit(box,14,-406,w-28,function(self)
        local message=self:GetText():match("^%s*(.-)%s*$")
        if message=="" then return end
        local ok,why=S.whisper(box.thread,message)
        box.problem=not ok and why or nil
        if ok then self:SetText("");box.talk.toEnd() end
        S.refresh()
    end)
    reply:SetMaxBytes(256)
    local empty=text(reply,8,-7,w-50,"","faint")
    reply:SetScript("OnTextChanged",function(self) empty:SetShown(self:GetText()=="") end)
    box.reply,box.empty=reply,empty
end
-- Right of the trade window, or left of it when there is no room.
local function placeTradeChat()
    local frame=TradeFrame
    box:ClearAllPoints()
    if not frame then return box:SetPoint("RIGHT",UIParent,"RIGHT",-60,0) end
    local edge=frame:GetRight()
    local room=not edge or edge*frame:GetEffectiveScale()+(box.w+8)*box:GetEffectiveScale()<=UIParent:GetWidth()*UIParent:GetEffectiveScale()
    if room then box:SetPoint("TOPLEFT",frame,"TOPRIGHT",8,0) else box:SetPoint("TOPRIGHT",frame,"TOPLEFT",-8,0) end
end
function S.drawTradeChat()
    local t,offer=S.trading()
    if not t then if box then box.reply:ClearFocus();box:Hide();box.thread=nil end return end
    if not box then buildTradeChat() end
    if box.thread~=t then box.thread,box.problem=t,nil;box.reply:SetText("") end
    box:SetScale(S.scale()/100)
    placeTradeChat()
    -- You are reading it here.
    t.unread=nil
    local now,role=S.stateLabel(t)
    box.name:SetText(S.shortName(t.seller));box.state:SetText(color(role,now))
    box.icon.item(t.id);box.item:SetText(S.colorName(t.id,t.name))
    local label,price=deal(t)
    box.price.title:SetText(label);box.price.value:SetText(color("head",S.money(price)))
    box.resale.value:SetText(S.money(t.resale));box.profit.value:SetText(ui.profit(S.net(t.resale)-price))
    local say
    if box.problem then say=color("bad",box.problem)
    elseif not offer then say=color("muted","Compared with the trade once their item and your gold are in it.")
    elseif offer.id~=t.id then say=color("bad","CAREFUL: this trade is for "..offer.name..", not "..t.name..".")
    elseif offer.cost>price*offer.qty then say=color("bad","CAREFUL: you are paying "..S.money(offer.cost).." for "..offer.qty.."x, not "..S.money(price*offer.qty)..".")
    else say=color("good","This trade matches: "..offer.qty.."x for "..S.money(offer.cost)..".") end
    box.check:SetText(say)
    box.empty:SetText("Message "..S.shortName(t.seller));box.empty:SetShown(box.reply:GetText()=="")
    box:Show()
    box.talk.update(t)
end

-- Find Portal -------------------------------------------------------------------
-- The other part of the Chats page: ask for a portal in Trade chat, then whisper the mages where you are.
function S.buildPortals(p)
    local cities=S.portals()
    local key,mage,problem,refused,offset=nil,nil,nil,nil,0
    -- Trade chat
    local trade=panel(p,10,-10,940,88)
    text(trade,14,-13,420,"Ask in Trade chat","text","M")
    local where=text(trade,14,-35,470,"","muted")
    local posted=text(trade,14,-57,470,"")
    local posts={}
    for i,c in ipairs(cities) do
        posts[i]=button(trade,940-14-(4-i)*140+8,-28,132,c[2],function()
            local ok,why=S.postPortal(i)
            refused=not ok and why or nil
            S.refresh()
        end,"primary",32)
        hint(posts[i],"Post once in Trade chat",function() return {S.tradeText(c[1]),"10 seconds later you are asked whether to look for mages."} end)
    end

    -- The mages
    local TALL,SIDE,FITS,EACH=410,320,9,38
    local side=panel(p,10,-106,SIDE,TALL)
    local title=text(side,14,-12,SIDE-28,"","text","M")
    local about=text(side,14,-33,190,"","muted")
    local again=button(side,SIDE-110,-28,98,"",S.findMages,"normal",22)
    ui.rect(side,1,-58,SIDE-2,1,"line")
    local none=ui.empty(side,20,-160,SIDE-40)
    local area=CreateFrame("Frame",nil,side)
    area:SetPoint("TOPLEFT",1,-62);area:SetSize(SIDE-2,FITS*EACH);area:EnableMouseWheel(true)
    area:SetScript("OnMouseWheel",function(_,d) offset=offset-d;S.refresh() end)
    local bar=ui.scrollbar(side,SIDE-10,-64,FITS*EACH-4,function(to) offset=math.floor(to+.5);S.refresh() end)
    local rows={}
    for i=1,FITS do
        local r=CreateFrame("Button",nil,area)
        r:SetPoint("TOPLEFT",0,-(i-1)*EACH);r:SetSize(SIDE-13,EACH-1)
        r.bg=r:CreateTexture(nil,"BACKGROUND");r.bg:SetAllPoints();S.skin(r.bg,"soft",1)
        r.mark=ui.rect(r,0,0,3,EACH-1,"accent")
        local hi=r:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.06)
        r.light=ui.light(r,12,-9)
        r.name=text(r,27,-6,200,"")
        r.level=text(r,27,-20,120,"","muted")
        r.state=text(r,SIDE-110,-13,88,"","muted",nil,"RIGHT")
        r:SetScript("OnClick",function() key,problem=r.mage.key,nil;S.refresh() end)
        rows[i]=r
    end

    -- The chat with the picked one
    local wide=612
    local card=panel(p,338,-106,wide,TALL)
    local body=CreateFrame("Frame",nil,card)
    body:SetPoint("TOPLEFT",0,0);body:SetSize(wide,TALL)
    local nobody=ui.empty(card,40,-160,wide-80)
    local name=text(body,14,-10,wide-28,"","text","M")
    local place=text(body,14,-28,wide-28,"","muted")
    ui.rect(body,1,-47,wide-2,1,"line")
    local talk=conversation(body,1,-49,wide-6,230,BUBBLE,function(e) S.retry(S.mageChat(mage),e) end)
    ui.rect(body,1,-281,wide-2,1,"line")
    local function write(message)
        local ok,why=S.writeMage(mage,message)
        problem=not ok and why or nil
        if ok then talk.toEnd() end
        S.refresh()
        return ok
    end
    text(body,14,-299,96,"I want to go to","muted")
    local choices={}
    for i,c in ipairs(cities) do choices[i]={c[1],102} end
    local goal=ui.segments(body,114,-292,choices,function(i) S.portal.city=i;S.refresh() end,26)
    local ask=button(body,wide-14-154,-292,154,"Ask for an invite",function()
        -- One click, one whisper.
        if not S.mageChat(mage).pendingAt then write(S.portalText(cities[S.portal.city][1])) end
    end,"primary",26)
    local preview=text(body,14,-328,wide-28,"","muted")
    local reply=ui.edit(body,14,-350,wide-28,function(self)
        local message=self:GetText():match("^%s*(.-)%s*$")
        if message~="" and write(message) then self:SetText("") end
    end)
    reply:SetMaxBytes(256)
    local empty=text(reply,8,-7,wide-50,"","faint")
    reply:SetScript("OnTextChanged",function(self) empty:SetShown(self:GetText()=="") end)
    local say=text(body,14,-384,wide-28,"","bad")

    return function()
        local state,g=S.portal,S.mages
        local _,channel=S.tradeChannel()
        where:SetText(channel and "Posts once in "..channel.."." or color("warn","There is no Trade chat here. Go to a city first."))
        posted:SetText(refused and color("bad",refused)
            or state.due and color("good","Asked for "..state.posted..".").."  Waiting "..math.max(1,math.ceil(state.due-GetTime())).."s for an answer."
            or state.posted and color("muted","Asked for "..state.posted.." at "..S.clock(state.at)..".") or "")
        for _,b in ipairs(posts) do b:SetEnabled(channel~=nil and not state.due) end

        local list,here,picked=g.list,0,nil
        for _,m in ipairs(list) do
            if m.key==key then picked=m end
            if not m.left then here=here+1 end
        end
        picked=picked or list[1]
        -- Half a message for one mage must not go to the next.
        if mage and (not picked or picked.key~=mage.key) then reply:SetText("");reply:ClearFocus() end
        mage,key=picked,picked and picked.key
        title:SetText(g.zone and "Mages in "..g.zone or "Mages in your area")
        about:SetText(g.busy and "Searching..." or g.problem and color("warn",g.problem)
            or g.at and here.." online  •  "..(S.now()-g.at<60 and "just now" or math.floor((S.now()-g.at)/60).."m ago") or "Level 40 to 60")
        local wait=S.whoWait()
        again:SetText(wait>0 and not g.busy and "Wait "..wait.."s" or g.at and "Refresh" or "Find mages");again:SetEnabled(wait==0 and not g.busy)
        body:SetShown(picked~=nil);area:SetShown(picked~=nil)
        offset=math.max(0,math.min(#list-FITS,offset))
        bar.set(offset,FITS,#list)
        for i,r in ipairs(rows) do
            local m=list[i+offset]
            r:SetShown(m~=nil);r.mage=m
            if m then
                local c=S.mageChat(m)
                local last,o=c.msgs[#c.msgs],c.outbox and c.outbox[#c.outbox]
                r.bg:SetShown(m==picked);r.mark:SetShown(m==picked)
                r.light.set(S.online(c)~=false and not m.left)
                r.name:SetText(S.shortName(m.name));r.level:SetText("Level "..m.level)
                r.state:SetText(o and (o.failed and color("bad","Not sent") or "Sending") or S.askedPortal(c) and last and (last.me and "Asked" or color("good","Replied")) or m.left and "Left" or "")
            end
        end
        if not picked then
            if g.busy then none.set("Looking for mages...")
            elseif g.at and not g.problem then none.set("No mages here right now","Nobody from level 40 to 60. Try again later or in a big city.")
            else none.set("No list yet","Click Find mages to see who is here.") end
            nobody.set("Nobody picked","The chat with the mage you pick appears here.")
            return
        end
        none.set();nobody.set()
        local t,who=S.mageChat(picked),S.shortName(picked.name)
        -- You are reading it here.
        t.unread=nil
        name:SetText(who)
        place:SetText("Level "..picked.level.." mage  •  "..(picked.left and "No longer here" or picked.area or ""))
        talk.update(t)
        goal.set(state.city)
        ask:SetEnabled(not t.pendingAt)
        preview:SetText("Whispers: "..S.portalText(cities[state.city][1]))
        empty:SetText("Message "..who);empty:SetShown(reply:GetText()=="")
        say:SetText(problem or "")
    end
end
-- Both parts of the Chats page, S.chatsView says which one is open.
S.chatsView="Chats"
function S.buildChats(p)
    local parts={}
    for view,make in pairs({Chats=S.buildMessenger,["Find Portal"]=S.buildPortals}) do
        local f=CreateFrame("Frame",nil,p)
        f:SetPoint("TOPLEFT",0,0);f:SetSize(ui.W,ui.PAGE);f:Hide()
        parts[view]={frame=f,draw=make(f)}
    end
    return function()
        for view,part in pairs(parts) do part.frame:SetShown(view==S.chatsView) end
        parts[S.chatsView].draw()
    end
end
-- Asks whether to look for mages. The search needs a click, so it cannot start by itself.
local question
function S.drawPortalQuestion()
    if not S.portal.asking then if question then question:Hide() end return end
    if not question then
        question=panel(UIParent,0,0,360,124,"panel","accent",true)
        question:ClearAllPoints();question:SetPoint("CENTER",0,0)
        question:SetFrameStrata("DIALOG");question:SetToplevel(true);question:EnableMouse(true)
        text(question,16,-18,328,"10 seconds have passed","head","M","CENTER")
        text(question,16,-44,328,"Would you like to find mages in the area?","text",nil,"CENTER")
        question.yes=button(question,16,-76,160,"",function()
            S.portal.asking=nil
            S.open();S.show("Chats","Find Portal");S.findMages()
        end,"primary",30)
        button(question,184,-76,160,"No",function() S.portal.asking=nil;S.refresh() end,"normal",30)
    end
    question:SetScale(S.scale()/100)
    local wait=S.whoWait()
    question.yes:SetText(wait>0 and "Yes, in "..wait.."s" or "Yes, find mages");question.yes:SetEnabled(wait==0)
    question:Show()
end
-- WoW has no single event for everything that can change in a trade, and waiting times change by themselves.
local lastTrade=0
S.onTick(function(now) if (box and box:IsShown() or question and question:IsShown() or S.portal.due) and now-lastTrade>.5 then lastTrade=now;S.refresh() end end)
