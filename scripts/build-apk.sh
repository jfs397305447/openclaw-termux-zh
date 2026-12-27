#!/bin/bash
# Build the OpenClaw Flutter APK
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$SCRIPT_DIR/.."
FLUTTER_DIR="$PROJECT_DIR/flutter_app"
JNI_LIBS_DIR="$FLUTTER_DIR/android/app/src/main/jniLibs"

# Resolve the flutter command: PATH first, then flutter.sdk from local.properties.
# Windows Git Bash only ships flutter.bat, so fall back to it as well.
resolve_flutter() {
    if command -v flutter >/dev/null 2>&1; then
        echo "flutter"
        return
    fi
    if command -v flutter.bat >/dev/null 2>&1; then
        echo "flutter.bat"
        return
    fi
    local local_props="$FLUTTER_DIR/android/local.properties"
    if [ -f "$local_props" ]; then
        local sdk
        sdk=$(grep -E '^flutter\.sdk=' "$local_props" | head -1 | cut -d= -f2- | sed 's/\\\\/\//g')
        for candidate in "$sdk/bin/flutter" "$sdk/bin/flutter.bat"; do
            if [ -x "$candidate" ] || [ -f "$candidate" ]; then
                echo "$candidate"
                return
            fi
        done
    fi
    echo "flutter"
}

FLUTTER_BIN="$(resolve_flutter)"

echo "=== OpenClaw APK Build ==="
echo ""

# Step 1: Fetch proot binaries if not present
if [ ! -f "$JNI_LIBS_DIR/arm64-v8a/libproot.so" ] || [ ! -f "$JNI_LIBS_DIR/arm64-v8a/libprootloader.so" ]; then
    echo "[1/3] Fetching PRoot binaries..."
    echo "      Note: fetch-proot-binaries.sh needs curl, ar and zstd (use WSL/Linux on Windows)."
    bash "$SCRIPT_DIR/fetch-proot-binaries.sh"
else
    echo "[1/3] PRoot binaries already present"
fi
echo ""

# Step 2: Get Flutter dependencies
echo "[2/3] Getting Flutter dependencies..."
cd "$FLUTTER_DIR"
"$FLUTTER_BIN" pub get
echo ""

# Step 3: Build ARM64 full release APK (matches the bundled runtime)
echo "[3/3] Building ARM64 release APK..."
"$FLUTTER_BIN" build apk --release --split-per-abi --target-platform android-arm64
echo ""

APK_PATH="$FLUTTER_DIR/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
if [ -f "$APK_PATH" ]; then
    echo "=== Build Successful ==="
    echo "APK: $APK_PATH"
    echo "Size: $(du -h "$APK_PATH" | cut -f1)"
    echo ""
    echo "Install: adb install $APK_PATH"
else
    echo "=== Build Failed ==="
    exit 1
fi
