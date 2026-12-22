--[[
    RXP_Optimizer - Core

    Automatically skips RXP guide steps for quests you can no longer get in the
    guide you are following, e.g. because you skipped the accept step.

    Rules (active steps only):
      1. .turnin / .complete: the quest is not in your quest log, not turned in,
         and the guide has no .accept for it at this step or later.
      2. .accept (requires Questie): the quest's prerequisites can no longer be
         met, or a quest that excludes it is already taken/turned in. This makes
         whole quest chains drop out when you missed the first part.

    Commands: /rxpopt (alias /rxpskip)
]]

local ADDON, ns = ...

local AceAddon = LibStub and LibStub("AceAddon-3.0", true)
local RXP = AceAddon and AceAddon:GetAddon("RXPGuides", true)

local PREFIX = "|cff00ccffRXP Optimizer:|r "
local function Print(msg, ...)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. (select("#", ...) > 0 and format(msg, ...) or msg))
end
ns.Print = Print

if not (RXP and type(RXP.functions) == "table" and RXP.SetElementComplete and RXP.IsOnQuest and
    RXP.IsQuestTurnedIn) then
    Print("|cffff5555could not find RXPGuides internals, the addon is disabled.|r")
    return
end
ns.RXP = RXP

ns.defaults = {enabled = true, prereq = true, verbose = true, box = true, lock = false, scale = 1}
ns.db = ns.defaults -- replaced by SavedVariables on ADDON_LOADED

-- Gate until the quest log has loaded after login/reload; before that every
-- quest looks missing and we would skip everything.
ns.ready = false

------------------------------------------------------------------------------
-- Questie helpers
------------------------------------------------------------------------------
local questieDB
local function GetQuestieDB()
    if questieDB then return questieDB end
    local loader = _G.QuestieLoader
    if not loader then return end
    local ok, qdb = pcall(loader.ImportModule, loader, "QuestieDB")
    if ok and qdb and type(qdb.QueryQuestSingle) == "function" then
        questieDB = qdb
        return qdb
    end
end
ns.GetQuestieDB = GetQuestieDB

local function QField(qid, field)
    local qdb = GetQuestieDB()
    if not qdb then return end
    local ok, value = pcall(qdb.QueryQuestSingle, qid, field)
    if ok then return value end
end

local function QuestName(qid, element)
    local name = QField(qid, "name")
    if type(name) == "string" and name ~= "" then return name end
    if element and type(element.title) == "string" and element.title ~= "" then return element.title end
    return "#" .. tostring(qid)
end

------------------------------------------------------------------------------
-- Guide analysis
------------------------------------------------------------------------------
local ACCEPT_TAGS = {accept = true, acceptmultiple = true, daily = true, acceptmap = true}
local TAG_LABEL = {accept = "Accept", turnin = "Turn in", complete = "Complete"}
ns.TAG_LABEL = TAG_LABEL
local REASON_MISSING = "not in your quest log"

--[[
    "Instant" quests are offered and turned in at the same NPC/object in one
    dialog and have no objectives (e.g. 247 The Hunt Completed). They never sit
    in the quest log and guides only have a .turnin for them, so the turn-in
    step is their pickup. Needs Questie. Returns isInstant, known; known is
    false while Questie's data isn't available yet, so the answer isn't cached.
]]
local instantCache = {}

