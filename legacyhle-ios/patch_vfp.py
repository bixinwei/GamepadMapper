#!/usr/bin/env python3
"""Correct scalar VMOV and implement NEON VDUP from a core register."""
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
old = "        // VMSR/VMRS: bits[27:21]==1110_111, L selects R/W, special reg in bits[19:16]."
new = """        // VDUP (ARM core register). Vd:D names a D register; Q writes
        // that register and its neighbor. Decode before the VFP system
        // register transfers, whose opcode overlaps VDUP.8 Qd.
        if insn & 0x0f90_0f5f == 0x0e80_0b10 {
            let bits = match ((insn >> 22) & 1, (insn >> 5) & 1) {
                (0, 0) => 32,
                (0, 1) => 16,
                (1, 0) => 8,
                _ => return None,
            };
            let vd = (((insn >> 7) & 1) << 4 | ((insn >> 16) & 0xf)) as usize;
            let quad = insn & (1 << 21) != 0;
            if rt == 15 || (quad && vd % 2 != 0) {
                return None;
            }
            let element = u64::from(self.regs[rt]) & ((1u64 << bits) - 1);
            let mut repeated = 0;
            for shift in (0..64).step_by(bits) {
                repeated |= element << shift;
            }
            self.set_dreg(vd, repeated);
            if quad {
                self.set_dreg(vd + 1, repeated);
            }
            self.regs[15] = next;
            return Some(CpuState::Normal);
        }

        // VMSR/VMRS: bits[27:21]==1110_111, L selects R/W, special reg in bits[19:16]."""
assert s.count(old) == 1
s = s.replace(old, new)
s += r"""

#[cfg(test)]
mod legacy_vmov_regression_tests {
    use super::*;
    #[test]
    fn duplicate_core_register_to_neon_lanes() {
        let mut cpu = InterpreterCpu::new(1);
        cpu.regs[3] = 0x1234_5678;
        for (insn, expected, quad) in [
            (0xeea6_3b10, 0x1234_5678_1234_5678, true), // KartRider startup: VDUP.32 Q3, R3
            (0xee86_3b30, 0x5678_5678_5678_5678, false),
            (0xeee6_3b10, 0x7878_7878_7878_7878, true),
        ] {
            cpu.set_dreg(7, 0);
            assert!(matches!(cpu.vfp_xfer(insn, 0x1000), Some(CpuState::Normal)));
            assert_eq!(cpu.get_dreg(6), expected);
            assert_eq!(cpu.get_dreg(7), if quad { expected } else { 0 });
            assert_eq!(cpu.regs[15], 0x1004);
        }
        assert!(cpu.vfp_xfer(0xeea7_3b10, 0x1000).is_none()); // Odd Q destination.
        assert!(cpu.vfp_xfer(0xeec6_3b30, 0x1000).is_none()); // Reserved size.
    }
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


# PLD is a cache hint. Both add and subtract offsets are legal, and
# neither performs a guest-visible load. Require the reserved Rt = 15.
arm = p.with_name("arm.rs")
source = arm.read_text()
old = "if (insn & 0xfff0_0000) == 0xf550_0000 {"
new = """if (insn & 0xff70_f000) == 0xf550_f000
            || (insn & 0xff70_f010) == 0xf750_f000
        {"""
assert source.count(old) == 1
arm.write_text(source.replace(old, new))

# A32 structure transfers. Iterate structure, lane, component, byte.
s = p.read_text()
old = "        // Number of d-registers from `type`."
new = r"""
        if let Some((components, groups, stride)) = match typ {
            0 => Some((4,1,1)), 1 => Some((4,1,2)),
            3 => Some((2,2,2)),
            4 => Some((3,1,1)), 5 => Some((3,1,2)),
            8 => Some((2,1,1)), 9 => Some((2,1,2)),
            _ => None,
        } {
            let width = 1usize << ((insn >> 6) & 3);
            if rn == 15 || width > 4 || dreg + (components-1)*stride + groups > 32 {
                return None;
            }
            let base = self.get_reg(rn);
            let mut addr = base;
            for group in 0..groups {
                for lane in 0..8/width {
                    for component in 0..components {
                        let reg = dreg + component*stride + group;
                        let mut bytes = self.get_dreg(reg).to_le_bytes();
                        for byte in &mut bytes[lane*width..(lane+1)*width] {
                            if l == 1 {
                                let Some(value) = self.data_r_u8(mem, addr) else {
                                    self.regs[15] = next;
                                    return Some(CpuState::Error(CpuError::MemoryError));
                                };
                                *byte = value;
                            } else if !self.data_w_u8(mem, addr, *byte) {
                                self.regs[15] = next;
                                return Some(CpuState::Error(CpuError::MemoryError));
                            }
                            addr = addr.wrapping_add(1);
                        }
                        if l == 1 { self.set_dreg(reg, u64::from_le_bytes(bytes)); }
                    }
                }
            }
            if rm != 15 {
                self.regs[rn] = if rm == 13 { addr } else { base.wrapping_add(self.get_reg(rm)) };
            }
            self.regs[15] = next;
            return Some(CpuState::Normal);
        }
"""
assert s.count(old)==1
p.write_text(s.replace(old,new+old))

# VTRN exchanges odd lanes of the first operand with even lanes of the second.
s=p.read_text()
a='        // VDUP (scalar): the lowest set imm4 bit selects 8/16/32-bit size;'
assert s.count(a)==1
s=s.replace(a,'''        if canonical & 0xffb3_0f90 == 0xf3b2_0080 {
            let size = (canonical >> 18) & 3;
            if size == 3 || rd == rm || (q != 0 && (rd | rm) & 1 != 0) { return None; }
            let width = 8usize << size;
            let mask = (1u64 << width) - 1;
            for i in 0..=q as usize {
                let mut d = self.get_dreg(rd + i);
                let mut m = self.get_dreg(rm + i);
                for shift in (0..64).step_by(2 * width) {
                    let diff = ((d >> (shift + width)) ^ (m >> shift)) & mask;
                    d ^= diff << (shift + width);
                    m ^= diff << shift;
                }
                self.set_dreg(rd + i, d);
                self.set_dreg(rm + i, m);
            }
            self.regs[15] = next;
            return Some(CpuState::Normal);
        }
'''+a)
a='    fn duplicate_core_register_to_neon_lanes() {'
assert s.count(a)==1
p.write_text(s.replace(a,'''    fn transpose_d_register_words() {
        let mut cpu = InterpreterCpu::new(1);
        cpu.set_dreg(8, 0x22222222_11111111);
        cpu.set_dreg(7, 0x44444444_33333333);
        assert!(matches!(cpu.neon_data_proc(0xf3ba8087, 8),Some(CpuState::Normal)));
        assert_eq!(cpu.get_dreg(8),0x33333333_11111111);
        assert_eq!(cpu.get_dreg(7),0x44444444_22222222);
        assert_eq!(cpu.regs[15],12);
    }
    #[test]
'''+a))

