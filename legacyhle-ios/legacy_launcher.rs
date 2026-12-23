// SPDX-License-Identifier: MPL-2.0
use crate::legacy_catalog::{self as catalog, Game};
use std::{ffi::{c_char,CStr,CString}, path::{Path,PathBuf},thread::{self,JoinHandle},time::Duration};
extern "C" {
    fn legacy_ui_set(window:*mut sdl2_sys::SDL_Window,json:*const c_char,status:*const c_char,busy:bool)->bool;
    fn legacy_ui_import(window:*mut sdl2_sys::SDL_Window,path:*mut c_char,capacity:usize)->bool;
    fn legacy_ui_play(window:*mut sdl2_sys::SDL_Window)->i32;
    fn legacy_ui_mode(window:*mut sdl2_sys::SDL_Window)->i32;
    fn legacy_ui_cpu(window:*mut sdl2_sys::SDL_Window)->i32;
    fn legacy_ui_orientation(window:*mut sdl2_sys::SDL_Window)->i32;
    fn legacy_jit_available()->bool;
    fn legacy_ui_reload(window:*mut sdl2_sys::SDL_Window)->bool;
    fn legacy_ui_remove(window:*mut sdl2_sys::SDL_Window);
}
pub struct Launch {pub render_scale:u32, pub path:PathBuf, pub orientation:&'static str, pub id:String, pub compatibility:bool, pub cpu_backend:&'static str, pub rotation_override:Option<&'static str>, _video:sdl2::VideoSubsystem, _sdl:sdl2::Sdl}
use std::sync::atomic::{AtomicBool, Ordering};
static STOP_REQUESTED: AtomicBool = AtomicBool::new(false);
static STOP_READY: AtomicBool = AtomicBool::new(false);

#[no_mangle]
pub extern "C" fn legacy_request_stop() {
    STOP_REQUESTED.store(true, Ordering::Release);
}

pub(crate) fn stop_pending() -> bool {
    STOP_REQUESTED.load(Ordering::Acquire)
}

pub(crate) fn take_stop_request() -> bool {
    STOP_REQUESTED.swap(false, Ordering::AcqRel)
}

pub(crate) fn finish_stop() {
    STOP_READY.store(true, Ordering::Release);
}

pub(crate) fn stop_ready() -> bool {
    STOP_READY.swap(false, Ordering::AcqRel)
}
fn ctext(s:&str)->CString {CString::new(s.replace('\0',"")).unwrap()}
fn update(window:&sdl2::video::Window,games:&[Game],status:&str,busy:bool)->bool {
    let entries:Vec<_>=games.iter().map(|g|serde_json::json!({
        "title":g.title,"subtitle":if g.valid {format!("{}  •  {}",g.id,g.version)} else {g.note.clone()},
        "valid":g.valid
    })).collect();
    let json=ctext(&serde_json::to_string(&entries).unwrap_or_else(|_|"[]".to_owned()));
    let status=ctext(status);
    unsafe {legacy_ui_set(window.raw(),json.as_ptr(),status.as_ptr(),busy)}
}
pub fn show(documents:&Path)->Result<Option<Launch>,String> {
    STOP_REQUESTED.store(false, Ordering::Release);
    STOP_READY.store(false, Ordering::Release);
    crate::window::DS_FRAME_COUNTER.store(0, Ordering::Relaxed);
    std::env::remove_var("LEGACYHLE_GUEST_ORIENTATION");
    std::env::remove_var("LEGACYHLE_GUEST_ID");
    sdl2::hint::set("SDL_IOS_ORIENTATIONS", "LandscapeLeft LandscapeRight Portrait");
    let dir=documents.join("Games"); std::fs::create_dir_all(&dir).map_err(|e|e.to_string())?;
    // SDL already owns UIKit and the UIWindowScene. We only add a temporary
    // native overlay to its launcher window, never a second UIApplication.
    let sdl=sdl2::init()?; let video=sdl.video()?;
    video.gl_attr().set_context_profile(sdl2::video::GLProfile::GLES);
    video.gl_attr().set_context_version(1,1);
    let window=video.window("LegacyHLE",768,1024).opengl().allow_highdpi().fullscreen_desktop().build().map_err(|e|e.to_string())?;
    let mut events=sdl.event_pump()?;
    let mut games=catalog::list(&dir);
    let mut notice=String::new();
    let mut job:Option<JoinHandle<Result<Game,String>>>=None;
    let mut selecting=false;
    let mut mode=0;
    let mut cpu_mode=0;
    let mut rotation_mode=0;
    let mut dirty=true;
    loop {
        for event in events.poll_iter() {
            match event {
                sdl2::event::Event::Quit{..}=>{unsafe{legacy_ui_remove(window.raw());}return Ok(None);}
                sdl2::event::Event::AppDidEnterForeground{..}=>{
                    if job.is_none(){games=catalog::list(&dir);dirty=true;}
                }
                sdl2::event::Event::Window{..}=>{dirty=true;}
                _=>{}
            }
        }
        if crate::ios_landing::sync_launcher_window(&window){dirty=true;}
        if dirty && update(&window,&games,&notice,job.is_some()){dirty=false;}
        if job.is_none() {
            if unsafe{legacy_ui_reload(window.raw())}{games=catalog::list(&dir);notice.clear();dirty=true;}
            let mut buffer=[0 as c_char;4096];
            if unsafe{legacy_ui_import(window.raw(),buffer.as_mut_ptr(),buffer.len())} {
                let path=PathBuf::from(unsafe{CStr::from_ptr(buffer.as_ptr())}.to_string_lossy().into_owned());
                let dir=dir.clone();
                notice="正在导入并检查 IPA… / Importing IPA…".to_owned();
                selecting=false;
                job=Some(thread::spawn(move||catalog::import(&path,&dir)));
                dirty=true;
            } else {
                let selected=unsafe{legacy_ui_play(window.raw())};
                if selected>=0 {
                    if let Some(game)=games.get(selected as usize).filter(|g|g.valid) {
                        let path=game.path.clone();
                        selecting=true;
                        mode=unsafe{legacy_ui_mode(window.raw())};
                        cpu_mode=unsafe{legacy_ui_cpu(window.raw())};
                        rotation_mode=unsafe{legacy_ui_orientation(window.raw())};
                        notice="正在检查游戏… / Checking game…".to_owned();
                        job=Some(thread::spawn(move||catalog::inspect(&path,true)));
                        dirty=true;
                    }
                }
            }
        }
        if job.as_ref().is_some_and(JoinHandle::is_finished) {
            let result=job.take().unwrap().join().unwrap_or_else(|_|Err("Could not read IPA".into()));
            match result {
                Ok(game) if selecting=>{
                    let compatibility=mode==2 || (mode==0 && game.id.eq_ignore_ascii_case("jp.co.capcom.biovscn"));
                    // JIT is optional: never attempt it unless the host already has
                    // debug-authorized executable-memory transitions.
                    let jit_ready=cfg!(feature="cpu-dynarmic") && cpu_mode!=1 && unsafe{legacy_jit_available()};
                    if cpu_mode==2 && !jit_ready {
                        notice="JIT 尚未授权。请在 LiveContainer 启用 JIT 后重新启动，或选择解释器。".to_owned();
                        selecting=false;dirty=true;continue;
                    }
                    let cpu_backend=if jit_ready {"dynarmic"} else {"interpreter"};
                    // UI names are interface orientation, opposite of device rotation.
                    let rotation_override=match rotation_mode {1=>Some("--landscape-right"),2=>Some("--landscape-left"),_=>None};
                    let offset=std::fs::metadata(documents.join("host-log.txt")).map(|m|m.len()).unwrap_or(0);
                    let report=serde_json::json!({"title":game.title,"id":game.id,"version":game.version,"orientation":game.orientation,
                        "compatibility":compatibility,"mode":mode,"cpu_backend":cpu_backend,"rotation_override":rotation_override,"log_offset":offset});
                    // Keep the launch identity outside the rolling log tail.
                    let _=std::fs::write(documents.join("legacy-last-launch.json"),report.to_string());
                    eprintln!("[LegacyHLE] launch {} ({}) from {}",game.title,game.id,game.path.display());
                    unsafe{legacy_ui_remove(window.raw());}
                    // Destroy the temporary SDL window before creating the game window.
                    drop(events); drop(window);
                    let render_scale = if game.id=="com.nexon.kartriderrush.iphone" && game.title=="跑跑卡丁车 HD" {
                        match mode { 0=>4, 1=>2, _=>1 }
                    } else { 1 };
                    return Ok(Some(Launch{render_scale,path:game.path,orientation:game.orientation,id:game.id,compatibility,cpu_backend,rotation_override,_video:video,_sdl:sdl}));
                }
                Ok(game)=>{notice=format!("已导入 / Imported: {}",game.title); games=catalog::list(&dir);}
                Err(error)=>{notice=error;}
            }
            selecting=false;dirty=true;
        }
        crate::ios_landing::pump_runloop(0.025);
        thread::sleep(Duration::from_millis(5));
    }
}

