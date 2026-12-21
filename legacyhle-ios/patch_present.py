#!/usr/bin/env python3
"""Keep the ES1 host present pass independent of guest multitexture state."""
from pathlib import Path
import sys
root = Path(sys.argv[1])
p = root / "src/frameworks/opengles/eagl.rs"
s = p.read_text()
a = '''    let old_framebuffer: GLuint = get_int(gles, gles11::FRAMEBUFFER_BINDING_OES) as _;
    let old_texture_2d: GLuint = get_int(gles, gles11::TEXTURE_BINDING_2D) as _;'''
b = '''    let old_framebuffer: GLuint = get_int(gles, gles11::FRAMEBUFFER_BINDING_OES) as _;
    // The presenter samples unit zero. Both the server-side active unit
    // and the client-side coordinate-array unit are independent guest state.
    let old_active_texture = get_int(gles, gles11::ACTIVE_TEXTURE) as GLenum;
    let old_client_active_texture = get_int(gles, gles11::CLIENT_ACTIVE_TEXTURE) as GLenum;
    let unit_count = get_int(gles, gles11::MAX_TEXTURE_UNITS).clamp(1, 32);
    let mut auxiliary_units = Vec::with_capacity((unit_count - 1) as usize);
    for i in 1..unit_count {
        let unit = gles11::TEXTURE0 + i as GLenum;
        gles.ActiveTexture(unit);
        gles.ClientActiveTexture(unit);
        let mut texture_enabled = gles11::FALSE;
        let mut coords_enabled = gles11::FALSE;
        gles.GetBooleanv(gles11::TEXTURE_2D, &mut texture_enabled);
        gles.GetBooleanv(gles11::TEXTURE_COORD_ARRAY, &mut coords_enabled);
        gles.Disable(gles11::TEXTURE_2D);
        gles.DisableClientState(gles11::TEXTURE_COORD_ARRAY);
        auxiliary_units.push((unit, texture_enabled, coords_enabled));
    }
    gles.ActiveTexture(gles11::TEXTURE0);
    gles.ClientActiveTexture(gles11::TEXTURE0);
    let old_texture_2d: GLuint = get_int(gles, gles11::TEXTURE_BINDING_2D) as _;'''
assert s.count(a)==1
s=s.replace(a,b)
a = '''    let old_active_texture: GLenum = get_int(gles, crate::gles::gles2_raw::ACTIVE_TEXTURE) as _;
    gles.ActiveTexture(crate::gles::gles2_raw::TEXTURE0);
'''
assert s.count(a)==1
s=s.replace(a,'')
a = '''    gles.ActiveTexture(old_active_texture);
    std::mem::drop(gles_boxed);'''
b = '''    // Restore unit zero while it is still selected, then restore the
    // enable flags on each auxiliary unit and both original selectors.
    gles.ActiveTexture(gles11::TEXTURE0);
    gles.ClientActiveTexture(gles11::TEXTURE0);
    gles.BindTexture(gles11::TEXTURE_2D, old_texture_2d);
    for (unit, texture_enabled, coords_enabled) in auxiliary_units {
        gles.ActiveTexture(unit);
        gles.ClientActiveTexture(unit);
        if texture_enabled == gles11::TRUE {
            gles.Enable(gles11::TEXTURE_2D);
        }
        if coords_enabled == gles11::TRUE {
            gles.EnableClientState(gles11::TEXTURE_COORD_ARRAY);
        }
    }
    gles.ActiveTexture(old_active_texture);
    gles.ClientActiveTexture(old_client_active_texture);
    std::mem::drop(gles_boxed);'''
assert s.count(a)==1
s=s.replace(a,b)
a = '''    // Restore the other bindings
    gles.BindTexture(gles11::TEXTURE_2D, old_texture_2d);
    gles.BindFramebufferOES'''
b = '''    // The texture binding and selectors were restored before swapping.
    gles.BindFramebufferOES'''
assert s.count(a)==1
s=s.replace(a,b)
p.write_text(s)
# The GL2 compatibility layer internally uses a FLOAT pointer as a placeholder
# for guest GL_FIXED arrays; state queries must return the guest's original
# type, or host present save/restore silently converts them to float input.
p=root/"src/gles/gles1_on_gl2.rs"
s=p.read_text()
a='''        match pname {
            gles11::MAX_PALETTE_MATRICES_OES => {'''
b='''        match pname {
            gles11::COLOR_ARRAY_TYPE if self.state.pointer_is_fixed_point[0] => {
                *params = gles11::FIXED as GLint;
                return;
            }
            gles11::NORMAL_ARRAY_TYPE if self.state.pointer_is_fixed_point[1] => {
                *params = gles11::FIXED as GLint;
                return;
            }
            gles11::TEXTURE_COORD_ARRAY_TYPE => {
                let mut unit: GLenum = 0;
                gl21::GetIntegerv(gl21::CLIENT_ACTIVE_TEXTURE, &mut unit as *mut _ as *mut _);
                if self.state.fixed_point_texture_units.contains(&unit) {
                    *params = gles11::FIXED as GLint;
                    return;
                }
            }
            gles11::VERTEX_ARRAY_TYPE if self.state.pointer_is_fixed_point[3] => {
                *params = gles11::FIXED as GLint;
                return;
            }
            gles11::MAX_PALETTE_MATRICES_OES => {'''
# There is just one integer-query implementation with these arms.
assert s.count(a)==1
s=s.replace(a,b)
p.write_text(s)
