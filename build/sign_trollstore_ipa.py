#!/usr/bin/env python3
"""Ad-hoc sign an integrated IPA, preserving per-target App Group entitlements.
This adds declarations, not a guarantee that the device grants them.
"""
import argparse,hashlib,pathlib,plistlib,shutil,subprocess,tempfile,zipfile
p=argparse.ArgumentParser();p.add_argument('--input',required=True,type=pathlib.Path);p.add_argument('--output',required=True,type=pathlib.Path);p.add_argument('--source',required=True,type=pathlib.Path);p.add_argument('--ldid',required=True);a=p.parse_args()
magic={b'\xcf\xfa\xed\xfe',b'\xce\xfa\xed\xfe',b'\xfe\xed\xfa\xcf',b'\xfe\xed\xfa\xce',b'\xca\xfe\xba\xbe',b'\xca\xfe\xba\xbf'}
with tempfile.TemporaryDirectory() as t:
 root=pathlib.Path(t)
 with zipfile.ZipFile(a.input) as z:
  for item in z.infolist():
   target=(root/item.filename).resolve()
   if not target.is_relative_to(root):raise ValueError('Unsafe archive path')
  z.extractall(root)
 app=next((root/'Payload').glob('*.app'))
 targets={app:'Minis.entitlements'}
 for ext in app.glob('PlugIns/*.appex'):
  name=ext.name
  ent={'MinisShare.appex':'ShareExtension/ShareExtension.entitlements','MinisFileProvider.appex':'FileProvider/FileProvider.entitlements','AgentWidgetExtension.appex':'AgentWidget/AgentWidget.entitlements'}.get(name)
  if not ent:raise ValueError('Unknown extension: '+name)
  targets[ext]=ent
 executables={}
 for bundle,rel in targets.items():
  info=plistlib.loads((bundle/'Info.plist').read_bytes())
  ent=plistlib.loads((a.source/'src/ios'/rel).read_bytes())
  bid=info['CFBundleIdentifier']
  ent.update({'application-identifier':'TROLLTROLL.'+bid,'com.apple.developer.team-identifier':'TROLLTROLL','com.apple.private.security.container-required':bid,'get-task-allow':True,'keychain-access-groups':['TROLLTROLL.'+bid]})
  exe=bundle/info['CFBundleExecutable'];executables[exe]=ent
 # Sign nested frameworks/dylibs first. Preserve no stale signature resources.
 for sig in app.rglob('_CodeSignature'):
  if sig.is_dir():shutil.rmtree(sig)
 for f in sorted(app.rglob('*'),key=lambda x:len(x.parts),reverse=True):
  if f.is_file() and f not in executables:
   with f.open('rb') as h:is_macho=h.read(4) in magic
   if is_macho:subprocess.run([a.ldid,'-S',str(f)],check=True)
 for f,ent in sorted(executables.items(),key=lambda x:len(x[0].parts),reverse=True):
  ep=root/(f.parent.name+'.entitlements.plist');ep.write_bytes(plistlib.dumps(ent))
  subprocess.run([a.ldid,'-S'+str(ep),str(f)],check=True)
  actual=plistlib.loads(subprocess.check_output([a.ldid,'-e',str(f)]))
  assert actual.get('com.apple.security.application-groups')==ent.get('com.apple.security.application-groups'),str(f)
  print('Entitlements verified:',f.relative_to(root),actual.get('com.apple.security.application-groups'))
 a.output.parent.mkdir(parents=True,exist_ok=True)
 with zipfile.ZipFile(a.output,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
  for f in (root/'Payload').rglob('*'):z.write(f,f.relative_to(root))
with a.output.open('rb') as f:digest=hashlib.file_digest(f,'sha256').hexdigest()
a.output.with_suffix('.ipa.sha256').write_text(digest+'  '+a.output.name+'\n')
print(a.output,a.output.stat().st_size,digest)
