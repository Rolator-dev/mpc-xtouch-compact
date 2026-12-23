# Behringer X-Touch Compact – Controller Script for Akai MPC OS 3.11+

Complete, crash-safe Lua controller script (`xtouchcompact.lua` + `xtouchcompact.ini`) for using the **Behringer X-Touch Compact** in **Standard Mode** with **Akai MPC Standalone & Desktop (MPC 3.11+)**.

*(Deutsche Anleitung weiter unten / German instructions below)*

---

## Features

- **16 Tracks via Layer A & Layer B:** Automatic layer detection when touching faders, encoders, or buttons on Layer A (Tracks 1–8) or Layer B (Tracks 9–16).
- **Motorized Faders 1–8 + Master Fader 9:** Full two-way volume sync with Fader-Touch protection (`CC 101–118`) so motors never fight your fingers.
- **Top Encoders 1–8 (Pan + Reset):** Controls Track Pan (`0.0` L – `0.5` Center – `1.0` R) with live LED ring feedback. Pushing an encoder resets Pan to center (`0.5`).
- **Right Encoders 9–16 (Q-Links 1–16):** Mapped directly to MPC Q-Links 1–8 (Layer A) and Q-Links 9–16 (Layer B).
- **Channel Buttons & LED Feedback:** Mute, Solo, Rec Arm, and Track Select with full two-way LED synchronization.
- **Transport + Undo:** Rewind, Fast Forward, Loop, Record, Stop, Play, plus **Undo** mapped to the button below the Main fader (with LED status indicator).
- **Project-Switch Crash Protection:** Uses a safe debounced rebind cooldown on track count changes to prevent native C++ pointer crashes when loading projects in MPC 3.11.

---

## 1. Hardware Setup (X-Touch Compact)

1. **Boot in Standard Mode:** Power on the X-Touch Compact **without** holding the `MC` button. (If you hold `MC` on boot, it enters Mackie Control mode for DAWs like Ableton Live.)
2. **X-Touch Editor Settings (Factory Default Standard Mode):**
   - **Global Channel:** `CH 2` (used for LED & motor feedback)
   - **Layer A & Layer B TX Channel:** `CH 1`
   - **Buttons (1–39):** `Momentary` mode (so the script controls the LED state)
   - **Top Encoders (1–8):** `Absolute (0–127)` mode

---

## 2. Installation on MPC (Standalone & Desktop)

### Step A: Copy files to the `Devices` folder
Copy both **`xtouchcompact.ini`** and **`xtouchcompact.lua`** into your user `Devices` directory:

- **MPC Standalone (MPC One, Live, X, Key 37/61, Force):**
  `[Internal User Drive]/MPC Documents/Devices/` *(create the `Devices` folder if it does not exist)*
- **Windows:**
  `C:\ProgramData\Akai\MPC 3\Devices\`
- **macOS:**
  `~/Library/Application Support/Akai/MPC 3/Devices/`

### Step B: Enable Unverified Scripts (Standalone Only)
1. On your standalone MPC, open **Menu → Preferences (Gear Icon) → Enhancements**.
2. Turn **ON** `Enable Enhancements`.
3. Turn **ON** `Allow Unverified Controller Scripts` (or toggle it OFF and back ON to reload scripts).
4. Connect the X-Touch Compact via USB — the MPC screen will display:
   `X-Touch Compact verbunden | Layer A: Tracks 1-8 | Q-Links 1-8`

---

## 3. Control Mapping Overview

| Control | Layer A (Tracks 1–8) | Layer B (Tracks 9–16) | MPC Function |
| :--- | :--- | :--- | :--- |
| **Faders 1–8** | `CC 1–8` | `CC 28–35` | Track Volume (Motorized) |
| **Master Fader 9** | `CC 9` | `CC 36` | Master Output Volume (Motorized) |
| **Top Encoders 1–8 (Turn)** | `CC 10–17` | `CC 37–44` | Track Pan + LED Ring |
| **Top Encoders 1–8 (Push)** | `Note 0–7` | `Note 55–62` | Reset Track Pan to Center (`0.5`) |
| **Right Encoders 9–16** | `CC 18–25` | `CC 45–52` | Q-Links 1–8 / Q-Links 9–16 |
| **Row 1 Buttons** | `Note 16–23` | `Note 71–78` | Track Mute |
| **Row 2 Buttons** | `Note 24–31` | `Note 79–86` | Track Solo |
| **Row 3 Buttons** | `Note 32–39` | `Note 87–94` | Track Record Arm |
| **Row 4 Buttons** | `Note 40–47` | `Note 95–102` | Select Track |
| **Button below Main** | `Note 48` | `Note 103` | **Undo** (LED lit when Undo available) |
| **Transport (`<<` `>>` Loop Rec Stop Play)** | `Note 49–54` | `Note 104–109` | Step Back, Step Forward, Loop, Rec, Stop, Play |

---

## Deutsche Kurzanleitung

1. **X-Touch Compact einschalten:** Gerät normal einschalten (**ohne** die `MC`-Taste gedrückt zu halten), damit es im **Standard Mode** startet. (Im X-Touch Editor: Global Channel = `CH 2`, Layer A/B = `CH 1`, Taster = `Momentary`, obere Encoder = `Absolute`.)
2. **Dateien kopieren:** Beide Dateien (`xtouchcompact.ini` und `xtouchcompact.lua`) auf der Standalone-MPC in den Ordner `User/MPC Documents/Devices/` kopieren (falls nicht vorhanden, Ordner `Devices` neu anlegen).
3. **Enhancements aktivieren (Standalone):** Auf der MPC unter *Preferences → Enhancements* die Optionen **Enable Enhancements** und **Unverified Controller Scripts** einschalten.
4. **Verbinden:** X-Touch per USB anschließen – auf dem MPC-Display erscheint die Bestätigung und alle Motorfader und LEDs synchronisieren sich automatisch.
