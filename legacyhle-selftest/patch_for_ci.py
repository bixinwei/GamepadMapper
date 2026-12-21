#!/usr/bin/env python3
"""Test-only launcher selection. No changes to normal physical-device behavior."""
import pathlib, shutil, sys
root=pathlib.Path(sys.argv[1]).resolve()
p=root/'src/legacy_launcher.rs'
s=p.read_text()
a='    let mut selecting=false;'
b='''    let mut selecting=false;
    // This hook is compiled into the isolated self-test branch only.
    let mut ci_request=std::env::var("LEGACYHLE_CI_GAME").ok();
    let ci_mode=std::env::var("LEGACYHLE_CI_MODE").ok().and_then(|s|s.parse::<i32>().ok()).unwrap_or(1);
    let ci_ready=std::time::Instant::now()+Duration::from_secs(1);
'''
assert s.count(a)==1;s=s.replace(a,b)
a='                let selected=unsafe{legacy_ui_play(window.raw())};'
b='''                let mut automated=false;
                let selected=if ci_request.is_some() && std::time::Instant::now()>=ci_ready {
                    let name=ci_request.take().unwrap();
                    automated=true;
                    let selected=games.iter().position(|g|g.path.file_name().and_then(|f|f.to_str())==Some(name.as_str()) && g.valid)
                        .map(|i|i as i32).unwrap_or(-1);
                    eprintln!("[SELFTEST HOST] auto selection {} index={} mode={}",name,selected,ci_mode);
                    selected
                } else { unsafe{legacy_ui_play(window.raw())} };'''
assert s.count(a)==1;s=s.replace(a,b)
a='                        mode=unsafe{legacy_ui_mode(window.raw())};'
assert s.count(a)==1;s=s.replace(a,'                        mode=if automated {ci_mode} else {unsafe{legacy_ui_mode(window.raw())}};')
p.write_text(s)
shutil.copy2(pathlib.Path(__file__).resolve().parent/'simulator_smoke.py',root/'tools/ios-ci/simulator_smoke.py')
