"""Redesign final report graphics; run after finalize_analysis.py."""
from pathlib import Path
import json,re,base64,math,urllib.request
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
from io import BytesIO
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon,Patch
from matplotlib.lines import Line2D
from shapely.geometry import shape
from shapely.ops import unary_union
R=Path(__file__).resolve().parent;O=R/'streetcar';F=O/'figures'
d=pd.read_csv(O/'dashboard_blockgroups.csv',dtype={'GEOID':str})
plt.rcParams.update({'font.size':14,'figure.dpi':220,'savefig.dpi':220})
def finish(name):
 plt.tight_layout(pad=1.5);plt.savefig(F/name,facecolor='white',bbox_inches='tight');plt.close()
fig,ax=plt.subplots(figsize=(10,5))
v=[6031,29142];y=[1,0];ax.barh(y,v,color=['#91b3c4','#14647c'],height=.48)
ax.set_yticks(y,['Other measured\nblock groups','Higher share of\ncar-free households']);ax.set_xlim(0,35000);ax.set_xlabel('Median modeled access to jobs by transit\n(higher score = greater access)')
for yy,n in zip(y,v):ax.text(n+500,yy,f'{n:,}',va='center',weight='bold',fontsize=19)
ax.spines[['top','right','left']].set_visible(False);ax.tick_params(axis='y',length=0);ax.xaxis.grid(True,alpha=.15);ax.set_axisbelow(True);finish('01_job_access.png')
fig,ax=plt.subplots(figsize=(10,5.5));vals=[47,84,51];y=[2,1,0]
ax.barh(y,vals,color=['#bc4937','#398174','#a0a6af'],height=.55)
ax.set_yticks(y,['Potential gaps\n(below-median job access)','Not flagged\n(at/above-median job access)','Cannot assess\n(job-access data missing)']);ax.set_xlim(0,105);ax.set_xlabel('Number of higher-car-free block groups (182 total)')
for yy,n in zip(y,vals):ax.text(n+2,yy,str(n),va='center',fontsize=20,weight='bold')
ax.spines[['top','right','left']].set_visible(False);ax.tick_params(axis='y',length=0);finish('02_screening.png')
geo=json.loads((O/'dashboard_blockgroups.geojson').read_text());geoms={f['properties']['GEOID']:shape(f['geometry']) for f in geo['features']};cp=unary_union([shape(f['geometry']) for f in json.loads((O/'source/project_area.geojson').read_text())['features']]);cands=set(d.loc[d.gap_candidate,'GEOID'])
fig,ax=plt.subplots(figsize=(10,8))
def basemap(a,extent,zoom):
 cache=O/'source'/'osm_tiles';cache.mkdir(exist_ok=True)
 n=2**zoom
 def xt(lon):return (lon+180)/360*n
 def yt(lat):return (1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n
 x0,x1=math.floor(xt(extent[0])),math.floor(xt(extent[2]));y0,y1=math.floor(yt(extent[3])),math.floor(yt(extent[1]))
 keys=[(x,y) for x in range(x0,x1+1) for y in range(y0,y1+1)]
 def fetch(key):
  x,y=key;p=cache/f'{zoom}_{x}_{y}.png'
  if not p.exists():
   req=urllib.request.Request(f'https://tile.openstreetmap.org/{zoom}/{x}/{y}.png',headers={'User-Agent':'UNO-Transit-Research-Map/1.0'})
   p.write_bytes(urllib.request.urlopen(req,timeout=30).read())
  return x,y,Image.open(p).convert('RGB')
 mosaic=Image.new('RGB',((x1-x0+1)*256,(y1-y0+1)*256))
 with ThreadPoolExecutor(max_workers=3) as pool:
  for x,y,im in pool.map(fetch,keys):mosaic.paste(im,((x-x0)*256,(y-y0)*256))
 def lat(t):return math.degrees(math.atan(math.sinh(math.pi*(1-2*t/n))))
 a.imshow(mosaic,extent=(x0/n*360-180,(x1+1)/n*360-180,lat(y1+1),lat(y0)),zorder=0,alpha=.9)
 a.text(.995,.006,'Map: © OpenStreetMap contributors',transform=a.transAxes,ha='right',va='bottom',fontsize=8,bbox={'facecolor':'white','alpha':.95,'edgecolor':'none'},zorder=9)

def draw(a,extent):
 basemap(a,extent,12 if extent[2]-extent[0]>.1 else 14)

 for k,g in geoms.items():
  for p in ([g] if g.geom_type=='Polygon' else g.geoms):
   x,y=p.exterior.xy;a.fill(x,y,facecolor='#c9513d' if k in cands else 'none',alpha=.65 if k in cands else 1,edgecolor='#9aabb5',linewidth=.35,zorder=2)
 for p in ([cp] if cp.geom_type=='Polygon' else cp.geoms):
  x,y=p.exterior.xy;a.fill(x,y,facecolor='#1479bc',alpha=.14,zorder=3);a.plot(x,y,color='#005ba1',lw=3,zorder=4)
 a.set_xlim(extent[0],extent[2]);a.set_ylim(extent[1],extent[3]);a.set_aspect(1/np.cos(np.deg2rad(41.25)));a.ticklabel_format(useOffset=False);a.tick_params(labelsize=10)
 a.spines[['top','right']].set_visible(False)
g=unary_union([geoms[k] for k in cands]+[cp]);b=g.bounds;ex=(b[0]-.008,b[1]-.008,b[2]+.008,b[3]+.008);draw(ax,ex)
ax.set_xlabel('Longitude (west–east)',fontsize=12);ax.set_ylabel('Latitude (south–north)',fontsize=12)
center=cp.centroid;ax.annotate('Streetcar\nconstruction AOI',xy=(center.x,center.y),xytext=(center.x-.025,center.y+.025),fontsize=14,color='#005ba1',weight='bold',arrowprops={'arrowstyle':'->','color':'#005ba1','lw':2},bbox={'facecolor':'white','edgecolor':'none','alpha':.95})
ax.annotate('N',xy=(.06,.95),xytext=(.06,.84),xycoords='axes fraction',ha='center',fontsize=15,weight='bold',arrowprops={'arrowstyle':'-|>','color':'#263543'})
ax.legend(handles=[Patch(facecolor='#c9513d',label='Potential employment-access gaps (47)'),Patch(facecolor='#1479bc',edgecolor='#005ba1',label='Streetcar construction AOI'),Patch(facecolor='none',edgecolor='#9aabb5',label='Other block-group boundaries')],loc='lower left',fontsize=11,framealpha=1)
finish('03_streetcar_gap_map.png')
# A separate close-up avoids shrinking the overview or obscuring candidate polygons.
fig,ax=plt.subplots(figsize=(10,6));b=cp.bounds;draw(ax,(b[0]-.012,b[1]-.012,b[2]+.012,b[3]+.012));ax.set_xlabel('Longitude (west–east)',fontsize=12);ax.set_ylabel('Latitude (south–north)',fontsize=12);ax.text(center.x,center.y,'Streetcar construction AOI',ha='center',va='center',weight='bold',fontsize=13,color='#004d85');ax.legend(handles=[Patch(facecolor='#c9513d',label='Potential employment-access gap'),Patch(facecolor='#1479bc',edgecolor='#005ba1',label='Construction AOI')],loc='lower left',fontsize=11);finish('04_corridor_closeup.png')
fig,ax=plt.subplots(figsize=(10,4));ax.axis('off')
for x,n,label,color in [(.25,'0','Overlap the streetcar\nconstruction AOI','#005ba1'),(.75,'47','Outside the streetcar\nconstruction AOI','#b44534')]:
 ax.text(x,.64,n,transform=ax.transAxes,fontsize=75,weight='bold',ha='center',color=color);ax.text(x,.32,label,transform=ax.transAxes,fontsize=19,ha='center',va='center')
ax.text(.5,.02,'All 47 historical candidates checked against the county construction-AOI boundary',transform=ax.transAxes,ha='center',fontsize=12,color='#425365');finish('05_overlap_result.png')
p=O/'Final_Transit_Streetcar_Report.html';h=p.read_text();figs=list(re.finditer(r'<figure>.*?</figure>',h,flags=re.S));
for m in reversed(figs[3:]):h=h[:m.start()]+h[m.end():]
names=['01_job_access.png','02_screening.png','03_streetcar_gap_map.png'];i=iter(names)
def embed(m):
 name=next(i);return 'src="data:image/png;base64,'+base64.b64encode((F/name).read_bytes()).decode()+'"'
h=re.sub(r'src="data:image/png;base64,[^"]+"',embed,h)
extra=''
for name,cap in [('04_corridor_closeup.png','Close-up of the county streetcar construction AOI (blue). Red polygons identify potential employment-access gap block groups near, but outside, the project area. Grey polygons are other block groups. Coordinates orient the map; these are project boundaries, not stops or walking-access areas.'),('05_overlap_result.png','None of the 47 potential employment-access gap block groups intersect the county streetcar construction AOI. All 47 are outside. This geographic result does not measure future travel-time improvements or benefits through connecting transit.')]:
 extra+='<figure><img src="data:image/png;base64,'+base64.b64encode((F/name).read_bytes()).decode()+'"><figcaption>'+cap+'</figcaption></figure>'
h=h.replace('<h2>Supporting transit comparisons</h2>',extra+'<h2>Supporting transit comparisons</h2>');p.write_text(h)
print('Updated maps with OpenStreetMap roads and place names.')
