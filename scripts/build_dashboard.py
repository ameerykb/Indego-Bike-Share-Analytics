"""
Build the standalone dashboard page.

Takes dashboard/template.html, drops the contents of dashboard/data.json into
it, and writes dashboard/index.html. Inlining the data means the page is a
single file that opens from disk with no server and no network.

Usage:
    python scripts/build_dashboard.py
"""

import json
import os

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DASH = os.path.join(HERE, "dashboard")

with open(os.path.join(DASH, "template.html")) as f:
    template = f.read()

with open(os.path.join(DASH, "data.json")) as f:
    data = json.load(f)

html = template.replace("__DATA__", json.dumps(data, separators=(",", ":")))

out = os.path.join(DASH, "index.html")
with open(out, "w") as f:
    f.write(html)

print(f"wrote {out}  ({os.path.getsize(out) / 1024:.0f} KB)")
