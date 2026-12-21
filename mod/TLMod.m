// TLMod.m — 台铃智能魔改 dylib v4
// 最小化测试：constructor只写一个文件，确认dylib是否被加载

#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <signal.h>
#import <execinfo.h>
#import <fcntl.h>
#import <unistd.h>

// MARK: - 最小化探针：用 POSIX write 直接写文件
static void TLModWriteLog(const char *msg) {
    // 直接用 POSIX 系统调用，不依赖 Foundation
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (paths.count == 0) return;
    NSString *docs = paths[0];
    NSString *path = [docs stringByAppendingPathComponent:@"TLMod_crash.log"];
    const char *cpath = [path UTF8String];
    int fd = open(cpath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    if (msg) write(fd, msg, strlen(msg));
    write(fd, "\n", 1);
    close(fd);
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
        return keep;
    } @catch (NSException *e) {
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
    __weak id weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            UIWindow *win = [UIApplication sharedApplication].keyWindow;
            if (!win) return;
            id fvc = [weakSelf performSelector:@selector(findFindCarFrom:) withObject:win.rootViewController];
            if (fvc && [fvc respondsToSelector:@selector(goFindCar)]) {
                [(id)fvc performSelector:@selector(goFindCar)];
            }
        } @catch (NSException *e) {}
    });
}

@interface NSObject (TLMod)
- (id)findFindCarFrom:(UIViewController *)vc;
@end

@implementation NSObject (TLMod)
- (id)findFindCarFrom:(UIViewController *)vc {
    @try {
        Class findCarCls = NSClassFromString(@"FindCarViewController");
        if (findCarCls && [vc isKindOfClass:findCarCls]) return vc;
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
    } @catch (NSException *e) { return nil; }
}
@end

__attribute__((constructor))
__attribute__((visibility("default")))
void TLModInstall(void) {
    // 第一步：用 POSIX write 写日志（最可靠，不依赖任何框架）
    TLModWriteLog("=== TLMod constructor: dylib loaded ===");

    // 第二步：NSLog（也会写到系统日志）
    NSLog(@"[TLMod] constructor running");

    // 第三步：安装崩溃探针
    static void TLModSignalHandler(int sig) {
        TLModWriteLog("=== SIGNAL CRASH ===");
        signal(sig, SIG_DFL);
        raise(sig);
    }
    signal(SIGSEGV, TLModSignalHandler);
    signal(SIGBUS, TLModSignalHandler);
    signal(SIGABRT, TLModSignalHandler);

    // 第四步：swizzle
    @try {
        Method orig = class_getInstanceMethod([UITabBarController class], @selector(viewControllers));
        Method swz = class_getInstanceMethod([UITabBarController class], @selector(tl_viewControllers));
        if (orig && swz) {
            g_orig_vcs = method_getImplementation(orig);
            method_exchangeImplementations(orig, swz);
            TLModWriteLog("UITabBarController swizzled");
        }
    } @catch (NSException *e) {}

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
            TLModWriteLog("BLE swizzled");
        }
    } @catch (NSException *e) {}

    TLModWriteLog("=== TLMod installed ===");
}
