# Credits

Lord of the House is built on Godot and on free assets from the artists below.
Everything here is CC0 (public domain dedication), SIL OFL 1.1 (fonts) or MIT
(engine). CC0 needs no attribution; we credit the artists anyway. Licence files
bundled with an asset pack sit next to it in the repository.

Downloaded archives were treated as untrusted data. Only the asset files were
copied into the repository. Nothing from them was executed.

## Engine

| What | Author | Licence | Source |
|---|---|---|---|
| Godot Engine 4.8 | Juan Linietsky, Ariel Manzur and contributors | MIT | https://godotengine.org |

## 3D: characters, animation, props

| What | Author | Licence | Source | In repo |
|---|---|---|---|---|
| Modular RPG characters (MRPG): bodies, armour, heads, hair | System G6 / Qoma | CC0 | https://opengameart.org/content/modular-rpg-characters | `assets/candidates/mrpg/` |
| KayKit Adventurers Character Pack 1.0: models and animation clips (combat clips retargeted onto MRPG) | Kay Lousberg (KayKit) | CC0 | https://github.com/KayKit-Game-Assets | `assets/kaykit/characters/`, `assets/candidates/anims/kk_anims.glb`, baked `kk_mrpg.res` |
| KayKit Medieval Hexagon Pack 1.0 | Kay Lousberg (KayKit) | CC0 | https://github.com/KayKit-Game-Assets | `assets/kaykit/medieval/` (licence: `assets/kaykit/LICENSE_*.txt`) |
| Ultimate Modular Men: animation clips | Quaternius | CC0 | OpenGameArt (Quaternius uploads) | `assets/candidates/anims/q_anims.glb` |
| Medieval Weapons Pack: sword, greatsword, spear, axe, hammer, shields, bow, arrow | Quaternius | CC0 | OpenGameArt (Quaternius uploads) | `assets/candidates/weapons/` |
| Medieval Village MegaKit: modular walls, roofs, doors, windows, props, PBR textures | Quaternius | CC0 | https://opengameart.org/content/medieval-village-megakit | `assets/buildings/megakit/` (licence: `LICENSE_Quaternius_MegaKit.txt`) |
| Medieval Village Pack: mill, sawmill, stable, market stalls, well, cart, barrels, crates, hay, fence | Quaternius | CC0 | OpenGameArt (Quaternius uploads) | `assets/buildings/village/` (licence: `LICENSE_Quaternius_Village.txt`) |

Quaternius' own website now uses a non-CC0 licence. Every Quaternius file
here comes from a copy published as CC0 on OpenGameArt, with the CC0
licence file bundled.

## Textures and skies

| What | Author | Licence | Source | In repo |
|---|---|---|---|---|
| Terrain PBR sets: grass, dirt path, rock, forest floor, cobblestone | Poly Haven artists | CC0 | https://polyhaven.com/textures | `assets/textures/terrain/` |
| Prop textures: weathered_brown_planks, brown_leather, fine_grained_wood | Poly Haven artists | CC0 | https://polyhaven.com/textures | `assets/textures/props/` |
| HDRI skies (day, dusk) | Poly Haven artists | CC0 | https://polyhaven.com/hdris | `assets/sky/` |

## Fonts

| What | Author | Licence | In repo |
|---|---|---|---|
| Cinzel | The Cinzel Project Authors (Natanael Gama) | SIL OFL 1.1 | `assets/fonts/` (`OFL_Cinzel.txt`) |
| Alegreya Sans | The Alegreya Sans Project Authors (Huerta Tipografica) | SIL OFL 1.1 | `assets/fonts/` (`OFL_AlegreyaSans.txt`) |

## Music (`audio/music/`)

All seven themes are from the "Medieval:" series by **RandomMind** on
OpenGameArt (CC0). They were re-encoded to Ogg Vorbis by `audio/build_audio.py`.

| Id | Track | Source |
|---|---|---|
| menu | Medieval: The Bard's Tale (loop) | https://opengameart.org/content/medieval-the-bards-tale |
| realm | Medieval: Exploration | https://opengameart.org/content/medieval-exploration |
| city | Medieval: Market Day (loop) | https://opengameart.org/content/medieval-market-day |
| court | Medieval: King's Feast (loop) | https://opengameart.org/content/medieval-kings-feast |
| battle | Medieval: Battle | https://opengameart.org/content/medieval-battle |
| victory | Medieval: Victory Theme | https://opengameart.org/content/medieval-victory-theme |
| defeat | Medieval: Defeat Theme | https://opengameart.org/content/medieval-defeat-theme |

## Sound (`audio/ambience/`, `audio/ui/`, `audio/sfx/`)

All sources are CC0 on OpenGameArt. `audio/build_audio.py` makes the final
files: it trims, filters, loops and mixes them, and adds parts it
synthesizes itself.

