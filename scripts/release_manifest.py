"""Create an HTTPS-feed manifest from versioned packages in one folder. Never uploads."""
from pathlib import Path
import argparse, hashlib, json, re
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("--notes", default="")
parser.add_argument("--base-url", default="", help="HTTPS release directory for absolute download URLs")
parser.add_argument("--out", type=Path,default=Path("dist/update.json"))
extensions={"macos":{".pkg",".dmg",".zip"},"windows":{".zip",".exe",".msi"},"android":{".apk"}}
for os in extensions:
    parser.add_argument("--"+os,type=Path)
args=parser.parse_args()
if args.base_url:
    from urllib.parse import urlsplit
    base=urlsplit(args.base_url)
    if base.scheme!="https" or not base.hostname or base.username or base.password or base.query or base.fragment:
        parser.error("Specify the public HTTPS release directory")
    args.base_url=args.base_url.rstrip("/")+"/"
root=Path(__file__).resolve().parent.parent
version,build=re.search(r"(?m)^version:\s+([\w.-]+)\+(\d+)",(root/"pubspec.yaml").read_text()).groups()
dart=(root/"lib/data/services/update_service.dart").read_text()
for name,value in [("version",repr(version)),("build",build)]:
    if not re.search(r"const "+name+r"\s*=\s*"+re.escape(value)+";",dart):
        parser.error("Synchronize pubspec.yaml and UpdateService before building.")
result={"app":"target-note-v2"}
for os,allowed in extensions.items():
    path=getattr(args,os)
    if not path: continue
    if path.suffix not in allowed or not path.is_file() or path.parent.resolve()!=args.out.parent.resolve():
        parser.error("Specify an existing "+os+" package beside the output manifest")
    digest=hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda:f.read(1024*1024),b""):
            digest.update(block)
    from urllib.parse import quote
    # Android hotfixes can use a later build number than desktop.
    versioned=re.fullmatch(r"Target-Note-"+re.escape(version)+r"-(\d+)-.+",path.name)
    package_build=int(versioned[1]) if versioned else int(build)
    if not 0<package_build<=int(build):
        parser.error("Invalid platform build in "+path.name)
    result[os]=dict(build=package_build,version=version,sha256=digest.hexdigest(),url=args.base_url+quote(path.name),notes=args.notes)
if len(result)<2: parser.error("Specify at least one package")
args.out.write_text(json.dumps(result,ensure_ascii=False,indent=2)+"\n")
print(args.out)
