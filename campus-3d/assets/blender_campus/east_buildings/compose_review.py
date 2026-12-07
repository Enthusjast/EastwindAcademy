"""Developer evidence only: official crops beside actual native Blender renders."""
import json
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
ROOT=Path(__file__).resolve().parents[3]
HERE=Path(__file__).resolve().parent
rows=json.loads((HERE/"review_crop_manifest.json").read_text(encoding="utf-8"))
reference=Image.open(ROOT/"assets/reconstruction/references/full_east/official_zoom2.png").convert("RGB")
factor=reference.height/760
font=ImageFont.truetype("C:/Windows/Fonts/msyh.ttc",16)
small=ImageFont.truetype("C:/Windows/Fonts/msyh.ttc",13)
output=HERE/"review";output.mkdir(exist_ok=True)
pages=[]
for i,row in enumerate(rows):
    box=tuple(v*factor for v in row["reference_rect"])
    source=reference.transform((480,320),Image.Transform.EXTENT,box,Image.Resampling.BILINEAR)
    model=Image.open(ROOT/("art/blender/east_buildings/review_"+row["id"]+".png")).convert("RGB")
    pair=Image.new("RGB",(976,366),(19,28,34));draw=ImageDraw.Draw(pair)
    draw.text((10,4),row["id"]+" · "+row["label"],font=font,fill=(226,223,202))
    draw.text((10,28),"官方参考 / 同坐标范围",font=small,fill=(186,198,201))
    draw.text((498,28),"Blender 实体模型 / 待 Godot 游戏检查",font=small,fill=(186,198,201))
    pair.paste(source,(4,46));pair.paste(model,(492,46));pair.save(output/(row["id"]+"_same_reference.png"))
    if i%6==0:pages.append(Image.new("RGB",(1280,774),(19,28,34)))
    page=pages[-1];thumb=pair.resize((640,240),Image.Resampling.LANCZOS)
    x=(i%2)*640;y=((i%6)//2)*258
    page.paste(thumb,(x,y))
for i,page in enumerate(pages):page.save(output/("east_v2_pairs_%02d.png"%(i+1)))
print("EAST_V2_REVIEW_PAGES",len(pages),"individual_pairs",len(rows))
