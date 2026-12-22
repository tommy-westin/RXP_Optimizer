--[[
    RXP_Optimizer - UI

    A small movable box showing how many quests you have missed in the current
    module and how many of them the next module expects you to have.
    Hover for the list, left-click to print it to chat, right-click for
    settings, drag to move.
]]

local _, ns = ...
local RXP = ns.RXP
if not RXP then return end

local MAX_TOOLTIP_LINES = 20
local UPDATE_THROTTLE = 3 -- seconds between recomputations

local box = CreateFrame("Button", "RXPOptimizerBox", UIParent, "BackdropTemplate")
box:SetSize(235, 58)
box:SetFrameStrata("MEDIUM")
box:SetClampedToScreen(true)
box:SetMovable(true)
box:RegisterForDrag("LeftButton")
box:RegisterForClicks("LeftButtonUp", "RightButtonUp")
box:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = {left = 3, right = 3, top = 3, bottom = 3},
})
box:SetBackdropColor(0, 0, 0, 0.75)
box:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
box:Hide()

local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 8, -7)
title:SetPoint("RIGHT", -8, 0)
title:SetJustifyH("LEFT")

local lineHere = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lineHere:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
lineHere:SetPoint("RIGHT", -8, 0)
lineHere:SetJustifyH("LEFT")

local lineNext = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lineNext:SetPoint("TOPLEFT", lineHere, "BOTTOMLEFT", 0, -2)
lineNext:SetPoint("RIGHT", -8, 0)
lineNext:SetJustifyH("LEFT")

local function CountColor(n)
    return n > 0 and "|cffff6060" .. n .. "|r" or "|cff60ff60" .. n .. "|r"
end

------------------------------------------------------------------------------
-- Position / appearance
------------------------------------------------------------------------------
function ns.ResetBoxPosition()
    ns.db.boxPos = nil
    box:ClearAllPoints()
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
end

local function RestorePosition()
    local pos = ns.db.boxPos
    box:ClearAllPoints()
    if pos then
        box:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        ns.ResetBoxPosition()
    end
end

box:SetScript("OnDragStart", function(self)
    if not ns.db.lock then self:StartMoving() end
end)
box:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    ns.db.boxPos = {point, relPoint, x, y}
end)

------------------------------------------------------------------------------
-- Content
------------------------------------------------------------------------------
local report

local function Render()
    if not report then
        title:SetText("RXP Optimizer")
        lineHere:SetText("|cff888888no guide loaded|r")
        lineNext:SetText("")
        return
    end
    local here = report.here
    local nextCount = report.next and #report.next.entries or 0
    title:SetText(format("Missed quests: %s", CountColor(#here.entries + nextCount)))
    lineHere:SetText(format("This module: %s  |cff888888(%d steps skipped)|r", CountColor(#here.entries),
                            here.fullSteps))
    if report.next then
        lineNext:SetText(format("Next module: %s", CountColor(nextCount)))
    else
        lineNext:SetText("|cff888888Next module: unknown|r")
    end
end

local function AddEntries(tooltip, header, result)
    tooltip:AddLine(" ")
    tooltip:AddLine(header)
    if #result.entries == 0 then
        tooltip:AddLine("  none", 0.4, 1, 0.4)
        return
    end
    for n, entry in ipairs(result.entries) do
        if n > MAX_TOOLTIP_LINES then
            tooltip:AddLine(format("  ... and %d more (click for the full list)", #result.entries - MAX_TOOLTIP_LINES),
                            0.6, 0.6, 0.6)
            break
        end
        local r, g, b = 1, 0.82, 0 -- missed pickup
        if entry.kind == "chain" then r, g, b = 0.75, 0.75, 0.75 end -- chain that won't unlock
        tooltip:AddDoubleLine(format("  %s", entry.name), format("step %d", entry.firstStep), r, g, b, 0.6, 0.6, 0.6)
        tooltip:AddLine(format("     %s", entry.reason), 0.6, 0.6, 0.6)
    end
end

box:SetScript("OnEnter", function(self)
    local tooltip = GameTooltip
    tooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    tooltip:AddLine("RXP Optimizer")
    if report then
        AddEntries(tooltip, format("%s (from step %d)", tostring(report.guide.name), report.current), report.here)
        if report.next then
            AddEntries(tooltip, format("Next module: %s", tostring(report.nextGuide.name)), report.next)
        end
        tooltip:AddLine(" ")
        tooltip:AddLine("Quests you should already have picked up, but that the guide still wants you to do or " ..
                        "turn in.", 0.6, 0.6, 0.6, true)
    end
    if not ns.GetQuestieDB() then
        tooltip:AddLine("Questie not found: quest chains can't be predicted", 1, 0.4, 0.4, true)
    end
    if not ns.db.enabled then
        tooltip:AddLine("Automatic skipping is turned off", 1, 0.4, 0.4, true)
    end
    tooltip:AddLine(" ")
    tooltip:AddLine("Left-click: list in chat  •  Right-click: settings  •  Drag: move", 0.5, 0.8, 1, true)
    tooltip:Show()
end)
box:SetScript("OnLeave", function() GameTooltip:Hide() end)
box:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
        if ns.OpenOptions then ns.OpenOptions() end
    else
        ns.PrintReport()
    end
end)

------------------------------------------------------------------------------
-- Updating
------------------------------------------------------------------------------
local dirty, lastKey, lastUpdate = true, nil, 0

function ns.MarkDirty() dirty = true end

local function Recompute()
    local ok, result = pcall(ns.Report)
    report = ok and result or nil
    if not ok and ns.db.verbose then ns.Print("|cffff5555analysis error:|r %s", tostring(result)) end
    Render()
    if GameTooltip:IsOwned(box) then box:GetScript("OnEnter")(box) end
end

local function Tick()
    if not (ns.ready and box:IsShown()) or InCombatLockdown() then return end
    local guide = RXP.currentGuide
    local key = guide and (tostring(guide) .. ":" .. tostring(RXP.GetGuideProgress and RXP.GetGuideProgress()))
    if key ~= lastKey then
        lastKey = key
        dirty = true
    end
    if dirty and GetTime() - lastUpdate >= UPDATE_THROTTLE then
        dirty = false
        lastUpdate = GetTime()
        Recompute()
    end
end

-- Applies visibility and scale from the settings
function ns.ApplyBoxSettings()
    box:SetScale(ns.db.scale or 1)
    box:SetShown(ns.db.box)
    if ns.db.box then
        dirty = true
        Render()
    end
end

local events = CreateFrame("Frame")
for _, event in ipairs({"QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE"}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function() dirty = true end)

function ns.OnLoaded()
    box:SetScale(ns.db.scale or 1) -- before restoring, saved offsets are in scaled units
    RestorePosition()
    ns.ApplyBoxSettings()
    C_Timer.NewTicker(1, Tick)
end
