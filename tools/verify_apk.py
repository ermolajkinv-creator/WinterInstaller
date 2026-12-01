"""Verify the asset boundary of a public installer build."""
import argparse
import json
from pathlib import Path
from zipfile import ZipFile


def verify(apk: Path):
    with ZipFile(apk) as package:
        members = package.namelist()
        assets = [name for name in members if name.startswith("assets/")]
        if assets != ["assets/catalog.json"]:
            raise ValueError(f"Unexpected packaged assets: {assets}")
        blocked = (".geode", ".bundle", ".apk", ".ipa", ".zip", ".so", ".dll", ".p12", ".keystore")
        if any(name.lower().endswith(blocked) for name in members):
            raise ValueError("Unexpected binary payload in the APK")
        catalog = json.loads(package.read(assets[0]))
        if not catalog or any(entry["repo"] != "PhoneCaseSimulator" or
                              not entry["file"].endswith(".apk") for entry in catalog):
            raise ValueError("The initial catalog may contain public game releases only")
        if {entry["key"] for entry in catalog} != {"Phone Case Simulator", "Сигнал"}:
            raise ValueError("Unexpected initial catalog")
    print("Public catalog and APK contents verified")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    verify(parser.parse_args().apk)
