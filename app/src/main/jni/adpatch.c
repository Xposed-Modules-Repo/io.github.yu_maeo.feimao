// 飞猫去广告 - Dart AOT 快照字符串补丁
//
// 背景: 运营弹窗完全由 Flutter(Dart) 渲染, Java 层无挂点。
//       弹窗数据来自 GET /appapi/index/alert_view, 响应 is_show:1 即弹。
//       该路径字符串以明文常量存放在 libapp.so 的只读数据段,
//       直接把内存里的常量改掉 -> 请求 404 -> 无数据 -> 不弹窗。
//
// libapp.so 在 extractNativeLibs=false 时直接从 base.apk 映射,
// 因此按 base.apk 的映射逐段扫描, 命中后 mprotect 就地改写(等长)。

#include <jni.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <pthread.h>
#include <sys/mman.h>
#include <android/log.h>

#define TAG "FeimaoAdBlock"

static const char NEEDLE[] = "/appapi/index/alert_view";
static const char REPL[]   = "/appapi/index/alert_vieX";
#define NLEN ((int)(sizeof(NEEDLE) - 1))

static unsigned char *find_bytes(unsigned char *hay, size_t hlen,
                                 const char *needle, int nlen) {
    if (nlen <= 0 || hlen < (size_t) nlen) return NULL;
    unsigned char first = (unsigned char) needle[0];
    size_t last = hlen - (size_t) nlen;
    for (size_t i = 0; i <= last; i++) {
        if (hay[i] != first) continue;
        if (memcmp(hay + i, needle, (size_t) nlen) == 0) return hay + i;
    }
    return NULL;
}

static int prot_of(const char *perms) {
    int p = 0;
    if (perms[0] == 'r') p |= PROT_READ;
    if (perms[1] == 'w') p |= PROT_WRITE;
    if (perms[2] == 'x') p |= PROT_EXEC;
    return p;
}

static int try_patch(void) {
    FILE *f = fopen("/proc/self/maps", "r");
    if (!f) return 0;

    char line[1024];
    int total = 0;

    while (fgets(line, sizeof(line), f)) {
        if (!strstr(line, "com.zy.flt_yishang") || !strstr(line, "base.apk")) continue;

        unsigned long start = 0, end = 0;
        char perms[8];
        memset(perms, 0, sizeof(perms));
        if (sscanf(line, "%lx-%lx %7s", &start, &end, perms) != 3) continue;
        if (perms[0] != 'r') continue;

        size_t len = (size_t) (end - start);
        if (len < (size_t) NLEN || len > (size_t) 96 * 1024 * 1024) continue;

        unsigned char *base = (unsigned char *) start;
        if (!find_bytes(base, len, NEEDLE, NLEN)) continue;

        long pg = sysconf(_SC_PAGESIZE);
        unsigned long mstart = start & ~((unsigned long) pg - 1);
        size_t mlen = (size_t) ((end - mstart) + (unsigned long) pg - 1) &
                      ~((size_t) pg - 1);
        int orig = prot_of(perms);

        if (mprotect((void *) mstart, mlen, orig | PROT_WRITE) != 0) {
            __android_log_print(ANDROID_LOG_WARN, TAG,
                                "mprotect failed %lx-%lx", start, end);
            continue;
        }

        int n = 0;
        unsigned char *hit = base;
        size_t scanned = 0;
        while (scanned < len) {
            hit = find_bytes(base + scanned, len - scanned, NEEDLE, NLEN);
            if (!hit) break;
            memcpy(hit, REPL, (size_t) NLEN);
            n++;
            total++;
            scanned = (size_t) (hit - base) + (size_t) NLEN;
        }
        mprotect((void *) mstart, mlen, orig);

        __android_log_print(ANDROID_LOG_INFO, TAG,
                            "dart snapshot patched: %d site(s) @ %lx-%lx", n, start, end);
    }

    fclose(f);
    return total;
}

static void *worker(void *arg) {
    (void) arg;
    for (int i = 0; i < 400; i++) {
        if (try_patch() > 0) {
            __android_log_print(ANDROID_LOG_INFO, TAG, "alert_view disabled");
            return NULL;
        }
        usleep(100 * 1000);
    }
    __android_log_print(ANDROID_LOG_WARN, TAG, "alert_view patch timeout");
    return NULL;
}

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void) vm;
    (void) reserved;
    pthread_t t;
    if (pthread_create(&t, NULL, worker, NULL) == 0) pthread_detach(t);
    return JNI_VERSION_1_6;
}

JNIEXPORT jint JNICALL
Java_com_feimao_adblock_NativePatch_patchNow(JNIEnv *env, jclass cls) {
    (void) env;
    (void) cls;
    return (jint) try_patch();
}
