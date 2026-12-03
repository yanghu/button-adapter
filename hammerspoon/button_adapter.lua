-- ============================================================================
-- Hammerspoon module for 3.5mm Button Adapter / 8BitDo Super Stick & Dual Super Buttons
-- Repo: https://github.com/yanghu/button-adapter
--
-- Works identically whether the accessories are plugged into:
--   1. The standalone 3.5mm-to-USB-C Button Adapter (HID F13-F18)
--   2. An 8BitDo Retro Mechanical Keyboard (onboard profile mapped to F13-F18)
--
-- Expected HID key contract:
--   Super Stick:   Up = F13, Left = F14, Down = F15, Right = F16
--   Super Buttons: Left (Btn B) = F17, Right (Btn A) = F18
--
-- Behavior:
--   Normal Mode (not in a meeting):
--     - Left  (F17): App-aware Voice Input (Antigravity / Claude CLI / Claude App / Gemini fallback)
--     - Right (F18): Enter / Return (submit dictated text immediately)
--   Meeting Mode (when an active Google Meet call is detected):
--     - Left  (F17): Tap = Toggle Mute · Hold (>= 0.35s) = Force Mute (guaranteed muted, never unmutes)
--     - Right (F18): Toggle Raise / Lower Hand
--     - Menubar:     Shows live `🔴 MIC LIVE` / `🔇 MUTED` indicator (auto-hides outside meetings)
--
-- Chrome requirement for silent background control, Force Mute, & live Menubar status:
--   In Chrome menu bar: View -> Developer -> Allow JavaScript from Apple Events
--
-- Installation in ~/.hammerspoon/init.lua:
--   package.path = os.getenv("HOME") .. "/path/to/button-adapter/hammerspoon/?.lua;" .. package.path
--   require("button_adapter")
--   -- (Or symlink button_adapter.lua into ~/.hammerspoon/ and just call `require("button_adapter")`)
-- ============================================================================

local M = {}

-- ============================================================================
-- USER CONFIGURATION — tweak shortcuts, app names, & meeting detection here
-- ============================================================================
local CONFIG = {
  -- Long-press threshold (seconds) for Left button (F17):
  --   Normal Mode:  tap (< threshold) = toggle dictation; hold (>= threshold) = push-to-talk
  --   Meeting Mode: tap (< threshold) = toggle mute;      hold (>= threshold) = Force Mute (idempotent)
  holdThreshold = 0.35,

  -- Antigravity voice dictation shortcut (default: Ctrl+M)
  antigravity = {
    appNames = { "Antigravity", "Google Antigravity" },
    voiceMods = { "ctrl" },
    voiceKey  = "m",
  },

  -- Claude Code CLI terminals (after running `/voice`, holding Space records)
  claudeTerminals = {
    "Terminal", "iTerm2", "Ghostty", "WezTerm", "Warp", "Alacritty", "kitty",
  },

  -- Claude Desktop app (tries Accessibility API mic button click first)
  claudeDesktopNames = { "Claude" },

  -- Fallback global voice / AI shortcut when in any other app (e.g. Gemini for Mac)
  -- >>> Set this to your actual Gemini for Mac voice/launch hotkey! <<<
  -- Example: Option+Space -> mods = { "alt" }, key = "space"
  geminiFallback = {
    mods = { "alt" },
    key  = "space",
    -- Set true if Gemini for Mac uses toggle (press once to start, press again to stop)
    -- so holding F17 >= holdThreshold will automatically press again on release.
    isToggle = false,
  },

  -- Automatic Meeting Mode detection, Google Meet control, & Menubar indicator
  meeting = {
    -- Set false to disable Meeting Mode (always use Left=Voice, Right=Enter)
    enabled = true,

    -- Browser used for Google Meet ("Google Chrome", "Arc", "Brave Browser", "Chromium")
    browser = "Google Chrome",

    -- When should Meeting Mode take over Left/Right buttons?
    --   "any_tab"   : whenever an active Google Meet call tab is open (works while coding in background)
    --   "frontmost" : only when the browser is frontmost and on an active Meet call tab
    scope = "any_tab",

    -- Recommended true (requires Chrome: View -> Developer -> Allow JavaScript from Apple Events).
    -- Enables:
    --   1. Silent background control with zero window focus flicker
    --   2. Idempotent Force Mute (hold F17 guarantees muted, never accidentally unmutes)
    --   3. Live real-state toasts & macOS Menubar indicator (`🔴 MIC LIVE` / `🔇 MUTED`)
    -- When false, falls back to focus-bounce + Cmd+D / Ctrl+Cmd+H (blind toggle only).
    useAppleEventsJS = true,

    -- macOS Menubar live mic indicator (only visible while in an active meeting)
    menubar = {
      enabled = true,
      pollInterval = 2.0, -- seconds between background status refreshes
    },
  },

  -- Super Stick (F13 Up / F14 Left / F15 Down / F16 Right)
  -- Default: macOS Spaces & Mission Control
  -- Alternative ideas: Browser/IDE tabs ({ "cmd", "shift" }, "[" / "]") or PageUp/PageDown
  stick = {
    up    = { mods = { "ctrl" }, key = "up" },    -- F13: Mission Control
    left  = { mods = { "ctrl" }, key = "left" },  -- F14: Previous Desktop Space
    down  = { mods = { "ctrl" }, key = "down" },  -- F15: App Exposé
    right = { mods = { "ctrl" }, key = "right" }, -- F16: Next Desktop Space
  },
}

