"""Independent format, onset, checksum and FFmpeg loudness review of the dry bank."""
import wave, struct, re, hashlib, subprocess, json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent
source = json.loads((ROOT/"measurements.json").read_text("utf8"))

def verify(path):
    key = path.stem
    assert hashlib.sha256(path.read_bytes()).hexdigest()==source[key]["sha256"]
    with wave.open(str(path),"rb") as f:
        assert (f.getframerate(),f.getnchannels(),f.getsampwidth())==(48000,1,2)
        s = struct.unpack("<%dh"%f.getnframes(),f.readframes(f.getnframes()))
        assert max(map(abs,s))<32767
        if key!="motor":
            assert s[0]==0 and s[-1]==0
        else:
            assert abs(s[-1]-s[0]) <= sorted(abs(x-y) for x,y in zip(s[1:],s))[int(.99*len(s))]
    onset = next(i for i,v in enumerate(s) if abs(v)>103)/48
    if key[-1].isdigit():
        assert onset<5
    cmd = ["ffmpeg","-nostdin","-hide_banner","-nostats","-i",str(path),"-af",
           "apad=pad_dur=0.5,ebur128=peak=true","-f","null","-"]
    log = subprocess.run(cmd,capture_output=True,check=True).stderr.decode(errors="replace").split("Summary:")[-1]
    lufs = float(re.search(r"I:\s+(-?[\d.]+)",log)[1])
    tp = float(re.search(r"Peak:\s+(-?[\d.]+)",log)[1])
    assert tp<=-1.9
    return key, dict(onset_ms=round(onset,3),padded_lufs=lufs,dbtp=tp)

if __name__=="__main__":
    with ThreadPoolExecutor(4) as pool:
        results = dict(pool.map(verify,sorted((ROOT/"runtime").glob("*.wav"))))
    assert len(results)==79
    (ROOT/"ffmpeg.json").write_text(json.dumps(results,indent=2)+"\n",encoding="utf8")
    steps = [k for k in results if k[-1].isdigit()]
    for k in ("onset_ms","padded_lufs","dbtp"):
        a = [results[n][k] for n in steps]
        b = [results[n][k] for n in results]
        print(k,"steps",min(a),max(a),"all",min(b),max(b))
    single = [v["active_k"] for n,v in source.items() if n!="motor"]
    print("active",min(single),max(single))
