#!/usr/bin/env bash

# Mac Mouse Fix Sparkle 自动化发布脚本
# 用法: ./scripts/release.sh <版本号>
# 示例: ./scripts/release.sh 3.1.2

set -euo pipefail

VERSION=${1:-}

if [ -z "$VERSION" ]; then
    echo "错误: 请提供版本号 (例如: 3.1.2)"
    exit 1
fi


# 签名校验函数：确保生成的 EdDSA 签名与 App 内置公钥一致
verify_signature() {
    local zip_path="$1"
    local signature="$2"
    local pubkey="$3"
    local arch="$4"

    echo "正在校验 $arch 的签名是否与内置公钥匹配..."
    
    local verify_result
    verify_result=$(swift - "$zip_path" "$signature" "$pubkey" <<'EOF'
import Foundation
import CryptoKit

let arguments = CommandLine.arguments
guard arguments.count >= 4 else {
    print("Invalid arguments")
    exit(1)
}

let zipPath = arguments[1]
let signatureBase64 = arguments[2]
let publicKeyBase64 = arguments[3]

guard let pubKeyData = Data(base64Encoded: publicKeyBase64) else {
    print("Error: Failed to base64 decode public key.")
    exit(1)
}
guard let sigData = Data(base64Encoded: signatureBase64) else {
    print("Error: Failed to base64 decode signature.")
    exit(1)
}
guard let fileData = try? Data(contentsOf: URL(fileURLWithPath: zipPath)) else {
    print("Error: Failed to read zip file data.")
    exit(1)
}

do {
    let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: pubKeyData)
    if publicKey.isValidSignature(sigData, for: fileData) {
        print("OK")
        exit(0)
    } else {
        print("FAIL")
        exit(1)
    }
} catch {
    print("Error: \(error)")
    exit(1)
}
EOF
)

    if [ "$verify_result" != "OK" ]; then
        echo "===================================================="
        echo "错误: $arch 的签名校验失败！"
        echo "生成的签名与 App 内置的 SUPublicEDKey 不匹配。"
        echo "内置公钥: $pubkey"
        echo "这通常是因为您的 Keychain 中存储了其他项目 (如其他使用 Sparkle 的 App) 的私钥，"
        echo "导致默认的 'ed25519' 账号读取到了错误的私钥。"
        echo "请在 Keychain 中为 Mac Mouse Fix 使用专有的私钥并清理冲突的记录。"
        echo "===================================================="
        exit 1
    else
        echo "$arch 签名校验通过！"
    fi
}

# 1. 配置路径
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASE_DIR="$PROJECT_DIR/releases"
APPCAST_FILE="$PROJECT_DIR/appcast.xml"
SIGN_TOOL="${SIGN_TOOL:-}"
if [ -z "$SIGN_TOOL" ]; then
    SIGN_TOOL=$(find "$HOME/Library/Developer/Xcode/DerivedData.noindex" "$HOME/Library/Developer/Xcode/DerivedData" -path "*/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" -type f 2>/dev/null | head -n 1 || true)
fi
if [ -z "$SIGN_TOOL" ] || [ ! -x "$SIGN_TOOL" ]; then
    echo "错误: 找不到 Sparkle sign_update。请先构建项目或设置 SIGN_TOOL=/path/to/sign_update"
    exit 1
fi

sign_update_file() {
    local source_file="$1"
    local raw_output

    if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
        if ! raw_output=$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SIGN_TOOL" --ed-key-file - -p "$source_file" 2>&1); then
            echo "错误: 签名生成失败: $raw_output" >&2
            return 1
        fi
    else
        if ! raw_output=$("$SIGN_TOOL" -p "$source_file" 2>&1); then
            echo "错误: 签名生成失败: $raw_output" >&2
            return 1
        fi
    fi

    local signature
    signature=$(printf '%s\n' "$raw_output" | grep -Eo '[A-Za-z0-9+/]{80,}={0,2}' | tail -n 1 || true)

    if [ -z "$signature" ] || printf '%s\n' "$raw_output" | grep -qiE 'ERROR|Signing key not found'; then
        echo "错误: sign_update 未返回有效 EdDSA 签名: $raw_output" >&2
        return 1
    fi

    printf '%s' "$signature"
}

