"""Build small indexed contact sheets of captured frames, preserving the uncropped source images."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import argparse
import json

ROOT=Path(__file__).resolve().parents[2]


def sheets(manifest, folder, out, keys, first=1, last=999, columns=3, rows=4, cell=420):
    meta=json.loads(manifest.read_text(encoding='utf-8'))
    school=meta['school']
    cameras=[slot for slot in meta['cameras'] if first<=int(slot['id'].split('_')[0])<=last]
    cols=columns*len(keys)
    span=columns*rows
    height=int(cell*meta['height']/meta['width']+.5)
    out.mkdir(exist_ok=True,parents=True)
    for i in range(0,len(cameras),span):
        page=cameras[i:i+span]
        h=(len(page)+columns-1)//columns
        sheet=Image.new("RGB",(cols*(cell+3)+3,h*(height+25)+3),'#15222f')
        draw=ImageDraw.Draw(sheet)
        for n,slot in enumerate(page):
            for j,key in enumerate(keys):
                path=folder/school/slot['id']/(key+'.png')
                x=(n%columns*len(keys)+j)*(cell+3)+3
                y=n//columns*(height+25)+3
                if path.exists():
                    with Image.open(path) as source:
                        image=source.convert("RGB")
                    image.thumbnail((cell,height),Image.Resampling.LANCZOS)
                    sheet.paste(image,(x,y))
                cap=slot['id']+"   "+slot['camera'] if len(keys)==1 else slot['id']+"    "+key
                draw.text((x+4,y+height+2),cap,fill="#ddf1f2",font_size=14)
        path=out/(school+'_'+str(page[0]['id'].split('_')[0])+'-'+str(page[-1]['id'].split('_')[0])+'.jpg')
        sheet.save(path,quality=94,subsampling=0)
        print(path)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("manifest",type=Path)
    ap.add_argument("--folder",type=Path,default=ROOT/"reports"/"comparison")
    ap.add_argument("--out",type=Path,default=ROOT/"reports"/"review")
    ap.add_argument("--keys",nargs="+",default=["blender_reference"])
    ap.add_argument("--first",type=int,default=1)
    ap.add_argument("--last",type=int,default=999)
    ap.add_argument("--columns",type=int,default=3)
    ap.add_argument("--rows",type=int,default=4)
    ap.add_argument("--cell",type=int,default=420)
    sheets(**vars(ap.parse_args()))


if __name__=="__main__":
    main()

