# Lord of the House

A medieval kingdom-ruling strategy game for PC, built in **Godot 4.8**, designed for a
living-room TV and a **PS5 DualSense** controller.

Rule a royal capital, steer a scheming court, win provinces by loyalty or by the sword,
and send your Generals into live 3D battles they fight by their own doctrine.

> Status: **Milestone 1 (vertical slice) in development.** See `docs/ARCHITECTURE.md`.

## Windows build (no Godot needed)

**Playing it:** unzip `LordOfTheHouse-win64.zip` anywhere and double-click
`LordOfTheHouse.exe`. The build is unsigned, so Windows SmartScreen will warn the first
time: click **More info → Run anyway**. Pair the DualSense over Bluetooth *before*
launching (see below).

**Re-exporting** (on a machine with Godot 4.8 and its export templates installed):

```
godot --headless --path . --export-release "Windows Desktop" build/LordOfTheHouse.exe
cd build && zip -9 LordOfTheHouse-win64.zip LordOfTheHouse.exe
```

The preset lives in `export_presets.cfg` (x86_64, PCK embedded in the exe, so it is one
file). `tools/`, `tests/`, `docs/` and Markdown files are left out. `build/` is ignored by git.

## Run it from source (Godot editor)

1. Download **Godot 4.8 stable** (standard build, not .NET) from
   <https://godotengine.org/download/windows/> and unzip it anywhere.
2. Clone or download this repository (branch `claude/trusting-lamport-j9hin4` for now).
3. Start Godot, click **Import**, pick this folder's `project.godot`, then **Import & Edit**.
   The first import takes a minute (models, textures, audio).
4. Press **F5** (or the ▶ button, top right) to play. The game opens fullscreen.

Connect the DualSense over Bluetooth before launching (Windows *Settings → Bluetooth*,
hold **PS + Create** until the light bar flashes). Rumble works over Bluetooth.

## Controls

The same glossary is in game under *Options → Settings → Controls*. These tables are
generated from the live input bindings (`godot --headless --path . -s res://ui/dev/controls_markdown.gd`);
`tests/test_ui_controls.gd` fails if they drift.

<!-- controls:begin -->
**Global**

| DualSense | Keyboard | Does |
|---|---|---|
| Left stick | W A S D | Move the cursor, pan the camera |
| Right stick | I J K L | Orbit and tilt the camera |
| R2 / L2 | R / T | Zoom in / out |
| Cross | Enter / Space | Select, confirm |
| Circle | Escape / Backspace | Back, cancel |
| Options | P / F10 | Pause menu: Settings, Save and Load |

**Realm map**

| DualSense | Keyboard | Does |
|---|---|---|
| Cross | Enter / Space | Select a province or host. On your capital: muster a host |
| Square | F | Divide Lands (grant fiefs). On a host: Army Orders |
| Triangle | Tab | Enter your capital (the City) |
| L1 | Q | Jump to your capital |
| R1 | E | Open the Docket |
| L3 | G | Royal Codex: houses, people, allies and enemies |
| R3 | H | Pause or resume time |
| Create / Touchpad | M | Cycle time speed |
| D-pad left / right | Left / Right | Cycle seats and holdings |
| D-pad up | Up | Council |
| D-pad down | Down | Edicts |
| L1 / R1 | Q / E | Dividing lands: previous / next fief |
| Cross | Enter / Space | Dividing lands: mark or unmark a parcel |
| Triangle | Tab | Dividing lands: grant the lordship |

**City**

| DualSense | Keyboard | Does |
|---|---|---|
| Cross | Enter / Space | Inspect a building. In build mode: place it |
| Circle | Escape / Backspace | Deselect. In build mode: leave it |
| Triangle | Tab | Build menu. On a building: Rebuild as... |
| Square | F | On a building: tear it down. In build mode: Grid snap / Free-form |
| L3 | G | Build mode: Grid snap / Free-form |
| L1 / R1 | Q / E | Build mode: rotate the building |
| D-pad left / right | Left / Right | Build mode: previous / next building |
| D-pad up | Up | Edicts |
| D-pad left | Left | Council |
| D-pad right | Right | Docket |
| Create / Touchpad | M | Back to the realm map |

**Court / Hall**

| DualSense | Keyboard | Does |
|---|---|---|
| Cross | Enter / Space | Continue. At judgement: pronounce |
| D-pad | Arrow keys | Weigh the judgements |
| Triangle | Tab | Skip to judgement |
| Circle | Escape / Backspace | Leave the hall |

**Battle**

| DualSense | Keyboard | Does |
|---|---|---|
| Cross | Enter / Space | Begin the fight. During it: speed 1x / 2x |
| L1 / R1 | Q / E | Cycle your regiments |
| Triangle | Tab | Follow your General |
| Square | F | Auto-camera |
| Create / Touchpad | M | Hold: show the battle legend |
| Options | P / F10 | Pause |

**Menus**

| DualSense | Keyboard | Does |
|---|---|---|
| D-pad | Arrow keys | Move between choices |
| Cross | Enter / Space  or  Left click | Choose |
| Circle | Escape / Backspace | Back, close |
| L1 / R1 | Q / E | Switch tabs |
| Triangle | Tab | Name entry: Randomize |
| Options | P / F10 | Name entry: Done |
<!-- controls:end -->

Leaving the City or a Battle always restores the exact time speed you had set
(paused stays paused).

## Settings worth knowing

*Options → Settings*: Master / Music / SFX volume, rumble on/off and strength, text size,
and **Frame rate** (Match display, 60, 120, 144, 165, 240; VSync on). A 60 Hz TV shows at most 60 FPS;
120 needs a 120 Hz TV over HDMI 2.1.

## Tutorial

**Play the Tutorial** on the main menu (you are also asked once, before your first new
campaign). Your Steward and council walk you through eleven short chapters in a safe practice
realm: the map, time, building your capital, edicts, the council, the Docket and the Hall,
the Codex and spies, mustering a host, a guided battle, granting a fief, and how to win and
lose. Each step tells you the button (and keyboard key) and waits for you to do it. Press
**Options → Tutorial: Skip / Chapters / Leave** to skip a step, jump to a chapter or stop.
Progress is kept, so you can resume a chapter later.

## Playtest checklist (Milestone 1)

1. **New campaign:** name your house with the letter wheel (or Randomize), pick a sigil
   and four boons.
2. **Realm:** pan and zoom the map; press **L3** for the Codex (houses you don't know well
   stay hidden until you spy on them); set speed with **Create**, pause with **R3**.
3. **Docket (R1):** hear a petition in the Hall, read the whispers and the crowd, judge it.
4. **City (△ on the capital):** build a few homes and a farm; watch lanes form to the
   street and wear in. Rebuild a hovel as a cottage. Go back with **Create**: the realm
   speed you had is restored exactly.
5. **Lordship:** on your land press **□ Divide Lands**, mark connected parcels, **△** to
   grant them to a lord. Over months his castle rises; approve, rename or refuse its name.
6. **War:** press **✕** on the capital to muster a host, pick a destination (it takes days),
   and fight the battle when it arrives. Your General fights by his doctrine; you watch,
   follow him (△) and steer the camera.
7. **Save / Load** from the Options menu; an autosave is made before every battle.

Things to report back: frame rate on your TV, any text too small from the couch, anything
that looks toy-like, stiff or wrong, and anything that felt confusing with the controller.

## Developer checks

```
tools/check.sh      # headless import + compile every script + load every scene + run all tests
```

Needs `godot` (4.8) on PATH. Must end with `CHECK: OK`.

## Credits

All third-party art, audio and fonts are free and permissively licensed. See `CREDITS.md`.
