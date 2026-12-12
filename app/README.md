# FocalPoint menu-bar app

A native macOS menu-bar app (menu-bar only, no Dock icon) for
[FocalPoint](../PLAN.md). It replaces the earlier Hammerspoon rig: it shows live
agent-session state, gives you global hotkeys for the agent loop, and lets you
edit the per-state render styles — all over the `focalpointd` unix-socket protocol
([`PROTOCOL.md`](../PROTOCOL.md)).

- Menu-bar item: a neutral **keyboard** template icon (deliberately not a
  colored dot). A numeric **attention badge** appears when any session is
  `waiting`, `approval`, or `error`.
- Dropdown: one row per live session (slot, kind, label, state + color swatch,
  time since last change), an aggregate + connection header, and Settings/Quit.
- **Rename a session**: right-click any session row (dropdown or desktop
  widget) → *Rename…*. The row becomes a text field; Return saves, Esc
  cancels. The field edits the *override*, so it starts empty and shows the
  adapter's own label as its placeholder — submit it empty to drop the
  rename and go back to that label. Names last as long as the session (see
  `rename-session` in [`PROTOCOL.md`](../PROTOCOL.md) §3).
- **Move to Slot**: right-click a session → *Move to Slot* to place it on
  any free numbered slot (`move-slot` — sparse placement; the gap stays
  until a session ends or is parked, which compacts) or to swap slots with
  another session (`swap-slots`). Offered for live, active sessions in the
  dropdown and the widget.
- Settings window: per-state style editor (color, pattern, period) and
  behavior toggles.
- Floating **desktop widget**: a draggable HUD mirroring the aggregate state
  and sessions, with clickable rows (click focuses the session). Two
  orientations — a vertical card or a minimal horizontal **key strip**
  rendering the pad itself (one state-lit keycap per session — state glyph
  and slot number, name/state/elapsed on hover) — selectable in Settings →
  Behavior → Orientation or the widget's right-click menu. The strip sizes
  itself to the session count; drag the bottom-right corner
  grip to cap its width (keys scroll past the cap, and width is remembered
  per orientation).
  *Reset Widget Width* (context menu or Settings) returns to automatic
  sizing. Content changes re-anchor the window on the screen edge it's
  parked nearest, so sessions arriving/leaving never make it jump. A
  **Compact Rows** toggle (same two places) collapses each session to one
  line by hiding its stats row and context meter.
- **Session backlog**: right-click a session (dropdown or widget) → *Move to
  Backlog* to park it without ending it (`set-session-backlogged`,
  PROTOCOL.md §3). Parked sessions keep reporting and stay clickable — a
  click still bounces focus to them by id — but they release their numbered
  key, leave the aggregate/attention routing and the menu-bar badge count,
  and move to a labeled Backlog section: below the active list in the
  dropdown and vertical widget, trailing it in the horizontal strip. *Move
  to Active* brings one back (lowest free slot, or slotless overflow when
  all 12 are taken). Requires a backlog-aware daemon; against an older one
  the menu items silently no-op.
- Global hotkeys via Carbon (no Accessibility permission needed).

Requires **macOS 14+, Apple Silicon**.

### Text input in these windows (non-obvious)

Adding any editable field to the dropdown or the desktop widget needs four
things, and none of them hold by default — `@FocusState` alone silently
produces a field that renders and ignores every keystroke:

1. **Don't put it inside a disabled view.** `.disabled()` propagates to the
   whole subtree, so disabling a row's `Button` to suppress its tap action
   also disables any field inside that button's label. Render the editing row
   *outside* the `Button` instead (see `sessionList` in `MenuContentView`).
2. **Activate the app.** This is an `LSUIElement` / `.accessory` app, so
   clicking its panels never makes it the active app and key events keep
   going to whatever you were typing in before.
3. **Let the window become key.** `NSWindow.canBecomeKey` is hardcoded false
   for borderless windows, and the widget is `[.borderless,
   .nonactivatingPanel]` — hence `KeyablePanel` in `DesktopOverlay.swift`.
