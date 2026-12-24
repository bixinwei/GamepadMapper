#!/usr/bin/env python3
"""Apply the LegacyHLE launcher to exactly DeadSpaceLegacy-iOS b114."""
from pathlib import Path
import shutil, sys
import patch_sticks
root=Path(sys.argv[1]).resolve()
here=Path(__file__).resolve().parent
def edit(path,a,b):
    p=root/path
    s=p.read_text()
    assert s.count(a)==1,(path,a,s.count(a))
    p.write_text(s.replace(a,b,1))
patch_sticks.apply(root, edit)
for filename in ['legacy_audio.rs','legacy_archive.rs','legacy_catalog.rs','legacy_launcher.rs','legacy_ui.m','legacy_surface_geometry.h']:
    shutil.copy2(here/filename,root/'src'/filename)
edit('src/lib.rs','#[cfg(target_os = "ios")]\nmod ios_landing;',
     '#[cfg(target_os = "ios")]\nmod ios_landing;\nmod legacy_archive;\nmod legacy_audio;\n#[cfg(any(target_os = "ios",test))]\nmod legacy_catalog;\n#[cfg(target_os = "ios")]\nmod legacy_launcher;\n#[cfg(target_os = "ios")]\npub use legacy_launcher::show as show_legacy_launcher;')
edit('build.rs','.file("src/ios_landing_bridge.m").file("src/ios_text_bridge.m")',
     '.file("src/ios_landing_bridge.m").file("src/legacy_ui.m").file("src/ios_text_bridge.m")')
edit('build.rs','rerun_if_changed(&package_root.join("src/ios_landing_bridge.m"));',
     'rerun_if_changed(&package_root.join("src/ios_landing_bridge.m"));\n        rerun_if_changed(&package_root.join("src/legacy_ui.m"));')
p=root/'src/ios_host.rs'
s=p.read_text()
start=s.index('        let Some(game) = touchHLE::show_ios_launcher(&docs)?')
end=s.index('    }));',start)
s=s[:start]+'''        loop {
        let Some(game) = touchHLE::show_legacy_launcher(&docs)? else {
            return Ok::<(), String>(());
        };
        std::env::set_var("TOUCHHLE_USER_DATA_DIR", &docs);
        // Default to the guest's original logical display size. The host's
        // Dead Space fullscreen stretch settings must not be applied globally.
        std::env::set_var("LEGACYHLE_GUEST_ORIENTATION", game.orientation);
        std::env::set_var("TOUCHHLE_IOS_DISPLAY", "0");
        eprintln!("[LegacyHLE] attempting guest {}", game.path.display());
        let mut args = vec!["LegacyHLE".to_owned(),game.path.to_string_lossy().into_owned()];
        eprintln!("[LegacyHLE] bundle={} compatibility={}",game.id, game.compatibility);
        if game.render_scale>1 {
            args.push(format!("--scale-hack={}",game.render_scale));
        }
        if !game.compatibility {
            std::env::set_var("LEGACYHLE_SURFACE","1");
            args.push("--fix-texture-min-filter".to_owned());
        } else {
            std::env::remove_var("LEGACYHLE_SURFACE");
        }
        // Use the same guest renderbuffer path for ES1 and ES2. Compatibility
        // retains Core Animation compositing without the opaque UIKit surface.
        args.push("--force-composition".to_owned());
        eprintln!("[LegacyHLE] starting guest CPU and renderer");
        unsafe { touchhle_ios_audio_begin() };
        let result = touchHLE::main(args.into_iter());
        unsafe { touchhle_ios_audio_end() };
        extern "C" { fn legacy_hud_remove(); }
        unsafe { legacy_hud_remove(); }
        drop(game);
        if let Err(error) = result {
            eprintln!("[LegacyHLE] launch failed: {error}");
        }
        eprintln!("[LegacyHLE] returning to library");
        }
'''+s[end:]
# Simplify launcher setup instructions without altering upstream host resources.
start=s.index('        Ok(mut file) => file.write_all(b"Tap Play')
end=s.index('        Err(error) if error.kind()',start)
s=s[:start]+'''        Ok(mut file) => file.write_all(b"LegacyHLE: Import an unencrypted 32-bit iOS IPA in the app or copy it into Documents/Games. Tap a game to launch. Saves: touchHLE_sandbox. Per-game options: touchHLE_options.txt. Diagnostics: host-log.txt. Tap X to end a game and return to the library.").map_err(|e| e.to_string())?,
'''+s[end:]
s=s.replace('    unsafe { touchhle_ios_audio_end() };\n    let code', '    if outcome.is_err() { unsafe { touchhle_ios_audio_end() }; }\n    let code')
s=s.replace('Dead Space Mobile HLE host /','LegacyHLE /').replace('b"DSNoJITHost\\0"','b"LegacyHLE\\0"')
p.write_text(s)
# UIKit scene orientation follows the selected guest, not the original game's
# default forced landscape. The library itself supports both orientations.
edit('src/ios_landing_bridge.m','NSUInteger touchhle_ios_host_orientation_mask(UIWindowScene *scene) {',
     '''NSUInteger touchhle_ios_host_orientation_mask(UIWindowScene *scene) {
    const char *legacy = getenv("LEGACYHLE_GUEST_ORIENTATION");
    if (!legacy) return UIInterfaceOrientationMaskAllButUpsideDown;
    // SDL changes this hint for each guest, including options from the
    // upstream and user per-bundle files. Do not force the launcher's guess
    // after the guest has determined its actual orientation.
    const char *hint=SDL_GetHint("SDL_IOS_ORIENTATIONS");
    if (hint && *hint) {
        NSUInteger mask=0;
        if (strstr(hint,"LandscapeLeft")) mask|=UIInterfaceOrientationMaskLandscapeLeft;
        if (strstr(hint,"LandscapeRight")) mask|=UIInterfaceOrientationMaskLandscapeRight;
        if (strstr(hint,"PortraitUpsideDown")) mask|=UIInterfaceOrientationMaskPortraitUpsideDown;
        if (strcmp(hint,"Portrait")==0 || strstr(hint,"Portrait ") || strstr(hint," Portrait")) mask|=UIInterfaceOrientationMaskPortrait;
        if (mask) return mask;
    }
    if (strcmp(legacy,"landscape-left")==0) return UIInterfaceOrientationMaskLandscapeLeft;
    if (strcmp(legacy,"landscape-right")==0) return UIInterfaceOrientationMaskLandscapeRight;
    if (strcmp(legacy,"upside-down")==0) return UIInterfaceOrientationMaskPortraitUpsideDown;
    return UIInterfaceOrientationMaskAllButUpsideDown;
}
static NSUInteger touchhle_unused_ds_host_orientation_mask(UIWindowScene *scene) {''')
# Avoid embedding the game's optional translated binary overlay in the
# universal distribution. Keep the interpreter and general framework patches.
edit('src/fs.rs','            ds_resource_overlay::mount(&mut bundle_node, bundle_id);',
     '            // LegacyHLE: use original data supplied by the imported IPA.')
