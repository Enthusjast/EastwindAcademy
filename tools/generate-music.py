"""Original, deterministic development scores. Not the school song; listening review pending."""
from pathlib import Path
import argparse
import io
import json
import math
import struct
import wave
import hashlib

ROOT=Path(__file__).resolve().parent.parent
RATE=22050

def render(melody,bass,bpm,bright):
    beat=60/bpm
    duration=16*beat
    samples=[0.0]*round(duration*RATE)
    def note(start,length,midi,gain,harmonic):
        frequency=440*2**((midi-69)/12)
        begin=round(start*beat*RATE); count=round(length*beat*RATE)
        for index in range(min(count,len(samples)-begin)):
            t=index/RATE
            attack=min(1,t/0.012)
            release=min(1,(count-index)/(RATE*0.07))
            envelope=attack*release*math.exp(-t*2.3)
            angle=math.tau*frequency*t
            tone=math.sin(angle)+harmonic*math.sin(3*angle)+harmonic/3*math.sin(5*angle)
            samples[begin+index]+=gain*envelope*tone
    for index,midi in enumerate(melody): note(index/2,0.44,midi,0.27,bright)
    for index,midi in enumerate(bass): note(index*2,1.6,midi,0.26,0.1)
    # Soft original pulse; no recordings or third-party musical phrases are sampled.
    for step in range(16):
        start=round(step*beat*RATE)
        for index in range(round(RATE*0.045)):
            if start+index>=len(samples):break
            t=index/RATE
            samples[start+index]+=math.sin(math.tau*(95*t-270*t*t))*0.10*math.exp(-t*80)
    peak=max(abs(value) for value in samples) or 1
    pcm=bytearray()
    for index,value in enumerate(samples):
        edge=min(1,index/(RATE*0.025),(len(samples)-index)/(RATE*0.025))
        pcm.extend(struct.pack('<h',round(value/peak*0.72*edge*32767)))
    out=io.BytesIO()
    with wave.open(out,'wb') as stream:
        stream.setnchannels(1);stream.setsampwidth(2);stream.setframerate(RATE);stream.writeframes(pcm)
    return out.getvalue()

scores={
 'campus-theme.wav':([72,76,74,79,77,74,69,72,74,81,79,76,72,74,77,76,69,72,76,74,77,79,74,72,76,74,69,67,72,77,74,72],[48,53,57,55,48,57,53,55],96,0.12),
 'battle-theme.wav':([69,72,76,74,69,67,72,74,76,79,77,74,72,69,67,64,69,76,72,79,77,76,74,72,67,69,74,72,76,74,67,69],[45,45,50,52,45,48,50,52],126,0.23),
}
parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--check',action='store_true');args=parser.parse_args()
directory=ROOT/'godot/assets/audio';directory.mkdir(parents=True,exist_ok=True)
metadata={'author':'EastwindAcademy original development composition','usage':'Review candidate; not formally accepted','temporary':True,'tracks':{}}
for name,score in scores.items():
    data=render(*score);path=directory/name
    if args.check:
        if not path.is_file() or path.read_bytes()!=data:raise SystemExit('Music asset differs: '+name)
    else:path.write_bytes(data)
    metadata['tracks'][name]={'sha256':hashlib.sha256(data).hexdigest(),'sampleRate':RATE,'channels':1,'bits':16,'beats':16,'bpm':score[2]}
path=directory/'music-notes.json';text=json.dumps(metadata,ensure_ascii=False,indent=2)+'\n'
if args.check:
    if not path.is_file() or path.read_text()!=text:raise SystemExit('Music metadata differs')
else:path.write_text(text)
print(json.dumps({'originalScores':len(scores),'temporary':True,'check':args.check}))
