// SPDX-License-Identifier: MPL-2.0
//! Bounded, read-only inspection of user-provided, unencrypted 32-bit IPAs.
use std::{collections::HashSet, fs::{self, File}, io::{self, Read}, path::{Path, PathBuf}};
use zip::ZipArchive;
use crate::legacy_archive;

const MAX_IPA: u64 = 2 * 1024 * 1024 * 1024;
const MAX_PLIST: u64 = 1024 * 1024;
const MAX_EXE: u64 = 128 * 1024 * 1024;
#[derive(Clone, Debug)]
pub struct Game {
    pub path: PathBuf, pub title: String, pub id: String, pub version: String,
    pub orientation: &'static str, pub valid: bool, pub note: String,
}
fn string(dict: &plist::Dictionary, key: &str) -> Option<String> {
    dict.get(key)?.as_string().map(str::to_owned)
}
fn safe_component(s: &str) -> bool {
    !s.is_empty() && s != "." && s != ".." && !s.contains(['/', '\\', ':']) && !s.chars().any(char::is_control)
}
fn read32(data: &[u8], pos: usize, be: bool) -> Result<u32, String> {
    let b: [u8;4] = data.get(pos..pos.checked_add(4).ok_or("Invalid offset")?).ok_or("Truncated Mach-O")?.try_into().unwrap();
    Ok(if be {u32::from_be_bytes(b)} else {u32::from_le_bytes(b)})
}
fn check_thin(data: &[u8]) -> Result<(), String> {
    if read32(data,0,false)? != 0xfeedface || read32(data,4,false)? != 12 {
        return Err("Only 32-bit ARM iOS games are supported".into());
    }
    if read32(data,12,false)? != 2 { return Err("Not an executable Mach-O".into()); }
    let n=read32(data,16,false)? as usize;
    let end=28usize.checked_add(read32(data,20,false)? as usize).ok_or("Invalid Mach-O")?;
    if n>65536 || end>data.len() { return Err("Invalid Mach-O commands".into()); }
    let mut pos=28usize;
    for _ in 0..n {
        let cmd=read32(data,pos,false)?;
        let size=read32(data,pos+4,false)? as usize;
        let next=pos.checked_add(size).ok_or("Invalid Mach-O command")?;
        if size<8 || next>end { return Err("Invalid Mach-O command".into()); }
        if cmd==0x21 || cmd==0x2c {
            if size<20 || read32(data,pos+16,false)? != 0 { return Err("Encrypted IPA is not supported; use a legally obtained unencrypted copy".into()); }
        }
        pos=next;
    }
    if pos!=end {return Err("Invalid Mach-O command table".into());}
    Ok(())
}
fn check_macho(data: &[u8]) -> Result<(),String> {
    if read32(data,0,true)? == 0xcafebabe {
        let n=read32(data,4,true)? as usize;
        if n==0 || n>128 || data.len()<8+20*n {return Err("Invalid FAT Mach-O".into());}
        // Match the upstream slice preference: ARMv7, then ARMv6, then another ARM slice.
        let mut candidates=Vec::new();
        for i in 0..n {
            let off=8+20*i;
            if read32(data,off,true)?!=12 {continue;}
            let sub=read32(data,off+4,true)? & 0xffffff;
            let start=read32(data,off+8,true)? as usize;
            let len=read32(data,off+12,true)? as usize;
            let priority=if sub==9 {0} else if sub==6 {1} else {2};
            candidates.push((priority,start,len));
        }
        candidates.sort_by_key(|x| x.0);
        let (_,start,len)=*candidates.first().ok_or("No 32-bit ARM slice")?;
        return check_thin(data.get(start..start.checked_add(len).ok_or("Invalid FAT slice")?).ok_or("Truncated FAT slice")?);
    }
    check_thin(data)
}
// Match the emulator's default family selection: phone for universal IPAs,
// otherwise the only supported device class. Preserve the two landscape sides.
fn guest_orientation(dict:&plist::Dictionary)->&'static str {
    let family=dict.get("UIDeviceFamily").and_then(plist::Value::as_array);
    let has_family=|n:u64,name:&str|family.is_some_and(|a|a.iter().any(|v|v.as_unsigned_integer()==Some(n)||v.as_string().is_some_and(|s|s==n.to_string()||s.eq_ignore_ascii_case(name))));
    let ipad=has_family(2,"ipad") && !has_family(1,"iphone");
    let value=(if ipad {dict.get("UISupportedInterfaceOrientations~ipad")} else {None})
        .or_else(||dict.get("UISupportedInterfaceOrientations")).or_else(||dict.get("UIInterfaceOrientation"));
    let names:Vec<&str>=match value {
        Some(v)=>if let Some(a)=v.as_array(){a.iter().filter_map(plist::Value::as_string).collect()}
            else if let Some(s)=v.as_string(){s.split(',').map(str::trim).collect()}else{vec![]},
        None=>vec![],
    };
    if names.contains(&"UIInterfaceOrientationPortrait"){return "portrait";}
    for name in names {
        match name {
            "UIInterfaceOrientationLandscapeLeft"=>return "landscape-left",
            "UIInterfaceOrientationLandscapeRight"|"UIInterfaceOrientationLandscape"=>return "landscape-right",
            "UIInterfaceOrientationPortraitUpsideDown"=>return "upside-down",
            _=>{}
        }
    }
    "auto"
}
pub fn inspect(path: &Path, verify: bool) -> Result<Game,String> {
    let file=File::open(path).map_err(|e|e.to_string())?;
    if file.metadata().map_err(|e|e.to_string())?.len()>MAX_IPA { return Err("IPA exceeds 2 GB limit".into()); }
    let mut z=ZipArchive::new(file).map_err(|e|format!("Invalid IPA: {e}"))?;
    if z.len()>150000 {return Err("Too many archive entries".into());}
    let mut names=HashSet::new(); let mut total=0u64;
    for i in 0..z.len() {
        let f=z.by_index(i).map_err(|e|e.to_string())?;
        let name=f.name().trim_end_matches('/');
        if !name.split('/').all(safe_component) || !names.insert(name.to_ascii_lowercase()) {
            return Err("Unsafe or duplicate IPA path".into());
        }
        total=total.checked_add(f.size()).ok_or("Invalid archive size")?;
        if total>8*MAX_IPA {return Err("Uncompressed IPA exceeds limit".into());}
    }
    let prefix=legacy_archive::bundle_prefix(&mut z)?;
    let (layout,warnings)=legacy_archive::layout(&mut z,&prefix)?;
    if verify && !warnings.is_empty(){
        eprintln!("[LegacyHLE] ignored {} unsafe, dangling or circular IPA aliases",warnings.len());
        for warning in &warnings {eprintln!("[LegacyHLE] IPA alias: {warning}");}
    }
    let plist_index=legacy_archive::file_index(&layout,"Info.plist")?;
    let mut buf=Vec::new();
    {
        let f=z.by_index(plist_index).map_err(|e|e.to_string())?;
        if f.size()>MAX_PLIST {return Err("Info.plist too large".into());}
        f.take(MAX_PLIST+1).read_to_end(&mut buf).map_err(|e|e.to_string())?;
    }
    if buf.len() as u64>MAX_PLIST {return Err("Info.plist too large".into());}
    let plist=plist::Value::from_reader(io::Cursor::new(buf)).map_err(|e|format!("Invalid Info.plist: {e}"))?;
    let dict=plist.as_dictionary().ok_or("Info.plist is not a dictionary")?;
    let id=string(dict,"CFBundleIdentifier").ok_or("Missing bundle identifier")?;
    if !safe_component(&id) || id.len()>255 || !id.bytes().all(|b|b.is_ascii_alphanumeric() || b==b'.' || b==b'-' || b==b'_') {return Err("Invalid bundle identifier".into());}
    let exe=string(dict,"CFBundleExecutable").ok_or("Missing executable")?;
    if !safe_component(&exe) {return Err("Invalid executable name".into());}
    let title=string(dict,"CFBundleDisplayName").or_else(||string(dict,"CFBundleName")).unwrap_or_else(||exe.clone());
    let version=string(dict,"CFBundleShortVersionString").or_else(||string(dict,"CFBundleVersion")).unwrap_or_default();
    let orientation=guest_orientation(dict);
    if verify {
        let mut executable=Vec::new();
        let executable_index=legacy_archive::file_index(&layout,&exe)?;
        let f=z.by_index(executable_index).map_err(|e|e.to_string())?;
        if f.size()>MAX_EXE {return Err("Executable too large".into());}
        f.take(MAX_EXE+1).read_to_end(&mut executable).map_err(|e|e.to_string())?;
        if executable.len() as u64>MAX_EXE {return Err("Executable too large".into());}
        check_macho(&executable)?;
    }
    Ok(Game{path:path.to_owned(),title,id,version,orientation,valid:true,note:String::new()})
}
fn is_ipa(path:&Path)->bool {path.extension().is_some_and(|s|s.eq_ignore_ascii_case("ipa"))}
pub fn list(dir:&Path)->Vec<Game> {
    let mut games=Vec::new();
    if let Ok(entries)=fs::read_dir(dir) {
        for entry in entries.flatten() {
            if !entry.file_type().is_ok_and(|t|t.is_file()) || !is_ipa(&entry.path()) {continue;}
            let path=entry.path();
            games.push(match inspect(&path,false) {
                Ok(game)=>game,
                Err(note)=>Game{title:entry.file_name().to_string_lossy().into_owned(),path,id:String::new(),version:String::new(),orientation:"portrait",valid:false,note}
            });
        }
    }
    games.sort_by(|a,b|a.title.to_lowercase().cmp(&b.title.to_lowercase()).then(a.path.cmp(&b.path)));
    games
}
pub fn delete_game(dir: &Path, filename: &str) -> Result<(), String> {
    let path = Path::new(filename);
    if path.file_name().and_then(|name| name.to_str()) != Some(filename) || !is_ipa(path) {
        return Err("Invalid IPA filename".into());
    }
    let target = dir.join(path);
    let metadata = fs::symlink_metadata(&target).map_err(|error| error.to_string())?;
    if !metadata.is_file() {
        return Err("The selected item is no longer a game file".into());
    }
    fs::remove_file(target).map_err(|error| error.to_string())
}

