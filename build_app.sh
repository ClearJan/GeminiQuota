#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="GeminiQuota"
WIDGET_NAME="GeminiQuotaWidget"
BUNDLE_ID="com.opensource.geminiquota"
WIDGET_ID="${BUNDLE_ID}.widget"
VERSION="1.0.0"
ARCH="$(uname -m)"
MIN_MACOS="14.0"
SDK_PATH="$(xcrun --show-sdk-path)"
SDK_VERSION="$(xcrun --show-sdk-version 2>/dev/null || echo 15.0)"
APP_BUNDLE="${PROJECT_DIR}/${APP_NAME}.app"
APPEX_BUNDLE="${APP_BUNDLE}/Contents/PlugIns/${WIDGET_NAME}.appex"
MAKE_DMG=false

for arg in "$@"; do
  case "$arg" in
    --dmg) MAKE_DMG=true ;;
  esac
done

echo "🎨 Checking macOS App Icon..."
cd "${PROJECT_DIR}"
ICON_DIR="${PROJECT_DIR}/Assets"
ICON_ICNS="${ICON_DIR}/AppIcon.icns"
mkdir -p "${ICON_DIR}"

if [ ! -f "${ICON_ICNS}" ]; then
  swift scripts/generate_icon.swift "${ICON_ICNS}"
fi

echo "🔨 Compiling main app ${APP_NAME} (${ARCH}, macOS ${MIN_MACOS}+)..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"
mkdir -p "${APP_BUNDLE}/Contents/PlugIns"

APP_SOURCES=(
  Sources/Shared/WidgetSharedModels.swift
  Sources/GeminiQuota/Models/AccountModels.swift
  Sources/GeminiQuota/Services/BatteryService.swift
  Sources/GeminiQuota/Services/QuotaParser.swift
  Sources/GeminiQuota/Services/QuotaFetcher.swift
  Sources/GeminiQuota/Services/AccountStore.swift
  Sources/GeminiQuota/Views/AccountLoginSheet.swift
  Sources/GeminiQuota/Views/DashboardView.swift
  Sources/GeminiQuota/Views/MenuBarPopoverView.swift
  Sources/GeminiQuota/GeminiQuotaApp.swift
)

swiftc \
  -O \
  -parse-as-library \
  -target "${ARCH}-apple-macosx${MIN_MACOS}" \
  -sdk "${SDK_PATH}" \
  -framework AppKit \
  -framework SwiftUI \
  -framework WebKit \
  -framework IOKit \
  -framework WidgetKit \
  "${APP_SOURCES[@]}" \
  -o "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ICON_ICNS}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

cat > "${APP_BUNDLE}/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleSupportedPlatforms</key>
    <array><string>MacOSX</string></array>
    <key>DTPlatformName</key>
    <string>macosx</string>
    <key>DTSDKName</key>
    <string>macosx${SDK_VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>${BUNDLE_ID}</string>
            <key>CFBundleURLSchemes</key>
            <array><string>geminiquota</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

echo "🧩 Compiling native macOS WidgetKit extension (${WIDGET_NAME}.appex)..."
mkdir -p "${APPEX_BUNDLE}/Contents/MacOS"
mkdir -p "${APPEX_BUNDLE}/Contents/Resources"

WIDGET_SOURCES=(
  Sources/Shared/WidgetSharedModels.swift
  Sources/Widget/GeminiQuotaWidget.swift
)

swiftc \
  -O \
  -parse-as-library \
  -application-extension \
  -target "${ARCH}-apple-macosx${MIN_MACOS}" \
  -sdk "${SDK_PATH}" \
  -framework SwiftUI \
  -framework WidgetKit \
  -framework Foundation \
  -Xlinker -e -Xlinker _NSExtensionMain \
  "${WIDGET_SOURCES[@]}" \
  -o "${APPEX_BUNDLE}/Contents/MacOS/${WIDGET_NAME}"

chmod +x "${APPEX_BUNDLE}/Contents/MacOS/${WIDGET_NAME}"

cat > "${APPEX_BUNDLE}/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleName</key>
    <string>${WIDGET_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>GeminiQuota</string>
    <key>CFBundleExecutable</key>
    <string>${WIDGET_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${WIDGET_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleSupportedPlatforms</key>
    <array><string>MacOSX</string></array>
    <key>DTPlatformName</key>
    <string>macosx</string>
    <key>DTSDKName</key>
    <string>macosx${SDK_VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
PLIST

echo "✍️  Ad-hoc signing WidgetKit extension (sandboxed) and host app..."
codesign --force --sign - --timestamp=none --entitlements Sources/Widget/widget.entitlements "${APPEX_BUNDLE}"
codesign --force --sign - --timestamp=none "${APP_BUNDLE}"

codesign --verify --strict "${APPEX_BUNDLE}"
codesign --verify --strict "${APP_BUNDLE}"

echo "✅ App + WidgetKit Extension ready: ${APP_BUNDLE}"
ls -lh "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" "${APPEX_BUNDLE}/Contents/MacOS/${WIDGET_NAME}"

if [ "${MAKE_DMG}" = true ]; then
  echo "📀 Packaging distributable DMG into dist/..."
  mkdir -p "${PROJECT_DIR}/dist"
  DMG_OUT="${PROJECT_DIR}/dist/${APP_NAME}-${VERSION}-${ARCH}.dmg"
  rm -f "${DMG_OUT}" "${PROJECT_DIR}/dist/"*.zip

  DMG_STAGE="/tmp/${APP_NAME}_dmg_stage"
  rm -rf "${DMG_STAGE}"
  mkdir -p "${DMG_STAGE}"
  cp -R "${APP_BUNDLE}" "${DMG_STAGE}/"
  ln -s /Applications "${DMG_STAGE}/Applications"

  hdiutil create -volname "${APP_NAME}" -srcfolder "${DMG_STAGE}" -ov -format UDZO "${DMG_OUT}" >/dev/null
  rm -rf "${DMG_STAGE}"
  echo "✅ DMG ready: ${DMG_OUT}"
  ls -lh "${PROJECT_DIR}/dist/"
fi
