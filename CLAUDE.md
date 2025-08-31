# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Always check the referenced vanilla Lua files in (C:\Users\Josh\AppData\Roaming\Axolot Games\Scrap Mechanic\User\User_76561198307941163\Mods\RPG Survival\Reference Vanilla survival files) before coding.
 If overriding, you must:

Use the exact same class and method name as vanilla (e.g., Haybot:server_onDestroy, Player:server_onCreate).

Match the full signature (same params/order) and return values.

Place overrides after dofile("$SURVIVAL_DATA/...") so they take effect.

Call base behavior when needed via self.super.method(self, ...), or intentionally omit it to fully replace.

If monkey-patching, save the original and wrap it:
local _fn = Class.method
function Class:method(...)
  _fn(self, ...) -- optional
  -- new logic
end

If creating new functionality, use new, unique names (e.g., rpg_showStats()); the engine won’t call new names automatically—wire them in from an existing callback or event.

Respect server_/client_ split (game logic on server, UI on client).

Don’t mix strategies for the same class (either extend/patch or full copy/override).

Keep class names consistent (e.g., Haybot, Totebot) when overriding unit methods.

Add clear print banners (e.g., [RPG]) to verify the override is running.

## Project Overview

This is a **Scrap Mechanic RPG Survival mod** that adds RPG mechanics to the base survival game. The mod implements:

- Level system with EXP gain from enemy kills
- Four stats: Strength, Vitality, Dexterity, Mechanic
- Passive skill unlocks at stat milestones (10, 20, 35 points)
- Multiplayer compatibility with shared progression
- Custom HUD with EXP bar and stat management GUI

## Architecture

### Core Structure
- **Scripts/Game.lua**: Main game script that extends `SurvivalGame`
- **Scripts/Player.lua**: Player script that extends `SurvivalPlayer`
- **config.json**: Mod configuration defining script entry points

### Database System
The mod uses Scrap Mechanic's database system with multiple categories:
- **Objects/Database/ShapeSets/**: Custom parts and blocks
- **Tools/Database/ToolSets/**: Custom tools and weapons
- **Characters/Database/CharacterSets/**: NPCs and character definitions
- **Harvestables/Database/HarvestableSets/**: Resource nodes
- **Effects/Database/EffectSets/**: Visual and audio effects
- **ScriptableObjects/ScriptableObjectSets/**: Logic objects

### Localization
- **Gui/Language/English/**: English text files
  - `inventoryDescriptions.json`: Item descriptions
  - `LogEntryDescriptions.json`: Log entry text

## Scrap Mechanic Lua API

### Development Setup
- Start game with `-dev` launch option for debug console and hot-reload
- Use `print()` to output to debug console
- Lua version: 5.1

### Script Structure
- **Server**: Runs on host, handles game logic and world simulation
- **Client**: Runs on each player's machine, handles UI and input
- Scripts inherit from base classes (`SurvivalGame`, `SurvivalPlayer`)

### Key Callbacks
- `server_onCreate()`: Server initialization
- `client_onCreate()`: Client initialization
- `server_onFixedUpdate()`: Server tick (physics)
- `client_onFixedUpdate()`: Client tick (rendering)

## Stat System Design

### Stats and Effects
- **Strength**: Melee damage, jump height (10), tumble speed (20), knockback (35)
- **Vitality**: Max HP, health regen +5% (10), food healing (20), regen +10% (35)  
- **Dexterity**: Melee speed, movement +5% (10), refine speed +20% (20), movement +10% (35)
- **Mechanic**: Weapon fire rate, crafting cost -10% (10), harvesting +20% (20), instant craft (35)

### Progression
- Level cap: 20
- 5 stat points per level
- Passive skills unlock at 10, 20, and 35 stat points

## File Conventions

- All database files are JSON format with `.db` extensions for main databases
- Example files are provided as templates in each category
- Lua scripts follow object-oriented class pattern
- Content paths use `$CONTENT_DATA` for mod-relative references
- Survival data paths use `$SURVIVAL_DATA` for base game references