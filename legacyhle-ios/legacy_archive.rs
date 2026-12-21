// SPDX-License-Identifier: MPL-2.0
//! Resolve IPA aliases entirely in the ZIP's virtual app bundle. No host links,
//! no extraction, no traversal outside this single app bundle.
use std::{collections::{BTreeMap,VecDeque},io::{Read,Seek}};
use zip::ZipArchive;

const MAX_NODES:usize=300_000;
const MAX_DEPTH:usize=64;
#[derive(Clone,Debug,PartialEq,Eq)]
pub enum Member { Dir, File(usize) }
#[derive(Clone,Debug)]
enum Raw { Dir, File(usize), Link(String) }

fn component(s:&str)->bool {
    !s.is_empty() && s!="." && s!=".." && !s.contains(['/', '\\', ':']) && !s.chars().any(char::is_control)
}
fn parent(path:&str)->&str {path.rsplit_once('/').map(|p|p.0).unwrap_or("")}
fn leaf(path:&str)->&str {path.rsplit('/').next().unwrap()}
fn join(a:&str,b:&str)->String {if a.is_empty(){b.to_owned()}else{format!("{a}/{b}")}}

pub fn bundle_prefix<R:Read+Seek>(z:&mut ZipArchive<R>)->Result<String,String>{
    let mut roots=Vec::new();
    for i in 0..z.len(){
        let f=z.by_index(i).map_err(|e|e.to_string())?;
        let n=f.name();
        if n.starts_with("Payload/") && n.ends_with(".app/Info.plist") && n.matches('/').count()==2 {
            roots.push(n.trim_end_matches("/Info.plist").to_owned());
        }
    }
    match roots.as_slice(){[root]=>Ok(root.clone()),_=>Err("IPA must contain exactly one Payload/*.app/Info.plist".into())}
}

fn resolve(raw:&BTreeMap<String,Raw>,path:&str)->Result<(String,Member),String>{
    let mut waiting:VecDeque<String>=path.split('/').map(str::to_owned).collect();
    let mut parts:Vec<String>=Vec::new();
    let mut links=0usize;
    while let Some(part)=waiting.pop_front() {
        match part.as_str(){
            ""|"."=>continue,
            ".."=>{if parts.pop().is_none(){return Err("Link leaves the app bundle".into());}continue;},
            _ if !component(&part)=>return Err("Unsafe link component".into()),
            _=>{}
        }
        if parts.len()>=MAX_DEPTH {return Err("Link path exceeds depth limit".into());}
        let key=join(&parts.join("/"),&part);
        let item=raw.get(&key).ok_or_else(||format!("Missing target {key}"))?;
        match item {
            Raw::Link(target)=>{
                links+=1;
                if links>MAX_DEPTH{return Err("Circular or excessive IPA links".into());}
                if target.starts_with('/')||target.contains(['\\',':'])||target.chars().any(char::is_control){
                    return Err("Absolute or unsafe IPA link".into());
                }
                let mut target_parts:VecDeque<String>=target.split('/').map(str::to_owned).collect();
                if target_parts.len()+waiting.len()>MAX_DEPTH*4{return Err("Link expansion is too deep".into());}
                target_parts.append(&mut waiting);waiting=target_parts;
            },
            Raw::Dir=>parts.push(part),
            Raw::File(i)=>{
                if !waiting.is_empty(){return Err("Link traverses a regular file".into());}
                return Ok((key,Member::File(*i)));
            }
        }
    }
    Ok((parts.join("/"),Member::Dir))
}

