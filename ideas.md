# Cosmic Space & Plasma (`com.reesedrjones.cosmicspace`) — Performance Roadmap & Ideas

Optimization ideas, empirical findings, and architectural roadmap for reducing GPU utilization and power draw on high-refresh multi-monitor setups (such as **4K @ 240 Hz + 1080p @ 144 Hz**).

---

## 0. Empirical GPU Telemetry & Key Takeaways

### Observed Dual-Monitor Telemetry (`4K @ 240 Hz` + `1080p @ 144 Hz`)

| Build | P-State | Core Clock | Mem Clock | Board Power | Reported GPU % | Visual Quality |
| --- | --- | --- | --- | --- | --- | --- |
| **Static Mode (`RenderMode = 0`)** | `P8` | `210 MHz` | `405 MHz` | `~36.2 W` (`36.04–37.34 W`) | `0–1 %` | Crisp native 4K |
| **Baseline (`62820d7`)** | `P5` | `675–690 MHz` | `810 MHz` | `~45.8 W` (`45.59–46.06 W`) | `34–42 %` | Smooth / banding-free |
| **8-bit FBM LUT Experiment** | `P5` | `525–555 MHz` | `810 MHz` | `~43.9 W` (`43.74–44.01 W`) | `33–44 %` | Visible 4K banding (reverted) |
| **Stage B (`f4c3f02`, Phase 2C-2)** | `P5` | `495–510 MHz` | `810 MHz` | `~44.1 W` (`43.91–44.39 W`) | `32–41 %` | Smooth / banding-free |
| **Stage B+ (`ee5b09c`, `Auto` 20+20 FPS)** | `P5` | `255 MHz` | `810 MHz` | `~42.0 W` (`41.93–42.08 W`) | `36–39 %` | Smooth / banding-free |
| **Stage B+ (`09b2467`, `Auto` 20+20 FPS, anti-phase QML)** | `P5` | `225 MHz` | `810 MHz` | `~42.0 W` (`41.84–42.10 W`) | `35 %` | Smooth / banding-free |

### Critical Findings From That Comparison

1. **~75–80% of the GPU load is NOT cloud FBM math:**
   Cutting cloud FBM texture fetches by 5×–10× only lowered `P5` core clock by **~19%** (`~685 → ~545 MHz`) and total board power by **~1.9 W** (`45.8 → 43.9 W`), without dropping out of `P5` (`810 MHz` memory clock remained pinned).
   This proves the dominant GPU cost on `4K @ 240 Hz + 1080p @ 144 Hz` comes from **per-frame full-resolution `composite.frag` + reading the `41.5 MB` native star FBOs + continuous KWin Wayland compositing / `P5` clock lock**.
2. **8-bit `RGBA8` FBOs cannot store smooth FBM or LUT outputs:**
   Qt Quick `ShaderEffectSource` allocates 8-bit `RGBA8` offscreen textures (`256` integer levels). Smooth FBM values cluster in `[0.25, 0.75]`, leaving only ~128 quantization steps across wide cloud waves—creating visible contour terraces on 4K displays. Keeping `noise_lut.frag` as 1-octave lattice white noise interpolated in `float32` eliminates quantization banding. (A pre-baked FBM atlas would require `RGBA16F` via a C++ `QQuickTextureFactory` / RHI plugin.)
3. **Preserve single-sample blue-noise TPDF IGN dithering:**
   Replacing single-sample Interleaved Gradient Noise (`sqrt` TPDF mapping) with a 2-tap difference (`ign1 - ign2`) breaks IGN's screen-space blue-noise distribution and introduces low-frequency comb-filter banding in dark gradients.
4. **In-phase dual-monitor commits spike `P3` (`5001 MHz` VRAM) at `30+30 FPS`:**
   Firing both `4K` and `1080p` monitors on the exact same millisecond via `SharedClock.js` doubled instantaneous VRAM write bursts, causing `P5 (810 MHz) <-> P3 (5001 MHz, ~71 W)` memory clock hunting even though core load dropped to `~79 MHz-equiv`. Replacing `SharedClock.js` with a pure-QML wall-clock anti-phase staggered `Timer` separates each monitor's commits by `period / screenCount` without inter-monitor state.

