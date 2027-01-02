-- Widgets: the flat, themed building blocks of every page. x and y count from the top left, y is negative.
local _,S=...
local WHITE="Interface\\Buttons\\WHITE8x8"
local W,H=960,614       -- the window
local TOP=88            -- its header, above every page
local color=S.ink

local function text(parent,x,y,w,str,role,size,align)
    local t=parent:CreateFontString(nil,"OVERLAY",(S.font(role,size)))
    t:SetPoint("TOPLEFT",x,y);t:SetWidth(w);t:SetJustifyH(align or "LEFT");t:SetWordWrap(false)
    t:SetText(str or "")
    return t
end
-- Text over several lines in a fixed height.
local function para(parent,x,y,w,h,str,role,size,align)
    local t=text(parent,x,y,w,str,role,size,align)
    t:SetWordWrap(true);t:SetHeight(h);t:SetJustifyV("TOP")
    return t
end
local function rect(parent,x,y,w,h,role,layer,alpha)
    local t=parent:CreateTexture(nil,layer or "ARTWORK")
    t:SetPoint("TOPLEFT",x,y);t:SetSize(w,h)
    return S.skin(t,role,alpha)
end
local function backdrop(f,role,edge,solid)
    f:SetBackdrop({bgFile=WHITE,edgeFile=edge and WHITE or nil,edgeSize=edge and 1 or nil})
    S.paint(function()
        local c=S.theme[role]
        f:SetBackdropColor(c[1],c[2],c[3],S.surface(role,solid))
        if edge then c=S.theme[edge];f:SetBackdropBorderColor(c[1],c[2],c[3],1) end
    end)
end
local function panel(parent,x,y,w,h,role,edge,solid)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,h)
    if edge==nil then edge="line" end
    backdrop(f,role or "panel",edge,solid)
    return f
