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
--   Normal Mode (not in a meeting — 0ms, zero AppleScript on keypress):
--     - Left  (F17): App-aware Voice Input
--         * Native Antigravity / Web Antigravity Chrome tab: Ctrl+M (tap=toggle, hold=PTT)
--         * Claude Code CLI terminals (WezTerm, etc.):       Hold Space (PTT)
--         * Claude Desktop:                                  Accessibility mic button
--         * Everything else (Google Chat PWA, Docs, etc.):   Hold Fn (PTT)
--     - Right (F18): Enter / Return (submit dictated text immediately)
--   Meeting Mode (auto-detected asynchronously in background):
--     - Left  (F17): Tap = Toggle Mute · Hold (>= 0.35s) = Force Mute (never unmutes)
--     - Right (F18): Toggle Raise / Lower Hand
--     - Menubar:     Live `🔴 MIC LIVE` / `🔇 MUTED` + one-click pause to use Voice+Enter
--
-- Chrome requirement for silent background control, Force Mute, & live Menubar status:
--   In Chrome menu bar: View -> Developer -> Allow JavaScript from Apple Events
--
-- Installation in ~/.hammerspoon/init.lua:
--   local buttonAdapterDir = os.getenv("HOME") .. "/repos/button-adapter/hammerspoon"
--   if hs.fs.attributes(buttonAdapterDir .. "/button_adapter.lua") then
--     package.path = buttonAdapterDir .. "/?.lua;" .. package.path
--     require("button_adapter")
--   end
-- ============================================================================

local M = {}

