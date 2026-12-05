"""Verify a complete Winter Glass release without an iPhone."""
import bz2
import gzip
import hashlib
import json
import lzma
import plistlib
import struct
import subprocess
import tarfile
from io import BytesIO
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def index(text):
    rows=[]
    for block in text.strip().split("\n\n"):
        row={}
        for line in block.splitlines():
            if line.startswith((" ","\t")):continue
            k,v=line.split(": ",1)
            assert k.lower() not in row,k
            row[k.lower()]=v
        rows.append(row)
    return rows

packages={}
for directory,arch in [("repo","iphoneos-arm64"),("classic","iphoneos-arm")]:
    repo=ROOT/directory
    body=(repo/"Packages").read_bytes()
    for ext,unpack in [("bz2",bz2.decompress),("xz",lzma.decompress),("gz",gzip.decompress)]:
        assert unpack((repo/("Packages."+ext)).read_bytes())==body
    checks=(repo/"Release").read_text().split("SHA256:\n")[1].split("SHA512:")[0].strip().splitlines()
    for line in checks:
        digest,size,name=line.split()
        artifact=(repo/name).read_bytes()
        assert len(artifact)==int(size) and hashlib.sha256(artifact).hexdigest()==digest
    for d in index(body.decode()):
        identifier=d["package"]
        assert identifier not in packages,identifier
        assert d["architecture"]==arch
        packages[identifier]=d
        if not identifier.startswith("dev.winterglass."):
            assert d["filename"].startswith("https://") and len(d["sha256"])==64
            continue
        path=repo/d["filename"]
        assert path.stat().st_size==int(d["size"]) and hashlib.sha256(path.read_bytes()).hexdigest()==d["sha256"]
        control=subprocess.check_output(["dpkg-deb","-f",path,"Package","Version","Architecture"],text=True)
        for key in ["package","version","architecture"]:assert d[key] in control
        tar=tarfile.open(fileobj=BytesIO(subprocess.check_output(["dpkg-deb","--fsys-tarfile",path])))
        members={m.name.removeprefix("./"):m for m in tar.getmembers() if m.isfile()}
        assert all(n.startswith("var/jb/") for n in members)
        def file(name):return tar.extractfile(members[name]).read()
        if identifier=="dev.winterglass.magisk":
            app="var/jb/Applications/Magisk.app/"
            info=plistlib.loads(file(app+"Info.plist"))
            assert info["CFBundleIdentifier"]==identifier and file(app+"Magisk")[:4]==b"\xcf\xfa\xed\xfe"
            assert members[app+"Magisk"].mode & 0o111
            for scale,px in [(2,120),(3,180)]:
                png=file(app+f"AppIcon60x60@{scale}x.png");assert struct.unpack(">II",png[16:24])==(px,px)
            assert d["version"] == info["CFBundleShortVersionString"]
            full_sources = json.loads(file(app+"Sources.json"))
            rootless_sources = json.loads(file(app+"RootlessSources.json"))
            assert full_sources == (ROOT/"catalog/sources.txt").read_text().splitlines()
            assert rootless_sources == (ROOT/"catalog/sources-rootless.txt").read_text().splitlines()
            assert rootless_sources == sorted(set(rootless_sources))
            assert set(rootless_sources) < set(full_sources)
            catalog=json.loads(file(app+"Catalog.json"))
            embedded={x["package"] for x in catalog}
            assert all(x["architecture"]=="iphoneos-arm64" for x in catalog)
        elif identifier=="dev.winterglass.springboardpatch":
            assert "dev.winterglass.core" not in d["depends"]
            assert set(members) == {"var/jb/usr/share/doc/dev.winterglass.springboardpatch/README"}
            ctl = tarfile.open(fileobj=BytesIO(subprocess.check_output(["dpkg-deb","--ctrl-tarfile",path])))
            names = {m.name.removeprefix("./"):m for m in ctl.getmembers()}
            for script in ("preinst","postinst","postrm"):
                assert names[script].mode & 0o111
            triggers = ctl.extractfile(names["triggers"]).read()
            assert b"interest-noawait /var/jb/Library/WinterGlass/Modules\n" in triggers
        elif identifier=="dev.winterglass.core":
            base="var/jb/Library/MobileSubstrate/DynamicLibraries/WinterGlass"
            assert plistlib.loads(file(base+".plist"))=={"Filter":{"Bundles":["com.apple.springboard"]}}
            binary=file(base+".dylib")
            magic,count=struct.unpack_from(">II",binary)
            assert magic==0xcafebabe and count==2
            assert {struct.unpack_from(">I",binary,12+i*20)[0] & 0xffffff for i in range(count)}=={0,2}
        else:
            assert len(members)==1 and "dev.winterglass.core (= 1.0.0)" in d["depends"]
            (name,)=members.keys();m=plistlib.loads(file(name))
            assert name=="var/jb/Library/WinterGlass/Modules/"+m["id"]+".plist"
            assert identifier.endswith("."+m["id"]) and m["name"]==d["name"] and m["classes"]
assert len(packages)==1003 and len(embedded)==len(set(embedded))
rootless = {p for p,d in packages.items() if d["architecture"]=="iphoneos-arm64"}
assert embedded == rootless - {"dev.winterglass.springboardpatch"}
source_list=(ROOT/"catalog/sources.txt").read_text().splitlines()
assert len(set(source_list))==len(source_list)
for x in json.loads((ROOT/"catalog/upstream.json").read_text()):
    d=packages[x["fields"]["package"]]
    assert d["sha256"]==x["fields"]["sha256"] and d["filename"]==x["url"] and x["source"] in source_list
print(f"{len(packages)} unique indexed packages, {len(rootless)} rootless, {len(source_list)} upstream sources. Archives and metadata OK.")