end
local function hint(frame,title,fn)
    frame:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText(type(title)=="function" and title() or title)
        for _,line in ipairs(fn(self) or {}) do GameTooltip:AddLine(line,.85,.85,.85,true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave",function() GameTooltip:Hide() end)
end

-- A question mark in a circle that explains something while the mouse is on it.
local function help(parent,x,y,title,fn)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",x,y);f:SetSize(18,18);f:EnableMouse(true)
    for i,role in ipairs({"muted","raised"}) do
        local t=f:CreateTexture(nil,i==1 and "BACKGROUND" or "BORDER")
        t:SetPoint("TOPLEFT",i-1,1-i);t:SetSize(20-2*i,20-2*i);S.skin(t,role,1)
        local mask=f:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(t);t:AddMaskTexture(mask)
    end
    text(f,0,-3,18,"?","head",nil,"CENTER")
    hint(f,title,fn)
    return f
end

-- A small round light: green when on, gray when not.
local function light(parent,x,y)
    local t=parent:CreateTexture(nil,"ARTWORK")
    t:SetPoint("TOPLEFT",x,y);t:SetSize(8,8)
    local mask=parent:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(t);t:AddMaskTexture(mask)
    function t.set(on) local c=S.theme[on and "good" or "muted"];t:SetColorTexture(c[1],c[2],c[3],on and 1 or .7) end
    return t
end

-- Small symbols, drawn with lines through points on a grid of 24 by 24, so they are sharp at every
-- window size and take the colors of the theme.
local function arc(cx,cy,r,from,to,n)
    local p={}
    for i=0,n do local a=math.rad(from+(to-from)*i/n);p[#p+1]=cx+r*math.cos(a);p[#p+1]=cy+r*math.sin(a) end
    return p
end
-- The outline of a cogwheel with six teeth.
local function cog(cx,cy,outer,inner)
    local p={}
    local function at(a,r) a=math.rad(a);p[#p+1]=cx+r*math.cos(a);p[#p+1]=cy+r*math.sin(a) end
    for tooth=0,5 do
        local a=tooth*60-90
        at(a-19,inner);at(a-12,outer);at(a+12,outer);at(a+19,inner)
    end
    p[#p+1],p[#p+2]=p[1],p[2]
    return p
end
-- WoW leaves out lines much shorter than 2 pixels, so small curves need few points.
local SYMBOLS={
    -- arrow heads down and up, an arrow that goes around, a cogwheel
    down={{4,8,12,16,20,8}},up={{4,16,12,8,20,16}},
    reload={{23,4,23,10,17,10},arc(12,12,9,-20,-330,14)},
    gear={cog(12,12,12.5,8.6),arc(12,12,3.9,0,360,6)},
    -- a speech bubble, a person, a thumb down, a pin, two arrows that go around, a person with a plus, a cross, an arrow back, a crossed circle
    chat={{3,3,21,3,21,16,8.5,16,3,21.5,3,3}},
    person={arc(12,7,5,0,360,8),{3,22,4.5,17.5,8.5,15.5,15.5,15.5,19.5,17.5,21,22}},
    decline={{10,15,10,19,11,21,13,22,17,13,17,2,5.7,2,4,3.5,2.5,12.5,3,14.3,4.5,15,10,15},{17,2,20,2,22,4,22,11,20,13,17,13}},
    pin={{5,17,19,17,19,15,15,11.5,15,5,16.5,5,16.5,2,7.5,2,7.5,5,9,5,9,11.5,5,15,5,17},{12,17,12,23}},
    flipper={{17,1,21,5,17,9},{3,11,3,8,4.5,5.8,7,5,21,5},{7,23,3,19,7,15},{21,13,21,16,19.5,18.2,17,19,3,19}},
    invite={arc(9,7,4,0,360,12),{1,21,1,18.5,2.5,16,5,15,13,15,15.5,16,17,18.5,17,21},{20.5,5.5,20.5,14.5},{16,10,25,10}},
    close={{5,5,19,19},{19,5,5,19}},
    reopen={{1,4,1,10,7,10},arc(12,12,9,-160,150,14)},
    block={arc(12,12,10,0,360,16),{5,5,19,19}},
}
-- Returns the lines of a symbol. x and y are its top left corner in the frame.
local function strokes(f,symbol,x,y,size,thick)
    local lines,k={},size/24
    for _,p in ipairs(SYMBOLS[symbol]) do
        for i=1,#p-3,2 do
            local l=f:CreateLine(nil,"ARTWORK")
            l:SetThickness(thick)
            l:SetStartPoint("TOPLEFT",f,x+p[i]*k,y-p[i+1]*k);l:SetEndPoint("TOPLEFT",f,x+p[i+2]*k,y-p[i+3]*k)
            lines[#lines+1]=l
        end
    end
    return lines
end
local function ink(lines,role) local c=S.theme[role];for _,l in ipairs(lines) do l:SetColorTexture(c[1],c[2],c[3],1) end end

-- The arrow of a drop-down or a sorted column. set(way,role) turns it "down" or "up" and colors it.
local function chevron(parent,size)
    local f=CreateFrame("Frame",nil,parent)
    f:SetSize(size,size)
    local ways={down=strokes(f,"down",0,0,size,1.4),up=strokes(f,"up",0,0,size,1.4)}
    local way,role
    local function draw() for name,lines in pairs(ways) do ink(lines,role);for _,l in ipairs(lines) do l:SetShown(name==way) end end end
    function f.set(to,tint)
        tint=tint or "muted"
        if way~=to or role~=tint then way,role=to,tint;draw() end
    end
    f.set("down")
    S.paint(draw)
    return f
end

-- Fill, border and text. One primary button per area: the step that most likely comes next.
local KINDS={
    primary={"accent","accent","onAccent"},normal={"raised","line","text"},ghost={nil,nil,"muted"},
    danger={"raised","line","bad"},picked={"soft","accent","head"},
}
local function button(parent,x,y,w,str,fn,kind,h)
    local b=CreateFrame("Button",nil,parent,"BackdropTemplate")
    b.flat=true
    b:SetPoint("TOPLEFT",x,y);b:SetSize(w,h or 24)
    b:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1})
    local hi=b:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.10)
    b:SetPushedTextOffset(0,-1)
    b:SetMotionScriptsWhileDisabled(true)
    local function draw()
        local k,on=KINDS[b.kindOf],b:IsEnabled()
        local fill,edge=S.theme[on and k[1] or "raised"],S.theme[on and k[2] or "line"]
        local see=k[1] and (on and 1 or .45) or 0
        if b.symbol then ink(b.symbol,k[3]) end
        b:SetBackdropColor(fill[1],fill[2],fill[3],see)
        b:SetBackdropBorderColor(edge[1],edge[2],edge[3],see)
        b:SetNormalFontObject((select(2,S.font(k[3]))))
        b:SetDisabledFontObject((select(2,S.font("faint"))))
    end
    function b.style(name) if b.kindOf~=name then b.kindOf=name;draw() end end
    b.kindOf=kind or "normal"
    b:SetScript("OnEnable",draw);b:SetScript("OnDisable",draw)
    S.paint(draw)
    b:SetText(str);b:SetScript("OnClick",fn)
    -- For buttons that form a menu, where centered names are hard to scan.
    -- A symbol left of the label.
    function b.mark(symbol)
        b.symbol=strokes(b,symbol,8,-((h or 24)-12)/2,12,1.2)
        local t=b:GetFontString();t:ClearAllPoints();t:SetPoint("CENTER",8,0)
        draw()
    end
    function b.left() local t=b:GetFontString();t:ClearAllPoints();t:SetPoint("LEFT",14,0);t:SetJustifyH("LEFT") end
    return b
end
-- Round buttons with a symbol. The ring shows whether something is on.
local LOOKS={normal={"line","raised","text"},picked={"accent","soft","head"},bad={"bad","raised","bad"}}
-- set(symbol,look,title) changes what it shows. fn runs at a click and tip() returns the lines below the title.
local function round(parent,x,y,size,fn,tip)
    local b=CreateFrame("Button",nil,parent)
    b:SetPoint("TOPLEFT",x,y);b:SetSize(size,size)
    local function disc(layer,inset)
        local t=b:CreateTexture(nil,layer)
        t:SetPoint("TOPLEFT",inset,-inset);t:SetSize(size-2*inset,size-2*inset)
        local mask=b:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(t);t:AddMaskTexture(mask)
        return t
    end
    local ring,fill=disc("BACKGROUND",0),disc("BORDER",1)
    S.skin(disc("HIGHLIGHT",0),"text",.14)
    local drawn,look={},"normal"
    local function draw()
        local k=LOOKS[look]
        local function paint(t,role) local c=S.theme[role];t:SetColorTexture(c[1],c[2],c[3],1) end
        paint(ring,k[1]);paint(fill,k[2])
        for symbol,lines in pairs(drawn) do
            ink(lines,k[3])
            for _,l in ipairs(lines) do l:SetShown(symbol==b.symbol) end
        end
    end
    b.title=""
    hint(b,function() return b.title end,tip)
    local enter,leave,over=b:GetScript("OnEnter"),b:GetScript("OnLeave"),false
    b:SetScript("OnEnter",function(self) over=true;enter(self) end)
    b:SetScript("OnLeave",function(self) over=false;leave(self) end)
    b:SetScript("OnHide",function() over=false end)
    b:SetScript("OnClick",fn)
    function b.set(symbol,now,title)
        if b.symbol~=symbol or look~=now then
            if not drawn[symbol] then drawn[symbol]=strokes(b,symbol,size*.23,-size*.23,size*.54,1.5) end
            b.symbol,look=symbol,now
            draw()
        end
        -- A click can change what the button does while the mouse is still on it.
        if b.title~=title then b.title=title;if over then enter(b) end end
    end
    S.paint(draw)
    return b
end
-- A row of buttons of which one is picked. items are {label,width}.
local function segments(parent,x,y,items,pick,h,gap)
    local g={}
    for i,item in ipairs(items) do
        g[i]=button(parent,x,y,item[2],item[1],function() pick(i) end,"normal",h)
        x=x+item[2]+(gap or 4)
    end
    function g.set(at) for i,b in ipairs(g) do b.style(i==at and "picked" or "normal") end end
    return g
end
local function edit(parent,x,y,w,enter)
    local e=CreateFrame("EditBox",nil,parent,"BackdropTemplate")
    e:SetPoint("TOPLEFT",x,y);e:SetSize(w,24);e:SetAutoFocus(false)
    e:SetFontObject((select(2,S.font("text"))));e:SetTextInsets(7,7,0,0)
    backdrop(e,"input","line")
    local function edge(role) local c=S.theme[role];e:SetBackdropBorderColor(c[1],c[2],c[3],1) end
    e:SetScript("OnEditFocusGained",function(self) edge("accent");self:HighlightText() end)
    e:SetScript("OnEditFocusLost",function(self) edge("line");self:HighlightText(0,0);if self.left then self:left() end end)
    e:SetScript("OnEscapePressed",e.ClearFocus)
    e:SetScript("OnEnterPressed",function(self) enter(self);self:ClearFocus() end)
    e.commit=function() enter(e);e:ClearFocus();S.refresh() end
    return e
end
-- A box that filters a list while typing. typed(str) gets the text in lower case. Escape or the x empties it.
local function search(parent,x,y,w,about,typed)
    local e=edit(parent,x,y,w,function() end)
    e:SetTextInsets(7,24,0,0)
    local faint=text(e,8,-7,w-32,about,"faint")
    local clear=button(e,w-22,-2,20,"x",function() e:SetText("");e:ClearFocus() end,"ghost",20)
    clear:Hide()
    e:SetScript("OnTextChanged",function(self)
        local str=self:GetText()
        faint:SetShown(str=="");clear:SetShown(str~="")
        typed(str:lower())
    end)
    e:SetScript("OnEscapePressed",function(self) self:SetText("");self:ClearFocus() end)
    return e
end
-- Money buttons never act on a price the button did not show. If a price was typed
-- without pressing Enter, the first click only applies it.
local function guarded(box,fn)
    return function() if box:HasFocus() then box.commit() else fn() end end
end
-- Never replaces text the player is typing.
local function show(box,value) if not box:HasFocus() and box:GetText()~=value then box:SetText(value) end end

-- Gold, silver and copper in a box each, with their coins, like at the auction house. typed(copper) runs at every change
-- by the player, with nil when all three are empty.
local COINS={{"Gold",62,7,10000},{"Silver",34,2,100},{"Copper",34,2,1}}
local function coins(parent,x,y,typed)
    local m={boxes={}}
    local function read()
        local total,any=0,false
        for i,c in ipairs(COINS) do
            local n=tonumber(m.boxes[i]:GetText())
            if n then total,any=total+n*c[4],true end
        end
        return any and total or nil
    end
    for i,c in ipairs(COINS) do
        local b=edit(parent,x,y,c[2],function() end)
        b:SetNumeric(true);b:SetMaxLetters(c[3]);b:SetJustifyH("RIGHT")
        b:SetScript("OnTextChanged",function(_,user) if user then typed(read()) end end)
        b:SetScript("OnTabPressed",function() m.boxes[i%3+1]:SetFocus() end)
        local t=parent:CreateTexture(nil,"ARTWORK")
        t:SetPoint("TOPLEFT",x+c[2]+3,y-5);t:SetSize(14,14);t:SetTexture("Interface\\MoneyFrame\\UI-"..c[1].."Icon")
        m.boxes[i]=b
        x=x+c[2]+22
    end
    function m.clearFocus() for _,b in ipairs(m.boxes) do b:ClearFocus() end end
    -- nil empties the boxes. The one being typed in is left alone.
    function m.set(copper)
        local parts=copper and {math.floor(copper/10000),math.floor(copper/100)%100,copper%100} or {"","",""}
        for i,b in ipairs(m.boxes) do show(b,tostring(parts[i])) end
    end
    function m.enable(on) for _,b in ipairs(m.boxes) do b:SetEnabled(on);b:SetAlpha(on and 1 or .5) end end
    return m
end

-- The label is part of the click area. fn(on) gets the new state.
local function check(parent,x,y,label,w,fn)
    local b=CreateFrame("CheckButton",nil,parent,"BackdropTemplate")
    b:SetPoint("TOPLEFT",x,y);b:SetSize(16,16)
    backdrop(b,"input","line")
    b:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    local mark=b:GetCheckedTexture()
    mark:ClearAllPoints();mark:SetPoint("CENTER",0,0);mark:SetSize(22,22);mark:SetDesaturated(true)
    S.paint(function() local c=S.theme.head;mark:SetVertexColor(c[1],c[2],c[3]) end)
    local hi=b:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"accent",.25)
    b:SetScript("OnEnable",function() b:SetAlpha(1) end);b:SetScript("OnDisable",function() b:SetAlpha(.4) end)
    if label then
        b.label=text(parent,x+23,y-3,w,label)
        b:SetHitRectInsets(0,-(w+7),0,0)
    end
    b:SetScript("OnClick",function(self) fn(self:GetChecked() and true or false) end)
    return b
end
-- Filled when set(true). The art is the star raid icon, in the colors of the theme.
local function star(parent,fn)
    local b=CreateFrame("Button",nil,parent)
    b:SetSize(20,20)
    local t=b:CreateTexture(nil,"ARTWORK")
    t:SetPoint("CENTER",0,0);t:SetSize(14,14);t:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1");t:SetDesaturated(true)
    local hi=b:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"accent",.25)
    local function draw() local c=S.theme[b.on and "head" or "faint"];t:SetVertexColor(c[1],c[2],c[3]);t:SetAlpha(b.on and 1 or .5) end
    function b.set(on) b.on=on;draw() end
    S.paint(draw)
    b:SetScript("OnClick",fn)
    return b
