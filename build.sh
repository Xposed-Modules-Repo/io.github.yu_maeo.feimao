#!/usr/bin/env bash
# 手动构建 LSPosed 模块 (不依赖 Gradle/AGP)
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
# Windows 版 javac/aapt2 不认 MSYS 路径 (/d/...)，统一转成 D:\...
WROOT="$(cygpath -w "$ROOT")"
SDK="${ANDROID_SDK:-D:/Android/Sdk}"
BT="$SDK/build-tools/35.0.0"
PLATFORM="$SDK/platforms/android-36/android.jar"
JBR="D:/Program Files/Android/Android Studio/jbr"
XPOSED_JAR="$WROOT\\libs\\api-82.jar"
WPLATFORM="$(cygpath -w "$PLATFORM")"
WBT="$(cygpath -w "$BT")"

# 版本号统一入口；LSPosed 仓库的 release tag 必须是 VersionCode-VersionName
VC="${VERSION_CODE:-3}"
VN="${VERSION_NAME:-1.1}"
# LSPosed 要求包名所有权可验证：必须以 io.github.<用户名> 开头
APP_ID="io.github.yu_maeo.feimao"

OUT="$ROOT/build"
rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/classes" "$OUT/dex" "$OUT/res"

echo "==> 1/7 编译资源"
"$BT/aapt2.exe" compile --dir "$ROOT/app/src/main/res" -o "$OUT/res/compiled.zip"

echo "==> 2/7 生成清单与 R.java"
# 手动构建需要在 manifest 里补 package 属性；源文件保持 AGP 兼容
python - "$ROOT/app/src/main/AndroidManifest.xml" "$OUT/AndroidManifest.xml" "$APP_ID" <<'PY'
import sys, re
src, dst, pkg = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(src, encoding='utf-8').read()
if 'package=' not in s.split('<application')[0]:
    s = s.replace('<manifest xmlns:android="http://schemas.android.com/apk/res/android">',
                  '<manifest xmlns:android="http://schemas.android.com/apk/res/android"\n    package="' + pkg + '">', 1)
open(dst, 'w', encoding='utf-8').write(s)
PY

"$BT/aapt2.exe" link \
  -o "$OUT/base.apk" \
  -I "$PLATFORM" \
  --manifest "$OUT/AndroidManifest.xml" \
  --java "$OUT/gen" \
  --min-sdk-version 21 \
  --target-sdk-version 34 \
  --version-code "$VC" \
  --version-name "$VN" \
  "$OUT/res/compiled.zip"

echo "==> 3/7 编译 Java"
"$JBR/bin/javac.exe" -encoding UTF-8 -source 8 -target 8 \
  -bootclasspath "$WPLATFORM" \
  -classpath "$WPLATFORM;$XPOSED_JAR" \
  -d "$(cygpath -w "$OUT/classes")" \
  $(find "$OUT/gen" "$ROOT/app/src/main/java" -name "*.java")

echo "==> 4/7 转 dex"
"$BT/d8.bat" --release --min-api 21 --lib "$WPLATFORM" --lib "$XPOSED_JAR" \
  --output "$(cygpath -w "$OUT/dex")" \
  $(find "$OUT/classes" -name "*.class")

echo "==> 5/7 编译 native"
NDK="${ANDROID_NDK:-D:/Android/Sdk/ndk/29.0.14206865}"
CC="$NDK/toolchains/llvm/prebuilt/windows-x86_64/bin/aarch64-linux-android21-clang.cmd"
mkdir -p "$OUT/lib/arm64-v8a"
"$CC" -O2 -fPIC -shared -Wall \
  -o "$(cygpath -w "$OUT/lib/arm64-v8a/libadpatch.so")" \
  "$(cygpath -w "$ROOT/app/src/main/jni/adpatch.c")" \
  -llog
ls -lh "$OUT/lib/arm64-v8a/libadpatch.so"

echo "==> 6/7 组装 APK"
python - "$OUT" <<'PY'
import sys, zipfile, shutil, os
out = sys.argv[1]
src, dst = os.path.join(out, 'base.apk'), os.path.join(out, 'unsigned.apk')
shutil.copyfile(src, dst)
with zipfile.ZipFile(dst, 'a', zipfile.ZIP_DEFLATED) as z:
    z.write(os.path.join(out, 'dex', 'classes.dex'), 'classes.dex')
    z.write('app/src/main/assets/xposed_init', 'assets/xposed_init')
    z.write(os.path.join(out, 'lib', 'arm64-v8a', 'libadpatch.so'),
            'lib/arm64-v8a/libadpatch.so')
print("packed")
PY

echo "==> 7/7 对齐并签名"
"$BT/zipalign.exe" -f -p 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

KS="$ROOT/debug.keystore"
if [ ! -f "$KS" ]; then
  "$JBR/bin/keytool.exe" -genkeypair -v -keystore "$KS" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
fi

"$BT/apksigner.bat" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
  --ks-key-alias androiddebugkey --out "$ROOT/FeimaoAdBlock.apk" "$OUT/aligned.apk"

"$BT/apksigner.bat" verify "$ROOT/FeimaoAdBlock.apk"
ls -lh "$ROOT/FeimaoAdBlock.apk"
echo "DONE"
