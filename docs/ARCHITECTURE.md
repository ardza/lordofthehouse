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
| `TutorialDirector` | ui | Guided tutorial: chapters from `data/tutorial.json`, dialogue panel, spotlight, progress |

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
| `dpad_*`, `ui_*` | D-pad | Arrows | Menu navigation; Realm ◄► cycle seats, ▲ Council, ▼ Edicts; City ▲ Edicts, ◄ Council, ► Docket |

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
studio_intro (boot, once per launch) ──► main_menu
main_menu ──► campaign_start ──► realm ◄──► city (RealmClock.suspend/resume)
    ▲               (name, sigil,      │
    │                boon, funds)      └──► battle (autosave, suspend) ──► realm/city (resume)
    └── game_over overlay
```

The game boots into `scenes/boot/studio_intro.tscn` (the Ardza Studios video,
skippable with any button after 0.3 s, off via Settings > Studio intro), which
hands over with `SceneRouter.goto(&"main_menu")`.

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

Battle scene notes (`scenes/battle/`, Battle-owned):
- Optional setup keys read if present: `army_id`, `enemy_army_id`, `fief_id`, `kind` (`"field"`/`"rebellion"`) are echoed into the result unchanged; `player/enemy.morale_mod` scales starting morale and `rout_mod` raises/lowers the rout threshold (each clamped to ±0.5).
- The result also carries `player_fled` / `enemy_fled` (`{troop_id: n}`, every army troop present, 0 if none): men who routed or left the field alive. Generals are not counted.
- Soldiers use the MRPG character models (`mrpg_*`, enemy side `mrpg_rival_*` where one exists) via `CharacterVisual`, tinted with `set_team_colors`. Rival houses' `troop_models` in `houses.json` name `mrpg_rival_*` ids; `BattleLook.resolve_model()` still maps legacy ids (e.g. `"barbarian"`).
- Fixed 20 Hz sim (`simulate_seconds()` is deterministic per `terrain_seed`, no visuals needed). Damage lands at each attack clip's impact time; archers draw, aim and release in sync with the arrow. Typical length at 1x: 40–120 men a side, 3.5–5 min (`tests/test_battle_pacing.gd`).
- Sim step slicing: each 20 Hz step is cut into 4 slices (open/regiments, each half of the men, missiles+morale+end), one per rendered frame; if the next step is already due the open one finishes at once. `simulate_seconds()` runs whole steps, so results are identical. Update order alternates each step so neither side acts first.
- Generals guard themselves (`BattleGeneralAI._guard_general`, 4x/s): they ride clear of formed foot within 13 m (cavalry is noticed late, so a charge can catch them) and leave the field when 60% of their army has broken. A brawler pushes into his lead regiment's rear ranks once it is fighting. Generals fall in roughly 5-10% of battles.
- Flankers keep at least two regiments in the centre and a third horse regiment in reserve; wings and reserve wheel back to strike whatever is charging or fighting the centre (`centre_threat`).
- Combat factors: elevation, braced fronts (shield wall / spears facing a charge blunt it; disciplined foot brace when charged), breath (`BattleRegiment.wind`: long runs leave men blown), army-wide collapse once 30%+ of a host has broken.
- HUD: the orders legend shows ~8 s at the start, and while Create/touchpad (`map`) is held; otherwise a small "Hold: Controls" hint. Repeated dispatches merge into one line with a count.
- Visual LOD: animation players and skeleton modifiers are advanced manually every 1/2/4 frames by camera distance; corpses freeze after their death clip and the oldest sink past 150 bodies.
- Scenery: trees come from the shared `Foliage` module (`scenes/shared/foliage.gd`, also used by the realm map; lod 2 is the battle close-up detail), plus `Foliage.rock()` boulders; grass cards take their colour from the ground albedo and dither out by 48 m.
- Dev tools: `dev_render.gd` (overview/clash/rout/archer screenshots) and `dev_perf.gd` (CPU frame-time probe at 120 v 120); see their headers for env vars. `battle.dispatch_log` keeps timestamped dispatches for tuning tools.

## 7. Data files (`data/*.json`)

Each list file is `{"items": [ {...,"id": "..."} ]}`. Owned by the Simulation agent:
`houses.json, boons.json, sigils.json, buildings.json, edicts.json, characters.json,
traits.json, doctrines.json, troops.json, petitions.json, provinces.json, factions.json,
names.json (doc), tutorial.json (doc: "hints" {hint_id → {title, lines}}, "speakers", "chapters")`.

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
  boot/          studio intro video (main scene)                  [ui]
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

### Parcels & fiefs (Simulation)
The realm is made of named **parcels** (`data/parcels.json`, 47 parcels, ~6–9 per province, map
units = leagues). Crown land = the capital's parcels + parcels of absorbed provinces. State: `s["land"]`.
- `get_parcels(province_id="") -> [{id, name, province_id, map_pos: Vector2, neighbors[ids], terrain, yields{res: per month}, population, seat: bool, owner ("player"|"rival"|"independent"), crown: bool, fief_id ("" if demesne), fief_name, lord_id}]`
- `get_fiefs() -> [fief]`, `get_fief(fief_id) -> fief` where **fief** = `{id ("f1"), name, parcels[ids], lord_id ("" = unheld), lord_name, castle (see below), contract{tax_share, levy_share, title}, loyalty, ambition (lord's, 0..100), unrest 0..100, levy (men/month), tax (gold/month to crown), yields{res}, population, map_pos: Vector2 (centre), rebel: bool, house{name, emblem, primary: Color, secondary: Color} (cadet house; empty name if unheld), granted_day}`
- **castle** (`get_castle(fief_id)`): `{fief_id, stage ("none"|"staked"|"palisade"|"keep"|"castle"), stage_name ("Staked ground"...), next_stage ("" at castle), progress 0..1 to next stage, name ("" until named), name_status ("none"|"proposed"|"approved"), proposed (lord's suggestion), parcel_id, map_pos: Vector2, garrison (int), defense 0..0.75}`
- `create_fief(parcel_ids: Array) -> {ok, message, fief_id}`: crown parcels only, contiguous (each touches another), not the King's seat (`crown_1`), not already in a fief.
- `edit_fief(fief_id, parcel_ids) -> {ok, message}` (same rules; not while in revolt). `dissolve_fief(fief_id) -> {ok, message}` only when it has no lord.
- `get_lord_candidates(fief_id="") -> [{char_id, name, kind ("council"|"general"|"noble"|"heir"|"commoner"), role, loyalty, ambition, hint, portrait}]`. Commoners have `char_id "commoner:N"` (3 at a time, refreshed every 180 days); granting raises them into a new character (`lord_N`).
- `grant_fief(fief_id, char_id, contract={tax_share 0..0.5, levy_share 0..0.5, title ("" = "Lord/Lady of X")}) -> {ok, message, reactions[{faction, delta, text}], lord_id}`. Founds a cadet house (your colours swapped), castle goes to `staked`. Generous contracts buy loyalty; raised commoners anger nobles, please commoners.
- `revoke_fief(fief_id) -> {ok, message, reactions, rebellion: bool}`: lord -35 loyalty, other lords sour. A lord with a keep or castle and loyalty < 45 may refuse (50%): rebellion.
- `set_fief_contract(fief_id, contract) -> {ok, message}`.
- `name_castle(fief_id, name) -> {ok, message, name}` (crown names it; palisade or better). `approve_castle_name(fief_id, accept: bool, new_name="") -> {ok, message, name}` answers a pending proposal (`accept=false` + empty name = crown picks one).
- Monthly: loyalty drifts to the contract, ambition grows with land and walls, unrest from taxes/levies, levies arrive as `levy_spear`, castles advance (palisade/keep/castle at 3/8/16 progress). At the first stage change the lord **proposes a name by docket letter** (`petition_id "castle_name"`; `get_hearing` adds `castle_name{fief_id, proposed}`; verdict 0 grants the name, 1 = crown names it, 2 = laugh; rotting = granted). Neighbouring lords feud (`"boundary_stones"` letter). A bitter (loyalty < 25), ambitious (> 55), big lord may **rebel**: a rebel host marches on the capital; battle `kind "rebellion"` (win = lord to dungeon, land back to crown).
- Docket letters carry `vars` (lord, lord_id, castle, fief, fief_id...) substituted into title/lines/verdicts.
- Codex: vassal houses appear in `houses` with `id "vassal:<fief_id>"`, `kind "vassal"`, `liege "player"`, `fief_id`, `stance_to_player ("vassal"|"restless"|"rebel")`.
- Income: crown demesne parcels yield (capital in full, absorbed provinces at half); fiefs pay `tax_share` of their yields (`get_monthly_delta` includes it).
- Epithet counters: `fiefs_granted` (Giver of Lands), `revocations` (the Ungrateful), `progress_months` (the Wanderer), `rebellions_crushed` (the Hammer of Rebels).
- Signal: `EventBus.fiefs_changed(fief_id)`.

### Housing & shanties (Simulation)
Buildings: `hovel` (6 people, -1 order, cheap, upgrades to `house`), `house` = **Cottage** (8; upgrades to `townhouse`), `townhouse` (16, +order, +fun, 3 gold, merchants like them).
- `upgrade_building(uid) -> {ok, message, def_id}`: pays the cost difference; emits `building_removed(uid)` then `building_placed(uid, new_def)` (same uid).
- `get_shanties() -> {count (shacks, ~5 people each), people, severity 0..1}`. Overflow beyond housing squats (up to ~40% of housing + 4); more than that leave. Severity costs order, angers commoners, and enables the `shanty_fever` letter. Shanties vanish as soon as housing catches up. City scene: draw `count` shacks at the town edge.

### Roads, travel & armies (Simulation)
Map space is in **leagues** (0..100). **Positions are per campaign**: at campaign start `SimLayout` runs `RealmLayout` (now `sim/realm_layout.gd`, pure math) on the template positions in `data/provinces.json` / `parcels.json`, spreading the seats per seed, and stores the final seat and parcel positions in `s["layout"]` (`{seed, seats{key: [x,y]}, parcels{id: [x,y]}}`). Every `map_pos` the API returns (provinces, capitals, parcels, fiefs, roads, armies, travellers) is already in that space and the realm map draws it as is (no warp in a live campaign; the dev scene still warps the template). Saves without `layout` recompute it from the seed on load. Travel (base 8 cost-leagues/day, starting trails, typical seed): capital→Horse Plains ~3 days, →Iron Highlands ~5 (Old Way), →Greywood ~5–6, →Saltmere ~8.5, →Blackmere ~9 (5–7 if paved); Greywood↔Blackmere, the far corners, ~12. State: `s["roads"]`, `s["armies"]`.
- **Roads emerge from traffic.** Every parcel-to-parcel edge has `wear 0..100`: trail ≥ 15, road ≥ 45, king's road ≥ 85 (paved; each paved crown edge costs 0.5 stone/month or slips back). Armies wear hardest, then caravans, convoys (castle masons), travellers, couriers. Unused edges grass over. Routing prefers roads (speed ×1.0/1.2/1.45/1.8). The **Old Way** (capital→Iron Highlands) is paved from the start and never decays (lore `the_old_way`).
- Effects: faster armies/envoys, caravan trade bonus (+8% per road level), loyalty drift in road-linked provinces, the rival marches on your capital more readily along good roads.
- `get_roads() -> [{a, b (parcel ids), a_pos, b_pos: Vector2, wear, level 0..3, level_name ("none"|"trail"|"road"|"king's road"), old_way: bool}]` (edges with wear ≥ 1).
- `get_travelers() -> [{id, kind ("caravan"|"travelers"|"convoy"|"courier"|"army"), owner, from_pos, to_pos, pos, path[Vector2], progress 0..1, size, eta_days, label}]` (armies included only if visible). Player caravans can be raided by hostile hosts nearby.
- `travel_days(from_id, to_id) -> float` (ids: province, `"capital"`, `"rival_capital"`, parcel id, `"fief:<id>"`).
- `get_armies() -> [{id ("home" = capital garrison, "a1"...), owner ("player"|"rival"|"rebel"|"progress"), general_id, name, troops{troop_id: n} ({} if rumoured), size, pos: Vector2, path[Vector2], dest, dest_name, dest_pos, eta_days, state ("garrison"|"marching"|"besieging"|"visiting"|"returning"|"retreating"), supply 0..1, visibility ("seen"|"rumoured"), parcel_id, intent}]`. Enemy hosts are hidden outside scouting range (16 leagues + Spymaster skill + spies), rumoured (rounded position, size ±25) just beyond it.
- `dispatch_army(general_id ("" = field general), troops ({} = everyone at home), dest_id) -> {ok, message, eta_days, army_id}` (min 10 men). `redirect_army(army_id, dest_id)`, `recall_army(army_id)` -> `{ok, message, eta_days}`. Men in the field still cost wages and food; `get_population().soldiers` counts them; `get_army()` lists only the garrison.
- **Attacks are no longer instant**: `province_action(pid, &"attack")` and `province_action("rival_capital", &"attack")` dispatch the garrison and return `{ok, message, eta_days, army_id}`; `battle_requested` fires on arrival. Hostile hosts within 5 leagues of each other fight a `kind "field"` battle. Rival attacks are visible marches with warnings ("Morcant's host was seen near X, N days from Y") well before `battle_requested`. Supply drops in enemy land; low supply = attrition and fatigue (`setup.*.morale_mod`).
- Battle `setup` extra keys: `kind` also `"field"|"rebellion"`, `army_id`, `enemy_army_id`, `fief_id`. After the battle, survivors march home (or retreat).
- **Messages travel**: `province_action` trade/gift/envoy/protect/demand and `intel_action` plant_spy/send_envoy are paid now, ride as couriers, and take effect on arrival (`{ok, message, eta_days, en_route: true}`; result toast on arrival). `absorb` stays instant.
- **Royal progress**: `royal_progress(province_id) -> {ok, message, eta_days}` (friendly provinces, 30 gold): the King travels there, holds court 30 days (+loyalty on arrival and monthly, -unrest), then returns. While away new docket letters take days to reach him (`status "en_route"`, hidden from `get_docket()` until they arrive) and plots are 1.5× likelier. `end_progress()`, `get_progress() -> {active:false} | {active, state, dest, dest_name, pos, eta_days, days_left, letter_delay_days}`. Months away count toward "the Wanderer".
- `quick_resolve_battle(setup)` is unchanged. `make_battle_setup(pid, attacking)` still works (uses the garrison).
- Signal: `EventBus.army_changed(army_id)` (marched, arrived, fought, came home).

## City (scenes/city)

**Buildings.** Each `data/buildings.json` entry names an approved prefab (`model`, optional `model_variants`, `model_scale`, `model_look`) under `scenes/shared/buildings/`. The footprint is in metres (house 6×8, keep 16×16) and matches the prefab's `metadata/footprint`; the door faces local +Z. Hovel, house and townhouse all use one 6×9 m plot, so upgrading a home never grows the plot. Smaller prefabs sit at the front of the plot with yard behind. The hovel is `house_b` at 0.75 scale with the `hovel` look (thatch-tinted roof, rough plaster), set in `CityBuildings.look_material`. `City.upgrade_blocker(uid, to)` refuses, with a reason, any upgrade whose bigger footprint would crowd a neighbour or a street; the info panel shows that reason in place of the rebuild prompt. `CityBuildings.def_pieces()` flattens a prefab into `{mesh, xform}` pieces once and caches them. `CityBatch` draws every placed building as one MultiMesh per unique mesh, so draw calls stay flat as the town grows: about 52 meshes and 134 surfaces across all prefabs. Ghosts, construction and thumbnails use the full node tree from `CityBuildings.make()`. An upgrade arrives as `building_removed` then `building_placed` with the same uid (or `City.upgrade(uid)` in the sandbox) and swaps the prefab in place.

**Placement.** The grid is 1 m (`CityBuilder.GRID`). Square toggles Grid Snap, which clamps to street fronts and neighbours, and Free-form. `CityTerrain.flatten_rect` levels a pad under each footprint, blends it into the ground, and locks those vertices so neighbouring pads keep their seat.

**Roads.** `CityRoads` holds the graph (nodes, edges, wear) and a 1 m occupancy grid (FREE / ROAD / BUILDING / WATER). Every new building's door is routed by A* to the nearest street (`plan_route`/`build_route`). The ghost shows the planned lane in build mode, and a plot that cannot reach a street is refused. Lanes are 3 m, door spurs 1.8 m and the high road 4.4 m. Wear runs 0–100: below 35 is dirt, 35–70 gravel, above 70 cobble. It rises as `CityCitizens` walk edges (`WEAR_PER_PASS`), and `prewarm_wear()` ages a loaded town by its months lived. `CityRoadMesh` turns junction-to-junction chains into Chaikin-smoothed ribbons with ragged soft edges (`road.gdshader`), rebuilding only when `CityRoads.version` changes (each 10 points of wear or a new edge). The market square (`CityRoads.PLAZA`) is a single cobbled patch.

**Dressing.** `CityDressing.yard()` gives homes fenced back yards and puts barrels, crates, carts and woodpiles by doors and workshops. `market_square()` adds stalls and the well. Everything goes through a second `CityBatch` (`props`, hidden beyond 140 m).

**Shanties.** `CityShanties.show_state(count, severity)` draws `get_shanties().count` procedural lean-tos, sheet shelters and tents (8 variants, patched with dyed cloth) along the high-road exits. They come with mud, junk, camp fires, smoke through the roofs, and grow rougher with severity.

**Townsfolk.** `CityCitizens` pools 12–80 walkers (`mrpg_peasant`, `mrpg_peasant_f`, `mrpg_smith`), a third of the population up to the cap. Each wears a dyed homespun palette (cloth surfaces are multiplied by one of 8 earthy dyes, leathers by one of 3; the materials are shared). They walk the road graph between home, work and market, and play work or idle animations at buildings. A spatial-hash separation keeps them at least 0.85 m apart, and they stand at free spots near doors and stalls. Animation is advanced manually: every frame under 28 m, every 2nd under 55 m, every 4th beyond. Only walkers within 45 m cast shadows, and walkers are hidden beyond 135 m.

**Townsfolk movement.**
- Each trip ends at a standing spot that `CityCitizens` chooses and reserves when the trip starts. Spots are at least 1.15 m from anyone else's spot and keep the doorway clear. When an area is full, the walker picks another destination, so nobody piles onto a door.
- The last stretch from the street to that spot is walked, not snapped.
- The keep-right lane offset is taken from the street segment, not the walker's position, so walkers no longer circle a node.
- Walkers step round anyone who is standing, and standing folk are never shoved.
- Walk playback rate is speed / `WALK_CLIP_SPEED` (1.47 m/s, measured from the planted foot), so feet don't skate.
- Only crafts (farm, mill, quarry, smithy) play the work clip. At the keep and other halls, "work" means standing by.
- Some visitors stop to chat in pairs, facing each other.
- Dogs and the drover's goose settle 2–3 m away from where their owner stops and are nudged out of crowds (`crowd_push`).
- Check it with `SHOT=gate` plus `--fixed-fps 60`: a fresh campaign, camera on the keep gate, frames 0.5 s apart.

**Animals.** `CityAnimals` keeps at most 60 farm animals, pooled per kind; the models are found through `AnimalLibrary`, so moving the files means changing its `DIR`.
- Cows, sheep and pigs live in the stock pen beside each farm (`CityDressing.farm_pen`, fenced by the farm's yard dressing) and in the outskirt paddocks (`CityNature.paddocks`).
- They graze and wander; sheep and pigs have no walk clip, so they shuffle slowly and hop now and then.
- Chickens and geese peck round farmyards and the back yards of homes, about one flock per four homes.
- Dogs, about one per 45 people and at most 6, either follow a townsman or doze by a door.
- One or two market-day drovers drive a goose (now and then a pig) ahead of a townsman heading for the square.
- Herds are re-planned 1.5 s after the town changes.
- Animation is advanced manually: every frame under 25 m, every 2nd under 45 m, every 4th up to 70 m, then frozen. Animals hide beyond 115 m, and only those within 35 m cast shadows.

**Look and nature.** The environment uses the `Atmosphere` city preset with volumetric fog off, saturation 0.84 and a warm-neutral sun. `CityTerrain` is a chunked `TerrainMaterial` mesh with a CPU paint mask in vertex colour. `CityNature` provides Foliage trees in 64 m chunks (Foliage lod 2 near, lod 0 beyond; the cone lod 1 is never used), grass tufts and rocks. A belt just outside the buildable land holds kitchen gardens, orchards, fenced paddocks and byres (`CityNature.fringe`, drawn in the prop batch and removed when the town grows over them). Beyond it, two rings of strip fields with hedgerows sit on the flattest ground in each sector.

**Sandbox and dev.** Without a campaign the scene seeds a town with `CityPlanner.seed_town(city, sandbox_plan)`: EARLY is a hamlet, MID about 75 buildings with `sandbox_radius` 78. The renders come from `scenes/city/dev_render_city.gd` and are written to `docs/screenshots/city_r2_*.png`.

## Guided tutorial (`autoload/tutorial_director.gd`)

A real tutorial, played in the game itself. Started from the main menu ("Play the
Tutorial"), offered once before the first New Campaign ("Would you like to be guided?"),
and reachable from the pause menu ("Guided Tutorial": skip a step, pick a chapter, leave).

- **Practice realm.** `Game.new_tutorial_campaign()` (`sim/sim_tutorial.gd`): seed 1066,
  House Ardane, no opening crisis, stores topped up, Royal Wit full, Morcant's AI asleep
  (`SimRealm._rival_tick` returns), letters only when sent. `Game.tutorial_event(&"letter"|
  &"raiders"|&"battle"|&"stock")` scripts the beats; the raiders (`always_seen`) march slowly
  on the capital, so a battle always follows. Every battle in the practice realm is adjusted
  in `Game._flush` (`SimTutorial.adjust_setup`: enemy morale -0.5, rout +0.5, weak general).
  All of it keys off `s["tutorial"]`; normal campaigns are untouched.
- **Chapters** (`data/tutorial.json` → `chapters`): realm map, time, the capital, edicts,
  council, Docket and Hall (with a gambit), codex and spies, mustering a host, a guided
  battle, dividing lands, winning and losing. Each chapter has `setup` actions and `steps`;
  each step has 1-3 `lines`, a `speaker` (`speakers`), an optional `target`
  (`node:<Name>`, `member:<a.b>`, `overlay:<key>[.<member>]`, `world:<seat|army:id|army:rival>`),
  `dim`, `prompts` (`[[input action, text]]` → DualSense glyph + keyboard key) and `wait`
  (absent = read step, Cross continues; `{"on": <EventBus signal>, "args", "count"}`,
  `{"any": [...]}` or a polled `{"check": ...}`). The header of `tutorial_director.gd` lists them all.
- **Hooks.** EventBus gained `overlay_opened(key)`, `scene_changed(key)` and
  `player_action(action, detail)` (camera use, selection, Divide Lands, march mode, build
  mode, gambits, battle camera/speed). Realm map world targets come from
  the realm map's `tutorial_anchor(id)`. While guidance runs, the old one-off tips stay quiet.
- **Progress** lives in `user://tutorial_progress.cfg` (finished chapters, where to resume,
  whether the offer was made). The panel (`ui/widgets/tutorial_panel.gd`) sits on
  CanvasLayer 70, never takes focus and never blocks input; only read steps consume Cross.
- Tests: `tests/test_tutorial.gd` plays every step in the real scenes. Screenshots:
  `tools/render_tutorial.gd` → `docs/screenshots/tutorial_*.png`.
