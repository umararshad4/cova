# Droppy UI Spec for Tyland

Visual/interaction tokens reverse-engineered from getdroppy.app (v15 marketing site and its
interactive demo, captured August 2026) and mapped onto Tyland's architecture. Companion to
[`ALCOVE_UI_SPEC.md`](ALCOVE_UI_SPEC.md), which still governs the collapsed island and the HUDs.

**Scope note.** This describes *layout, spacing, motion and interaction model* — the things that
make a shelf feel like a shelf. Tyland keeps its own name, icon, accent, copy and iconography.
Cloning a feature set is ordinary; cloning a competitor's brand is trade dress.

## Surfaces

| Surface | Value |
|---|---|
| Shelf panel | near-black `#0B0B0C`, square at the notch, bottom radius ~24pt, hairline `white 6%` |
| Home pane | ~560 × 290 |
| Tray pane | ~380 × 190 |
| Clipboard pane | ~420 × 280 |
| Widget card | `#16171A`, radius 14, 1pt `white 8%` border |
| Selected card | 1.5pt `white 90%` ring, scale 1.02 |

## Section bar

Two detached capsule groups floating **below** the panel, not inside it — they survive the pane
changing size, which is the point.

| | |
|---|---|
| Group 1 | `house` · `tray` · `square.grid.2x2` |
| Group 2 | `clock.arrow.circlepath` · `macwindow` |
| Capsule | `black 55%`, radius 11, 5pt vertical / 9pt horizontal padding, 6pt between groups |
| Symbol | 11pt, `white 55%` at rest, `white 95%` selected, selected pill `white 12%` |

## Edit mode (iOS springboard, deliberately)

| | |
|---|---|
| Enter | long-press ≥0.45s on any card, or the ⋯ menu |
| Card | dashed 1pt `white 30%` border, jiggle ±1.2° at ~0.12s period, phase offset per index |
| Remove | red `minus.circle.fill`, 16pt, top-**left**, offset (-5, -5) |
| Picker rail | slides up from the panel bottom: 48pt app-style tiles, 9pt labels, horizontal scroll |
| Commit | circular ✕ (`white 12%` fill) and ✓ (`#0A84FF`), 30pt, right of the rail |

## Clipboard card

| | |
|---|---|
| Card | ~195 × 160, radius 12 |
| Header band | 44pt tall, per-collection colour, 12pt semibold title + 10pt `white 60%` relative time |
| Source app | 22pt icon, trailing, vertically centred in the band |
| Body | `#0E0F11`, 11pt `white 80%`, 3-line clamp; images render a thumbnail with a size chip |
| Footer | 10pt — `star.fill` + "N characters" left; `line.3.horizontal` + line count right |

## Collection chips

Capsule segmented control, centred in the pane header. Search magnifier as a circular button on the
left, `+` on the right, `⋯` overflow far right. Selected chip = `white 12%` fill. Each user
collection carries a 6pt colour dot.

## Timer

| | |
|---|---|
| Accent | orange `#FF9F0A` |
| Ruler | horizontal tick scale, labelled every 5, drag to scrub, triangle marker at centre |
| Digits | ~22pt monospaced, orange, trailing |
| Controls | pill "Start Timer" + circular icon buttons, all orange-tinted |

## Now Playing widget (shelf form)

Distinct from the expanded-island card in `ALCOVE_UI_SPEC.md` §C — wider, and it gains a queue.

56pt artwork radius 12 with a source-app badge bottom-right · mini live waveform top-right ·
`0:46 ——— -1:09` on one row, mono 10pt · transport `shuffle · backward · pause · forward · output`
spread to the card edges.

## Notification row

radius 10 · 20pt app icon · 11pt semibold title · 9.5pt secondary app name · 10.5pt body, 2-line
clamp · relative time trailing 9.5pt · circular ✕ dismiss on hover.

## Lock screen

| | |
|---|---|
| Card | 560 wide, height from content (132 media + 39/63 sliders + 40 chips), radius 26 |
| Backdrop | the artwork itself, `blur(48, opaque:)`, 55% — the card takes its colour from the track |
| Scrim | black 42% over artwork, 62% without |
| Artwork | 76pt, radius 14, accent shadow `r22 y4` |
| Title / artist | 16pt semibold / 12pt at 62% |
| Scrubber | `0:18 — bar — -3:37`, mono 10pt, drag anywhere to seek |
| Transport | back · play/pause (20pt) · forward, spring press at `stiffness 520 / damping 22` |
| Sliders | brightness and volume, 6pt capsules, drag anywhere; volume hidden when the output has none |
| Chips | battery and next event, capsule `white 8%`, 11pt |

No clock, no date: macOS draws both, and an earlier version put this card straight on top of the
system time.

## Motion

Implemented, not aspirational — the list below is what the code actually does.

Inherits Tyland's existing springs (`ALCOVE_UI_SPEC.md`): expand `response 0.42 / damping 0.82`,
collapse `0.32 / 0.9`. New:

| | |
|---|---|
| Pane change | crossfade 0.18s, panel resizes on the existing `layoutToken` path |
| Drop zone arm | fade in 0.14s, no scale — it must not draw attention away from the drag |
| Basket appear | fade 0.14s + spring scale 0.75→1.0 (`0.3 / 0.7`); straight 0.1s fade under Reduce Motion |
| Card catch | scale 1.0 → 0.92 → 1.0 over 0.2s |
| Section pill | one `matchedGeometryEffect` pill that *slides* between buttons, spring `0.34 / 0.78` |
| Widget grid | rows arrive staggered 40 ms apart, `scale 0.94 + opacity`, spring `0.36 / 0.82` |
| Shelf tile | in `scale 0.7`, out `scale 0.85`, spring `0.34 / 0.74`; hover lift 1.04 |
| Clipboard card | hover lift 1.025, spring `0.26 / 0.72` |
| Lock card resize | 0.28 s ease-out on the window frame, re-centred on the same fraction |
| Lock artwork | crossfades on track change, 0.45 s ease-in-out on the tint |

**The window is held still while expanded.** Sizing it per-pane meant every switch resized an
`NSWindow`, and a window frame cannot be interpolated alongside a SwiftUI animation — so each switch
snapped. The panel now grows to the largest pane on expansion and the island animates inside it,
which is the same model the collapsed island already used. Collapsed, it still tracks the island
exactly, which is what keeps the menu bar clickable.

Every animation above is paired with a `reduceMotion` branch that degrades to a short fade.

## Non-goals

Droppy's gray-blue marketing palette (that is site chrome, not app chrome), its icon, its wordmark,
and its copy. Tyland's accent stays the system accent; the coral calendar accent stays.
