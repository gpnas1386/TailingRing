// TLMod.m — 台铃智能魔改 dylib v3
// 功能1: 底部导航栏仅保留 我的+爱车
// 功能2: BLE 连接成功后自动触发寻车响铃
// 功能3: 全量崩溃探针 → 写日志到 Documents/TLMod_crash.log

#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <signal.h>
#import <execinfo.h>
#import <dlfcn.h>
#import <sys/stat.h>

static NSString *TLModLogPath(void) {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docs = paths.firstObject;
    return [docs stringByAppendingPathComponent:@"TLMod_crash.log"];
}

static void TLModLog(NSString *msg) {
    NSString *path = TLModLogPath();
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } else {
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
    NSLog(@"[TLMod] %@", msg);
}

// MARK: - 崩溃探针
static void TLModSignalHandler(int sig) {
    void *bt[32];
    int n = backtrace(bt, 32);
    NSMutableString *log = [NSMutableString string];
    [log appendFormat:@"\n=== SIGNAL %d ===\n", sig];
    [log appendFormat:@"backtrace (%d frames):\n", n];
    for (int i = 0; i < n; i++) {
        Dl_info info;
        if (dladdr(bt[i], &info)) {
            [log appendFormat:@"  [%d] %p %s %s\n", i, bt[i], info.dli_fname ?: "?", info.dli_sname ?: "?"];
        } else {
            [log appendFormat:@"  [%d] %p\n", i, bt[i]];
        }
    }
    // also write raw to stderr
    write(STDERR_FILENO, [log UTF8String], [log lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
    TLModLog(log);
    // re-raise to get crash report
    signal(sig, SIG_DFL);
    raise(sig);
}

static void TLModExceptionHandler(NSException *exception) {
    NSString *log = [NSString stringWithFormat:
        @"\n=== UNCAUGHT EXCEPTION ===\nname: %@\nreason: %@\nuserInfo: %@\nstack:\n%@",
        exception.name, exception.reason,
        exception.userInfo ?: @"nil",
        exception.callStackSymbols ?: @"nil"];
    TLModLog(log);
}

// MARK: - Tab Bar 过滤
static NSArray<NSString *> *kHideTitles(void) {
    return @[@"商城", @"服务", @"圈子"];
}

static BOOL shouldHide(NSString *title) {
    if (title.length == 0) return NO;
    for (NSString *h in kHideTitles()) {
        if ([title rangeOfString:h].location != NSNotFound) return YES;
    }
    return NO;
}

static IMP g_orig_vcs = NULL;

@interface UITabBarController (TLMod)
- (NSArray *)tl_viewControllers;
@end

@implementation UITabBarController (TLMod)
- (NSArray *)tl_viewControllers {
    @try {
        NSArray *orig = ((NSArray*(*)(id,SEL))g_orig_vcs)(self, _cmd);
        if (!orig) return orig;
        NSMutableArray *keep = [NSMutableArray array];
        for (UIViewController *vc in orig) {
            NSString *title = vc.tabBarItem.title ?: vc.title ?: @"";
            if (!shouldHide(title)) [keep addObject:vc];
        }
        if (keep.count == 0) return orig;
        if (self.selectedIndex >= (NSInteger)keep.count) self.selectedIndex = 0;
        TLModLog([NSString stringWithFormat:@"tab filter: %lu → %lu", (unsigned long)orig.count, (unsigned long)keep.count]);
        return keep;
    } @catch (NSException *e) {
        TLModLog([NSString stringWithFormat:@"tab filter error: %@", e]);
        return ((NSArray*(*)(id,SEL))g_orig_vcs)(self, _cmd);
    }
}
@end

// MARK: - BLE 连接自动寻车
#define MAX_SWIZZLE 256
static Class g_swizzled_classes[MAX_SWIZZLE];
static IMP g_swizzled_imps[MAX_SWIZZLE];
static int g_swizzled_count = 0;

static IMP TLMod_getOrigIMP(id self) {
    Class cls = object_getClass(self);
    for (int i = 0; i < g_swizzled_count; i++) {
        if (g_swizzled_classes[i] == cls) return g_swizzled_imps[i];
    }
    return NULL;
}

static void TLMod_didConnect(id self, SEL _cmd, CBCentralManager *central, CBPeripheral *peripheral) {
    IMP orig = TLMod_getOrigIMP(self);
    if (orig) {
        ((void (*)(id, SEL, CBCentralManager *, CBPeripheral *))orig)(self, _cmd, central, peripheral);
    }
    if (!central) return;
    TLModLog([NSString stringWithFormat:@"BLE connected: %@", peripheral.name]);
    __weak id weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            UIWindow *win = [UIApplication sharedApplication].keyWindow;
            if (!win) { TLModLog(@"no keyWindow"); return; }
            id fvc = [weakSelf performSelector:@selector(findFindCarFrom:) withObject:win.rootViewController];
            if (fvc && [fvc respondsToSelector:@selector(goFindCar)]) {
                TLModLog(@"triggering goFindCar");
                [(id)fvc performSelector:@selector(goFindCar)];
            } else {
                TLModLog(@"FindCarViewController not found or no goFindCar");
            }
        } @catch (NSException *e) {
            TLModLog([NSString stringWithFormat:@"findFindCar error: %@", e]);
        }
    });
}