end
-- A yellow exclamation mark with a glow that swells and fades. A left click runs open, a right click clear.
local function alert(parent,open,clear)
    local b=CreateFrame("Button",nil,parent)
    b:SetSize(18,18)
    local glow=b:CreateTexture(nil,"BACKGROUND")
    glow:SetPoint("CENTER",0,0);glow:SetSize(30,30);glow:SetTexture("Interface\\Cooldown\\star4");glow:SetBlendMode("ADD");glow:SetVertexColor(1,.82,0)
    local t=b:CreateTexture(nil,"ARTWORK")
    t:SetPoint("CENTER",0,0);t:SetSize(16,16);t:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    b:SetScript("OnUpdate",function() glow:SetAlpha(.55+.45*math.sin(GetTime()*4)) end)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b:SetScript("OnClick",function(_,key) if key=="RightButton" then clear() else open() end end)
    return b
end
local function icon(parent,x,y,size)
    local t=parent:CreateTexture(nil,"ARTWORK")
    t:SetPoint("TOPLEFT",x,y);t:SetSize(size,size);t:SetTexCoord(.08,.92,.08,.92)
    -- other is shown without an item.
    t.item=function(id,other)
        local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
        t:SetTexture(id and get and select(5,get(id)) or other or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    return t
end
-- A small title with a value under it. An optional tip explains the number.
local function stat(parent,x,y,w,title,tip,size)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,34);f:EnableMouse(tip~=nil)
    f.title=text(f,0,0,w,title,"muted")
    -- The title and f.tip can change later.
    f.tip=tip
    if tip then hint(f,function() return f.title:GetText() end,function() return {f.tip} end) end
    f.value=text(f,0,-15,w,"","text",size or "M")
    return f
