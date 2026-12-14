# OpenFPV

A clean, modular, open-source FPV drone simulator built with **Godot 4.8**
(GDScript) and a **240 Hz physics tick**. Fly a simulated 5-inch freestyle quad
over a natural daytime field in first person, with a minimalist Betaflight-style
white OSD and a clean tabbed settings overlay.

No physical radio is required: OpenFPV includes a keyboard + mouse fallback and
automatically switches to it when no USB controller is connected.

---

## Features

### Main Menu
- Minimalist sage-green / dark-slate gradient backdrop with a bold **OpenFPV**
  title and three crisp rectangular buttons: **Fly**, **Settings**, **About**.
- Live 3D preview of a 5-inch freestyle quadcopter on a transparent SubViewport.
- **Settings** opens a clean tabbed overlay: **Input & Calibration**, **Rates**
  and **Drone Presets**.
- **About** lists project information and controls.
- Menu edits (rates, drone preset, camera tilt) carry into the flight scene;
  input settings and calibration are persisted by `InputProvider`.

### Flight model
- `RigidBody3D` quad on Jolt Physics at 240 Hz.
- Four independently spooled motors with separate spin-up/spin-down time constants.
- X-quad motor mixer with **air-mode** headroom allocation, so attitude control
  remains available at every throttle position (including zero).
- Yaw from propeller drag reaction torques, not an artificial "yaw force".
- Quadratic aerodynamic drag (linear and angular).
- Simulated 1S/4S/6S LiPo pack: capacity drain, internal-resistance sag and a
  loaded voltage readout.
- Four editable drone presets: Tiny Whoop 65, Cinewhoop 3", Freestyle 5", Long
  Range 7".
- Adjustable FPV camera uptilt (0–60°) and an instant reset to the launch pad.

### Rates
- **Betaflight Actual** and classic **Betaflight** rate curves implemented from
  the same equations as Betaflight's `rc.c`:
  - Actual: center rate, max rate, expo.
  - Betaflight: RC rate (including the >2.0 incremental term), super rate, expo.
- Per-axis Roll/Pitch/Yaw tuning with a live curve preview.
- Input is clamped to `[-1, 1]`, outputs are target angular velocities in deg/s.

### Input
- USB HID radio / gamepad axes with per-gimbal deadzone, inversion and
  Mode 1 / Mode 2 mapping.
- Interactive guided axis calibration:
  - auto-detects which raw axis each physical stick movement uses,
  - captures positive/negative endpoints and center,
  - saves the result to `user://openfpv_input.cfg`.
- Manual HID axis/inversion mapping in the calibration panel.
- Keyboard + mouse fallback:
  - WASD controls the left gimbal,
  - arrow keys control the right gimbal,
  - hold **right mouse button** and move the mouse to steer the right stick,
  - keyboard throttle springs back to the current drone's hover throttle.
- Automatic fallback when no joystick is connected; switch manually with the
  **Input source** button or `F2`.

### Freestyle Field & HUD
- Natural daytime meadow: textured grass/dirt ground with a winding trail,
  procedural sky, warm sun, trees, rocks, bushes, grass tufts, matte launch pad,
  concrete blocks and a small open corrugated-metal shed to fly through.
- Free flight only — no race gates, lap timer or checkpoint logic.
- Minimal white Betaflight-style OSD with dark text outlines: battery voltage +
  per-cell voltage, speed in km/h, ARMED / DISARMED status and an optional
  compact white stick overlay.
- `Esc` opens a matte pause menu with Resume, Settings and Main Menu. Settings
  reuses the same tabbed Input & Calibration / Rates / Drone Presets panel.

---

## Quick start

1. Install **Godot 4.8** (Forward+).
2. Open this folder as a project in Godot, or run:
   ```sh
   godot --path .
   ```
3. The main scene is `scenes/MainMenu.tscn` (configured in `project.godot`).
   Press **Fly** to load the freestyle field.
4. Press **Q** to arm and **R** to reset. If no controller is present, the
   keyboard fallback is selected automatically.

### Controls

| Action | Input |
|---|---|
| Arm / disarm | `Q` |
| Instant reset to launch pad | `R` |
| Pause menu | `Esc` |
| Settings (in flight) | `Tab` or pause menu |
| Axis calibration wizard | `C` or Settings |
| Switch input source (HID / keyboard) | `F2` or Settings |
| Show / hide OSD | `H` |
| Left gimbal | `W` `A` `S` `D` |
| Right gimbal | Arrow keys |
| Mouse steering (fallback) | Hold **RMB** and move the mouse |

