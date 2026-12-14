# OpenFPV

A clean, modular, open-source FPV drone simulator built with **Godot 4.8**
(GDScript) and a **240 Hz physics tick**. Fly a simulated 5-inch freestyle quad
through a five-gate test arena in first person, with a Betaflight-style OSD and a
live tuning/calibration panel.

No physical radio is required: OpenFPV includes a keyboard + mouse fallback and
automatically switches to it when no USB controller is connected.

---

## Features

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
  **INPUT SOURCE** button or `F2`.

### Arena & HUD
- Textured, tileable grid ground and procedural sky/lighting.
- Five pass-through race gates with directional checkpoint detection (wrong-way
  and out-of-order crossings are ignored).
- Lap timer, last/best lap, next-gate status and checkpoint feedback.
- Betaflight-inspired OSD: battery voltage and per-cell voltage, speed,
  throttle %, arm state, input source, Mode 1/2 live gimbal sticks.
- Collapsible Tuning & Calibration panel (Tab) with Input, Rates and Drone tabs.

---

## Quick start

1. Install **Godot 4.8** (Forward+).
2. Open this folder as a project in Godot, or run:
   ```sh
   godot --path .
   ```
3. The main scene is `scenes/TestArena.tscn` and is already configured in
   `project.godot`.
4. Press **Q** to arm and **R** to reset. If no controller is present, the
   keyboard fallback is selected automatically.

### Controls

| Action | Input |
|---|---|
| Arm / disarm | `Q` |
| Instant reset to launch pad | `R` |
| Tuning & calibration panel | `Tab` |
| Axis calibration wizard | `C` |
| Switch input source (HID / keyboard) | `F2` or the Input tab button |
| Show / hide HUD | `H` |
| Left gimbal | `W` `A` `S` `D` |
| Right gimbal | Arrow keys |
| Mouse steering (fallback) | Hold **RMB** and move the mouse |

Mode 2 (default): left stick = throttle/yaw, right stick = pitch/roll.  
Mode 1: left stick = pitch/yaw, right stick = throttle/roll.  
Gate order: **1 → 2 → 3 → 4 → 5**; passing Gate 1 starts the lap timer.

### Setting up a USB radio

1. Connect the radio/gamepad and select **USB HID** in the Input tab.
2. Select the correct **Mode 1 / Mode 2** for the transmitter.
3. Press **C** (or *Calibrate Axes*) and follow the 12 guided captures.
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
  TestArena.tscn             Main playable scene (ground, sky, gates, quad, HUD)
scripts/
  input/InputProvider.gd     HID, Mode 1/2, deadzone, inversion, calibration state
  physics/BetaflightRates.gd Actual + Betaflight rate equations
  physics/QuadPhysics.gd     4-motor rigid-body quad, rate loop, drag, LiPo
  ui/FPVHud.gd               OSD + collapsible Tuning & Calibration panel
  ui/AxisCalibrationWizard.gd Interactive guided HID calibration overlay
  ui/StickIndicator.gd       Live gimbal stick widget
  ui/RateCurveGraph.gd       Live rate-curve preview
  ui/UiStyle.gd              Shared theme, fonts, colors, style boxes
  world/TestArena.gd         Wiring, lap timer, checkpoint ordering
  world/PassThroughGate.gd   Gate visuals and directional crossing detection
  world/ArenaDecor.gd        Launch pad and light pylons
tests/
  test_rates.gd              Headless rate-equation unit tests
  test_smoke.gd              Scene, physics, reset, lap and calibration tests
assets/
  fonts/                     Rajdhani + Share Tech Mono (SIL OFL 1.1)
  shaders/gate_field.gdshader
  textures/grid_ground.png
```

### Extending

- **Add a gate:** add another `PassThroughGate` Area3D under `Gates` in
  `TestArena.tscn`, set `gate_number`, position, rotation and `frame_color`.
  Gates are sorted by number and must be flown in order.
- **Change rates:** edit the sliders in the RATES tab or the defaults in
  `scripts/physics/BetaflightRates.gd`.
- **Add a drone:** add a dictionary to `DRONE_PRESETS` in `QuadPhysics.gd` and
  an entry in the HUD's preset option list (built from the same array).
- **Customize the arena:** the floor material/texture and environment live in
  `TestArena.tscn`; decorative geometry is in `ArenaDecor.gd`.

---

## Tests

Run the headless test suites after importing the project:

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/test_rates.gd
godot --headless --path . --script res://tests/test_smoke.gd
```

`test_rates.gd` checks the published Actual/Betaflight curve values, symmetry,
clamping and monotonicity. `test_smoke.gd` instantiates the real arena and checks
HUD construction, Mode 1/2 mapping, hover thrust, motor/rate response, reset,
directional gate ordering, lap completion and the calibration safety disarm.

---

## Notes / limitations

- The flight mode is acro/rate-only; no angle, horizon, GPS rescue or altitude
  hold is implemented.
- Race gates are intentionally non-colliding pass-through sensors. The ground
  and decorative pylons are solid.
- The LiPo model is a gameplay approximation, not a battery-chemistry simulator.
- No audio or video-transmission degradation is simulated.
- Rate equations are implemented for compatibility with Betaflight tuning
  conventions; this project is not affiliated with or endorsed by Betaflight.

## License

Code and original assets: **MIT** — see [LICENSE](LICENSE).

Bundled fonts are distributed under the **SIL Open Font License 1.1**:
- Rajdhani — `assets/fonts/OFL-Rajdhani.txt`
- Share Tech Mono — `assets/fonts/OFL-ShareTechMono.txt`