-- ============================================================================
-- Helpers
-- ============================================================================
local function contains(list, val)
  if not val then return false end
  for _, item in ipairs(list) do
    if item == val then return true end
  end
  return false
end

local function toast(msg)
  hs.alert.closeAll(0)
  hs.alert.show(msg, 0.9)
end

local function collectStrings(node, out)
  if type(node) == "string" then
    table.insert(out, node)
  elseif type(node) == "table" then
    for _, v in ipairs(node) do
      collectStrings(v, out)
    end
  end
end

local function escapeAppleScript(str)
  return (str:gsub("\\", "\\\\"):gsub('"', '\\"'))
end

-- Recursively search macOS Accessibility tree for a mic / dictation button (used for Claude Desktop)
local function findMicButton(element, depth)
  if not element or depth > 12 then return nil end
  local role = element:attributeValue("AXRole")
  if role == "AXButton" then
    local fields = {
      element:attributeValue("AXDescription"),
      element:attributeValue("AXTitle"),
      element:attributeValue("AXHelp"),
    }
    for _, text in ipairs(fields) do
      if type(text) == "string" then
        local lower = text:lower()
        if lower:find("dictat") or lower:find("mic") or lower:find("voice")
          or text:find("语音") or text:find("听写") or text:find("麦克风") then
          return element
        end
      end
    end
  end
  local children = element:attributeValue("AXChildren")
  if children then
    for _, child in ipairs(children) do
      local found = findMicButton(child, depth + 1)
      if found then return found end
    end
  end
  return nil
end

local function clickClaudeMicButton(app)
  local axApp = hs.axuielement.applicationElement(app)
  local win = axApp and axApp:attributeValue("AXFocusedWindow")
  local btn = findMicButton(win, 0)
  if btn then
    btn:performAction("AXPress")
    return true
  end
  return false
end

-- ============================================================================
-- Meeting Detection, Google Meet Controller, & Live Menubar Indicator
--   Isolated here so detection heuristics (e.g. Meet pre-join vs in-call,
--   mic-in-use check, or Zoom/Teams support) can be refined easily on macOS.
-- ============================================================================

