-- Which release this is. service/Package.ps1 writes this file for a release, with the version from the .toc.
-- The .toc alone will not do: WoW reads it only when it starts, and it has no place for the date.
local ADDON,S=...
S.version=(C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON,"Version") or "unknown"
S.released=nil
