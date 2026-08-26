---
name: ship
description: Use when the user says "ship", "ship it", "push and install", or asks to push to main and install the latest build. Commits pending work, pushes main, waits for the Release workflow, and installs the published DMG into /Applications.
---

# ship

One command does the whole release: `./scripts/ship.sh`.

1. If the tree is dirty, commit it first with a **conventional commit** — the message picks the
   version bump (`feat:` minor, `fix:`/`perf:` patch, `!` or `BREAKING CHANGE:` major, anything
   else patch). Don't invent a message the diff doesn't support.
2. Run `./scripts/ship.sh`. It pushes main, follows the release run, downloads the DMG from the new
   release, installs it to `/Applications/Tyland.app`, and relaunches the app.
3. Report the tag it printed.

The script takes ~5–10 minutes (the macOS runner builds the app). Run it in the background and
report when it finishes; don't retry it on failure — read the run output and say what broke.

Notes:
- It refuses to run off main, or with uncommitted changes. Both are the fix, not a bug.
- It `git pull --rebase`s after the run, because the workflow pushes the changelog and version
  stamp back to main. Skipping that makes the next push fail.
- If the DMG is missing from the release (`hdiutil` flakes on the runner) it installs the ZIP, which
  is the same signed bundle.
