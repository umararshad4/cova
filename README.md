# Tyland

A macOS Dynamic Island for the notch.

A macOS Dynamic Island for the notch. Native SwiftUI + AppKit, no Xcode, no external packages.

**Works on every Mac, notch or no notch.** `NotchGeometry` uses the real notch when the hardware has
one, and otherwise synthesises one at 14"/16" dimensions, so the app looks and behaves the same on a
notchless MacBook Air, a Mac mini on an external monitor, or a 2019 MacBook Pro. Universal binary,
macOS 13 and later.

## Build & run

```bash
./build.sh            # debug: arm64 only, ad-hoc signed, ~16s
./build.sh release    # optimised, universal (arm64 + x86_64)
open build/Tyland.app

# For a build anyone else can install, sign it for real:
TYLAND_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh release
```

## Install

```bash
./package.sh          # -> build/Tyland.zip (and build/Tyland.dmg when hdiutil is healthy)
```

Unzip and drag `Tyland.app` to `/Applications`.

A build signed with a Developer ID and notarized opens with a double-click. An **ad-hoc** build — the
default, and what you get from `./build.sh` without `TYLAND_SIGN_IDENTITY` — is quarantined when
downloaded: macOS 15 removed the right-click → Open shortcut, so the only way in is
**System Settings › Privacy & Security › Open Anyway**, or `xattr -dr com.apple.quarantine
/Applications/Tyland.app`.

Permissions are keyed to the code signature, so an ad-hoc build re-prompts for Calendar, microphone,
camera and Bluetooth every time it is rebuilt or moved. A stable Developer ID signature is what stops
that, which is why signing matters well beyond Gatekeeper.

`package.sh` prefers `hdiutil makehybrid` + `convert` over `hdiutil create -srcfolder`, because the
latter attaches a temporary volume and hangs indefinitely when DiskArbitration is wedged. If the DMG
step is skipped, the ZIP installs identically — `ditto` preserves the code signature, which matters
because the media helper's signing identifier is what makes Now Playing work.

Requires only Command Line Tools — the CLT SDK ships SwiftUI, AppKit, CoreAudio, EventKit and the
rest. No `.xcodeproj`, no SPM manifest.

```bash
./build/Tyland.app/Contents/MacOS/Tyland --self-test   # geometry, shape, activity priority, media maths
./scripts/check-settings.sh                            # no preference may be written and never read
TYLAND_DEBUG=1 open -a build/Tyland.app --stderr /tmp/tyland.log   # trace to stderr
```

## Releases

Releases are cut deliberately, not on every push:

```bash
gh workflow run release.yml
```

`.github/workflows/release.yml` runs the checks, works out the version, builds, signs, notarizes and
attaches `Tyland.dmg` and `Tyland.zip` to a GitHub release. [`CHANGELOG.md`](CHANGELOG.md) is
regenerated from the commit messages and committed back.

It used to fire on every push to `main`. That is fine for a hobby build and wrong for a paid one: a
README typo shipped a new version to everyone, and — because releases were ad-hoc signed — each one
reset every user's Calendar, microphone, camera and Bluetooth permissions.

