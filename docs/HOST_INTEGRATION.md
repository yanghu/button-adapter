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

- **Normal Mode (not in an active meeting — 0ms latency, zero AppleScript on keypress)**
  - **Left Button (`F17` / physical `B`) — App-Aware Voice Input**
    - **Antigravity (Native App, Chrome PWA, or Chrome Web Tab)**:
      - Matches native app names, optional Chrome PWA `bundleIDs`, or Chrome focused window titles (`CONFIG.antigravity.chromeTitlePatterns`, 0ms in-memory check — automatically stays distinct from Google Chat PWA and other Chrome tabs).
      - **Tap** (`< 0.35s`): sends `Ctrl + M` to toggle dictation on/off.
      - **Hold** (`≥ 0.35s`): Push-to-Talk — sends `Ctrl + M` on press and automatically sends `Ctrl + M` again on release.
    - **Claude Code CLI Terminals** (`WezTerm`, `Terminal`, `iTerm2`, `Ghostty`, `Warp`, `Alacritty`, `kitty`):
      - **Hold**: holds `Space` down for Claude Code `/voice` push-to-talk; releases `Space` on button release.
    - **Claude Desktop** (`Claude`):
      - Searches the focused window's macOS Accessibility tree (`hs.axuielement`) for the mic/dictation button and triggers `AXPress` (with automatic hold-to-release toggle). Falls back to `CONFIG.fallbackDictation` if not exposed.
    - **All Other Apps (Google Chat PWA, Google Docs, Slack, Notes, etc.)**:
      - Triggers `CONFIG.fallbackDictation` — defaults to **`hold_fn`** (holds macOS `Fn`/Globe key via `flagsChanged` keyCode `63` for Push-to-Talk; also supports `hold_key` or `keystroke`).
  - **Right Button (`F18` / physical `A`) — Send / Confirm**
    - Sends `Return` (`Enter`) immediately to submit dictated content (matching Windows Layer 1).

- **Meeting Mode (async background detection + O(1) Google Meet control)**
  - **Left Button (`F17`)**:
    - **Tap** (`< 0.35s`): Toggle Mute — reads real Meet state and shows `🔇 Muted` or `🔴 MIC LIVE`.
    - **Hold** (`≥ 0.35s`): **Force Mute (idempotent)** — only mutes if currently live; if already muted, keeps muted and shows `🔇 Already Muted` (never accidentally unmutes!).
  - **Right Button (`F18`)**: Toggle Raise / Lower Hand (`✋ Hand Raised` / `👇 Hand Lowered`).
  - **Live Menubar Indicator**: Automatically appears in the macOS menu bar while in a meeting (`🔴 MIC LIVE` / `🔇 MUTED`) and auto-hides when the call ends. Clicking it provides quick Force Mute / Toggle Mute / Raise Hand controls, plus a **Pause Meeting Buttons** toggle to temporarily switch back to Voice + Enter during a call.
  - Background polling runs asynchronously via `hs.task` (`osascript`) and caches `(winIdx, tabIdx, meetCode)` so keypresses never scan all Chrome tabs.

- **Super Stick (`F13`–`F16`) — macOS Spaces & Mission Control**
  - `F13` (Up): Mission Control (`Ctrl + ↑`)
  - `F14` (Left): Previous Desktop Space (`Ctrl + ←`)
  - `F15` (Down): App Exposé (`Ctrl + ↓`)
  - `F16` (Right): Next Desktop Space (`Ctrl + →`)

### Installation

1. In Chrome, enable **View → Developer → Allow JavaScript from Apple Events** (required for zero-flicker O(1) background Meet control, idempotent Force Mute, and the live Menubar mic indicator).
2. Load the module in `~/.hammerspoon/init.lua`:
   ```lua
   local buttonAdapterDir = os.getenv("HOME") .. "/repos/button-adapter/hammerspoon"
   if hs.fs.attributes(buttonAdapterDir .. "/button_adapter.lua") then
     package.path = buttonAdapterDir .. "/?.lua;" .. package.path
     require("button_adapter")
   end
   ```
3. Open [`hammerspoon/button_adapter.lua`](../hammerspoon/button_adapter.lua) and customize the `CONFIG` table at the top:
   - **`CONFIG.antigravity.chromeTitlePatterns`** / **`bundleIDs`**: add a keyword from your web Antigravity Chrome tab title (or its Chrome PWA Bundle ID). Temporarily uncomment the debug hotkey (`Cmd+Option+Ctrl+I`) at the bottom of the file to inspect the exact app name, Bundle ID, and window title.
   - **`CONFIG.fallbackDictation`**: defaults to `mode = "hold_fn"` (Hold `Fn` PTT). If your dictation app ignores synthetic `Fn` `flagsChanged` events, switch `mode` to `"hold_key"` or `"keystroke"` with a secondary shortcut.
   - **`CONFIG.meeting`**: configure `browser` (defaults to `"Google Chrome"`), `scope` (`"any_tab"` vs `"frontmost"`), `pollInterval`, or set `enabled = false` to disable automatic Meeting Mode.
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
