# NMS Sentinels

A *No Man's Sky*-inspired recreation of the classic turn-based strategy game **Daleks / Robots** on a zoomed-in **50×50** alien planetary surface.

## Play & Download

- **Play Directly in Browser (GitHub Pages):** **[https://avdezign.github.io/NMS-Sentinels/](https://avdezign.github.io/NMS-Sentinels/)**
- **Standalone Offline HTML File:** [`NMS-Sentinels.html`](https://github.com/avdezign/NMS-Sentinels/blob/main/NMS-Sentinels.html) *(single self-contained file—download and double-click to play offline in any browser)*
- **Standalone macOS App (Apple Silicon):** **[Download `NMS-Sentinels-macOS.zip` (Latest Release)](https://github.com/avdezign/NMS-Sentinels/releases/latest/download/NMS-Sentinels-macOS.zip)** or browse [`NMS Sentinels.app`](https://github.com/avdezign/NMS-Sentinels/tree/main/NMS%20Sentinels.app)

---

## Features
- **Zoomed-In 50×50 Planetary Surface:** Smoothly glides beneath your Spaceman with an adjustable **Zoom Slider** (`48px–82px`), **Grid Opacity Slider**, **Off-Screen Edge Threat Chevrons**, and a live **50×50 Surface Radar Minimap**.
- **Level-Based No Man's Sky Biomes:** Every level warps you to a new procedurally textured alien planet across 6 distinct biomes (*Aetheris IV — Atlas Volcanic Basalt*, *Kestrel Prime — Crimson Canyon Regolith*, *Niflheim-9 — Obsidian Frost Moon*, *Vespera Bog — Toxic Emerald Mire*, *Atlas Rift VII — Amethyst Anomaly*, *Ignis Caldera — Scorched Magma Wastes*).
- **8-Direction Isometric Sprites:** Both the Spaceman hero and hovering Sentinel drones rotate across all 8 directions (`N, NE, E, SE, S, SW, W, NW`) with optional volumetric red Sentinel scanner cones.
- **Two Game Modes:**
  - **Hybrid Mode *(Default)*:** Collectible board pickups (**Exosuit Shield**, **EMP Core**, **Extra Suit Core**) that Sentinels destroy if they reach them first, EMP-generated **Debris Canisters**, multi-crash bonus scoring (`3 pts` for 2-Sentinel crash, `5 pts` for 3+ crash, plus level bonus), and **Safe Wait**.
  - **Classic Mode:** Pure vintage *Daleks* rules—no board pickups, `1` EMP Blast per level, **Last Stand**, and `1 pt` per Sentinel destroyed.
- **High-Stakes Jetpack Jump (Max 3; Max 2 at Level 5+, 2–15 Tile Range):** Ignites thrusters, arcs across the planet, and lands on a random tile **2–15 squares away**—**landing on a Sentinel or Debris Canister is fatal!** You can hold at most **3** Jetpack charges on Levels 1–4 and at most **2** from Level 5 onward; harvest glowing blue **Deuterium-Rich Plants** on the surface to recharge `+1` up to your cap (before Sentinels destroy them!).
- **Procedural Sci-Fi Audio:** Built-in synthesized sound effects (`AVAudioEngine` on macOS, Web Audio API in HTML) with 1-click mute.

---

## Controls

| Action | Mouse / Touch | Keyboard |
| :--- | :--- | :--- |
| **Move (8 directions)** | Click/tap any of the 8 illuminated adjacent tiles (or in that direction) | Arrow keys, `Q/W/E/A/D/Z/X/C`, or Numpad `1–9` |
| **Look Around Map (Scout)** | Drag anywhere on the map (or click/drag the 50×50 Radar) — tap/click **Recenter** to snap back | `Shift + Arrow keys` (`H` / `Esc` to recenter) |
| **Wait 1 turn** | Click your Spaceman | `S`, `5`, or `.` |
| **Jetpack Jump (Random)** | **Jetpack Jump** button | `Space`, `T`, or `0` |
| **EMP Blast (3×3)** | **EMP Blast** button | `B` or `F` |
| **Wait (Safe) / Last Stand** | **Wait** button | `L` or `+` |
| **Zoom In / Out** | **Zoom** slider | `=` / `-` |
| **New Game / Next Planet** | **New Game** / **Warp** button | `R` / `Enter` |

---

## Building the macOS App from Source

Requires macOS 13+ with Apple Swift Command Line Tools:

```bash
./build_app.sh
open "NMS Sentinels.app"
```
