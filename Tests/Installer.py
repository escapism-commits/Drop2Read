from pathlib import Path
import sys
from ds_store import DSStore
from mac_alias import Alias

root = Path(sys.argv[1])
app, = root.glob("*.app")
assert (root / "Applications").readlink() == Path("/Applications")
assert (root / ".VolumeIcon.icns").read_bytes() == (app / "Contents/Resources/AppIcon.icns").read_bytes()
assert (root / ".background/Matcha.tiff").stat().st_size > 0
with DSStore.open(str(root / ".DS_Store"), "r") as store:
    options = store["."]["icvp"]
    assert options["backgroundType"] == 2 and not options["showIconPreview"]
    alias = Alias.from_bytes(options["backgroundImageAlias"])
    assert alias.target.posix_path == "/.background/Matcha.tiff", "Background points outside the DMG"
    assert alias.volume.posix_path == "/Volumes/" + alias.volume.name
    assert alias.target.cnid == (root / ".background/Matcha.tiff").stat().st_ino
    assert alias.target.cnid_path == ((root / ".background").stat().st_ino,)
    # Finder can discard the entire icon view if its settings are incomplete.
    assert options["iconSize"] == 112.0 and options["axTextSize"] == options["textSize"]
    assert options["scrollPositionX"] == options["scrollPositionY"] == 0.0
    assert all(options["backgroundColor" + c] == 1.0 for c in ("Red", "Green", "Blue"))
    assert options["arrangeBy"] == "none" and options["labelOnBottom"]
    assert store[app.name]["Iloc"] == (148, 208)
    assert store["Applications"]["Iloc"] == (492, 208)
print("PASS Finder installer layout")
