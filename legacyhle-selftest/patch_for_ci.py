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
    if ci_request.is_some() { std::env::remove_var("LEGACYHLE_CI_GAME"); }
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

# The inherited RemoteIO callback can be routed through a mixer input bus.
# The normal unit-level output_metrics never sees those samples. Add a
# test-only observation after actual buffer submission and playback.
p=root/'src/frameworks/audio_toolbox/audio_unit.rs'
s=p.read_text()
a="""        if queued.saturating_sub(processed) > AUDIO_RENDER_TARGET_DEPTH {"""
b="""        if processed > 0 {
            static CONSUMED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
            if !CONSUMED.swap(true, std::sync::atomic::Ordering::Relaxed) {
                eprintln!("[SELFTEST AUDIO] bus={} consumed_buffers={}", bus_id, processed);
            }
        }
        if queued.saturating_sub(processed) > AUDIO_RENDER_TARGET_DEPTH {"""
assert s.count(a)==1;s=s.replace(a,b)
a="""                    if state != AL_PLAYING {
                        context.SourcePlay(al_source);
                    }
                }
            }

            env.mem.free(action_flags.cast_void());"""
b="""                    if state != AL_PLAYING {
                        context.SourcePlay(al_source);
                    }
                    static REPORTED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
                    if !REPORTED.swap(true, std::sync::atomic::Ordering::Relaxed) {
                        context.GetSourcei(al_source, AL_SOURCE_STATE, &mut state);
                        let hz = fmt.sample_rate as i32;
                        let error = context.GetError();
                        eprintln!("[SELFTEST AUDIO] bus={} bytes={} hz={} non_silent={} playing={} al_error={}",
                            bus_id, processed.len(), hz, processed.iter().any(|&x| x != 0), state == AL_PLAYING, error);
                    }
                }
            }

            env.mem.free(action_flags.cast_void());"""
assert s.count(a)==1;s=s.replace(a,b)
p.write_text(s)

# Test only: activate the real UIKit control after capturing rendered pixels.
p=root/'src/legacy_ui.m'
s=p.read_text()
a='        [root addSubview:button];'
assert s.count(a)==1
p.write_text(s.replace(a,a+"""
        NSString *marker = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/qa-close"];
        [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
            if (!button.window) { [timer invalidate]; return; }
            if (![NSFileManager.defaultManager fileExistsAtPath:marker]) return;
            [timer invalidate];
            [NSFileManager.defaultManager removeItemAtPath:marker error:nil];
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        }];"""))

p=root/'src/ios_host.rs'
s=p.read_text().replace('if game.id == "com.gameloft.ZombieInfection" && !game.compatibility {','if (game.id == "org.legacyhle.selftest.es1" && game.compatibility) || (game.id == "com.gameloft.ZombieInfection" && !game.compatibility) {')
p.write_text(s)

# Reproduce SDL UIKit's reserved object names on a desktop driver.
p=root/'src/frameworks/opengles/eagl.rs'
s=p.read_text()
a='        let gles_ctx = gles_ins.make_current(window);'
b="""        let mut gles_ctx = gles_ins.make_current(window);
        #[cfg(target_os="linux")]
        if std::env::var_os("QA_RESERVED_FBO").is_some() {
            unsafe {
                let mut fbo=0;
                let mut rb=[0u32;2];
                gles_ctx.GenFramebuffersOES(1,&mut fbo);
                gles_ctx.GenRenderbuffersOES(2,rb.as_mut_ptr());
                gles_ctx.BindFramebufferOES(gles11::FRAMEBUFFER_OES,fbo);
                gles_ctx.BindRenderbufferOES(gles11::RENDERBUFFER_OES,rb[0]);
                gles_ctx.RenderbufferStorageOES(gles11::RENDERBUFFER_OES,0x8058,480,320);
                gles_ctx.FramebufferRenderbufferOES(gles11::FRAMEBUFFER_OES,gles11::COLOR_ATTACHMENT0_OES,gles11::RENDERBUFFER_OES,rb[0]);
                eprintln!("[QA] reserved framebuffer {} renderbuffers {:?}", fbo,rb);
            }
        }"""