pub fn import(path:&Path,dir:&Path)->Result<Game,String> {
    if !is_ipa(path) {return Err("Choose an .ipa file".into());}
    let game=inspect(path,true)?;
    fs::create_dir_all(dir).map_err(|e|e.to_string())?;
    let basename=path.file_name().ok_or("Missing filename")?.to_string_lossy();
    let stem=basename.strip_suffix(".ipa").unwrap_or_else(||basename.strip_suffix(".IPA").unwrap_or(&basename));
    let safe: String=stem.chars().filter(|c|!c.is_control() && !['/', '\\', ':'].contains(c)).take(100).collect();
    let tmp=dir.join(format!(".import-{}-{}.part",std::process::id(),std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_nanos()));
    let result=(||{
        let mut source=File::open(path).map_err(|e|e.to_string())?;
        let mut dest=fs::OpenOptions::new().create_new(true).write(true).open(&tmp).map_err(|e|e.to_string())?;
        let copied=io::copy(&mut source.by_ref().take(MAX_IPA+1),&mut dest).map_err(|e|e.to_string())?;
        if copied>MAX_IPA {return Err("IPA exceeds limit".into());}
        dest.sync_all().map_err(|e|e.to_string())?;
        // Revalidate the private copy before publishing it.
        let mut checked=inspect(&tmp,true)?;
        for index in 0..10000 {
            let suffix=if index==0 {String::new()} else {format!("-{index}")};
            let target=dir.join(format!("{safe}{suffix}.ipa"));
            // Hard link publishes atomically and never overwrites another import.
            match fs::hard_link(&tmp,&target) {
                Ok(())=>{checked.path=target;return Ok(checked);}
                Err(e) if e.kind()==io::ErrorKind::AlreadyExists=>continue,
                Err(e)=>{
                    let unique=dir.join(format!("{safe}-{}.ipa",std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_nanos()));
                    if unique.exists(){return Err(e.to_string());}
                    fs::rename(&tmp,&unique).map_err(|e|e.to_string())?;
                    checked.path=unique;
                    return Ok(checked);
                },
            }
        }
        Err("Too many files with the same name".into())
    })();
    let _=fs::remove_file(tmp);
    let _=game;
    result
}
#[cfg(test)]
mod tests {
    use super::*;
    fn thin(crypt:u32)->Vec<u8>{
        let mut x=Vec::new();
        for v in [0xfeedfaceu32,12,9,2,1,20,0,0x21,20,0,0,crypt] {x.extend(v.to_le_bytes());}
        x
    }
    #[test] fn hd_orientation_is_family_specific(){
        let mut d=plist::Dictionary::new();
        d.insert("UIDeviceFamily".into(),plist::Value::Array(vec![plist::Value::Integer(2u64.into())]));
        d.insert("UISupportedInterfaceOrientations".into(),plist::Value::Array(vec!["UIInterfaceOrientationPortrait".into()]));
        d.insert("UISupportedInterfaceOrientations~ipad".into(),plist::Value::Array(vec!["UIInterfaceOrientationLandscapeLeft".into(),"UIInterfaceOrientationLandscapeRight".into()]));
        assert_eq!(guest_orientation(&d),"landscape-left");
        d.insert("UIDeviceFamily".into(),plist::Value::Array(vec![plist::Value::Integer(1u64.into()),plist::Value::Integer(2u64.into())]));
        assert_eq!(guest_orientation(&d),"portrait");
        d.insert("UIDeviceFamily".into(),plist::Value::Array(vec![plist::Value::Integer(2u64.into())]));
        d.insert("UISupportedInterfaceOrientations~ipad".into(),plist::Value::String("UIInterfaceOrientationLandscapeRight".into()));
        assert_eq!(guest_orientation(&d),"landscape-right");
    }
    #[test] fn mach_validation(){
        assert!(check_macho(&thin(0)).is_ok());
        assert!(check_macho(&thin(1)).is_err());
        assert!(check_macho(&[0;32]).is_err());
        let mut x=vec![]; for v in [0xcafebabeu32,1,12,9,28,48,0]{x.extend(v.to_be_bytes());}x.extend(thin(0));
        assert!(check_macho(&x).is_ok());
        x.truncate(40); assert!(check_macho(&x).is_err());
    }
    #[test] fn import_real_zip(){
        use std::io::Write;
        let root=std::env::temp_dir().join(format!("legacy-catalog-{}",std::process::id()));
        let _=fs::remove_dir_all(&root);fs::create_dir_all(&root).unwrap();
        let src=root.join("test.ipa");
        let mut zip=zip::ZipWriter::new(File::create(&src).unwrap());
        let opt=zip::write::FileOptions::default();
        zip.start_file("Payload/Test.app/Info.plist",opt).unwrap();
        write!(zip,"<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>org.test.game</string><key>CFBundleExecutable</key><string>Test</string><key>CFBundleName</key><string>Game</string></dict></plist>").unwrap();
        zip.start_file("Payload/Test.app/Versions/A/Test",opt).unwrap();zip.write_all(&thin(0)).unwrap();
        zip.add_symlink("Payload/Test.app/Test","Versions/A/Test",opt).unwrap();
        zip.add_symlink("iTunesArtwork","Payload/Test.app/Test",opt).unwrap();zip.finish().unwrap();
        let dir=root.join("Games");let first=import(&src,&dir).unwrap();let second=import(&src,&dir).unwrap();
        assert_eq!(first.title,"Game");assert_ne!(first.path,second.path);assert_eq!(list(&dir).len(),2);
        fs::remove_dir_all(root).unwrap();
    }
}
