// TLMod.m — 台铃智能魔改 dylib
// 功能1: 底部导航栏仅保留 我的+爱车（隐藏 商城/服务/圈子）
// 功能2: BLE 连接成功后自动触发寻车响铃
// 编译: clang -dynamiclib -arch arm64 -isysroot $(xcrun -sdk iphoneos --show-sdk-path) -miphoneos-version-min=12.0 -fobjc-arc TLMod.m -o libTLMod.dylib -framework UIKit -framework CoreBluetooth -framework Foundation

#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import <objc/message.h>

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
        NSLog(@"[TLMod] tl_viewControllers error: %@", e);
        return ((NSArray*(*)(id,SEL))g_orig_vcs)(self, _cmd);
    }
}
@end

// MARK: - BLE 连接自动寻车
// 用映射表存储每个类的原始IMP，避免全局变量被覆盖
#define MAX_SWIZZLE 256
static Class g_swizzled_classes[MAX_SWIZZLE];
static IMP g_swizzled_imps[MAX_SWIZZLE];
static int g_swizzled_count = 0;

static IMP TLMod_getOrigIMP(id self) {
    Class cls = object_getClass(self);
    for (int i = 0; i < g_swizzled_count; i++) {
        if (g_swizzled_classes[i] == cls) {
            return g_swizzled_imps[i];
        }
    }
    return NULL;
}

static void TLMod_didConnect(id self, SEL _cmd, CBCentralManager *central, CBPeripheral *peripheral) {
    IMP orig = TLMod_getOrigIMP(self);
    if (orig) {
        ((void (*)(id, SEL, CBCentralManager *, CBPeripheral *))orig)(self, _cmd, central, peripheral);
    }
    if (!central) return;
    NSLog(@"[TLMod] BLE 已连接 %@，2 秒后自动寻车响铃", peripheral.name);
    __weak id weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            UIWindow *win = [UIApplication sharedApplication].keyWindow;
            if (!win) return;
            id fvc = [weakSelf performSelector:@selector(findFindCarFrom:) withObject:win.rootViewController];
            if (fvc && [fvc respondsToSelector:@selector(goFindCar)]) {
                NSLog(@"[TLMod] 触发 goFindCar");
                [(id)fvc performSelector:@selector(goFindCar)];
            } else {
                NSLog(@"[TLMod] 未找到 FindCarViewController 或无 goFindCar");
            }
        } @catch (NSException *e) {
            NSLog(@"[TLMod] findFindCar error: %@", e);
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
    } @catch (NSException *e) {
        NSLog(@"[TLMod] findFindCarFrom error: %@", e);
        return nil;
    }
}
@end

__attribute__((constructor))
__attribute__((visibility("default")))
void TLModInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSLog(@"[TLMod] installing...");

        // 1. swizzle UITabBarController.viewControllers
        Method orig = class_getInstanceMethod([UITabBarController class], @selector(viewControllers));
        Method swz = class_getInstanceMethod([UITabBarController class], @selector(tl_viewControllers));
        if (orig && swz) {
            g_orig_vcs = method_getImplementation(orig);
            method_exchangeImplementations(orig, swz);
            NSLog(@"[TLMod] UITabBarController swizzled");
        }

        // 2. hook BLE didConnectPeripheral — 用映射表存储原始IMP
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
            NSLog(@"[TLMod] BLE swizzled %d classes", g_swizzled_count);
        }

        NSLog(@"[TLMod] installed");
    });
}
