"""Reproduce final transit analysis and streetcar overlay from cached official sources.
Run: python abhijith/finalize_analysis.py (pandas, numpy, matplotlib, shapely, pyproj).
Does not upload or modify the shared team report.
"""
from pathlib import Path
import json, hashlib, html, gzip
import pandas as pd
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon as Patch
from matplotlib.collections import PatchCollection
from shapely.geometry import shape, mapping
from shapely.ops import transform, unary_union
from pyproj import Transformer
R=Path(__file__).resolve().parent
O=R/'streetcar'; F=O/'figures';F.mkdir(exist_ok=True)
d=pd.read_csv(R.parent/'EPA_SDL_OmahaCouncilBluffs.csv',dtype={k:str for k in ['STATEFP','COUNTYFP','TRACTCE','BLKGRPCE']})
d['GEOID']=d.STATEFP.str.zfill(2)+d.COUNTYFP.str.zfill(3)+d.TRACTCE.str.zfill(6)+d.BLKGRPCE.str.zfill(1)
for k in ['Pct_AO0','D5BR','D4A','D4C','HH','AutoOwn0']:
 d[k]=pd.to_numeric(d[k],errors='coerce').replace(-99999,np.nan)
cut=d.Pct_AO0.quantile(.75);med=d.D5BR.median()
d['higher_carfree']=d.Pct_AO0.ge(cut);d['jobs_data_available']=d.D5BR.notna()
d['gap_candidate']=d.higher_carfree & d.jobs_data_available & d.D5BR.lt(med)
assert len(d)==727 and d.GEOID.nunique()==727
assert d.gap_candidate.sum()==47 and d.higher_carfree.sum()==182 and d.jobs_data_available.sum()==362
old=pd.read_csv(R/'results/relative_gap_candidates.csv',dtype={'block_group_id_reconstructed':str})
assert set(old.block_group_id_reconstructed)==set(d.loc[d.gap_candidate,'GEOID'])
bp=O/'source/blockgroups_2010.geojson'
bs=json.loads(bp.read_text() if bp.exists() else gzip.decompress(bp.with_suffix('.geojson.gz').read_bytes()))
cs=json.loads((O/'source/project_area.geojson').read_text())
assert 'features' in bs and 'features' in cs
geoms={x['properties']['GEOID']:shape(x['geometry']) for x in bs['features']}
assert set(d.GEOID)<=set(geoms),'Unmatched Census identifiers'
proj=Transformer.from_crs(4326,26915,always_xy=True).transform
corr=unary_union([shape(x['geometry']) for x in cs['features']]);cp=transform(proj,corr)
assert cp.is_valid
pg={k:transform(proj,geoms[k]) for k in d.GEOID}
assert all(g.is_valid for g in pg.values())
d['project_overlap_pct']=d.GEOID.map(lambda k:100*pg[k].intersection(cp).area/pg[k].area)
d['any_project_overlap']=d.project_overlap_pct.gt(1e-7)
d['overlap_at_least_10pct']=d.project_overlap_pct.ge(10)
a=pd.read_csv(R.parent/'adithya/results/cluster_assignments.csv',dtype={k:str for k in ['STATEFP','COUNTYFP','TRACTCE','BLKGRPCE']})
a['GEOID']=a.STATEFP.str.zfill(2)+a.COUNTYFP.str.zfill(3)+a.TRACTCE.str.zfill(6)+a.BLKGRPCE.str.zfill(1)
d=d.merge(a[['GEOID','Archetype']],on='GEOID',validate='one_to_one')
cols=['GEOID','Archetype','HH','AutoOwn0','Pct_AO0','D4A','D4C','D5BR','higher_carfree','jobs_data_available','gap_candidate','project_overlap_pct','any_project_overlap','overlap_at_least_10pct']
d[cols].to_csv(O/'dashboard_blockgroups.csv',index=False)
d.loc[d.any_project_overlap,cols].to_csv(O/'overlapping_blockgroups.csv',index=False)
features=[]
for _,row in d.iterrows():
 props=json.loads(row[cols].to_json());features.append({'type':'Feature','properties':props,'geometry':mapping(geoms[row.GEOID])})
(O/'dashboard_blockgroups.geojson').write_text(json.dumps({'type':'FeatureCollection','features':features}))
rows=[]
for label,mask in [('Any project-area overlap',d.any_project_overlap),('At least 10% overlap',d.overlap_at_least_10pct),('No project-area overlap',~d.any_project_overlap)]:
 x=d[mask];rows.append({'group':label,'block_groups':len(x),'gap_candidates':int(x.gap_candidate.sum()),'higher_carfree':int(x.higher_carfree.sum()),'missing_D5BR':int((~x.jobs_data_available).sum()),'households':x.HH.sum(),'zero_car_households':x.AutoOwn0.sum(),'household_weighted_carfree_pct':100*x.AutoOwn0.sum()/x.HH.sum()})
s=pd.DataFrame(rows);s.to_csv(O/'overlay_summary.csv',index=False)
plt.rcParams.update({'font.size':10,'figure.dpi':140})
def save(name):
 plt.tight_layout();plt.savefig(F/name,bbox_inches='tight');plt.close()
