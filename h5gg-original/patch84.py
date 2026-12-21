"""Keep the proven 8.2 engine/UI with a new version and no saved pointer tracker."""
from pathlib import Path
import sys
root = Path(sys.argv[1])
p = root / "version.h"
s = p.read_text()
assert "H5GG_VERSION 8.2" in s
p.write_text(s.replace("H5GG_VERSION 8.2", "H5GG_VERSION 8.4", 1))
p = root / "h5gg.h"
s = p.read_text()
p.write_text(s.replace("[H5GG-LC 8.2]", "[H5GG-LC 8.4]"))
# Explicitly mark H5GG UI roots for the GamepadMapper 1.2 repair exclusion.
p = root / "Tweak.mm"
s = p.read_text()
for anchor, marker in (
    ('FloatMenu* floatH5 = [[FloatMenu alloc] initWithFrame:MenuRect];', 'floatH5.accessibilityIdentifier = @"org.h5gg.livecontainer.overlay.menu";'),
    ('floatBtn = [[FloatButton alloc] init];', 'floatBtn.accessibilityIdentifier = @"org.h5gg.livecontainer.overlay.button";'),
):
    assert anchor in s, anchor
    s = s.replace(anchor, anchor + "\n    " + marker, 1)
p.write_text(s)
# The native modal uses the game root controller rather than the webview.
modal = root / "ModalShow.h"
if modal.exists():
    s = modal.read_text()
    anchor = "[window.rootViewController presentViewController:alert() animated:YES completion:nil];"
    assert anchor in s
    modal.write_text(s.replace(anchor, 'UIViewController* h5ggDialog = alert();\n        h5ggDialog.view.accessibilityIdentifier = @"org.h5gg.livecontainer.overlay.modal";\n        [window.rootViewController presentViewController:h5ggDialog animated:YES completion:nil];', 1))
# Build-time regression: no tracker interface, bootstrap, or user interface.
markers = ("LCPointer.h", "LCSavedItems.h", "LCSharedTracker", "trackLearn", "trackVerify", "trackList", "trackEdit", "trackCommand", 'id="saved_items"', "自动修改")
for name in ("h5gg.h", "Tweak.mm", "Index.html", "Index-en.html"):
    text = (root / name).read_text()
    for marker in markers:
        assert marker not in text, (name, marker)
print("PASS: removed v8.3 pointer tracker API, startup and UI; version 8.4")
