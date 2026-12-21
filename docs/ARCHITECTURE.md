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

## Game API additions

Owned by Simulation. The contract methods in `autoload/game.gd` are unchanged; these are extras.
Logic lives in `sim/` (`SimCampaign` state hub + `SimSetup`, `SimEconomy`, `SimCourt`,
`SimPetitions`, `SimRealm`, `SimWar`, `SimTime`, `SimSave`, `SimDefs`). Signals are queued by
the sim and flushed to `EventBus` by `Game` after every call.

| Method | Returns / notes |
|---|---|
| `can_place_building(def_id, pos, rot_y=0)` | `{ok, reason}`: same checks as `place_building` (unique, radius, overlap, cost). Use to tint the ghost. |
| `get_army()` | `[{troop_id, name, role, count, model}]` raised troops (counts are individual soldiers). |
| `get_recruit_options()` | `[{troop_id, name, cost{gold,iron,manpower}, cost_text, unlocked, reason}]` with discounts applied. |
| `recruit(troop_id, count)` / `dismiss_troops(troop_id, count)` | `{ok, message}`. Recruits leave the workforce (production drops); dismissed men return to it. |
| `set_field_general(char_id)` / `get_field_general()` | Who leads the next battle (`""` = Marshal, else any free general, else the ruler). |
| `get_capitals()` | `{"player": {id:"capital", name, map_pos:Vector2}, "rival": {id:"rival_capital", name, map_pos, defeated}}` |
| `province_action("rival_capital", &"attack")` | Besiege Blackmere (needs 40 soldiers). Winning = `is_victory()`. |
| `get_crisis()` | `{id, name, lines, active, days_left}` of the randomised opening crisis. |
| `get_log()` | Last 40 notifications `[{day, text, kind}]`. |
| `is_victory()` | True once the rival capital has fallen (campaign continues). |
| `quick_resolve_battle(setup)` | Auto-resolve: returns a §6 `result` (not applied). Useful for an "auto-resolve" button. |
| `clear_campaign()` | Drops the current campaign (main menu). |
| `battle_requests_enabled` (var) | Tests set `false`: no `battle_requested` emitted; rival attacks auto-resolve; the setup is kept in `last_battle_setup`. |
| `sim()` | The `SimCampaign` (tests only). |

`SaveSystem` additions: `restore(slot)` (load without changing scene), `read_slot(slot)`, `save_dir` (tests redirect it), `last_autosave_reason`.

**Extra keys in contract dictionaries** (additive, safe to ignore):
- Battle `setup`: `"kind"` (`"province"|"capital"|"rival_capital"`), `"modifiers"` (`"walls"`, `"no_walls"`, `"garrison"`, `"traitor_gates"`), `"traitor_gates": bool` (a traitor opened a postern; show it), and per side `"troop_models": {troop_id: CharacterVisual model id}` (rival levies/men-at-arms use `"barbarian"`). Each side holds 40–80 soldiers; small armies are padded with `levy_spear` militia, big ones are trimmed.
- Battle `result`: losses are per `troop_id` in soldiers. Pass `province_id` back unchanged (`"capital"` / `"rival_capital"` too).
- Character view: `side` (`"player"|"rival"`), `trait_names`, `has_secret`, `ambition_text` (only once the secret is known), `plotting` (a known active plot), `bio`, `titles`, `friends`, `rivals`, `ransom_value`. `portrait` is a CharacterVisual model id (`knight`, `rogue`, `rogue_hooded`, `mage`, `barbarian`). Roles also include `"rival_lord"`.
- Province view: `lore`, `benefits_text`, `warden_name`, `protected`, `bandits`, `loyal` (pays you tariffs), `status_text`.
- Petition view: `major` (autosaves before resolving).
- `get_population()` also has `jobs` and `manpower`. `get_rival()` also has `aggression`, `claimant_name`, `lore`, `sigil`, `seat`, `defeated`.

**Data notes for other engineers**: building `model` paths contain `{color}` (blue/red/green/yellow); also `model_scale` (3.0), optional `model_variants` and `decor` (house, farm), `removable: false` on the keep. `data/crises.json` lists the opening crises. Tutorial hints emitted by the sim: `first_realm` (new campaign), `throne_room` (first petition), `province_loyalty`, `council`, `edicts` (months 1–3), `dispatch_general` (first battle setup). Scenes emit `first_city`, `build_snap`, `battle_camera` themselves.

**Time**: `Game.advance_days()` emits `day_passed` each day and `month_passed` every 30 days. Seasons are 90 days; a year is 360.

### Royal Codex and intel (Simulation)

`Game.get_codex()` builds the glossary on demand (no signal; re-read on open):
`{"houses": [...], "people": [...], "provinces": [...], "lore": [...]}`.
- **house**: `id, name, seat, sigil{emblem, primary: Color, secondary: Color}, lore[<=3], active, distant, claimant, head_id, people[char ids], provinces[ids], stance_to_player ("self"|"ally"|"friendly"|"neutral"|"wary"|"hostile"|"at_war"), stance_text, relations[{house_id, stance, text}], strength_text, intel, intel_text, spy`.
- **person**: `id, name, title, house_id, role, status, portrait, traits[names], loyalty_text, loyalty (-1 if hidden), liege (char or house id), ambition_text, relations[{char_id, kind, text}], known_secret_text, notes[<=2], intel, intel_text`.
- **province**: `id, name, owner, loyalty, rival_loyalty, specialty_text, warden_name, lore`. **lore**: `id, title, lines[<=3], known` (unknown entries have the title "An Untold Tale" and no lines).

