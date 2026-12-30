-- Theme: palettes and accents, and the fonts and surfaces that follow them.
-- Nothing else in the addon names a color. Widgets ask for a role such as "panel" or "good", and change with the theme.
local _,S=...

-- bg window, side header and lists, panel cards, raised buttons, input boxes.
-- ask, sale and listed are the marks of the graph; the first two are told apart with any kind of color vision.
-- price and sold are the same two as text.
local DARK={ask="d18b1c",sale="0fa39a",price="e4ae46",sold="62c6b1",listed="bdcbbd"}
local LIGHT={ask="a85a00",sale="008069",price="8f5200",sold="0b6a58",listed="55605a"}
S.themes={
    {key="ledger",name="Ledger",bg="12110e",side="191713",panel="1e1b17",raised="2d2922",input="0c0b09",line="40392d",
        text="f2ecde",muted="ada38f",accent="e0b04a",good="74d08c",bad="ff8274",warn="ff9f4a"},
    {key="midnight",name="Midnight",bg="0c111b",side="111826",panel="151d2c",raised="212c41",input="080c14",line="2e3c57",
        text="e6edf8",muted="97a6bf",accent="5aa9f5",good="6fd39a",bad="ff8585",warn="f5b056"},
    {key="goblin",name="Goblin",bg="0b120f",side="0f1914",panel="131f19",raised="1e3027",input="070c09",line="2c4738",
        text="e4f2e7",muted="92ae9c",accent="93d04f",good="6bdc8f",bad="ff8274",warn="f2b24c"},
    {key="warchief",name="Warchief",bg="150d0c",side="1d1210",panel="241614",raised="37221e",input="0d0706",line="53332c",
        text="f7e9e3",muted="bc9f96",accent="ec6a45",good="86cf83",bad="ff8f8f",warn="f5b552"},
    {key="stormwind",name="Stormwind",bg="0b142e",side="0f1a3b",panel="122046",raised="1d2f63",input="070e22",line="32488a",
        text="eef2ff",muted="a4b1d8",accent="f2c14e",good="78d8a0",bad="ff8f8f",warn="ffa257"},
    {key="arcane",name="Arcane",bg="120e1c",side="191327",panel="1e172f",raised="2d2345",input="0b0813",line="433467",
        text="eee8fa",muted="ab9dc6",accent="b78af5",good="79d6a4",bad="ff8799",warn="f3b45c"},
    {key="frost",name="Frost",bg="222831",side="28303a",panel="2d3541",raised="3b4655",input="1a1f26",line="4d5a6d",
        text="eef1f6",muted="b0bac9",accent="88c9d8",good="a0d39a",bad="ffa09a",warn="f0c179"},
    {key="contrast",name="High contrast",bg="000000",side="000000",panel="000000",raised="1f1f1f",input="000000",line="9a9a9a",
        text="ffffff",muted="d4d4d4",accent="ffe100",good="4dff7c",bad="ff8c8c",warn="ffb84d"},
    {key="parchment",name="Parchment",light=true,bg="e4d5b3",side="d9c89f",panel="f1e6cd",raised="e0d0a9",input="fbf5e6",line="b8a376",
        text="2f2414",muted="5f4f31",accent="8c3a1d",good="205c26",bad="992917",warn="7d4600"},
    {key="daylight",name="Daylight",light=true,bg="e8ebf0",side="dce1e8",panel="f8f9fb",raised="e1e6ec",input="ffffff",line="b7c0cc",
        text="1a212b",muted="525c6a",accent="1f5fbf",good="1a6637",bad="b0281c",warn="844e00"},
}
S.accents={
    {key="theme",name="From theme"},{key="gold",name="Gold",color="e0b04a"},{key="amber",name="Amber",color="f58a3c"},
    {key="rose",name="Rose",color="ee6f95"},{key="violet",name="Violet",color="a57cf0"},{key="sapphire",name="Sapphire",color="4f95ee"},
    {key="teal",name="Teal",color="35bdb5"},{key="emerald",name="Emerald",color="48bd7f"},{key="class",name="Your class"},
}
S.densities={{key="compact",name="Compact",row=18},{key="cozy",name="Comfortable",row=22},{key="roomy",name="Spacious",row=26}}

-- Colors are {r,g,b} from 0 to 1 -----------------------------------------------
local function rgb(hex)
    return {tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255}
end
local function hex(c) return string.format("%02x%02x%02x",math.floor(c[1]*255+.5),math.floor(c[2]*255+.5),math.floor(c[3]*255+.5)) end
local function mix(a,b,n) return {a[1]+(b[1]-a[1])*n,a[2]+(b[2]-a[2])*n,a[3]+(b[3]-a[3])*n} end
local function luminance(c)
    local function part(v) return v<=.03928 and v/12.92 or ((v+.055)/1.055)^2.4 end
    return .2126*part(c[1])+.7152*part(c[2])+.0722*part(c[3])
