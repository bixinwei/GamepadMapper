"""Wire LegacyHLE's stick handling into the pinned iOS controller adapter."""

from pathlib import Path
import shutil


def apply(root: Path, edit) -> None:
    shutil.copy2(Path(__file__).with_name("legacy_sticks.rs"), root / "src")
    edit("src/lib.rs", "mod ds_ios_controller;",
         "mod ds_ios_controller;\n#[cfg(any(target_os = \"ios\", test))]\nmod legacy_sticks;")

    controller = "src/ds_ios_controller.rs"
    edit(controller, "use crate::ds_mobile_nav::{Action, Navigation};",
         "use crate::ds_mobile_nav::{Action, Navigation};\nuse crate::legacy_sticks::{radial_stick, Look};")
    edit(controller, "        self.input.direction(left);",
         "        self.input.direction(radial_stick(left.0, left.1, 0.14, 0.78));")
    path = root / controller
    source = path.read_text()
    start = source.index("#[derive(Clone, Copy, Debug, PartialEq)]\npub enum LookEvent")
    end = source.index("#[cfg(test)]\nmod tests", start)
    source = source[:start] + source[end:]
    # Camera tests live with the new implementation. Keep upstream button tests.
    start = source.index("    #[test]\n    fn camera_accumulates_and_cancels_without_a_tap()")
    end = source.index("\n    }", start) + len("\n    }")
    path.write_text(source[:start] + source[end:])

    adapter = "src/window/ios_gamepad.rs"
    edit(adapter, "use crate::ds_ios_controller::{Button, LookEvent};",
         "use crate::ds_ios_controller::Button;\nuse crate::legacy_sticks::{radial_stick, LookEvent};")
    edit(adapter, """        let axis = |which| {
            let value = (f32::from(controller.axis(which)) / 32767.).clamp(-1., 1.);
            value.signum() * ((value.abs() - 0.14).max(0.) / 0.86)
        };
        let left = (axis(Axis::LeftX), axis(Axis::LeftY));
        let right = (axis(Axis::RightX), axis(Axis::RightY));""", """        let axis = |which| (f32::from(controller.axis(which)) / 32767.).clamp(-1., 1.);
        let left = (axis(Axis::LeftX), axis(Axis::LeftY));
        let right = (axis(Axis::RightX), axis(Axis::RightY));""")
    edit(adapter, "crate::ds_ios_iap::stick(left.0, left.1);",
         """let menu_axis = |v: f32| v.signum() * ((v.abs() - 0.14).max(0.0) / 0.86);
            crate::ds_ios_iap::stick(menu_axis(left.0), menu_axis(left.1));""")
    edit(controller, "        self.menu.sample(left.0, left.1);",
         """        let menu_axis = |v: f32| v.signum() * ((v.abs() - 0.14).max(0.0) / 0.86);
        self.menu.sample(menu_axis(left.0), menu_axis(left.1));""")
    edit(adapter, "            self.ios_controller.look.advance(right, elapsed)",
         """            let camera = radial_stick(right.0, right.1, 0.14, 0.65);
            self.ios_controller.look.advance(camera, elapsed)""")
    edit(adapter, "self.ios_controller.look.cancel().into_iter().collect()", "self.ios_controller.look.cancel()")
    edit(adapter, "        for motion in motions {", "        if let Some(motion) = motion {")
    edit(adapter, "        let motions = if gameplay", "        let motion = if gameplay")
    edit(adapter, """        if viewport.2 == 0 || viewport.3 == 0 {
            return;
        }""", """        if viewport.2 == 0 || viewport.3 == 0 {
            self.ios_controller.look.cancel();
            let point = self.ios_pad_look_point.take();
            self.cancel_ios_finger(FingerId::IosPadLook, point);
            return;
        }""")
