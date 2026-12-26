#!/bin/zsh
# Build Toolpad.app into ./build unless INSTALL=1, which installs to ~/Applications.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
APP_NAME="Toolpad"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"

mkdir -p "$BUILD_DIR"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"

echo "Compiling $APP_NAME..."
swiftc -O \
    -target arm64-apple-macos14.0 \
    -framework AppKit -framework SwiftUI -framework Combine -framework GameController -framework CoreHaptics \
    -framework CoreGraphics -framework ApplicationServices -framework IOKit \
    -framework CoreText -framework QuartzCore \
    Sources/ToolpadCore/*.swift Sources/ToolpadApp/*.swift \
    -o "$APP/Contents/MacOS/$APP_NAME"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/Licenses "$APP/Contents/Resources/"
cp Resources/Fonts/*.ttf Resources/Fonts/*.txt "$APP/Contents/Resources/Fonts/"

# The hardened runtime keeps other programs from loading code into an app that may press keys for you.
SIGN_IDENTITY="${TOOLPAD_SIGN_IDENTITY:-Toolpad Local Signing}"
[[ -f .sign-identity ]] && SIGN_IDENTITY="$(<.sign-identity)"
if security find-identity -v -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -qF "\"$SIGN_IDENTITY\""; then
    codesign --force --options runtime --sign "$SIGN_IDENTITY" --keychain "$HOME/Library/Keychains/login.keychain-db" \
        --identifier ai.buildx.toolpad --timestamp=none "$APP" >/dev/null
    echo "Signed with \"$SIGN_IDENTITY\" (stable Accessibility identity across rebuilds)"
else
    codesign --force --options runtime --sign - --identifier ai.buildx.toolpad --timestamp=none "$APP" >/dev/null 2>&1 || true
    echo "warning: identity \"$SIGN_IDENTITY\" not found; ad-hoc signed (run ./scripts/setup-signing.sh once, then grant Accessibility again)"
fi

echo "Built $APP"

if [[ "${INSTALL:-0}" == "1" ]]; then
    mkdir -p "$INSTALL_DIR"
    rm -rf "$INSTALL_DIR/$APP_NAME.app"
    cp -R "$APP" "$INSTALL_DIR/$APP_NAME.app"
    echo "Installed $INSTALL_DIR/$APP_NAME.app"
fi
