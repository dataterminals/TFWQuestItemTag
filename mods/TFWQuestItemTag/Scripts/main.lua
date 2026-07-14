-- TFWQuestItemTag -- mark quest items in the in-game tooltip (UE4SS Lua runtime mod)
--
-- What it does
--   When a quest item's tooltip is on screen, appends a "quest item" line to the
--   tooltip's description text. The game builds "Volume: X  Weight: Y" as the TAIL
--   of that same ItemDescription TextBlock, so appending lands our line BENEATH
--   weight/volume with no new UMG widget and no pak edit.
--
-- Why POLLING (not a startup RegisterHook)  [v0.1.1]
--   Hooking WBP_ItemTooltips_C:PreConstruct at load failed ("no UFunction ... found")
--   because the widget class isn't in memory yet at startup. Polling for live
--   instances (FindAllOf on a timer, the FWStealth pattern) sidesteps both the
--   load timing and the text-assembly timing: anything we find is fully constructed.
--
-- v0.1.2: confirmed on Jukka's machine that the READ path works (RowName +
--   assembled desc read fine). The one unproven piece was the WRITE: FText(...) +
--   SetText. So this build (a) constructs FText robustly (global FText, else
--   KismetTextLibrary::Conv_StringToText), and (b) RE-READS the text right after
--   SetText and logs the outcome, so the log is conclusive even if it gets
--   truncated: "tagged ... OK" / "text UNCHANGED" / "SetText threw" / "no FText path".
--
-- Vector: UE4SS Lua runtime (confirmed loading under v3.0.1 Beta). Pure UI, no
-- gameplay change, no save writes. Idempotent.

local TAG = "[TFWQuestItemTag] "
local function log(msg) print(TAG .. msg .. "\n") end

-- ---- config -------------------------------------------------------------------------
local MARKER        = ">> QUEST ITEM"   -- appended below Volume/Weight (VCR font is ASCII-safe)
local SHOW_NAME     = false             -- true -> ">> QUEST ITEM: Water Map" (manifest display name)
local MARK_NON_QUEST = false            -- true -> also print "Quest Item: No" on non-quest items
local DEBUG         = true              -- log each tooltip's RowName once (turn off once confirmed)
local POLL_MS       = 150               -- how often to scan for on-screen tooltips
local TOOLTIP_CLASSES = { "WBP_ItemTooltips_C" }

-- ---- manifest -----------------------------------------------------------------------
local ok, QUEST = pcall(require, "quest_items")
if not ok or type(QUEST) ~= "table" then
    log("FATAL: could not require quest_items.lua manifest (" .. tostring(QUEST) .. ")")
    QUEST = {}
else
    local n = 0; for _ in pairs(QUEST) do n = n + 1 end
    log("loaded manifest: " .. n .. " quest items")
end

-- ---- FText construction (robust across UE4SS builds) --------------------------------
-- Returns (ftext, how) or (nil, reason). Cache which path works to avoid re-probing.
local ftextPath = nil   -- "FText" | "KismetTextLibrary" | "string" | "none"
local function makeFText(s)
    -- 1) global FText constructor (present in most UE4SS builds)
    if ftextPath == nil or ftextPath == "FText" then
        local okc, ft = pcall(function() return FText(s) end)
        if okc and ft then ftextPath = "FText"; return ft, "FText()" end
    end
    -- 2) KismetTextLibrary::Conv_StringToText (works when the FText global is absent)
    if ftextPath == nil or ftextPath == "KismetTextLibrary" then
        local okk, ft = pcall(function()
            local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
            return ktl:Conv_StringToText(s)
        end)
        if okk and ft then ftextPath = "KismetTextLibrary"; return ft, "Conv_StringToText" end
    end
    -- 3) last resort: pass the raw string and let SetText coerce it (some builds do)
    if ftextPath == nil or ftextPath == "string" then
        ftextPath = "string"; return s, "raw-string"
    end
    return nil, "no FText path"
end