# Keep game-local compatibility paths in the inherited framework code; only
# replace the application's identity/package/launcher. No game IPA bundled.
p=root/'tools/ios-ci/package_host.py';s=p.read_text()
s=s.replace("VERSION='0.92.6'","VERSION='1.0.12'").replace("BUILD='114'","BUILD='13'").replace("dev.somjs.deadspacelegacy.nojithost","com.bixinwei.legacyhle")
s=s.replace("DSNoJITHost","LegacyHLE").replace("DeadSpaceMobile-Restored","LegacyHLE")
s=s.replace("f'DS-NoJIT-{model}-Host-{VERSION}-unsigned.ipa'","f'LegacyHLE-{model}-{VERSION}-unsigned.ipa'")
s=s.replace("Native resource launcher with Play, Import, Options and Saves","Native game library, IPA import and launch")
s=s.replace("'In the launcher import an original 1.3.34 IPA or matching marker, then tap Play'","'Import a legally obtained unencrypted 32-bit ARM IPA and tap the game'")
s=s.replace("'Check native game output, input, HD text and story-save editor'","'Check native game output, input, and independent game saves'")
s=s.replace("'Export the game folder from Saves into an external Files provider'","'Back up touchHLE_sandbox using Files'")
s=s.replace("'Verify a fresh signed test identity can restore that folder and reopen its progress'","'Reopen the app and verify game list and progress'")
# Expose the open-source attribution and license directly within the distribution.
s=s.replace("    resources=[]","    shutil.copyfile(root/'LICENSE', app/'LICENSE.txt')\n    shutil.copyfile(root/'NOTICE', app/'NOTICE.txt')\n    (app/'SOURCE.txt').write_text('LegacyHLE is based on DeadSpaceLegacy-iOS b114, HyperHLE and touchHLE. MPL-2.0. Source and modifications: https://github.com/bixinwei/GamepadMapper/tree/legacyhle-ios/legacyhle-ios\\n', encoding='utf-8')\n    resources=[]")
s=s.replace("files = (executable.name, 'Info.plist', 'host-resources.zip', SETTINGS_PLIST)","files = (executable.name, 'Info.plist', 'host-resources.zip', SETTINGS_PLIST, 'LICENSE.txt', 'NOTICE.txt', 'SOURCE.txt')")
p.write_text(s)
# Replace the dedicated game's Settings bundle with neutral host settings
# rather than displaying texture, save-editor, or game-specific IAP controls.
import plistlib
settings=root/'tools/ios-ci/Settings.bundle/Root.plist'
settings.write_bytes(plistlib.dumps({'PreferenceSpecifiers':[{'Type':'PSGroupSpecifier','Title':'LegacyHLE 1.0.12','FooterText':'Import unencrypted ARM32 IPAs from Files. Per-game options are stored in touchHLE_options.txt. JIT requires prior host authorization; interpreter works without it.'}], 'StringsTable':'Root'}))
# Never use the original strict AOT backend for arbitrary inputs.
print("PASS: b114 general-purpose interpreted host, catalog, UIKit library and independent identity")

