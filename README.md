# Lord of the House

A medieval kingdom-ruling strategy game for PC, built in **Godot 4.8**, designed for a
living-room TV and a **PS5 DualSense** controller.

Rule a royal capital, steer a scheming court, win provinces by loyalty or by the sword,
and send your Generals into live 3D battles they fight by their own doctrine.

> Status: **Milestone 1 (vertical slice) in development.** See `docs/ARCHITECTURE.md`.

## Run it on Windows

1. Download **Godot 4.8 stable** (standard build, not .NET) from
   <https://godotengine.org/download/windows/> and unzip it anywhere.
2. Clone or download this repository (branch `claude/trusting-lamport-j9hin4` for now).
3. Start Godot, click **Import**, pick this folder's `project.godot`, then **Import & Edit**.
   The first import takes a minute (models, textures, audio).
4. Press **F5** (or the ▶ button, top right) to play. The game opens fullscreen.

Connect the DualSense over Bluetooth before launching (Windows *Settings → Bluetooth*,
hold **PS + Create** until the light bar flashes). Rumble works over Bluetooth.

## Controls (DualSense)

| Button | Everywhere | Realm map | City | Battle |
|---|---|---|---|---|
| Left stick | Move focus | Move cursor | Pan / place | Pan camera |
| Right stick | | Orbit / tilt | Orbit / tilt | Orbit / tilt |
| ✕ Cross | Select | Open province | Inspect / place | Begin, speed 1×/2× |
| ○ Circle | Back | | Cancel | |
| □ Square | | Enter capital / Codex | Snap ↔ Free-form | Auto-camera |
| △ Triangle | | Enter capital | Build menu | Follow your General |
| L1 / R1 | Tabs | Throne Room (R1) | Rotate building | Cycle regiments |
| L2 / R2 | | Zoom | Zoom | Zoom |
| L3 | | Royal Codex | Snap ↔ Free-form | |
| R3 | | Pause / unpause time | | |
| D-pad | Navigate | ◄ ► provinces, ▲ Council, ▼ Edicts | ▲ Edicts ◄ Council ► Throne Room | |
| Create / Touchpad | | Cycle speed | Back to realm | |
| Options | Pause menu | | | |

Leaving the City or a Battle always restores the exact time speed you had set
(paused stays paused).

## Developer checks

```
tools/check.sh      # headless import + compile every script + load every scene + run all tests
```

Needs `godot` (4.8) on PATH. Must end with `CHECK: OK`.

## Credits

All third-party art, audio and fonts are free and permissively licensed. See `CREDITS.md`.
