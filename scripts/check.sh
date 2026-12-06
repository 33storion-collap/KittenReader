#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
PYTHON="${PYTHON:-python3}"

cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
for script in ui/*.js; do node --check "$script"; done
for script in scripts/*.sh; do bash -n "$script"; done
"$PYTHON" -B - <<'PY'
import ast
import json
import plistlib
import re
from pathlib import Path

for directory in ('daemon', 'scripts', 'tests'):
    for path in Path(directory).rglob('*.py'):
        ast.parse(path.read_text(), filename=str(path))
for path in Path('scripts').glob('*.json'):
    json.loads(path.read_text())
version = re.search(r'^version = "(.+)"', Path('Cargo.toml').read_text(), re.M)[1]
plist = plistlib.loads(Path('macos/Info.plist').read_bytes())
assert plist['CFBundleVersion'] == plist['CFBundleShortVersionString'] == version
native = Path('macos/KittenReaderApp.m').read_text()
assert re.search(r'kAppVersion\s*= @"' + re.escape(version) + '"', native)
assert f'KittenReader/{version} ' in Path('daemon/doc_import.py').read_text()
assert f'v{version}' in Path('ui/index.html').read_text()
assert f'kitten-read {version} (arm64)' in Path('ui/index.html').read_text()
assert f'app: "{version}"' in Path('ui/app.js').read_text()
assert f'kitten-read {version} (arm64)' in Path('ui/app.js').read_text()
assert plist['LSMinimumSystemVersion'] == '14.0'
print('Python/JSON syntax and app versions verified.')
PY
"$PYTHON" -B -m unittest discover -s tests -v
if [[ "$(uname -s)" == Darwin ]]; then
  plutil -lint macos/Info.plist
  clang -fsyntax-only -fobjc-arc -Wall -Wextra -Werror -Wno-unused-parameter \
    -mmacosx-version-min=14.0 "$ROOT/macos/KittenReaderApp.m"
  clang -fsyntax-only -fobjc-arc -Wall -Wextra -Werror \
    -mmacosx-version-min=14.0 "$ROOT/scripts/make_dmg_bg.m"
fi
echo "Source checks passed. Model synthesis and GUI checks are separate; see docs/BUILD.md."
