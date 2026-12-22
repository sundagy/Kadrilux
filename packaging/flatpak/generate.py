"""Generate offline Cargo inputs and a local or pinned standalone Flatpak manifest."""
from pathlib import Path
import argparse
import json
import re
import tomllib

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("dest", type=Path)
parser.add_argument("--commit", help="full commit ID of the public release")
args = parser.parse_args()
args.dest.mkdir(parents=True, exist_ok=True)
if args.commit:
    if not re.fullmatch(r'[0-9a-f]{40}',args.commit):
        parser.error('expected a full SHA-1 Git commit ID')
    upstream = {"type":"git","url":"https://github.com/sundagy/Kadrilux.git","commit":args.commit}
else:
    upstream = {"type":"dir","path":str(root),"skip":[".git","target","build",".flatpak-builder"]}
sources = []
for crate in tomllib.loads((root / "Cargo.lock").read_text())["package"]:
    if "source" not in crate:
        continue
    if crate["source"] != "registry+https://github.com/rust-lang/crates.io-index":
        raise ValueError(f'Unsupported Cargo source for {crate["name"]}')
    name = crate["name"]
    base = name + "-" + crate["version"]
    dest = "vendor/" + base
    sources += [
        {"type":"archive","archive-type":"tar-gzip",
         "url":f"https://static.crates.io/crates/{name}/{base}.crate",
         "sha256":crate["checksum"],"dest":dest},
        {"type":"inline","dest":dest,"dest-filename":".cargo-checksum.json",
         "contents":json.dumps({"package":crate["checksum"],"files":{}})}
    ]
sources.append({"type":"inline","dest":".cargo","dest-filename":"config.toml",
    "contents":'[source.crates-io]\nreplace-with = "vendored"\n[source.vendored]\ndirectory = "vendor"\n'})
manifest = {
    "id":"io.github.sundagy.Kadrilux",
    "runtime":"org.kde.Platform", "runtime-version":"6.11", "sdk":"org.kde.Sdk",
    "sdk-extensions":["org.freedesktop.Sdk.Extension.rust-stable"],
    "command":"kadrilux",
    "finish-args":["--share=ipc","--socket=wayland","--socket=fallback-x11",
                   "--device=dri","--filesystem=xdg-pictures"],
    "cleanup":["/include","/lib/cmake","/lib/pkgconfig","/share/man","*.a"],
    "modules":[
        {"name":"exiv2","buildsystem":"cmake-ninja","builddir":True,
         "config-opts":["-DCMAKE_BUILD_TYPE=Release","-DBUILD_SHARED_LIBS=ON",
            "-DCMAKE_INSTALL_LIBDIR=lib",
            "-DEXIV2_ENABLE_INIH=OFF","-DEXIV2_BUILD_EXIV2_COMMAND=OFF",
            "-DEXIV2_BUILD_SAMPLES=OFF","-DEXIV2_ENABLE_WEBREADY=OFF",
            "-DEXIV2_ENABLE_BROTLI=OFF","-DEXIV2_ENABLE_NLS=OFF"],
         "post-install":[
            "install -Dm644 /run/build/exiv2/{0} -t /app/share/licenses/io.github.sundagy.Kadrilux/exiv2".format(name)
            for name in ("COPYING", "LICENSE.txt")],
         "sources":[{"type":"archive",
            "url":"https://github.com/Exiv2/exiv2/archive/refs/tags/v0.28.9.tar.gz",
            "sha256":"700b76b97695b2fab4ef8c79619c68ae57d09e0c130724791cafbd39e0eb4aef"}]},
        {"name":"kadrilux","buildsystem":"cmake-ninja","builddir":True,
         "config-opts":["-DCMAKE_BUILD_TYPE=Release"],
         "build-options":{"append-path":"/usr/lib/sdk/rust-stable/bin",
             "env":{"CARGO_NET_OFFLINE":"true","CARGO_HOME":"/run/build/kadrilux/cargo-home"}},
         "sources":[upstream,"cargo-sources.json"]}
    ]
}
for name,value in [('cargo-sources',sources),(manifest['id'],manifest)]:
    (args.dest/(name+'.json')).write_text(json.dumps(value,indent=2)+'\n')
