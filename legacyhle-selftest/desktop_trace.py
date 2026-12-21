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
            if !points.is_empty() {
                HISTORY.with(|h| {
                    let mut h=h.borrow_mut();
                    if h.len()>=256 {h.pop_front();}
                    h.push_back((pc,insn,self.regs));
                    if points.contains(&pc) {
                        for (ip,op,r) in h.iter(){eprintln!("prev {:x} {:x} {:x?}",ip,op,r);}
                        eprintln!("{}",std::backtrace::Backtrace::force_capture());
                    }
                });
            }
            if points.contains(&pc) {
                static COUNT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
                if COUNT.fetch_add(1,std::sync::atomic::Ordering::Relaxed)<300 {
                    eprintln!("[QA ARM] pc={:x} op={:x} pass={} r0..r15={:x?}",pc,insn,self.cond_passed(insn>>28), self.regs);
                }
            }
        }
"""+a,1))
