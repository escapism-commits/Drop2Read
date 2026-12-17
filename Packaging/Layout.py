"""Write Finder metadata to the mounted staging volume only."""
from pathlib import Path
import sys
from ds_store import DSStore
from mac_alias import Alias

# mac_alias compares the path with statfs's canonical mount point (/private/var).
volume = Path(sys.argv[1]).resolve(strict=True)
app = next(volume.glob("*.app"))
background = volume / ".background" / "Matcha.tiff"
alias = Alias.for_file(str(background))
# The staging directory disappears when the image is detached.
alias.volume.posix_path = b"/Volumes/" + alias.volume.name
with DSStore.open(str(volume / ".DS_Store"), "w+") as db:
    db["."]["vSrn"] = ("long", 1)
    db["."]["vstl"] = ("type", b"icnv")
    db["."]["bwsp"] = dict(ShowStatusBar=False, ShowToolbar=False, ShowSidebar=False,
                           ShowTabView=False, ShowPathbar=False, ShowPreviewPane=False,
                           WindowBounds="{{180, 160}, {640, 384}}", ContainerShowSidebar=False)
    db["."]["icvp"] = dict(viewOptionsVersion=1, backgroundType=2,
                           backgroundImageAlias=alias.to_bytes(),
                           backgroundColorRed=1.0, backgroundColorGreen=1.0, backgroundColorBlue=1.0,
                           scrollPositionX=0.0, scrollPositionY=0.0, axTextSize=13.0,
                           gridOffsetX=0.0, gridOffsetY=0.0, gridSpacing=100.0,
                           arrangeBy="none", showIconPreview=False, showItemInfo=False,
                           labelOnBottom=True, textSize=13.0, iconSize=112.0)
    db[app.name]["Iloc"] = (148, 208)
    db["Applications"]["Iloc"] = (492, 208)
