#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
# Build in a fixed local development directory, outside the synced workspace.
# Do not replace the separately installed app with an ad-hoc-signed binary.
COACH_DEFAULT_BUILD="$HOME/Library/Application Support/RealityCoach/Development"
COACH_DESTINATION="${COACH_APP_DIR:-$COACH_DEFAULT_BUILD}"
COACH_IDENTITY="${COACH_SIGN_IDENTITY:--}"
app_name="Clicktern"
bundle_id="dev.samuel.realitycoach"
if [[ "$COACH_DESTINATION" == "$COACH_DEFAULT_BUILD" ]]; then
    app_name="Clicktern 开发版"
    bundle_id="dev.samuel.realitycoach.development"
fi
APP="$COACH_DESTINATION/$app_name.app"
if [[ "$COACH_IDENTITY" == "-" && "$COACH_DESTINATION" != "$COACH_DEFAULT_BUILD" ]]; then
    print -u2 "未配置固定签名证书。临时签名只允许输出到本地 Development，不覆盖已授权的安装。"
    print -u2 "课程内容请更新本地 Courses 目录；正式安装需设置 COACH_SIGN_IDENTITY。"
    exit 2
fi
if [[ "$COACH_IDENTITY" != "-" ]]; then
    COACH_IDENTITIES=$(security find-identity -v -p codesigning)
    if ! print -r -- "$COACH_IDENTITIES" | /usr/bin/grep -Fq -- "$COACH_IDENTITY"; then
        print -u2 "找不到指定的有效代码签名身份；未修改应用。"
        exit 2
    fi
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -swift-version 5 -O -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/LibreOfficeCoach" -framework AppKit -framework SwiftUI -framework ApplicationServices -framework ScreenCaptureKit -framework Vision
cp fixtures/*.fods fixtures/*.rtf "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Courses"
cp Courses/*.json "$APP/Contents/Resources/Courses/"
cp CourseLab/workbuddy/advanced/*.json "$APP/Contents/Resources/Courses/"
cp CourseLab/workbuddy/explore/*.json "$APP/Contents/Resources/Courses/"
python3 - "$APP/Contents/Resources" <<'PY'
import json, sys
from pathlib import Path
sys.path.insert(0, 'Packaging')
from package import config, render_help
data=dict(config(),channel='development')
resources=Path(sys.argv[1])
(resources/'Product.json').write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
render_help(data,'development',resources/'Help')
PY
product_version=$(/usr/bin/plutil -extract version raw -o - "$APP/Contents/Resources/Product.json")
product_build=$(/usr/bin/plutil -extract build raw -o - "$APP/Contents/Resources/Product.json")
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleName</key><string>$app_name</string>
<key>CFBundleDisplayName</key><string>$app_name</string>
<key>CFBundleExecutable</key><string>LibreOfficeCoach</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$product_version</string>
<key>CFBundleVersion</key><string>$product_build</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>仅在手动启用本地画面文字识别时捕获目标练习窗口，所有识别在本地完成，不上传画面。</string>
</dict></plist>
PLIST
xattr -dr com.apple.FinderInfo "$APP" 2>/dev/null || true
if [[ "$COACH_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$COACH_IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "$APP"
