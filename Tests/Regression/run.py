#!/usr/bin/env python3
"""Headless regression checks for PrismRec on Apple Silicon. Never launch the app."""
import argparse, json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path
here = Path(__file__).resolve().parent
cli = argparse.ArgumentParser()
cli.add_argument('project', type=Path, nargs='?', default=here.parents[1], help='PrismRec source folder')
cli.add_argument('--artifacts', type=Path, help='new subdirectory for the temporary build and synthetic samples')
cli.add_argument('--build-only', action='store_true')
args = cli.parse_args()
src = args.project.resolve() / 'Sources/PrismRec'
if not (src / 'Engine/RecordEngine.swift').is_file():
    raise SystemExit('Expected Sources/PrismRec/Engine/RecordEngine.swift')
if args.artifacts:
    dest = args.artifacts.resolve()
    if args.project.resolve() in (dest, *dest.parents):
        raise SystemExit("Use a fresh artifacts directory outside the source tree")
    dest.mkdir(parents=True, exist_ok=False)
else:
    temporary = tempfile.TemporaryDirectory(prefix='PrismRecTests-')
    dest = Path(temporary.name)
print('Artifacts:',dest,flush=True)
sources = src
sdk = Path(subprocess.check_output(['bash', str(args.project.resolve()/'Scripts/sdk-path.sh')],text=True).strip())
exe = dest/'Review'
cmd = ['swiftc','-swift-version','5','-j','4','-parse-as-library','-Onone','-sdk',str(sdk),
       '-target','arm64-apple-macosx14.0','-module-cache-path',str(Path(os.getenv('CLANG_MODULE_CACHE_PATH',str(dest/'cache'))).resolve())]
cmd += ['-D', 'PRISMREC_TEST']
cmd += [str(f) for f in sorted(sources.rglob('*.swift'))]+[str(f) for f in sorted(here.glob('*.swift'))] + [str(here.parent/'PrismRecTests'/'PolicyTests.swift')]+['-o',str(exe)]
subprocess.run(cmd,check=True,cwd=dest)
if args.build_only:
    sys.exit(0)
modes = ['policy','pending-stop','empty-stop','timing','files','camera-name','audio-clock','video-control','video-pause','video-hevc-control','video-hevc-pause','audio-file','bad-dir',
         'av-pause','av-pause-48','audio-wav','audio-aac-48','audio-wav-48','audio-alac','audio-flac','audio-opus',
         'audio-mix-48','av-mix','av-mic','av-separate','video-repeat','video-prores','video-alpha']
if int(subprocess.check_output(['sw_vers','-productVersion'],text=True).split('.')[0]) >= 15:
    modes.append('video-hdr')
if not shutil.which("ffprobe"):
    raise SystemExit("ffprobe is required to check decoded media")
def verify(case,mode):
    if mode in {"policy","pending-stop","empty-stop","files","timing","bad-dir","camera-name"}:
        return True
    ok = True
    seen = 0
    for path in sorted(case.glob('*.*')):
        if path.suffix not in {'.mp4','.mov','.m4a','.wav','.flac','.caf'}: continue
        proc = subprocess.run(['ffprobe','-v','error','-count_frames','-show_entries',
                'stream=codec_name,codec_type,pix_fmt,color_primaries,color_transfer,start_time,duration,nb_frames,sample_rate,nb_read_frames','-of','json',path.name],
                text=True,capture_output=True,cwd=case,timeout=30)
        if proc.returncode:
            print("FAIL ffprobe",proc.stderr)
            return False
        streams = json.loads(proc.stdout)['streams']
        seen += 1
        print('Readback', path.name, json.dumps(streams,sort_keys=True,ensure_ascii=False))
        if mode.startswith("video-") or mode.startswith("av-"):
            fps = 60 if "hevc" in mode else 30
            expected = 90 if mode.startswith("av-") else (fps*4 if 'Part2' in path.name else fps)
            video = next((s for s in streams if s["codec_type"] == "video"), {})
            codec = "hevc" if fps == 60 or mode in {"video-alpha", "video-hdr"} else "h264"
            if mode == "video-prores":
                codec = "prores"
                ok &= video.get("pix_fmt", "").startswith("yuva")
            if mode in {"video-alpha","video-prores"}:
                ok &= path.suffix == ".mov"
            if mode == "video-hdr":
                ok &= video.get("color_primaries") == "bt2020" and video.get("color_transfer") == "smpte2084"
                ok &= "10" in video.get("pix_fmt", "")
            ok &= video.get("codec_name") == codec
            ok &= int(video.get("nb_read_frames",-1)) == expected and abs(float(video.get("duration",0))-expected/fps) < 0.01
        if mode.startswith("audio-") or mode.startswith("av-"):
            expected = 48000 if mode.endswith("-48") or mode in {"audio-opus","audio-clock"} else 44100
            audio = next((s for s in streams if s["codec_type"] == "audio"), {})
            ok &= int(audio.get("sample_rate",0)) == expected
            duration = float(audio.get('duration',0))
            if mode.startswith('av-'):
                tracks = [s for s in streams if s["codec_type"] == "audio"]
                ok &= len(tracks) == (2 if mode == "av-separate" else 1)
                ok &= all(abs(float(t.get("duration", 0))-3) < 0.02 and int(t["sample_rate"]) == expected for t in tracks)
            else:
                # AAC and Opus contain priming and trailing padding. Use the valid frame count.
                summary = subprocess.check_output(['/usr/bin/afinfo',path.name],cwd=case,text=True,
                              env={**os.environ, "LANG":"C","LC_ALL":"C"})
                frames = re.search(r"audio (\d+) valid frames",summary)
                expectedSeconds = 60 if mode == "audio-clock" else 1
                if frames:
                    print("Valid sample frames",frames.group(1))
                    ok &= int(frames.group(1)) == expected * expectedSeconds
                else:
                    ok &= abs(duration - expectedSeconds) < 0.002
    ok &= seen == (2 if mode.startswith("video-") else 1)
    print('PASS' if ok else 'FAIL', 'file readback', mode)
    return ok

results = {}
for mode in modes:
    print('===',mode,'===',flush=True)
    case = dest/mode
    case.mkdir()
    result = subprocess.run([str(exe),mode],cwd=case,timeout=90)
    readback = verify(case, mode)
    results[mode] = result.returncode == 0 and readback
print('SUMMARY',json.dumps(results,sort_keys=True),flush=True)
print('Passed',sum(results.values()),'of',len(results),'scenarios')
sys.exit(0 if all(results.values()) else 1)
