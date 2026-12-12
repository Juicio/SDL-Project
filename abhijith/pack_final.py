"""Package generated review artifacts without changing analytical values."""
from pathlib import Path
from PIL import Image
from io import BytesIO
import gzip,base64,re
r=Path(__file__).resolve().parent/'streetcar'
for p in [r/'source/blockgroups_2010.geojson',r/'dashboard_blockgroups.geojson']:
 if p.exists():p.with_suffix(p.suffix+'.gz').write_bytes(gzip.compress(p.read_bytes(),mtime=0))
names=['01_job_access.png','02_screening.png','03_streetcar_gap_map.png','04_corridor_closeup.png','05_overlap_result.png'];embedded=[]
for n in names:
 p=r/'figures'/n;im=Image.open(p).convert('RGB');im.thumbnail((1800,1800));buf=BytesIO();im.save(buf,format='JPEG',quality=82);embedded.append('data:image/jpeg;base64,'+base64.b64encode(buf.getvalue()).decode());im.quantize(colors=192).save(p,optimize=True)
p=r/'Final_Transit_Streetcar_Report.html';it=iter(embedded);s=re.sub(r'data:image/(?:png|jpeg);base64,[^\"]+',lambda m:next(it),p.read_text());p.write_text(s)
