# 8BitDo 3.5mm to USB-C HID Adapter (`button-adapter`)

Compact, screwless, 3D-printed inline USB-C HID adapter box for **8BitDo Dual Super Buttons** and **8BitDo Super Stick**, powered by a **Seeed Studio XIAO RP2040** running **QMK / Vial**.

## Finalized Architecture Summary

| Category | Finalized Decision |
| :--- | :--- |
| **3.5mm Ports** | **3 × 3.5mm TRS Stereo Panel-Mount Jacks** (6 digital GPIOs + shared GND) — 1× Dual Super Buttons + 1× Super Stick |
| **MCU Board** | **Seeed Studio XIAO RP2040** (`21.0 × 17.8 mm`, USB-C, flat back, future-compatible with XIAO nRF52840) |
| **3.5mm Jack (Primary)** | **`PJ-392A` M6×0.5 Rear-Mount 3.5mm TRS Stereo Jack** (`Ø 6.0 mm` M6 thread, `4.5 mm` thread len, outer knurled nut `Ø 8.0 × 1.8 mm`, inner body `Ø 8.0 × 11.8 mm` + `6.5 mm` lugs) |
| **3.5mm Jack Spacing** | **Asymmetric Pitch (`15.5 mm / 11.9 mm`)** — `J1` (`-13.7 mm`) for single Dual Super Buttons plug; `J2–J3` (`+1.8 / +13.7 mm`, `11.9 mm` pitch w/ `Ø 6.45 mm` self-centering holes) locked to **8BitDo Super Stick rigid dual-plug** |
| **3.5mm Jack (Alternates)** | **Amazon M8 TRS** (`amazon_m8_trs`), **Switchcraft `35PRM3`** (`switchcraft_35prm3`), & **Tensility `54-00081`** (`tensility_54_00081`) — all built into `cad/enclosure.py` presets |
| **Firmware** | **QMK / Vial** — instant browser remapping (`vial.rocks`), no USB mass-storage drive popup, dual-layer **macOS / Windows** switching with onboard WS2812B RGB LED indicator |
| **Enclosure Layout** | **L2 Inline Pass-Through** — 3× 3.5mm TRS jacks on one end, 1× USB-C on the opposite end (**`53.4 × 62.0 × 21.6 mm`** with `12×3 mm` magnets, or **`53.4 × 62.0 × 20.0 mm`** without magnets) |
| **Enclosure Fastening** | **Screwless Cantilever Snap-Fit Lid** (4× 45°-ramped support-free clips + 2× side pry notches + 5-min test coupon — print-verified!) |
| **Enclosure Features** | `BOOT` & `RESET` guided pinholes, engraved `1 / 2 / 3` + `R / B` labels, WS2812B LED light tunnel, toggleable 4× bottom `12 × 3 mm` neodymium magnet recesses |

## 3D Enclosure Visual Preview (`build123d`)

| Orthographic Views (Top / Bottom / Interior / Ports) | Isometric Assembly, Print Orientation & 5-Min Test Coupon |
| :---: | :---: |
| ![Orthographic Views](cad/renders/01_orthographic_views.png) | ![Isometric Open & Closed](cad/renders/02_isometric_open_closed.png) |

| Exact B-Rep Cross-Section Blueprints | Zoomed Details (Snap-Fit / Magnet Pocket / USB-C Recess) |
| :---: | :---: |
| ![Cross-Section Blueprints](cad/renders/03_cross_sections.png) | ![Detail Zooms](cad/renders/04_detail_zooms.png) |

## Documentation & CAD Map

