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
# Build-time regression: no tracker interface, bootstrap, or user interface.
markers = ("LCPointer.h", "LCSavedItems.h", "LCSharedTracker", "trackLearn", "trackVerify", "trackList", "trackEdit", "trackCommand", 'id="saved_items"', "自动修改")
for name in ("h5gg.h", "Tweak.mm", "Index.html", "Index-en.html"):
    text = (root / name).read_text()
    for marker in markers:
        assert marker not in text, (name, marker)
print("PASS: removed v8.3 pointer tracker API, startup and UI; version 8.4")
