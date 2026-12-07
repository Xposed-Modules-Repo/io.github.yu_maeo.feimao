#!/usr/bin/env bash
# 一键发布到 GitHub（LSPosed 官方库的前置步骤）
#
# 用法:
#   GH_TOKEN=ghp_xxx GH_USER=你的GitHub用户名 bash publish.sh
#
# GH_TOKEN 需要在 https://github.com/settings/tokens 创建，勾选 repo 权限。
# 脚本会: 构建 -> 创建仓库(已存在则跳过) -> push -> 创建 release 并上传 APK
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

PKG="com.feimao.adblock"
DESC="飞猫去广告"
VC="${VERSION_CODE:-2}"
VN="${VERSION_NAME:-1.1}"
TAG="$VC-$VN"          # LSPosed 要求: VersionCode-VersionName
APK="$ROOT/FeimaoAdBlock.apk"

: "${GH_TOKEN:?请设置 GH_TOKEN}"
: "${GH_USER:?请设置 GH_USER（你的 GitHub 用户名）}"

echo "==> 1/5 构建"
ANDROID_SDK="${ANDROID_SDK:-D:/Android/Sdk}" VERSION_CODE="$VC" VERSION_NAME="$VN" bash build.sh >/dev/null
ls -lh "$APK"

echo "==> 2/5 创建仓库 $PKG"
CODE=$(curl -s -o /tmp/gh_repo.json -w "%{http_code}" \
  -X POST https://api.github.com/user/repos \
  -H "Authorization: Bearer $GH_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d "{\"name\":\"$PKG\",\"description\":\"$DESC\",\"private\":false,\"has_issues\":true}")
if [ "$CODE" = "201" ]; then
  echo "    已创建"
elif [ "$CODE" = "422" ]; then
  echo "    仓库已存在，继续"
else
  echo "    创建失败 http=$CODE"; cat /tmp/gh_repo.json; exit 1
fi

echo "==> 3/5 推送代码"
git remote remove origin 2>/dev/null || true
git remote add origin "https://github.com/$GH_USER/$PKG.git"
git -c credential.helper= push "https://x-access-token:$GH_TOKEN@github.com/$GH_USER/$PKG.git" \
  main:main --force-with-lease 2>&1 | tail -3
git -c credential.helper= push "https://x-access-token:$GH_TOKEN@github.com/$GH_USER/$PKG.git" \
  "refs/tags/$TAG:refs/tags/$TAG" --force 2>/dev/null || \
git tag -f "$TAG" && git -c credential.helper= push \
  "https://x-access-token:$GH_TOKEN@github.com/$GH_USER/$PKG.git" "refs/tags/$TAG"

echo "==> 4/5 创建 release $TAG"
BODY="## 飞猫去广告 v$VN

- 拦截宅心聚合广告（开屏 / 信息流）
- 跳过开屏展示
- 屏蔽首页运营活动弹窗
- 作用域: \`com.zy.flt_yishang\`"
UP=$(curl -s -X POST "https://api.github.com/repos/$GH_USER/$PKG/releases" \
  -H "Authorization: Bearer $GH_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d "{\"tag_name\":\"$TAG\",\"target_commitish\":\"main\",\"name\":\"v$VN\",\"body\":$(python -c "import json,sys;print(json.dumps(sys.argv[1]))" "$BODY")}" \
  | python -c "import json,sys;d=json.load(sys.stdin);print(d.get('upload_url','').split('{')[0] or d.get('message',''))")

if [ -z "$UP" ] || [ "${UP#http}" = "$UP" ]; then
  echo "    release 创建失败: $UP"; exit 1
fi
echo "    $UP"

echo "==> 5/5 上传 APK"
curl -s -X POST "$UP?name=FeimaoAdBlock-$TAG.apk" \
  -H "Authorization: Bearer $GH_TOKEN" \
  -H "Content-Type: application/octet-stream" \
  --data-binary @"$APK" | python -c "import json,sys;d=json.load(sys.stdin);print('    uploaded:',d.get('browser_download_url') or d.get('message'))"

echo
echo "完成。下一步到 https://modules.lsposed.org/submission/ 提交:"
echo "    https://github.com/$GH_USER/$PKG"
