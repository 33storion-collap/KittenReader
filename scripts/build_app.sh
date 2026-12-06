#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/build/KittenReader.app"
STANDALONE=0
case "${1:-}" in
  --standalone) STANDALONE=1 ;;
  "") ;;
  *) echo "Usage: $0 [--standalone]" >&2; exit 1 ;;
esac
[[ $# -le 1 ]] || { echo "Too many arguments" >&2; exit 1; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || {
  echo "Building requires macOS on Apple Silicon." >&2; exit 1;
}

cd "$ROOT"
PYTHON="$ROOT/.venv-onnx/bin/python"
[[ -x "$PYTHON" ]] || { echo "Set up .venv-onnx first; see docs/BUILD.md." >&2; exit 1; }
"$PYTHON" -B "$ROOT/scripts/download_nano.py" --check
"$PYTHON" -B -c 'import sys; assert sys.version_info[:2] == (3, 12), "Python 3.12 required"; import kittenml, onnxruntime, mlx.core, tokenizers, tiktoken, soundfile, phonemizer, misaki'
if [[ "$STANDALONE" -eq 1 && -f "$ROOT/.venv-onnx/pyvenv.cfg" ]]; then
  echo "Standalone builds need a self-contained Python prefix, not a venv; see docs/BUILD.md." >&2
  exit 1
fi
export MACOSX_DEPLOYMENT_TARGET=14.0
RUSTFLAGS="-C link-arg=-mmacosx-version-min=14.0${RUSTFLAGS:+ $RUSTFLAGS}" cargo build --release --locked

# Always start clean so files from an older runtime cannot leak into a release.
rm -rf "$APP_DIR"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/ui" \
         "$APP_DIR/Contents/Resources/models/nano" "$APP_DIR/Contents/Resources/daemon"

if [[ ! -f "$ROOT/assets/AppIcon.icns" ]]; then
  python3 "$ROOT/scripts/make_icon.py" "$ROOT/assets/AppIcon.icns"
fi
cp "$ROOT/assets/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

cp "$ROOT/README.md" "$APP_DIR/Contents/Resources/README.md"
cp "$ROOT/README-de.md" "$ROOT/LICENSE" "$ROOT/THIRD_PARTY_NOTICES.md" "$ROOT/requirements-runtime.txt" "$APP_DIR/Contents/Resources/"
cp -R "$ROOT/licenses" "$APP_DIR/Contents/Resources/"
cp "$ROOT/ui/tokens.css" "$ROOT/ui/index.html" "$ROOT/ui/styles.css" "$ROOT/ui/reader-sync.js" "$ROOT/ui/app.js" \
   "$ROOT/ui/overlay.html" "$ROOT/ui/overlay.css" "$ROOT/ui/overlay.js" "$APP_DIR/Contents/Resources/ui/"
cp "$ROOT/daemon/"*.py "$APP_DIR/Contents/Resources/daemon/"
rm -rf "$APP_DIR/Contents/Resources/daemon/mlx_s3"
cp -R "$ROOT/daemon/mlx_s3" "$APP_DIR/Contents/Resources/daemon/mlx_s3"
find "$APP_DIR/Contents/Resources/daemon" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true

# Bundle KittenML/kitten-tts-2-nano (non-removable default model) straight into the app bundle.
if [[ -f "$ROOT/assets/models/nano/config.json" ]]; then
  chmod -R u+w "$APP_DIR/Contents/Resources/models/nano" 2>/dev/null || true
  rm -rf "$APP_DIR/Contents/Resources/models/nano"
  mkdir -p "$APP_DIR/Contents/Resources/models/nano"
  cp "$ROOT/assets/models/nano/"* "$APP_DIR/Contents/Resources/models/nano/"
  chmod -R u+w "$APP_DIR/Contents/Resources/models/nano"
fi

# Optionally bundle the Python 3.12 runtime (ONNX + Pure-MLX, zero PyTorch) for standalone distribution.
rm -rf "$APP_DIR/Contents/Resources/runtime"
if [[ "$STANDALONE" -eq 1 ]]; then
  cp -R "$ROOT/.venv-onnx" "$APP_DIR/Contents/Resources/runtime"
  RT="$APP_DIR/Contents/Resources/runtime"
  SP="$RT/lib/python3.12/site-packages"
  # Trim verified unused dev/build/test/CLI assets (~31 MB) while keeping pip, onnxruntime, mlx & stdlib intact.
  rm -rf "$RT/lib/terminfo" \
         "$RT/lib/itcl4.3.0" "$RT/lib/sqlite3.45.3" "$RT/lib/thread2.8.10" \
         "$RT/lib/python3.12/pydoc_data" "$RT/lib/python3.12/lib2to3" "$RT/lib/python3.12/unittest" \
         "$SP/mlx/include" "$SP/mlx/share" "$SP/mlx/lib/cmake" \
         "$SP/numpy/_core/tests" "$SP/numpy/_core/include" "$SP/numpy/f2py" "$SP/numpy/typing" "$SP/numpy/testing" \
         "$SP/onnxruntime/transformers" "$SP/onnxruntime/quantization" "$SP/onnxruntime/tools" \
         "$SP/setuptools" "$SP/wheel"
  find "$RT/bin" -maxdepth 1 \( -type f -o -type l \) ! -name 'python*' -delete 2>/dev/null || true
  find "$RT" -type l ! -exec test -e {} \; -delete 2>/dev/null || true
  find "$RT" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
  # Catch external interpreter links and missing native libraries before signing.
  "$RT/bin/python" -I -B -c 'import pathlib, sys; root = pathlib.Path(sys.argv[1]).resolve(); assert pathlib.Path(sys.prefix).resolve() == root, "Runtime is not relocatable"; import kittenml, onnxruntime, mlx.core, tokenizers, tiktoken, soundfile, phonemizer, misaki, espeakng_loader, num2words' "$RT"
fi

clang -arch arm64 -mmacosx-version-min=14.0 -fobjc-arc -Wall -Wextra -Wno-unused-parameter -O2 \
  -framework Cocoa -framework Carbon -framework ApplicationServices -framework QuartzCore -framework UniformTypeIdentifiers -framework WebKit -framework AVFoundation -framework PDFKit \
  "$ROOT/macos/KittenReaderApp.m" \
  -o "$APP_DIR/Contents/MacOS/KittenReader"

cp "$ROOT/target/release/kitten-read" "$APP_DIR/Contents/MacOS/kitten-read"
cp "$ROOT/macos/Info.plist" "$APP_DIR/Contents/Info.plist"

# Verify every Mach-O binary inside the bundle respects LSMinimumSystemVersion (14.0).
"$PYTHON" -B - "$APP_DIR" <<'PY'
import pathlib, plistlib, re, subprocess, sys
app = pathlib.Path(sys.argv[1])
min_ver_str = plistlib.loads((app / "Contents/Info.plist").read_bytes())["LSMinimumSystemVersion"]
min_ver = tuple(int(x) for x in min_ver_str.split("."))
bad = []
for p in app.rglob("*"):
    if p.is_symlink() or not p.is_file():
        continue
    if p.suffix not in (".dylib", ".so", "") and "MacOS" not in p.parts:
        continue
    try:
        with open(p, "rb") as f:
            if f.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"):
                continue
    except OSError:
        continue
    out = subprocess.run(["otool", "-l", str(p)], capture_output=True, text=True, check=True).stdout
    m = re.search(r"cmd LC_BUILD_VERSION.*?minos ([0-9.]+)", out, re.S)
    if m and tuple(int(x) for x in m.group(1).split(".")) > min_ver:
        bad.append(f"{p.relative_to(app)} (minos={m.group(1)})")
if bad:
    raise SystemExit(f"Mach-O binaries exceed LSMinimumSystemVersion {min_ver_str}:\n  " + "\n  ".join(bad))
PY

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "Built and ad-hoc signed $APP_DIR (standalone=$STANDALONE)"