plt.figure(figsize=(8,4));v=[d.loc[~d.higher_carfree,'D5BR'].median(),d.loc[d.higher_carfree,'D5BR'].median()];bars=plt.bar(['Other measured areas','Higher-car-free areas'],v,color=['#8096ab','#225b73']);plt.ylabel('Median modeled transit job-access score')
for b,n in zip(bars,v):plt.text(b.get_x()+b.get_width()/2,n,f'{n:,.0f}',ha='center',va='bottom')
plt.ylim(0,max(v)*1.15);save('01_job_access.png')
plt.figure(figsize=(8,4));values=[47,84,51];bars=plt.bar(['Potential gaps','Other measured areas','Missing job-access data'],values,color=['#b44736','#35758a','#acb4bc']);plt.ylabel('Higher-car-free block groups')
for b,n in zip(bars,values):plt.text(b.get_x()+b.get_width()/2,n,str(n),ha='center',va='bottom')
plt.ylim(0,100);save('02_screening.png')
fig,ax=plt.subplots(figsize=(8,8))
# Zoom to the project area while keeping every candidate visible.
selected=d.any_project_overlap|d.gap_candidate
bounds=unary_union([pg[k] for k in d.loc[selected,'GEOID']]).bounds
for label,mask,color in [('Other block groups',~d.gap_candidate,'#e6e9ed'),('Potential employment-access gaps',d.gap_candidate,'#c95842')]:
 patches=[]
 for k in d.loc[mask,'GEOID']:
  g=pg[k]
  for poly in ([g] if g.geom_type=='Polygon' else g.geoms):patches.append(Patch(np.array(poly.exterior.coords),closed=True))
 ax.add_collection(PatchCollection(patches,facecolor=color,edgecolor='white',linewidth=.2,label=label))
for poly in ([cp] if cp.geom_type=='Polygon' else cp.geoms):
 xy=np.array(poly.exterior.coords);ax.plot(xy[:,0],xy[:,1],color='#153f78',lw=2)
from matplotlib.lines import Line2D
from matplotlib.patches import Patch as LegendPatch
ax.legend(handles=[LegendPatch(facecolor='#c95842',label='47 potential gap block groups'),Line2D([0],[0],color='#153f78',lw=2,label='Streetcar project-area boundary')],loc='lower left',fontsize=8)
pad=1500;ax.set_xlim(bounds[0]-pad,bounds[2]+pad);ax.set_ylim(bounds[1]-pad,bounds[3]+pad);ax.set_aspect('equal');ax.set_axis_off();save('03_streetcar_gap_map.png')
num=int(d.loc[d.any_project_overlap,'gap_candidate'].sum());n10=int(d.loc[d.overlap_at_least_10pct,'gap_candidate'].sum())
body=f'''<p>This report finalizes Abhijith Patlori’s transit and employment accessibility contribution and extends it with a streetcar project-area overlap analysis. Adithya’s neighborhood classifications and streetcar overlay motivated the extension; this analysis independently intersects the county project-area polygon with the 47 existing employment-access candidates.</p>
<h2>Boundary purpose and limits</h2><p>The county describes this polygon as roughly a 1,500-foot buffer around the streetcar, created for General Services to view upcoming street closures and restrictions. It is a construction-monitoring area of interest (AOI), not an official passenger-service boundary, route alignment, or walking-access catchment. The overlay is retained only as an exploratory comparison with this county administrative area. Zero overlap does not establish that residents cannot reach or benefit from the streetcar.</p><h2>Methods</h2><p>The EPA study extract contains 727 Census block groups. Missing -99999 values remain unavailable. Higher-car-free areas have a zero-car household share at or above the full-sample upper quartile ({100*cut:.2f}%). Candidates also require an observed D5BR score below {med:,.0f}. D5BR is a historical, modeled accessibility score, not a literal current job count. These descriptive thresholds are not official service standards.</p>
<p>All 727 reconstructed identifiers matched official 2010 Census block-group boundaries. Both boundary layers were projected to EPSG:26915. Overlap percentage is intersection area divided by whole block-group area. We report any positive-area overlap and a 10% cutoff, following Adithya’s approach. The county polygon is a project area, not a route, stop catchment, or walking-distance buffer. Household counts refer to whole block groups.</p>
<h2>Transit and employment accessibility results</h2>
<figure><img src="figures/01_job_access.png"><figcaption>Measured higher-car-free areas have a median transit employment-access score of {v[1]:,.0f}, compared with {v[0]:,.0f} elsewhere. This favorable group pattern does not establish adequate access for every household.</figcaption></figure>
<figure><img src="figures/02_screening.png"><figcaption>Among 182 higher-car-free block groups, 47 have below-median observed transit job-access scores, 84 have scores at or above the median, and 51 lack scores. Thus 47 of 131 measured areas (35.9%) are review candidates. Missing values are not zero service.</figcaption></figure>
<p>Only 362 block groups have usable D5BR values: 341/497 in Douglas, 20/137 in Sarpy, and 1/93 in Pottawattamie. This indicator cannot support a balanced Omaha–Council Bluffs comparison.</p>
<figure><img src="figures/03_streetcar_gap_map.png"><figcaption>The county streetcar project-area boundary is shown with the 47 potential employment-access gap block groups. {num} candidates have positive-area overlap; {47-num} have no project-area overlap. At the 10% cutoff, {n10} candidates overlap. The map uses validated 2010 Census boundaries in UTM zone 15N; it shows geographic alignment, not stop access or projected service benefits.</figcaption></figure>
<h2>Streetcar results and interpretation</h2>{s.to_html(index=False,float_format=lambda x:f'{x:,.2f}')}
<p>Adithya reports 23 of 24 overlapping block groups in the two better-served neighborhood types. Our independently calculated breakdown is shown below. Better-served types can still contain households without cars and individual employment-access candidates; these measures answer different questions. Neither an overlap nor its absence establishes how much the streetcar changes travel times, connections, or access to employment.</p>
{pd.crosstab(d.loc[d.any_project_overlap,'Archetype'],d.loc[d.any_project_overlap,'overlap_at_least_10pct']).to_html()}
<h2>Planning implications and limits</h2><p>Use this extension to discuss whether the project area aligns geographically with historical transportation need. Investigate candidates using current schedules, employment locations, transfers, safe walking access and community feedback before recommending service changes. Area overlap does not allocate households to the corridor; a household-weighted share for whole block groups is not a corridor-resident estimate. No causal or before-and-after benefit analysis was performed.</p>
<h2>Data for Noah’s dashboard</h2><p>dashboard_blockgroups.csv and dashboard_blockgroups.geojson contain one record per study block group, preserving GEOID as a 12-character string, historical transit indicators, neighborhood type, missing-data status, candidate flag, and overlap percentage. Keep missing scores visibly distinct from zero. Use project_area.geojson as a project boundary only. These outputs are intended for integration into Noah’s dashboard, not a separate dashboard implementation.</p>
<h2>Sources and reproducibility</h2><p>Run <code>python abhijith/finalize_analysis.py</code> from the repository root. Source snapshots are cached in streetcar/source. Original analysis and Adithya’s classifications remain attributed to their contributors.</p>
<ul><li><a href="https://dcgis.org/server/rest/services/Hosted/Streetcar_Area_of_Interest/FeatureServer/0">Douglas County streetcar project area</a></li><li><a href="https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/tigerWMS_Census2010/MapServer/16">Census 2010 block groups</a></li><li>EPA_SDL_OmahaCouncilBluffs.csv; adithya/results/cluster_assignments.csv; adithya/Streetcar_Corridor_Overlay.md.</li></ul>'''
# Complete supporting baseline comparisons using indicator-specific observations.
comparisons=[]
for field in ['D4A','D4C','D5BR']:
 valid=d[['Pct_AO0',field]].dropna()
 comparisons.append({'indicator':field,'observed_n':len(valid),'spearman_rho':valid.Pct_AO0.rank().corr(valid[field].rank()),'higher_carfree_median':d.loc[d.higher_carfree,field].median(),'other_median':d.loc[~d.higher_carfree,field].median()})
