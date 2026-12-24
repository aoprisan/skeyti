"""Takes the files out of the tutorials, and checks every link in the documentation.

usage: check.py DIRECTORY

A code block after `<!-- file: NAME -->` is written to DIRECTORY/NAME. Exits 1 when a link in README.md or
docs/ leads nowhere.
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
out = pathlib.Path(sys.argv[1])
pages = [root / "README.md", *sorted((root / "docs").rglob("*.md"))]


def anchors(page):
    """What GitHub makes of the headings."""
    text = re.sub(r"```.*?```", "", page.read_text(), flags=re.S)
    found = re.findall(r"^#+ (.*)$", text, re.M)
    return {re.sub(r"[^\w\- ]", "", h.lower()).replace(" ", "-") for h in found}


broken = 0
for page in pages:
    text = page.read_text()
    for name, body in re.findall(r"<!-- file: (\S+) -->\n```\w*\n(.*?)```", text, re.S):
        (out / name).write_text(body)
    for link in re.findall(r"\]\(([^)\s]+)\)", re.sub(r"```.*?```", "", text, flags=re.S)):
        if re.match(r"\w+:", link):
            continue
        path, _, anchor = link.partition("#")
        target = (page.parent / path).resolve() if path else page
        if not target.exists() or (anchor and anchor not in anchors(target)):
            print(f"{page.relative_to(root)}: broken link {link}", file=sys.stderr)
            broken = 1
sys.exit(broken)
