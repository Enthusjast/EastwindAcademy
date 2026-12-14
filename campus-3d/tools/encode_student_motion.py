"""Encode 64 consecutive engine viewport frames (4 physics ticks apart)."""
from pathlib import Path
from PIL import Image

def encode(qa):
    with Image.open(qa/"cherry_gait_sequence.png") as strip:
        w,h=strip.width//8,strip.height//8
        assert (w,h)==(320,200)
        palette=strip.quantize(192)
        frames=[strip.crop((i%8*w,i//8*h,(i%8+1)*w,(i//8+1)*h))
                .convert("RGB").quantize(palette=palette,dither=Image.Dither.NONE) for i in range(64)]
        frames[0].save(qa/"cherry_walk_run_turn.gif",save_all=True,append_images=frames[1:],
                       duration=[70,60,70]*21+[70],loop=0,disposal=1,optimize=False)

if __name__=="__main__": encode(Path(__file__).resolve().parent/"qa")