fn expand(raw:&BTreeMap<String,Raw>,children:&BTreeMap<String,Vec<String>>,source:&str,alias:&str,chain:&mut Vec<String>,out:&mut BTreeMap<String,Member>,warnings:&mut Vec<String>)->Result<(),String>{
    if out.len()>=MAX_NODES||chain.len()>=MAX_DEPTH{return Err("Excessive IPA alias expansion".into());}
    let (canonical,kind)=match resolve(raw,source){
        Ok(found)=>found,
        Err(e)=>{
            // Dangling/outside-bundle links are never followed. Real archives
            // sometimes contain stale optional links; omit only that alias.
            if warnings.len()<64{warnings.push(format!("{alias}: {e}"));}
            return Ok(());
        }
    };
    if chain.contains(&canonical){
        if warnings.len()<64{warnings.push(format!("{alias}: circular directory alias"));}
        return Ok(());
    }
    if out.contains_key(alias){return Err("Duplicate expanded IPA member".into());}
    out.insert(alias.to_owned(),kind.clone());
    if kind==Member::Dir{
        chain.push(canonical.clone());
        if let Some(kids)=children.get(&canonical){
            for kid in kids {
                expand(raw,children,kid,&join(alias,leaf(kid)),chain,out,warnings)?;
            }
        }
        chain.pop();
    }
    Ok(())
}
/// Layout entries are paths relative to Payload/Name.app. File aliases share
/// the exact same ZIP entry index as the original; directories are virtual.
pub fn layout<R:Read+Seek>(z:&mut ZipArchive<R>,prefix:&str)->Result<(BTreeMap<String,Member>,Vec<String>),String>{
    if z.len()>150_000{return Err("Too many archive entries".into());}
    let base=format!("{prefix}/");
    let mut raw:BTreeMap<String,Raw>=BTreeMap::new();
    raw.insert(String::new(),Raw::Dir);
    for i in 0..z.len(){
        let mut f=z.by_index(i).map_err(|e|e.to_string())?;
        let Some(path)=f.name().strip_prefix(&base).map(|p|p.trim_end_matches('/').to_owned()) else {continue};
        if path.is_empty(){continue;}
        if !path.split('/').all(component)||path.split('/').count()>MAX_DEPTH{return Err("Unsafe or too-deep app path".into());}
        let item=if f.unix_mode().is_some_and(|m|m&0o170000==0o120000){
            if f.size()>4096{return Err("IPA link target is too large".into());}
            let mut bytes=Vec::new();
            (&mut f).take(4097).read_to_end(&mut bytes).map_err(|e|e.to_string())?;
            if bytes.len()>4096{return Err("IPA link target is too large".into());}
            let target=String::from_utf8(bytes).map_err(|_|"Invalid UTF-8 link target")?;
            Raw::Link(target)
        }else if f.is_dir(){Raw::Dir}else{Raw::File(i)};
        if raw.insert(path,item).is_some(){return Err("Duplicate IPA app member".into());}
    }
    // Add implicit parent directories, but never accept entries that traverse
    // an actual symlink or regular file in the archive namespace.
    let names:Vec<_>=raw.keys().cloned().collect();
    for n in &names{
        let mut p=parent(n);
        while !p.is_empty(){
            match raw.entry(p.to_owned()){
                std::collections::btree_map::Entry::Vacant(v)=>{v.insert(Raw::Dir);},
                std::collections::btree_map::Entry::Occupied(o)=>if !matches!(o.get(),Raw::Dir){return Err("App member nested under non-directory".into());}
            }
            if raw.len()>MAX_NODES{return Err("Too many virtual IPA members".into());}
            p=parent(p);
        }
    }
    let mut children:BTreeMap<String,Vec<String>>=BTreeMap::new();
    for path in raw.keys().filter(|p|!p.is_empty()){
        children.entry(parent(path).to_owned()).or_default().push(path.clone());
    }
    let mut out=BTreeMap::new();let mut warnings=Vec::new();
    if let Some(top)=children.get(""){
        for path in top{expand(&raw,&children,path,path,&mut Vec::new(),&mut out,&mut warnings)?;}
    }
    Ok((out,warnings))
}
pub fn file_index(layout:&BTreeMap<String,Member>,path:&str)->Result<usize,String>{
    match layout.get(path){Some(Member::File(i))=>Ok(*i),_=>Err(format!("Missing IPA file {path}"))}
}
#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Cursor,Write};
    use zip::write::FileOptions;
    fn archive()->Vec<u8>{
        let mut z=zip::ZipWriter::new(Cursor::new(Vec::new()));let opt=FileOptions::default();
        for (path,data) in [("Info.plist","plist"),("Versions/A/game","real"),("Versions/A/image","pixel")]{
            z.start_file(format!("Payload/X.app/{path}"),opt).unwrap();z.write_all(data.as_bytes()).unwrap();
        }
        for (name,target) in [("Versions/Current","A"),("game","Versions/Current/game"),("image","Versions/Current/image"),("Resources","Versions/Current"),("outside","../../private"),("cycle","cycle"),("Versions/A/loop",".."),("dangling","missing")]{
            z.add_symlink(format!("Payload/X.app/{name}"),target,opt).unwrap();
        }
        // A packaging link outside the actual app bundle is irrelevant.
        z.add_symlink("iTunesArtwork","Payload/X.app/image",opt).unwrap();
        z.finish().unwrap().into_inner()
    }
    #[test]fn file_and_directory_link_aliases(){
        let mut z=ZipArchive::new(Cursor::new(archive())).unwrap();
        let prefix=bundle_prefix(&mut z).unwrap();
        let (entries,warnings)=layout(&mut z,&prefix).unwrap();
        let target=file_index(&entries,"Versions/A/game").unwrap();
        assert_eq!(file_index(&entries,"game").unwrap(),target);
        assert_eq!(file_index(&entries,"Resources/game").unwrap(),target);
        assert_eq!(file_index(&entries,"Versions/Current/game").unwrap(),target);
        assert!(entries.get("outside").is_none());assert!(entries.get("cycle").is_none());assert!(entries.get("dangling").is_none());
        assert!(warnings.iter().any(|x|x.contains("circular")));
        let mut s=String::new();z.by_index(target).unwrap().read_to_string(&mut s).unwrap();assert_eq!(s,"real");
    }
    #[test]fn rejects_nested_under_non_directory(){
        let mut z=zip::ZipWriter::new(Cursor::new(Vec::new()));let opt=FileOptions::default();
        z.start_file("Payload/A.app/Info.plist",opt).unwrap();
        z.add_symlink("Payload/A.app/alias","Info.plist",opt).unwrap();
        z.start_file("Payload/A.app/alias/child",opt).unwrap();
        let mut z=ZipArchive::new(z.finish().unwrap()).unwrap();
        assert!(layout(&mut z,"Payload/A.app").is_err());
    }
}