# IPA symlinks are virtual aliases, never OS filesystem links.
p=root/'src/fs/bundle.rs'
s=p.read_text()
assert s.count("        bundle_path: String,")==1
s=s.replace("        bundle_path: String,","        bundle_path: String,\n        layout: std::collections::BTreeMap<String, crate::legacy_archive::Member>,")
s=s.replace("let bundle_path = Self::find_bundle_path_in_archive(&mut zip)?;\n        Ok(BundleData::Zip { zip, bundle_path })","let bundle_path = crate::legacy_archive::bundle_prefix(&mut zip)?;\n        let (layout,warnings) = crate::legacy_archive::layout(&mut zip,&bundle_path)?;\n        for warning in warnings { eprintln!(\"[LegacyHLE] ignored IPA alias: {}\",warning); }\n        Ok(BundleData::Zip { zip, bundle_path, layout })")
start=s.index("            BundleData::Zip { zip, bundle_path } => {")
end=s.index("                builder.build()",start)
s=s[:start]+"""            BundleData::Zip { zip, layout, .. } => {
                let archive = Rc::new(RefCell::new(zip));
                let archive_cache = Rc::new(RefCell::new(HashMap::new()));
                let mut archive_guard = archive.borrow_mut();
                let mut builder = FsNodeBuilder::new();
                for (path, member) in layout {
                    let absolute = format!("/{path}");
                    let path = GuestPath::new(&absolute);
                    match member {
                        crate::legacy_archive::Member::Dir => builder.add_directory(path),
                        crate::legacy_archive::Member::File(i) => {
                            let file = archive_guard.by_index(i).unwrap();
                            builder.add_file(path, FsNode::bundle_zip_file(IpaFileRef {
                                archive: archive.clone(),
                                archive_files_cache: archive_cache.clone(),
                                metadata: ArchivedFileMetadata::from_zip(&file),
                                index: i,
                            }));
                        }
                    }
                }
"""+s[end:]
s=s.replace("BundleData::Zip { zip, bundle_path } => {\n                let mut file = zip\n                    .by_name(&format!(\"{bundle_path}/Info.plist\"))","BundleData::Zip { zip, layout, .. } => {\n                let mut file = zip\n                    .by_index(crate::legacy_archive::file_index(layout,\"Info.plist\")?)")
assert "Zip { zip, bundle_path }" not in s
p.write_text(s)
edit('src/window.rs','            crate::ios_landing::sync_guest_window(&window);',
     """            crate::ios_landing::sync_guest_window(&window);
            extern "C" { fn legacy_close_attach(window: *mut sdl2_sys::SDL_Window); }
            unsafe { legacy_close_attach(window.raw()); }
            eprintln!("[LegacyHLE] guest window ready {:?} drawable {:?}", window.size(),window.drawable_size());""")

# Fix the 0 Hz stream reported on real hardware (Issues #2 and #3).
# Both the timing calculation and the buffer submission must agree on a
# valid sample rate. An explicitly specified guest rate remains unchanged.
edit('src/frameworks/audio_toolbox/audio_unit.rs',
     """            obj.input_stream_format
                .map(|f| f.sample_rate)
                .unwrap_or(at.audio_session.current_hardware_sample_rate),""",
     """            crate::legacy_audio::effective_rate(&[
                obj.input_stream_format.map(|f| f.sample_rate).unwrap_or(0.0),
                obj.output_stream_format.map(|f| f.sample_rate).unwrap_or(0.0),
                obj.global_stream_format.sample_rate,
                at.audio_session.current_hardware_sample_rate,
            ]),""")
edit('src/frameworks/audio_toolbox/audio_unit.rs',
     """        stream_format,
        has_input_format,
        al_source,
        last_render_time,
        callback,
    ) = {""",
     """        mut stream_format,
        has_input_format,
        al_source,
        last_render_time,
        callback,
    ) = {""")
edit('src/frameworks/audio_toolbox/audio_unit.rs',
     """    if !started {
        log_once!("render_audio_unit: skipped (started=false)");""",
     """    if stream_format.sample_rate != sample_rate {
        let previous_rate = stream_format.sample_rate;
        static REPORTED_RATE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
        if !REPORTED_RATE.swap(true,std::sync::atomic::Ordering::Relaxed) {
            eprintln!("[LegacyHLE] audio rate resolved: {} -> {} Hz", previous_rate, sample_rate);
        }
        stream_format.sample_rate = sample_rate;
    }
    if !started {
        log_once!("render_audio_unit: skipped (started=false)");""")
edit('src/frameworks/audio_toolbox/audio_unit.rs',
     """            let fmt = bus.stream_format.unwrap_or(default_format);
            v.push((*bus_id, cb, src, last, fmt));""",
     """            let mut fmt = bus.stream_format.unwrap_or(default_format);
            let rate = crate::legacy_audio::effective_rate(&[fmt.sample_rate, obj.global_stream_format.sample_rate, hardware_sr]);
            if fmt.sample_rate != rate {
                let previous_rate = fmt.sample_rate;
                static REPORTED_BUS_RATE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
                if !REPORTED_BUS_RATE.swap(true,std::sync::atomic::Ordering::Relaxed) {
                    eprintln!("[LegacyHLE] mixer bus rate resolved: {} -> {} Hz", previous_rate, rate);
                }
                fmt.sample_rate = rate;
            }
            v.push((*bus_id, cb, src, last, fmt));""")

# Architectural correction to the upstream ARM interpreter.
import subprocess
subprocess.run([sys.executable,str(here/"patch_vfp.py"),str(root)],check=True)
subprocess.run([sys.executable,str(here/"patch_present.py"),str(root)],check=True)

# Dispatch application termination on the guest main thread. Only the
# scheduler owns the suspended stack and may drop the environment.
edit('src/frameworks/uikit/ui_application.rs',
     'pub(super) fn exit(env: &mut Environment) {',
     """pub(super) fn exit(env: &mut Environment) {
    notify_termination(env);
    std::process::exit(0);
}

pub(super) fn notify_termination(env: &mut Environment) {""")
edit('src/frameworks/uikit/ui_application.rs',
     '    std::process::exit(0);\n}\n\nconst UIApplicationDidFinishLaunchingNotification:',
     '}\n\nconst UIApplicationDidFinishLaunchingNotification:')
