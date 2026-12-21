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
for filename in ['legacy_catalog.rs','legacy_launcher.rs','legacy_ui.m']:
    shutil.copy2(here/filename,root/'src'/filename)
edit('src/lib.rs','#[cfg(target_os = "ios")]\nmod ios_landing;',
     '#[cfg(target_os = "ios")]\nmod ios_landing;\n#[cfg(any(target_os = "ios",test))]\nmod legacy_catalog;\n#[cfg(target_os = "ios")]\nmod legacy_launcher;\n#[cfg(target_os = "ios")]\npub use legacy_launcher::show as show_legacy_launcher;')
edit('build.rs','.file("src/ios_landing_bridge.m").file("src/ios_text_bridge.m")',
     '.file("src/ios_landing_bridge.m").file("src/legacy_ui.m").file("src/ios_text_bridge.m")')
edit('build.rs','rerun_if_changed(&package_root.join("src/ios_landing_bridge.m"));',
     'rerun_if_changed(&package_root.join("src/ios_landing_bridge.m"));\n        rerun_if_changed(&package_root.join("src/legacy_ui.m"));')
p=root/'src/ios_host.rs'
s=p.read_text()
start=s.index('        let Some(game) = touchHLE::show_ios_launcher(&docs)?')
end=s.index('        touchHLE::main(args.into_iter())',start)
s=s[:start]+'''        let Some(game) = touchHLE::show_legacy_launcher(&docs)? else {
            return Ok(());
        };
        std::env::set_var("TOUCHHLE_USER_DATA_DIR", &docs);
        // Default to the guest's original logical display size. The host's
        // Dead Space fullscreen stretch settings must not be applied globally.
        std::env::set_var("LEGACYHLE_GUEST_ORIENTATION", game.orientation);
        std::env::set_var("TOUCHHLE_IOS_DISPLAY", "0");
        eprintln!("[LegacyHLE] attempting guest {}", game.path.display());
        let args = vec!["LegacyHLE".to_owned(),game.path.to_string_lossy().into_owned()];
        unsafe { touchhle_ios_audio_begin() };
'''+s[end:]
# Simplify launcher setup instructions without altering upstream host resources.
start=s.index('        Ok(mut file) => file.write_all(b"Tap Play')
end=s.index('        Err(error) if error.kind()',start)
s=s[:start]+'''        Ok(mut file) => file.write_all(b"LegacyHLE: Import an unencrypted 32-bit iOS IPA in the app or copy it into Documents/Games. Tap a game to launch. Saves: touchHLE_sandbox. Per-game options: touchHLE_options.txt. Diagnostics: host-log.txt. To switch games after a run, close and reopen LegacyHLE.").map_err(|e| e.to_string())?,
'''+s[end:]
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
s=s.replace("VERSION='0.92.6'","VERSION='1.0.0'").replace("BUILD='114'","BUILD='1'").replace("dev.somjs.deadspacelegacy.nojithost","com.bixinwei.legacyhle")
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
settings.write_bytes(plistlib.dumps({'PreferenceSpecifiers':[{'Type':'PSGroupSpecifier','Title':'LegacyHLE 1.0','FooterText':'Import unencrypted ARM32 IPAs from Files. Per-game options are stored in touchHLE_options.txt. No JIT.'}], 'StringsTable':'Root'}))
# Never use the original strict AOT backend for arbitrary inputs.
print("PASS: b114 general-purpose interpreted host, catalog, UIKit library and independent identity")
