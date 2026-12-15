"""Write Finder metadata to the mounted staging volume only."""
from pathlib import Path
import sys
from ds_store import DSStore
from mac_alias import Alias

volume = Path(sys.argv[1])
app = next(volume.glob("*.app"))
background = volume / ".background" / "Matcha.tiff"
with DSStore.open(str(volume / ".DS_Store"), "w+") as db:
    db["."]["vSrn"] = ("long", 1)
    db["."]["icvl"] = ("type", b"icnv")
    db["."]["bwsp"] = dict(ShowStatusBar=False, ShowToolbar=False, ShowSidebar=False,
                           ShowTabView=False, ShowPathbar=False, ShowPreviewPane=False,
                           WindowBounds="{{180, 160}, {640, 384}}", ContainerShowSidebar=False)
    db["."]["icvp"] = dict(viewOptionsVersion=1, backgroundType=2,
                           backgroundImageAlias=Alias.for_file(str(background)).to_bytes(),
                           gridOffsetX=0.0, gridOffsetY=0.0, gridSpacing=100.0,
                           arrangeBy="none", showIconPreview=True, showItemInfo=False,
                           labelOnBottom=True, textSize=13.0, iconSize=100.0)
    db[app.name]["Iloc"] = (165, 196)
    db["Applications"]["Iloc"] = (475, 196)
