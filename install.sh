#!/bin/bash
set -e

APP_NAME="awf"
LABEL="com.awf.always-type-fast"
INSTALL_DIR="/Applications"
BUILD_CONFIG="release"
STAGING_DIR=".build/staging"
PREBUILT_DIR="PrebuiltAssets"
PREBUILT_CAR="$PREBUILT_DIR/Assets.car"
ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_DIR="$HOME/Library/Logs/awf"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$LABEL.plist"

echo "Building $APP_NAME..."

rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR" "$LOG_DIR" "$LAUNCH_AGENTS_DIR"

swift build -c $BUILD_CONFIG

BINARY_PATH=$(swift build -c $BUILD_CONFIG --show-bin-path)/TypeLogger
if [ ! -f "$BINARY_PATH" ]; then
    echo "Error: binary not found at $BINARY_PATH"
    exit 1
fi

echo "Creating app bundle..."
APP_BUNDLE="$STAGING_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Info.plist" "$CONTENTS_DIR/"

# SPM resource bundle — needs Info.plist so codesign accepts it
for bundle in "$ROOT_DIR/.build/release/"*.bundle; do
    if [ -d "$bundle" ]; then
        cp -r "$bundle" "$MACOS_DIR/"
        dest="$MACOS_DIR/$(basename "$bundle")"
        if [ ! -f "$dest/Info.plist" ]; then
            cat > "$dest/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.awf.always-type-fast.resources</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundlePackageType</key>
    <string>BNDL</string>
</dict>
</plist>
PLIST
        fi
    fi
done

# Asset catalog: compile with actool if available, otherwise use PrebuiltAssets/Assets.car
ICON_PATH="$ROOT_DIR/assets/AppIcon.icon"
if xcrun --find actool >/dev/null 2>&1; then
    echo "Compiling asset catalog..."
    mkdir -p "$PREBUILT_DIR"
    xcrun actool "$ICON_PATH" \
        --compile "$PREBUILT_DIR" \
        --output-partial-info-plist "$PREBUILT_DIR/actool-partial.plist" \
        --app-icon AppIcon \
        --platform macosx \
        --target-device mac \
        --minimum-deployment-target 13.0 \
        --output-format human-readable-text \
        && echo "Assets.car updated — commit this file for future builds." \
        || echo "Warning: actool failed, falling back to prebuilt Assets.car."
fi

if [ ! -f "$PREBUILT_CAR" ]; then
    echo "Error: $PREBUILT_CAR not found and actool is unavailable." >&2
    echo "Install full Xcode or commit PrebuiltAssets/Assets.car." >&2
    exit 1
fi

cp "$PREBUILT_CAR" "$RESOURCES_DIR/Assets.car"

echo "Signing..."
codesign -s - --force --deep "$APP_BUNDLE"

echo "Installing to $INSTALL_DIR..."
rm -rf "$INSTALL_DIR/$APP_NAME.app"
cp -R "$APP_BUNDLE" "$INSTALL_DIR/"

echo "Registering with Launch Services..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$INSTALL_DIR/$APP_NAME.app"
killall Dock 2>/dev/null || true

# LaunchAgent
APP_BINARY="$INSTALL_DIR/$APP_NAME.app/Contents/MacOS/$APP_NAME"
cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP_BINARY</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$LOG_DIR/stdout.log</string>
    <key>StandardErrorPath</key>
    <string>$LOG_DIR/stderr.log</string>
</dict>
</plist>
EOF

launchctl bootout gui/$(id -u) "$PLIST_PATH" >/dev/null 2>&1 || true
launchctl bootstrap gui/$(id -u) "$PLIST_PATH"
launchctl enable gui/$(id -u)/"$LABEL" >/dev/null 2>&1 || true
launchctl kickstart -k gui/$(id -u)/"$LABEL"

echo "Done. awf installed to $INSTALL_DIR and running."
echo "If the icon does not appear, run: killall Finder"
