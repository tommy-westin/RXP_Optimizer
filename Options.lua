--[[
    RXP_Optimizer - Options

    Settings panel built with AceConfig (embedded in RXPGuides). Shown in the
    game's Options > AddOns list and as a standalone window via /rxpopt or by
    right-clicking the box.
]]

local ADDON, ns = ...
if not ns.RXP then return end

local AceConfig = LibStub("AceConfig-3.0", true)
local AceConfigDialog = LibStub("AceConfigDialog-3.0", true)
local AceConfigRegistry = LibStub("AceConfigRegistry-3.0", true)

local APP = "RXP_Optimizer"

local function Get(info) return ns.db[info[#info]] end

-- Setter for options that affect which steps get skipped
local function SetAndRefresh(info, value)
    ns.db[info[#info]] = value
    ns.Refresh()
end

-- Setter for options that only affect the box
local function SetBox(info, value)
    ns.db[info[#info]] = value
    ns.ApplyBoxSettings()
end

local options = {
    type = "group",
    name = "RXP Optimizer",
    get = Get,
    args = {
        intro = {
            order = 0,
            type = "description",
            fontSize = "medium",
            name = "Skips RestedXP guide steps for quests you skipped or can no longer get, and shows how " ..
                "many quests you have missed in the current and the next guide module.\n",
        },
        questie = {
            order = 0.5,
            type = "description",
            name = function()
                if ns.GetQuestieDB() then
                    return "|cff60ff60Questie found:|r quest chains and prerequisites are checked.\n"
                end
                return "|cffff6060Questie not found:|r only turn-in/complete steps can be skipped. " ..
                    "Install Questie to also drop accept steps whose prerequisites you are missing.\n"
            end,
        },

        skipping = {
            order = 1,
            type = "group",
            inline = true,
            name = "Skipping",
            args = {
                enabled = {
                    order = 1,
                    type = "toggle",
                    width = "full",
                    name = "Automatically skip steps for missing quests",
                    desc = "Turn-in and complete steps are skipped when the quest is not in your quest log, " ..
                        "not turned in, and not accepted later in the guide.",
                    set = SetAndRefresh,
                },
                prereq = {
                    order = 2,
                    type = "toggle",
                    width = "full",
                    name = "Also skip quest chains you can no longer start (requires Questie)",
                    desc = "Accept steps are skipped when the quest's prerequisites can no longer be met, " ..
                        "when a quest that excludes it is already taken, or when it is a breadcrumb to a quest " ..
                        "you already have.",
                    disabled = function() return not ns.db.enabled or not ns.GetQuestieDB() end,
                    set = SetAndRefresh,
                },
                verbose = {
                    order = 3,
                    type = "toggle",
                    width = "full",
                    name = "Print a chat message for every skipped step",
                    set = function(info, value) ns.db[info[#info]] = value end,
                },
                rescan = {
                    order = 4,
                    type = "execute",
                    name = "Re-check current step",
                    desc = "Re-evaluates the active guide steps right away.",
                    disabled = function() return not ns.db.enabled end,
                    func = function() ns.Refresh() end,
                },
            },
        },

        boxGroup = {
            order = 2,
            type = "group",
            inline = true,
            name = "Missed quests box",
            args = {
                box = {
                    order = 1,
                    type = "toggle",
                    width = "full",
                    name = "Show the box",
                    set = SetBox,
                },
                lock = {
                    order = 2,
                    type = "toggle",
                    width = "full",
                    name = "Lock position",
                    disabled = function() return not ns.db.box end,
                    set = SetBox,
                },
                scale = {
                    order = 3,
                    type = "range",
                    name = "Scale",
                    min = 0.5, max = 2, step = 0.05, isPercent = true,
                    disabled = function() return not ns.db.box end,
                    set = SetBox,
                },
                reset = {
                    order = 4,
                    type = "execute",
                    name = "Reset position",
                    disabled = function() return not ns.db.box end,
                    func = function() ns.ResetBoxPosition() end,
                },
                print = {
                    order = 5,
                    type = "execute",
                    name = "Print list to chat",
                    func = function() ns.PrintReport() end,
                },
            },
        },

        commands = {
            order = 3,
            type = "description",
            name = "\n|cff888888Commands: /rxpopt (this window), /rxpopt scan, /rxpopt on|off|r",
        },
    },
}

function ns.SetupOptions()
    if not (AceConfig and AceConfigDialog) then return end
    AceConfig:RegisterOptionsTable(APP, options)
    AceConfigDialog:SetDefaultSize(APP, 520, 520)
    AceConfigDialog:AddToBlizOptions(APP, "RXP Optimizer")
end

function ns.OpenOptions()
    if not AceConfigDialog then
        return ns.Print("AceConfig not available, use the /rxpopt commands instead.")
    end
    if AceConfigRegistry then AceConfigRegistry:NotifyChange(APP) end
    AceConfigDialog:Open(APP)
end