4. **Then** request view-level focus, on a later runloop turn: keying a
   window resets its first responder.

Steps 2–4 are handled by `takeKeyboardFocus` in `Materials.swift`.

## Build

```sh
cd app
./build.sh
```

`build.sh` compiles all `Sources/*.swift` with `swiftc -O` (arm64, macOS 14
target), assembles `FocalPoint.app`, and ad-hoc-codesigns it
(`codesign --force --deep -s -`) so it launches without Gatekeeper prompts.
No Xcode project and no SPM manifest are required — just the Xcode Command Line
Tools.

### Bundled workflow catalog

`build.sh` packages the repository's `packages/` catalog inside the app. In
**Start Workflow** and **Workflow Editor**, bundled formations and agent types
appear separately from packages in the user's configuration. Installing a
bundled formation requires an explicit confirmation and copies its referenced
agent types; any existing destination directory is a hard error and is never
overwritten.

### Liquid Glass

The dropdown, desktop widget, and settings cards render with **Liquid Glass**
(`glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass)`) — see
[`Sources/Glass.swift`](Sources/Glass.swift).

That API is macOS 26 only and is *absent from older SDKs*, so it can't just be
`if #available`-guarded — it wouldn't compile. `build.sh` checks
`xcrun --show-sdk-version` and defines `FOCALPOINT_LIQUID_GLASS` only when the
active SDK is 26+, printing which path it took:

```
==> SDK 26.0: Liquid Glass enabled
==> SDK 14.4: Liquid Glass needs the macOS 26 SDK — building with the standard materials
```

So getting the glass needs **both** macOS 26 *and* the matching Xcode /
Command Line Tools — updating the OS alone leaves an older SDK selected and
the build stays on the fallback. Check with `xcrun --show-sdk-version`, and
`sudo xcode-select -s` the newer toolchain if it reports an old one.

The deployment target stays macOS 14 regardless, so a binary built on the new
SDK still runs on 14/15 and falls back at runtime via
`if #available(macOS 26.0, *)`. The fallback is the app's plain
`NSVisualEffectView` materials, deliberately not a hand-rolled imitation of
glass — faking it out of blurs and white gradients reads as washed-out haze.

## Install

Either copy the bundle to Applications:

```sh
cp -R FocalPoint.app /Applications/
open /Applications/FocalPoint.app
```

or run it in place:

```sh
open ./FocalPoint.app
```

The icon appears in the menu bar. There is no Dock icon or main window
(`LSUIElement`).

To see connection logs, run the executable directly instead of `open`:

```sh
./FocalPoint.app/Contents/MacOS/FocalPoint        # logs to stderr
FOCALPOINT_DEBUG=1 ./FocalPoint.app/Contents/MacOS/FocalPoint   # also logs every event
```

## Launch at login

There is no bundled installer for a login item. Add it manually:

1. **System Settings → General → Login Items**.
2. Under *Open at Login*, click **+**, and choose `FocalPoint.app`
   (in `/Applications` or wherever you keep it).

## Hotkeys

All hotkeys use **Control + Option** as the modifier. They are injected through
the daemon (`inject`) — the same dispatch path as real hardware — so they work
without granting Accessibility permission. Toggle them all off in Settings.

| Shortcut        | Action                                             |
|-----------------|----------------------------------------------------|
| ⌃⌥1 … ⌃⌥9       | Focus session in slot 1–9 (`inject key key<N> tap`)|
| ⌃⌥A             | Accept (`inject key accept tap`)                   |
| ⌃⌥R             | Reject (`inject key reject tap`)                    |
| ⌃⌥N             | New task (`inject key new-task tap`)               |
| ⌃⌥Space         | Push-to-talk (`press` on key-down, `release` on key-up) |
| ⌃⌥=             | Dial +1 (`inject dial 1`)                          |
| ⌃⌥-             | Dial −1 (`inject dial -1`)                         |

## Settings

Open **Settings** from the dropdown footer.

**Behavior**