Intel levels (per house, and per person = max(house, personal)): 0 Unknown (name/title/public notes), 1 Rumoured ("Rumoured: Cruel?" for up to 2 traits, kin/spouse/sworn only), 2 Known (traits, loyalty band, ambition band, non-secret relations, house-to-house relations), 3 Well known (exact loyalty, secret relations such as lovers, uncovered secrets). Your court and anyone in your dungeon are always 3. Stance to the player is always shown; house-to-house relations below 2 come back as `stance: "unknown"`. Non-public people (e.g. Brother Corvin) are not listed until intel 2. `get_character()` applies the same masking to foreigners (`loyalty`/`ambition`/`skill` = -1, empty traits/secret).

Sources: envoys and friendly or allied houses raise intel to 2; province envoys, trade and gifts add a little; a planted spy adds +1 about every 3 months, up to 3, and can uncover secrets. Spies can be unmasked. Intel decays slowly to the house's base level without sources.
- `Game.get_intel_actions(house_id)` -> `[{action, label, cost_text, enabled, reason}]`
- `Game.intel_action(house_id, action)` -> `{ok, message}`; `&"plant_spy"` (80 gold, chance from Spymaster skill; failure is a diplomatic incident, sometimes your agent is captured), `&"recall_spy"`, `&"send_envoy"` (30 gold, 60-day cooldown, warms distant houses / calms Morcant; not allowed at war).
Data: `data/lore.json` (legends), `houses.json` (`head_id`, `base_intel`, `attitude`, `interest_province`, `relations`, `strength_text`), and character fields `house`, `public`, `public_note`, `relations[{char_id, kind, text, secret}]`, `secret{text, severity}` for foreigners.

### The Docket & the Hall (Simulation)
Petitions no longer arrive one at a time. Sealed letters land on a **docket** (max 5, one every ~12–22 days, echoes favoured); each has an urgency and a deadline. State: `s["court"]`.
- `get_docket() -> Array[Dictionary]`: `{id ("d7"), petition_id, title, from, seal ("faction:x"/"house:y"), seal_name, urgency (low|normal|urgent), days_left, summary, status (new|heard|ignored), major, echo, portrait}`.
- `docket_action(item_id, &"hear"|&"delegate"|&"ignore", char_id="") -> {ok, message, effects_text?}`. Delegate needs a seated free councillor; a loyal one picks the realm's best verdict (scaled by skill), an ambitious/disloyal one or one with a data `motive` bends it (greedy ones skim gold). The spymaster may later expose a bent ruling (notify + chronicle; the delegate becomes justly arrestable). Ignored letters **rot** at the deadline: rot effects, flags, `petition_resolved(id, -1)`.
- `get_hearing(item_id) -> {id, petition_id, title, petitioner{name, portrait, house}, lines (<=3), verdicts[{label, hint}], whispers[{char_id, name, seat, advice, backs_verdict, motive_text}], crowd{faction: lean -1..1 (+ = first verdict)}, crowd_wants{faction: verdict index or -1}, gambits[{id, label, hint, cost_text, enabled, reason}], major, wit, urgency, days_left}`. `motive_text` is only filled when your intel reveals why a councillor argues as they do.
- `resolve_hearing(item_id, choice) -> {message (<=3 lines), effects_text, verdict?, duel?}`; `choice` is a verdict index or a **gambit** id: `trial_by_combat` (duel: `{crown_champion, petitioner_champion, winner "crown"|"petitioner"}`), `ask_the_crowd`, `consult_the_omens`, `split_the_difference`, `royal_jest` (1 Royal Wit each) and `defer` (+30 days, -3 Order, once, free). Major petitions autosave first.
- `get_wit() -> float` (Royal Wit 0..3, +1 every 45 days). `get_chronicle() -> [{day, date, text}]` (memorable rulings and deeds, newest last).
- Old API still works: `has_pending_petition()`, `get_pending_petition()` (first non-ignored letter, `id` = docket id, `choices` = verdicts), `resolve_petition(id, i)`. `petition_arrived(id)` / `petition_resolved(id, choice)` now carry docket ids.
- Verdicts set flags; **echo** petitions (`requires.flags/any_flags`) come back later because of them.

### Earned names (Simulation)
Each ruler earns exactly **one** permanent epithet. A reputation ledger (`s["epithets"]`) counts deeds everywhere (rulings, executions, pardons, battles, famines, spies, buildings, edicts...). No name before 12 months; usually 15–30; forced by month 30. A defining deed (siege survived, Blackmere taken, claimant or kin executed, 3-to-1 victory, a great famine) names you at once. Per-campaign random weights keep play-throughs different.
- `get_epithet() -> {}` until named, then `{id, name, flavor, effect_text, earned_day, reason}`. `get_epithets_earned()` (0 or 1 entries). `get_epithet_progress() -> [{id, name, hint, progress}]` (2–3 whispers; `[]` once named).
- `get_player_house()` adds `ruler_name`, `epithet` (name, or inherited "Son of the Bold" until the heir earns their own), `display_title` ("Lord Aldric Varn the Unbowed"), `reputation`.
- `EventBus.epithet_earned(char_id, epithet_id, forced)`; `forced` = named by a deed. NPCs earn names too (the Bloody, the Victorious, the Crooked, Turncloak, the Spared, the Fallen); shown in `get_character()["epithet"]` and the codex.
- Effects reach battle setups: `setup.player.morale_mod` (+ fraction of starting morale), `setup.enemy.morale_mod` (negative = shakier), `setup.enemy.rout_mod` (+ fraction to rout threshold). `quick_resolve` applies them; the battle scene may.

### Battle results (Simulation)
`apply_battle_result` treats `*_losses` as dead. ~30% of the **losing** side's men who routed and escaped desert (lost for good). Give `player_fled` / `enemy_fled` (`{troop_id: n}`) for exact numbers; otherwise every survivor of the beaten side is assumed to have fled. `quick_resolve` results carry `includes_deserters: true` and skip this.
