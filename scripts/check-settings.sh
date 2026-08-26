#!/bin/bash
# Fails if a preference is shown in the UI but read by nothing.
#
# Five shipped toggles once wrote a value that no service ever consulted — a third of the
# preference pane did nothing, which is a refund in a paid app. This is the cheapest possible
# guard against that class of drift, and it runs in CI.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 - "$ROOT" <<'PY'
import io, os, re, sys

root = sys.argv[1]
settings_path = os.path.join(root, "Sources/Core/Settings.swift")
src = io.open(settings_path, encoding="utf-8").read()

# Declared preferences.
stored = re.findall(r'@Stored\("[^"]+"\)\s+var\s+(\w+)', src)
if not stored:
    sys.exit("check-settings: found no @Stored properties — has Settings.swift moved?")

# Members of Settings that derive from a preference (calibration, resolvedSoundTheme, …). A
# preference consumed only by one of these is fine, provided that member is itself used elsewhere.
derived = {}
for match in re.finditer(r'\n    (?:private )?var (\w+)\s*:[^\n{]*\{(.*?)\n    \}', src, re.S):
    derived[match.group(1)] = match.group(2)

# Every other source file is a potential consumer. The settings window does not count: showing a
# toggle is exactly the thing that fools you into thinking it works.
consumers = []
for base, _, files in os.walk(os.path.join(root, "Sources")):
    for name in files:
        if not name.endswith(".swift"):
            continue
        path = os.path.join(base, name)
        base_name = os.path.basename(path)
        # The settings window does not count, and neither does a droplet's settings pane — for
        # exactly the same reason. A pane living inside its droplet file would make every key that
        # droplet shows look "read" even when nothing consumes it, which silently defeats the check
        # below for every droplet-owned preference at once. Hence the rule in the droplet audit:
        # logic in *Droplet.swift, UI in *Pane.swift.
        if base_name in ("Settings.swift", "SettingsView.swift") or base_name.endswith("Pane.swift"):
            continue
        consumers.append(io.open(path, encoding="utf-8").read())
body = "\n".join(consumers)

def used(name):
    if re.search(r'\b%s\b' % re.escape(name), body):
        return True
    # Consumed via a derived member that is itself used outside Settings.swift.
    for member, code in derived.items():
        if re.search(r'\b%s\b' % re.escape(name), code) and re.search(r'\b%s\b' % re.escape(member), body):
            return True
    return False

dead = [name for name in stored if not used(name)]
if dead:
    print("check-settings: these preferences are written but never read:", file=sys.stderr)
    for name in dead:
        print(f"  - {name}", file=sys.stderr)
    print("Wire them up or remove them from Settings.swift and the settings window.", file=sys.stderr)
    sys.exit(1)

# --- Droplet registry audit ---------------------------------------------------------------
#
# Three mechanical rules that keep the check above honest once features are registry-driven.

pairs = dict(re.findall(r'@Stored\("([^"]+)"\)\s+var\s+(\w+)', src))

droplet_dir = os.path.join(root, "Sources/Droplets")
problems, keyed = [], set()
for name in sorted(os.listdir(droplet_dir)) if os.path.isdir(droplet_dir) else []:
    # The protocol itself is not a conformer.
    if not name.endswith("Droplet.swift") or name in ("Droplet.swift",):
        continue
    text = io.open(os.path.join(droplet_dir, name), encoding="utf-8").read()

    # Rule 1: exactly one Pref per droplet — the enable key. More than one is someone building a
    # declarative preference schema, and a schema puts every key name in a consumer file with no
    # read behind it, which is the second way to silently defeat the dead-preference check.
    prefs = re.findall(r'Pref\(key:\s*"([^"]+)",\s*path:\s*\\(?:Settings)?\.(\w+)\)', text)
    if len(prefs) != 1:
        problems.append(f"{name}: expected exactly one Pref (the enable key), found {len(prefs)}")
        continue
    key, prop = prefs[0]

    # Rule 2: the historic key string and the key path must name the same @Stored declaration.
    # --self-test proves the same thing at runtime; this catches it without launching anything.
    if pairs.get(key) != prop:
        problems.append(f'{name}: Pref(key: "{key}") does not match `var {prop}` in Settings.swift')
    keyed.add(key)

    # Rule 3: no SwiftUI in a droplet file — see the consumer-filter comment above.
    if re.search(r'\bsome View\b|\bAnyView\b|^import SwiftUI$', text, re.M):
        problems.append(f"{name}: SwiftUI belongs in Sources/Settings/Panes/*Pane.swift, not here")

registry_path = os.path.join(root, "Sources/Droplets/DropletRegistry.swift")
if os.path.exists(registry_path):
    registry = io.open(registry_path, encoding="utf-8").read()
    # Count the entries of `all`, not constructor calls: a few droplets are named `static let`s
    # because others need them by concrete type, so they appear in the list as bare identifiers.
    listed = re.search(r'static let all: \[any Droplet\] = \[(.*?)\n    \]', registry, re.S)
    registered = len([
        line for line in (listed.group(1).splitlines() if listed else [])
        if line.strip() and not line.strip().startswith("//")
    ])
    if registered != len(keyed):
        problems.append(f"registry lists {registered} droplets but {len(keyed)} declare an enable Pref")
else:
    registered = 0

# Rule 4: no type erasure in the island's hot path.
#
# README's "Measured cost" records that repainting the island 30x/s cost ~35% CPU until LevelStore
# split it out. AnyView is never Equatable, so one in Sources/Notch would make `layoutToken` compare
# unequal on every body pass and re-trigger `.animation` every frame. This grep is the only thing
# standing between the widget catalog and that regression.
for base, _, files in os.walk(os.path.join(root, "Sources/Notch")):
    for name in files:
        if not name.endswith(".swift"):
            continue
        if "AnyView" in io.open(os.path.join(base, name), encoding="utf-8").read():
            problems.append(f"{name}: AnyView in the island's hot path — keep type erasure in Sources/Widgets")

if problems:
    print("check-settings: droplet registry problems:", file=sys.stderr)
    for problem in problems:
        print("  - " + problem, file=sys.stderr)
    sys.exit(1)

print(f"check-settings: {len(stored)} preferences, all consumed; {registered} droplets, all keyed")
PY