-- Matches an active Google Meet call URL (e.g. https://meet.google.com/abc-defg-hij)
-- while ignoring the Meet landing page (https://meet.google.com/).
local function extractMeetCode(url)
  if type(url) ~= "string" then return nil end
  return url:match("meet%.google%.com/([a-z][a-z][a-z]%-[a-z][a-z][a-z][a-z]%-[a-z][a-z][a-z])")
end

-- Returns `{ provider = "google_meet", meetCode = "abc-defg-hij" }` if in a meeting, or `nil`.
-- `ignoreScope` (optional): when true, always scans all tabs (used by the menubar status poller).
local function detectActiveMeeting(ignoreScope)
  if not CONFIG.meeting.enabled then return nil end

  local browser = CONFIG.meeting.browser
  -- Fast path: if browser is not running, skip AppleScript completely (< 1ms)
  if not hs.application.get(browser) then return nil end

  if not ignoreScope and CONFIG.meeting.scope == "frontmost" then
    local front = hs.application.frontmostApplication()
    if not front or front:name() ~= browser then return nil end

    local script = string.format([[
      tell application "%s"
        if (count of windows) is 0 then return ""
        return URL of active tab of front window
      end tell
    ]], browser)
    local ok, url = hs.osascript.applescript(script)
    local code = ok and extractMeetCode(url) or nil
    if code then
      return { provider = "google_meet", meetCode = code }
    end
    return nil
  end

  -- Default ("any_tab"): fetch all tab URLs in a single Apple Event
  local script = string.format([[
    tell application "%s"
      if (count of windows) is 0 then return {}
      return URL of every tab of every window
    end tell
  ]], browser)
  local ok, res = hs.osascript.applescript(script)
  if not ok or not res then return nil end

  local urls = {}
  collectStrings(res, urls)
  for _, url in ipairs(urls) do
    local code = extractMeetCode(url)
    if code then
      return { provider = "google_meet", meetCode = code }
    end
  end
  return nil
end

-- Execute a Google Meet DOM script in the matching tab via Chrome Apple Events JS.
-- Returns (ok, resultString, rawError).
local function runMeetJS(meetCode, jsBody)
  local browser = CONFIG.meeting.browser
  local urlFilter = meetCode or "meet.google.com"
  local escapedJS = escapeAppleScript(jsBody)

  local script = string.format([[
    tell application "%s"
      repeat with w in windows
        repeat with t in tabs of w
          if URL of t contains "%s" then
            return execute t javascript "%s"
          end if
        end repeat
      end repeat
    end tell
    return "not_found"
  ]], browser, urlFilter, escapedJS)

  return hs.osascript.applescript(script)
end

-- Helper JS snippet to locate the Google Meet mic button and read its muted state
local JS_FIND_MIC = [[
  var b = document.querySelector('button[aria-label*="microphone" i], button[aria-label*="麦克风"]');
  if (!b) return "no_button";
  var muted = b.getAttribute("data-is-muted");
  if (muted === null) {
    var lbl = (b.getAttribute("aria-label") || "").toLowerCase();
    muted = (lbl.indexOf("turn on") !== -1 || lbl.indexOf("unmute") !== -1 || lbl.indexOf("打开") !== -1 || lbl.indexOf("取消静音") !== -1) ? "true" : "false";
  }
]]

local function queryMeetMicStatus(meetCode)
  if not CONFIG.meeting.useAppleEventsJS then
    return "unknown"
  end
  local js = "(function(){" .. JS_FIND_MIC .. ' return muted === "true" ? "muted" : "live"; })()'
  local ok, res = runMeetJS(meetCode, js)
  if not ok then return "js_disabled" end
  if res == "muted" or res == "live" then return res end
  return "unknown"
end

-- Forward declaration so menubar menu items & actions can call each other
local triggerMeetAction
local updateMenubarDisplay

local meetMenubar = nil

updateMenubarDisplay = function(meetCode, status)
  if not CONFIG.meeting.enabled or not CONFIG.meeting.menubar.enabled then
    if meetMenubar then
      meetMenubar:delete()
      meetMenubar = nil
    end
    return
  end

  if not meetCode then
    if meetMenubar then
      meetMenubar:delete()
      meetMenubar = nil
    end
    return
  end

  if not meetMenubar then
    meetMenubar = hs.menubar.new()
  end

  local title = "📞 MEET"
  if status == "live" then
    title = "🔴 MIC LIVE"
  elseif status == "muted" then
    title = "🔇 MUTED"
  end

  meetMenubar:setTitle(title)
  meetMenubar:setTooltip("Google Meet (" .. meetCode .. ") — Click for controls")
  meetMenubar:setMenu({
    { title = "🔇 Force Mute (Guaranteed)", fn = function() triggerMeetAction("force_mute", meetCode) end },
    { title = "🎙️ Toggle Mute",            fn = function() triggerMeetAction("toggle_mute", meetCode) end },
    { title = "✋ Toggle Raise Hand",       fn = function() triggerMeetAction("hand", meetCode) end },
  })
end

local function pollMeetingStatus()
  local active = detectActiveMeeting(true)
  if not active then
    updateMenubarDisplay(nil, nil)
    return
  end
  local status = queryMeetMicStatus(active.meetCode)
  updateMenubarDisplay(active.meetCode, status)
end

-- Keep timer reference on M to prevent Lua garbage collection
if CONFIG.meeting.enabled and CONFIG.meeting.menubar.enabled then
  M._meetPollTimer = hs.timer.doEvery(CONFIG.meeting.menubar.pollInterval, pollMeetingStatus)
  pollMeetingStatus()
end

-- `action`: "toggle_mute" | "force_mute" | "hand"
triggerMeetAction = function(action, meetCode)
  local browser = CONFIG.meeting.browser
  local prevApp = hs.application.frontmostApplication()
  local urlFilter = meetCode or "meet.google.com"

  if CONFIG.meeting.useAppleEventsJS then
    local js
    if action == "force_mute" then
      js = "(function(){" .. JS_FIND_MIC .. ' if (muted === "true") return "already_muted"; b.click(); return "muted"; })()'
    elseif action == "toggle_mute" then
      js = "(function(){" .. JS_FIND_MIC .. ' b.click(); return muted === "true" ? "live" : "muted"; })()'
    else
      js = [[(function(){
        var h = document.querySelector('button[aria-label*="hand" i], button[aria-label*="举手"], button[aria-label*="放下手"]');
        if (!h) return "no_button";
        var lbl = (h.getAttribute("aria-label") || "").toLowerCase();
        var raised = h.getAttribute("aria-pressed") === "true" || lbl.indexOf("lower") !== -1 || lbl.indexOf("放下") !== -1;
        h.click();
        return raised ? "hand_lowered" : "hand_raised";
      })()]]
    end

    local ok, res = runMeetJS(meetCode, js)
    if not ok then
      toast("⚠️ Enable Chrome: View → Developer → Allow JavaScript from Apple Events")
      return
    end

    if res == "already_muted" then
      toast("🔇 Already Muted")
      updateMenubarDisplay(meetCode, "muted")
    elseif res == "muted" then
      toast("🔇 Muted")
      updateMenubarDisplay(meetCode, "muted")
    elseif res == "live" then
      toast("🔴 MIC LIVE")
      updateMenubarDisplay(meetCode, "live")
    elseif res == "hand_raised" then
      toast("✋ Hand Raised")
    elseif res == "hand_lowered" then
      toast("👇 Hand Lowered")
    elseif res == "no_button" then
      toast("⚠️ Meet call controls not found")
    else
      toast("⚠️ No Google Meet tab found")
    end
    return
  end

  -- Fallback zero-config path (when useAppleEventsJS = false):
  -- Blind Cmd+D cannot safely guarantee Force Mute without risking an accidental unmute.
  if action == "force_mute" then
    toast("⚠️ Force Mute requires CONFIG.meeting.useAppleEventsJS = true")
    return
  end

  local findAndFocusScript = string.format([[
    tell application "%s"
      if (count of windows) is 0 then return "not_found"
      set curWinId to id of front window
      set curTabIdx to active tab index of front window
      set curUrl to URL of active tab of front window
      if curUrl contains "%s" then
        return "already_active"
      end if
      repeat with w in windows
        set i to 1
        repeat with t in tabs of w
          if URL of t contains "%s" then
            set active tab index of w to i
            set index of w to 1
            activate
            return "switched:" & (curWinId as string) & ":" & (curTabIdx as string)
          end if
          set i to i + 1
        end repeat
      end repeat
    end tell
    return "not_found"
  ]], browser, urlFilter, urlFilter)

  local ok, res = hs.osascript.applescript(findAndFocusScript)
  if not ok or res == "not_found" then
    toast("⚠️ No Google Meet tab found")
    return
  end

  local function sendMeetKeys()
    if action == "toggle_mute" then
      hs.eventtap.keyStroke({ "cmd" }, "d", 0)
      toast("🔇 Meet: Toggle Mute")
    else
      hs.eventtap.keyStroke({ "ctrl", "cmd" }, "h", 0)
      toast("✋ Meet: Toggle Hand")
    end
  end

  -- Fast path: browser is frontmost AND active tab is already Google Meet
  if res == "already_active" and prevApp and prevApp:name() == browser then
    sendMeetKeys()
    return
  end

  -- If browser was in background on the Meet tab, activate briefly
  if res == "already_active" then
    hs.application.launchOrFocus(browser)
  end

  local prevWinId, prevTabIdx = res:match("^switched:(%d+):(%d+)$")

  hs.timer.doAfter(0.06, function()
    sendMeetKeys()
    hs.timer.doAfter(0.06, function()
      if prevWinId and prevTabIdx and prevApp and prevApp:name() == browser then
        local restoreTabScript = string.format([[
          tell application "%s"
            repeat with w in windows
              if (id of w as string) is "%s" then
                set active tab index of w to %s
                set index of w to 1
                exit repeat
              end if
            end repeat
          end tell
        ]], browser, prevWinId, prevTabIdx)
        hs.osascript.applescript(restoreTabScript)
      elseif prevApp then
        prevApp:activate()
      end
    end)
  end)
end

-- ============================================================================
-- Left Button (F17):
--   - In Meeting:
--       * Tap  (< 350ms): Toggle Mute (shows real state: `🔇 Muted` / `🔴 MIC LIVE`)
--       * Hold (>= 350ms): Force Mute (idempotent — guarantees muted, never unmutes)
--   - Normal Mode: App-aware Voice Input (Antigravity / Claude / Gemini fallback)
--       * Antigravity: tap = toggle Ctrl+M; hold >= 350ms = push-to-talk
--       * Claude CLI:  hold = hold Space (for Claude Code `/voice`)
--       * Claude App:  clicks UI mic button via Accessibility (fallback: Gemini hotkey)
--       * Other apps:  triggers CONFIG.geminiFallback (Gemini for Mac)
-- ============================================================================
local f17State = {
  pressedAt = 0,
  mode = nil,       -- "meeting" | "antigravity" | "claude_cli" | "claude_app" | "gemini"
  meetCode = nil,
  meetHeld = false,
  meetTimer = nil,
}

local function onF17Press()
  f17State.pressedAt = hs.timer.secondsSinceEpoch()
  f17State.meetHeld = false
  if f17State.meetTimer then
    f17State.meetTimer:stop()
    f17State.meetTimer = nil
  end

  local activeMeeting = detectActiveMeeting()
  if activeMeeting then
    f17State.mode = "meeting"
    f17State.meetCode = activeMeeting.meetCode
    f17State.meetTimer = hs.timer.doAfter(CONFIG.holdThreshold, function()
      f17State.meetHeld = true
      triggerMeetAction("force_mute", f17State.meetCode)
    end)
    return
  end

  local app = hs.application.frontmostApplication()
  local name = app and app:name() or ""

  if contains(CONFIG.antigravity.appNames, name) then
    f17State.mode = "antigravity"
    hs.eventtap.keyStroke(CONFIG.antigravity.voiceMods, CONFIG.antigravity.voiceKey, 0)
    toast("🎙️ Antigravity Voice")
  elseif contains(CONFIG.claudeTerminals, name) then
    f17State.mode = "claude_cli"
    hs.eventtap.event.newKeyEvent("space", true):post()
    toast("🎙️ Claude Code PTT")
  elseif contains(CONFIG.claudeDesktopNames, name) then
    f17State.mode = "claude_app"
    if clickClaudeMicButton(app) then
      toast("🎙️ Claude Voice")
    else
      -- Fallback to Gemini for Mac if mic button isn't exposed in AX tree
      f17State.mode = "gemini"
      hs.eventtap.keyStroke(CONFIG.geminiFallback.mods, CONFIG.geminiFallback.key, 0)
      toast("🎙️ Gemini Voice")
    end
  else
    f17State.mode = "gemini"
    hs.eventtap.keyStroke(CONFIG.geminiFallback.mods, CONFIG.geminiFallback.key, 0)
    toast("🎙️ Gemini Voice")
  end
end

local function onF17Release()
  local held = hs.timer.secondsSinceEpoch() - f17State.pressedAt
  local mode = f17State.mode
  local meetCode = f17State.meetCode
  f17State.mode = nil
  f17State.meetCode = nil

  if f17State.meetTimer then
    f17State.meetTimer:stop()
    f17State.meetTimer = nil
  end

  if mode == "meeting" then
    if not f17State.meetHeld then
      triggerMeetAction("toggle_mute", meetCode)
    end
    return
  elseif mode == "claude_cli" then
    hs.eventtap.event.newKeyEvent("space", false):post()
  elseif mode == "antigravity" and held >= CONFIG.holdThreshold then
    -- Push-to-talk release: send Ctrl+M again to finish dictation
    hs.eventtap.keyStroke(CONFIG.antigravity.voiceMods, CONFIG.antigravity.voiceKey, 0)
  elseif mode == "claude_app" and held >= CONFIG.holdThreshold then
    local app = hs.application.frontmostApplication()
    if app then clickClaudeMicButton(app) end
  elseif mode == "gemini" and CONFIG.geminiFallback.isToggle and held >= CONFIG.holdThreshold then
    hs.eventtap.keyStroke(CONFIG.geminiFallback.mods, CONFIG.geminiFallback.key, 0)
  end
end

hs.hotkey.bind({}, "f17", onF17Press, onF17Release)

-- ============================================================================
-- Right Button (F18):
--   - In Meeting:   Toggle Raise / Lower Hand (Google Meet)
--   - Normal Mode:  Enter / Return (send dictated input immediately)
-- ============================================================================
local function onF18Press()
  local activeMeeting = detectActiveMeeting()
  if activeMeeting then
    triggerMeetAction("hand", activeMeeting.meetCode)
    return
  end

  hs.eventtap.keyStroke({}, "return", 0)
end

hs.hotkey.bind({}, "f18", onF18Press)

-- ============================================================================
-- Super Stick (F13 Up / F14 Left / F15 Down / F16 Right)
-- ============================================================================
local function bindStick(key, cfg)
  hs.hotkey.bind({}, key, function()
    hs.eventtap.keyStroke(cfg.mods, cfg.key, 0)
  end)
end

bindStick("f13", CONFIG.stick.up)
bindStick("f14", CONFIG.stick.left)
bindStick("f15", CONFIG.stick.down)
bindStick("f16", CONFIG.stick.right)

-- Utility: uncomment temporarily to print the exact frontmost app name in Hammerspoon Console
-- hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "i", function()
--   local app = hs.application.frontmostApplication()
--   hs.alert.show("App: " .. (app and app:name() or "nil"))
--   print("Frontmost app:", app and app:name(), app and app:bundleID())
-- end)

return M