Mode 2 (default): left stick = throttle/yaw, right stick = pitch/roll.  
Mode 1: left stick = pitch/yaw, right stick = throttle/roll.

### Setting up a USB radio

1. Connect the radio/gamepad and select **USB HID** in Settings → Input & Calibration.
2. Select the correct **Mode 1 / Mode 2** for the transmitter.
3. Click **Calibrate Axes...** (or press **C**) and follow the 12 guided captures.
   - Each gimbal gets: full positive direction, full negative direction, center.
   - The moving raw HID axis is detected automatically; no axis numbers need to
     be guessed.
   - A throttle stick has no spring: move it to mid-travel for the center step.
4. The calibration is saved immediately. Use **Cancel** to discard a run.

Manual axis and inversion controls are available before a capture starts. The
configuration file is `user://openfpv_input.cfg` (on Windows:
`%APPDATA%\Godot\app_userdata\OpenFPV\openfpv_input.cfg`).

---

## Project layout

```
scenes/
  MainMenu.tscn              Main scene: gradient menu + 3D quad preview + InputProvider
  TestArena.tscn             Natural daytime freestyle field (ground, sky, decor, quad, HUD)
scripts/
  input/InputProvider.gd     HID, Mode 1/2, deadzone, inversion, calibration state
  physics/BetaflightRates.gd Actual + Betaflight rate equations
  physics/QuadPhysics.gd     4-motor rigid-body quad, rate loop, drag, LiPo
  settings/FlightSettings.gd Shared in-session rates / preset / tilt between scenes
  ui/MainMenu.gd             Main menu layout, About overlay, Settings overlay
  ui/QuadPreview.gd          Procedural 3D quadcopter model + preview lighting/camera
  ui/SettingsPanel.gd        Reusable tabbed settings panel (Input, Rates, Drone)
  ui/FPVHud.gd               Minimal white OSD, pause menu and in-flight settings
  ui/AxisCalibrationWizard.gd Guided HID calibration overlay
  ui/StickIndicator.gd       Compact white gimbal stick overlay widget
  ui/RateCurveGraph.gd       Live rate-curve preview
  ui/UiStyle.gd              Shared matte theme, fonts, colors, style boxes
  world/TestArena.gd         Flight scene wiring, reset, preset/calibration handling
  world/ArenaDecor.gd        Meadow ground, launch mat, blocks, trees, shed, scatter
  world/ProceduralTextures.gd Runtime grass/dirt/concrete/metal/bark/carbon textures
tests/
  test_rates.gd              Headless rate-equation unit tests
  test_smoke.gd              Main menu, field, OSD, physics, reset and calibration tests
assets/
  fonts/                     Rajdhani + Share Tech Mono (SIL OFL 1.1)
  shaders/menu_background.gdshader
  shaders/meadow_ground.gdshader
```

### Extending

- **Change rates:** edit the sliders in Settings → Rates or the defaults in
  `scripts/physics/BetaflightRates.gd`.
- **Add a drone:** add a dictionary to `DRONE_PRESETS` in `QuadPhysics.gd`; the
  settings panel builds its preset list from the same array.
- **Customize the field:** environment/ground settings live in
  `scenes/TestArena.tscn`; ground shader is `assets/shaders/meadow_ground.gdshader`;
  obstacles and scatter are generated in `scripts/world/ArenaDecor.gd`.

---

## Tests

Run the headless test suites after importing the project:

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/test_rates.gd
godot --headless --path . --script res://tests/test_smoke.gd
```

`test_rates.gd` checks the published Actual/Betaflight curve values, symmetry,
clamping and monotonicity. `test_smoke.gd` checks the Main Menu (3D preview,
buttons, Settings/About overlays), the natural field (no gates/lap logic,
obstacles, meadow material), the stripped white OSD and pause/settings menu,
plus Mode 1/2 mapping, hover thrust, motor/rate response, reset and calibration
safety disarm.

---

## Notes / limitations

- The flight mode is acro/rate-only; no angle, horizon, GPS rescue or altitude
  hold is implemented.
- The LiPo model is a gameplay approximation, not a battery-chemistry simulator.
- No audio or video-transmission degradation is simulated.
- Rate equations are implemented for compatibility with Betaflight tuning
  conventions; this project is not affiliated with or endorsed by Betaflight.

## License

Code and original assets: **MIT** — see [LICENSE](LICENSE).

Bundled fonts are distributed under the **SIL Open Font License 1.1**:
- Rajdhani — `assets/fonts/OFL-Rajdhani.txt`
- Share Tech Mono — `assets/fonts/OFL-ShareTechMono.txt`
