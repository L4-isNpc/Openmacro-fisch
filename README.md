# OpenMacro Fisch — Delta Android Edition (unofficial port)

An unofficial, community Luau adaptation of **OpenMacro XTernal v0.2.63** (AutoHotkey v2, by Misery @anorexc, maintained by Shinkting @Invermatic1) for Roblox **Fisch** on **Delta (Android)**. One self-contained script: `OpenMacro_Fisch_Delta.lua`. It adds **Auto Harpoon** and **Auto Spear**, which the original does not have.

> **Read this first**
> - **Untested in the real game.** The script has never been run inside Delta or Roblox. It was syntax-checked and run against a mock of the Roblox API (54 checks pass). See `FEATURE_MATRIX.md` for honest per-feature status. Expect to tune settings and fix GUI paths on your device.
> - **Ban risk.** Using any executor violates the Roblox Terms of Use. Your account may be actioned. There is no anti-cheat bypass in this project. Use at your own risk, preferably on an alt account.
> - **Not official.** Not affiliated with or endorsed by OpenMacro, Fisch or Roblox. Licensed AGPL-3.0-only (see `LICENSE`, `NOTICE`, `ATTRIBUTION.md`).
> - **No telemetry.** The only network call is the optional Discord webhook URL you enter yourself (off by default).

## How it differs from the Windows original
The original reads Roblox process memory. That is impossible in a client script, so this port reads the game's own `Instance` tree (`PlayerGui.reel`, `HumanoidRootPart.power`, `ReplicatedStorage.world`, ...) and sends input through `VirtualInputManager`. Hardware-ID telemetry, YouTube auto-keystrokes, the silent updater, memory reading and keyboard hotkeys were **not** ported.

## Install / run (Delta Android)
Delta's exact file locations and API list are not documented anywhere I could verify, so treat this as the usual route:
1. Open Fisch, open Delta, paste the entire contents of `OpenMacro_Fisch_Delta.lua` into the script editor, then Execute.
2. Or put the file in Delta's workspace folder and run `loadstring(readfile("OpenMacro_Fisch_Delta.lua"))()`.
3. A draggable panel appears. Open **Settings > Compatibility report** first and see which capabilities your Delta build provides.
4. Run **Settings > Test hold** and **Test tap** to confirm input works, then equip your rod and press **Start** on the Dashboard.

## Panel overview
Tabs: **Dashboard** (start/pause/stop, status, log) · **Fishing** (cast, shake, PID, Lullaby) · **Appraise** · **Totems** · **Recharge** · **Harpoon** · **Spear** · **Statistics** (+ webhook) · **Settings** (theme, profiles, import/export, device/input, self-test, UI scanner, compatibility, About/credits).
Red **STOP** is always visible (also on the minimised pill). It stops fishing, releases inputs and switches Auto Harpoon/Spear off.

## Features (status: see FEATURE_MATRIX.md)
Auto fishing with rod controllers (Fishing, Bellona, Pinion, Requiem, Tranquility, Lullaby, Stellarwave, Dreambreaker), task queue, Auto Appraise, Auto Totem (Aurora workflow), Sovereign Recharge, Auto Harpoon, Auto Spear, profiles, import/export, statistics, Discord webhook, themes.

How tools share input: whichever tool is equipped owns it. If an *enabled* harpoon or spear is equipped, fishing pauses ("YIELD") and resumes when you re-equip the rod. Totem / Recharge run between casts only.

## Auto Harpoon / Auto Spear (experimental)
Both are heuristic and every key value is a setting. See `RESEARCH_NOTES.md`.
- **Harpoon:** finds targets (default: instances with an enabled `Highlight`, or a name list), checks range against the gun (per-gun table from a community guide, overridable), aims the camera, fires, then looks for on-screen "PULL" buttons and clicks them.
- **Spear:** community sources disagree on the mechanic and give no range/cooldown. The bot pokes the nearest target, treats any *new* GUI that appears as the minigame, clicks while it is up, and waits for it to close. Range and cooldown are **assumed** defaults.

## Documentation
`CONFIGURATION.md` settings & persistence · `TROUBLESHOOTING.md` · `FEATURE_MATRIX.md` · `CHANGELOG.md` · `PROJECT_HANDOFF.md` · `RESEARCH_NOTES.md` · `ATTRIBUTION.md`.

## Development
`./build.sh` concatenates `src/p1..p8` into the single script and syntax-checks it. `./tests/run_tests.sh` runs the mock-environment tests (needs `liblua5.4.so.0`; uses `luarun.py`). Code is kept to the Luau/Lua 5.4 common subset.

## Source (AGPL)
This single `.lua` file is the complete corresponding source of the derivative. Modified versions that you distribute or run as a network service must remain AGPL-3.0-only with attribution preserved.
