# Third-Party Licenses & Asset Attribution

All original code, shaders, CarFab vehicle meshes, ModFactory body kits, and OpenVDB volumetric particle atlases in **SimcadeDrive Complete Vehicle Framework** are released under the **MIT License** (see [LICENSE](LICENSE)).

This repository also bundles carefully vetted, redistribution-safe third-party code and assets under permissive open licenses (**MIT** and **CC0 1.0 Public Domain**). Every bundled item is documented below.

---

## 1. Engine Audio Synthesis Core (`addons/simcade_audio/`)

### ATG Vehicle Noise Synthesizer (VNS) Architecture
- **Upstream Project:** [ATG Simulator / Vehicle Noise Synthesizer](https://github.com/ange-yaghi/engine-sim) (Godot 4 GDScript port and dual-layer evolution by YepsiQ)
- **License:** MIT License
- **Files:** `addons/simcade_audio/vns_engine_synthesizer.gd`, `vns_layer_bank.gd`, `vns_drivetrain_bridge.gd`, `hermite_curve.gd`, `engine_audio_profile.gd`, `audio_mod_state.gd`, `wav_loader.gd`

### Engine & Exhaust Audio Banks (`addons/simcade_audio/banks/`)
- **Source:** Synthesized via [Engine-Simulator-Xanetis-edition](https://github.com/Xanetis/Engine-Simulator-Xanetis-edition) and Ange Yaghi impulse responses (`kurogane_20t_i4`, `ironclad_62_v8`, `valkyrie_48_v10`).
- **License:** MIT License
- **Redistribution Status:** Verified commercial and open-source redistribution allowed (`bank_tier = "production_licensed"`, `commercial_redistribution = true`). No proprietary or non-redistributable commercial sample libraries are included.

**Upstream MIT notices:** [engine-sim](addons/simcade_audio/LICENSE.engine-sim.txt) and [Xanetis edition](addons/simcade_audio/LICENSE.xanetis.txt).

---

## 2. PBR Surface Textures (`addons/simcade_dirt/textures/`)

All ground PBR textures are 1024×1024 mipmapped runtime derivatives of **Poly Haven** scans released under **CC0 1.0 Universal (Public Domain Dedication)**:

| Texture Set | Poly Haven Asset | Authors | License |
|---|---|---|---|
| `asphalt_02` | [Asphalt 02](https://polyhaven.com/a/asphalt_02) | Rob Tuytel, Dimitrios Savva | CC0 1.0 Universal |
| `dirt_floor` | [Dirt Floor](https://polyhaven.com/a/dirt_floor) | eye-candy.xyz | CC0 1.0 Universal |
| `dry_mud_field_001` | [Dry Mud Field 001](https://polyhaven.com/a/dry_mud_field_001) | Rob Tuytel, Rico Cilliers | CC0 1.0 Universal |

*(The linear mean clay reference tint used in `ground.gd` is a scalar RGB vector derived from Poly Haven's CC0 [Muddy Tracks](https://polyhaven.com/a/muddy_tracks) by Amal Kumar.)*

---

## 3. Collision & Debris Audio Bank (`addons/simcade_destruction/audio/`)

All 36 impact, crush, glass shatter, wood splinter, guardrail, concrete, debris drop, scrape, and rim WAV clips in `addons/simcade_destruction/audio/` are curated excerpts from **Freesound.org** recordings dedicated to the public domain under **CC0 1.0 Universal**:

| Freesound ID | Author | Source Title | License |
|---|---|---|---|
| [451665](https://freesound.org/people/kyles/sounds/451665/) | kyles | school bus truck destroy crush smash window break metal bend wreck crunch | CC0 1.0 |
| [346299](https://freesound.org/people/PauliusI/sounds/346299/) | PauliusI | Car Crash_EXT.wav | CC0 1.0 |
| [346300](https://freesound.org/people/PauliusI/sounds/346300/) | PauliusI | Car Crash_INT.wav | CC0 1.0 |
| [869580](https://freesound.org/people/timtimmerson58/sounds/869580/) | timtimmerson58 | Plastic break | CC0 1.0 |
| [504585](https://freesound.org/people/knoptop/sounds/504585/) | knoptop | Small Plastic Break Sounds SFX.wav | CC0 1.0 |
| [669657](https://freesound.org/people/not_yr/sounds/669657/) | not_yr | Breaking plastic | CC0 1.0 |
| [389804](https://freesound.org/people/krnash/sounds/389804/) | krnash | Shattering Glass.wav | CC0 1.0 |
| [655875](https://freesound.org/people/KALeigh0218/sounds/655875/) | KALeigh0218 | Glass Shattering.wav | CC0 1.0 |
| [624150](https://freesound.org/people/markdalderup/sounds/624150/) | markdalderup | snapped wood | CC0 1.0 |
| [616858](https://freesound.org/people/TRP/sounds/616858/) | TRP | Wood, banging, breaking (2012).wav | CC0 1.0 |
| [109359](https://freesound.org/people/SoundCollectah/sounds/109359/) | SoundCollectah | wood breaking.aiff | CC0 1.0 |
| [426850](https://freesound.org/people/Bibow/sounds/426850/) | Bibow | Steel, hollow pipe on concrete, 8 impacts | CC0 1.0 |
| [587443](https://freesound.org/people/SamsterBirdies/sounds/587443/) | SamsterBirdies | Scrap metal dropping / crashing | CC0 1.0 |
| [613466](https://freesound.org/people/rifualk/sounds/613466/) | rifualk | iron hitting concrete | CC0 1.0 |
| [683774](https://freesound.org/people/Elements-Library/sounds/683774/) | Elements-Library | Hard Impact on Concrete | CC0 1.0 |
| [452647](https://freesound.org/people/kyles/sounds/452647/) | kyles | metal heavy drag concrete oil drum.wav | CC0 1.0 |
| [104361](https://freesound.org/people/RutgerMuller/sounds/104361/) | RutgerMuller | Metal Pipe Scraped on Concrete in Basement.aif | CC0 1.0 |
| [262603](https://freesound.org/people/EricTuten/sounds/262603/) | EricTuten | Bike Tire on Cement.wav | CC0 1.0 |
| [545544](https://freesound.org/people/rsellick/sounds/545544/) | rsellick | kettlebell on concrete rock stone metal drag impact.wav | CC0 1.0 |

Exact per-clip metadata and SHA-256 checksums are preserved in [`addons/simcade_destruction/audio/bank.json`](addons/simcade_destruction/audio/bank.json).

---

## 4. Original First-Party Assets (MIT License — YepsiQ)

- **Representative CarFab Vehicles (`demo/assets/vehicles/`):** `CF_05.glb`, `CF_08.glb`, `CF_14.glb`, `CF_J01_V3.glb` — original procedural/modeled vehicles authored by YepsiQ.
- **ModFactory Aftermarket Body Kits (`demo/assets/kits/`):** 18 GLBs across 6 modular slots (`FrontBumper`, `RearBumper`, `SideSkirt_L`, `SideSkirt_R`, `Spoiler`, `Hood`) for `CF_05`, `CF_08`, and `CF_14` — authored by YepsiQ.
- **Six-Way Lit Particle Atlases (`addons/simcade_dirt/fx/positive.png`, `negative.png`):** Original OpenVDB smoke/dust/spray renders created in Blender by YepsiQ.
- **Engine Bay Detail Texture (`addons/simcade_destruction/runtime08/power_unit.png`):** Original texture authored by YepsiQ.
