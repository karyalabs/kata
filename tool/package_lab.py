"""Ship the interactive lab in one response, with an exact script hash."""

import base64
import gzip
import hashlib
import re
import shutil
from html import escape
from pathlib import Path
from string import Template

_QUOTED_CSS = r"'(?:\\.|[^'])*'|\"(?:\\.|[^\"])*\""


def _minify_css(text: str) -> str:
    def replace(match: re.Match[str]) -> str:
        token = match.group(0)
        if token[0] in ("'", '"'):
            return token
        return "" if token.startswith("/*") else " "

    collapsed = re.sub(rf"{_QUOTED_CSS}|/\*.*?\*/|\s+", replace, text, flags=re.S)
    parts = re.split(rf"({_QUOTED_CSS})", collapsed)
    for i in range(0, len(parts), 2):
        parts[i] = re.sub(r"\s*([{}:;,>+~])\s*", r"\1", parts[i]).replace(";}", "}")
    return "".join(parts).strip()


def _minify_html(text: str) -> str:
    parts = re.split(
        r"(<pre\b.*?</pre>|<script\b.*?</script>|<style\b.*?</style>)",
        text,
        flags=re.S | re.I,
    )
    for i in range(0, len(parts), 2):
        chunk = re.sub(r"<!--.*?-->", "", parts[i], flags=re.S)
        chunk = re.sub(r">\s+<", "><", chunk)
        parts[i] = re.sub(r"\s{2,}", " ", chunk).strip()
    return "".join(parts)

source = Path("example/browser")
site = Path("build/site")
app = site / "kata/app"
app.mkdir(parents=True, exist_ok=True)

script = Path("build/lab.js").read_text()
if "</script" in script.lower():
    raise ValueError("Cannot embed a script containing an HTML closing tag")

# Use the page's current text color for the monochrome mark.
logo = Path("docs/brand/unit-logo-ink.svg").read_text().replace(' color="#171717"', "")
page = (source / "index.html").read_text()

# These examples are also compiled and executed by the lab tests.
details = Template((source / "details.html").read_text())
results = Template((source / "results.html").read_text())
inspector = Template((source / "inspector.html").read_text())
for name, host in [
    ("list", "main"),
    ("picker", "project_picker"),
    ("commands", "command_palette"),
    ("tags", "tag_picker"),
]:
    snippet = (source / "snippets" / f"{name}.dart").read_text()
    panel = details.substitute(id=name, code=escape(snippet), file=host)
    page = page.replace(f"<!-- SOURCE {name} -->", panel)
    if name == "list":
        continue

    fields = results.substitute(
        id=name,
        # Chrome excludes the background section heading while the dialog is modal.
        label_id="dialog-title" if name == "commands" else f"{name}-title",
        multiple="true" if name == "tags" else "false",
        placeholder="Search commands" if name == "commands" else "Search projects",
    )
    page = page.replace(f"<!-- RESULTS {name} -->", fields)
    page = page.replace(f"<!-- INSPECT {name} -->", inspector.substitute(id=name))

page = page.replace("<!-- LOGO -->", _minify_html(logo))
page = page.replace("/* LAB_CSS */", _minify_css((source / "lab.css").read_text()))
page = _minify_html(page)
page = page.replace("/* LAB_JS */", script)

size = len(gzip.compress(page.encode()))
print(f"Lab HTML including styles and Dart code: {size:,} bytes gzipped")
# Typed intents (RFC 0008) cost about 0.5 KiB over the old 50 KiB budget.
if size > 52 * 1024:
    raise ValueError("The default lab exceeds its 52 KiB compressed startup budget")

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