comp=pd.DataFrame(comparisons);comp.to_csv(O/'baseline_comparisons.csv',index=False)
body=body.replace('<h2>Streetcar results and interpretation</h2>','<h2>Supporting transit comparisons</h2>'+comp.to_html(index=False,float_format=lambda x:f'{x:,.3f}')+'<p>D4A is stop distance in meters; D4C is the EPA peak-period frequency measure; D5BR is modeled transit employment accessibility. Spearman correlations describe associations, not causal effects.</p><h2>Streetcar results and interpretation</h2>')

# Embed images for a portable report.
import base64,re
body=re.sub(r'src="figures/([^"]+)"',lambda m:'src="data:image/png;base64,'+base64.b64encode((F/m[1]).read_bytes()).decode()+'"',body)
(O/'Final_Transit_Streetcar_Report.html').write_text('<!doctype html><meta charset="utf-8"><title>Transit and Streetcar Analysis</title><style>body{max-width:920px;margin:40px auto;font:16px/1.6 system-ui;color:#243344}img{width:100%}figure{margin:28px 0}figcaption{margin-top:12px}table{border-collapse:collapse;font-size:12px;display:block;overflow:auto}td,th{padding:8px;border:1px solid #cdd5dd}</style><h1>Transit, Employment Accessibility, and the Streetcar Project Area</h1>'+body)
manifest={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in (O/'source').iterdir() if p.is_file()}
(O/'verification.json').write_text(json.dumps({'blockgroups':len(d),'matched_2010_boundaries':len(d),'baseline_candidates':47,'overlap_blockgroups':int(d.any_project_overlap.sum()),'overlap_10pct_blockgroups':int(d.overlap_at_least_10pct.sum()),'candidates_any_overlap':num,'candidates_10pct_overlap':n10,'source_sha256':manifest},indent=2))
print(s.to_string(index=False));print(pd.crosstab(d.loc[d.any_project_overlap,'Archetype'],d.loc[d.any_project_overlap,'overlap_at_least_10pct']));print('Report and dashboard data generated.')