end
-- 1 is invisible, 21 is black on white. Small text needs 4.5.
local function contrast(a,b)
    local x,y=luminance(a),luminance(b)
    if x<y then x,y=y,x end
    return (x+.05)/(y+.05)
end
S.contrast=contrast
-- Moves a color toward the text color until it can be read on every one of the surfaces.
local function readable(c,toward,...)
    for step=0,20 do
        local try,ok=mix(c,toward,step/20),true
        for _,on in ipairs({...}) do if contrast(try,on)<4.5 then ok=false end end
        if ok then return try end
    end
    return toward
end

local function find(list,key)
    for _,x in ipairs(list) do if x.key==key then return x end end
    return list[1]
end
local function classColor()
    local _,class=UnitClass("player")
    local c=class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
    return c and {c.r,c.g,c.b}
end
-- Every role of a theme with an accent. Also used for the previews in Settings.
function S.resolveTheme(key,accent)
    local p,a=find(S.themes,key),find(S.accents,accent)
    local t={light=p.light}
    for role,v in pairs(p.light and LIGHT or DARK) do t[role]=rgb(v) end
    for role,v in pairs(p) do if type(v)=="string" and role~="key" and role~="name" then t[role]=rgb(v) end end
    t.accent=a.key=="class" and classColor() or a.color and rgb(a.color) or t.accent
    local black,white={.07,.06,.05},{1,1,1}
    t.onAccent=contrast(black,t.accent)>=contrast(white,t.accent) and black or white
    t.soft=mix(t.panel,t.accent,.22)          -- picked tabs and rows
    t.mine=mix(t.panel,t.accent,p.light and .2 or .28) -- your own chat bubbles
    t.failed=mix(t.panel,t.bad,.25)
    t.faint=mix(t.muted,t.panel,.4)           -- disabled text
    t.head=readable(t.accent,t.text,t.panel,t.bg,t.side,t.soft,t.raised) -- the accent as text
    return t
end

-- Live theme -------------------------------------------------------------------
S.theme=S.resolveTheme(S.defaults.theme,S.defaults.accent)
local paints,seen={},{}
-- Runs now and again whenever the theme changes.
function S.paint(fn) paints[#paints+1]=fn;fn() end
function S.repaint()
    S.theme=S.resolveTheme(S.set.theme,S.set.accent)
    seen={}
    for _,fn in ipairs(paints) do fn() end
    S.refresh()
end
function S.setLook(key,value) S.set[key]=value;S.repaint() end
function S.rowHeight() return find(S.densities,S.set and S.set.density).row end
-- Only the window itself lets the game show through. Popups and graphs stay solid.
local clear={bg=true,side=true,panel=true}
function S.surface(role,solid) return clear[role] and not solid and S.set and S.set.opacity/100 or 1 end
function S.skin(texture,role,alpha,solid)
    S.paint(function()
        local c=S.theme[role]
        texture:SetColorTexture(c[1],c[2],c[3],alpha or S.surface(role,solid))
    end)
    return texture
end
-- Text in a role's color, or in a fixed color given as six hex digits.
-- Game tooltips are dark in every theme, so lines in them use fixed colors.
function S.ink(role,str) return "|cff"..(S.theme[role] and hex(S.theme[role]) or role)..str.."|r" end
-- Item and link colors come from the game, made for black. Adjusts those that cannot be read here.
function S.tint(str,on)
    on=on or "panel"
    str=str:gsub("|cnIQ(%d):",function(q)
        local c=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[tonumber(q)]
        return c and c.hex
    end)
    return (str:gsub("|c%x%x(%x%x%x%x%x%x)",function(code)
        local key=on..code:lower()
        if not seen[key] then seen[key]="|cff"..hex(readable(rgb(code),S.theme.text,S.theme[on])) end
        return seen[key]
    end))
end

-- Fonts ------------------------------------------------------------------------
-- One shared font per role and size. Coloring it recolors every text that uses it.
local BASE={S="GameFontHighlightSmall",M="GameFontHighlight",L="GameFontHighlightLarge",XL="GameFontHighlightLarge"}
local HEIGHT={XL=24} -- sizes the game has no font for
local fonts={}
function S.font(role,size)
    role,size=role or "text",size or "S"
    local name="ThriftyJenkinsFont_"..role.."_"..size
    if not fonts[name] then
        local f=CreateFont(name)
        fonts[name]=f
        f:CopyFontObject(_G[BASE[size]])
        if HEIGHT[size] then
            local file,_,flags=f:GetFont()
            if file then f:SetFont(file,HEIGHT[size],flags or "") end
        end
        S.paint(function()
            local c=S.theme[role]
            f:SetTextColor(c[1],c[2],c[3],1)
            -- The game's black text shadow smears dark letters.
            f:SetShadowColor(0,0,0,luminance(c)>.3 and .8 or 0)
        end)
    end
    return name,fonts[name]
end
S.on("PLAYER_LOGIN",S.repaint)
