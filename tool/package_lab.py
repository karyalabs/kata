"""Ship the interactive lab in one response, with an exact script hash."""

import base64
import gzip
import hashlib
import shutil
from pathlib import Path

source = Path("example/browser")
site = Path("build/site")
app = site / "kata/app"

script = Path("build/lab.js").read_text()
if "</script" in script.lower():
    raise ValueError("Cannot embed a script containing an HTML closing tag")

# Use the page's current text color for the monochrome mark.
logo = Path("docs/brand/unit-logo-ink.svg").read_text().replace(' color="#171717"', "")
page = (source / "index.html").read_text()
page = page.replace("<!-- LOGO -->", logo)
page = page.replace("/* LAB_CSS */", (source / "lab.css").read_text())
page = page.replace("/* LAB_JS */", script)

size = len(gzip.compress(page.encode()))
print(f"Lab HTML including styles and Dart code: {size:,} bytes gzipped")
if size > 50 * 1024:
    raise ValueError("The default lab exceeds its 50 KiB compressed startup budget")

digest = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
headers = Path("tool/lab-headers").read_text().replace("LAB_DIGEST", digest)
(site / "_headers").write_text(headers)
(app / "index.html").write_text(page)

for asset in [
    "example/assets/Geist.ttf",
    "example/assets/OFL.txt",
    "example/web/favicon.png",
    "docs/brand/social.png",
]:
    shutil.copy(asset, app)
