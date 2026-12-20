# 台铃智能·响铃版 魔改说明

## 改动
1. **Info.plist**: bundle ID → `com.tailing.TLSmartBike.ring`，名称 → `台铃智能·响铃版`（与原版共存）
2. **Mach-O**: 注入 `LC_LOAD_DYLIB` 加载 `libTLMod.dylib`
3. **TLMod.dylib**（源码 `TLMod.m`）：
   - 运行时 swizzle `UITabBarController.viewControllers`，隐藏标题含「商城/服务/圈子」的 tab，只留「爱车」「我的」
   - Hook `CBCentralManager` delegate 的 `centralManager:didConnect:`，连上后自动调用寻车响铃

## 编译 dylib（Mac 上一次）
```bash
cd tailing_mod
bash build_dylib.sh   # 生成 libTLMod.dylib
cp libTLMod.dylib ../tailing_analysis/Payload/TLSmartBike.app/
cd ../tailing_analysis && zip -r ../../台铃智能响铃版.ipa Payload/
```

## 安装（需越狱）
Sileo/AppDb 安装 IPA，或用 AltStore/Sideloadly 侧载（unsigned）。