edit('src/frameworks/uikit.rs',
     '        let Some(event) = env.window_mut().pop_event() else {',
     """        #[cfg(target_os = "ios")]
        if env.current_thread == 0 && crate::legacy_launcher::take_stop_request() {
            ui_application::notify_termination(env);
            crate::legacy_launcher::finish_stop();
            env.yield_thread(crate::environment::ThreadBlock::NotBlocked);
            return None;
        }
        let Some(event) = env.window_mut().pop_event() else {""")
edit('src/environment.rs',
     '        let mut stepping = false;\n        loop {',
     """        let mut stepping = false;
        #[cfg(target_os = "ios")]
        let mut close_deadline = None;
        loop {""")
edit('src/environment.rs',
     """            let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                // To maintain responsiveness when moving the window and so on,""",
     """            #[cfg(target_os = "ios")]
            {
                if crate::legacy_launcher::stop_pending() && close_deadline.is_none() {
                    close_deadline = Some(Instant::now() + std::time::Duration::from_secs(5));
                }
                if crate::legacy_launcher::stop_ready()
                    || close_deadline.is_some_and(|deadline| Instant::now() >= deadline)
                {
                    let current = self.current_thread;
                    self.threads[current].host_context = old_context;
                    return;
                }
            }

            let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                // To maintain responsiveness when moving the window and so on,""")


# Copy the completed RGBA surface into a UIKit-owned image without relying
# on the compositor's GL context or the guest alpha channel.
edit('src/frameworks/opengles/eagl.rs',
     """            present_pixels(
                env,
                drawable,
                pixels_vec,""",
     """            #[cfg(target_os = "ios")]
            if std::env::var_os("LEGACYHLE_SURFACE").is_some() {
                extern "C" { fn legacy_surface(p: *const u8, width: u32, height: u32); }
                env.on_parent_stack_in_coroutine(|_, _| unsafe {
                    legacy_surface(pixels_vec.as_ptr(), width, height);
                });
            }
            present_pixels(
                env,
                drawable,
                pixels_vec,""")
edit('src/gles/gles1_native.rs',
     'if !self.pvrtc_native && !payload.is_empty() {',
     'if (!self.pvrtc_native || std::env::var_os("LEGACYHLE_SURFACE").is_some()) && !payload.is_empty() {')

# Route Unity's guest UITextField through a real, visible iOS editor.
for action,active in [('start','true'),('stop','false')]:
    original=f'    env.on_parent_stack_in_coroutine(|window, _| window.{action}_text_input());'
    edit('src/frameworks/uikit/ui_view/ui_control/ui_text_field.rs',original,
         """    if cfg!(target_os = "ios") && env.bundle.bundle_identifier() == "com.nexon.kartriderrush.iphone" {
        #[cfg(target_os = "ios")]
        env.on_parent_stack_in_coroutine(|_, _| {
            extern "C" { fn legacy_kart_edit(active: bool); }
            unsafe { legacy_kart_edit("""+active+"""); }
        });
    } else {
    """+original+"""
    }""")

edit('src/frameworks/uikit.rs',
     '        let Some(event) = env.window_mut().pop_event() else {',
     """        #[cfg(target_os = "ios")]
        if env.current_thread == 0 && env.bundle.bundle_identifier() == "com.nexon.kartriderrush.iphone" {
            extern "C" { fn legacy_kart_submit(buf: *mut u8, len: usize) -> bool; }
            let mut buf = [0u8; 256];
            let responder = env.framework_state.uikit.ui_responder.first_responder;
            if !responder.is_null() && unsafe { legacy_kart_submit(buf.as_mut_ptr(),buf.len()) } {
                use ui_view::ui_control::ui_text_field as field;
                let text = std::ffi::CStr::from_bytes_until_nul(&buf).unwrap().to_string_lossy();
                let class = msg![env; responder class];
                let field_class = env.objc.get_known_class("UITextField", &mut env.mem);
                if env.objc.class_is_subclass_of(class,field_class) {
                    let empty = crate::frameworks::foundation::ns_string::get_static_str(env, "");
                    let _: () = msg![env; responder setText:empty];
                    for ch in text.chars() {
                        if env.framework_state.uikit.ui_responder.first_responder != responder { break; }
                        field::handle_text(env, responder, ch.to_string());
                    }
                    if env.framework_state.uikit.ui_responder.first_responder == responder {
                        field::handle_return(env, responder);
                    }
                }
            }
        }
        let Some(event) = env.window_mut().pop_event() else {""")

