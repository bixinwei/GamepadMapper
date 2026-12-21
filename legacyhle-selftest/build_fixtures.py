#!/usr/bin/env python3
"""Build two original, unsigned 32-bit guest IPAs using touchHLE's stub SDK."""
import json, os, pathlib, plistlib, subprocess, sys, zipfile
root=pathlib.Path(sys.argv[1]).resolve()
sdk=pathlib.Path(sys.argv[2]).resolve()
out=pathlib.Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
here=pathlib.Path(__file__).resolve().parent
clang=subprocess.check_output(['xcrun','--find','clang'],text=True).strip()
ld=sdk/'usr/bin/ld'
assert ld.is_file(),ld
for api in (1,2):
    binary=out/f'FixtureES{api}'
    obj=out/f'FixtureES{api}.o'
    compile_args=[clang,'-target','armv7-apple-ios3.0','-miphoneos-version-min=3.0',
         '-isysroot',str(sdk),'-O2','-fno-stack-protector','-fno-objc-arc','-fno-objc-exceptions',
         '-fno-objc-arc-exceptions','-Wno-objc-root-class','-DPRODUCT_iPhone',f'-DGUEST_ES={api}',
         '-I',str(root/'tests/TestApp_source'),'-c',str(here/'guest.m'),'-o',str(obj)]
    subprocess.run(compile_args,check=True)
    # Invoke the SDK's own multiplatform legacy Apple ld directly rather than
    # modern Xcode's ld (which dropped 32-bit iOS support).
    link_args=[str(ld),'-arch','armv7','-iphoneos_version_min','3.0','-syslibroot',str(sdk),
               '-e','_main','-o',str(binary),str(obj),'-L'+str(sdk/'usr/lib'),'-lSystem','-lobjc',
               '-F'+str(sdk/'System/Library/Frameworks')]
    for name in ['Foundation','UIKit','QuartzCore','OpenGLES','AudioToolbox','CoreFoundation','CoreGraphics']:
        link_args+=['-framework',name]
    # Classic Mach-O loader supports LC_UNIXTHREAD. Old ld sets this for iOS 3.
    subprocess.run(link_args,check=True)
    subprocess.run(['file',str(binary)],check=True)
    subprocess.run(['otool','-hv',str(binary)],check=True)
    info={'CFBundleIdentifier':f'org.legacyhle.selftest.es{api}','CFBundleExecutable':binary.name,
          'CFBundleName':binary.name,'CFBundleDisplayName':f'LegacyHLE GLES{api} Fixture',
          'CFBundlePackageType':'APPL','CFBundleVersion':'1','CFBundleShortVersionString':'1.0',
          'MinimumOSVersion':'3.0','UIDeviceFamily':[1],
          'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait']}
    with zipfile.ZipFile(out/f'{binary.name}.ipa','w',zipfile.ZIP_DEFLATED) as z:
        base=f'Payload/{binary.name}.app/'
        z.writestr(base+'Info.plist',plistlib.dumps(info))
        z.write(binary,base+binary.name)
    print(f'Built fixture: {binary.name}.ipa',flush=True)
