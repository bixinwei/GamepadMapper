from pathlib import Path
import sys
p=Path(sys.argv[1])/'src/cpu/arm_interpreter/src/interpreter/arm.rs'
s=p.read_text()
a='        let cond = insn >> 28;'
assert a in s
p.write_text(s.replace(a,"""        #[cfg(target_os="linux")]
        {
            static POINTS: std::sync::OnceLock<Vec<u32>> = std::sync::OnceLock::new();
            let points=POINTS.get_or_init(|| std::env::var("QA_PC").unwrap_or_default()
                .split(',').filter_map(|v|u32::from_str_radix(v,16).ok()).collect());
            thread_local! { static HISTORY: std::cell::RefCell<std::collections::VecDeque<(u32,u32,[u32;16])>> = Default::default(); }
            thread_local! { static SAMPLE: std::cell::Cell<u32> = const { std::cell::Cell::new(0) }; }
            SAMPLE.with(|n| {
                let step=n.get();
                n.set(step.wrapping_add(1));
                if step%5000011==0 { eprintln!("SAMPLE {:x} {:x?}",pc,self.regs); }
            });
            if !points.is_empty() {
                HISTORY.with(|h| {
                    let mut h=h.borrow_mut();
                    if h.len()>=256 {h.pop_front();}
                    h.push_back((pc,insn,self.regs));
                    if points.contains(&pc) && std::env::var_os("QA_STRINGS").is_none() {
                        for (ip,op,r) in h.iter(){eprintln!("prev {:x} {:x} {:x?}",ip,op,r);}
                        eprintln!("{}",std::backtrace::Backtrace::force_capture());
                    }
                });
            }
            if points.contains(&pc) {
                static COUNT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
                if COUNT.fetch_add(1,std::sync::atomic::Ordering::Relaxed)<300 {
                    if std::env::var_os("QA_STRINGS").is_some(){
                        for &v in &self.regs[..4] {
                            if v>=0x30000000 && v<0x70000000 {
                                if let Some(buf)=mem.get_bytes_fallible(Ptr::from_bits(v+8), 4) {
                                    let len=u32::from_le_bytes([buf[0],buf[1],buf[2],buf[3]]);
                                    if len>0 && len<220 {
                                        if let Some(bytes)=mem.get_bytes_fallible(Ptr::from_bits(v+12), (len*2) as _) {
                                            let chars=bytes.chunks_exact(2).map(|a|u16::from_le_bytes([a[0],a[1]])).collect::<Vec<_>>();
                                            eprintln!("QA string {:x} {:?}",v,String::from_utf16_lossy(&chars));
                                        }
                                    }
                                }
                            }
                        }
                    }
                    eprintln!("[QA ARM] pc={:x} op={:x} pass={} r0..r15={:x?}",pc,insn,self.cond_passed(insn>>28), self.regs);
                }
            }
        }
"""+a,1))
p=Path(sys.argv[1])/'src/fs.rs'
s=p.read_text()
a='        self.lookup_node_inner(&resolve_path(path, Some(&self.working_directory)))'
p.write_text(s.replace(a,'''        if path.as_str().to_ascii_lowercase().contains("assetbundle"){eprintln!("QA bundle {}",path.as_str());}
'''+a))

root=Path(sys.argv[1])
def edit(path,a,b):
    p=root/path
    s=p.read_text()
    assert s.count(a)==1,(path,a,s.count(a))
    p.write_text(s.replace(a,b,1))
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
