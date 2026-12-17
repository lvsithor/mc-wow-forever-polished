<p align="center">
  <img src="MC.png" alt="MC - WoW Forever Polished" width="128">
</p>

<h1 align="center">MC - WoW Forever Polished</h1>

<p align="center">
  A quality-of-life polish addon for <strong>World of Warcraft Forever 1.60.1</strong>.
  Version <strong>1.0.0</strong> · Interface <strong>16001</strong> · No dependencies.
</p>

## About

**MC - WoW Forever Polished** polishes the native interface without replacing it.
It only changes what the client already draws — alpha, colour, font, size,
anchors and quest-title text — and never creates gameplay frames, rewrites the
combat layout or alters quest data.

Design principles:

- **No taint** — protected frames and APIs are only touched through `hooksecurefunc`.
- **No FPS drops** — no per-tick UI sweeps; refreshes are request-driven and coalesced.
- **Exact restore** — changed values are recorded and restored when an option is turned off.
- **Single file** — one Lua file, no XML, no libraries and no external dependencies.

## Features

### Darkness and Colors

Darkens native window and tooltip borders, tints action-bar buttons with your
class colour and colours bag numbers and action-bar keybinds in WoW yellow.
Covers the Looking For Group window and Bagnator windows.

- Border darkness slider (0–100, default **35**)
- Window borders, tooltip borders and class-coloured action buttons
- WoW-yellow bag-bar numbers and action-bar keybinds, with a shared number size

### Nameplates

Keeps nameplates readable and focused:

- Full plates only for your target, units in combat and units related to active quests; other enemy plates show only their name
- Friendly NPCs show only their name (green) with their speciality underneath
- Configurable name size, applied to all name-only modes
- Respects the game's **NPC Names**, Friendly Player Nameplates and pet name rules

### Quests

Marks quests in the quest window with the game's own icons:

- **PvP** — crossed swords
- **Raid** — raid icon, locked to green
- **Group / Elite** — Heroic skull, including the complete Forever Elite list
- **Breadcrumb warnings** — on the destination offer and turn-in, when [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) is installed

### Advanced Settings

Exposes client graphics settings that the default options page does not:

| Setting | CVar | Range / values |
|---|---|---|
| Improve Image Sharpness | `ResampleAlwaysSharpen` | on / off |
| Grass and Ground Clutter Density | `groundEffectDensity` | 16–256 (step 16) |
| Extend the Draw Distance | `graphicsViewDistance` | 0–9 |
| Adjust Small Object Visibility | `lodObjectCullSize` | on / off |
| Delay Distant Object Fading | `lodObjectFadeScale` | 0–200 (step 10) |
| Shadow Texture | `shadowTextureSize` | 1024–4096 (step 1024) |

Turning the module off resets its CVars to the client defaults. Values are never
written while in combat.

### Unit Frames

Per-text controls for **Name**, **Health** and **Resource** on Player, Pet,
Target, Focus, Party, Target of Target, Target of Focus, Boss and Arena frames:

- Size, horizontal/left and right insets, vertical inset and text decoration
- **Reset to Blizzard** and **Reset to Preset** per unit
- **Pet Happiness Name** — colours the pet name by happiness state

### Options

All settings live in the native **Settings** page under **MC - WoW Forever
Polished**, with a canvas fallback. Every option has a sensible default, and the
client's **Defaults** button works as expected.

## Installation

1. Download or clone this repository.
2. Place the addon folder at `Interface/AddOns/MC/` — the folder **must** be named `MC`.
3. Make sure `MC.toc`, `MC.lua` and `MC.png` sit directly inside that folder.
4. Restart the game or run `/reload`.

The release consists of three files: `MC.lua`, `MC.toc` and `MC.png`. The
documentation files are not loaded by the game.

## Usage

Open the options with `/mc`, or find **MC - WoW Forever Polished** in the game's
Settings menu. Slash command aliases: `/mcwfp` and `/mcforever`.

| Command | Effect |
|---|---|
| `/mc` | Open the options |
| `/mc borders <0-100>` | Set border darkness |
| `/mc on` / `off` / `toggle` | Enable or disable window borders |
| `/mc tooltips on/off` | Toggle tooltip borders |
| `/mc classcolor on/off` | Toggle class colour on action buttons |
| `/mc yellowbags on/off` | Toggle yellow bag numbers |
| `/mc uf on/off` | Toggle the Unit Frames module |
| `/mc reset` | Reset Unit Frames, Nameplates, Darkness and Advanced Settings |

## Requirements

- **World of Warcraft Forever 1.60.1** (Interface `16001`)
- **AllTheThings** — optional; required only for quest breadcrumb warnings

## Documentation

See [MC.md](MC.md) for the complete documentation: module behaviour, options,
design rationale, code map, safety rules and validation notes.

## Repository structure

| Path | Purpose |
|---|---|
| `MC.lua` | Complete addon source |
| `MC.toc` | Addon metadata and load list |
| `MC.png` | Addon icon |
| `MC.md` | Full handoff documentation |
| `README.md` | Repository overview |

## SavedVariables

Settings are stored account-wide in `MCWoWForeverPolishedDB`. Deleting this
SavedVariables entry resets the addon to its defaults.