### Quick A/B Diagnostic Matrix

Before building Phase 2 branches, isolate *where* the remaining ~44 W originates:

1. **Static Baseline (`RenderMode = 0`):** Measure `P-state` and watts with Static mode on both monitors to see the true zero-animation display/compositor floor.
2. **FPS Cap vs. VSync (`FpsLimit`):** Confirm neither monitor is set to `VSync (0)` (`FrameAnimation` at `240 Hz + 144 Hz` drives ~2.3B composite pixels/sec + 384 full-screen Wayland damage commits/sec). Compare `15 FPS`, `24 FPS`, and `30 FPS`.
3. **Cloud Quality Sweep (`25%` vs. `100%`):** Confirms remaining sensitivity to cloud FBO resolution vs. full-4K `composite.frag` bandwidth.
4. **Per-Scene Isolation (`Preset = 0`, `1`, `2`):** Compare Nebula, Event Horizon, and Aurora individually.

---

## 1. Phase 1 — Implemented Zero-Regression Shader & Pipeline Optimizations

These optimizations keep full `float32` FBM gradients and blue-noise TPDF dithering intact:

- **No redundant `mod()` in `vnoise4()`:** Removed `mod(floor(p), 256.0)` from `vnoise4()` across all three cloud shaders (`cosmic_nebula.frag`, `event_horizon.frag`, `deep_aurora.frag`), relying directly on `noiseLutSource`'s hardware `Repeat` wrapping.
- **Trimmed `float32` FBM octaves:**
  - `cosmic_nebula.frag`: Replaced 5-octave warps (`q`, `r`, `dustNoise`) with 3-octave `float32` FBM (`fbm3_2`, `fbm3`) and 4-octave `cloudBase`/`cloudDetail`/`ridgedFbm4` (40 → **27** `vnoise4` calls).
  - `event_horizon.frag`: Replaced 4-octave warp fields with `fbm3`, tightened lensed-arch culling (`rScreen < 0.80` → `0.62`, ~40% area reduction), and tightened accretion-disk outer bound (`0.965` → `0.93`).
  - `deep_aurora.frag`: Trimmed 5-octave 1D warps/sub-Nyquist `raysFine` to 3 octaves (`fbm3`), trimmed `raysCoarse`/`mist` to 4 octaves (`fbm4`), tightened curtain vertical culling (`curtainHeight * 6.5` → `4.2`), and tightened Milky Way dust veil bounds (`abs(dustRot.y) < 1.2` → `0.92`).
- **Full-4K Overdraw & Composite Cleanup (`composite.frag` & `CosmicShaderView.qml`):**
  - Set `blending: false` on `liveBaseComposite`, `slot0Composite`, and `slot1Composite`, and hid the fallback `Rectangle` once `_initialBakeComplete` is true (`visible: !root._initialBakeComplete`).
  - Hoisted `pow(..., 1.25)` uniform gamma boosting from per-pixel shaders into QML (`gammaBoostColor` / `linearColorForStaticStep`).
  - Guarded star decoding/twinkle in `composite.frag` with one-sided `if (starSample.a > 0.0)` + branchless smooth-triangle twinkle wave (skipping star work on ~95% empty-sky warps).
  - Scoped Scene 1's photon-ring math in `composite.frag` to `rScreen > rShadow - 0.01 && rScreen < 0.30` (~15% of 4K screen area).
  - Retained single-sample blue-noise TPDF IGN dithering (`sqrt` TPDF mapping) for banding-free dark gradients.

---

## 2. Phase 1.5 — Quick Pipeline & Multi-Monitor Tweaks (Highest Immediate ROI)

