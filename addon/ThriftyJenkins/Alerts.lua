-- Beta: phone alerts for sales. An addon cannot go online, so this only saves what the Windows service needs to know:
-- your auctions with their numbers, and where to send a message. See Alerts.cs, which watches the auction house.
local _,S=...

-- S.db.alerts: on, open (also while WoW is open), topic (the ntfy channel), client and secret (the key for Blizzard's auction
-- list), and list, your auctions in the form of S.alertList. The service reads all of it from the SavedVariables file.
local LETTERS="abcdefghjkmnpqrstuvwxyz23456789" -- without those that look alike, because it is typed on a phone
function S.newTopic()
    local t={}
    for i=1,14 do local n=math.random(#LETTERS);t[i]=LETTERS:sub(n,n) end
    return "jenkins-"..table.concat(t)
end
function S.setAlerts(on)
    local a=S.db.alerts
    a.on=on
    if on and not a.topic then a.topic=S.newTopic() end
    S.refresh()
end
-- These return false when the text cannot be right, and an empty one removes the value.
local function saver(key,pattern,least)
    return function(str)
        str=str:gsub("%s","")
        if str~="" and (#str<least or #str>64 or not str:match(pattern)) then return false end
        S.db.alerts[key]=str~="" and str or nil
        S.refresh()
    end
end
S.setTopic=saver("topic","^[%w_%-]+$",8)
S.setClient=saver("client","^%w+$",20)
S.setSecret=saver("secret","^%w+$",20)
-- What is still missing, or nil when the service has all it needs.
function S.alertsMissing()
    local a,t=S.db.alerts,{}
    for _,k in ipairs({{"topic","the channel"},{"client","the client ID"},{"secret","the client secret"}}) do if not a[k[1]] then t[#t+1]=k[2] end end
    return t[1] and table.concat(t,", ") or nil
end

-- Every auction of all your characters as a text: number, when it ends, copies, price of all, profit if it is known, and name.
function S.alertList()
    local list,me={},S.me
    for who in pairs(S.db.mine) do
        S.me=who
        for _,l in ipairs(S.listed()) do
            if l.auction and l.till and not l.sold then
                list[#list+1]=("%.0f|%.0f|%.0f|%.0f|%s|%s"):format(l.auction,l.till,l.qty,(l.price or 0)*l.qty,l.profit and ("%.0f"):format(l.profit) or "",l.name or "Item "..l.id)
            end
        end
    end
    S.me=me
    return list
end
-- WoW writes the file right after this, at logout and at reload.
S.on("PLAYER_LOGOUT",function()
    local a=S.db.alerts
    a.list=a.on and S.alertList() or nil
end)
