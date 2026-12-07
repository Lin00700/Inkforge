#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成单元测试用的示例 IPA：真实 ZIP 结构 + Info.plist + arm64 Mach-O 头 + 插件。"""
import os, plistlib, struct, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Tests", "fixtures", "sample.ipa")


def macho_arm64():
    # 64-bit little-endian Mach-O 头：magic 0xFEEDFACF, cputype arm64(0x0100000C)
    header = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, 16, 0, 0, 0)
    return header + b"\x00" * 256


def info_plist(bundle_id, short, build, exe, minimum="16.0", display=None):
    payload = {
        "CFBundleIdentifier": bundle_id,
        "CFBundleShortVersionString": short,
        "CFBundleVersion": build,
        "CFBundleExecutable": exe,
        "CFBundleName": exe,
        "MinimumOSVersion": minimum,
        "CFBundlePackageType": "APPL",
        "UILaunchScreen": {},
    }
    if display:
        payload["CFBundleDisplayName"] = display
    return plistlib.dumps(payload, fmt=plistlib.FMT_XML)


def main():
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    app = "Payload/InkSample.app"
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(f"{app}/Info.plist", info_plist("com.lin.sample.inksample", "1.2.3", "7", "InkSample", display="墨板"))
        z.writestr(f"{app}/InkSample", macho_arm64(), compress_type=zipfile.ZIP_DEFLATED)
        z.writestr(f"{app}/Assets.car", b"BOMStore" + os.urandom(64))
        z.writestr(f"{app}/AppIcon60x60@2x.png", b"\x89PNG\r\n\x1a\n" + os.urandom(128))
        z.writestr(f"{app}/_CodeSignature/CodeResources", b"<?xml version=\"1.0\"?><plist/>")
        z.writestr(f"{app}/PlugIns/InkWidget.appex/Info.plist",
                   info_plist("com.lin.sample.inksample.widget", "1.2.3", "7", "InkWidget", minimum="16.0"))
        z.writestr(f"{app}/PlugIns/InkWidget.appex/InkWidget", macho_arm64())
        # 一个中文文件名的条目，验证 UTF-8 文件名读取
        z.writestr(f"{app}/说明.txt", "示例包，仅用于墨码验包单元测试。".encode("utf-8"))
    print("ipa:", OUT, os.path.getsize(OUT), "bytes")


if __name__ == "__main__":
    main()
