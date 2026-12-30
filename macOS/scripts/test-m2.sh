#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/Vylmo.app"
codesign --verify --deep --strict --verbose "$app"
for clip in HDR10.mkv HDR10.mp4 AV1.mkv; do
  if [[ ! -s "Tests/Media/$clip" ]]; then ./scripts/media.sh; break; fi
done
mkdir -p Tests/Results
/usr/bin/python3 - "$app" "$@" <<'PY'
import os,sys,json,subprocess,pathlib
P=pathlib.Path
exe=P(sys.argv[1])/"Contents/MacOS/PlayerApp"
results=P("Tests/Results")
failed=False
cases={"hdr-mkv":["HDR10.mkv"],"hdr-mp4":["HDR10.mp4"],"sdr-map":["HDR10.mp4","--sdr"],"av1":["AV1.mkv"]}
for name in sys.argv[2:] or cases:
    clip,*flags=cases[name]
    args=[exe,"--self-test","--media",os.path.abspath("Tests/Media/"+clip)]+flags
    try:
        p=subprocess.run(args,capture_output=True,text=True,timeout=18)
        (results/(name+".log")).write_text(p.stderr)
        result=json.loads(p.stdout)
        if name.startswith("hdr-") and result.get("result")=="PASS" and result.get("edrLimit",0)<=1:
            result["result"]="INCOMPLETE: no active EDR headroom"
        if name=="sdr-map" and result.get("edrLimit")!=1:
            result["result"]="FAIL: expected SDR tone mapping"
        if not result.get("visibleAtFirstPoll"):
            result["result"]="FAIL: no visible window"
        if result.get("timingSeconds",{}).get("view",999)>5:
            result["launchWarning"]="Window took over five seconds"
            failed=True
        print(name, result["result"],result.get("hwdec-current"), result.get("output"),
              result.get("patches"),result.get("initialDrops"),flush=True)
        (results/(name+".json")).write_text(json.dumps(result,indent=2,sort_keys=True)+"\n")
        failed |= p.returncode!=0 or result["result"]!="PASS"
    except subprocess.TimeoutExpired as e:
        (results/(name+".json")).write_text(json.dumps({"result":"FAIL timeout"}))
        print(name,"timeout",str(e.stderr)[-600:],flush=True); failed=True
    except ValueError:
        (results/(name+".json")).write_text(json.dumps({"result":"FAIL missing metrics"}))
        print(name,p.returncode,p.stdout[-500:],p.stderr[-1000:]); failed=True
sys.exit(int(failed))
PY
