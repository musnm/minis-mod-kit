#!/usr/bin/env python3
import pathlib,plistlib,sys
root,kit=map(pathlib.Path,sys.argv[1:3]);target=root/'src/ios/Minis.entitlements'
with target.open('rb') as f:base=plistlib.load(f)
with (kit/'build/ModKit.entitlements.plist').open('rb') as f:extra=plistlib.load(f)
base.update(extra)
with target.open('wb') as f:plistlib.dump(base,f)
print('Merged entitlement declarations; install/signing mechanism must actually permit them')