-- ---- helpers ------------------------------------------------------------------------
local loggedDbg = {}   -- address -> true : throttle the DEBUG per-tooltip line
local resolved  = {}   -- rowName -> true : throttle the conclusive per-item line

local function addressOf(o)
    local ok2, a = pcall(function() return o:GetAddress() end)
    return ok2 and a or 0
end

local function rowNameOf(tt)
    local ok2, name = pcall(function()
        return tt.ContainerItem.ItemRowHandle.RowName:ToString()
    end)
    if ok2 and type(name) == "string" and name ~= "" and name ~= "None" then return name end
    return nil
end

local function clip(s) return (s:gsub("\n", "\\n")) end

-- Tag one live tooltip instance (idempotent, self-verifying).
local function tagTooltip(tt)
    if not tt or not tt:IsValid() then return end
    local okn, full = pcall(function() return tt:GetFullName() end)
    if okn and type(full) == "string" and full:find("Default__", 1, true) then return end

    local rn = rowNameOf(tt)
    local desc = tt.ItemDescription
    local haveDesc = desc and desc:IsValid()
    local cur = ""
    if haveDesc then pcall(function() cur = desc:GetText():ToString() end) end

    if DEBUG then
        local a = addressOf(tt)
        if not loggedDbg[a] then
            loggedDbg[a] = true
            log(string.format("tooltip rowName=%s  desc=%q", tostring(rn), clip(cur)))
        end
    end

    if not rn or not haveDesc then return end
    local isQuest = QUEST[rn] ~= nil
    if not isQuest and not MARK_NON_QUEST then return end
    if cur:find(MARKER, 1, true) or cur:find("Quest Item:", 1, true) then return end  -- already tagged

    local line = isQuest
        and (SHOW_NAME and (MARKER .. ": " .. tostring(QUEST[rn])) or MARKER)
        or  "Quest Item: No"
    local newText = (cur ~= "" and (cur .. "\n") or "") .. line

    local ft, how = makeFText(newText)
    if not ft then
        if not resolved[rn] then resolved[rn] = true; log("FATAL: no FText path for " .. rn) end
        return
    end
    local oks, err = pcall(function() desc:SetText(ft) end)
    if not oks then
        if not resolved[rn] then resolved[rn] = true
            log("SetText threw for " .. rn .. " (via " .. how .. "): " .. tostring(err)) end
        return
    end

    -- verify it stuck (conclusive, even if the log gets truncated right here)
    local after = ""
    pcall(function() after = desc:GetText():ToString() end)
    if after:find(MARKER, 1, true) then
        if not resolved[rn] then resolved[rn] = true
            log("tagged " .. rn .. " OK (via " .. how .. ")") end
    else
        if not resolved[rn] then resolved[rn] = true
            log("SetText ran but text UNCHANGED for " .. rn .. " (via " .. how ..
                ") -> " .. clip(after)) end
    end
end

local function scanOnce()
    for _, cls in ipairs(TOOLTIP_CLASSES) do
        local insts = FindAllOf(cls)          -- nil until the class is loaded
        if insts then
            for _, tt in pairs(insts) do tagTooltip(tt) end
        end
    end
end

-- ---- run: poll on a timer -----------------------------------------------------------
local function startPolling()
    local okLoop = pcall(function()
        LoopAsync(POLL_MS, function()
            ExecuteInGameThread(scanOnce)
            return false   -- keep looping
        end)
    end)
    if okLoop then log("polling via LoopAsync every " .. POLL_MS .. "ms"); return end

    log("LoopAsync unavailable; falling back to ExecuteWithDelay loop")
    local function tick()
        ExecuteInGameThread(scanOnce)
        ExecuteWithDelay(POLL_MS, tick)
    end
    local okDelay = pcall(function() ExecuteWithDelay(POLL_MS, tick) end)
    if not okDelay then log("FATAL: neither LoopAsync nor ExecuteWithDelay available; cannot poll") end
end

startPolling()
log("loaded v0.1.2. marker=" .. MARKER .. "  show_name=" .. tostring(SHOW_NAME) .. "  poll=" .. POLL_MS .. "ms")
