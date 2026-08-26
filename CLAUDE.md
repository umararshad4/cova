# Tyland

macOS menubar app (Swift, no package manager). `./build.sh` builds, `./package.sh` builds and
packages, `.github/workflows/release.yml` cuts a version and publishes the DMG on every main push.

## Shipping

When the user says **ship**, **ship it**, **push and install**, or asks to push to main and install
the latest build, use the `ship` skill (`.claude/skills/ship/SKILL.md`) — commit with a conventional
commit, then run `./scripts/ship.sh`, which pushes, waits for the release run, and installs the
published DMG into `/Applications`. Never hand-roll the push-and-install steps.

Commit messages must be conventional commits: they choose the version bump.
