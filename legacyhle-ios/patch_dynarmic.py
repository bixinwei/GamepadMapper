#!/usr/bin/env python3
"""Pinned iOS code-cache maintenance. No debugger or entitlement modifications."""
from pathlib import Path
import subprocess,sys
root=Path(sys.argv[1]).resolve()/ 'vendor/dynarmic'
def edit(name,old,new):
    path=root/name
    s=path.read_text()
    assert s.count(old)==1,(name,old,s.count(old))
    path.write_text(s.replace(old,new,1))
# Preserve standard RX -> RW -> RX transitions for already authorized hosts.
# Fix the POSIX failure check; do not attempt to write when mprotect fails.
edit('externals/oaknut/include/oaknut/code_block.hpp',
     '        if (m_memory == nullptr)\n            throw std::bad_alloc{};',
     '''#if defined(_WIN32)
        if (m_memory == nullptr)
#else
        if (m_memory == MAP_FAILED)
#endif
            throw std::bad_alloc{};''')
for prot in ['PROT_READ | PROT_EXEC','PROT_READ | PROT_WRITE']:
    line=f'        mprotect(m_memory, m_size, {prot});'
    edit('externals/oaknut/include/oaknut/code_block.hpp',line,
         f'        if (mprotect(m_memory, m_size, {prot}) != 0) throw std::bad_alloc{{}};')
# Upstream HyperHLE-Reborn's permissive Dynarmic fixes for iOS: static atomic
# spinlock (prevents a JIT allocation before main, even in interpreter mode);
# portable block-invalidation map. Original source notices remain intact.
# Source: KlugKlugTG/HyperHLE-Reborn 54c6b5d2707b41ec06de89940321a02316939ab8
subprocess.run(['git','apply','--directory=vendor/dynarmic','--check',str(Path(__file__).with_name('dynarmic-ios-compat.patch'))],cwd=root.parent.parent,check=True)
subprocess.run(['git','apply','--directory=vendor/dynarmic',str(Path(__file__).with_name('dynarmic-ios-compat.patch'))],cwd=root.parent.parent,check=True)
print('PASS: Dynarmic iOS spinlock and executable-memory checks')
