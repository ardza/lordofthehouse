# Lord of the House — Technical Architecture (Milestone 1)

Engine: **Godot 4.8 stable**, Forward+ renderer, GDScript with **strict static typing**
(`untyped_declaration` is an *error* in project settings). Native Windows PC target.
Input target: **PS5 DualSense only** on a TV. Keyboard is a fallback, mouse is optional.

## 1. Layers

```
 data/*.json  ──►  Data (autoload, read-only defs)
                       │
                       ▼
 sim/*.gd  ◄────  Game (autoload facade, the only mutable campaign state)
 (pure logic,          │  emits
  RefCounted)          ▼
                   EventBus (signals only)
                       │  listens
          ┌────────────┼──────────────┬──────────────┐
          ▼            ▼              ▼              ▼
   scenes/realm   scenes/city   scenes/battle     ui/ (Overlays)
          └────── SceneRouter + RealmClock + SaveSystem + AudioDirector + Haptics
```

Rules:
- **Presentation never writes simulation state directly**. It calls `Game.*` methods
  (see `autoload/game.gd` for the exact contract) and redraws on `EventBus` signals.
- **Battle is a sandbox**: it receives a `setup` Dictionary and returns a `result`
  Dictionary via `EventBus.battle_finished`. It never touches `Game` during the fight.
- **Simulation is headless-testable**: `sim/` code has no Node/3D dependencies.
- All campaign state round-trips through `Game.to_save_dict()` / `from_save_dict()`.

## 2. Autoloads (load order)

| Autoload | Owner | Purpose |
|---|---|---|
| `InputSetup` | core | Registers every input action (DualSense + KB fallback). `InputSetup.move_vector()`, `cam_vector()`, `zoom_axis()` |
| `EventBus` | core | Global signals (`autoload/event_bus.gd`) |
| `Settings` | core | Volumes, rumble, UI scale, tutorial flags → `user://settings.cfg`. Creates audio buses Music/SFX/UI/Ambience |
| `Data` | sim | Loads `data/*.json` |
| `Game` | sim | Simulation facade (**contract in `autoload/game.gd`**) |
| `RealmClock` | core | Pause/1x/2x/4x + **strict pause-state memory** (`suspend()` / `resume()`) |
| `SaveSystem` | sim | Versioned JSON saves, 3 slots + auto |
| `AudioDirector` | audio | Music, ambience, UI clicks, positional SFX |
| `Haptics` | core | `Haptics.pulse(&"snap" / &"decree" / &"horn" / &"clash" / &"rout")` |
| `Overlays` | ui | Modal screens + toasts + tutorial hints, focus restore |
| `SceneRouter` | core | Scene changes; parks the Realm while in City/Battle |

## 3. Input actions (DualSense)

| Action | DualSense | Keyboard | Typical use |
|---|---|---|---|
| `confirm` / `ui_accept` | Cross | Enter/Space | Select, place building |
| `back` / `ui_cancel` | Circle | Esc | Close, cancel placement |
| `action_square` | Square | F | Build: toggle Grid Snap ↔ Free-form |
| `stick_l3` | L3 | G | Also toggles Snap |
| `action_triangle` | Triangle | Tab | Context: Council / info |
| `tab_prev` / `tab_next` | L1 / R1 | Q / E | Switch tabs; rotate building in build mode |
| `zoom_in` / `zoom_out` | R2 / L2 | R / T | Camera zoom |
| `move_*` | Left stick | WASD | Cursor / camera pan |
| `cam_*` | Right stick | IJKL | Orbit / pitch |
| `menu` | Options | P | Pause menu |
| `map` | Create / Touchpad | M | Realm: cycle speed. City/Battle: back to realm |
| `dpad_*`, `ui_*` | D-pad | Arrows | Menu navigation, speed (Realm: D-pad L/R) |

**Focus rules**: every screen calls `grab_focus()` on a sensible default when shown;
every focusable Control has explicit `focus_neighbor_*` (or lives in a Box/Grid where
Godot resolves neighbours deterministically); closing an overlay restores focus to the
control that opened it. No screen may ever leave the player with nothing focused.

## 4. TV readability