end
local function progress(parent,x,y,w)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,4)
    rect(f,0,0,w,4,"raised","BACKGROUND")
    local bar=rect(f,0,0,1,4,"accent")
    -- Hidden without a total.
    function f.set(done,total)
        f:SetShown(total~=nil and total>0)
        if total and total>0 then bar:SetWidth(math.max(1,w*math.min(1,done/total))) end
    end
    f:Hide()
    return f
end
-- Shows where you are in a long list, and can be dragged or clicked. go(at) scrolls to a position from 0 to total-fits.
local function scrollbar(parent,x,y,h,go)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",x,y);f:SetSize(8,h);f:EnableMouse(true)
    rect(f,3,0,2,h,"line","BACKGROUND")
    local thumb=rect(f,1,0,6,h,"muted")
    local tall,room,most,top,grab=h,0,0,0,0
    function f.set(at,fits,total)
        most=math.max(0,total-fits)
        f:SetShown(most>0)
        if most==0 then return end
        tall=math.max(24,h*fits/total);room=h-tall
        top=room*math.min(1,at/most)
        thumb:ClearAllPoints();thumb:SetPoint("TOPLEFT",1,-top);thumb:SetSize(6,tall)
    end
    local function cursor()
        local _,cy=GetCursorPosition()
        return f:GetTop()-cy/f:GetEffectiveScale()
    end
    local function drag() if room>0 then go(math.max(0,math.min(1,(cursor()-grab)/room))*most) end end
    f:SetScript("OnMouseDown",function()
        local at=cursor()
        grab=at>=top and at<=top+tall and at-top or tall/2
        f:SetScript("OnUpdate",drag);drag()
    end)
    local function drop() f:SetScript("OnUpdate",nil) end
    f:SetScript("OnMouseUp",drop);f:SetScript("OnHide",drop)
    f:Hide()
    return f
