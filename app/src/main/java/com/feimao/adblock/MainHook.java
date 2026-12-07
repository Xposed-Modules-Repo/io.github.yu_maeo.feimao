package com.feimao.adblock;

import android.content.Context;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XC_MethodReplacement;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage;

import java.lang.reflect.Method;

/**
 * 目标: com.zy.flt_yishang (飞猫)
 * 广告层: 宅心聚合 SDK com.zhaixin (ZXAD) + flutter_zxad 桥接
 *
 * 思路:
 *  1. 掐断 ZXAD 初始化 -> 服务端配置永远拿不到 -> getInitConfig() 恒为 null
 *  2. load()/show() 内部都靠 getInitConfig()==null 快速失败 (1001 SDK_NOT_INIT)
 *  3. showSplash 直接被拦，直接给 Dart 回 noAd 事件 -> 开屏跳过
 *
 * 不碰任何广告平台 SDK，兼容性最好。
 */
public class MainHook implements IXposedHookLoadPackage {

    private static final String TAG = "[FeimaoAdBlock] ";
    private static final String PKG = "com.zy.flt_yishang";

    /** 跳过开屏: true = 收到 showSplash 直接回 noAd, 不展示 */
    private static final boolean SKIP_SPLASH = true;
    /** 彻底阻断广告网络请求(配置/竞价/打点) */
    private static final boolean BLOCK_NETWORK = true;

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lp) {
        if (!PKG.equals(lp.packageName)) return;
        log("loaded in " + lp.packageName + " pid=" + android.os.Process.myPid());

        ClassLoader cl = lp.classLoader;

        // 最早加载: 运营弹窗的接口常量要赶在首次请求前改掉
        loadNativePatch(cl);

        hookInit(cl);
        hookInitConfig(cl);
        if (BLOCK_NETWORK) hookNetwork(cl);
        hookFlutterBridge(cl);

        log("all hooks installed");
    }

    /**
     * 加载 native 补丁。首选 loadLibrary; 失败则等 Application.attach 拿到 Context,
     * 按模块的 nativeLibraryDir 绝对路径加载, 避开类加载器路径差异。
     */
    private void loadNativePatch(ClassLoader cl) {
        if (NativePatch.init()) {
            log("native patch loaded");
            return;
        }
        log("loadLibrary failed, waiting for Application.attach");
        try {
            XposedHelpers.findAndHookMethod("android.app.Application", cl, "attach",
                    Context.class,
                    new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam p) {
                            Context ctx = (Context) p.args[0];
                            if (NativePatch.initWithContext(ctx)) {
                                log("native patch loaded via nativeLibraryDir");
                            } else {
                                log("native patch load FAILED");
                            }
                        }
                    });
        } catch (Throwable t) {
            log("native fallback hook failed: " + t);
        }
    }

    /** 1. ZXAD.init / AdvertManager.init 全部空转，配置线程与初始化都不跑 */
    private void hookInit(ClassLoader cl) {
        try {
            XposedHelpers.findAndHookMethod("com.zhaixin.ZXAD", cl, "init",
                    Context.class, String.class,
                    new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam p) {
                            log("ZXAD.init blocked, appId=" + p.args[1]);
                            p.setResult(null);
                        }
                    });
            log("ZXAD.init hooked");
        } catch (Throwable t) {
            log("ZXAD.init hook failed: " + t);
        }

        try {
            XposedHelpers.findAndHookMethod("com.zhaixin.manager.AdvertManager", cl, "init",
                    Context.class, String.class,
                    new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam p) {
                            log("AdvertManager.init blocked");
                            p.setResult(null);
                        }
                    });
            log("AdvertManager.init hooked");
        } catch (Throwable t) {
            log("AdvertManager.init hook failed: " + t);
        }
    }

    /** 2. 所有广告 load/show 的统一前置判断，恒 null -> 立即失败，不发请求 */
    private void hookInitConfig(ClassLoader cl) {
        try {
            XposedHelpers.findAndHookMethod("com.zhaixin.manager.AdvertManager", cl,
                    "getInitConfig",
                    XC_MethodReplacement.returnConstant(null));
            log("getInitConfig -> null");
        } catch (Throwable t) {
            log("getInitConfig hook failed: " + t);
        }
    }

    /** 3. 兜底: 丢弃所有广告请求(Volley)，含竞价与打点 */
    private void hookNetwork(ClassLoader cl) {
        try {
            XposedHelpers.findAndHookMethod("com.zhaixin.manager.AdvertManager", cl,
                    "StartRequest", "com.zhaixin.volley.Request",
                    new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam p) {
                            p.setResult(null);
                        }
                    });
            log("StartRequest dropped");
        } catch (Throwable t) {
            log("StartRequest hook failed: " + t);
        }
    }

    /** 4. Flutter 桥接: init 直接成功(避开 20s 轮询)，showSplash 立即回 noAd */
    private void hookFlutterBridge(ClassLoader cl) {
        try {
            XposedHelpers.findAndHookMethod("com.zhaixin.flutter_zxad.FlutterZxadPlugin", cl,
                    "onMethodCall",
                    "io.flutter.plugin.common.MethodCall",
                    "io.flutter.plugin.common.MethodChannel$Result",
                    new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam p) {
                            Object call = p.args[0];
                            Object result = p.args[1];
                            String method;
                            try {
                                method = (String) XposedHelpers.getObjectField(call, "method");
                            } catch (Throwable t) {
                                return;
                            }
                            if (method == null) return;

                            switch (method) {
                                case "init":
                                    log("bridge init -> true");
                                    success(cl, result, Boolean.TRUE);
                                    p.setResult(null);
                                    break;

                                case "showSplash":
                                    if (SKIP_SPLASH) {
                                        // 原生 load() 因 getInitConfig()==null 已自动回 noAd，
                                        // 这里只要不展示即可，避免重复发事件导致 Dart 侧重复关闭
                                        log("showSplash blocked, view=" + viewIdOf(call));
                                        success(cl, result, null);
                                        p.setResult(null);
                                    }
                                    break;

                                case "getSdkVersion":
                                    // 返回真实版本号，避免 Dart 侧做版本比较时崩
                                    success(cl, result, "2.8.2");
                                    p.setResult(null);
                                    break;

                                default:
                                    break;
                            }
                        }
                    });
            log("FlutterZxadPlugin.onMethodCall hooked");
        } catch (Throwable t) {
            log("Flutter bridge hook failed: " + t);
        }
    }

    private static int viewIdOf(Object methodCall) {
        try {
            Object v = XposedHelpers.callMethod(methodCall, "argument", "viewId");
            if (v instanceof Integer) return (Integer) v;
        } catch (Throwable ignored) {
        }
        return 0;
    }

    private static void success(ClassLoader cl, Object result, Object value) {
        try {
            Class<?> resultCls = XposedHelpers.findClass(
                    "io.flutter.plugin.common.MethodChannel$Result", cl);
            Method m = resultCls.getMethod("success", Object.class);
            m.invoke(result, value);
        } catch (Throwable t) {
            log("result.success failed: " + t);
        }
    }

    private static void log(String s) {
        XposedBridge.log(TAG + s);
    }
}
