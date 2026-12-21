#!/usr/bin/env python3
"""台铃智能魔改脚本: 从原IPA生成响铃版IPA
用法: python3 make_mod_ipa.py <原IPA路径> [输出IPA路径]
"""
import plistlib, struct, shutil, zipfile, os, sys, tempfile

def patch_macho(path, dylib_name=b"libTLMod.dylib\x00"):
    with open(path, 'r+b') as f:
        data = f.read()
        magic, cputype, cpusub, ftype, ncmds, sizeofcmds, flags = struct.unpack_from('<7I', data, 0)
        assert magic == 0xfeedfacf, "not Mach-O 64"
        # 构造 LC_LOAD_DYLIB
        name_bytes = dylib_name
        cmd_size = 24 + len(name_bytes)
        cmd_size = (cmd_size + 7) & ~7
        pad = cmd_size - 24 - len(name_bytes)
        cmd = struct.pack('<6I', 0x0C, cmd_size, 24, 0, 0, 0) + name_bytes + b'\x00' * pad
        # 插入到 load commands 末尾
        insert_at = 32 + sizeofcmds
        new_data = data[:insert_at] + cmd + data[insert_at:]
        # 更新 header: offset 16=ncmds, offset 20=sizeofcmds, offset 24=flags
        # 清除 MH_ENCRYPTED (0x1) + MH_CODESIGN (0x04000000) 让 dyld 跳过加密和签名验证
        new_flags = flags & ~0x1 & ~0x04000000
        new_data = new_data[:16] + struct.pack('<I', ncmds + 1) + struct.pack('<I', sizeofcmds + cmd_size) + struct.pack('<I', new_flags) + new_data[28:]
        f.seek(0); f.write(new_data); f.truncate()

def main():
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else src.rsplit('.', 1)[0] + '_响铃版.ipa'
    tmp = tempfile.mkdtemp()
    with zipfile.ZipFile(src) as z:
        z.extractall(tmp)
    app_dir = os.path.join(tmp, 'Payload', os.listdir(os.path.join(tmp, 'Payload'))[0])
    # 1. Info.plist
    ip = os.path.join(app_dir, 'Info.plist')
    with open(ip, 'rb') as f: d = plistlib.load(f)
    d['CFBundleIdentifier'] = 'com.tailing.TLSmartBike.ring'
    d['CFBundleName'] = '台铃智能·响铃版'
    d['CFBundleDisplayName'] = '台铃智能·响铃版'
    with open(ip, 'wb') as f: plistlib.dump(d, f)
    # 2. Mach-O 注入 dylib — 用 Info.plist 的 CFBundleExecutable 精确定位主二进制
    main_bin = None
    with open(ip, 'rb') as f: d = plistlib.load(f)
    main_bin_name = d.get('CFBundleExecutable', '')
    if main_bin_name:
        fp = os.path.join(app_dir, main_bin_name)
        if os.path.isfile(fp):
            with open(fp, 'rb') as f:
                if f.read(4) == b'\xcf\xfa\xed\xfe':
                    main_bin = fp
    if not main_bin:
        # fallback: 遍历找 Mach-O
        for fn in os.listdir(app_dir):
            fp = os.path.join(app_dir, fn)
            if os.path.isfile(fp) and fn not in ('Info.plist',):
                with open(fp, 'rb') as f:
                    if f.read(4) == b'\xcf\xfa\xed\xfe':
                        main_bin = fp; break
    assert main_bin, "main binary not found"
    patch_macho(main_bin)
    # 3. 复制 dylib 源码 + 编译产物(如存在)
    script_dir = os.path.dirname(os.path.abspath(__file__))
    for fn in ['TLMod.m', 'build_dylib.sh', 'README.md', 'libTLMod.dylib']:
        src_fp = os.path.join(script_dir, fn)
        if os.path.exists(src_fp):
            shutil.copy(src_fp, os.path.join(app_dir, fn))
    # 4. 重打包
    with zipfile.ZipFile(dst, 'w', zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(tmp):
            for fn in files:
                fp = os.path.join(root, fn)
                z.write(fp, os.path.relpath(fp, tmp))
    shutil.rmtree(tmp)
    print(f'✅ 修改版 IPA: {dst} ({os.path.getsize(dst)//1024//1024}MB)')

if __name__ == '__main__':
    main()