# iOS tile renderers can discard the pending pass when switching FBOs.
# Read the app-owned drawable before rebinding it to a second FBO.
edit('src/frameworks/opengles/eagl.rs',
     '    // Reuse the context-owned source FBO, but reattach the renderbuffer every',
     """    if old_framebuffer != 0 && std::env::var_os("LEGACYHLE_SURFACE").is_some() {
        let target = gles11::FRAMEBUFFER_OES;
        let mut name = 0;
        let mut kind = 0;
        gles.GetFramebufferAttachmentParameterivOES(target, gles11::COLOR_ATTACHMENT0_OES,
            gles11::FRAMEBUFFER_ATTACHMENT_OBJECT_TYPE_OES, &mut kind);
        if kind != 0 {
            gles.GetFramebufferAttachmentParameterivOES(target, gles11::COLOR_ATTACHMENT0_OES,
                gles11::FRAMEBUFFER_ATTACHMENT_OBJECT_NAME_OES, &mut name);
        }
        let status = gles.CheckFramebufferStatusOES(target);
        let matches = kind as GLenum == gles11::RENDERBUFFER_OES && name as GLuint == renderbuffer;
        let mut viewport = [0i32; 4];
        gles.GetIntegerv(gles11::VIEWPORT, viewport.as_mut_ptr());
        static FIRST_READ: std::sync::Once = std::sync::Once::new();
        FIRST_READ.call_once(|| eprintln!("[LegacyHLE] active FBO={} kind={:#x} color={} drawable={} status={:#x} viewport={:?}",
            old_framebuffer, kind, name, renderbuffer, status, viewport));
        if status == gles11::FRAMEBUFFER_COMPLETE_OES && matches && width > 0 && height > 0 {
            let pack = get_int(gles, gles11::PACK_ALIGNMENT);
            gles.PixelStorei(gles11::PACK_ALIGNMENT, 1);
            pixel_buffer.resize(width as usize * height as usize * 4, 0);
            gles.Finish();
            gles.ReadPixels(0,0,width,height,gles11::RGBA,gles11::UNSIGNED_BYTE,pixel_buffer.as_mut_ptr().cast());
            gles.PixelStorei(gles11::PACK_ALIGNMENT, pack);
            if gles.GetError() == gles11::NO_ERROR {
                return (pixel_buffer, width_u32, height_u32, cached_framebuffer.unwrap_or(0));
            }
        }
    }
    // Reuse the context-owned source FBO, but reattach the renderbuffer every""")
edit('src/frameworks/opengles/eagl.rs',
     '                extern "C" { fn legacy_surface(p: *const u8, width: u32, height: u32); }',
     """                static PROBES: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
                let n = PROBES.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                if matches!(n,0|1|5|30|60|120|300) || n % 600 == 599 {
                    let lit = pixels_vec.chunks_exact(4).filter(|p| p[0].max(p[1]).max(p[2])>8).count();
                    eprintln!("[LegacyHLE] frame={} rgb_nonblack={}/{}",n,lit,pixels_vec.len()/4);
                }
                extern "C" { fn legacy_surface(p: *const u8, width: u32, height: u32); }""")
edit('src/gles/gles1_native.rs',
     '        gles11::FramebufferRenderbufferOES(target, attachment, renderbuffertarget, renderbuffer);',
     """        gles11::FramebufferRenderbufferOES(target, attachment, renderbuffertarget, renderbuffer);
        if std::env::var_os("LEGACYHLE_SURFACE").is_some() {
            let mut fb = 0;
            gles11::GetIntegerv(gles11::FRAMEBUFFER_BINDING_OES, &mut fb);
            let status = gles11::CheckFramebufferStatusOES(target);
            static ATTACH: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
            if ATTACH.fetch_add(1, Ordering::Relaxed) < 12 {
                log!("[LegacyHLE] framebuffer={} attached {:#x} rb={} status={:#x}",fb,attachment,renderbuffer,status);
            }
        }""")
edit('src/gles/gles1_native.rs',
     '            gles11::DrawElements(mode, count, type_, indices);',
     """            gles11::DrawElements(mode, count, type_, indices);
            if std::env::var_os("LEGACYHLE_SURFACE").is_some() {
                static PROBE: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
                let n = PROBE.fetch_add(1, Ordering::Relaxed);
                if matches!(n,0|1|5|120|600|1200|3600) {
                    let mut fb=0;
                    let mut viewport=[0;4];
                    let mut pixel=[0u8;4];
                    let mut projection=[0.0f32;16];
                    gles11::GetIntegerv(gles11::FRAMEBUFFER_BINDING_OES,&mut fb);
                    gles11::GetIntegerv(gles11::VIEWPORT,viewport.as_mut_ptr());
                    gles11::GetFloatv(gles11::PROJECTION_MATRIX,projection.as_mut_ptr());
                    gles11::ReadPixels(viewport[0]+viewport[2]/2,viewport[1]+viewport[3]/2,1,1,
                        gles11::RGBA,gles11::UNSIGNED_BYTE,pixel.as_mut_ptr().cast());
                    log!("[LegacyHLE] draw={} fb={} viewport={:?} centre={:?} projection={:?}",n,fb,viewport,pixel,projection);
                }
            }""")

# b114 glClear runs hardcoded Dead Space callbacks, including a HUD
# accessor, on color clears. Those addresses are invalid for other apps.
edit('src/frameworks/opengles/gles_guest.rs',
     'fn glClear(env: &mut Environment, mask: GLbitfield) {',
     """fn glClear(env: &mut Environment, mask: GLbitfield) {
    if env.bundle.bundle_identifier() != "com.ea.deadspace.bv"
        || env.bundle.bundle_version() != "1.3.34" {
        with_ctx_and_mem(env, |gles, _mem| unsafe { gles.Clear(mask); });
        return;
    }""")

# File-backed URL requests must use the guest filesystem even when offline.
url_connection='src/frameworks/foundation/ns_url_connection.rs'
edit(url_connection, '    cancelled: bool,','    cancelled: bool,\n    local_url: id,\n    local_delivered: bool,')
edit(url_connection, '        cancelled: false,','        cancelled: false,\n        local_url: nil,\n        local_delivered: false,')
edit(url_connection, '    retain(env, delegate);\n    {', '''    let url: id = msg![env; request URL];
    let is_file: bool = url != nil && msg![env; url isFileURL];
    if is_file {
        retain(env, url);
        env.objc.borrow_mut::<NSURLConnectionHostObject>(this).local_url = url;
    }
    retain(env, delegate);
    {''')
