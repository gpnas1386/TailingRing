// TLMod.m — 台铃智能魔改 dylib
// 功能1: 底部导航栏仅保留 我的+爱车（隐藏 商城/服务/圈子）
// 功能2: BLE 连接成功后自动触发寻车响铃
// 编译: clang -dynamiclib -arch arm64 -isysroot $(xcrun -sdk iphoneos --show-sdk-path) -miphoneos-version-min=12.0 -fobjc-arc -fvisibility=hidden TLMod.m -o libTLMod.dylib -framework UIKit -framework CoreBluetooth -framework Foundation

#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface FindCarVC : UIViewController
- (void)goFindCar;
@end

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

@interface UITabBarController (TLMod)
- (NSArray *)tl_viewControllers;
@end

@implementation UITabBarController (TLMod)
- (NSArray *)tl_viewControllers {
    NSArray *orig = [super tl_viewControllers];
    if (!orig) return orig;
    NSMutableArray *keep = [NSMutableArray array];
    for (UIViewController *vc in orig) {
        NSString *title = vc.tabBarItem.title ?: vc.title ?: @"";
        if (!shouldHide(title)) [keep addObject:vc];
    }
    if (keep.count == 0) return orig;
    if (self.selectedIndex >= (NSInteger)keep.count) self.selectedIndex = 0;
    return keep;
}
@end

// MARK: - BLE 连接自动寻车
static IMP g_orig_didConnect = NULL;

@interface NSObject (TLMod)
@end

static void TLMod_didConnect(id self, SEL _cmd, CBCentralManager *central, CBPeripheral *peripheral) {
    ((void (*)(id, SEL, CBCentralManager *, CBPeripheral *))g_orig_didConnect)(self, _cmd, central, peripheral);
    if (!central) return;
    NSLog(@"[TLMod] BLE 已连接 %@，2 秒后自动寻车响铃", peripheral.name);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIWindow *win = [UIApplication sharedApplication].keyWindow;
        if (!win) return;
        FindCarVC *fvc = [self findFindCarFrom:win.rootViewController];
        if (fvc) {
            NSLog(@"[TLMod] 触发 goFindCar");
            [fvc goFindCar];
        } else {
            NSLog(@"[TLMod] 未找到 FindCarVC，发广播通知");
            [[NSNotificationCenter defaultCenter] postNotificationName:@"TLModTriggerFindCar"
                                                                object:nil];
        }
    });
}

@implementation NSObject (TLMod)

- (FindCarVC *)findFindCarFrom:(UIViewController *)vc {
    if ([vc isKindOfClass:[FindCarVC class]]) return (FindCarVC *)vc;
    if ([vc isKindOfClass:[UITabBarController class]]) {
        for (UIViewController *c in [(UITabBarController *)vc viewControllers]) {
            FindCarVC *f = [self findFindCarFrom:c];
            if (f) return f;
        }
        return nil;
    }
    for (UIViewController *c in vc.childViewControllers) {
        FindCarVC *f = [self findFindCarFrom:c];
        if (f) return f;
    }
    if (vc.presentedViewController) return [self findFindCarFrom:vc.presentedViewController];
    return nil;
}
@end

__attribute__((constructor))
static void TLModInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method orig = class_getInstanceMethod([UITabBarController class], @selector(viewControllers));
        Method swz = class_getInstanceMethod([UITabBarController class], @selector(tl_viewControllers));
        if (swz) method_exchangeImplementations(orig, swz);

        SEL sel = @selector(centralManager:didConnect:);
        if (!class_getInstanceMethod([NSObject class], sel)) {
            class_addMethod([NSObject class], sel, (IMP)TLMod_didConnect, "v@:@:@");
        } else {
            g_orig_didConnect = method_getImplementation(class_getInstanceMethod([NSObject class], sel));
            method_setImplementation(class_getInstanceMethod([NSObject class], sel), (IMP)TLMod_didConnect);
        }
        NSLog(@"[TLMod] installed");
    });
}