1. **Eliminate Full-4K `composite.frag` Bandwidth / Star Texture Reads (See Phase 2C first!)**
2. **Lower the `540 px` Cloud Height Floor on 1080p (`CosmicShaderView.qml` `liveCloudHeight`):**
   - Currently `Math.max(Math.min(physHeight, 540), Math.round(physHeight * clampedCloudScale))` forces a `1920×1080` secondary monitor to render clouds at `960×540` (50% scale) even when `25%` or `33%` is selected.
   - Lowering the floor to `270` or `360` lets secondary 1080p displays honor `25%`/`33%`.
3. **Single-Pass Auto-Cycle Transitions (`composite.frag` + `CosmicShaderView.qml`):**
   - Blend `uCloudTex` and `uNextCloudTex` inside a single `composite.frag` pass during crossfades instead of executing two full-4K composite passes simultaneously.
4. **Cross-Monitor Fullscreen & Power-Saver Auto-Pause (`main.qml`):**
   - Add an option to pause *all* monitors whenever *any* fullscreen game/app is active on any display, and optionally pause or switch to `Static` on battery/power-saver profiles.
5. **Scene-Adaptive "Smart / Auto" FPS Cap:**
   - Throttle slow scenes (`Cosmic Plasma Nebula` at `uTime * 0.042`) to `15–20 FPS` and `Deep-Space Plasma Aurora` to `20–24 FPS`, while letting `Event Horizon Vortex` run at `24–30 FPS`.

---

## 3. Phase 2 — Wholesale Game-Engine & Architectural Techniques (Prioritized by Telemetry)

Because telemetry showed ~80% of GPU load sits in **full-resolution compositing, VRAM bandwidth, and compositor frame rate**, architectural items targeting those bottlenecks come **first**:

### Priority 1 (Option C1 / C2): Eliminate the 41.5 MB Native Star Texture Read & Full-4K `composite.frag`

Currently `starBakeNormal` / `starBakeDeflected` allocate `3840×2160` (`33.2 MB`) + `1920×1080` (`8.3 MB`) = **`41.5 MB`**, and `composite.frag` reads every texel across **10.4M pixels/frame** even though ~95% of pixels are empty sky (`starSample.a == 0`).

1. **Option C1 — L2-Cache-Resident Repeating Dual-Scale Star Tile (`512×512`, ~1 MB):**
   - Bake a seamless `512×512` RGBA star tile once at startup (`stars_bake.frag` with toroidal cell wrapping).
   - Sample at 2 rotated/coprime scales inside `composite.frag` (applying Event Horizon gravitational deflection directly to sample UVs).
   - Shrinks star VRAM & per-frame texture bandwidth by **~40×** (`41.5 MB → 1 MB`) so stars stay hot in GPU L2 cache while preserving native-4K pinpoint sharpness and per-star twinkle.
2. **Option C2 — True Star Billboard Sprites (`QtQuick.Particles` `ImageParticle` / Quad Batch) + Drop Full-4K `composite.frag`:**
   - Pre-bake a tiny `64×64` star+spike sprite texture and render ~1,500–2,500 additive star quads (`~0.4M` shaded pixels vs. `10.4M`, **~25× less fillrate**).
   - Move ACES tone-mapping + dithering into the cloud FBO (or run dithering at native resolution only if upscaling 8-bit dither causes banding—test carefully at 4K!) so Qt Quick's fixed-function textured quad upscales the `33%` cloud FBO for Nebula & Aurora with **zero full-4K `composite.frag` pass**.
   - For **Event Horizon Vortex** (`Scene 1`), isolate the native-res shadow mask + photon ring to a centered `ShaderEffect` bounding box (`~0.60 × height` square = **~15% of a 16:9 4K screen**).
   - *Tradeoffs:* Dust-lane star attenuation in Scene 0 and foreground disk star occlusion in Scene 1 require either additive overlay or a back/front layer split.

### Priority 2 (F): Multi-Monitor Compositor Cadence & `P5 → P8` Power State Floor

Updating two full-screen Wayland wallpaper surfaces (`3840×2160` + `1920×1080`) on separate QML `Timer`s forces KWin Wayland to composite full-screen damage continuously and often pins NVIDIA GPUs in `P5` (`~44 W` floor).