edit(url_connection, '    notify_delegate_failure(env, this, delegate);', '''    let url=host.local_url;
    if url!=nil {
        // initWithRequest and explicit start may both schedule delivery.
        // Mark the response before entering guest code to handle reentry.
        if host.local_delivered { return; }
        env.objc.borrow_mut::<NSURLConnectionHostObject>(this).local_delivered=true;
        let path:id=msg![env; url path];
        let data:id=msg_class![env; NSData dataWithContentsOfFile:path];
        let mut data=data;
        if data!=nil && env.bundle.bundle_identifier()=="com.nexon.kartriderrush.iphone"
            && std::env::var_os("LEGACYHLE_SURFACE").is_some() {
            if let Some(raw)=legacy_unity_raw(super::ns_data::to_rust_slice(env,data)) {
                let size=raw.len() as u32;
                let bytes=env.mem.alloc(size);
                let dst:MutPtr<u8>=bytes.cast();
                env.mem.bytes_at_mut(dst,size).copy_from_slice(&raw);
                data=msg_class![env; NSData dataWithBytesNoCopy:bytes length:size];
            }
        }
        if data!=nil {
            let length:u32=msg![env; data length];
            let response:id=msg_class![env; NSURLResponse alloc];
            let response:id=msg![env; response initWithURL:url MIMEType:nil expectedContentLength:(length as i32) textEncodingName:nil];
            autorelease(env,response);
            ()=msg![env; delegate connection:this didReceiveResponse:response];
            if !env.objc.borrow::<NSURLConnectionHostObject>(this).cancelled {
                ()=msg![env; delegate connection:this didReceiveData:data];
            }
            if !env.objc.borrow::<NSURLConnectionHostObject>(this).cancelled {
                ()=msg![env; delegate connectionDidFinishLoading:this];
            }
            return;
        }
    }
    notify_delegate_failure(env, this, delegate);''')
edit(url_connection, '    release(env, delegate);\n    env.objc.dealloc_object', '''    let local_url=env.objc.borrow::<NSURLConnectionHostObject>(this).local_url;
    release(env,local_url);
    release(env, delegate);
    env.objc.dealloc_object''')

# On the native ES1 backend, clearing a client pointer with no VBO
# disables its array for safety. Restore position input on a valid rebind.
edit('src/gles/gles1_native.rs',
     '        gles11::VertexPointer(size, type_, stride, pointer)\n',
     '''        gles11::VertexPointer(size, type_, stride, pointer);
        // The null client-memory case returned above. With a VBO bound,
        // a null pointer here is the valid byte offset zero.
        #[cfg(target_os = "ios")]
        if (2..=4).contains(&size) && stride >= 0
            && matches!(type_, 0x1400 | 0x1402 | 0x1406 | 0x140c)
        {
            gles11::EnableClientState(gles11::VERTEX_ARRAY);
        }
''')


# The native iOS ES2 context uses the OES token for vertex half floats.
# Keep desktop translation to the GL3 token on other hosts.
edit('src/gles/gles2_native.rs',
     '        let type_ = if type_ == GL_HALF_FLOAT_OES {',
     '        let type_ = if !cfg!(target_os = "ios") && type_ == GL_HALF_FLOAT_OES {')
# Match the software texture path used on drivers without IMG PVRTC.
edit('src/gles/gles2_native.rs',
     'if !self.pvrtc_native && !data.is_null() && image_size > 0 {',
     'if (!self.pvrtc_native || std::env::var_os("LEGACYHLE_SURFACE").is_some()) && !data.is_null() && image_size > 0 {')

finger = '                    let map_finger = |window: &Self, x: f32, y: f32, release: bool| {'
edit('src/window.rs', finger, finger + '''
                        #[cfg(target_os = "ios")]
                        {
                            extern "C" { fn legacy_surface_touch(x: *mut f32, y: *mut f32, release: bool) -> i32; }
                            let (mut u, mut v) = (x, y);
                            match unsafe { legacy_surface_touch(&mut u, &mut v, release) } {
                                -1 => return None,
                                1 => {
                                    let (w, h) = window.size_unrotated_unscaled();
                                    return Some((u * w as f32, v * h as f32));
                                }
                                2 => return Some(transform_viewport_coords(window,(u,v),(0,0,1,1))),
                                _ => {}
                            }
                        }''')

# Decode single-block Unity 3 bundles on the host. Only the in-memory
# NSURLConnection response changes. Keep the source IPA and saves untouched.
manifest=root/'Cargo.toml'
source=manifest.read_text()
assert '[dependencies]' in source
manifest.write_text(source.replace('[dependencies]', '[dependencies]\nlzma-rs = "=0.3.0"', 1))
with (root/url_connection).open('a') as f:
    f.write(r'''
fn legacy_unity_raw(b: &[u8]) -> Option<Vec<u8>> {
    if b.len()<73 || !b.starts_with(b"UnityWeb\0\0\0\0\x033.x.x\x003.5.6f4\0")
        || b[60..65]!=[0x5d,0,0,0x80,0] { return None; }
    let field=|i:usize| u32::from_be_bytes(b[i..i+4].try_into().unwrap()) as usize;
    let size=field(47);
    if field(31)!=60 || field(35)!=1 || field(39)!=1 || field(43)!=b.len()-60
        || field(51)!=b.len() || size==0 || size>8*1024*1024
        || b[65..73]!=(size as u64).to_le_bytes() { return None; }
    let mut raw=vec![0u8;60+size];
    let mut output=&mut raw[60..];
    lzma_rs::lzma_decompress(&mut &b[60..], &mut output).ok()?;
    if !output.is_empty() { return None; }
    raw[..60].copy_from_slice(&b[..60]);
    raw[..8].copy_from_slice(b"UnityRaw");
    for (offset,n) in [(27,60+size),(43,size),(51,60+size)] {
        raw[offset..offset+4].copy_from_slice(&(n as u32).to_be_bytes());
    }
    Some(raw)
}
''')