- [`docs/DESIGN_SPEC.md`](docs/DESIGN_SPEC.md) — Finalized system architecture, electrical topology, pin map, and QMK/Vial dual-OS keymap spec.
- [`docs/BOM.md`](docs/BOM.md) — Verified US sourcing Bill of Materials with `PJ-392A` M6 TRS primary jack and alternates.
- [`docs/WIRING_AND_ASSEMBLY.md`](docs/WIRING_AND_ASSEMBLY.md) — Pin-to-jack wiring table, ASCII schematic, Super Stick self-centering nut-tightening guide, soldering sequence, and bench verification steps.
- [`docs/CAD_HANDOFF_SPEC.md`](docs/CAD_HANDOFF_SPEC.md) — Mechanical & parametric specification for `build123d`.
- [`cad/enclosure.py`](cad/enclosure.py) — Parametric `build123d` source script (supports `pj392a_m6_trs`, `amazon_m8_trs`, `switchcraft_35prm3`, `tensility_54_00081`, and `custom` presets).
- [`cad/verify_and_render.py`](cad/verify_and_render.py) — Automated B-Rep collision check, STL manifold verification, and cross-section blueprint renderer.
- `cad/export/` — Print-ready support-free `.stl` files (`bottom_tray.stl`, `bottom_tray_no_magnets.stl`, `top_lid.stl`, `snap_fit_test_coupon.stl`) and `.step` files (`assembly_preview.step`, etc.).
- `cad/renders/` — Orthographic, isometric, cross-section, and detail zoom engineering inspection sheets.
- [`firmware/README.md`](firmware/README.md) — QMK / Vial flashing, LED color legend, and `vial.rocks` setup guide.
- [`firmware/keyboards/button_adapter/`](firmware/keyboards/button_adapter/) — QMK / Vial keyboard definition for Seeed Studio XIAO RP2040 (`keyboard.json`, `button_adapter.c`, `keymaps/vial/`, `keymaps/default/`).
- [`.github/workflows/build-firmware.yml`](.github/workflows/build-firmware.yml) — Automated GitHub Actions workflow that builds and uploads `button_adapter_vial.uf2` and `button_adapter_default.uf2`.
- [`hammerspoon/button_adapter.lua`](hammerspoon/button_adapter.lua) — macOS Hammerspoon host module (`F13`–`F18`): Normal Mode (Left: app-aware voice input, Right: `Enter`), automatic Meeting Mode (Left: Google Meet Mute, Right: Raise Hand), and Spaces/Mission Control.
- [`docs/HOST_INTEGRATION.md`](docs/HOST_INTEGRATION.md) — Shared `F13`–`F18` HID key contract, macOS Hammerspoon setup, Windows zero-software shortcuts (`Ctrl+M` + `Enter`), and transitional 8BitDo keyboard setup.

## Host-Side Daily Workflow

| Input | macOS (Layer 0 `F13`–`F18` → [Hammerspoon](hammerspoon/button_adapter.lua)) | Windows (Layer 1 — Direct Hardware HID) |
| :--- | :--- | :--- |
| **Left Button (`F17`)** | **Normal (0ms):** Antigravity Native/Web Tab (`Ctrl+M` tap/PTT), Claude CLI (hold `Space`), Claude Desktop (AX mic), Fallback (hold `Fn` PTT) · **In Meeting:** Tap = Toggle Mute, Hold = **Force Mute** (+ live Menubar `🔴 MIC LIVE` / `🔇 MUTED`) | **`Ctrl + M`** (Antigravity voice toggle) |
| **Right Button (`F18`)** | **Normal:** **`Enter`** (send right after dictation) · **In Meeting:** Toggle Raise Hand (`Ctrl+Cmd+H`) | **`Enter`** (send right after dictation) |
| **Super Stick** | `F13`/`F15` Mission Control / App Exposé · `F14`/`F16` Prev / Next Space | `Win+Tab` / `Win+D` · `Ctrl+Win+←/→` Virtual Desktops |

See [`docs/HOST_INTEGRATION.md`](docs/HOST_INTEGRATION.md) for full installation steps (`~/.hammerspoon/init.lua`) and transitional 8BitDo keyboard usage.

## Project Roadmap

- [x] **Phase 1: Requirements & Hardware Spec Finalization** — Locked MCU, 3.5mm TRS jacks, QMK/Vial architecture, L2 inline screwless enclosure spec, US BOM, and wiring guide.
- [x] **Phase 2: Parametric 3D CAD Enclosure (`build123d`)** — Built `cad/enclosure.py`, verified `0.0000 mm³` collision against official Seeed XIAO RP2040 STEP + jack/magnet keep-outs, and exported print-ready `.stl`/`.step` files.
- [x] **Phase 3: QMK / Vial Firmware & CI** — Generated QMK/Vial keyboard definition for XIAO RP2040 (`direct_pins`), dual-OS macOS (`F13`–`F18`) / Windows (`Ctrl+M` + `Enter`) layers, WS2812B layer indicator, and GitHub Actions `.uf2` build workflow.
- [x] **Phase 3.5: Host Integration** — Added macOS Hammerspoon module (`hammerspoon/button_adapter.lua`) and cross-platform workflow guide (`docs/HOST_INTEGRATION.md`).
- [ ] **Phase 4: Bench Assembly & Validation** — Print enclosure, solder harness, flash `.uf2`, verify all 6 inputs via Vial Matrix Tester.