- Benchmark **Static mode**, **15 FPS**, **20 FPS**, **24 FPS**, and **30 FPS** with `nvidia-smi dmon` / `nvtop` to determine whether `P5` lock comes from shader duration or simply *any* continuous `15–30 Hz` Wayland damage commit.
- Synchronize multi-monitor wall-clock tick phases (or drive a single tick cadence) so KWin wakes once per frame instead of out-of-phase across two monitors.

### Priority 3 (A): Deformed Ribbon Meshes (`GridMesh` + Custom `.vert.qsb`) for Deep-Space Plasma Aurora

Games (*Skyrim*, *The Long Dark*, *Flight Simulator*) render auroras as **ribbon geometry**, not full-screen pixel loops.

- Replace the full-screen `deep_aurora.frag` pass with a simple backdrop + **4 `ShaderEffect` items** using `mesh: GridMesh { resolution: Qt.size(96, 1) }` (~388 vertices total across 4 curtains) and additive blending.
- Evaluate `spineY` (`sin` + `cos` + `foldWarp` in vertex shader) per column and place top/bottom vertices strictly along each curtain ribbon.
- GPU rasterizer skips **100% of empty sky pixels** automatically, and the fragment shader only evaluates `crispRim` + `softRim` + 2 FBM ray lookups—rendering **directly at native 4K** while **15×–30× faster AND sharper** (no `33%` cloud blur on `crispRim`).

### Priority 4 (B): Dual-Phase Flow-Map Advection (Nebula & Event Horizon) — Requires `RGBA16F` or High-Contrast Mask Storage

- Avoid baking smooth low-contrast FBM into `RGBA8` FBOs (causes 4K contour banding).
- Only pursue startup-baked flow-map advection if either:
  1. Using a small C++ QML `RGBA16F` (`half-float`) texture provider, **or**
  2. Storing high-contrast post-`smoothstep`/normalized masks + dithering inside the baked atlas rather than raw `[0.25, 0.75]` FBM scalar heights.

### Priority 5 (D / E): Temporal Keyframe Decoupling & Hardware Video

- **Temporal Keyframe Decoupling (D):** Render slow Nebula clouds at 4–8 FPS into ping-pong FBOs and crossfade at 24–30 FPS (only helps if cloud pass is still significant after Priority 1).
- **Pre-Rendered HW-Decoded Video (E):** Lowest 3D GPU load via `NVDEC`/`VA-API`, but sacrifices live 4-color palettes, Color Balance, Rotate Colors, Star Density, Center Offset drag, and adds 50–200 MB of 10-bit video assets (or 8-bit dark banding).

---

## 4. Recommended Branching & Benchmarking Order

1. **Measure current baseline first:** Check `Static` mode, `15 FPS` vs `30 FPS`, and `Cloud Quality 25% vs 100%` on your dual-monitor setup.
2. **`perf/star-tile-l2` (Option C1):** Replace `41.5 MB` native star FBOs with a `512×512` L2-resident repeating star tile.
3. **`perf/phase1.5-tweaks`:** Lower the `540 px` 1080p cloud floor, add single-pass transition composite, and add cross-monitor fullscreen pause.
4. **`perf/aurora-ribbon-mesh` (Phase 2A):** Convert Deep-Space Plasma Aurora to 4 `GridMesh` + `.vert.qsb` ribbons at native 4K.
5. **`perf/star-sprites-no-composite` (Option C2 — merged into `main`):** Billboard star sprites (`StarFieldSprites.qml`) + dropping full-4K `composite.frag` in Live mode + tight bounding-box photon ring (`event_horizon_ring.frag`, `rScreen < 0.25`) + opaque single-pass `cloud_blit.frag` + 4-channel `vnoise4` FBM packing + pure-QML wall-clock anti-phase staggered `Timer` (with Auto Scene-Adaptive `15–20 FPS` and `60 FPS` hard cap) + lowering the 1080p `540 px` cloud height floor.