The version comes from [conventional commits](https://www.conventionalcommits.org) since the last
`vX.Y.Z` tag — the commit message chooses the bump, while every push to `main` still publishes:

| Commit                             | Bump  |
| ---------------------------------- | ----- |
| `feat!:` or a `BREAKING CHANGE:` trailer | major |
| `feat:`                            | minor |
| `fix:` / `perf:`                   | patch |
| `docs:` / `chore:` / `refactor:` / `ci:` | patch |

A push of nothing but docs and chores still cuts a patch release, keeping the published artifact
and changelog aligned with every `main` push. A manual workflow run also cuts at least a patch.

The version is stamped into `Info.plist` at build time, so a local `./package.sh` and a released
build report the same number. The bump logic is a plain script, and it tests itself:

```bash
./scripts/next-version.sh --self-check   # 16 cases: bump precedence, tag sorting, junk tags
./scripts/next-version.sh                # what the next release would be, from here
```

A release built with `TYLAND_SIGN_IDENTITY` and notary credentials is signed with a Developer ID,
notarized and stapled, and opens with a double-click. Without those secrets the workflow still
publishes, but `package.sh` prints a loud warning: an ad-hoc artifact is for local use only.

## What it does

| | |
|---|---|
| Now Playing | Album art, artwork-derived gradient, scrubber, transport controls |
| Waveform | Real system audio via a CoreAudio process tap — not a fake animation |
| HUDs | Volume, display brightness, keyboard backlight, battery, charging |
| Devices | Bluetooth connect/disconnect with AirPods battery from the IORegistry |
| Gestures | Two-finger swipe down/up to open/close, left/right to skip tracks |
| Live activities | Focus mode, microphone and camera in use |
| Sounds | Synthesised cues, or macOS system sounds. No audio files bundled |
| Calendar | Upcoming events feed the leave-in ETA activity |
| Leave-in ETA | MapKit travel time to the next event that has a location |
| Downloads | In-progress downloads, with a chime on completion |
| Screen recording | Detected via private `CGSIsScreenWatcherPresent` |
| Particles | Charging sparkle, device-connect burst |
| Lock Screen | Clock, date, battery, now playing — **off by default**, see below |
| Multi-display | An island per screen — built-in, active, or all displays |
| Shelf | Drop files on the notch, drag them back out, or shake mid-drag for a floating basket |
| Clipboard | Searchable history with collections, and text read out of images on device. **Off by default** |
| Widgets | A Home grid you compose: long-press to edit, springboard-style |
| Timer | Countdown with a scrubbable ruler, and a Pomodoro cycle |
| Output device | Speakers, headphones, HomePod, any AirPlay receiver — one click |
| Weather | Open-Meteo. **Off by default** — the only thing here that leaves this Mac |
| Reminders | Apple's reminders, plus "Call Sam tomorrow at 3" |
| Plain-English events | The date comes *out* of the title rather than being repeated in it |
| Launcher | Every app, subsequence search — "ma" finds Mail before Activity Monitor |
| Window snapping | Halves, quarters, fill. The one feature that needs Accessibility |
| Menu bar | Tucks away the items to the left of Tyland's |
| Notifications | Experimental — no supported API exists, see below |
| Lyrics | Timed, from LRCLIB. **Off by default** |
| Dictation | On-device only; refuses to fall back to the network |
| VPN · Agents | A live tunnel, and what Claude Code / Codex / Cursor are doing |
| Languages | English and Dutch, falling back to English string by string |
| Scratch pad, quick actions, emoji | The small stuff a notch is actually good for |
| Onboarding | Two steps: choose what you want, then be asked only for what those choices need |
| Settings | A sidebar of droplets plus General, Appearance, Gestures, Sounds, Privacy and License — 42 preferences, every one of them live |

## Free and Pro

`Sources/Core/License.swift` verifies an Ed25519-signed licence blob offline with CryptoKit —
no dependency, and no network on any blocking path. Gating happens in exactly one place,
`DropletContext.wants(_:)`, at the point a service is *started*, never in a view.

| | Free forever | Pro |
|---|---|---|
| Now Playing, every HUD, device battery, Focus and recording indicators, gestures, sounds, downloads in `~/Downloads` | ✅ | ✅ |
| Built-in display | ✅ | ✅ |
| Any other display, and all-displays mode | | ✅ |
| Live audio waveform | | ✅ |
| Calendar and leave-in time | | ✅ |
| Lock screen widgets | | ✅ |
| Extra download folders | | ✅ |

`License.bypassGate` is **true**: the plumbing runs in real builds while nothing is withheld. Flip it
to `false` to switch the paywall on. Before selling anything, generate your own signing pair and
replace `License.publicKeyHex` — the committed value is a placeholder that validates nothing:

```bash
swift scripts/make-license-key.swift --generate
swift scripts/make-license-key.swift --sign <private-hex> buyer@example.com [machine-uuid] [days]
```

Keep the private key in the checkout webhook's secrets. It must never enter this repo.

## How Now Playing works

macOS 15.4 added an entitlement check to `mediaremoted`: it answers only processes whose code-signing
identifier begins with `com.apple.`, and unentitled apps get nothing.

`Contents/Helpers/TylandHelper` is a plain child process
signed with `--identifier com.apple.tyland.mediahelper` (see `build.sh`). It links MediaRemote via
`dlopen`, streams newline-delimited JSON on stdout, and takes commands on stdin. It exits when its
stdin closes, so it can never outlive the app.

Verify independently:

```bash
./build/Tyland.app/Contents/Helpers/TylandHelper test   # exit 0 = mediaremoted answered
```

If Apple ever closes this hole the app degrades instead of breaking: `MediaService` runs the
helper's `test` at launch (asynchronously — blocking on it stalled startup) and falls back to
`AppleScriptMediaBackend`, which drives Music and Spotify over Apple Events. That path polls, only
knows scriptable apps, and has no artwork, but music keeps working.

Note the test asks *"will mediaremoted talk to us"*, not *"is something playing"* — conflating the
two wrongly demoted everyone to AppleScript whenever playback was stopped.

## Lock Screen widgets — read before enabling

Uses private CGS Space APIs (`CGSSpaceCreate`, `CGSSpaceSetAbsoluteLevel`, `CGSAddWindowsToSpaces`).
Getting this wrong can leave a window over the login field and lock you out of your own Mac.
**Disabled by default**, and marked experimental in Settings › Privacy.

Before enabling: log in on a second admin account and confirm SSH from another machine works.

```bash
defaults write <bundle-id> lockScreenEnabled -bool YES   # enable
defaults write <bundle-id> lockScreenEnabled -bool NO && pkill -x Tyland   # escape hatch
```

Four things had to be exactly right, and getting any of them wrong makes it silently never appear:

| | |
|---|---|
| `SLSSpaceCreate(cid, 1, 0)` | The second argument is the literal **1**. Passing `nil` returns space 0 on every macOS tested. |
| `SLSSpaceSetAbsoluteLevel(cid, space, 400)` | **400** = `kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock`. `Int32.max` does nothing. |
| `SLSSpaceAddWindowsAndRemoveFromSpaces(cid, space, [wid], 7)` | Not `SLSAddWindowsToSpaces`; different function, different argument order. |
| `suspensionBehavior: .deliverImmediately` | Distributed notifications are **suspended for inactive apps**, and this app is always inactive when the screen locks — so `com.apple.screenIsLocked` was queued and never acted on. |

Lock state is therefore detected two ways: the notification (fast path) *and* a
`CGSSessionScreenIsLocked` sample on the shared heartbeat (the one that actually has to work).
A watchdog force-tears-down the space after unlock even if both are missed, and the feature refuses
to start if any private symbol fails to resolve.

The lock-screen card shows artwork, title, artist and progress — **no clock or date**, because
macOS already draws those and duplicating them put the panel straight on top of the system time.
It sits horizontally centred with its centre **72% down** the screen. Nudge it without rebuilding:

```bash
defaults write <bundle-id> lockScreenPosition -float 0.67   # higher
defaults write <bundle-id> lockScreenPosition -float 0.77   # lower
```

Diagnostic — presents the card without locking, then tears it down:
`defaults write <bundle-id> debugPresentLockScreen -bool YES`

## Permissions

Calendars, Bluetooth, Camera, Audio capture (waveform), and `~/Downloads`. Everything degrades
gracefully — a denied permission disables one feature, never the app.

It asks for **neither Input Monitoring nor Accessibility**. Volume and brightness come from
CoreAudio/DisplayServices callbacks rather than key taps, and swipes are handled by the panel's own
`scrollWheel` rather than a global monitor.

That last sentence used to read "a global monitor needs Accessibility", which is **only true of
keyboard-class masks**. `NSEvent.addGlobalMonitorForEvents` for `.leftMouseDown`,
`.leftMouseDragged` and `.leftMouseUp` carries no TCC gate at all, which is what makes the shelf's
drag detection possible without asking for anything. Verified rather than assumed: launched through
LaunchServices, so the app is its own responsible process, `AXIsProcessTrusted()` reports **false**
while the monitor still receives every event. Run from a Terminal that *does* have Accessibility it
reports true — which is how this was nearly mis-measured.

Because that is an Apple behaviour rather than a guarantee, Settings › Privacy has a **Pointer
events** row reading "Receiving" or "None yet", and the shelf carries a `FeatureFlags` kill switch.
A future macOS that closes the hole shows up as a visible row rather than a basket that quietly
stops appearing.

**Nothing blocking may run on the main actor.** Building the CoreAudio process tap for the waveform
blocks in `mach_msg` until the Audio Capture consent prompt is answered. Because it ran on the main
actor, it froze the actor entirely: `Task.detached` still ran, but *every* `Task { @MainActor }`
queued forever. Weather never fetched, deferred services never started, and lock-screen teardown
never fired — all silently, with no error anywhere.

The tell: a detached-task canary logged while a MainActor canary did not. If MainActor tasks stop
running, something is occupying the actor — sample the process and look for `mach_msg`.

## Three features sit at the edge of what macOS allows

Each is explicit about which edge, in the file and in its settings pane, because the alternative is
a feature that quietly stops working and a user who assumes it never did.

**Notification mirroring has no supported API.** Two routes exist. The notification store at
`~/Library/Group Containers/group.com.apple.usernoted/db2/db` is behind Full Disk Access on current
macOS — a far larger ask than anything else here, for one widget. So this reads Notification
Center's accessibility tree instead, which needs the grant window snapping already asks for and
breaks whenever Apple rearranges that view. It therefore degrades to **"unavailable" rather than to
an empty list**, because an empty list is a lie; it carries a `FeatureFlags` kill switch; the tree
walk is depth- and count-bounded, because it is walking an app we do not control; and it only reads
while its pane is on screen.

**The menu bar manager uses no private API and no Accessibility**, because there is no way to hide
another app's status item and no point pretending otherwise. What works is the trick every menu bar
manager uses: add a second status item of your own and let it grow. The bar lays out right to left,
so a wide item pushes everything to its left off the screen. Consequences, stated in the pane rather
than discovered: it hides the items to the *left* of Tyland's (⌘-drag to choose which those are),
and it cannot touch the system items.

**Window snapping is the only feature that needs Accessibility.** The interesting part is the
coordinate conversion: AX is top-left origin, `NSScreen` is bottom-left, and the pivot must be the
*primary* screen's height. Using the window's own screen puts every window on a secondary display
off by the difference in heights — the classic bug in every window manager. Size is set, then
position, then size again, because some apps refuse the first resize until the position is legal.

## Lyrics and dictation

**Lyrics** are the second and last thing that talks to a server. Apple exposes no lyrics API — not
for Music, not through MediaRemote — so there is no local route at all. LRCLIB is community-
contributed and needs no key. What leaves the Mac is a title, artist, album and duration; the
settings pane says so. Unsynced lyrics are ignored, because a wall of text in a notch is no use.
Misses are cached as well as hits, so shuffle does not re-ask for every track without lyrics.

**Dictation sets `requiresOnDeviceRecognition`**, and not as a nicety: without it `SFSpeechRecognizer`
ships audio to Apple's servers, which would make it the third thing leaving the Mac and the one
carrying the user's voice. If a locale has no on-device model it says so rather than silently
falling back to the network.

## Languages

Strings use the English text as their own key — Apple's `genstrings` convention. An untranslated
string falls back to readable English automatically, so adding a language never leaves blanks or
`settings.pane.title` on screen, and a `.strings` file only holds the lines somebody has actually
translated. `build.sh` copies every `Resources/*.lproj` into the bundle; without that,
`Bundle.main.localizations` is empty and every lookup silently returns its key — which is correct
English, so the failure is invisible.

English and Dutch ship today. A new language is one file and no code:

```bash
cp -R Resources/en.lproj Resources/de.lproj   # then translate, one line at a time
```

## Weather is the only thing that leaves this Mac

Everything else in Tyland is local. Weather is not, so it gets three things the rest do not:

- **Off by default.** An app that quietly starts making network requests is not the app this one
  claims to be.
- **Coordinates rounded to one decimal place** — about 11 km — before the request is built, so what
  leaves is a city rather than an address. `WeatherService.coarsen` is separated out and asserted in
  `--self-test`, because a silently exact coordinate is a privacy regression nobody would notice.
- **Open-Meteo**, which needs no account and no API key. WeatherKit would need a paid Developer
  Program entitlement, and this app is deliberately buildable with nothing but Command Line Tools.

Fifteen-minute refresh: weather does not change faster than that, and a menubar app hammering a free
public API is how the free public API stops being free.

## Plain English, and what it takes out

"Design review Thursday at 2" becomes an event called *Design review*, on Thursday at 2 — not an
event called "Design review Thursday at 2" that is also on Thursday at 2. `NSDataDetector` finds the
date (it is the same detector that underlines dates in Mail, so it already speaks every locale the
system does); the unglamorous half is removing the matched range from the title and trimming the
preposition it leaves behind.

A phrase that names a day but no clock time becomes an **all-day** event rather than one starting at
midnight. "Dentist on 14 March" is not a midnight appointment, and putting it there is the
difference between a feature people use and one they undo.

## The clipboard is off by default, polls at 4 Hz, and is not encrypted

Three decisions that all look wrong at a glance.

**Off by default.** An app that silently starts recording everything you copy is how a product ends
up in a screenshot on Hacker News, and the first thing many people copy after installing something
new is a password.

**4 Hz, not the 2 s slow heartbeat.** This is a correctness call, not a cost one: the pasteboard
only ever holds the newest thing on it, so two ⌘C's 400 ms apart lose the first one *permanently* at
2 s. A clipboard manager that silently drops entries is worse than not shipping one. The cost is
bounded by what the tick actually does — it reads `changeCount` and nothing else, one Mach
round-trip; the expensive work runs only on the ticks where it moved. The subscription exists only
while the feature is on, is torn down whenever the island is hidden (the same gate the camera poll
uses), and `Heartbeat` already sets 20% tolerance so the OS coalesces it.

**Not encrypted, deliberately.** The app is not sandboxed and the store sits in the user's own home
directory under the same protection as every other clipboard manager on the platform. Encrypting
with a key that must live on the same disk, readable by the same uid, stops nothing and adds a
key-management surface. The controls that *do* something are all present: the concealed-type veto,
per-app exclusion, retention expiry, a Clear button, `0o700` on the directory, and
`isExcludedFromBackup` — that last one is the one people forget, and it is the difference between
a local history and one that rides into Time Machine and iCloud.

**The concealed-type veto is the whole privacy story**, and its subtle half is that password
managers put a plain string on the pasteboard *as well*. A check that stops at "is there text here"
records the password anyway, so any one concealed type vetoes the whole item. Asserted in
`--self-test`, and verified live: a copy carrying `org.nspasteboard.ConcealedType` alongside a plain
string does not reach disk.

**Pasting is opt-in and Accessibility is why.** Synthesising ⌘V posts to `.cghidEventTap`, which
macOS gates on `kTCCServicePostEvent` — without the grant `CGEvent.post` silently does nothing: no
error, no prompt, no clue. The default is copy-and-you-press-⌘V, and it is genuinely good rather
than a consolation prize: the island lives in a `.nonactivatingPanel`, so picking an entry never
took focus from your app and ⌘V lands where you expect.

## The shelf uses a second window, deliberately

The drop target is `DropZonePanel`, one per display, not a resized `NotchPanel`. That looks like an
extra moving part until you try the obvious thing.

`NotchPanel` is sized to the island *as it is now* for the reason in the next section — a window
larger than the island swallows menu-bar clicks, and AppKit will not forward them. Growing it for a
drag brings all of that straight back: a drag that ends anywhere else strands a large window over
the menu bar for at least the 0.45 s shrink defer, and forever on a missed mouse-up. `hotZone` is
also derived from `currentSize` precisely so hover cannot feed itself, and a drag-shaped reason to
be large is a fourth input `currentSize` knows nothing about.

Registering the island's hosting view for dragged types does not work either. `draggingEntered`
only fires once the drag is already inside the window — which is 228×46 at the very top of the
screen — and `hitTest` returns nil over most of it. You cannot grow on entry when entry requires
having grown.

So: a separate borderless panel one level above the notch, `alphaValue` 0 and `ignoresMouseEvents`
at rest, which makes it transparent to drags and to the menu bar alike. It is armed by
`DragWatcher` and disarmed from four places — mouse-up, a completed drop, the drag ending, and a
`Heartbeat.fast` watchdog that fires the moment no mouse button is down. Over-calling `disarm()` is
free. Under-calling it leaves a live window across the top 150 pt of the screen, and that is the
worst bug this app could ship.

Escape hatch, surfaced in Settings:

```bash
defaults write <bundle-id> shelf.enabled -bool NO && pkill -x Tyland
```

**A drop is always `.copy`, in every context, in both directions.** Accepting `.move` would mean
dropping a document from the Desktop onto the notch deletes it from the Desktop; sourcing `.move`
would mean dragging one into a Mail compose window does the same. `DropZoneView.operation(for:)` is
pure and static so `--self-test` asserts it without a window.

Items are stored as **bookmarks, not paths** — not for entitlement reasons (the app is not
sandboxed) but because a bookmark follows a rename, which is exactly what a staging area has to
survive. Resolution uses `[.withoutUI, .withoutMounting]`: without them a bookmark pointing at an
offline network volume blocks whatever resolves it, and at launch that is the main actor.

## The window is sized to the island, not to its maximum

A fixed expanded-size window leaves a dead zone over the menu bar whenever the island is collapsed:
returning `nil` from `hitTest` stops *our* views handling a click, but the window still swallows it —
AppKit does not forward it to whatever is underneath. So the panel resizes to whatever the island
currently is (228×46 collapsed, 408×174 open), growing immediately and shrinking only after the
collapse animation.

That makes hover detection delicate, because the window now resizes *because* of hover:

- SwiftUI's `.onHover` reports a spurious exit on every resize → expand/collapse oscillation.
- An AppKit tracking area is re-added by every `updateTrackingAreas()`, which re-fires
  `mouseEntered` even when the pointer is elsewhere → the same loop.

So enter/exit events are only a trigger; `NSEvent.mouseLocation` against the window frame is the
source of truth. A missed exit would leave the island stuck open, so while hovered the pointer is
also polled on the fast heartbeat and collapses the island the moment it leaves.

## What is deliberately not here

- **Live turn-by-turn navigation.** macOS exposes no way to read Maps' route state. The
  "leave in N minutes" activity delivers the useful half using MapKit.
- **Third-party sound packs and device videos.** Those are copyrighted assets, not APIs. Sounds are
  synthesised at runtime or drawn from `/System/Library/Sounds`; AirPods use the battery-ring
  treatment the real Dynamic Island shows.
- **System notification mirroring.** No sanctioned API; the alternatives break every macOS release.

## Droplets

Every feature is a `Droplet`: one file declaring its id, its enable preference, its pro gate, its
kill switch, the permissions it needs, the island slots it owns, its start delay and what it depends
on. `DropletRegistry.all` is the only place a feature is registered, and everything that used to
enumerate features by hand reads it — the start/stop loop, the settings sidebar, onboarding's
permission list, and the self-test.

Adding a feature used to cost nine edits across four files: a service field, a callback block, a
`setRunning` line, a config push, a teardown line, a pro gate, a kill-switch gate, a preference in
two places, and an entry in `Permission.neededBy`. The last of those is the tell — it was a second
list describing which feature wants which permission, and it drifted, which is how onboarding ended
up asking for permissions that nothing switched on actually needed.

```swift
final class DownloadsDroplet: Droplet {
    let id = "downloads"
    let enabled = Pref(key: "showDownloads", path: \Settings.showDownloads)
    let requiredPermissions: [Permission] = [.downloads]
    let slots = ["download"]
    let startDelay: Duration? = .milliseconds(300)   // first read of ~/Downloads blocks on TCC
    ...
}
```

`Pref` carries the historic key string *and* the key path. The string is what is already on users'
disks and must never change; the key path means renaming the property is a compile error.
`--self-test` writes through the path and reads the raw string back, so the two cannot drift apart,
and `scripts/check-settings.sh` cross-checks them without launching anything.

`reconcileServices()` is the whole lifecycle:

```swift
for droplet in DropletRegistry.all {
    droplet.apply(settings)                        // config first: apply() only restarts if running
    droplet.setRunning(context.wants(droplet))     // enabled && !skipped && pro && flag && parent
}
```

Two rules keep the dead-preference audit honest, both enforced by `check-settings.sh`: a droplet
file contains **no SwiftUI** and **exactly one `Pref`** — its enable key. Panes live in
`Sources/Settings/Panes/*Pane.swift` and are excluded from the audit for the same reason the
settings window is: showing a toggle is exactly the thing that fools you into thinking it works.

Four things stay hand-wired, and the reasons are worth keeping: `AudioService` and
`BrightnessService` are always-on with no toggle, so a droplet would need a fake preference nothing
can turn off; `SoundService` is a sink every droplet writes to, so it lives in the context;
`GestureService` is one *per island* because its accumulators are stateful, and a droplet is a
singleton by construction.

## Measured cost

M1 13", release build:

| | CPU | RSS |
|---|---|---|
| Island idle, music showing | **0.0–1.9%** | 40 MB |
| Music + live waveform (20 Hz) | **3.5–5.3%** | 49–65 MB |

Ranges, not points: repeated runs of the *same* configuration varied by several percent because
whatever is playing drives Now Playing updates. Measure with `cputime` deltas over a 30 s window
after a 20 s settle — `ps %cpu` is a lifetime average and once hid a 35% regression completely.

Four things mattered, found by profiling rather than guessing:

- Publishing audio levels through the coordinator repainted the whole island (notch path, clip
  shape) 30×/s. Moving levels into their own `LevelStore` took it from ~35% to ~9%.
- `ForEach` over shapes rebuilt a `DynamicViewList` every update. `Canvas` took ~9% to ~3.5%.
- The audio callback must not allocate or hop actors — it writes under a lock, a 20 Hz timer drains.
- Attaching the particle `Canvas` to every compact activity cost ~7% on the common music path;
  it is now added only for the activities that actually emit.

Everything timed rides one `Heartbeat` (250 ms fast / 2 s slow). Nothing else may create a `Timer` —
five more services each owning one is how a fraction of a percent becomes five.

Diagnostic escape hatch used to find the above:
`defaults write <bundle-id> debugSkipServices "media,activities,downloads,routes"`

The tokens are droplet ids. `activities` is kept as an alias for `focus` and `recording`, which used
to be one service.

## Layout

```
Sources/App/        entry point, delegate, self-test, render harness
Sources/Core/       activity model, media state, settings, heartbeat, private symbol lookup
Sources/Droplets/   the Droplet protocol, the registry, and one file per feature
Sources/Notch/      panel, geometry, shape, coordinator, island view, drop zone, basket
Sources/Shelf/      shelf store, drag detection, shake detector, thumbnails
Sources/Clipboard/  history, OCR, pasting
Sources/Lyrics/     LRC parsing, LRCLIB
Sources/Timers/     countdown and Pomodoro engine
Sources/Windows/    Accessibility window manager
Sources/Services/   audio, brightness, battery, media (+ applescript fallback), tap, calendar,
                    gestures, bluetooth, activities, downloads, routes, sound
Sources/Settings/   the settings sidebar and one pane per droplet
Sources/Widgets/    expanded view, waveform, calendar, device, particles, settings, onboarding
Sources/LockScreen/ CGS space controller (off by default)
Helper/             MediaRemote child process
```
