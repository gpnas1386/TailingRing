// TLMod.m — 台铃智能魔改 dylib
// 功能1: 隐藏底部导航栏 商城/服务/圈子，仅保留 我的+爱车
// 功能2: BLE连接成功后自动触发寻车响铃
// 编译: clang -dynamiclib -framework UIKit -framework CoreBluetooth -framework Foundation -framework ObjectiveC TLMod.m -o libTLMod.dylib -isysroot $(xcrun -sdk iphoneos --show-sdk-path) -arch arm64

#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import <objc/message.h>

static NSString *const kHideTitles[] = {@"商城", @"服务", @"圈子"};
static BOOL shouldHide(NSString *title) {
    if (!title) return NO;
    for (NSString *h in kHideTitles) {
        if ([title rangeOfString:h].location != NSNotFound) return YES;
    }
    return NO;
}

// MARK: - Tab Bar 过滤
static NSArray *filteredViewControllers(id self, SEL _cmd) {
    NSArray *orig = ((NSArray *( *)(id, SEL))class_getMethodImplementation([UITabBarController class], @selector(viewControllers)))(self, _cmd);
    if (!orig) return orig;
    NSMutableArray *keep = [NSMutableArray array];
    for (UIViewController *vc in orig) {
        NSString *title = vc.tabBarItem.title ?: vc.title ?: @"";
        if (!shouldHide(title)) [keep addObject:vc];
    }
    // 重新排列选中索引
    if ([self isKindOfClass:[UITabBarController class]]) {
        UITabBarController *tbc = (UITabBarController *)self;
        for (NSUInteger i = 0; i < keep.count; i++) {
            if ([orig objectAtIndex:i] == [keep objectAtIndex:i]) {
                tbc.selectedIndex = i; break;
            }
        }
    }
    return keep;
}

// MARK: - BLE 连接后自动寻车
static void bleDidConnect(id self, SEL _cmd, CBCentralManager *central, CBPeripheral *peripheral) {
    // 调用原始实现
    ((void (*)(id, SEL, id, id))class_getMethodImplementation([self class], @selector(centralManager:didConnect:)))(self, _cmd, central, peripheral);
    // 延迟触发寻车，等连接稳定
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        // 遍历窗口找 FindCarViewController
        UIWindow *key = [UIApplication sharedApplication].keyWindow;
        if (!key) return;
        // 递归找 FindCarViewController
        void findVC(UIView *v) {
            if ([v isKindOfClass:NSClassFromString(@"FindCarViewController")]) {
                [(id)v performSelector:@selector(goFindCar)];
                return;
            }
            if ([v isKindOfClass:[UIViewController class]]) {
                [(id)v performSelector:@selector(viewDidLoad)]; // no-op
            }
            for (UIView *sub in v.subviews) findVC(sub);
        }
        findVC(key);
    });
}

__attribute__((constructor)) static void init() {
    // 1. Swizzle UITabBarController.viewControllers 过滤 tab
    class_replaceMethod([UITabBarController class], @selector(viewControllers),
                        (IMP)filteredViewControllers, "@@:");
    // 2. Swizzle CBCentralManagerDelegate 的 didConnect
    //    找到实现了该方法的类并 swizzle
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    for (unsigned int i = 0; i < count; i++) {
        Class c = classes[i];
        // 检查是否实现了 centralManager:didConnect:
        if (class_getInstanceMethod(c, @selector(centralManager:didConnect:))) {
            // 只在第一次 swizzle 原始 IMP
            static NSMutableSet *swizzled = [NSMutableSet set];
            if (![swizzled containsObject:c]) {
                [swizzled addObject:c];
                Method orig = class_getInstanceMethod(c, @selector(centralManager:didConnect:));
                IMP origIMP = method_getImplementation(orig);
                // 用 category 方式注入替换
                class_replaceMethod(c, @selector(centralManager:didConnect:),
                                    (IMP)bleDidConnect, "v@:@");
                // 保存原始 IMP 到关联
                objc_setAssociatedObject(c, @selector(centralManager:didConnect:), (id)origIMP, OBJC_ASSOCIATION_ASSIGN);
            }
        }
    }
    free(classes);
    NSLog(@"[TLMod] loaded: tab filter + auto find-car");
}
