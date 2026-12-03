# Host Integration & Daily Workflow (`macOS` + `Windows`)

This guide documents the **HID key contract** and **host-side software setup** for using the 8BitDo Dual Super Buttons and Super Stick with this adapter (and identically during the transitional period when plugged into an 8BitDo Retro Mechanical Keyboard).

---

## 1. Shared HID Key Contract (`F13`–`F18`)

On **macOS** (Firmware **Layer 0 — Calm Blue**), the adapter emits clean, conflict-free extended function keys (`F13`–`F18`) so host automation ([`hammerspoon/button_adapter.lua`](../hammerspoon/button_adapter.lua)) can dispatch context-aware actions based on the active window:

| Physical Input | Matrix Position | Firmware Layer 0 (`macOS` / Blue) | Firmware Layer 1 (`Windows` / Green) |
| :--- | :---: | :---: | :--- |
| **Button A** | `(0, 0)` `GP6` | `F17` | `Ctrl + M` (Antigravity voice toggle) |
| **Button B** | `(0, 1)` `GP7` | `F18` | `Enter` (send immediately after dictation) |
| **Super Stick Up** | `(0, 2)` `GP0` | `F13` | `Win + Tab` (Task View) |
| **Super Stick Down** | `(0, 3)` `GP1` | `F15` | `Win + D` (Show / Toggle Desktop) |
| **Super Stick Left** | `(0, 4)` `GP2` | `F14` | `Ctrl + Win + Left` (Previous Virtual Desktop) |
| **Super Stick Right** | `(0, 5)` `GP4` | `F16` | `Ctrl + Win + Right` (Next Virtual Desktop) |
| **Combo: A + B** | `(0, 0) + (0, 1)` | Toggle Layer 0 ↔ Layer 1 (`TG(1)`) | Toggle Layer 1 ↔ Layer 0 (`TG(1)`) |

