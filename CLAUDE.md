# RXP Optimizer

A WoW addon (Lua) that builds on **RestedXP Guides** (RXP). When the player has skipped guide steps and is missing quests, it automatically skips the steps that can no longer be done. It also shows a box with how many quests have been missed in the current and the next guide module. The user writes in Swedish, but the addon itself (in-game strings, comments, README) is in English.

## Environment

- Client: WoW Classic "Forever"/Anniversary, gametype `camelot`, Interface `16001`. The install is at `E:\wow\World of Warcraft\_forever_\`.
- The repo is linked into the game through a junction: `...\_forever_\Interface\AddOns\RXP_Optimizer` → `E:\Projektmapp\rxp_optimizer`. The folder name must match `RXP_Optimizer.toc`. Changes take effect after a `/reload` in game.
- There is no Lua interpreter on the machine. Check syntax with the Python package `luaparser`:
  1. Install it into a temp directory: `pip install --target <tmp>/luap luaparser`.
  2. Run `PYTHONPATH=<tmp>/luap python -c "from luaparser import ast; ast.parse(open('Core.lua',encoding='utf-8').read())"`.
- Nothing can be run in game from here. Only the user can verify behaviour in game, so state clearly what is untested.

## Files

- `RXP_Optimizer.toc`: `Dependencies: RXPGuides`, `OptionalDeps: Questie`, `SavedVariables: RXPOptimizerDB`.
- `Core.lua`: the logic. It gets RXP's internal addon table, analyses the guide, hooks the step functions and handles the slash commands (`/rxpopt`, alias `/rxpskip`).
- `UI.lua`: the movable box `RXPOptimizerBox` with a tooltip list. Left-click prints the list to chat, right-click opens the settings.
- `Options.lua`: the settings panel. It is built with AceConfig-3.0, which is embedded in RXPGuides and loaded because RXP is a dependency. It shows up in Options → AddOns and as a standalone window (`ns.OpenOptions`, `/rxpopt`).
- The files share state through the addon namespace (`local ADDON, ns = ...`). The main fields are:
  - `ns.RXP`, `ns.db` and `ns.ready`.
  - `ns.Analyze`, `ns.Report`, `ns.PrintReport` and `ns.MarkDirty`.
  - `ns.Refresh` and `ns.ApplyBoxSettings`.
  - `ns.OnLoaded` (defined in UI) and `ns.SetupOptions` (defined in Options), which Core calls on `ADDON_LOADED`.
- Settings live in `RXPOptimizerDB`, with defaults in `ns.defaults`: `enabled`, `prereq`, `verbose`, `box`, `lock`, `scale` and `boxPos`.

## How it works

**Rule 1:** a `.turnin` or `.complete` element is skipped when all three of these hold:
- the quest is not in the quest log,
- it has not been turned in,
- the guide has no `.accept` for it at the same step or later.

The function is `IsQuestLost`. The index of accept steps is built in `GetAcceptMap`.

**Rule 2:** an `.accept` element is skipped when any of these holds. This rule needs Questie (`WhyUnavailable`).
- Its `preQuestSingle`/`preQuestGroup` prerequisites in Questie's data cannot be met. A prerequisite still counts as reachable if it has been turned in, is in the quest log, or is accepted later in the guide.
- A quest in its `exclusiveTo` list has already been taken or turned in.
- It is a breadcrumb whose target quest the player already has.

**Instant quests** (`IsInstantTurnIn`, needs Questie) are quests with no objectives that start and finish at the same NPC or object. They are offered and turned in within one dialog, for example 247 The Hunt Completed, so they never sit in the quest log and guides only have a `.turnin` for them. Their turn-in counts as the pickup:
- `GetAcceptMap` records the turn-in index for these quests.
- The turn-in is checked like an accept (`WhyUnavailable`), not with Rule 1.
- If Questie's data hasn't loaded yet, the result isn't cached, and the accept map is rebuilt at most every 10 seconds.

**Box and chat list** show only quests the player should already have picked up: entries with `pickupAhead == false`, filtered by `KeepMissedEarlier` in `ns.Report`. Chains that won't unlock further ahead are still skipped live, but they aren't counted.

**Hooks:** `RXP.functions.accept`, `.turnin` and `.complete` are replaced with wrappers.
- When `self` is a string, RXP is parsing the guide, and the wrapper passes the call through unchanged.
- When `self` is a table, the wrapper calls the original first and then runs the check.
- The check runs only for active steps, and only once `ns.ready` is set.
- A step is skipped with `RXP.SetElementComplete(self, true)`.

**The `ns.ready` gate** is set 3 seconds after the first `QUEST_LOG_UPDATE` that follows `PLAYER_ENTERING_WORLD`. It is critical. Right after login or reload the quest log can be empty, and without the gate every step would be skipped. A skipped element cannot be restored without a `/reload`.

**The report** (`ns.Report`) works in two passes:
1. It analyses the current guide from the current step onward.
2. It analyses the next guide. That guide is found with `RXP.ResolveNextGuide(guide, guide.next)` and parsed with `RXP:FetchGuide` if needed. RXP does the same thing itself in `QuestLog.lua`.

The next guide gets a `carry` set: quests that will still be picked up in the rest of the current guide. A `lost` set simulates how lost quests cascade through quest chains.

## RXP internals in use

RXP is installed at `E:\wow\World of Warcraft\_forever_\Interface\AddOns\RXPGuides\`. **Never** edit files there, because RXP updates overwrite them. Do everything through hooks in this addon. After an RXP update, check that these internals still exist:

- `LibStub("AceAddon-3.0"):GetAddon("RXPGuides")` returns the addon table. `_G.RXPGuides` is only a small public subtable.
- `functions.lua` defines:
  - `addon.functions.accept`, `.turnin` and `.complete`.
  - `SetElementComplete` and `IsOnQuest`.
  - `IsQuestTurnedIn`, `GetQuestId` and `UpdateItemFrame`.
- `GuideWindow.lua`:
  - `BindActiveStepElement` looks up `addon.functions[tag]` when a step runs. That is why wrappers installed when the file loads take effect.
  - `UpdateStepCompletion` treats a step as done when every element is `completed`, `skip` or `textOnly`.
  - It also has `ReloadStep` and `FetchGuide`.
- `GuideLoader.lua`: `ResolveNextGuide`.
- `RXPGuides.lua`: `GetGuideProgress`, `currentGuide` and `skipPreReq`.
- RXP already has a hidden, unused setting called `skipMissingPreReqs`, and its skip logic is commented out. That gap is why this project exists.

Data shapes:
- **Guide elements:** `tag`, `questId`, `ids` (multi-quest elements, which we leave alone), `textOnly`, `completed`, `skip` and `step`.
- **Steps:** `index`, `active` and `elements`.
- **Guides:** `steps`, `next`, `name`, `mirrorID` and `empty`.

## Questie

- Get the module with `QuestieLoader:ImportModule("QuestieDB")`.
- Query it with `QuestieDB.QueryQuestSingle(id, field)`, using a dot call, never a colon call.
- Fields used:
  - `name`
  - `preQuestSingle`: any one of these quests is enough.
  - `preQuestGroup`: all of these quests are needed. Negative IDs skip the exclusiveTo check.
  - `exclusiveTo`
  - `breadcrumbForQuestId`
- See `QuestieDB.IsDoable` in `AddOns\Questie\Database\QuestieDB.lua` for the full logic.

## Known limitations and possible next steps

- Quests that start automatically, with no `.accept` in the guide, may be skipped wrongly.
- Conditions in the next module, such as XP rate and level, are not evaluated ahead of time, so that analysis is approximate.
- Idea: also skip pure travel steps (`.goto` plus text) once all the quest steps around them are gone.
- Reordering the route by geography was ruled out on purpose. The guide order carries dependencies that are not written in the code, such as XP, flight paths and hearthstone binds.
