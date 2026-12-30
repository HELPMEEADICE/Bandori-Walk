"""Re-use the authors' metric atlases before any derived geometry is built."""
import pathlib,hashlib,json,shutil,subprocess
from PIL import Image,ImageDraw
P=pathlib.Path(__file__).resolve().parents[1]
files={
'01_Hanasakigawa_081':'../../Hanasakigawa/exports/Hanasakigawa_Floorplans/081/Hanasakigawa_A-B.pdf',
'02_Haneoka_051':'../../Haneoka/Project_Haneoka/exports/Haneoka_Floorplans/Haneoka_Atlas.pdf',
'03_Tsukinomori_R0114':'../Tsukinomori_Floorplans/Tsukinomori_Atlas.pdf',
'04_Tsukinomori_Details':'../Tsukinomori_Floorplans/Tsukinomori_Details.pdf'}
data={}
for k,v in files.items():
    a=P/v
    dest=P/'plans'/(k+'.pdf')
    shutil.copyfile(a,dest)
    n=int(next(x.split(':')[1] for x in subprocess.check_output(['pdfinfo',str(dest)]).decode(errors='replace').splitlines() if x.startswith('Pages:')))
    data[k]={'upstream':v,'pages':n,'sha256':hashlib.sha256(dest.read_bytes()).hexdigest()}
    subprocess.run(['pdftoppm','-scale-to','410','-png',str(dest),str(P/'.work'/k)],check=True)
    sheet=Image.new('RGB',(4*417,((n+3)//4)*321),'#e9eeec')
    pages=sorted((P/'.work').glob(k+'-*.png'),key=lambda p:int(p.stem.split('-')[-1]))
    assert len(pages)==n
    for i,page in enumerate(pages):
        sub=Image.open(page)
        assert len(sub.getcolors(255) or range(256))>5
        x,y=4+(i%4)*417,5+(i//4)*321
        sheet.paste(sub,(x,y))
        ImageDraw.Draw(sheet).text((x+4,y+293),f"{k}    /    {i+1:02d}",fill='#203348',font_size=14)
    sheet.save(P/'plans'/(k+'.jpg'),quality=92)
(P/'plans/source.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
print(data)
