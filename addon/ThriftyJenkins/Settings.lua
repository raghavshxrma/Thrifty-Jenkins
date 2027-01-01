-- Settings page: sections on the left, one at a time on the right.
local _,S=...
local U=S.ui
local text,para,panel,button,hint,color=U.text,U.para,U.panel,U.button,U.hint,U.color
local X,WIDE=196,754 -- the area right of the sections
S.settingsSection="Deal limits"

function S.buildSettings(p)
    -- Each section has its own list of functions that show the saved values.
    local boxes
    -- Saves on Enter and when the box is left, Escape puts the saved value back.
    -- save(text) returns false to refuse, and the typed text then stays until it is fixed.
    local function setting(parent,x,y,w,save,saved,undo)
        local typed=false
        local function commit(self) typed=save(self:GetText())==false;S.refresh() end
        local b=U.edit(parent,x,y,w,commit)
        b:SetScript("OnTextChanged",function(_,user) if user then typed=true end end)
        b.left=function(self) if typed then commit(self) end end
        b:SetScript("OnEscapePressed",function(self) typed=false;if undo then undo() end;self:ClearFocus();S.refresh() end)
        boxes[#boxes+1]=function() if not typed then U.show(b,saved()) end end
        -- Inserts at the cursor, or at the end when the box was not being edited.
        return b,function(str)
            if b:GetNumLetters()+#str>b:GetMaxLetters() then return false end
            if not b:HasFocus() then b:SetFocus();b:HighlightText(0,0);b:SetCursorPosition(#b:GetText()) end
            typed=true
            b:Insert(str)
        end
    end
    local function number(low,high) return function(s) local n=tonumber((s:gsub("%%","")));return n and math.max(low,math.min(high,math.floor(n))) end end
    -- A titled card. rows are {title,note,key,read,write}.
    local function fields(parent,x,y,w,title,rows)
        local card=panel(parent,x,y,w,46+#rows*46)
        text(card,16,-14,w-32,title,"head","M")
        for i,r in ipairs(rows) do
            local at=-44-(i-1)*46
            text(card,16,at,w-140,r[1],"text","M")
            text(card,16,at-16,w-136,r[2],"muted")
            setting(card,w-110,at-2,94,function(str)
                local v=r[4](str)
                if v then S.set[r[3]]=v end
                S.set.lowPct=math.min(S.set.lowPct,S.set.openPct)
                S.rerank();S.recheckSellers()
            end,function() return r[5](S.set[r[3]]) end)
        end
        return card
    end
    -- Shows at once what a limit does to the list.
    local function matches(parent,y)
        local card=panel(parent,X,y,WIDE,40,"soft","accent")
        local t=text(card,16,-14,WIDE-150,"")
        button(card,WIDE-122,-8,112,"See the deals",function() S.show("Deals","Deals") end)
        boxes[#boxes+1]=function()
            local age=S.snapshotAge()
            t:SetText(age and age<=86400 and S.hiddenText() or "No current prices, so there is nothing to compare these limits with.")
        end
    end

    local function dealLimits(f)
        matches(f,-10)
        fields(f,X,-60,370,"What counts as a good deal",{
            {"Minimum profit","Per item, after the 5% cut.","minProfit",S.parseMoney,S.money},
            {"Minimum return %","15 is 15s on every 1g you pay.","minROI",number(1,500),tostring},
            {"Minimum sold / day","Higher resells faster.","minSold",number(1,1000),tostring}})
        para(f,X+4,-254,360,40,"Lower numbers show more items. Lowering one never hides a deal.","muted")
        local card=panel(f,X+384,-60,370,350)
        text(card,16,-14,330,"Item types to show","head","M")
        local function kind(k,x,y)
            local b=U.check(card,x,y,k[2],140,function(on) S.setKind(k[1],on) end)
            if k[3] then hint(b,k[2],function() return {k[3]} end) end
            b.kindName=k[1]
            boxes[#boxes+1]=function() b:SetChecked(S.kindOn(k[1])) end
        end
        for i,k in ipairs(S.kinds) do kind(k,16+math.floor((i-1)/8)*172,-44-(i-1)%8*25) end
        U.rect(card,16,-246,338,1,"line")
        for i,k in ipairs(S.tiers) do kind(k,16+(i-1)%2*172,-258-math.floor((i-1)/2)*25) end
        para(card,16,-309,338,30,"These show every item of that tier, also when it is over budget, sells slowly or its type is off above.","muted")
    end

    local function offers(f)
        matches(f,-10)
        fields(f,X,-60,370,"Price",{
            {"First offer %","Of the lowest ask.","openPct",number(50,99),tostring},
            {"Lowest offer %","Of the lowest ask. Lower shows more items.","lowPct",number(1,99),tostring},
            {"Largest offer","Per item. 0 uses all your gold.","maxOffer",S.parseMoney,S.money}})
        fields(f,X+384,-60,370,"Whispers",{
            {"Sellers per item","The most people to whisper about one item.","maxSellers",number(1,30),tostring},
            {"Whisper cooldown","Per seller, like 6h or 30m. 0 is no wait.","cooldown",S.parseWait,S.waitText}})
        para(f,X+4,-254,WIDE-8,40,"Offers start at the first percentage and go lower until they meet your minimums and your gold. An item is hidden only when that would take the offer below the lowest percentage.","muted")
    end

    local function messages(f)
        text(f,X+4,-16,WIDE,"What sellers read. Click a parameter to insert it. Saved when you press Enter or leave the box.","muted")
        local bad
        local about={item="The item, as a link the seller can click.",ask="The seller's auction house price.",seller="The seller's name, without the realm."}
        local known={}
        for _,k in ipairs(S.params) do known[k]=true end
        -- The last value says what {offer} is in that message.
        for i,m in ipairs({{"Offer","msgOffer","The price you offer."},{"Accept","msgAccept","The price you accept."},
            {"Counter","msgCounter","Your new price."},{"No thanks","msgClose","The last price you offered."}}) do
            local card=panel(f,X,-38-(i-1)*108,WIDE,100)
            text(card,16,-13,200,m[1],"head","M")
            local b,insert=setting(card,16,-36,WIDE-32,function(v)
                if v:find("|",1,true) then bad:SetText(color("bad","Links are added for you. Not saved."));return false
                elseif v=="" then bad:SetText(color("bad",m[1].." cannot be empty. Not saved."));return false end
                S.set[m[2]]=v
                local typo
                for k in v:gmatch("{(%a+)}") do if not known[k] then typo=typo or "{"..k.."}" end end
                bad:SetText(typo and color("warn","Saved, but "..typo.." is not a parameter and will be sent as typed.") or color("good","Saved."))
            end,function() return S.set[m[2]] end,function() bad:SetText("") end)
            b:SetMaxLetters(200)
            local x=WIDE-16-#S.params*66+4
            for _,k in ipairs(S.params) do
                local name="{"..k.."}"
                local chip=button(card,x,-9,62,name,function()
                    if insert(name)==false then bad:SetText(color("bad","No room for "..name..". Messages can be 200 characters.")) end
                end,nil,22)
                hint(chip,name,function() return {k=="offer" and m[3] or about[k],"Click to insert it in the "..m[1].." message."} end)
                x=x+66
            end
            -- The best deal as an example, so the preview looks like the real thing.
            local preview=para(card,20,-68,WIDE-40,28,"","muted")
            boxes[#boxes+1]=function()
                local c=S.candidates()[1]
                local t=c and {id=c.id,name=c.item.name,ask=c.ask,seller="Annie"} or {id=0,name="Item",ask=1000000,seller="Annie"}
                preview:SetText("Preview:  "..S.tint(S.fill(S.set[m[2]],t,c and c.offer or 850000)))
            end
        end
        bad=text(f,X+4,-478,WIDE)
    end

    local function appearance(f)
        -- Theme. Every card is drawn in its own colors.
        local card=panel(f,X,-10,WIDE,216)
        text(card,16,-14,200,"Theme","head","M")
        text(card,WIDE-416,-15,400,"Changes everything at once, also reply alerts and graphs.","muted",nil,"RIGHT")
        for i,t in ipairs(S.themes) do
            local b=CreateFrame("Button",nil,card,"BackdropTemplate")
            b.flat,b.themeKey=true,t.key
            b:SetPoint("TOPLEFT",16+(i-1)%5*146,-40-math.floor((i-1)/5)*84);b:SetSize(138,76)
            b:SetBackdrop({bgFile=U.WHITE,edgeFile=U.WHITE,edgeSize=2})
            local function bar(x,y,w,h) local r=b:CreateTexture(nil,"ARTWORK");r:SetPoint("TOPLEFT",x,y);r:SetSize(w,h);return r end
            local head,body=bar(2,-2,134,14),bar(8,-22,122,28)
            local dots,lines={bar(7,-7,18,4),bar(29,-7,18,4),bar(51,-7,18,4)},{bar(14,-28,58,4),bar(14,-35,40,4),bar(14,-42,48,4)}
            local good,call=bar(80,-28,18,4),bar(102,-28,22,16)
            local name=text(b,8,-57,122,t.name)
            local function fill(r,c) r:SetColorTexture(c[1],c[2],c[3],1) end
            S.paint(function()
                local c=S.resolveTheme(t.key,S.set.accent)
                local on=S.set.theme==t.key
                b:SetBackdropColor(c.bg[1],c.bg[2],c.bg[3],1)
                local edge=on and S.theme.accent or S.theme.line
                b:SetBackdropBorderColor(edge[1],edge[2],edge[3],1)
                fill(head,c.side);fill(body,c.panel);fill(good,c.good);fill(call,c.accent)
                for n,d in ipairs(dots) do fill(d,n==1 and c.accent or c.muted) end
                for n,l in ipairs(lines) do fill(l,n==1 and c.text or c.muted) end
                name:SetTextColor(c.text[1],c.text[2],c.text[3],1)
            end)
            local hi=b:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();hi:SetColorTexture(1,1,1,.08)
            b:SetScript("OnClick",function() S.setLook("theme",t.key) end)
            hint(b,t.name,function() return {S.set.theme==t.key and "In use." or "Click to use this theme."} end)
        end

        card=panel(f,X,-234,WIDE,66)
        text(card,16,-26,120,"Accent color","head","M")
        local accentName=text(card,WIDE-216,-27,200,"","muted",nil,"RIGHT")
        for i,a in ipairs(S.accents) do
            local b=CreateFrame("Button",nil,card,"BackdropTemplate")
            b.flat,b.accentKey=true,a.key
            b:SetPoint("TOPLEFT",150+(i-1)*42,-16);b:SetSize(34,34)
            b:SetBackdrop({bgFile=U.WHITE,edgeFile=U.WHITE,edgeSize=1})
            local swatch=b:CreateTexture(nil,"ARTWORK");swatch:SetPoint("TOPLEFT",5,-5);swatch:SetSize(24,24)
            S.paint(function()
                local c,on=S.resolveTheme(S.set.theme,a.key).accent,S.set.accent==a.key
                local back,edge=S.theme[on and "soft" or "raised"],S.theme[on and "text" or "line"]
                b:SetBackdropColor(back[1],back[2],back[3],1);b:SetBackdropBorderColor(edge[1],edge[2],edge[3],1)
                swatch:SetColorTexture(c[1],c[2],c[3],1)
                if on then accentName:SetText(a.name) end
            end)
            b:SetScript("OnClick",function() S.setLook("accent",a.key) end)
            hint(b,a.name,function() return {"The color of buttons, picked rows and your own messages."} end)
        end

        card=panel(f,X,-308,WIDE,168)
        text(card,16,-14,200,"Layout","head","M")
        local function line(y,title,note) text(card,16,y,300,title,"text","M");text(card,16,y-16,340,note,"muted") end
        line(-42,"Row spacing","Compact fits more deals on screen.")
        local spacing={}
        for i,d in ipairs(S.densities) do spacing[i]={d.name,96} end
        local rows=U.segments(card,370,-44,spacing,function(i) S.set.density=S.densities[i].key;S.refresh() end)
        boxes[#boxes+1]=function() for i,d in ipairs(S.densities) do if d.key==S.set.density then rows.set(i) end end end
        -- A value between two step buttons. to(n) saves.
        local function stepper(y,read,step,to,default)
            local size=setting(card,402,y,60,function(str)
                local n=tonumber((str:gsub("[%s%%]","")))
                if n then to(n) end
            end,function() return read().."%" end)
            -- Leaving the box first applies a typed size, and the step then counts from it.
            button(card,370,y,28,"-",function() size:ClearFocus();to(math.ceil(read()/step)*step-step) end)
            button(card,466,y,28,"+",function() size:ClearFocus();to(math.floor(read()/step)*step+step) end)
            return button(card,502,y,70,"Default",function() size:ClearFocus();to(default) end)
        end
        line(-84,"Window opacity","Lower lets the game show through. Text stays solid.")
        stepper(-86,function() return S.set.opacity end,5,function(n) S.setLook("opacity",math.max(50,math.min(100,math.floor(n+.5)))) end,S.defaults.opacity)
        line(-126,"Window size","Also sizes reply alerts and graphs. Stops at what fits your screen.")
        stepper(-128,S.scale,5,function(n) S.resize(n,X+480,-U.TOP-308-140) end,S.defaults.scale).sizeDefault=true
    end

    local function general(f)
        local card=panel(f,X,-10,WIDE,212)
        text(card,16,-14,300,"Behavior","head","M")
        for i,c in ipairs({{"Open with the auction house","autoOpen"},{"Close my bags when the auction house opens","closeBags",{"You can still open them yourself afterwards."}},{"Play a sound when a seller replies","sound"},
            {"Show the 7 day graph when hovering over an item","hoverChart"},{"Show the on-screen button that opens and closes this window","launcher"},
            {"Enable Auto-Update","autoUpdate",{"The Thrifty Jenkins service installs new versions while WoW is closed.","A change counts once WoW saves it: when you log out or reload."}}}) do
            local b=U.check(card,16,-44-(i-1)*27,c[1],400,function(on) S.set[c[2]]=on;if c[2]=="launcher" then S.drawLauncher() end end)
            b.settingKey=c[2]
            if c[3] then hint(b,c[1],function() return c[3] end) end
            boxes[#boxes+1]=function() b:SetChecked(S.set[c[2]]) end
        end
        card=panel(f,X,-230,WIDE,120)
        text(card,16,-14,300,"Clean up","head","M")
        -- Asks once more, because what it clears cannot be brought back.
        local function clear(y,label,note,list,run)
            local asked
            text(card,250,y-7,WIDE-266,note,"muted")
            local b=button(card,16,y,220,label,function(self)
                if asked and GetTime()-asked<5 then asked=nil;run() else asked=GetTime() end
                S.refresh()
            end)
            boxes[#boxes+1]=function()
                local n=0
                for _ in pairs(list()) do n=n+1 end
                if asked and GetTime()-asked>=5 then asked=nil end
                b:SetText(asked and "Click again to clear "..n or label.." ("..n..")");b.style(asked and "danger" or "normal")
                b:SetEnabled(n>0)
            end
            b:SetScript("OnHide",function() asked=nil end)
        end
        clear(-42,"Reset hidden items","Brings back deals you hid for a day, and items left out for having random suffixes.",function()
            local both={}
            for id in pairs(S.db.hidden) do both[id]=true end
            for id in pairs(S.db.variants) do both[id]=true end
            return both
        end,function() S.db.hidden,S.db.variants={},{};S.rerank() end)
        clear(-78,"Clear do-not-contact list","Sellers you blocked or who asked you to stop can get offers again.",function() return S.db.blocked end,
            function() S.db.blocked={} end)

        card=panel(f,X,-358,WIDE,U.PAGE-368)
        text(card,16,-14,200,"Known flippers","head","M")
        local note=text(card,16,-120,330,"")
        para(card,16,-36,330,42,"Sellers who also flip. They are left out of the sellers of every item, in Deals and Favorites, and never whispered.","muted")
        local name
        local function add()
            local typed=name:GetText()
            if not typed:find("%S") then return end
            local n,wrong=S.addFlippers(typed)
            -- What was not added stays in the box to be fixed.
            name:SetText(table.concat(wrong,", "))
            note:SetText(#wrong>0 and color("bad","Add the surname too: "..table.concat(wrong,", "))
                or n>0 and color("good","Added "..n..".") or color("muted","Already on the list."))
            S.refresh()
        end
        name=U.edit(card,16,-84,236,add)
        name:SetMaxLetters(400);name.flippers=true
        hint(name,"Name",function() return {S.noRealms() and "First name and surname, like Avilla Holyblade." or "Like Annie, or Annie-Realm for another realm.","Separate several names with commas."} end)
        button(card,260,-84,86,"Add",function() add();name:ClearFocus() end)
        local list=U.list(card,376,-10,U.PAGE-388,{{"Name",264},{"",84,nil,nil,{"Remove",function(e) S.removeFlipper(e.key);note:SetText("") end}}},
            function(e) return e.name,"" end,function() end)
        local none=text(list.card,8,-34,340,"Nobody yet. Type a name and press Enter.","muted")
        boxes[#boxes+1]=function()
            local all=S.flipperList()
            list.update(all);none:SetShown(#all==0)
        end
    end

    -- How to set up phone alerts: the name of each step and what to do.
    local GUIDE={
        {"1. Phone app","On your phone, open the App Store (iPhone) or Google Play (Android) and search for ntfy.",
            "Install it. It is free and you do not need an account.",
            "Open it once. When your phone asks whether ntfy may send you notifications, tap Allow.",
            "Did that question not come, or did you tap No? Turn them on in your phone's settings, under Notifications, ntfy."},
        {"2. Channel","In the box above, check \"Send a message to my phone when a listing sells\". A name appears next to Channel.",
            "In the ntfy app on your phone, tap the + button to subscribe to a topic. Topic is their word for channel.",
            "Type the channel name exactly as it is shown above, with the dash. Capital letters count.",
            "Leave all other options as they are and tap Subscribe. An empty channel opens, and that is fine for now.",
            "Keep the name to yourself. Anyone who knows it can read your messages."},
        {"3. Blizzard key","On your PC, open develop.battle.net in a browser and log in with your Battle.net account.",
            "Blizzard may ask for the Battle.net Authenticator, a free phone app. Without it you may not be able to go on.",
            "Click API Access at the top, then Create Client.",
            "Name: anything nobody else uses, like Auction alerts 4821. Redirect URL: https://localhost. Service URL: say you have none.",
            "Intended use: Personal auction alerts. Save, then open your new client to see its Client ID and Client Secret.",
            "Copy the ID, click its box above, press Ctrl+V, then Enter. Do the same with the secret. Never share the secret."},
        {"4. Turn it on","Check the line above this box. It says Ready in green, or names what is still missing.",
            "Open the auction house in game once, so the addon knows what you have listed.",
            "Come back here and click Save and reload.",
            "Within a few minutes your phone gets \"Alerts are on\", with how many of your listings were found.",
            "Nothing after 10 minutes? Compare the channel name in the app letter by letter, and check that notifications are allowed.",
            "\"Alerts are not working yet\"? The message says why. Most often the ID or secret was not copied completely."},
        {"Good to know","Your PC has to be on. WoW can be closed.",
            "An alert can come up to about an hour after the sale, because Blizzard updates its list that often.",
            "After you list something new, log out or click Save and reload. Only then is it watched.",
            "While you play nothing is sent, unless you check \"Also while WoW is open\".",
            "Only the auction houses you picked at installation are watched.",
            "Messages pass through ntfy.sh, a free public service."},
    }
    -- Unfinished features, each off until it is turned on.
    local function beta(f)
        local card=panel(f,X,-10,WIDE,292)
        text(card,16,-14,500,"Phone alerts when something sells","head","M")
        local on=U.check(card,16,-42,"Send a message to my phone when a listing sells",400,S.setAlerts)
        on.alertKey="on"
        boxes[#boxes+1]=function() on:SetChecked(S.db.alerts.on) end
        local open=U.check(card,16,-69,"Also while WoW is open",400,function(v) S.db.alerts.open=v;S.refresh() end)
        open.alertKey="open"
        hint(open,"Also while WoW is open",function() return {"WoW tells you about sales while you play, so this is off by default.",
            "Turned on, an auction you cancel can be reported as sold, because WoW only saves it when you log out or reload."} end)
        boxes[#boxes+1]=function() open:SetChecked(S.db.alerts.open) end

        local note
        local function row(y,title,about,key,w,save,saved,wrong)
            text(card,16,y,220,title,"text","M")
            text(card,16,y-16,290,about,"muted")
            local b=setting(card,318,y-2,w,function(str)
                -- Enter without a change.
                if str==saved() then return end
                if save(str)==false then note:SetText(color("bad",wrong));return false end
                note:SetText(color("good","Saved."))
            end,saved,function() note:SetText("") end)
            b.alertKey=key
        end
        -- Only the end of the key is shown, in case someone sees your screen.
        local function hidden(key) return function() local v=S.db.alerts[key];return v and "Saved, ends in "..v:sub(-4) or "" end end
        row(-104,"Channel","Subscribe to this name in the ntfy app. Keep it private.","topic",310,S.setTopic,function() return S.db.alerts.topic or "" end,
            "A channel has 8 to 64 letters, numbers, - or _. Not saved.")
        button(card,636,-106,102,"New name",function() S.db.alerts.topic=S.newTopic();note:SetText(color("warn","Subscribe to the new name in the ntfy app."));S.refresh() end)
        row(-148,"Blizzard client ID","From develop.battle.net, API Access.","client",420,S.setClient,hidden("client"),"That is not a client ID. Copy all of it. Not saved.")
        row(-192,"Blizzard client secret","From the same page. Paste it with Ctrl+V.","secret",420,S.setSecret,hidden("secret"),"That is not a client secret. Copy all of it. Not saved.")
        note=text(card,318,-228,420,"")
        U.rect(card,16,-244,WIDE-32,1,"line")
        local state=text(card,16,-262,WIDE-190,"")
        local reload=button(card,WIDE-158,-255,142,"Save and reload",function() (C_UI and C_UI.Reload or ReloadUI)() end)
        hint(reload,"Save and reload",function() return {"WoW saves settings and listings only when you log out or reload. The service reads them within a minute."} end)
        boxes[#boxes+1]=function()
            local missing=S.alertsMissing()
            state:SetText(not S.db.alerts.on and "Off." or missing and color("warn","Still missing: "..missing..".")
                or color("good","Ready. Save and reload, and your phone gets a first message within a few minutes."))
        end

        -- One step at a time, so that each has room for everything a first-time reader needs.
        card=panel(f,X,-312,WIDE,204)
        text(card,16,-14,200,"How to set it up","head","M")
        local step,lines=1,{}
        for i=1,6 do lines[i]={text(card,16,-50-(i-1)*19,16,"","head"),text(card,34,-50-(i-1)*19,WIDE-50,"")} end
        local names={}
        for i,g in ipairs(GUIDE) do names[i]={g[1],i==#GUIDE and 104 or 100} end
        local tabs=U.segments(card,WIDE-16-4*104-104,-10,names,function(i) step=i;S.refresh() end,22)
        local back=button(card,16,-172,90,"Back",function() step=step-1;S.refresh() end,"normal",22)
        local onward=button(card,WIDE-16-170,-172,170,"",function() step=step+1;S.refresh() end,"normal",22)
        boxes[#boxes+1]=function()
            tabs.set(step)
            local g=GUIDE[step]
            for i,l in ipairs(lines) do
                local line=g[i+1]
                l[1]:SetText(line and (step==#GUIDE and "•" or i..".") or "");l[2]:SetText(line or "")
            end
            back:SetShown(step>1);onward:SetShown(step<#GUIDE)
            if step<#GUIDE then onward:SetText("Next: "..GUIDE[step+1][1]:gsub("^%d+%. ","")) end
        end
    end

    -- Sections
    local side=panel(p,1,0,182,U.PAGE-1,"side",false)
    U.rect(side,181,0,1,U.PAGE-1,"line")
    text(side,20,-(U.PAGE-46),146,"Version "..S.version,"text")
    text(side,20,-(U.PAGE-28),146,S.released and "Released "..S.released or "Not a release","muted")
    local parts={}
    for i,s in ipairs({{"Deal limits",dealLimits},{"Offers",offers},{"Messages",messages},{"Appearance",appearance},{"General",general},{"Beta",beta}}) do
        local f=CreateFrame("Frame",nil,p);f:SetPoint("TOPLEFT",0,0);f:SetSize(U.W,U.PAGE);f:Hide()
        boxes={}
        s[2](f)
        parts[i]={name=s[1],frame=f,boxes=boxes,button=button(side,10,-12-(i-1)*36,162,s[1],function() S.settingsSection=s[1];S.refresh() end,"ghost",30)}
        parts[i].button.left()
    end
    return function()
        for _,s in ipairs(parts) do
            local on=s.name==S.settingsSection
            s.button.style(on and "picked" or "ghost")
            s.frame:SetShown(on)
            if on then for _,fn in ipairs(s.boxes) do fn() end end
        end
    end
end
