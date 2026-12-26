-- Which release this is. service/Package.ps1 writes this file for a release, and puts the version in the .toc, which has 0.0.0 in the source.
-- The .toc alone will not do: WoW reads it only when it starts, and it has no place for the date.
local ADDON,S=...
S.version=(C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON,"Version") or "unknown"
S.released=nil
