# 飞猫去广告（FeimaoAdBlock）

一个 LSPosed 模块，用于移除「飞猫」(`com.zy.flt_yishang`) 内的开屏广告、信息流广告，以及首页的运营活动弹窗。

- 作用域：`com.zy.flt_yishang`
- 最低 Xposed 版本：82（LSPosed / EdXposed 均可）
- 支持架构：arm64-v8a（native 补丁部分）

## 功能

| 项目 | 说明 |
|---|---|
| 开屏广告 | 不展示，直接进入应用 |
| 信息流广告 | 加载与展示全部失效 |
| 广告网络请求 | 配置、竞价、打点请求全部丢弃 |
| 首页运营弹窗 | 活动接口失效，不再弹出 |
| 摇一摇 | 随开屏广告一起去掉 |

## 安装

1. 安装模块 APK
2. 在 LSPosed 管理器中启用「飞猫去广告」
3. 作用域勾选「飞猫」(`com.zy.flt_yishang`)
4. 强制停止飞猫后重新打开

> 只对广告与运营弹窗生效，不影响应用本身的业务功能。

## 原理

广告由宅心聚合 SDK（`com.zhaixin` / ZXAD）提供，其所有广告类型的 `load()` / `show()`
都以 `AdvertManager.getInitConfig() == null` 作为统一失败前置判断。模块从不注入广告
平台适配层，而是切断这条公共路径：

1. `ZXAD.init` / `AdvertManager.init` 空转 —— 配置线程不启动
2. `AdvertManager.getInitConfig()` 恒返回 `null` —— 所有广告立即失败
3. Flutter 桥接层 `onMethodCall` 拦截 `init` / `showSplash` —— 避免初始化轮询，开屏跳过
4. `AdvertManager.StartRequest` 丢弃 —— 兜底切断竞价与打点

运营弹窗完全由 Flutter(Dart) 渲染，Java 层没有挂点。模块附带一个 native 补丁，
在 `libapp.so` 映射入内存后，把活动接口路径常量就地改写，使请求失效。

## 构建

需要 Android SDK（build-tools 35、platform android-36）、JDK 17+、NDK。

```bash
bash build.sh
# 产物: FeimaoAdBlock.apk
```

也可自定义版本号：

```bash
VERSION_CODE=3 VERSION_NAME=1.2 bash build.sh
```

`libs/api-82.jar` 为 Xposed API 82，已随仓库提供。

## 已知限制

- 依赖聚合 SDK 的类名与方法名。若目标应用升级后 SDK 混淆映射变化，hook 会失效，
  此时日志中会出现 `ClassNotFound`。可在 LSPosed 日志中查看 `[FeimaoAdBlock]` 前缀的记录。
- native 补丁按 `libapp.so` 中的明文字符串定位，Flutter 引擎或业务代码大改后可能需重新确认偏移。

## 发布约定

LSPosed 官方仓库要求 release 的 tag 为 `VersionCode-VersionName`，例如 `2-1.1`。

## 许可

MIT
