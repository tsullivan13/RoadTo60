-- Road to 60: Legacy pillar — Forever's account-wide Legacy System.
--
-- Legacy Challenges award account-wide Legacy Points; each character spends them in
-- Legacy Trees (Professions, Adventure, Resourcefulness), up to a per-character cap.
-- Graded on unspent Legacy Points (read through C_Traits, see ns.LegacyPoints),
-- with the Legacy Track's renown level alongside. The discovery tools that found
-- the API (/r60 legacy, /r60 legacy trace) stay for when Forever changes it.
local _, ns = ...

local function matches(s) return type(s) == "string" and s:lower():find("legacy", 1, true) end

function ns:ScanLegacy()
    local found = {}
    local function add(s) if #found < 120 then found[#found + 1] = s end end

    -- Globals: functions, C_ namespaces, frames, constants
    local names = {}
    for k, v in pairs(_G) do
        if matches(k) then
            local t = type(v)
            local preview = (t == "string" or t == "number") and (": " .. tostring(v):sub(1, 60)) or ""
            names[#names + 1] = string.format("_G.%s (%s)%s", k, t, preview)
        end
    end
    table.sort(names)
    for _, s in ipairs(names) do add(s) end

    -- Functions inside C_ namespaces
    for k, v in pairs(_G) do
        if type(k) == "string" and k:match("^C_") and type(v) == "table" then
            if matches(k) then
                for fk in pairs(v) do add(k .. "." .. tostring(fk)) end
            else
                for fk in pairs(v) do if matches(fk) then add(k .. "." .. fk) end end
            end
        end
    end

    -- Enum entries
    if type(Enum) == "table" then
        for ek, ev in pairs(Enum) do
            if matches(ek) then add("Enum." .. ek) end
            if type(ev) == "table" then
                for vk in pairs(ev) do if matches(vk) then add("Enum." .. ek .. "." .. vk) end end
            end
        end
    end

    -- Currencies named Legacy
    if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize then
        for i = 1, C_CurrencyInfo.GetCurrencyListSize() do
            local info = C_CurrencyInfo.GetCurrencyListInfo(i)
            if info and matches(info.name) then
                add(string.format("currency: %s = %s (max %s)", info.name, tostring(info.quantity), tostring(info.maxQuantity)))
            end
        end
    end

    -- Achievement categories named Legacy
    if GetCategoryList and GetCategoryInfo then
        for _, id in ipairs(GetCategoryList() or {}) do
            local title = GetCategoryInfo(id)
            if matches(title) then
                local n = GetCategoryNumAchievements and select(1, GetCategoryNumAchievements(id)) or "?"
                add(string.format("achievement category %d: %s (%s achievements)", id, title, tostring(n)))
            end
        end
    end

    ns.db.log = ns.db.log or {}
    ns.db.log.legacy = { when = date("%Y-%m-%d %H:%M:%S"), version = ns.version, level = UnitLevel("player"), lines = found }
    return found
end

-- Discovery, step 2 ----------------------------------------------------------
-- The first scan (2026-11-15) found Forever's Legacy UI tables but no C_ namespace
-- with "legacy" in its name: the data comes through API functions named otherwise
-- (likely C_Traits). Two tools find them:
--   ns:DumpLegacy()   — what's inside the Legacy UI tables and the open frame
--   /r60 legacy trace — records every C_ API call the Legacy window makes while you
--                       click through it, with return values for the Get/Is calls.

local function preview(v)
    local t = type(v)
    if t == "string" then return string.format("%q", v:sub(1, 80)) end
    if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
    return t
end

local function isFrame(v) return type(v) == "table" and type(rawget(v, 0)) == "userdata" end

-- One-line rendering of a value, tables to the given depth
local function flat(v, depth)
    if type(v) ~= "table" then return preview(v) end
    if isFrame(v) then return "<frame>" end
    if depth <= 0 then return "{...}" end
    local parts, more = {}, false
    for k, x in pairs(v) do
        local tx = type(x)
        if tx ~= "function" and tx ~= "userdata" then
            if #parts >= 16 then more = true break end
            parts[#parts + 1] = tostring(k) .. "=" .. flat(x, depth - 1)
        end
    end
    table.sort(parts)
    if more then parts[#parts + 1] = "..." end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function clip(s) return #s > 600 and (s:sub(1, 600) .. "…") or s end

local DUMP = {
    "LegacySystem", "LegacyTreeData", "LegacyTreeUtil", "LegacyChallengeDefaultCategories",
    "LegacyChallengeObjectives", "LegacyChallengeFilters", "LegacyChallengesUnviewed",
    "LegacyChallengeViewedUtil", "LegacySystemFrameMixin", "LegacyTreePageMixin",
    "LegacyTreePointSummaryMixin", "LegacyChallengePointSummaryMixin", "LegacyChallengesPageMixin",
    "LegacyRewardTrackPageMixin", "LegacyTreeSelectionPanelMixin", "LegacyTreeTraitPanelMixin",
    "LegacySystemFrame",
}

function ns:DumpLegacy()
    local lines = {}
    local function add(s) if #lines < 800 then lines[#lines + 1] = clip(s) end end

    local function dump(name, t, frameDepth)
        local keys, funcs = {}, {}
        for k, v in pairs(t) do
            if type(v) == "function" then funcs[#funcs + 1] = tostring(k)
            elseif k ~= 0 then keys[#keys + 1] = k end
        end
        table.sort(funcs)
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        if #funcs > 0 then add(name .. " functions: " .. table.concat(funcs, ", ")) end
        for _, k in ipairs(keys) do
            local v = t[k]
            if isFrame(v) then
                if frameDepth > 0 then dump(name .. "." .. tostring(k), v, frameDepth - 1)
                else add(name .. "." .. tostring(k) .. " = <frame>") end
            else
                add(name .. "." .. tostring(k) .. " = " .. flat(v, 3))
            end
        end
    end

    for _, name in ipairs(DUMP) do
        local t = _G[name]
        if type(t) == "table" then
            -- The frame's pages hold their state (configID, treeID...) once it has been opened
            dump(name, t, name == "LegacySystemFrame" and 2 or 0)
        else
            add(name .. ": " .. type(t))
        end
    end
    ns.db.log = ns.db.log or {}
    ns.db.log.legacyDump = { when = date("%Y-%m-%d %H:%M:%S"), version = ns.version, lines = lines }
    return lines
end

-- Busy namespaces with nothing to do with Legacy: skipped to keep the trace readable
local TRACE_SKIP = { C_Timer = true, C_UnitAuras = true, C_NamePlate = true, C_CVar = true,
    C_TooltipInfo = true, C_Texture = true, C_ChatInfo = true, C_EditMode = true }
local TRACE_MAX = 400
local trace, hooked

local function record(name, ...)
    local n = select("#", ...)
    local parts = {}
    for i = 1, math.min(n, 6) do parts[i] = preview((select(i, ...))) end
    local sig = name .. "(" .. table.concat(parts, ", ") .. ")"
    local e = trace.seen[sig]
    if e then e.count = e.count + 1 return end
    if #trace.order >= TRACE_MAX then trace.dropped = trace.dropped + 1 return end
    e = { sig = sig, name = name, n = n, args = { ... }, count = 1 }
    trace.seen[sig] = e
    trace.order[#trace.order + 1] = e
end

local function installHooks()
    if hooked then return end
    hooked = true
    local targets = {}
    for nsName, tbl in pairs(_G) do
        if type(nsName) == "string" and nsName:match("^C_") and type(tbl) == "table" and not TRACE_SKIP[nsName] then
            for fname, fn in pairs(tbl) do
                if type(fname) == "string" and type(fn) == "function" then
                    targets[#targets + 1] = { tbl, nsName, fname }
                end
            end
        end
    end
    for _, t in ipairs(targets) do
        local full = t[2] .. "." .. t[3]
        pcall(hooksecurefunc, t[1], t[3], function(...)
            if trace and trace.on then record(full, ...) end
        end)
    end
    return #targets
end

local function pack(...) return { n = select("#", ...), ... } end

-- Read-only calls are safe to repeat, so the trace can show what they return
local function isQuery(fname)
    return fname:match("^Get") or fname:match("^Is") or fname:match("^Can") or fname:match("^Has")
        or fname:match("^Should") or fname:match("^Find")
end

function ns:StopLegacyTrace(auto)
    if not (trace and trace.on) then return ns:Print("No Legacy trace running. Start one with /r60 legacy trace.") end
    trace.on = false
    local lines = {}
    for _, e in ipairs(trace.order) do
        local line = string.format("%dx %s", e.count, e.sig)
        local nsName, fname = e.name:match("^([^.]+)%.(.+)$")
        local fn = nsName and _G[nsName] and _G[nsName][fname]
        if fn and isQuery(fname) then
            local res = pack(pcall(fn, unpack(e.args, 1, e.n)))
            if res[1] then
                local out = {}
                for i = 2, res.n do out[#out + 1] = flat(res[i], 3) end
                line = line .. " -> " .. (#out > 0 and table.concat(out, ", ") or "(nothing)")
            else
                line = line .. " -> error " .. tostring(res[2])
            end
        end
        lines[#lines + 1] = clip(line)
    end
    if trace.dropped > 0 then lines[#lines + 1] = string.format("(%d more distinct calls not kept)", trace.dropped) end
    ns.db.log = ns.db.log or {}
    ns.db.log.legacyTrace = { when = date("%Y-%m-%d %H:%M:%S"), version = ns.version, level = UnitLevel("player"), lines = lines }
    ns:DumpLegacy()  -- the frame is filled in now, so dump its state too
    ns:Print(string.format("Legacy trace %s: %d distinct API calls saved. Type /reload so they're written to disk.",
        auto and "stopped after 3 minutes" or "stopped", #trace.order))
    ns:Refresh()
end

function ns:StartLegacyTrace()
    if InCombatLockdown() then return ns:Print("Leave combat first, then /r60 legacy trace.") end
    if trace and trace.on then return ns:Print("Already tracing — click through the Legacy window, then /r60 legacy stop.") end
    local count = installHooks()
    trace = { on = true, seen = {}, order = {}, dropped = 0 }
    if not (LegacySystemFrame and LegacySystemFrame:IsShown()) and ToggleLegacySystemUI then
        pcall(ToggleLegacySystemUI)
    end
    ns:Print(string.format("Tracing%s. Click through every Legacy tab (Trees, Challenges, Rewards) and open each tree, then type /r60 legacy stop.",
        count and string.format(" %d API functions", count) or ""))
    local mine = trace
    C_Timer.After(180, function() if trace == mine and mine.on then ns:StopLegacyTrace(true) end end)
end

-- Reading the Legacy System -------------------------------------------------
-- Found by the trace (2026-12-02): the Legacy Trees are trait trees sharing one
-- trait config and one point pool (trait currency 4225), and the Legacy Track is
-- a renown track (major faction 2802).
local DEFAULT_TREES = {
    { treeID = 1187, name = "Professions" },
    { treeID = 1188, name = "Adventure" },
    { treeID = 1189, name = "Resourcefulness" },
}
local TRACK_FACTION = 2802

local function try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
end

-- { available, spent, earned, trees = { {name, spent} } }, or nil if unreadable
function ns.LegacyPoints()
    local T = C_Traits
    if not (T and T.GetConfigIDByTreeID and T.GetTreeCurrencyInfo) then return nil end
    -- LegacyTreeData comes with the Legacy window's code; it may not be loaded yet
    local trees = type(LegacyTreeData) == "table" and #LegacyTreeData > 0 and LegacyTreeData or DEFAULT_TREES
    local pool, res = {}, { trees = {} }
    for _, tree in ipairs(trees) do
        local configID = try(T.GetConfigIDByTreeID, tree.treeID)
        local list = type(configID) == "number" and try(T.GetTreeCurrencyInfo, configID, tree.treeID, false)
        if type(list) == "table" then
            local inTree = 0
            for _, c in ipairs(list) do
                if type(c) == "table" and c.traitCurrencyID then
                    -- One shared pool: each tree reports the same quantity, so count it once
                    pool[c.traitCurrencyID] = c
                    inTree = inTree + (tonumber(c.spentInTree) or 0)
                end
            end
            res.trees[#res.trees + 1] = { name = tree.name, spent = inTree }
        end
    end
    if not next(pool) then return nil end
    res.available, res.spent = 0, 0
    for id, c in pairs(pool) do
        res.available = res.available + (tonumber(c.quantity) or 0)
        res.spent = res.spent + (tonumber(c.spent) or 0)
        local earned = T.GetMaxAvailableTraitCurrency and try(T.GetMaxAvailableTraitCurrency, id, false)
        if type(earned) == "number" then res.earned = (res.earned or 0) + earned end
    end
    return res
end

-- { level, max, nextLevel, nextReward }, or nil
function ns.LegacyTrack()
    local MF = C_MajorFactions
    if not (MF and MF.GetCurrentRenownLevel) then return nil end
    local level = try(MF.GetCurrentRenownLevel, TRACK_FACTION)
    if type(level) ~= "number" then return nil end
    local data = try(MF.GetMajorFactionData, TRACK_FACTION)
    local res = { level = level, max = type(data) == "table" and data.maxLevel or nil }
    local levels = try(MF.GetRenownLevels, TRACK_FACTION)
    for _, l in ipairs(type(levels) == "table" and levels or {}) do
        if type(l) == "table" and type(l.level) == "number" and l.level > level then
            res.nextLevel = l.level
            local rewards = try(MF.GetRenownRewardsForLevel, TRACK_FACTION, l.level)
            local r = type(rewards) == "table" and rewards[1]
            if type(r) == "table" then res.nextReward = r.name or r.toastDescription end
            break
        end
    end
    return res
end

local Legacy = {
    key = "legacy", name = "Legacy", order = 8, weight = 0.5,
    events = { "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED", "TRAIT_TREE_CURRENCY_INFO_UPDATED",
        "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" },
}

-- Legacy unlocks account-wide once any character reaches this level.
local UNLOCK_LEVEL = 25

local function highestLevel()
    local best = UnitLevel("player")
    for _, run in pairs(ns.db.runs or {}) do
        if (run.level or 0) > best then best = run.level end
    end
    return best
end

-- Nudge once, the first time the account reaches the unlock level
ns:Listen("LEVEL_UP", function(newLevel)
    if newLevel >= UNLOCK_LEVEL and not ns.db.legacyUnlockedNoticed then
        ns.db.legacyUnlockedNoticed = true
        ns:Alert("checkpoint", "Legacy unlocked! Open the Legacy window to spend your Legacy Points.")
    end
end)

-- Levels until Legacy unlocks on this account (0 once unlocked)
function ns.LegacyLevelsToGo()
    return math.max(0, UNLOCK_LEVEL - highestLevel())
end

-- No pip while locked; the Progress page shows the countdown instead
function Legacy:Hidden() return ns.LegacyLevelsToGo() > 0 end

-- Graded on unspent Legacy Points: spending them is free and they do nothing banked.
function Legacy:Evaluate()
    local top = highestLevel()
    if top < UNLOCK_LEVEL then
        return {
            reason = string.format("Unlocks when a character reaches level %d (%d to go).", UNLOCK_LEVEL, UNLOCK_LEVEL - top),
            progress = top / UNLOCK_LEVEL,
        }
    end
    local pts = ns.LegacyPoints()
    if not pts then
        return { reason = "Couldn't read your Legacy Points. Type /r60 legacy trace, click through the Legacy window, then /r60 legacy stop and /reload." }
    end

    local track = ns.LegacyTrack()
    local trackText
    if track then
        trackText = string.format("Legacy Track level %d%s", track.level, track.max and ("/" .. track.max) or "")
        if track.nextLevel then
            trackText = trackText .. string.format(" — next reward at %d%s", track.nextLevel,
                track.nextReward and (": " .. track.nextReward) or "")
        end
    end

    local n = pts.available
    local res = {
        score = n <= 0 and 100 or math.max(20, 100 - n * 20),
        breakdown = { {
            label = "Legacy Points",
            score = n <= 0 and 100 or math.max(20, 100 - n * 20),
            note = n <= 0 and string.format("all spent (%d in your trees)", pts.spent)
                or string.format("%d to spend — open the Legacy window", n),
        } },
        legacyPoints = pts,
        legacyTrack = track,
    }
    local parts = { n <= 0 and string.format("All Legacy Points spent (%d).", pts.spent)
        or string.format("%d Legacy Point%s waiting to be spent.", n, n == 1 and "" or "s") }
    if trackText then parts[#parts + 1] = trackText .. "." end
    res.reason = table.concat(parts, " ")
    if n > 0 then
        res.action = string.format("Spend %d Legacy Point%s in the Legacy window.", n, n == 1 and "" or "s")
    end
    return res
end

ns:RegisterPillar(Legacy)