- **Enable global hotkeys** (default ON) — registers/unregisters the table above.
- **Show desktop overlay** (default ON) — the transparent desktop HUD.
- **Colored status icon** (default OFF) — tints the menu-bar icon/badge by the
  aggregate state instead of the neutral template.

The first managed launch through iTerm may ask for Automation permission.
FocalPoint uses iTerm's application API to create exactly one new command
window; it does not use Accessibility or synthesize UI input. If permission is
denied, the app logs the failure and falls back to LaunchServices.

**State styles** — one row per state (`idle`, `thinking`, `running`, `waiting`,
`approval`, `done`, `error`, `compacting`):

- **Color** (`ColorPicker`), **Pattern** (`solid / breathe / blink / strobe /
  off`), **Period** (100–5000 ms slider, debounced).
- Loaded from the daemon's `get-styles` on connect; each edit sends `set-style`,
  which the daemon persists and broadcasts.
- **Reset to defaults** re-sends the `PROTOCOL.md` §1 defaults.
- If the daemon is older and doesn't support styles, edits are kept locally and
  a caption says so; the editor still works.

**Usage monitor**

- The menu and desktop widget show last-known provider quota percent and reset
  times when enabled in **Claude & Codex** settings.
- Claude Code data comes from its documented status-line `rate_limits` fields;
  see `adapters/claude-code/README.md` to opt in. The reporter sends only four
  numeric limit fields to the local daemon.
- Codex is opt-in. The app starts a local `codex app-server` and calls its
  supported `account/rateLimits/read` API using existing ChatGPT auth.
- API-billed OpenAI usage is also supported for organization owners: launch
  FocalPoint with `OPENAI_ADMIN_KEY` set. It reads the official Organization
  Costs endpoint and shows the current UTC day's spend as a separate **OpenAI
  API** record. The key is neither persisted nor sent to the daemon. Ordinary
  API/project keys cannot read organization billing, so they intentionally do
  not enable this monitor.
- API-billed Claude usage is supported with `ANTHROPIC_ADMIN_KEY`, which shows
  the current UTC day's exact input/output tokens and cost from Anthropic's
  Admin Usage and Cost APIs.
- Cursor teams can set `CURSOR_ADMIN_API_KEY` to show the documented Admin API
  current-cycle spend. Individual Cursor API keys intentionally cannot access
  the team billing report.

## How it maps to the protocol

- On connect the app sends `subscribe` and consumes the snapshot + live stream:
  `snapshot-begin` resets the replacement view, `state` → aggregate,
  `session` → live or disconnected rows, `session-ended` → removal,
  `style` → swatch colors, and `usage` → account-quota meters.
  `snapshot-end` completes the generation. No parallel reconnect polls can race
  newer stream events.
- It auto-reconnects every 2 s and shows an **Offline** indicator when the
  daemon is down.
- Against an older daemon that emits only aggregate `state` events, it degrades
  to an aggregate-only display ("no sessions" + aggregate).
- Clicking a session row sends `focus-session` with its stable session ID, so
  concurrent slot changes cannot send focus to a different session.
- Renaming sends `rename-session`; the row updates optimistically and the
  daemon's `session` broadcast confirms it. Against a daemon too old to know
  the command, the rename simply reverts on the session's next state change.

MIT License.

## Launch Agent

The launcher needs a project folder and task. Provider, agent type, and model
are selected directly in the form. Agent instructions are optional: **No added
instructions** launches the provider with your task, without requiring any
installed agent packages. Optional agent types come from
`~/.config/focalpoint/agents` (or `$XDG_CONFIG_HOME/focalpoint/agents`); a selected
type's persona instructions accompany the task. Model choices use the bundled
model catalog plus the user's catalog overrides. Model choices depend only on
the provider and remain available when no agent types are installed. Changing
the agent type preserves the selected model. Custom model IDs remain available.

Options contains an optional title, task-size override, and terminal accent.
Leaving the title blank derives it from the task. Task IDs are generated
internally. Command-Return launches directly; the form stays busy until the
request is acknowledged, closes on success, and keeps your input on failure.
Unchanged retries reuse the same request identity to avoid duplicate launches.

