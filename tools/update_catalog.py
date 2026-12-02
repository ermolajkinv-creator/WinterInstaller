"""Refresh the initial catalog using public, anonymous GitHub release information."""
import json
import re
from pathlib import Path
from urllib.request import Request, urlopen

PUBLIC_REPO = "PhoneCaseSimulator"
URL = f"https://api.github.com/repos/ermolajkinv-creator/{PUBLIC_REPO}/releases?per_page=100"
ASSETS = Path(__file__).resolve().parents[1] / "app/src/main/assets"
NAMES = {"PhoneCaseSimulator-Classic.apk": "Phone Case Simulator", "Signal": "Сигнал"}


def main():
    request = Request(URL, headers={"Accept": "application/vnd.github+json"})
    with urlopen(request, timeout=30) as response:
        releases = json.load(response)
    latest = {}
    for release in sorted(releases, key=lambda r: r["published_at"] or "", reverse=True):
        if release["draft"]:
            continue
        for asset in release["assets"]:
            name = asset["name"]
            title = NAMES.get(name)
            if re.fullmatch(r"PhoneCaseSimulator-Classic(?:-[0-9.]+)?\.apk", name):
                title = "Phone Case Simulator"
            if re.fullmatch(r"Signal-(?:Winter-)?[0-9.]+(?:-preview)?\.apk", name):
                title = NAMES["Signal"]
            digest = asset.get("digest") or ""
            if not title or title in latest or not re.fullmatch(r"sha256:[a-f0-9]{64}", digest):
                continue
            latest[title] = dict(key=title, title=title, repo=PUBLIC_REPO, tag=release["tag_name"],
                                 file=name, size=asset["size"], sha=digest[7:], id=asset["id"],
                                 date=release["published_at"])
            label=(asset.get("label") or "").split("|")
            if len(label)==5 and label[0]=="winter-apk" and label[2].isdecimal():
                latest[title].update(packageId=label[1], versionCode=int(label[2]), versionName=label[3])
    if set(latest) != set(NAMES.values()):
        raise RuntimeError("The public release feed is missing an expected application")
    (ASSETS / "catalog.json").write_text(json.dumps(list(latest.values()), indent=2, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