-- ============================================================================
-- USER CONFIGURATION — tweak shortcuts, app names, & meeting detection here
-- ============================================================================
local CONFIG = {
  -- Long-press threshold (seconds) for Left button (F17):
  --   Antigravity:  tap (< threshold) = toggle Ctrl+M;  hold (>= threshold) = push-to-talk
  --   Meeting Mode: tap (< threshold) = toggle mute;    hold (>= threshold) = Force Mute (idempotent)
  holdThreshold = 0.35,

  -- Antigravity voice dictation (native app, Chrome PWA, or Chrome tab matched by window title)
  -- All matching is 0ms in-memory (no AppleScript!).
  antigravity = {
    appNames = { "Antigravity", "Google Antigravity" },
    -- Optional: if you install web Antigravity as a Chrome PWA, add its Bundle ID here
    -- (find it with: osascript -e 'id of app "Your App Name"' or the debug hotkey below)
    bundleIDs = {},
    -- Case-insensitive substrings matched against Chrome's focused window title (= active tab title).
    -- >>> Add a keyword from your internal web Antigravity tab title here! <<<
    -- Non-matching Chrome tabs (Docs, Gmail, Chat, etc.) and Chrome PWAs (Google Chat) use fallbackDictation.
    chromeTitlePatterns = { "antigravity" },
    voiceMods = { "ctrl" },
    voiceKey  = "m",
  },

  -- Claude Code CLI terminals (after running `/voice`, holding Space records)
  claudeTerminals = {
    "Terminal", "iTerm2", "Ghostty", "WezTerm", "Warp", "Alacritty", "kitty",
  },

  -- Claude Desktop app (tries Accessibility API mic button click first)
  claudeDesktopNames = { "Claude" },

  -- Fallback dictation for all other apps (Google Chat PWA, Docs, Slack, Notes, etc.)
  -- Modes:
  --   "hold_fn"   : Push-to-Talk by holding macOS Fn/Globe key (flagsChanged keyCode 63)
  --   "hold_key"  : Push-to-Talk by holding a custom key (uses `key`, e.g. "f19" or "rightalt")
  --   "keystroke" : Sends `mods` + `key` (set `isToggle = true` to send again on release after holdThreshold)
  -- Note: If your dictation app listens only to raw hardware Globe/Fn HID events and ignores
  -- synthetic CGEvent Fn flagsChanged, bind a secondary PTT hotkey in that app and use "hold_key" or "keystroke".
  fallbackDictation = {
    mode = "hold_fn",
    mods = { "alt" },
    key  = "space",
    isToggle = false,
  },

  -- Automatic Meeting Mode detection, O(1) Google Meet control, & Menubar indicator
  meeting = {
    -- Set false to disable Meeting Mode completely (always use Left=Voice, Right=Enter)
    enabled = true,

    -- Browser used for Google Meet ("Google Chrome", "Arc", "Brave Browser", "Chromium")
    browser = "Google Chrome",
    browserBundleID = "com.google.Chrome",

    -- Optional Google Meet Chrome PWA Bundle ID (used when scope = "frontmost")
    meetPwaBundleID = "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan",

    -- When should Meeting Mode take over Left/Right buttons?
    --   "any_tab"   : whenever an active Google Meet call tab is open (works while coding in background)
    --   "frontmost" : only when Chrome/Meet PWA is frontmost and on the Meet call
    scope = "any_tab",

    -- Recommended true (requires Chrome: View -> Developer -> Allow JavaScript from Apple Events).
    -- Enables:
    --   1. Silent background control with zero window focus flicker (~30ms O(1) via cached tab)
    --   2. Idempotent Force Mute (hold F17 guarantees muted, never accidentally unmutes)
    --   3. Live real-state toasts & macOS Menubar indicator (`🔴 MIC LIVE` / `🔇 MUTED`)
    -- When false, falls back to focus-bounce + Cmd+D / Ctrl+Cmd+H (blind toggle only).
    useAppleEventsJS = true,

    -- Background async polling interval (seconds).
    -- Keypresses read the in-memory cache so Normal Mode has 0ms latency!
    pollInterval = 2.0,

    -- macOS Menubar live mic indicator (only visible while in an active meeting)
    menubar = {
      enabled = true,
    },
  },

  -- Super Stick (F13 Up / F14 Left / F15 Down / F16 Right)
  -- Default: macOS Spaces & Mission Control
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

local function containsAnySubstringCI(str, patterns)
  if type(str) ~= "string" or str == "" then return false end
  local lower = str:lower()
  for _, pat in ipairs(patterns) do
    if type(pat) == "string" and pat ~= "" and lower:find(pat:lower(), 1, true) then
      return true
    end
  end
  return false
end

local function toast(msg)
  hs.alert.closeAll(0)
  hs.alert.show(msg, 0.9)
end

local function escapeAppleScript(str)
  return (str:gsub("\\", "\\\\"):gsub('"', '\\"'))
end

local function trim(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Non-blocking AppleScript runner via hs.task (never blocks Hammerspoon's main thread)
local function runAppleScriptAsync(script, callback)
  local task = hs.task.new("/usr/bin/osascript", function(exitCode, stdOut, stdErr)
    if callback then
      callback(exitCode == 0, trim(stdOut), trim(stdErr))
    end
  end, { "-e", script })
  if not task or not task:start() then
    if callback then callback(false, "", "failed to start osascript") end
  end
end

-- Synthesize macOS Fn/Globe key press/release via flagsChanged (keyCode 63)
local function postFnKey(isDown)
  local ev = hs.eventtap.event.newEvent()
  ev:setType(hs.eventtap.event.types.flagsChanged)
  ev:setKeyCode(63) -- kVK_Function
  ev:setFlags(isDown and { fn = true } or {})
  ev:post()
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
-- Async Meeting Cache, O(1) Google Meet Controller, & Live Menubar Indicator
-- ============================================================================

-- Matches an active Google Meet call URL (e.g. https://meet.google.com/abc-defg-hij)
-- while ignoring the Meet landing page (https://meet.google.com/).
local function extractMeetCode(url)
  if type(url) ~= "string" then return nil end
  return url:match("meet%.google%.com/([a-z][a-z][a-z]%-[a-z][a-z][a-z][a-z]%-[a-z][a-z][a-z])")
end

-- In-memory meeting state updated asynchronously by pollMeetingStatus()
local meetingState = {
  active = nil,         -- { winIdx = "1", tabIdx = "2", meetCode = "abc-defg-hij", status = "muted"|"live"|"unknown"|"js_disabled" }
  paused = false,       -- User temporarily paused Meeting Mode from Menubar to use Voice + Enter
  pollInFlight = false,
}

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

local JS_QUERY_MIC = "(function(){" .. JS_FIND_MIC .. ' return muted === "true" ? "muted" : "live"; })()'
local JS_FORCE_MUTE = "(function(){" .. JS_FIND_MIC .. ' if (muted === "true") return "already_muted"; b.click(); return "muted"; })()'
local JS_TOGGLE_MUTE = "(function(){" .. JS_FIND_MIC .. ' b.click(); return muted === "true" ? "live" : "muted"; })()'
local JS_TOGGLE_HAND = [[(function(){
  var h = document.querySelector('button[aria-label*="hand" i], button[aria-label*="举手"], button[aria-label*="放下手"]');
  if (!h) return "no_button";
  var lbl = (h.getAttribute("aria-label") || "").toLowerCase();
  var raised = h.getAttribute("aria-pressed") === "true" || lbl.indexOf("lower") !== -1 || lbl.indexOf("放下") !== -1;
  h.click();
  return raised ? "hand_lowered" : "hand_raised";
})()]]

-- Forward declarations
local triggerMeetAction
local updateMenubarDisplay
local pollMeetingStatus

local meetMenubar = nil

updateMenubarDisplay = function()
  local active = meetingState.active
  if not CONFIG.meeting.enabled or not CONFIG.meeting.menubar.enabled or not active then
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
  if active.status == "live" then
    title = "🔴 MIC LIVE"
  elseif active.status == "muted" then
    title = "🔇 MUTED"
  end

  if meetingState.paused then
    title = title .. " (Voice)"
  end

  meetMenubar:setTitle(title)
  meetMenubar:setTooltip("Google Meet (" .. active.meetCode .. ") — Click for controls")
  meetMenubar:setMenu({
    { title = "🔇 Force Mute (Guaranteed)", fn = function() triggerMeetAction("force_mute", active) end },
    { title = "🎙️ Toggle Mute",            fn = function() triggerMeetAction("toggle_mute", active) end },
    { title = "✋ Toggle Raise Hand",       fn = function() triggerMeetAction("hand", active) end },
    { title = "-" },
    {
      title = meetingState.paused
        and "▶️ Resume Meeting Buttons (Mute / Hand)"
        or  "⏸ Pause Meeting Buttons (Use Voice / Enter)",
      fn = function()
        meetingState.paused = not meetingState.paused
        updateMenubarDisplay()
        toast(meetingState.paused and "🎙️ Buttons: Voice + Enter" or "📞 Buttons: Meeting Mode")
      end,
    },
  })
end

-- Build a single fast AppleScript for background polling:
--   1. If cached (winIdx, tabIdx, meetCode) is valid -> O(1) direct check + JS status (2 IPC calls)
--   2. Otherwise -> single bulk fetch `URL of every tab of every window` (1 IPC call total, never O(N) IPC!)
local function buildPollScript(cached)
  local browser = CONFIG.meeting.browser
  local jsBlock = ""
  if CONFIG.meeting.useAppleEventsJS then
    jsBlock = string.format([[
          try
            set st to execute t javascript "%s"
          on error
            set st to "js_disabled"
          end try]], escapeAppleScript(JS_QUERY_MIC))
  end

  local cacheCheck = ""
  if cached and cached.winIdx and cached.tabIdx and cached.meetCode then
    cacheCheck = string.format([[
      try
        set t to tab %s of window %s
        if URL of t contains "%s" then
          set st to "unknown"
%s
          return "CACHED" & tab & "%s" & tab & "%s" & tab & "%s" & tab & st
        end if
      end try
]], cached.tabIdx, cached.winIdx, cached.meetCode, jsBlock, cached.winIdx, cached.tabIdx, cached.meetCode)
  end

  return string.format([[
    tell application "%s"
      if (count of windows) is 0 then return "NONE"
%s
      set allUrls to URL of every tab of every window
      set out to ""
      repeat with wi from 1 to count of allUrls
        set tabUrls to item wi of allUrls
        repeat with ti from 1 to count of tabUrls
          set u to item ti of tabUrls
          if u contains "meet.google.com/" then
            set out to out & (wi as string) & tab & (ti as string) & tab & u & linefeed
          end if
        end repeat
      end repeat
      if out is "" then return "NONE"
      return "SCAN" & linefeed & out
    end tell
  ]], browser, cacheCheck)
end

-- O(1) async query for mic status right after a new Meet tab is first discovered
local function refreshCachedMicStatus(active)
  if not CONFIG.meeting.useAppleEventsJS or not active then return end
  local script = string.format([[
    tell application "%s"
      try
        set t to tab %s of window %s
        if URL of t contains "%s" then
          return execute t javascript "%s"
        end if
      end try
    end tell
    return "unknown"
  ]], CONFIG.meeting.browser, active.tabIdx, active.winIdx, active.meetCode, escapeAppleScript(JS_QUERY_MIC))

  runAppleScriptAsync(script, function(ok, res)
    if not meetingState.active or meetingState.active.meetCode ~= active.meetCode then return end
    if not ok then
      meetingState.active.status = "js_disabled"
    elseif res == "muted" or res == "live" then
      meetingState.active.status = res
    else
      meetingState.active.status = "unknown"
    end
    updateMenubarDisplay()
  end)
end

pollMeetingStatus = function()
  if not CONFIG.meeting.enabled then
    meetingState.active = nil
    meetingState.paused = false
    updateMenubarDisplay()
    return
  end

  -- Fast path: browser not running -> 0ms, no osascript spawned
  if not hs.application.get(CONFIG.meeting.browser) then
    meetingState.active = nil
    meetingState.paused = false
    updateMenubarDisplay()
    return
  end

  if meetingState.pollInFlight then return end
  meetingState.pollInFlight = true

  local script = buildPollScript(meetingState.active)
  runAppleScriptAsync(script, function(ok, res)
    meetingState.pollInFlight = false
    if not ok or res == "" or res == "NONE" then
      meetingState.active = nil
      meetingState.paused = false
      updateMenubarDisplay()
      return
    end

    -- O(1) cache hit: "CACHED\twinIdx\ttabIdx\tmeetCode\tstatus"
    local widx, tidx, code, st = res:match("^CACHED\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)$")
    if widx and tidx and code then
      local normalizedStatus = (st == "muted" or st == "live" or st == "js_disabled") and st or "unknown"
      meetingState.active = {
        winIdx = widx,
        tabIdx = tidx,
        meetCode = code,
        status = normalizedStatus,
      }
      updateMenubarDisplay()
      return
    end

    -- Bulk scan result: parse candidate meet.google.com/ lines
    if res:sub(1, 4) == "SCAN" then
      for line in res:gmatch("[^\r\n]+") do
        if line ~= "SCAN" then
          local swidx, stidx, url = line:match("^([^\t]+)\t([^\t]+)\t(.+)$")
          local foundCode = url and extractMeetCode(url) or nil
          if swidx and stidx and foundCode then
            local prevStatus = (meetingState.active and meetingState.active.meetCode == foundCode)
              and meetingState.active.status or "unknown"
            meetingState.active = {
              winIdx = swidx,
              tabIdx = stidx,
              meetCode = foundCode,
              status = prevStatus,
            }
            updateMenubarDisplay()
            refreshCachedMicStatus(meetingState.active)
            return
          end
        end
      end
    end

    -- Only landing pages (meet.google.com/) were open — not an active call
    meetingState.active = nil
    meetingState.paused = false
    updateMenubarDisplay()
  end)
end

-- Keep timer reference on M to prevent Lua garbage collection
if CONFIG.meeting.enabled then
  M._meetPollTimer = hs.timer.doEvery(CONFIG.meeting.pollInterval, pollMeetingStatus)
  pollMeetingStatus()
end

-- 0ms in-memory check used on keypress (never runs AppleScript!)
local function getActiveMeetingForHotkey()
  if not CONFIG.meeting.enabled or meetingState.paused then return nil end
  local active = meetingState.active
  if not active then return nil end

  if CONFIG.meeting.scope == "frontmost" then
    local app = hs.application.frontmostApplication()
    if not app then return nil end
    local bid = app:bundleID() or ""
    if CONFIG.meeting.meetPwaBundleID ~= "" and bid == CONFIG.meeting.meetPwaBundleID then
      return active
    end
    if app:name() == CONFIG.meeting.browser or bid == CONFIG.meeting.browserBundleID then
      local win = hs.window.focusedWindow()
      local title = win and win:title() or ""
      if title:find(active.meetCode, 1, true) or title:lower():find("meet", 1, true) then
        return active
      end
    end
    return nil
  end

  return active
end

-- `action`: "toggle_mute" | "force_mute" | "hand"
-- Executes O(1) directly against cached (winIdx, tabIdx) asynchronously, with automatic
-- 1-IPC bulk-scan self-healing if windows/tabs moved since the last poll.
triggerMeetAction = function(action, active)
  local browser = CONFIG.meeting.browser
  local meetCode = active and active.meetCode or "meet.google.com"

  if CONFIG.meeting.useAppleEventsJS then
    local jsBody
    if action == "force_mute" then
      jsBody = JS_FORCE_MUTE
    elseif action == "toggle_mute" then
      jsBody = JS_TOGGLE_MUTE
    else
      jsBody = JS_TOGGLE_HAND
    end
    local escapedJS = escapeAppleScript(jsBody)

    local fastBlock = ""
    if active and active.winIdx and active.tabIdx then
      fastBlock = string.format([[
      try
        set t to tab %s of window %s
        if URL of t contains "%s" then
          return "%s" & tab & "%s" & tab & (execute t javascript "%s")
        end if
      end try
]], active.tabIdx, active.winIdx, meetCode, active.winIdx, active.tabIdx, escapedJS)
    end

    local script = string.format([[
      tell application "%s"
        if (count of windows) is 0 then return "not_found"
%s
        set allUrls to URL of every tab of every window
        repeat with wi from 1 to count of allUrls
          set tabUrls to item wi of allUrls
          repeat with ti from 1 to count of tabUrls
            if (item ti of tabUrls) contains "%s" then
              return (wi as string) & tab & (ti as string) & tab & (execute (tab ti of window wi) javascript "%s")
            end if
          end repeat
        end repeat
      end tell
      return "not_found"
    ]], browser, fastBlock, meetCode, escapedJS)

    runAppleScriptAsync(script, function(ok, raw)
      if not ok then
        toast("⚠️ Enable Chrome: View → Developer → Allow JavaScript from Apple Events")
        return
      end

      local widx, tidx, res = raw:match("^([^\t]+)\t([^\t]+)\t(.+)$")
      if widx and tidx and meetingState.active and meetingState.active.meetCode == meetCode then
        meetingState.active.winIdx = widx
        meetingState.active.tabIdx = tidx
      else
        res = raw
      end

      if res == "already_muted" then
        toast("🔇 Already Muted")
        if meetingState.active then
          meetingState.active.status = "muted"
          updateMenubarDisplay()
        end
      elseif res == "muted" then
        toast("🔇 Muted")
        if meetingState.active then
          meetingState.active.status = "muted"
          updateMenubarDisplay()
        end
      elseif res == "live" then
        toast("🔴 MIC LIVE")
        if meetingState.active then
          meetingState.active.status = "live"
          updateMenubarDisplay()
        end
      elseif res == "hand_raised" then
        toast("✋ Hand Raised")
      elseif res == "hand_lowered" then
        toast("👇 Hand Lowered")
      elseif res == "no_button" then
        toast("⚠️ Meet call controls not found")
      else
        toast("⚠️ No Google Meet tab found")
        pollMeetingStatus()
      end
    end)
    return
  end

  -- Fallback path (when useAppleEventsJS = false):
  if action == "force_mute" then
    toast("⚠️ Force Mute requires CONFIG.meeting.useAppleEventsJS = true")
    return
  end

  local prevApp = hs.application.frontmostApplication()
  local function sendMeetKeys()
    if action == "toggle_mute" then
      hs.eventtap.keyStroke({ "cmd" }, "d", 0)
      toast("🔇 Meet: Toggle Mute")
    else
      hs.eventtap.keyStroke({ "ctrl", "cmd" }, "h", 0)
      toast("✋ Meet: Toggle Hand")
    end
  end

  -- Ultra-fast path: Meet PWA is already frontmost (<5ms)
  if prevApp and CONFIG.meeting.meetPwaBundleID ~= "" and prevApp:bundleID() == CONFIG.meeting.meetPwaBundleID then
    sendMeetKeys()
    return
  end

  local focusScript = string.format([[
    tell application "%s"
      if (count of windows) is 0 then return "not_found"
      set curTabIdx to active tab index of front window
      set curUrl to URL of active tab of front window
      if curUrl contains "%s" then return "already_active"
      set allUrls to URL of every tab of every window
      repeat with wi from 1 to count of allUrls
        set tabUrls to item wi of allUrls
        repeat with ti from 1 to count of tabUrls
          if (item ti of tabUrls) contains "%s" then
            set active tab index of window wi to ti
            set index of window wi to 1
            activate
            return "switched:" & (curTabIdx as string)
          end if
        end repeat
      end repeat
    end tell
    return "not_found"
  ]], browser, meetCode, meetCode)

  runAppleScriptAsync(focusScript, function(ok, res)
    if not ok or res == "not_found" then
      toast("⚠️ No Google Meet tab found")
      return
    end

    if res == "already_active" and prevApp and prevApp:name() == browser then
      sendMeetKeys()
      return
    end

    if res == "already_active" then
      hs.application.launchOrFocus(browser)
    end

    local prevTabIdx = res:match("^switched:(%d+)$")
    hs.timer.doAfter(0.06, function()
      sendMeetKeys()
      hs.timer.doAfter(0.06, function()
        if prevTabIdx and prevApp and prevApp:name() == browser then
          local restoreScript = string.format([[
            tell application "%s"
              try
                set active tab index of front window to %s
              end try
            end tell
          ]], browser, prevTabIdx)
          runAppleScriptAsync(restoreScript)
        elseif prevApp then
          prevApp:activate()
        end
      end)
    end)
  end)
end

-- ============================================================================
-- App-Aware Routing Helper (0ms, zero AppleScript!)
-- ============================================================================
local function isAntigravityFrontmost(app)
  if not app then return false end
  local name = app:name() or ""
  local bid = app:bundleID() or ""

  -- 1. Native Antigravity or dedicated Chrome PWA (if configured)
  if contains(CONFIG.antigravity.appNames, name) or contains(CONFIG.antigravity.bundleIDs, bid) then
    return true
  end

  -- 2. Web Antigravity tab inside regular Google Chrome (distinguished from Google Chat PWA & other tabs)
  if bid == CONFIG.meeting.browserBundleID or name == CONFIG.meeting.browser then
    local win = hs.window.focusedWindow()
    local title = win and win:title() or ""
    if containsAnySubstringCI(title, CONFIG.antigravity.chromeTitlePatterns) then
      return true
    end
  end

  return false
end

local function triggerFallbackPress()
  local fb = CONFIG.fallbackDictation
  if fb.mode == "hold_fn" then
    postFnKey(true)
    toast("🎙️ Dictation (Fn PTT)")
  elseif fb.mode == "hold_key" then
    hs.eventtap.event.newKeyEvent(fb.key, true):post()
    toast("🎙️ Dictation (PTT)")
  else
    hs.eventtap.keyStroke(fb.mods, fb.key, 0)
    toast("🎙️ Dictation")
  end
end

local function triggerFallbackRelease(held)
  local fb = CONFIG.fallbackDictation
  if fb.mode == "hold_fn" then
    postFnKey(false)
  elseif fb.mode == "hold_key" then
    hs.eventtap.event.newKeyEvent(fb.key, false):post()
  elseif fb.isToggle and held >= CONFIG.holdThreshold then
    hs.eventtap.keyStroke(fb.mods, fb.key, 0)
  end
end

-- ============================================================================
-- Left Button (F17):
--   - In Meeting (when not paused):
--       * Tap  (< 350ms): Toggle Mute (shows real state: `🔇 Muted` / `🔴 MIC LIVE`)
--       * Hold (>= 350ms): Force Mute (idempotent — guarantees muted, never unmutes)
--   - Normal Mode (0ms latency):
--       * Antigravity (Native / Web Chrome tab): tap = toggle Ctrl+M; hold = PTT
--       * Claude CLI (WezTerm, etc.):            hold = hold Space (`/voice` PTT)
--       * Claude Desktop:                        clicks UI mic via Accessibility
--       * All other apps (Google Chat PWA, etc.): fallbackDictation (default: hold Fn PTT)
-- ============================================================================
local f17State = {
  pressedAt = 0,
  mode = nil,        -- "meeting" | "antigravity" | "claude_cli" | "claude_app" | "fallback"
  meetSnapshot = nil,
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

  local activeMeeting = getActiveMeetingForHotkey()
  if activeMeeting then
    f17State.mode = "meeting"
    f17State.meetSnapshot = activeMeeting
    f17State.meetTimer = hs.timer.doAfter(CONFIG.holdThreshold, function()
      f17State.meetHeld = true
      triggerMeetAction("force_mute", f17State.meetSnapshot)
    end)
    return
  end

  local app = hs.application.frontmostApplication()
  local name = app and app:name() or ""

  if isAntigravityFrontmost(app) then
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
      f17State.mode = "fallback"
      triggerFallbackPress()
    end
  else
    f17State.mode = "fallback"
    triggerFallbackPress()
  end
end

local function onF17Release()
  local held = hs.timer.secondsSinceEpoch() - f17State.pressedAt
  local mode = f17State.mode
  local meetSnapshot = f17State.meetSnapshot
  f17State.mode = nil
  f17State.meetSnapshot = nil

  if f17State.meetTimer then
    f17State.meetTimer:stop()
    f17State.meetTimer = nil
  end

  if mode == "meeting" then
    if not f17State.meetHeld then
      triggerMeetAction("toggle_mute", meetSnapshot)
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
  elseif mode == "fallback" then
    triggerFallbackRelease(held)
  end
end

hs.hotkey.bind({}, "f17", onF17Press, onF17Release)

-- ============================================================================
-- Right Button (F18):
--   - In Meeting (when not paused): Toggle Raise / Lower Hand (O(1) async)
--   - Normal Mode (0ms latency):    Enter / Return (send dictated input immediately)
-- ============================================================================
local function onF18Press()
  local activeMeeting = getActiveMeetingForHotkey()
  if activeMeeting then
    triggerMeetAction("hand", activeMeeting)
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

-- Utility: uncomment temporarily to inspect frontmost app name, bundleID, and Chrome tab title
-- hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "i", function()
--   local app = hs.application.frontmostApplication()
--   local win = hs.window.focusedWindow()
--   local info = string.format("App: %s | ID: %s | Title: %s",
--     app and app:name() or "nil",
--     app and app:bundleID() or "nil",
--     win and win:title() or "nil")
--   hs.alert.show(info, 3)
--   print(info)
-- end)

return M
