"""Quick two-source contact sheets. Originals stay untouched."""
from pathlib import Path
from PIL import Image, ImageDraw
import argparse
from audit_references import load, ROOT

def preview(manifest,game,out,first=1,last=999,width=530,rows=3):
    meta=load(manifest)
    school=meta['school']
    cameras=[c for c in meta['cameras'] if first<=int(c['id'].split('_')[0])<=last]
    out.mkdir(parents=True,exist_ok=True)
    height=round(width*meta['height']/meta['width'])
    for i in range(0,len(cameras),rows):
        visible=cameras[i:i+rows]
        page=Image.new('RGB',(width*2+9,(height+24)*len(visible)+3),'#122533')
        painter=ImageDraw.Draw(page)
        for j,cam in enumerate(visible):
            y=3+j*(height+24)
            for col,(folder,key,tag) in enumerate([(ROOT/'reports'/'comparison','blender_reference.png','Blender'),(game,'godot_render.png','Godot')]):
                path=folder/school/cam['id']/key
                with Image.open(path) as photo:
                    if photo.size!=(meta['width'],meta['height']):raise ValueError(path)
                    layer=photo.convert('RGB')
                layer=layer.resize((width,height),Image.Resampling.LANCZOS)
                x=3+col*(width+3)
                page.paste(layer,(x,y))
                painter.text((x+4,y+height+2),f"{cam['id']}    {tag}    {cam['camera']}",fill='#ddf1f2',font_size=14)
        result=out/(school+"_"+visible[0]['id'].split('_')[0]+'-'+visible[-1]['id'].split('_')[0]+'.jpg')
        page.save(result,quality=95,subsampling=0)
        print(result)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("manifest",type=Path)
    ap.add_argument("--game",type=Path,default=ROOT/"reports"/"comparison")
    ap.add_argument("--out",type=Path,default=ROOT/"reports"/"review"/"pairs")
    ap.add_argument("--first",type=int,default=1)
    ap.add_argument("--last",type=int,default=999)
    ap.add_argument("--width",type=int,default=530)
    ap.add_argument("--rows",type=int,default=3)
    preview(**vars(ap.parse_args()))

