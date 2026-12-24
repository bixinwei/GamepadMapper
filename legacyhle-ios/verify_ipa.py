from pathlib import Path
import sys, zipfile, plistlib, hashlib, json, struct
base=Path(sys.argv[1]); paths=list(base.glob('LegacyHLE-Universal-*.ipa'));assert len(paths)==1,paths
p=paths[0]
with zipfile.ZipFile(p) as z:
 assert z.testzip() is None
 assert not any(x.endswith('.ipa') for x in z.namelist())
 prefix='Payload/LegacyHLE.app/'
 info=plistlib.loads(z.read(prefix+'Info.plist'))
 assert info['CFBundleExecutable']=='LegacyHLE' and info['CFBundleIdentifier']=='com.bixinwei.legacyhle'
 assert info['UIDeviceFamily']==[1,2] and info['UIFileSharingEnabled']
 exe=z.read(prefix+'LegacyHLE')
 assert struct.unpack_from('<III',exe)==(0xfeedfacf,0x100000c,0) or struct.unpack_from('<II',exe)==(0xfeedfacf,0x100000c)
 assert b'LegacyHLE' in exe and b'legacy_ui_set' in exe
 assert b'No 32-bit ARM slice' in exe
 assert info['CFBundleShortVersionString']=='1.0.14' and info['CFBundleVersion']=='15'
 assert b'https://api.github.com/repos/bixinwei/GamepadMapper/issues' not in exe
 assert b'legacy_close_attach' in exe
 assert b'legacy_request_stop' in exe
 assert b'legacy_ui_delete' in exe and b'legacy_jit_available' not in exe
 assert b'legacy_ui_mode' not in exe and b'legacy_ui_orientation' not in exe
 assert b'legacyhle.mapper.viewport.v1' in exe
 assert b'LEGACYHLE_FOLLOW_LANDSCAPE' in exe
 assert b'[LegacyHLE] audio rate resolved' in exe
manifest=json.loads((base/'device-manifest.json').read_text())
assert manifest['cpu_features']==['cpu-interpreter'] and manifest['jit'] is False and manifest['game_ipa_bundled'] is False
assert hashlib.sha256(p.read_bytes()).hexdigest()==manifest['sha256']
print('PASS: valid unsigned universal arm64 IPA, ARM32 interpreter, independent native catalog, no game IPA, sha256',manifest['sha256'])

