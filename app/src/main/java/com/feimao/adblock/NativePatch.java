package com.feimao.adblock;

import android.content.Context;
import android.content.pm.ApplicationInfo;

import java.io.File;

/**
 * 运营弹窗屏蔽: 直接改写 libapp.so 里 Dart AOT 快照的接口路径常量。
 *
 * 弹窗由 Flutter 渲染, Java 层没有挂点, 所以走 native:
 *   /appapi/index/alert_view  ->  /appapi/index/alert_vieX
 * 请求落到服务端 404, 拿不到 is_show:1 的数据, 弹窗自然不出现。
 *
 * 补丁在 JNI_OnLoad 起线程轮询, 等 libapp.so 映射进来后立即改写。
 */
public final class NativePatch {

    private static final String LIB = "libadpatch.so";
    private static final String SELF_PKG = "com.feimao.adblock";

    private NativePatch() {
    }

    /** 首选: 走 LSPosed 给模块类加载器配置的 native 库目录 */
    public static boolean init() {
        try {
            System.loadLibrary("adpatch");
            return true;
        } catch (Throwable ignored) {
            return false;
        }
    }

    /** 兜底: 直接按模块的 nativeLibraryDir 绝对路径加载 */
    public static boolean initWithContext(Context ctx) {
        try {
            ApplicationInfo ai = ctx.getPackageManager().getApplicationInfo(SELF_PKG, 0);
            String dir = ai.nativeLibraryDir;
            if (dir != null) {
                File so = new File(dir, LIB);
                if (so.exists()) {
                    System.load(so.getAbsolutePath());
                    return true;
                }
            }
        } catch (Throwable ignored) {
        }
        return false;
    }

    /** 手动触发一次补丁, 返回命中并改写的字节数 */
    public static native int patchNow();
}