> Notice the counter-clockwise numbering on the Super Stick: **Up = `F13`, Left = `F14`, Down = `F15`, Right = `F16`**. If the two Super Stick 3.5mm plugs are swapped during assembly or daily use, you can reassign them live in [vial.rocks](https://vial.rocks) without resoldering or editing Lua.

---

## 2. macOS Setup (Hammerspoon)

Host module: [`hammerspoon/button_adapter.lua`](../hammerspoon/button_adapter.lua)

### Out-of-the-Box Behavior

- **Normal Mode (not in an active meeting)**
  - **Left Button (`F17` / physical `B`) — App-Aware Voice Input**
    - **Antigravity** (`Antigravity` / `Google Antigravity`):
      - **Tap** (`< 0.35s`): sends `Ctrl + M` to toggle dictation on/off.
      - **Hold** (`≥ 0.35s`): Push-to-Talk — sends `Ctrl + M` on press and automatically sends `Ctrl + M` again on release.
    - **Claude Code CLI Terminals** (`Terminal`, `iTerm2`, `Ghostty`, `WezTerm`, `Warp`, `Alacritty`, `kitty`):
      - **Hold**: holds `Space` down for Claude Code `/voice` push-to-talk; releases `Space` on button release.
    - **Claude Desktop** (`Claude`):
      - Searches the focused window's macOS Accessibility tree (`hs.axuielement`) for the mic/dictation button and triggers `AXPress` (with automatic hold-to-release toggle). Falls back to Gemini for Mac if the button is not exposed.
    - **All Other Apps (Global Fallback)**:
      - Triggers `CONFIG.geminiFallback` (**Gemini for Mac** hotkey).
  - **Right Button (`F18` / physical `A`) — Send / Confirm**
    - Sends `Return` (`Enter`) immediately to submit dictated content (matching Windows Layer 1).

- **Meeting Mode (automatic when an active Google Meet call tab is detected)**
  - **Left Button (`F17`)**:
    - **Tap** (`< 0.35s`): Toggle Mute — reads real Meet state and shows `🔇 Muted` or `🔴 MIC LIVE`.
    - **Hold** (`≥ 0.35s`): **Force Mute (idempotent)** — only mutes if currently live; if already muted, keeps muted and shows `🔇 Already Muted` (never accidentally unmutes!).
  - **Right Button (`F18`)**: Toggle Raise / Lower Hand (`✋ Hand Raised` / `👇 Hand Lowered`).
  - **Live Menubar Indicator**: Automatically appears in the macOS menu bar while in a meeting (`🔴 MIC LIVE` / `🔇 MUTED`) and auto-hides when the call ends. Clicking it also provides quick Force Mute / Toggle Mute / Raise Hand controls.
  - Detection ignores the Meet landing page (`meet.google.com/`) and matches active call URLs (`meet.google.com/xxx-xxxx-xxx`).
  - Default mode (`CONFIG.meeting.useAppleEventsJS = true` + `scope = "any_tab"`) runs silently in the background with zero window flicker. (Requires Chrome: **View → Developer → Allow JavaScript from Apple Events**; if disabled, set `useAppleEventsJS = false` to fall back to focus-bounce `Cmd+D` / `Ctrl+Cmd+H`.)

- **Super Stick (`F13`–`F16`) — macOS Spaces & Mission Control**
  - `F13` (Up): Mission Control (`Ctrl + ↑`)
  - `F14` (Left): Previous Desktop Space (`Ctrl + ←`)
  - `F15` (Down): App Exposé (`Ctrl + ↓`)
  - `F16` (Right): Next Desktop Space (`Ctrl + →`)

### Installation

1. In Chrome, enable **View → Developer → Allow JavaScript from Apple Events** (required for zero-flicker background Meet control, idempotent Force Mute, and the live Menubar mic indicator).
2. Load the module in `~/.hammerspoon/init.lua`:
   ```lua
   package.path = os.getenv("HOME") .. "/path/to/button-adapter/hammerspoon/?.lua;" .. package.path
   require("button_adapter")
   ```
   *(Alternatively, symlink `hammerspoon/button_adapter.lua` into `~/.hammerspoon/` and call `require("button_adapter")`.)*
3. Open [`hammerspoon/button_adapter.lua`](../hammerspoon/button_adapter.lua) and customize the `CONFIG` table at the top:
   - **`CONFIG.geminiFallback`**: set `mods` and `key` to your actual **Gemini for Mac** shortcut (and set `isToggle = true` if pressing it a second time stops listening).
   - **`CONFIG.meeting`**: configure `browser` (defaults to `"Google Chrome"`), `scope` (`"any_tab"` vs `"frontmost"`), `menubar` (`enabled`, `pollInterval`), or set `enabled = false` to disable automatic Meeting Mode.
   - **`CONFIG.antigravity.appNames`**: if your macOS Antigravity build reports a different process name, temporarily uncomment the debug hotkey (`Cmd+Option+Ctrl+I`) at the bottom of the file to print the exact app name.
4. Reload Hammerspoon and grant **Accessibility** + **Automation (Chrome)** permissions when prompted by macOS.

---

## 3. Windows Setup (Zero Host Software Required)

When using the standalone adapter on Windows, press **Button A + Button B simultaneously** to switch to **Layer 1 (`_WIN` — Calm Green LED)**. The adapter sends all Windows shortcuts directly in hardware:

- **Button A** → `Ctrl + M` (Antigravity voice input toggle)
- **Button B** → `Enter` (slap A to speak, slap B to send)
- **Super Stick** → `Win + Tab` (Up), `Win + D` (Down), `Ctrl + Win + Left` (Left), `Ctrl + Win + Right` (Right)

No AutoHotkey or background service is required.

---

## 4. Transitional Setup (Via 8BitDo Retro Mechanical Keyboard)

Before assembling the standalone USB-C adapter, the exact same workflow runs through the 8BitDo Retro Keyboard's rear 3.5mm ports:

1. Program the keyboard's onboard profile once via **8BitDo Ultimate Software V2** so the ports emit `F13`–`F16` (Super Stick Up/Left/Down/Right) and `F17`–`F18` (Button A / Button B).
2. On **macOS**, Kanata ([`yanghu/kanata-config-8bitdo`](https://github.com/yanghu/kanata-config-8bitdo)) passes `F13`–`F18` straight through to `hammerspoon/button_adapter.lua`.
3. On **Windows**, `yanghu/kanata-config-8bitdo` uses `(platform (win winiov2 wintercept) ...)` to translate `F13`–`F18` into the exact same Windows shortcuts listed above.