Managed terminal colors can also be changed from a session's Terminal Color
menu. The accent colors the tmux status bar and pane borders, preserving the
terminal output background. Managed tmux supports mouse scrollback and macOS
clipboard copying; see [the terminal guide](../orchestrator/README.md).

The shared model catalog can also list `[[model]]` entries with `provider` and
`model` for explicit dropdown choices without changing task recommendations.
These include `claude-fable-5-2` for Claude, `gpt-6.3-astra` and
`gpt-6.2-astra` for Codex, and `grok-4.7-high` / `grok-4.7-xhigh` /
`composer-2.5-fast` for Cursor.

Use **Saved folders** beside Project to reopen recent folders or pinned
favorites. The star beside the path pins or unpins the current folder. Browsing
to a folder or successfully launching there adds it to recent folders. The list
survives app restarts, keeps up to 12 recent folders and 20 pins, and retains
folders on temporarily unavailable drives. Clearing recents keeps pinned folders.

For Otari or another Claude-compatible gateway, select **Claude → Launcher →
Custom script**, browse to your executable launcher, and enter its model ID.
FocalPoint remembers the script path without automatically enabling it for the
next launch. The script receives normal Claude arguments (`--model`, the task,
or `--resume` during recovery) and must forward them to your configured CLI.

## Gemini CLI

Select **Gemini CLI** in Launch Agent. The catalog offers stable Gemini 2.5
Flash/Pro and explicit Gemini 3.5/3.8 Flash and 3 Flash / 3.1 Pro preview
choices, plus custom model IDs. Preview availability depends on your Gemini
account. Existing agent personas, saved folders, terminal colors, scrollback,
and copying also apply.

Install and authenticate Gemini CLI separately, then run the FocalPoint installer
to merge its lifecycle hooks into `~/.gemini/settings.json`. FocalPoint launches
with `--model MODEL --prompt-interactive TASK` and resumes the exact session
with `--resume ID`. See [Gemini CLI arguments](https://geminicli.com/docs/cli/cli-reference/)
and [model availability](https://geminicli.com/docs/get-started/gemini-3/).

Session tracking and managed-terminal controls are supported. Gemini account
quota and transcript retrieval are not implemented by this integration.

Direct Quick Launch sessions use the internal `agent_type` value `direct` in
the daemon request. This requires no agent package and adds no persona prompt.
Workflow launches retain their explicit agent assignments.

## Scheduled prompts

Choose **On a schedule** in Launch Agent, give the schedule a name, and select
hourly, daily, weekdays, weekly, or a custom five-field cron expression. Set
**Local** to follow this Mac's time zone or **UTC** for a fixed UTC schedule.
The folder, provider, explicit model, prompt, custom launcher, and terminal
color use the same form as a normal launch. **Save schedule** stores the prompt
in the daemon; it does not launch immediately. Command-Return submits the
selected action.

Open **Schedules** from the menu-bar workspace menu or the launcher footer.
Each schedule shows its configuration, next run, recent launch attempts, and
errors. **Pause** stops future occurrences and **Resume** schedules the next
future time. **Edit** reopens the launcher with the complete saved prompt,
including any original persona instructions. **Delete** requires confirmation
and removes future runs while leaving an already active session running.

Schedules run locally while the Mac is awake and `focalpointd` is running; the
menu-bar app can be closed. After sleep or daemon downtime, missed occurrences
combine into one run. A previous run that is still active skips its next
occurrence; a completed run permits the next session. Agent authentication and
permission prompts still use each CLI's normal behavior. Updating an older app
without its daemon displays an actionable compatibility message instead of
silently dropping schedules.

Schedule transport and form regressions can be run independently of the UI:

```sh
swiftc Sources/ManagedQuickLaunchModel.swift Sources/ScheduledPromptModel.swift \
  Tests/ScheduledPromptTests.swift -o /tmp/focalpoint-schedule-tests
/tmp/focalpoint-schedule-tests
```
