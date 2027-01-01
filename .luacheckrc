-- For luacheck. The main point is to catch misspelled names: everything the addon uses from WoW is listed here.
std="lua51"
max_line_length=false
-- Unused loop values and arguments, and a local with the name of an outer one, are fine.
ignore={"211/_","211/err","212","431"}
globals={"ThriftyJenkinsDB","ThriftyJenkins_Toggle","SlashCmdList","SLASH_THRIFTYJENKINS1","SLASH_THRIFTYJENKINS2"}
read_globals={
    "ATTACHMENTS_MAX_RECEIVE", "AUCTION_DURATION_ONE", "AUCTION_DURATION_THREE", "AUCTION_DURATION_TWO",
    "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT", "CHAT_IGNORED", "ChatFrameUtil", "ChatFrame_AddMessageEventFilter", "CUSTOM_CLASS_COLORS", "CloseAllBags",
    "C_AddOns", "C_AuctionHouse", "C_ChatInfo", "C_Container", "C_FriendList", "C_Item", "C_PartyInfo",
    "C_UI", "CreateColor", "CreateFont", "CreateFrame", "ERR_AUCTION_SOLD_S", "ERR_CHAT_PLAYER_NOT_FOUND_S", "ERR_TRADE_COMPLETE", "Enum",
    "GameTooltip", "GetAddOnMetadata", "GetChannelList", "GetCurrentRegion", "GetCursorPosition", "GetFramesRegisteredForEvent",
    "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxItem", "GetInboxItemLink", "GetInboxNumItems",
    "GetItemInfo", "GetItemInfoInstant", "GetMoney", "GetNormalizedRealmName", "GetPlayerTradeMoney",
    "GetRealZoneText", "GetRealmName", "GetServerTime", "GetTime", "GetTargetTradeMoney", "GetTradePlayerItemInfo", "GetTradePlayerItemLink", "GetTradeTargetItemInfo",
    "GetTradeTargetItemLink", "ITEM_QUALITY_COLORS", "InCombatLockdown", "InviteUnit", "IsInGroup", "ItemLocation", "ItemRefShoppingTooltip1",
    "ItemRefShoppingTooltip2", "ItemRefTooltip", "LOCALIZED_CLASS_NAMES_MALE", "MAX_TRADABLE_ITEMS", "NUM_BAG_SLOTS", "PlaySound",
    "RAID_CLASS_COLORS", "ReloadUI", "SOUNDKIT", "ShoppingTooltip1", "ShoppingTooltip2", "ShoppingTooltip3",
    "TakeInboxItem", "TradeFrame", "TradeFrameRecipientNameText", "GetUnitName", "TooltipDataProcessor", "UIParent", "UISpecialFrames", "UnitClass", "UnitFactionGroup",
    "UnitGUID", "UnitName", "date", "hooksecurefunc", "issecretvalue", "time",
}
