#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-$PWD/dist/Vylmo.app}"
codesign --verify --deep --strict --verbose "$app"
plutil -lint "$app/Contents/Info.plist"
mkdir -p Tests/Results
/usr/bin/python3 - "$app" <<'PY'
import os, sys, json, pathlib, subprocess
P=pathlib.Path
app=P(sys.argv[1])
reports=P("Tests/Results")
exe=app/"Contents/MacOS/PlayerApp"
for target in [exe]+list((app/"Contents/Frameworks").glob("*.dylib")):
    deps=subprocess.check_output(["otool","-L",target],text=True).splitlines()[1:]
    for dep in deps:
        name=dep.strip().split(" (compatibility")[0]
        if name.startswith(("/usr/lib/","/System/Library/")) or name=="@rpath/"+target.name: continue
        path=P(name.replace("@loader_path",str(target.parent)).replace("@executable_path",str(exe.parent)))
        if not path.is_file() or app not in path.resolve().parents:
            raise SystemExit("External dependency: "+name)
failed=False
for mode in ("hardware","software"):
    args=[exe,"--self-test","--media",os.path.abspath("Resources/Avondlicht.mp4")]+([] if mode=="hardware" else ["--software"])
    env={**os.environ,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","DYLD_PRINT_LIBRARIES":"1"}
    try:
        p=subprocess.run(args,env=env,capture_output=True,timeout=30,text=True)
    except subprocess.TimeoutExpired as e:
        print(mode,"timeout",str(e.stderr)[-1000:])
        failed=True
        continue
    (reports/(mode+".log")).write_text(p.stderr)
    try:
        result=json.loads(p.stdout)
    except ValueError:
        print(mode,p.returncode,p.stdout[-400:],p.stderr[-900:])
        failed=True
        continue
    result["homebrewLibrariesLoaded"]=[s for s in p.stderr.splitlines() if "/opt/homebrew/" in s]
    result["bundledMpvLoaded"]=any("/Contents/Frameworks/libmpv." in s for s in p.stderr.splitlines())
    data=json.dumps(result,indent=2,sort_keys=True)
    (reports/(mode+".json")).write_text(data+"\n")
    print(data)
    failed |= (p.returncode!=0 or result["result"]!="PASS" or bool(result["homebrewLibrariesLoaded"]) or not result["bundledMpvLoaded"])
sys.exit(int(failed))
PY
