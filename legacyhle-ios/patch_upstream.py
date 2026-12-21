#!/usr/bin/env python3
"""Apply the LegacyHLE launcher to exactly DeadSpaceLegacy-iOS b114."""
from pathlib import Path
import shutil, sys
root=Path(sys.argv[1]).resolve()
here=Path(__file__).resolve().parent
def edit(path,a,b):
    p=root/path
    s=p.read_text()
    assert s.count(a)==1,(path,a,s.count(a))
    p.write_text(s.replace(a,b,1))
for filename in ['legacy_audio.rs','legacy_archive.rs','legacy_catalog.rs','legacy_launcher.rs','legacy_ui.m']:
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
        if game.compatibility {
            args.push("--force-composition".to_owned());
        }
        eprintln!("[LegacyHLE] starting guest CPU and renderer");
        unsafe { touchhle_ios_audio_begin() };
        let result = touchHLE::main(args.into_iter());
        unsafe { touchhle_ios_audio_end() };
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
    if (strcmp(legacy,"landscape")==0) return UIInterfaceOrientationMaskLandscape;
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
s=s.replace("VERSION='0.92.6'","VERSION='1.0.4'").replace("BUILD='114'","BUILD='5'").replace("dev.somjs.deadspacelegacy.nojithost","com.bixinwei.legacyhle")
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
settings.write_bytes(plistlib.dumps({'PreferenceSpecifiers':[{'Type':'PSGroupSpecifier','Title':'LegacyHLE 1.0.4','FooterText':'Import unencrypted ARM32 IPAs from Files. Per-game options are stored in touchHLE_options.txt. No JIT.'}], 'StringsTable':'Root'}))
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

# The game uses a screen-sized drawable underneath UIKit overlay layers.
# Both the compositor and EAGL must agree on which layer owns the swap.
edit('src/frameworks/core_animation/ca_eagl_layer.rs',
     '    let mut layer: id = msg![env; top_window layer];',
     """    let mut layer: id = msg![env; top_window layer];
    if env.bundle.bundle_identifier() == "com.gameloft.ZombieInfection" {
        let class: Class = msg_class![env; CAEAGLLayer class];
        let mut pending = vec![layer];
        while let Some(candidate) = pending.pop() {
            let host: &CALayerHostObject = env.objc.borrow(candidate);
            if host.hidden || host.opacity <= 0.0 { continue; }
            pending.extend(host.sublayers.iter().copied());
            let size = host.bounds.size;
            if size.width == 320.0 && size.height == 480.0
                && msg![env; candidate isKindOfClass:class] {
                return candidate;
            }
        }
    }""")