local function SharesId(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for _, x in pairs(a) do
        for _, y in pairs(b) do
            if x == y then return true end
        end
    end
    return false
end

local function IsInstantTurnIn(qid)
    local cached = instantCache[qid]
    if cached ~= nil then return cached, true end
    if not GetQuestieDB() then return false, false end

    local startedBy, finishedBy = QField(qid, "startedBy"), QField(qid, "finishedBy")
    if startedBy == nil and finishedBy == nil then return false, false end -- data not loaded (or unknown quest)

    local result = false
    local objectives = QField(qid, "objectives")
    local hasObjectives = false
    if type(objectives) == "table" then
        for _, list in pairs(objectives) do
            if type(list) ~= "table" or next(list) then
                hasObjectives = true
                break
            end
        end
    elseif objectives ~= nil then
        hasObjectives = true
    end

    if not hasObjectives and type(startedBy) == "table" and type(finishedBy) == "table" then
        -- [1] = NPCs, [2] = objects
        result = SharesId(startedBy[1], finishedBy[1]) or SharesId(startedBy[2], finishedBy[2])
    end
    instantCache[qid] = result
    return result, true
end
ns.IsInstantTurnIn = IsInstantTurnIn

local acceptCache = setmetatable({}, {__mode = "k"})
local incompleteMaps = setmetatable({}, {__mode = "k"})

--[[
    questId -> list of step indexes where the guide picks the quest up: every
    .accept, plus the .turnin of instant quests. The map is rebuilt if it was
    built before Questie's data was available (at most every 10 seconds).
]]
local function GetAcceptMap(guide)
    local map = acceptCache[guide]
    local builtAt = incompleteMaps[guide]
    if map and not (builtAt and GetTime() - builtAt > 10 and GetQuestieDB()) then return map end
    map = {}
    local incomplete = false

    local function Add(q, index)
        map[q] = map[q] or {}
        table.insert(map[q], index)
    end

    for index, step in ipairs(guide.steps or {}) do
        if step.elements then
            for _, element in ipairs(step.elements) do
                if ACCEPT_TAGS[element.tag] then
                    local ids = element.ids or {element.tag == "acceptmap" and element.id or element.questId}
                    for _, q in ipairs(ids) do
                        q = tonumber(q)
                        if q then Add(q, step.index or index) end
                    end
                elseif element.tag == "turnin" and not element.ids then
                    local q = tonumber(element.questId)
                    if q and q > 0 then
                        local instant, known = IsInstantTurnIn(q)
                        if instant then Add(q, step.index or index) end
                        if not known then incomplete = true end
                    end
                end
            end
        end
    end
    acceptCache[guide] = map
    incompleteMaps[guide] = incomplete and GetTime() or nil
    return map
end

local function HasAcceptAtOrAfter(guide, qid, index)
    local list = GetAcceptMap(guide)[qid]
    if not list then return false end
    for _, i in ipairs(list) do
        if i >= index then return true end
    end
    return false
end

local function HasAcceptBetween(guide, qid, first, last)
    local list = GetAcceptMap(guide)[qid]
    if not list then return false end
    for _, i in ipairs(list) do
        if i >= first and i <= last then return true end
    end
    return false
end

local function HaveQuest(qid, guide)
    if RXP.IsOnQuest(qid) or RXP.IsQuestTurnedIn(qid) then return true end
    local mirror = guide and guide.mirrorID and guide.mirrorID[qid]
    if type(mirror) == "table" then
        for _, alt in pairs(mirror) do
            if RXP.IsOnQuest(alt) or RXP.IsQuestTurnedIn(alt) then return true end
        end
    end
    return false
end

-- Can the player still have the quest (in the log / turned in) along the guide?
--   lost:  quests the analysis has already found to be lost (chain effects)
--   carry: quests that will be picked up in the rest of the previous guide
local function CanStillGet(guide, qid, index, lost, carry)
    qid = math.abs(qid)
    if HaveQuest(qid, guide) or (carry and carry[qid]) then return true end
    if lost and lost[qid] then return false end
    return HasAcceptAtOrAfter(guide, qid, index)
end

-- Rule 1: turnin/complete for a quest you don't have and won't get later
local function IsQuestLost(guide, qid, index, lost, carry)
    return not CanStillGet(guide, qid, index, lost, carry)
end

-- Rule 2: returns a reason if the quest cannot be accepted
local function WhyUnavailable(guide, qid, index, lost, carry)
    if RXP.skipPreReq and RXP.skipPreReq[qid] then return end -- RXP's list of known-bad prereq data
    if not GetQuestieDB() then return end

    local single = QField(qid, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
        for _, p in ipairs(single) do
            if CanStillGet(guide, p, index, lost, carry) then
                single = nil
                break
            end
        end
        if single then
            return "missing prerequisite: " .. QuestName(math.abs(single[1]))
        end
    else
        local group = QField(qid, "preQuestGroup")
        if type(group) == "table" then
            for _, p in ipairs(group) do
                local ok = CanStillGet(guide, p, index, lost, carry)
                if not ok and p > 0 then
                    local excl = QField(p, "exclusiveTo")
                    if type(excl) == "table" then
                        for _, e in ipairs(excl) do
                            if CanStillGet(guide, e, index, lost, carry) then
                                ok = true
                                break
                            end
                        end
                    end
                end
                if not ok then
                    return "missing prerequisite: " .. QuestName(math.abs(p))
                end
            end
        end
    end

    local excl = QField(qid, "exclusiveTo")
    if type(excl) == "table" then
        for _, e in ipairs(excl) do
            if HaveQuest(e, guide) then
                return "excluded by " .. QuestName(e)
            end
        end
    end

    local target = QField(qid, "breadcrumbForQuestId")
    if target and target ~= 0 and HaveQuest(target, guide) then
        return "breadcrumb, you already have " .. QuestName(target)
    end
end

--[[
    Walks the guide from fromIndex and collects quests that will be skipped.
    Returns {
        entries   = { {qid, name, reason, kind = "missed"|"chain", firstStep, steps}, ... },
        byQuest   = qid -> entry,
        lost      = set of lost quests,
        fullSteps = number of steps where every quest task disappears,
    }
    kind "missed": the guide wants you to turn in/do the quest but you don't have it.
    kind "chain":  the quest cannot be picked up (missing prerequisite etc).
    pickupAhead:   the guide's pickup for the quest is still ahead of fromIndex
                   (always true for "chain"), so it is not a quest you missed earlier.
]]
function ns.Analyze(guide, fromIndex, carry)
    local lost, entries, byQuest = {}, {}, {}
    local fullSteps = 0

    for i = fromIndex or 1, #guide.steps do
        local step = guide.steps[i]
        local index = step.index or i
        local questElements, skipped = 0, 0

        for _, element in ipairs(step.elements or {}) do
            local qid = tonumber(element.questId)
            local tag = element.tag
            if qid and qid > 0 and not element.ids and not element.textOnly and TAG_LABEL[tag] then
                questElements = questElements + 1
                local reason, pickup
                if not (HaveQuest(qid, guide) or (carry and carry[qid])) then
                    -- an instant quest's turn-in is also its pickup, so treat it like an accept
                    pickup = tag == "accept" or (tag == "turnin" and IsInstantTurnIn(qid))
                    if pickup then
                        if ns.db.prereq then reason = WhyUnavailable(guide, qid, index, lost, carry) end
                    elseif IsQuestLost(guide, qid, index, lost, carry) then
                        reason = REASON_MISSING
                    end
                end
                if reason then
                    skipped = skipped + 1
                    lost[qid] = true
                    local entry = byQuest[qid]
                    if not entry then
                        entry = {
                            qid = qid,
                            name = QuestName(qid, element),
                            reason = reason,
                            kind = pickup and "chain" or "missed",
                            firstStep = index,
                            steps = 0,
                        }
                        -- The guide picks the quest up between where the analysis
                        -- starts and here, so it is not a quest you already missed.
                        entry.pickupAhead = entry.kind == "chain" or
                                                HasAcceptBetween(guide, qid, fromIndex or 1, index)
                        byQuest[qid] = entry
                        table.insert(entries, entry)
                    end
                    entry.steps = entry.steps + 1
                end
            end
        end

        if questElements > 0 and skipped == questElements then fullSteps = fullSteps + 1 end
    end

    return {entries = entries, byQuest = byQuest, lost = lost, fullSteps = fullSteps}
end

-- Quests accepted in the rest of the guide that are not lost, i.e. the ones
-- you are expected to carry into the next module.
function ns.BuildCarry(guide, fromIndex, lost)
    local carry = {}
    for qid, list in pairs(GetAcceptMap(guide)) do
        if not lost[qid] then
            for _, i in ipairs(list) do
                if i >= fromIndex then
                    carry[qid] = true
                    break
                end
            end
        end
    end
    return carry
end

local nextCache = setmetatable({}, {__mode = "k"})
function ns.GetNextGuide(guide)
    if nextCache[guide] ~= nil then return nextCache[guide] or nil end
    local result = false
    if guide.next and RXP.ResolveNextGuide and RXP.FetchGuide then
        local ok, nextGuide = pcall(RXP.ResolveNextGuide, guide, guide.next)
        if ok and nextGuide and not nextGuide.steps then
            ok, nextGuide = pcall(RXP.FetchGuide, RXP, nextGuide)
        end
        if ok and type(nextGuide) == "table" and nextGuide.steps and nextGuide ~= guide then
            result = nextGuide
        end
    end
    nextCache[guide] = result
    return result or nil
end

-- Keeps only quests whose pickup you have already passed. The full list stays
-- in result.allEntries.
local function KeepMissedEarlier(result, exclude)
    local visible = {}
    for _, entry in ipairs(result.entries) do
        if not entry.pickupAhead and not (exclude and exclude[entry.qid]) then
            table.insert(visible, entry)
        end
    end
    result.allEntries = result.entries
    result.entries = visible
end

-- Full report for the current guide + the next module
function ns.Report()
    local guide = RXP.currentGuide
    if not guide or guide.empty or not guide.steps then return end
    local current = tonumber(RXP.GetGuideProgress and RXP.GetGuideProgress()) or 1

    local report = {guide = guide, current = current}
    report.here = ns.Analyze(guide, current)

    local nextGuide = ns.GetNextGuide(guide)
    if nextGuide then
        local carry = ns.BuildCarry(guide, current, report.here.lost)
        local nextResult = ns.Analyze(nextGuide, 1, carry)
        -- don't repeat quests already listed for the current module
        KeepMissedEarlier(nextResult, report.here.byQuest)
        report.nextGuide = nextGuide
        report.next = nextResult
    end
    KeepMissedEarlier(report.here)
    return report
end

------------------------------------------------------------------------------
-- Hooks on RXP's step elements
------------------------------------------------------------------------------
local function MarkSkipped(self, qid, reason)
    local element = self.element
    RXP.SetElementComplete(self, true)
    element.tooltipText = "Step skipped (RXP Optimizer): " .. reason
    if RXP.UpdateItemFrame then pcall(RXP.UpdateItemFrame) end
    if ns.db.verbose then
        Print("step %s: skipping %s |cffffd100%s|r (%s)", tostring(element.step.index or "?"),
              TAG_LABEL[element.tag] or element.tag, QuestName(qid, element), reason)
    end
    if ns.MarkDirty then ns.MarkDirty() end
end

-- Shared pre-check, returns guide, questId, step index
local function GetContext(self)
    local element = self.element
    if not element or element.completed or element.skip or element.textOnly or element.ids then return end
    local step = element.step
    if not (step and step.active and step.index) then return end
    local guide = RXP.currentGuide
    if not guide or guide.empty or not guide.steps then return end
    local qid = tonumber(element.questId)
    if not qid or qid <= 0 then return end
    return guide, qid, step.index
end

local function CheckQuestElement(self)
    local guide, qid, index = GetContext(self)
    if not guide then return end
    if self.element.tag == "turnin" and IsInstantTurnIn(qid) then
        -- the turn-in is the pickup: only skip if the quest can't be offered
        if not ns.db.prereq or HaveQuest(qid, guide) then return end
        local reason = WhyUnavailable(guide, qid, index)
        if reason then MarkSkipped(self, qid, reason) end
    elseif IsQuestLost(guide, qid, index) then
        MarkSkipped(self, qid, REASON_MISSING)
    end
end

local function CheckAccept(self)
    if not ns.db.prereq then return end
    local guide, qid, index = GetContext(self)
    if not guide or HaveQuest(qid, guide) then return end
    local reason = WhyUnavailable(guide, qid, index)
    if reason then MarkSkipped(self, qid, reason) end
end

local function Wrap(tag, check)
    local orig = RXP.functions[tag]
    if type(orig) ~= "function" then return end
    RXP.functions[tag] = function(self, ...)
        if type(self) ~= "table" then return orig(self, ...) end -- parse mode
        local results = {orig(self, ...)}
        if ns.db.enabled and ns.ready then
            local ok, err = pcall(check, self)
            if not ok and ns.db.verbose then Print("|cffff5555error:|r %s", tostring(err)) end
        end
        return unpack(results)
    end
end

Wrap("turnin", CheckQuestElement)
Wrap("complete", CheckQuestElement)
Wrap("accept", CheckAccept)

------------------------------------------------------------------------------
-- Chat list
------------------------------------------------------------------------------
local function PrintEntries(title, result, limit)
    if not result then return end
    Print("%s: %d quests, %d steps removed entirely.", title, #result.entries, result.fullSteps)
    for n, entry in ipairs(result.entries) do
        if n > limit then
            DEFAULT_CHAT_FRAME:AddMessage(format("  ... and %d more", #result.entries - limit))
            break
        end
        DEFAULT_CHAT_FRAME:AddMessage(format("  %d: |cffffd100%s|r - %s", entry.firstStep, entry.name, entry.reason))
    end
end

function ns.PrintReport()
    local report = ns.Report()
    if not report then return Print("no guide loaded.") end
    PrintEntries(format("%s (from step %d)", tostring(report.guide.name), report.current), report.here, 40)
    if report.next then
        PrintEntries(format("Next module: %s", tostring(report.nextGuide.name)), report.next, 40)
    end
    if not GetQuestieDB() then
        Print("Questie not found: accept steps with missing prerequisites cannot be predicted.")
    end
end

------------------------------------------------------------------------------
-- Init / events
------------------------------------------------------------------------------
-- Re-evaluates the active guide steps (e.g. after a setting changed)
function ns.Refresh()
    if ns.db.enabled and ns.ready and RXP.currentGuide and RXP.ReloadStep then
        pcall(RXP.ReloadStep)
    end
    if ns.MarkDirty then ns.MarkDirty() end
end

local frame = CreateFrame("Frame")
local sawWorld, pending
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("QUEST_LOG_UPDATE")
frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        RXPOptimizerDB = RXPOptimizerDB or {}
        for k, v in pairs(ns.defaults) do
            if RXPOptimizerDB[k] == nil then RXPOptimizerDB[k] = v end
        end
        ns.db = RXPOptimizerDB
        if ns.OnLoaded then ns.OnLoaded() end
        if ns.SetupOptions then ns.SetupOptions() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        sawWorld = true
    elseif event == "QUEST_LOG_UPDATE" and sawWorld and not ns.ready and not pending then
        pending = true
        C_Timer.After(3, function()
            ns.ready = true
            frame:UnregisterEvent("QUEST_LOG_UPDATE")
            ns.Refresh()
        end)
    end
end)

local function OnOff(value)
    if value == "on" or value == "1" or value == "true" then return true end
    if value == "off" or value == "0" or value == "false" then return false end
end

local function Status()
    local function s(v) return v and "|cff00ff00on|r" or "|cffff5555off|r" end
    Print("skipping: %s, chains/prerequisites (Questie): %s%s, chat messages: %s, box: %s", s(ns.db.enabled),
          s(ns.db.prereq), GetQuestieDB() and "" or " |cffff5555(Questie not found)|r", s(ns.db.verbose),
          s(ns.db.box))
    Print("/rxpopt config, /rxpopt on|off, /rxpopt scan, /rxpopt box on|off|reset, /rxpopt prereq on|off, " ..
          "/rxpopt verbose on|off")
end

SLASH_RXPOPTIMIZER1 = "/rxpopt"
SLASH_RXPOPTIMIZER2 = "/rxpskip"
SlashCmdList.RXPOPTIMIZER = function(msg)
    local cmd, arg = strsplit(" ", strlower(strtrim(msg or "")), 2)
    if cmd == "scan" then
        ns.PrintReport()
    elseif cmd == "config" or cmd == "options" or cmd == "settings" then
        if ns.OpenOptions then ns.OpenOptions() end
    elseif OnOff(cmd) ~= nil then
        ns.db.enabled = OnOff(cmd)
        Status()
        ns.Refresh()
    elseif (cmd == "prereq" or cmd == "verbose" or cmd == "box") and OnOff(arg) ~= nil then
        ns.db[cmd] = OnOff(arg)
        Status()
        if cmd == "box" then
            if ns.ApplyBoxSettings then ns.ApplyBoxSettings() end
        else
            ns.Refresh()
        end
    elseif cmd == "box" and arg == "reset" then
        if ns.ResetBoxPosition then ns.ResetBoxPosition() end
    elseif cmd == "" then
        if ns.OpenOptions then ns.OpenOptions() else Status() end
    else
        Status()
    end
end