@interface NSObject (TLMod)
- (id)findFindCarFrom:(UIViewController *)vc;
@end

@implementation NSObject (TLMod)
- (id)findFindCarFrom:(UIViewController *)vc {
    @try {
        Class findCarCls = NSClassFromString(@"FindCarViewController");
        if (findCarCls && [vc isKindOfClass:findCarCls]) {
            TLModLog(@"found FindCarViewController");
            return vc;
        }
        if ([vc isKindOfClass:[UITabBarController class]]) {
            for (UIViewController *c in [(UITabBarController *)vc viewControllers]) {
                id f = [self findFindCarFrom:c];
                if (f) return f;
            }
            return nil;
        }
        for (UIViewController *c in vc.childViewControllers) {
            id f = [self findFindCarFrom:c];
            if (f) return f;
        }
        if (vc.presentedViewController) return [self findFindCarFrom:vc.presentedViewController];
        return nil;
    } @catch (NSException *e) {
        TLModLog([NSString stringWithFormat:@"findFindCarFrom error: %@", e]);
        return nil;
    }
}
@end

__attribute__((constructor))
__attribute__((visibility("default")))
void TLModInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        TLModLog(@"=== TLMod installing ===");

        // 1. 安装崩溃探针
        signal(SIGSEGV, TLModSignalHandler);
        signal(SIGBUS, TLModSignalHandler);
        signal(SIGABRT, TLModSignalHandler);
        signal(SIGILL, TLModSignalHandler);
        signal(SIGFPE, TLModSignalHandler);
        signal(SIGTRAP, TLModSignalHandler);
        signal(SIGPIPE, SIG_IGN);
        NSSetUncaughtExceptionHandler(&TLModExceptionHandler);
        TLModLog(@"crash handlers installed");

        // 2. swizzle UITabBarController.viewControllers
        @try {
            Method orig = class_getInstanceMethod([UITabBarController class], @selector(viewControllers));
            Method swz = class_getInstanceMethod([UITabBarController class], @selector(tl_viewControllers));
            if (orig && swz) {
                g_orig_vcs = method_getImplementation(orig);
                method_exchangeImplementations(orig, swz);
                TLModLog(@"UITabBarController swizzled");
            }
        } @catch (NSException *e) {
            TLModLog([NSString stringWithFormat:@"tab swizzle error: %@", e]);
        }

        // 3. hook BLE didConnectPeripheral
        @try {
            SEL sel = @selector(centralManager:didConnectPeripheral:);
            int n = objc_getClassList(NULL, 0);
            if (n > 0) {
                Class *classes = (Class *)malloc(sizeof(Class) * (n + 1));
                objc_getClassList(classes, n);
                for (int i = 0; i < n && g_swizzled_count < MAX_SWIZZLE; i++) {
                    Method m = class_getInstanceMethod(classes[i], sel);
                    if (m) {
                        IMP origImp = method_getImplementation(m);
                        if (origImp != (IMP)TLMod_didConnect) {
                            g_swizzled_classes[g_swizzled_count] = classes[i];
                            g_swizzled_imps[g_swizzled_count] = origImp;
                            g_swizzled_count++;
                            method_setImplementation(m, (IMP)TLMod_didConnect);
                        }
                    }
                }
                free(classes);
                TLModLog([NSString stringWithFormat:@"BLE swizzled %d classes", g_swizzled_count]);
            }
        } @catch (NSException *e) {
            TLModLog([NSString stringWithFormat:@"BLE swizzle error: %@", e]);
        }

        TLModLog(@"=== TLMod installed ===");
    });
}