| Source | Author | Used for | Page |
|---|---|---|---|
| 51 UI sound effects (buttons, switches and clicks) | Kenney | ui: move, confirm, back, snap | https://opengameart.org/content/51-ui-sound-effects-buttons-switches-and-clicks |
| Fantasy Sound Effects (Tinysized SFX) | vehicle (Jan Schupke) | ui: page; sfx: clash, build, arrow_hit; town ambience footsteps | https://opengameart.org/content/fantasy-sound-effects-tinysized-sfx |
| 20 Sword Sound Effects (Attacks and Clashes) | StarNinjas | sfx: clash; battle ambience | https://opengameart.org/content/20-sword-sound-effects-attacks-and-clashes |
| Crowd Shouting/Speaking Ambience | StarNinjas | battle ambience; sfx: rout, cheer | https://opengameart.org/content/crowd-shoutingspeaking-ambience |
| Their Coming (generic horn sound) | stumpystrust | sfx: horn | https://opengameart.org/content/their-coming-generic-horn-sound |
| Swishes Sound Pack | artisticdude | sfx: volley | https://opengameart.org/content/swishes-sound-pack |
| Footsteps Leather, Cloth, Armor | haeldb | sfx: march, rout | https://opengameart.org/content/footsteps-leather-cloth-armor |
| 15 vocal male strain/hurt/pain/jump sounds | qubodup | sfx: death | https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds |
| Applause in a large hall or church | eXpl0it3r | sfx: cheer | https://opengameart.org/content/applause-in-a-large-hall-or-church |
| Hammer on Anvil | themightyglider | town ambience (smithy) | https://opengameart.org/content/hammer-on-anvil |
| Crowded Pub | bobjt | tavern ambience; town ambience (distant murmur) | https://opengameart.org/content/crowded-pub |
| AMB Rain Loop 1 | kresiek-the-furry | rain ambience | https://opengameart.org/content/amb-rain-loop-1 |
| Mild Wind Background Noise | bashar3a | wind ambience | https://opengameart.org/content/mild-wind-background-noise |

**Original, CC0.** The following were synthesized for this game by
`audio/build_audio.py`, and we release them under CC0:

- the royal seal "decree" stamp and bell, and the "error" knocks;
- the wooden knock layered under "confirm";
- the bowstring twangs in "volley";
- the arrow-impact thocks;
- the carpentry hammering in build_1;
- the low crowd rumble in the march and battle beds;
- the hand bell in the town ambience.

The town, battle, march, volley, rout and cheer files are original mixes of
the CC0 sources above.

## Studio intro (`assets/intro/`)

| What | Author | Licence | In repo |
|---|---|---|---|
| Ardza Studios intro: original, made for this project | Ardza Studios | Original | `assets/intro/ardza_intro.ogv` |

The boot intro (rocket launch, smoke, "ARDZA STUDIOS" logo, "dark and
gritty" launch sound) was made for this project as a web animation with
procedural WebAudio sound. The video is a frame-by-frame capture of it
(1920x1080, 60 fps, Ogg Theora + Vorbis). The word "STUDIOS" is set in Oswald
(Vernon Adams and contributors, SIL OFL 1.1), drawn into the video frames; no
font file is bundled.

## Generated in this repository

- `assets/buildings/generated/rock_mound.res`: the mine's rock hill, a
  noise-displaced mesh made by `tools/render_build_buildings.gd`.
- Banner charges (`scenes/shared/banner.gdshader`): procedural heraldic
  shapes.
- Prop and building shaders and materials (`scenes/shared/*.gdshader`,
  `assets/buildings/materials/`).

All of these are original and CC0.

## Animals, outfits and furniture

Approved art (review renders in `docs/screenshots/candidates_*.png`), used by
the throne hall: `assets/animals/`, `assets/outfits/` and `assets/props/bench/`.
The Blender scripts that built the goose and the robes are in
`assets/candidates/_build/`.

- `assets/animals/Horse.fbx`, `Cow.fbx`, `Pig.fbx`, `Sheep.fbx`: "LowPoly Animated
  Farm Animal Pack" by Quaternius, CC0 (bundled License.txt).
  https://opengameart.org/content/lowpoly-animated-farm-animal-pack
- `assets/animals/chicken.glb` (+ textures): "Chicken (animated)" by Cestmir Dammer,
  CC0 (bundled license.txt; texture derived from photos by Rick Hoppmann).
  Materials rebuilt for glTF export.
  https://opengameart.org/content/chicken-animated
- `assets/animals/goose.glb`: modified from "Rigged Duck" by weirdybeardyman, CC0
  (longer, thinner neck, larger body, grey-goose colours).
  https://opengameart.org/content/rigged-duck
- `assets/animals/dog.glb`: dog from "Animated Animals Low Poly (Animal Pack Vol.2)",
  CC0, recoloured (the source has no texture).
  https://opengameart.org/content/animated-animales-low-poly
- `assets/outfits/robe_dark.glb`, `assets/outfits/robe_brown.glb`: robe, bell sleeves, hood and
  mantle modelled for this game on the MRPG armature (CC0). The cloth texture
  is Poly Haven "hessian_380" (CC0), tinted.
  https://polyhaven.com/a/hessian_380
- `assets/props/bench/Bench.gltf` (+ trim textures, downsized to 1K): Fantasy Props
  MegaKit (free version) by Quaternius, CC0 (bundled License_Standard.txt).
  https://opengameart.org/content/fantasy-props-megakit

## Trees (approved; drawn through scenes/shared/foliage.gd on the realm map, city outskirts and battlefields)

Review renders: `docs/screenshots/candidates_trees_*.png`
(`tools/render_trees.gd`). LOD script: `assets/candidates/trees/_build/tree_lods.py`.

- `assets/nature/trees/`: trees, saplings, bushes and undergrowth from
  "Stylized Nature MegaKit" (standard version) by Quaternius, CC0 (bundled
  License_Standard.txt, kept as `LICENSE_Quaternius_StylizedNatureMegaKit.txt`).
  https://opengameart.org/content/stylized-nature-megakit
  Modified: LOD1 and LOD2 meshes added to each tree (bark decimated, leaf cards
  thinned and enlarged), textures downsized to 1K, bark desaturated to a grey
  brown. `Bark_Birch.png` and `Leaves_Birch_C.png` are derived from the pack's
  bark and leaf textures; `Birch_1`/`Birch_2` reuse the meshes of
  `CommonTree_3`/`CommonTree_5` with those textures.
