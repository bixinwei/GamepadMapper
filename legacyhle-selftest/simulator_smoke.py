"""Run the actual universal HLE app and our original 32-bit fixtures on iOS Simulator."""
import json, os, pathlib, plistlib, shutil, subprocess, time, traceback
from package_host import output_directory

def cmd(args, *, env=None, check=True, timeout=180):
    p=subprocess.run([str(x) for x in args],text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=env,timeout=timeout)
    if check and p.returncode: raise RuntimeError(f"{args!r} failed ({p.returncode}):\n{p.stdout[-4000:]}")
    return p.stdout.strip()

def pixel_evidence(path):
    from PIL import Image
    with Image.open(path) as image:
        im=image.convert('RGB')
        im.thumbnail((160,160))
        counts={'red':0,'green':0,'blue':0,'yellow':0}
        n=im.width*im.height
        for r,g,b in im.getdata():
            if r>160 and g<75 and b<75: counts['red']+=1
            if g>160 and r<75 and b<75: counts['green']+=1
            if b>160 and r<75 and g<75: counts['blue']+=1
            if r>160 and g>160 and b<75: counts['yellow']+=1
        ratios={k:round(v/n,4) for k,v in counts.items()}
        return {'dimensions':list(image.size),'fractions':ratios,
                'all_four_colors':all(v>0.06 for v in ratios.values())}

def smoke(root,app,*,device_family='universal'):
    root=pathlib.Path(root)
    out=output_directory(root,device_family)
    evidence=out/'selftest';evidence.mkdir(exist_ok=True)
    info=plistlib.loads((app/'Info.plist').read_bytes())
    bundle=info['CFBundleIdentifier']
    simlist=json.loads(cmd(['xcrun','simctl','list','devices','available','-j']))['devices']
    runtimes=json.loads(cmd(['xcrun','simctl','list','runtimes','-j']))['runtimes']
    choices=[]
    for runtime in runtimes:
        if not runtime.get('isAvailable') or 'iOS' not in runtime['identifier']:continue
        version=tuple(int(x) for x in runtime['version'].split('.'))
        for d in simlist.get(runtime['identifier'],[]):
            if d.get('isAvailable',True) and 'iPhone' in d['name'] and d.get('deviceTypeIdentifier'):
                choices.append((version,d['name'],d['deviceTypeIdentifier'],runtime['identifier']))
    if not choices:raise RuntimeError('No usable iPhone simulator runtime on runner')
    version,name,typ,runtime=sorted(choices,reverse=True)[0]
    udid=cmd(['xcrun','simctl','create','LegacyHLE-Automated-QA',typ,runtime])
    results={'simulator':name,'runtime':'.'.join(map(str,version)),'bundle_id':bundle,
             'fixture_kind':'original ARMv7 graphics and AudioUnit callback, no commercial game data','tests':[]}
    beginning=time.time()
    fixture_dir=pathlib.Path(os.environ['LEGACYHLE_FIXTURE_DIR'])
    def sc(*args,**kw):return cmd(['xcrun','simctl',*args],**kw)
    def record():
        (evidence/'result.json').write_text(json.dumps(results,indent=2,ensure_ascii=False)+'\n')
    try:
        sc('boot',udid,timeout=240);sc('bootstatus',udid,'-b',timeout=240)
        cmd(['codesign','--force','--sign','-','--timestamp=none',app])
        sc('install',udid,app,timeout=240)
        container=pathlib.Path(sc('get_app_container',udid,bundle,'data'))
        docs=container/'Documents';games=docs/'Games';games.mkdir(parents=True,exist_ok=True)
        for f in fixture_dir.glob('*.ipa'):shutil.copy2(f,games/f.name)
        assert len(list(games.glob('FixtureES*.ipa')))==2
        log=docs/'host-log.txt'
        sc('launch',udid,bundle)
        time.sleep(8)
        sc('io',udid,'screenshot',evidence/'launcher.png')
        results['launcher_log']=log.exists()
        if log.exists():shutil.copyfile(log,evidence/'launcher.log')
        sc('terminate',udid,bundle,check=False)
        record()
        for api in (1,2):
            for mode in (1,2):
                key=f'es{api}-'+('standard' if mode==1 else 'compatibility')
                result={'case':key,'api':api,'mode':mode}
                results['tests'].append(result)
                try:
                    log.unlink(missing_ok=True)
                    env=dict(os.environ,SIMCTL_CHILD_LEGACYHLE_CI_GAME=f'FixtureES{api}.ipa',
                             SIMCTL_CHILD_LEGACYHLE_CI_MODE=str(mode))
                    result['launch']=sc('launch',udid,bundle,env=env)
                    deadline=time.monotonic()+55
                    t=''
                    while time.monotonic()<deadline:
                        t=log.read_text(errors='replace') if log.exists() else ''
                        if '[SELFTEST] frame=30 presented=1' in t and '[SELFTEST] audio callbacks=32' in t:break
                        if '[IOSHost] core failed:' in t or 'panicked at' in t:break
                        time.sleep(2)
                    t=log.read_text(errors='replace') if log.exists() else ''
                    (evidence/f'{key}.log').write_text(t)
                    sc('io',udid,'screenshot',evidence/f'{key}.png')
                    result['pixels']=pixel_evidence(evidence/f'{key}.png')
                    result['arm_guest_started']=f'[SELFTEST] guest began GLES{api}' in t
                    result['guest_first_present']='[SELFTEST] frame=1 presented=1' in t
                    result['guest_30_present']='[SELFTEST] frame=30 presented=1' in t
                    result['audio_callback']='[SELFTEST] audio callbacks=' in t
                    import re
                    result['valid_pcm']=bool(re.search(r'\[DSaudio\].*hz=[1-9]\d* non_silent=true',t))
                    result['openal_playing']='playing=true' in t
                    result['panic']='panicked at' in t or '[IOSHost] core failed:' in t
                    result['passed']=all([result['arm_guest_started'],result['guest_first_present'],
                        result['guest_30_present'],result['pixels']['all_four_colors'],result['audio_callback'],result['valid_pcm'],result['openal_playing'],not result['panic']])
                    print(f'=== {key} ===\n{json.dumps(result,ensure_ascii=False)}\n{t[-12000:]}\n',flush=True)
                except Exception as ex:
                    result['error']=str(ex);result['passed']=False
                    if log.exists():shutil.copyfile(log,evidence/f'{key}.log')
                    print(f'{key}: {ex}',flush=True)
                finally:
                    record()
                    sc('terminate',udid,bundle,check=False)
        results['passed']=bool(results['launcher_log']) and len(results['tests'])==4 and all(t.get('passed') for t in results['tests'])
        if not results['passed']:raise RuntimeError('One or more actual guest render/audio cases failed. See evidence.')
    except Exception as e:
        results['error']=str(e)
        print(traceback.format_exc(),flush=True)
        raise
    finally:
        record()
        for p in (pathlib.Path.home()/'Library/Logs/DiagnosticReports').glob('LegacyHLE*.ips'):
            if p.stat().st_mtime>=beginning-1:shutil.copy2(p,evidence/p.name)
        sc('shutdown',udid,check=False)
        sc('delete',udid,check=False)