# Unity 3 binds its own FBO with the drawable as color attachment. Its
# depth surface and viewport are submitted in logical 480x320 pixels.
edit('src/frameworks/opengles/gles_guest.rs',
     '    let drawable_fbo = drawable_fbo_of_current_ctx(env);',
     '''    if env.options.scale_hack.get()>1 && env.bundle.bundle_identifier()=="com.nexon.kartriderrush.iphone" {
        return scale;
    }
    let drawable_fbo = drawable_fbo_of_current_ctx(env);''')
edit('src/frameworks/opengles/gles_guest.rs',
     '    retire_ios_direct_frame!("storage");',
     '''    retire_ios_direct_frame!("storage");
    let (width,height) = if (width,height)==(480,320)
        && env.bundle.bundle_identifier()=="com.nexon.kartriderrush.iphone" {
        let scale=env.options.scale_hack.get().clamp(1,4) as GLsizei;
        (width*scale,height*scale)
    } else { (width,height) };''')

# Preserve the actual guest device class and interface direction. UIKit's
# interface left/right names are intentionally opposite to device rotation.
p=root/'src/bundle.rs'; s=p.read_text()
a='    pub fn supported_interface_orientations(&self) -> Vec<&str> {'
assert s.count(a)==1
s=s.replace(a,a+'''
        self.supported_interface_orientations_for_device(false)
    }

    pub fn supported_interface_orientations_for_device(&self, ipad: bool) -> Vec<&str> {''')
a='if let Some(v) = self.plist.get("UISupportedInterfaceOrientations") {'
assert s.count(a)==1
s=s.replace(a,'''if let Some(v) = (if ipad {
            self.plist.get("UISupportedInterfaceOrientations~ipad")
        } else { None }).or_else(|| self.plist.get("UISupportedInterfaceOrientations")) {''')
p.write_text(s)
p=root/'src/environment.rs';s=p.read_text()
a=s.index('        // Certain apps need to launch in a non-portrait orientation')
b=s.index('        let device_family_override = options.device_family;',a)
orientation=s[a:b].replace('.supported_interface_orientations()', '.supported_interface_orientations_for_device(device_family.is_ipad())')
orientation=orientation.replace('window::DeviceOrientation::Portrait\n                    }\n\n                    other', 'window::DeviceOrientation::PortraitUpsideDown\n                    }\n\n                    other')
# Do orientation calculation only AFTER the guest model is selected.
s=s[:a]+s[b:]
a='        options.device_family = Some(device_family);'
assert s.count(a)==1
s=s.replace(a,a+'\n\n'+orientation)
p.write_text(s)

# Publish the *same normalized touch viewport* used by SDL's Finger events.
# This is refreshed on window resize/rotation, not inferred from a device name.
edit('src/window.rs','        self.last_polled = now;\n        self.ds_poll_control_inbox();',
     '''        self.last_polled = now;
        #[cfg(target_os = "ios")]
        {
            let (dw,dh)=self.window.drawable_size();
            let (x,y,w,h)=self.viewport_for_drawable(Some((dw,dh)));
            if dw>0 && dh>0 && w>0 && h>0 {
                extern "C" { fn legacy_mapper_viewport(window:*mut sdl2_sys::SDL_Window,x:f64,y:f64,w:f64,h:f64); }
                unsafe { legacy_mapper_viewport(self.window.raw(), x as f64/dw as f64, y as f64/dh as f64, w as f64/dw as f64,h as f64/dh as f64); }
            }
        }
        self.ds_poll_control_inbox();''')

# Device build contains both backends. It requests no new code signing
# entitlement and remains interpreter-capable without host JIT permission.
edit('tools/ios-ci/build.py',"""features = 'static,cpu-aot-strict' if strict_aot else 'static,cpu-interpreter'""",
     """features = 'static,cpu-interpreter,cpu-dynarmic' if args.stage == 'device-host' else ('static,cpu-aot-strict' if strict_aot else 'static,cpu-interpreter')""")
edit('tools/ios-ci/build.py','            strict_aot=aot_receipt,','            strict_aot=aot_receipt,\n            jit_backend="cpu-dynarmic" in features,')
edit('tools/ios-ci/package_host.py','performance_scale=1, strict_aot=None):','performance_scale=1, strict_aot=None, jit_backend=False):')
edit('tools/ios-ci/package_host.py',"'entitlements':{},'jit':False,","'entitlements':{},'jit':jit_backend,")
edit('tools/ios-ci/package_host.py',"'cpu_features':['cpu-interpreter'] if strict_aot is None else ['cpu-aot-strict'],","'cpu_features':(['cpu-interpreter','cpu-dynarmic'] if jit_backend else ['cpu-interpreter']) if strict_aot is None else ['cpu-aot-strict'],")
edit('src/ios_host.rs', '        std::env::set_var("TOUCHHLE_IOS_DISPLAY", "0");',
     '''        std::env::set_var("TOUCHHLE_IOS_DISPLAY", "0");
        std::env::set_var("TOUCHHLE_CPU_BACKEND", game.cpu_backend);
        std::env::set_var("LEGACYHLE_GUEST_ID", &game.id);''')