# Sparkle 1.x clients need a single enclosure that works on either architecture.
mkdir -p "$RELEASE_DIR"
ASSET="Mac_Mouse_Fix_${VERSION}_universal.zip"
ZIP="$RELEASE_DIR/$ASSET"
URL="https://github.com/ShawnRn/mac-mouse-fix/releases/download/v$VERSION/$ASSET"
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/macmousefix-release.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Mac Mouse Fix.app"

if [[ "${2:-}" == --verify-remote ]]; then
    curl -fsSL --retry 3 "$URL" -o "$STAGE/$ASSET"
    cmp "$ZIP" "$STAGE/$ASSET"
    ditto -x -k "$STAGE/$ASSET" "$STAGE"
else
    SOURCE="${APP_BUNDLE:-$PROJECT_DIR/Mac Mouse Fix_universal.app}"
    ditto --noextattr --norsrc "$SOURCE" "$APP"
    xattr -cr "$APP"
fi

CONTENTS="$APP/Contents"
HELPER="$CONTENTS/Library/LoginItems/Mac Mouse Fix Helper.app"
UPDATER="$CONTENTS/Frameworks/Sparkle.framework/Resources/Autoupdate.app"
for bundle in "$APP" "$HELPER" "$UPDATER"; do
    codesign --verify --deep --strict "$bundle"
done
for binary in "$CONTENTS/MacOS/Mac Mouse Fix" "$HELPER/Contents/MacOS/Mac Mouse Fix Helper" \
              "$UPDATER/Contents/MacOS/Autoupdate" "$UPDATER/Contents/MacOS/fileop"; do
    [[ -x "$binary" ]] || { echo "Missing executable: $binary" >&2; exit 1; }
    lipo "$binary" -verify_arch arm64
    lipo "$binary" -verify_arch x86_64
done

read_plist() {
    /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"
}
BUILD=$(read_plist "$APP" CFBundleVersion)
MIN_OS=$(read_plist "$APP" LSMinimumSystemVersion)
PUBLIC_KEY=$(read_plist "$APP" SUPublicEDKey)
for bundle in "$APP" "$HELPER"; do
    [[ "$(read_plist "$bundle" CFBundleShortVersionString)" == "$VERSION" &&
       "$(read_plist "$bundle" CFBundleVersion)" == "$BUILD" ]] || {
        echo "Version mismatch: $bundle" >&2
        exit 1
    }
done
[[ "$PUBLIC_KEY" == "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$PROJECT_DIR/App/SupportFiles/Info.plist")" ]]

if [[ "${2:-}" == --verify-remote ]]; then
    SIGNATURE=$(xmllint --xpath 'string(//enclosure/@*[local-name()="edSignature"])' "$APPCAST_FILE")
    verify_signature "$STAGE/$ASSET" "$SIGNATURE" "$PUBLIC_KEY" universal
    exit 0
fi

ditto -c -k --noextattr --norsrc --keepParent "$APP" "$STAGE/$ASSET"
SIGNATURE=$(sign_update_file "$STAGE/$ASSET")
verify_signature "$STAGE/$ASSET" "$SIGNATURE" "$PUBLIC_KEY" universal
mv "$STAGE/$ASSET" "$ZIP"
SIZE=$(stat -f%z "$ZIP")
cat > "$APPCAST_FILE" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        <title>Mac Mouse Fix</title>
        <item>
            <title>$VERSION</title>
            <pubDate>$(date -R)</pubDate>
            <sparkle:version>$BUILD</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
            <enclosure url="$URL" type="application/octet-stream" sparkle:os="macos" sparkle:edSignature="$SIGNATURE" length="$SIZE"/>
        </item>
    </channel>
</rss>
EOF
echo "Generated $ZIP and $APPCAST_FILE"