assert a in s
p.write_text(s.replace(a,b))

# Diagnostic variants only. Compare the original projection to an orthographic
# projection with a small margin from the clipping plane on Apple renderers.
p=root/'src/gles/gles1_native.rs'
s=p.read_text()
a='        let proj_z_fix = native_proj_z_fix_begin();'
b="""        let proj_z_fix = native_proj_z_fix_begin();
        let mut restore = None;
        if std::env::var_os("QA_CLIP").is_some() {
            let mut projection=[0f32;16];
            gles11::GetFloatv(gles11::PROJECTION_MATRIX,projection.as_mut_ptr());
            if projection[15] == 1.0 && projection[14].abs() >= 0.99 {
                let mut mode=0;
                gles11::GetIntegerv(gles11::MATRIX_MODE,&mut mode);
                restore=Some((mode,projection));
                projection[14] *= 0.999;
                projection[10] *= 0.999;
                gles11::MatrixMode(gles11::PROJECTION);
                gles11::LoadMatrixf(projection.as_ptr());
                gles11::MatrixMode(mode as GLenum);
            }
        }"""
assert s.count(a)==2
s=s.replace(a,b)
a='        native_proj_z_fix_end(proj_z_fix);'
s=s.replace(a,"""        if let Some((mode,matrix))=restore {
            gles11::MatrixMode(gles11::PROJECTION);
            gles11::LoadMatrixf(matrix.as_ptr());
            gles11::MatrixMode(mode as GLenum);
        }
"""+a)
p.write_text(s)
# Per-frame ES1 state comparison on the simulator.
s=p.read_text()
a='        let proj_z_fix = native_proj_z_fix_begin();'
s=s.replace(a,'''        let mut disabled=Vec::new();
        if std::env::var_os("QA_STATE").is_some() {
            let which = QA_FRAME.load(Ordering::Relaxed)/45 % 12;
            let caps=[0xb71,0xb44,0xc11,0xbc0,0xbe2,0xde1,0xb90,0xb50,0xb60];
            for (i,cap) in caps.into_iter().enumerate(){
                if (which==i as u32+1 || which==10 && i!=5 || which==11) && gles11::IsEnabled(cap)!=0 {
                    gles11::Disable(cap);
                    disabled.push(cap);
                }
            }
        }
'''+a)
a='        native_proj_z_fix_end(proj_z_fix);'
s=s.replace(a,a+'\n        for cap in disabled { gles11::Enable(cap); }')
s+='\npub static QA_FRAME: std::sync::atomic::AtomicU32=std::sync::atomic::AtomicU32::new(0);\n'
a='            gles11::DrawElements(mode, count, type_, indices);'
s=s.replace(a,a+'''
            let f = QA_FRAME.load(Ordering::Relaxed);
            if f==30 || f==300 || f==600 {
                let mut values=[0i32;14];
                for (i,cap) in [0x8894,0x8895,0x8074,0x8078,0x8076,0x807b,0x807a,0x807c,0x8069,0x84e0,0x84e1,0xb74,0xbe1,0xbe0].into_iter().enumerate(){
                    gles11::GetIntegerv(cap,&mut values[i]);
                }
                let mut mv=[0f32;16];
                gles11::GetFloatv(0xba6,mv.as_mut_ptr());
                let mut data=vec![0u8;320*480*4];
                gles11::ReadPixels(0,0,320,480,gles11::RGBA,gles11::UNSIGNED_BYTE,data.as_mut_ptr().cast());
                let lit=data.chunks_exact(4).filter(|p|p[0]|p[1]|p[2]>8).count();
                eprintln!("QA f={f} cnt={count} lit={lit} vals={values:x?} mv={mv:?} err={:x}",gles11::GetError());
            }''')
p.write_text(s)
p=root/'src/frameworks/opengles/eagl.rs'
s=p.read_text()
a='if matches!(n,0|1|5|30|60|120|300) || n % 600 == 599 {'
assert a in s
p.write_text(s.replace(a,'crate::gles::gles1_native::QA_FRAME.store(n as u32+1, std::sync::atomic::Ordering::Relaxed); if n%10==0 {'))