edit('src/ios_host.rs','        if game.render_scale>1 {','''        if let Some(arg)=game.rotation_override { args.push(arg.to_owned()); }
        eprintln!("[LegacyHLE] selected CPU backend: {}", game.cpu_backend);
        if game.render_scale>1 {''')
# Remove misleading initial log line: the backend is selected in the library.
edit('src/ios_host.rs','/ {backend} / no JIT','/ {backend} / launcher chooses final backend')
# Pin the public Dynarmic implementation used by HyperHLE. The dependency
# is not shipped in the original interpreter-only source checkout.
edit('tools/ios-ci/fetch-public.py','dependencies=[','''dependencies=[
 ('KlugKlugTG/dynarmic','dbbbd5afffe34672df237bb23db2da49f4ec440c','vendor/dynarmic'),''')
print("PASS: dual-backend build and device-specific interface orientation")
# CMake's iOS target must use the ARM64 backend and host-independent Boost headers.
edit('src/cpu/dynarmic_wrapper/build.rs','    // dynarmic can\'t be dynamically linked',
     '''    if os.eq_ignore_ascii_case("ios") {
        build.define("ARCHITECTURE", "arm64");
        build.define("Boost_NO_BOOST_CMAKE", "ON");
        build.define("CMAKE_POLICY_DEFAULT_CMP0167", "OLD");
        build.define("DYNARMIC_ENABLE_NO_EXECUTE_SUPPORT", "ON");
    }
    // dynarmic can't be dynamically linked''')

edit('tools/ios-ci/build.py', "'cpu_backend':'static-aot' if strict_aot else 'interpreter',", "'cpu_backend':'static-aot' if strict_aot else ('dynarmic-or-interpreter' if args.stage=='device-host' else 'interpreter'),")
edit('tools/ios-ci/build.py', "'jit':False,'game_data_uploaded':False,", "'jit':args.stage=='device-host','game_data_uploaded':False,")

# A denied/failed JIT code-cache allocation must not unwind C++ through Rust.
# Fall back to a clean interpreter context if construction fails before any
# guest instruction can execute. Later runtime JIT failures cannot safely be
# recovered by switching CPU state mid-block.
edit('src/cpu/dynarmic_wrapper/lib.cpp',
     '  return new DynarmicWrapper(direct_memory_access_ptr, null_page_count);',
     '''  try {
    return new DynarmicWrapper(direct_memory_access_ptr, null_page_count);
  } catch (...) {
    std::fprintf(stderr, "[LegacyHLE] Dynarmic initialization failed\\n");
    return nullptr;
  }''')
edit('src/cpu/dynarmic.rs','    pub fn new(direct_memory_access: Option<&mut Mem>) -> Cpu {',
     '''    pub fn new(direct_memory_access: Option<&mut Mem>) -> Cpu {
        Self::try_new(direct_memory_access).expect("Dynarmic initialization failed")
    }
    pub fn try_new(direct_memory_access: Option<&mut Mem>) -> Option<Cpu> {''')
edit('src/cpu/dynarmic.rs','''        Cpu {
            dynarmic_wrapper,
            direct_memory_access_ptr,
        }
    }''','''        if dynarmic_wrapper.is_null() { return None; }
        Some(Cpu {
            dynarmic_wrapper,
            direct_memory_access_ptr,
        })
    }''')
edit('src/cpu.rs','''            #[cfg(feature = "cpu-dynarmic")]
            "dynarmic" => Backend::Dynarmic(dynarmic::Cpu::new(_direct_memory_access)),''',
     '''            #[cfg(all(feature = "cpu-dynarmic",feature = "cpu-interpreter",target_os = "ios"))]
            "dynarmic" => {
                let pages=_direct_memory_access.as_ref().map_or(0,|mem|mem.null_segment_size()/0x1000);
                match dynarmic::Cpu::try_new(_direct_memory_access) {
                    Some(cpu)=>Backend::Dynarmic(cpu),
                    None=>{
                        eprintln!("[LegacyHLE] JIT initialization failed; using interpreter");
                        Backend::Interpreter(interpreter::Cpu::new(pages))
                    }
                }
            },
            #[cfg(all(feature = "cpu-dynarmic",not(all(feature = "cpu-interpreter",target_os = "ios"))))]
            "dynarmic" => Backend::Dynarmic(dynarmic::Cpu::new(_direct_memory_access)),''')
# Ship the applicable third-party license texts for the newly linked JIT.
edit('tools/ios-ci/package_host.py','    resources=[]',
     '''    if jit_backend:
        vendor = root/'vendor/dynarmic'
        licenses=[]
        for path in sorted(vendor.rglob('*')):
            if path.is_file() and path.name.upper().startswith(('LICENSE','COPYING','COPYRIGHT')) and path.stat().st_size<256*1024:
                licenses.append(str(path.relative_to(vendor))+"\\n"+path.read_text(encoding='utf-8',errors='replace'))
        assert licenses
        (app/'DYNARMIC-LICENSES.txt').write_text("\\n\\n".join(licenses), encoding='utf-8')
    resources=[]''')
edit('tools/ios-ci/package_host.py',"        files = (executable.name, 'Info.plist', 'host-resources.zip', SETTINGS_PLIST, 'LICENSE.txt', 'NOTICE.txt', 'SOURCE.txt')",
     """        files = (executable.name, 'Info.plist', 'host-resources.zip', SETTINGS_PLIST, 'LICENSE.txt', 'NOTICE.txt', 'SOURCE.txt')
        if jit_backend: files += ('DYNARMIC-LICENSES.txt',)""")
