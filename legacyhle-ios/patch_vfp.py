#!/usr/bin/env python3
"""Correct architectural VMOV scalar lane decoding in the b114 interpreter."""
from pathlib import Path
import sys
p = Path(sys.argv[1]) / "src/cpu/arm_interpreter/src/interpreter/vfp.rs"
s = p.read_text()
old = "if a == 0b000 && (insn >> 8) & 0xf == 0b1010 && (insn >> 5) & 0b111 == 0 {"
new = """// Bit 7 is Sn's low register-number bit, not an opcode bit.
        // Masking it out of valid encodings corrupts odd S registers.
        if a == 0b000 && (insn >> 8) & 0xf == 0b1010 && (insn >> 5) & 0b11 == 0 {"""
assert s.count(old) == 1
s = s.replace(old, new)
old = "if (insn >> 23) & 1 == 0 && (insn >> 5) & 0b11 == 0 && (insn >> 22) & 1 == 0 {"
new = """if (insn >> 8) & 0xf == 0b1011
                && (insn >> 23) & 1 == 0
                && (insn >> 5) & 0b11 == 0
                && (insn >> 22) & 1 == 0
            {"""
assert s.count(old) == 1
s = s.replace(old, new)
s += r"""

#[cfg(test)]
mod legacy_vmov_regression_tests {
    use super::*;
    #[test]
    fn all_single_register_core_transfers() {
        let mut cpu = InterpreterCpu::new(1);
        for sn in 0..32 {
            for rt in 0..13 {
                let pc = 0x1000;
                for i in 0..64 {
                    cpu.extregs[i] = 0xabc0_0000 | i as u32;
                }
                let mut expected = cpu.extregs;
                let v = 0x1234_0000 | ((sn as u32) << 8) | rt as u32;
                cpu.regs[rt] = v;
                let insn = 0xee00_0a10 | ((sn as u32 >> 1) << 16)
                    | ((rt as u32) << 12) | ((sn as u32 & 1) << 7);
                expected[sn] = v;
                assert!(matches!(cpu.vfp_xfer(insn, pc), Some(CpuState::Normal)));
                assert_eq!(cpu.extregs, expected, "write S{sn} from R{rt}");
                assert_eq!(cpu.regs[15], pc+4);
                cpu.regs[rt] = 0;
                assert!(matches!(cpu.vfp_xfer(insn | (1<<20), pc), Some(CpuState::Normal)));
                assert_eq!(cpu.regs[rt], v, "read S{sn} into R{rt}");
                assert_eq!(cpu.extregs, expected);
            }
        }
    }
    #[test]
    fn odd_single_register_color_conversion() {
        let mut cpu = InterpreterCpu::new(1);
        cpu.regs[3] = 255;
        cpu.set_s_f32(13, 1.0);
        cpu.set_s_f32(14, 1.0 / 255.0);
        assert!(matches!(cpu.vfp_xfer(0xee063a90, 0x1000), Some(CpuState::Normal)));
        assert!(matches!(cpu.vfp_data_proc(0xeef87ae6, 0x1004), Some(CpuState::Normal)));
        assert!(matches!(cpu.vfp_data_proc(0xee677a87, 0x1008), Some(CpuState::Normal)));
        assert_eq!(cpu.get_s_f32(15), 1.0);
    }
}
"""
p.write_text(s)
