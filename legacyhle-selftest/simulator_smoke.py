"""Run the actual universal HLE app and our original 32-bit fixtures on iOS Simulator."""
import json, os, pathlib, plistlib, re, shutil, subprocess, time, traceback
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
    models=json.loads(cmd(['xcrun','simctl','list','devicetypes','-j']))['devicetypes']
    choices=[]
    preferred_model=os.environ.get('LEGACYHLE_QA_DEVICE_NAME','iPhone 16 Pro Max')
    requested_runtime=os.environ.get('LEGACYHLE_QA_RUNTIME')
    requested_version=tuple(map(int,requested_runtime.split('.'))) if requested_runtime else ()
    for runtime in runtimes:
        if not runtime.get('isAvailable') or 'iOS' not in runtime['identifier']:continue
        version=tuple(int(x) for x in runtime['version'].split('.'))
        if requested_version and version[:2]!=requested_version[:2]:continue
        for model in models:
            if model['name']==preferred_model:
                choices.append((version==requested_version,version,3,preferred_model,model['identifier'],runtime['identifier']))
        for d in simlist.get(runtime['identifier'],[]):
            if d.get('isAvailable',True) and d['name'].startswith('iPhone') and d.get('deviceTypeIdentifier'):
                priority=2 if d['name']==preferred_model else (1 if 'Pro Max' in d['name'] else 0)
                choices.append((version==requested_version,version,priority,d['name'],d['deviceTypeIdentifier'],runtime['identifier']))
    if not choices:raise RuntimeError('No usable iPhone simulator runtime on runner')
    _,version,_,name,typ,runtime=sorted(choices,reverse=True)[0]
    actual_runtime='.'.join(map(str,version))
    # Reuse an existing dedicated QA simulator when the same Mac is available.
    # Never borrow or shut down the user's unrelated devices.
    device_name=f'LegacyHLE-Automated-QA-{name}'
    existing=next((d for d in simlist.get(runtime,[]) if d.get('name') in ('LegacyHLE-Automated-QA',device_name) and d.get('deviceTypeIdentifier')==typ and d.get('isAvailable',True)),None)
    udid=existing['udid'] if existing else cmd(['xcrun','simctl','create',device_name,typ,runtime])
    was_booted=bool(existing and existing.get('state')=='Booted')
    keep_simulator=os.environ.get('LEGACYHLE_QA_KEEP_SIMULATOR','1')=='1'
    results={'simulator':name,'requested_simulator':preferred_model,'runtime':actual_runtime,'requested_runtime':requested_runtime,'bundle_id':bundle,'simulator_udid':udid,'reused_simulator':bool(existing),'already_booted':was_booted,'keep_booted':keep_simulator,
             'fixture_kind':'original ARMv7 graphics and AudioUnit callback, no commercial game data','tests':[]}
    beginning=time.time()
    fixture_dir=pathlib.Path(os.environ['LEGACYHLE_FIXTURE_DIR'])
    def sc(*args,**kw):return cmd(['xcrun','simctl',*args],**kw)
    def record():
        (evidence/'result.json').write_text(json.dumps(results,indent=2,ensure_ascii=False)+'\n')
    try:
        if not was_booted:
            sc('boot',udid,timeout=240)
            sc('bootstatus',udid,'-b',timeout=240)
        else:
            print(f'Reusing booted QA simulator {udid}',flush=True)
        if existing:sc('terminate',udid,bundle,check=False)
        cmd(['codesign','--force','--sign','-','--timestamp=none',app],timeout=420)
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
                        if ('[SELFTEST] frame=30 presented=1' in t and '[SELFTEST] audio callbacks=32' in t
                            and re.search(r'\[SELFTEST AUDIO\].*consumed_buffers=[1-9]\d*',t)):break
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
                    result['audio_setup']='[SELFTEST] audio setup=0,0,0,0,0' in t
                    result['valid_pcm']=bool(re.search(r'\[SELFTEST AUDIO\].*bytes=[1-9]\d* hz=[1-9]\d* non_silent=true',t))
                    result['openal_playing']=bool(re.search(r'\[SELFTEST AUDIO\].*playing=true al_error=0',t))
                    result['consumed_buffers']=bool(re.search(r'\[SELFTEST AUDIO\].*consumed_buffers=[1-9]\d*',t))
                    result['output_device']='openal_context=ready output=device' in t
                    result['panic']='panicked at' in t or '[IOSHost] core failed:' in t
                    result['passed']=all([result['arm_guest_started'],result['guest_first_present'],
                        result['guest_30_present'],result['pixels']['all_four_colors'],result['audio_setup'],result['audio_callback'],result['valid_pcm'],result['openal_playing'],result['consumed_buffers'],result['output_device'],not result['panic']])
                    if api==1 and mode==1 and result['guest_30_present']:
                        (docs/'qa-close').touch()
                        for _ in range(30):
                            time.sleep(0.5)
                            t=log.read_text(errors='replace')
                            if 'returning to library' in t:break
                        time.sleep(2)
                        sc('io',udid,'screenshot',evidence/'returned.png')
                        (evidence/'return.log').write_text(log.read_text(errors='replace'))
                        result['closed']='returning to library' in t and not (docs/'qa-close').exists()
                        result['passed'] &= result['closed']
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
        if not keep_simulator:
            sc('shutdown',udid,check=False)
            sc('delete',udid,check=False)
        else:
            print(f'Keeping dedicated QA simulator booted: {udid}. A transient hosted VM still expires at job end.',flush=True)
