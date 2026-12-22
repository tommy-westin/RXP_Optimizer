# RXP Optimizer

An add-on for [RestedXP Guides](https://www.curseforge.com/wow/addons/rxp-guides) that adapts the guide when you have skipped steps and are missing quests.

## Features

- **Skips steps automatically** for quests you don't have and won't get later in the guide:
  - `.turnin` / `.complete`: the quest is not in your log, not turned in, and the guide doesn't accept it later.
  - `.accept` (requires Questie): the quest is skipped if any of these is true:
    - its prerequisites can no longer be met,
    - a quest that excludes it is already taken,
    - it is a breadcrumb to a quest you already have.

    Whole quest chains drop out when you missed the first part.
- **A box showing missed quests** for the current module and the next one (`#next` in the guide).
  - Hover to see the list.
  - Left-click to print the list to chat.
  - Right-click to open the settings.
  - Drag to move the box.
- **Settings panel:** open it with `/rxpopt`, by right-clicking the box, or under Options → AddOns → RXP Optimizer.

The add-on doesn't change any RXPGuides files. It hooks in through `LibStub("AceAddon-3.0"):GetAddon("RXPGuides")` and wraps `functions.accept`, `functions.turnin` and `functions.complete`, so it keeps working when RXP updates.

## Installation

1. Requires **RestedXP Guides**. **Questie** is optional but recommended, because without it quest chains can't be predicted.
2. Copy this folder into `World of Warcraft\<client>\Interface\AddOns\`. **The folder must be named `RXP_Optimizer`** so it matches the `.toc` file. A GitHub zip unpacks as `rxp_optimizer-main`, so rename it.
3. Restart the game, or log out to the character select screen and back in.

For development, link the repo into the AddOns folder with a junction instead:

```powershell
cmd /c mklink /J "E:\wow\World of Warcraft\_forever_\Interface\AddOns\RXP_Optimizer" "E:\Projektmapp\rxp_optimizer"
```

## Commands

| Command | Action |
|---|---|
| `/rxpopt` | Open the settings (alias `/rxpskip`) |
| `/rxpopt on` / `off` | Turn automatic skipping on or off |
| `/rxpopt scan` | Print the list of missed quests to chat |
| `/rxpopt box on` / `off` / `reset` | Show or hide the box, or reset its position |
| `/rxpopt prereq on` / `off` | Turn the chain/prerequisite rule (Questie) on or off |
| `/rxpopt verbose on` / `off` | Turn the chat message for each skipped step on or off |

## Known limitations

- Quests that start automatically, with no `.accept` in the guide, may be skipped wrongly.
- The chain rule relies on Questie's prerequisite data. Errors in that data can cause accept steps to be skipped when they shouldn't be.
- The analysis of the next module is approximate, because conditions such as XP rate and level aren't evaluated ahead of time.
- A skipped step stays completed until you `/reload`. You can always scroll back in the guide.
