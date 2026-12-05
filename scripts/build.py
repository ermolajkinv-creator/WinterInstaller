"""Build the native binaries, rootless Debian packages, and both flat Sileo indices."""
import argparse
import bz2
import gzip
import hashlib
import json
import lzma
import os
import plistlib
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = ROOT / "repo"
CLASSIC = ROOT / "classic"
PUBLIC = "https://raw.githubusercontent.com/ermolajkinv-creator/WinterInstaller/winter-glass/"
VERSION = "1.0.0"
MANAGER_VERSION = "1.0.1"
ARCH = "iphoneos-arm64"
FIRMWARE = "firmware (>= 16.0), firmware (<< 17.0)"
PREFIX = "dev.winterglass."
MODULES = []
for line in (ROOT / "modules.tsv").read_text().splitlines():
    if line and not line.startswith("#"):
        slug, name, targets, style, rgb, desc = line.split("|")
        MODULES.append(dict(id=slug, name=name, classes=targets.split(","), style=style, rgb=int(rgb, 16), description=desc))

def run(*args, **kwargs):
    return subprocess.run([str(x) for x in args], check=True, **kwargs)

def plist(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(plistlib.dumps(value))

def native(temp, sources, output, tweak=False):
    sdk = os.environ["IOS_SDK"]
    cc = os.environ.get("IOS_CC", "clang")
    linker = os.environ.get("IOS_LINK_CC", cc)
    parts = []
    for arch in (("arm64", "arm64e") if tweak else ("arm64",)):
        flags = ["-target", arch + "-apple-ios16.0", "-isysroot", sdk]
        objects = []
        for source in sources:
            obj = temp / (source.stem + "-" + arch + ".o")
            run(cc, *flags, "-Os", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
                "-Wno-unused-parameter", "-c", source, "-o", obj)
            objects.append(obj)
        link = ["-framework", "UIKit", "-framework", "Foundation", "-framework", "QuartzCore", "-framework", "CoreGraphics"]
        if tweak:
            link += ["-dynamiclib", "-Wl,-install_name,@rpath/WinterGlass.dylib", os.environ["SUBSTRATE_TBD"],
                     "-Wl,-rpath,/var/jb/Library/Frameworks", "-Wl,-rpath,@loader_path/.jbroot/Library/Frameworks"]
        binary = temp / (output.name + "-" + arch)
        run(linker, *flags, *objects, *link, "-o", binary)
        parts.append(binary)
    if len(parts) == 1:
        shutil.copyfile(parts[0], output)
    else:
        run(os.environ.get("LIPO", "lipo"), "-create", *parts, "-output", output)
    run(os.environ.get("LDID", "ldid"), "-S", output)
    output.chmod(0o755)

def meta(suffix, name, description, section, depends):
    return dict(Package=PREFIX + suffix, Name=name, Version=VERSION, Architecture=ARCH,
                Maintainer="Winter Glass", Author="Winter Glass", Section=section, Depends=depends,
                Description=description, Homepage="https://github.com/ermolajkinv-creator/WinterInstaller/tree/winter-glass")

def control_text(fields):
    return "".join(f"{key}: {value}\n" for key, value in fields.items())

def pack(stage, fields, executables=(), *, source_date_epoch=None):
    path = stage / "DEBIAN/control"
    path.parent.mkdir(exist_ok=True)
    path.write_text(control_text(fields))
    for file in [stage, *stage.rglob("*")]:
        file.chmod(0o755 if file.is_dir() or file.name in executables else 0o644)
    filename = f"pool/{fields['Package']}_{fields['Version']}_{ARCH}.deb"
    dest = REPO / filename
    env = None if source_date_epoch is None else dict(os.environ, SOURCE_DATE_EPOCH=str(source_date_epoch))
    run("dpkg-deb", "--root-owner-group", "-Zxz", "-z6", "--build", stage, dest, stdout=subprocess.DEVNULL, env=env)
    body = dest.read_bytes()
    return dict(fields, Filename=filename, Size=str(len(body)), SHA256=hashlib.sha256(body).hexdigest(),
                MD5sum=hashlib.md5(body).hexdigest())

def icons(temp,bundle):
    import cairosvg

    ns = "{http://schemas.android.com/apk/res/android}"
    artwork = ROOT / "app/Artwork"
    source = ET.parse(artwork / "ic_magisk.xml").getroot()
    svg = ET.Element("svg", xmlns="http://www.w3.org/2000/svg", viewBox="0 0 720 720", width="720", height="720")
    ET.SubElement(svg,"rect",width="720",height="720",fill="#00AF9C")
    for path in source.findall("path"):
        ET.SubElement(svg,"path",fill=path.attrib[ns+"fillColor"],d=path.attrib[ns+"pathData"])
    file = temp / "mark.svg"
    ET.ElementTree(svg).write(file,encoding="utf-8")
    for name, size in [("AppIcon60x60@2x.png",120),("AppIcon60x60@3x.png",180),("Badge.png",42),("Badge@2x.png",84),("Badge@3x.png",126)]:
        cairosvg.svg2png(url=str(file),write_to=str(bundle/name),output_width=size,output_height=size)

def write_index(dest, pages, arch):
    dest.mkdir(exist_ok=True)
    data = "\n".join(control_text(x) for x in sorted(pages,key=lambda d: d["Package"])).encode()
    write_index_data(dest, data, arch)

def write_index_data(dest, data, arch):
    versions = {"Packages":data,"Packages.gz":gzip.compress(data,mtime=0),"Packages.bz2":bz2.compress(data),"Packages.xz":lzma.compress(data)}
    classic = dest == CLASSIC
    label = "Winter Glass Classic" if classic else "Winter Glass"
    head = [f"Origin: {label}", f"Label: {label}", "Suite: stable", "Codename: winter-glass",f"Architectures: {arch}",
            "Components: main", "Description: Winter Glass Sileo repository", "Date: "+format_datetime(datetime.now(timezone.utc),usegmt=True)]
    for name, body in versions.items():
        (dest/name).write_bytes(body)
    for title, algorithm in [("MD5Sum","md5"),("SHA256","sha256"),("SHA512","sha512")]:
        head.append(title+":")
        for name, body in versions.items():
            head.append(f" {hashlib.new(algorithm,body).hexdigest()} {len(body):16d} {name}")
    (dest/"Release").write_text("\n".join(head)+"\n")

def upstream_fields(d):
    known = {"md5sum":"MD5sum","sha1":"SHA1","sha256":"SHA256","sha512":"SHA512","sileodepiction":"SileoDepiction"}
    return {known.get(k,k.title()):v for k,v in d.items()}

def build_tweaks(temp):
    original = []
    stage = temp/"core"; lib = stage/"var/jb/Library/MobileSubstrate/DynamicLibraries"
    lib.mkdir(parents=True)
    native(temp,[ROOT/"native/Glass.m"],lib/"WinterGlass.dylib",tweak=True)
    plist(lib/"WinterGlass.plist",{"Filter":{"Bundles":["com.apple.springboard"]}})
    core=meta("core","Winter Glass Core","Рендерер визуальных модулей Winter Glass для SpringBoard на iOS 16.","System",FIRMWARE+", mobilesubstrate | ellekit")
    original.append(pack(stage,core,["WinterGlass.dylib"]))
    for m in MODULES:
        stage = temp/m["id"]
        plist(stage/("var/jb/Library/WinterGlass/Modules/"+m["id"]+".plist"),m)
        fields=meta(m["id"],m["name"],m["description"],"Tweaks",PREFIX+"core (= "+VERSION+")")
        original.append(pack(stage,fields))
    return original


def build_patch(temp):
    source = ROOT / "packaging/springboardpatch"
    stage = temp / "springboardpatch"
    control = stage / "DEBIAN"
    control.mkdir(parents=True)
    for name in ("preinst", "postinst", "postrm"):
        shutil.copyfile(source / "maintscript", control / name)
    shutil.copyfile(source / "triggers", control / "triggers")
    doc = stage / "var/jb/usr/share/doc/dev.winterglass.springboardpatch"
    doc.mkdir(parents=True)
    shutil.copyfile(source / "README.txt", doc / "README")
    fields = meta("springboardpatch", "SpringBoardPatch",
                  "Управляет загрузкой Winter Glass Core 1.0.0 по наличию визуальных модулей.",
                  "System", FIRMWARE)
    fields["Pre-Depends"] = "dpkg (>= 1.20), dash, coreutils"
    return pack(stage, fields, ("preinst", "postinst", "postrm"), source_date_epoch=0)


def publish_patch(temp):
    # Keep every previously published archive and package stanza byte-for-byte.
    new = build_patch(temp)
    old = (REPO / "Packages").read_text().strip().split("\n\n")
    entries = [p for p in old if f"Package: {new['Package']}" not in p.splitlines()]
    entries.append(control_text(new).rstrip("\n"))
    entries.sort(key=lambda p: next(line[9:] for line in p.splitlines() if line.startswith("Package: ")))
    write_index_data(REPO, ("\n\n".join(entries) + "\n").encode(), ARCH)


def released_tweaks():
    result = []
    expected = {PREFIX + m["id"] for m in MODULES} | {PREFIX + "core"}
    for paragraph in (REPO/"Packages").read_text().split("\n\n"):
        fields = dict(line.split(": ",1) for line in paragraph.splitlines()
                      if not line.startswith((" ","\t")) and ": " in line)
        if fields.get("Package") not in expected:
            continue
        data = (REPO/fields["Filename"]).read_bytes()
        if hashlib.sha256(data).hexdigest() != fields["SHA256"]:
            raise ValueError(f"Released archive changed: {fields['Filename']}")
        result.append(fields)
    if {d["Package"] for d in result} != expected:
        raise ValueError("Missing released tweak packages")
    return result


def build(temp, manager_only=False):
    REPO.mkdir(exist_ok=True); (REPO/"pool").mkdir(exist_ok=True)
    original = released_tweaks() if manager_only else build_tweaks(temp)
    upstream = json.loads((ROOT/"catalog/upstream.json").read_text())
    stage=temp/"magisk"; bundle=stage/"var/jb/Applications/Magisk.app"; bundle.mkdir(parents=True)
    binary="Magisk"
    native(temp,[ROOT/"app/Magisk.m",ROOT/"app/Store.m"],bundle/binary)
    icons(temp,bundle)
    plist(bundle/"Info.plist",dict(CFBundleIdentifier=PREFIX+"magisk",CFBundleName=binary,CFBundleDisplayName=binary,
         CFBundleExecutable=binary,CFBundlePackageType="APPL",CFBundleVersion="2",CFBundleShortVersionString=MANAGER_VERSION,
         CFBundleDevelopmentRegion="ru",CFBundleInfoDictionaryVersion="6.0",LSRequiresIPhoneOS=True,MinimumOSVersion="16.0",
         UIDeviceFamily=[1,2],UILaunchScreen={},CFBundleIcons={"CFBundlePrimaryIcon":{"CFBundleIconFiles":["AppIcon60x60"]}}))
    (stage/"DEBIAN").mkdir()
    for name,action in (("postinst","-p"),("prerm","-u")):
        condition='[ "$1" = configure ] || exit 0' if name=="postinst" else '[ "$1" = remove ] || [ "$1" = deconfigure ] || exit 0'
        (stage/"DEBIAN"/name).write_text("#!/bin/sh\nset -e\n"+condition+"\n/var/jb/usr/bin/uicache "+action+" /var/jb/Applications/Magisk.app\n")
    shutil.copyfile(ROOT/"COPYING",bundle/"COPYING.txt")
    shutil.copyfile(ROOT/"app/Artwork/ORIGIN.md",bundle/"Artwork-Credits.txt")
    manager=meta("magisk","Magisk","Независимый клиент APT для iOS. Каталог, источники, установленные пакеты и планы операций.","Utilities","firmware (>= 16.0), apt, uikittools")
    manager["Version"] = MANAGER_VERSION
    available=[{k.lower():v for k,v in d.items()}|{"source":PUBLIC+"repo/"} for d in [*original, manager]]
    available += [dict(x["fields"],source=x["source"]) for x in upstream if x["fields"]["architecture"]==ARCH]
    keys=("package","name","version","architecture","depends","description","source")
    snapshot=[{k:d.get(k,d["package"] if k=="name" else "") for k in keys} for d in available]
    (bundle/"Catalog.json").write_text(json.dumps(sorted(snapshot,key=lambda d:d["name"].casefold()),ensure_ascii=False))
    (bundle/"Sources.json").write_text(json.dumps((ROOT/"catalog/sources.txt").read_text().splitlines()))
    (bundle/"RootlessSources.json").write_text(json.dumps((ROOT/"catalog/sources-rootless.txt").read_text().splitlines()))
    original.append(pack(stage,manager,["Magisk","postinst","prerm"]))
    original.append(build_patch(temp))
    for arch,dest in [(ARCH,REPO),("iphoneos-arm",CLASSIC)]:
        if manager_only and dest == CLASSIC:
            continue
        records=[upstream_fields(x["fields"]) for x in upstream if x["fields"]["architecture"]==arch]
        write_index(dest,records+(original if arch==ARCH else []),arch)
    print(f"{len(original)} original packages, {len(upstream)} upstream packages, {len(snapshot)} in rootless catalog")

if __name__=="__main__":
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--patch-only", action="store_true", help="publish the standalone loader compatibility package")
    mode.add_argument("--manager-only", action="store_true", help="reuse previously released tweak archives")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="winter-glass-") as tmp:
        if options.patch_only:
            publish_patch(Path(tmp))
        else:
            build(Path(tmp), options.manager_only)