- Baseline 1080p. Body text **≥ 28 px**, buttons 32 px, headings 44–64 px.
- Fonts: *Cinzel Bold* (headings), *Alegreya Sans Medium/ExtraBold* (body) — OFL.
- High contrast: parchment/ivory text on dark translucent panels, 2 px gold focus ring.
- Dialogue ≤ 3 short lines per beat. No tables wider than 4 columns.

## 5. Scene flow

```
main_menu ──► campaign_start ──► realm ◄──► city (RealmClock.suspend/resume)
    ▲               (name, sigil,      │
    │                boon, funds)      └──► battle (autosave, suspend) ──► realm/city (resume)
    └── game_over overlay
```

`SceneRouter.goto(&"realm")`, `SceneRouter.enter_city()`, `SceneRouter.exit_city()`,
`EventBus.battle_requested.emit(setup)` → battle; battle ends with
`EventBus.battle_finished.emit(result)`.

## 6. Battle contract

`setup` (built by `Game.make_battle_setup()`):
```gdscript
{
  "id": "battle_<day>",
  "location_name": "Greyford Crossing",
  "province_id": "iron_highlands",
  "terrain_seed": 1234,
  "player_attacking": true,
  "player": {
    "house_name": "House Varn", "colors": {"primary": Color, "secondary": Color},
    "general": {"id": "gen_aldric", "name": "Ser Aldric Thorne", "doctrine": "ridge_holder", "skill": 0.7},
    "army": [{"troop_id": "men_at_arms", "count": 24}, {"troop_id": "archers", "count": 16}, ...]
  },
  "enemy": { same shape }
}
```
`result`:
```gdscript
{
  "battle_id": "...", "province_id": "...",
  "winner": "player" | "enemy",
  "player_losses": {"men_at_arms": 7, ...}, "enemy_losses": {...},
  "player_general_fell": false, "enemy_general_fell": true,
  "summary_lines": ["The ridge held.", "Their left broke at the ford."]
}
```

General doctrines live in `data/doctrines.json`; troop types in `data/troops.json`.

## 7. Data files (`data/*.json`)

Each list file is `{"items": [ {...,"id": "..."} ]}`. Owned by the Simulation agent:
`houses.json, boons.json, sigils.json, buildings.json, edicts.json, characters.json,
traits.json, doctrines.json, troops.json, petitions.json, provinces.json, factions.json,
names.json (doc), tutorial.json (hint_id → {title, lines})`.

Building defs must include: `id, name, desc, cost{}, model` (res:// path of a glTF/scene),
`footprint` (metres, Vector2 as [x,z]), `upkeep{}`, `produces{}` (per month), `workers`,
`housing`, `fun`, `order`, `unique` (bool), `snap` (grid cell size multiple).

## 8. Folder structure & ownership

```
autoload/        core singletons (contracts are final)
data/            JSON game data                                   [sim]
sim/             pure simulation logic (RefCounted classes)       [sim]
ui/              theme, widgets, overlays, HUD, menus             [ui]
  theme/         game_theme.tres + builder script
  widgets/       BigButton, LetterWheel, ResourceBar, Toast, HintPopup...
  overlays/      council, throne_room, edicts, province, pause, settings, save_load, game_over
scenes/
  main_menu/     [ui]
  campaign_start/[ui]
  realm/         realm map 3D scene                                [realm]
  city/          capital city builder 3D scene                     [city]
  battle/        live general-led battle                           [battle]
  shared/        shared 3D helpers: environment presets, banner material, character visual  [assets]
assets/          third-party art (see CREDITS.md)                  [assets]
audio/           music, ambience, sfx (+ generator scripts)        [audio]
tests/           headless tests: test_*.gd (RefCounted, func run(tree) -> Array[String])
tools/           smoke_test.gd, check.sh, dev renderers
docs/            this file
```

## 9. Quality gates

- `tools/check.sh` must print `CHECK: OK` (imports project, compiles every script,
  instantiates every scene, runs every `tests/test_*.gd`).
- No `print()` spam in shipped code paths; use `push_warning` for real problems.
- No untyped declarations. No `get_node("../../..")` chains across scenes — use
  `%UniqueName` inside a scene and EventBus/Game across scenes.