end

-- A list of rows with columns {title,width,key,tip}, in a card of height h. fill(entry) returns one string per column.
-- key(entry) returns the value a click on the title sorts by. Text starts A to Z, numbers high to low.
-- A second click reverses, a third goes back to the usual order.
-- item(entry) returns the id and name for the hover graph and the icon, for lists that show items. The icon goes before
-- the column with icon=true. Columns with right=true line up their numbers, and indent keeps text away from them.
-- A column with a fifth value {label,fn,look} holds a button in each row, and must come last. look(entry) can return the label, style and
-- whether it can be clicked, or nil for a row without a button.
-- A column with star={on(entry),toggle(entry)} holds a star in each row.
-- A column with alert={on(entry),tip(entry),open(entry),clear(entry)} holds a glowing exclamation mark in the rows where on(entry) is
-- true. tip returns a title and lines, a left click runs open and a right click clear. Rows where top(entry) is true
-- come before all others, in any order.
-- A column with fold holds the arrow of a drop-down: fold(entry) is true while it is open, false while closed, nil without one.
-- A column with tick shows a green check mark in the rows where tick(entry) is true.
-- check={on(entry),toggle(entry),all(on),locked(),tip,open(entry)} puts a checkbox in the first column, and with all one in
-- its title for every row. open(entry) false hides the box of a row that cannot be checked. set(entry) is for rows that can be
-- chosen without being on: then the box in the title goes by that.
local HEAD=24
-- fade(entry) can return how many of the first columns to fade, with the icon.
-- cards={sub(entry),mark(entry)} draws every entry as a card with a larger name, and those where sub is true as smaller rows that
-- hang below it. mark returns the role of the bar at the left, which joins a card with its rows. Needs fold and icon as the first columns.
local GAP=5 -- above each card
local function list(parent,x,y,h,columns,fill,click,item,check_,fade,cards)
    local l={rows={},offset=0,data={},view={},heads={},count=0}
    local width=0
    for _,c in ipairs(columns) do width=width+c[2] end
    local card=panel(parent,x,y,width+14,h)
    l.card=card
    rect(card,1,-1,width+12,HEAD-2,"raised","BORDER")
    local at=2
    for i,c in ipairs(columns) do
        local side=c.right and "RIGHT" or "LEFT"
        if c[3] then
            local t=CreateFrame("Button",nil,card)
            t:SetPoint("TOPLEFT",at,-2);t:SetSize(c[2],HEAD-4)
            local hi=t:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints();S.skin(hi,"text",.10)
            t.label=text(t,4+(c.indent or 0),-5,c[2]-8-(c.indent or 0),c[1],"muted",nil,side)
            t.arrow=chevron(t,9);t.arrow:Hide()
            -- On the side the title does not use.
            t.arrow:SetPoint(c.right and "TOPLEFT" or "TOPRIGHT",c.right and 1 or -1,-6)
            t:SetScript("OnClick",function() l.sortBy(i) end)
            hint(t,function() return t.label:GetText() end,function() return {c[4] or "Click to sort.",c[4] and "Click to sort." or nil} end)
            l.heads[i]=t
        elseif c[1]~="" then text(card,at+4+(c.icon and 21 or c.indent or 0),-7,c[2]-8-(c.icon and 21 or c.indent or 0),c[1],"muted",nil,side) end
        at=at+c[2]
    end
    if check_ and check_.all then
        l.all=check(card,6,-4,nil,0,function() check_.all(not l.allOn) end)
        hint(l.all,function() return l.allOn and "Uncheck all" or "Check all" end,function() return {check_.tip} end)
    end
    local area=CreateFrame("Frame",nil,card)
    area:SetPoint("TOPLEFT",2,-HEAD);area:SetSize(width,h-HEAD-2);area:EnableMouseWheel(true)
    local bar=scrollbar(card,width+4,-HEAD-2,h-HEAD-6,function(to) l.offset=math.floor(to+.5);l.update() end)
    local function row(i)
        local r=CreateFrame("Button",nil,area)
        r:Hide() -- until it has an entry
        r.bg=r:CreateTexture(nil,"BACKGROUND");r.bg:SetAllPoints()
        r.mark=r:CreateTexture(nil,"BORDER");r.mark:SetPoint("TOPLEFT",0,0);S.skin(r.mark,"accent",1)
        local hi=r:CreateTexture(nil,"HIGHLIGHT");hi:SetAllPoints(r.bg);S.skin(hi,"text",.07)
        if cards then r.stem,r.branch=rect(r,0,0,1,1,"muted",nil,.6),rect(r,0,0,13,1,"muted",nil,.6) end
        r.cells={}
        for j,c in ipairs(columns) do r.cells[j]=text(r,0,0,c[2]-8-(c.icon and 21 or c.indent or 0),"",nil,nil,c.right and "RIGHT" or "LEFT") end
        r:SetScript("OnClick",function() if r.entry then click(r.entry);S.refresh() end end)
        if check_ then
            r.check=check(r,4,0,nil,0,function() if r.entry then check_.toggle(r.entry);S.refresh() end end)
        end
        local function shown() if r.entry then return item(r.entry) end end
        if item then S.bindChart(r,shown);r.icon=icon(r,0,0,16) end
        -- The checkbox and button take the mouse from the row, so they show the graph too.
        if item and r.check then r.check:SetMotionScriptsWhileDisabled(true);S.bindChart(r.check,shown,r) end
        for _,c in ipairs(columns) do if c.star then
            r.starred=c.star
            r.star=star(r,function() if r.entry then c.star.toggle(r.entry);S.refresh() end end)
            if item then S.bindChart(r.star,shown,r) end
        end end
        for _,c in ipairs(columns) do if c.alert then
            r.alerted=c.alert
            r.alert=alert(r,function() if r.entry then c.alert.open(r.entry);S.refresh() end end,function() if r.entry then c.alert.clear(r.entry) end end)
            hint(r.alert,function() return r.entry and (c.alert.tip(r.entry)) or "" end,function() return r.entry and select(2,c.alert.tip(r.entry)) end)
        end end
        for _,c in ipairs(columns) do if c.fold then
            r.fold=chevron(r,11);r.folded=c.fold
        end end
        for _,c in ipairs(columns) do if c.tick then
            r.tick=r:CreateTexture(nil,"ARTWORK");r.tick:SetSize(14,14);r.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            r.ticked=c.tick
        end end
        local last=columns[#columns]
        if last[5] then
            r.action=button(r,width-last[2],0,last[2]-2,last[5][1],function() if r.entry then last[5][2](r.entry) end end,"ghost")
            if item then S.bindChart(r.action,shown,r) end
        end
        l.rows[i]=r
        return r
    end
    -- Fits the rows to the row height chosen in Settings.
    local laid
    local function height() return S.rowHeight()+(cards and GAP or 0) end
    local function layout()
        local tall=height()
        if laid==tall then return end
        l.count=math.floor((h-HEAD-2)/tall)
        for i=1,math.max(l.count,#l.rows) do
            local r=l.rows[i] or row(i)
            r:ClearAllPoints();r:SetPoint("TOPLEFT",0,-(i-1)*tall);r:SetSize(width,cards and tall or tall-1)
            r.mark:SetSize(3,tall-1)
            local cx,mid=4,-math.floor((tall-11)/2)
            for j,c in ipairs(columns) do
                local pad=c.icon and 21 or c.indent or 0
                if c.icon and r.icon then r.icon:ClearAllPoints();r.icon:SetPoint("TOPLEFT",cx,-math.floor((tall-17)/2)-(cards and 2 or 0)) end
                if c.star then r.star:ClearAllPoints();r.star:SetPoint("TOPLEFT",cx-3,-math.floor((tall-21)/2)) end
                if c.alert then r.alert:ClearAllPoints();r.alert:SetPoint("TOPLEFT",cx+math.floor(c[2]/2)-13,-math.floor((tall-19)/2)) end
                if c.fold then r.fold:ClearAllPoints();r.fold:SetPoint("TOPLEFT",cx+3,-math.floor((tall-11)/2)-(cards and 2 or 0)) end
                if c.tick then r.tick:ClearAllPoints();r.tick:SetPoint("TOPLEFT",cx-4,-math.floor((tall-15)/2)) end
                r.cells[j]:ClearAllPoints();r.cells[j]:SetPoint("TOPLEFT",cx+pad,mid)
                cx=cx+c[2]
            end
            if r.check then r.check:ClearAllPoints();r.check:SetPoint("TOPLEFT",6,-math.floor((tall-17)/2)) end
            if r.action then r.action:SetHeight(tall-1) end
        end
        -- Last, so that an error above is tried again at the next update instead of leaving the list empty.
        laid=tall
    end
    -- after is the entry below this one.
    local function dress(r,e,after)
        local tall,sub=height(),cards.sub(e)
        local gap=sub and 0 or GAP
        local c=S.theme[sub and "input" or "raised"]
        r.bg:ClearAllPoints();r.bg:SetPoint("TOPLEFT",0,-gap);r.bg:SetSize(width,tall-gap)
        r.bg:SetColorTexture(c[1],c[2],c[3],sub and .7 or 1)
        c=S.theme[cards.mark(e)]
        r.mark:ClearAllPoints();r.mark:SetPoint("TOPLEFT",0,-gap);r.mark:SetSize(4,tall-gap);r.mark:SetColorTexture(c[1],c[2],c[3],1);r.mark:Show()
        if r.action then
            r.action:ClearAllPoints();r.action:SetPoint("TOPLEFT",width-columns[#columns][2],-gap-3);r.action:SetHeight(tall-gap-6)
        end
        -- From the middle of the icon above to the name.
        local under,mid=4+columns[1][2]+8,math.floor(tall/2)
        r.stem:SetShown(sub);r.branch:SetShown(sub)
        r.stem:ClearAllPoints();r.stem:SetPoint("TOPLEFT",under,0);r.stem:SetHeight(after and cards.sub(after) and tall or mid)
        r.branch:ClearAllPoints();r.branch:SetPoint("TOPLEFT",under,-mid)
        -- The middle of a card is lower than that of its row, because of the gap.
        local top,cx=-math.floor((tall-11)/2)-(sub and 0 or 2),4
        for j,column in ipairs(columns) do
            local pad,name=column.icon and 21 or column.indent or 0,column.icon
            if name then
                pad=pad+(sub and 8 or 0)
                r.cells[j]:SetFontObject((select(2,S.font("text",sub and "S" or "M"))));r.cells[j]:SetWidth(column[2]-8-pad)
            end
            r.cells[j]:ClearAllPoints();r.cells[j]:SetPoint("TOPLEFT",cx+pad,top+(name and not sub and 1 or 0))
            cx=cx+column[2]
        end
    end
    -- Sorts a copy, because the original order decides who is whispered and what is listed first.
    local top
    for _,c in ipairs(columns) do top=c.alert and c.alert.top or top end
    local function raise()
        if not top then return end
        local first,rest={},{}
        for _,e in ipairs(l.view) do local to=top(e) and first or rest;to[#to+1]=e end
        if not first[1] then return end
        for _,e in ipairs(rest) do first[#first+1]=e end
        l.view=first
    end
    local function arrange()
        l.view=l.data
        if not l.sorted then return raise() end
        local key,down=columns[l.sorted][3],l.down
        local keyed={}
        for i,e in ipairs(l.data) do keyed[i]={e=e,i=i,v=key(e)} end
        table.sort(keyed,function(a,b)
            if a.v==b.v then return a.i<b.i end
            -- Unknown values stay at the bottom in both directions.
            if a.v==nil or b.v==nil then return b.v==nil end
            if down then return a.v>b.v end
            return a.v<b.v
        end)
        l.view={}
        for i,k in ipairs(keyed) do l.view[i]=k.e end
        raise()
    end
    function l.sortBy(i)
        local first=false
        for _,e in ipairs(l.data) do
            local v=columns[i][3](e)
            if v~=nil then first=type(v)=="number";break end
        end
        if l.sorted~=i then l.sorted,l.down,l.first=i,first,first
        elseif l.down==l.first then l.down=not l.down
        else l.sorted=nil end
        for j,t in pairs(l.heads) do
            t.arrow:SetShown(l.sorted==j)
            t.label:SetFontObject((select(2,S.font(l.sorted==j and "head" or "muted"))))
            if l.sorted==j then t.arrow.set(l.down and "down" or "up","head") end
        end
        l.offset=0
        arrange()
        l.update()
    end
    function l.update(data,selected)
        if data then l.data=data;arrange() end
        if selected~=nil then l.selected=selected end
        layout()
        l.offset=math.max(0,math.min(l.offset,#l.view-l.count))
        bar.set(l.offset,l.count,#l.view)
        if l.all then
            local boxes,on=0,0
            for _,e in ipairs(l.data) do if not check_.open or check_.open(e) then boxes=boxes+1;if (check_.set or check_.on)(e) then on=on+1 end end end
            l.allOn=boxes>0 and on==boxes
            l.all:SetChecked(l.allOn);l.all:SetEnabled(boxes>0 and not check_.locked())
        end
        for i,r in ipairs(l.rows) do
            local e=i<=l.count and l.view[i+l.offset] or nil
            r.entry=e
            r:SetShown(e~=nil)
            if item and e then
                S.rebindChart(r,item(e));r.icon.item((item(e)));r.icon:SetShown(item(e)~=nil)
                if r.action then S.rebindChart(r.action,item(e)) end
                if r.check then S.rebindChart(r.check,item(e)) end
                if r.star then S.rebindChart(r.star,item(e)) end
            end
            if e then
                local on=l.selected and l.selected(e)
                local c=S.theme[on and "accent" or "text"]
                r.bg:SetColorTexture(c[1],c[2],c[3],on and .16 or (i%2==0 and .03 or 0))
                r.mark:SetShown(on and true or false)
                if check_ then
                    r.check:SetShown(not check_.open or check_.open(e))
                    r.check:SetChecked(check_.on(e) and true or false);r.check:SetEnabled(not check_.locked())
                end
                if r.star then r.star.set(r.starred.on(e)) end
                if r.alert then r.alert:SetShown(r.alerted.on(e) and true or false) end
                local look=columns[#columns][5] and columns[#columns][5][3]
                if look then
                    local label,style,on_=look(e)
                    r.action:SetShown(label~=nil)
                    if label then r.action:SetText(label);r.action.style(style);r.action:SetEnabled(on_) end
                end
                if r.tick then r.tick:SetShown(r.ticked(e) and true or false) end
                if r.fold then
                    local open=r.folded(e)
                    r.fold:SetShown(open~=nil);r.fold.set(open and "up" or "down",open and "head" or "muted")
                end
                if cards then dress(r,e,l.view[i+l.offset+1]) end
                for j,v in ipairs({fill(e)}) do r.cells[j]:SetText(v) end
                if fade then
                    local faded=fade(e) or 0
                    for j,t in ipairs(r.cells) do t:SetAlpha(j<=faded and .55 or 1) end
                    if r.icon then r.icon:SetAlpha(faded>0 and .55 or 1) end
                end
            end
        end
    end
    area:SetScript("OnMouseWheel",function(_,d) l.offset=l.offset-d*3;l.update() end)
    return l
end
-- What to do when a page or list has nothing to show, centered in the given area.
local function empty(parent,x,y,w)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,90)
    f.title=text(f,0,0,w,"","text","M","CENTER")
    f.body=para(f,0,-20,w,30,"","muted",nil,"CENTER")
    f.button=button(f,w/2-80,-54,160,"",function() f.go() end)
    -- Hidden without a title. The button is optional.
    function f.set(title,body,label,go)
        f:SetShown(title~=nil)
        if not title then return end
        f.title:SetText(title);f.body:SetText(body or "")
        f.button:SetShown(label~=nil);f.go=go
        if label then f.button:SetText(label) end
    end
    f:Hide()
    return f
end
local function profit(n,even) return n and color(n>=0 and "good" or "bad",(n>0 and "+" or "")..S.money(n,even)) or "--" end

S.ui={text=text,para=para,rect=rect,panel=panel,backdrop=backdrop,hint=hint,help=help,light=light,button=button,round=round,segments=segments,edit=edit,search=search,coins=coins,guarded=guarded,
    show=show,check=check,icon=icon,stat=stat,progress=progress,scrollbar=scrollbar,list=list,empty=empty,chevron=chevron,color=color,profit=profit,
    W=W,H=H,TOP=TOP,PAGE=H-TOP,WHITE=WHITE}
