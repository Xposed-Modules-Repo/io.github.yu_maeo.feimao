# 飞猫去广告

移除「飞猫」（`com.zy.flt_yishang`）内的开屏广告、信息流广告与首页运营弹窗。

## 功能

| 项目 | 说明 |
|---|---|
| 开屏广告 | 不展示，直接进入应用 |
| 信息流广告 | 加载与展示全部失效 |
| 广告网络请求 | 配置、竞价、打点请求全部丢弃 |
| 首页运营弹窗 | 活动接口失效，不再弹出 |
| 摇一摇 | 随开屏广告一起去掉 |

## 环境要求

- LSPosed 或 EdXposed（Xposed API 82+）
- 目标应用：`com.zy.flt_yishang`
- 架构：arm64-v8a

## 安装

1. 下载并安装模块 APK
2. 在 LSPosed 管理器中启用「飞猫去广告」
3. 作用域勾选「飞猫」（`com.zy.flt_yishang`）
4. 强制停止飞猫后重新打开

只对广告与运营弹窗生效，不影响应用本身的业务功能。

## 原理

广告由宅心聚合 SDK（`com.zhaixin` / ZXAD）提供，其所有广告类型的加载与展示都以
`AdvertManager.getInitConfig() == null` 作为统一失败前置判断。模块不注入任何广告平台
适配层，而是切断这条公共路径：

1. `ZXAD.init` / `AdvertManager.init` 空转，配置线程不启动
2. `AdvertManager.getInitConfig()` 恒返回 `null`，所有广告立即失败
3. Flutter 桥接层拦截 `init` / `showSplash`，避免初始化轮询并跳过开屏
4. `AdvertManager.StartRequest` 丢弃，兜底切断竞价与打点

首页运营弹窗完全由 Flutter(Dart) 渲染，Java 层没有挂点。模块附带一个 native 补丁，
在 `libapp.so` 映射入内存后，把活动接口路径常量就地改写，使请求失效。

## 已知限制

- 依赖目标应用内聚合 SDK 的类名与方法名。应用升级后若混淆映射变化，hook 会失效，
  此时 LSPosed 日志中会出现 `ClassNotFound`。
- native 补丁按 `libapp.so` 内的明文字符串定位，业务代码大改后可能需要重新确认。

## 源码

https://github.com/yu-maeo/io.github.yu_maeo.feimao

## 许可

MIT
