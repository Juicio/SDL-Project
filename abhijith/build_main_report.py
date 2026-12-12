"""Keep the completed main contribution separate from the optional streetcar extension."""
from pathlib import Path
from bs4 import BeautifulSoup
import pandas as pd
from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Image,KeepTogether
from reportlab.lib.styles import getSampleStyleSheet
import html,base64
from io import BytesIO
R=Path(__file__).resolve().parent;O=R/'streetcar'
soup=BeautifulSoup((O/'Final_Transit_Streetcar_Report.html').read_text(),'html.parser');figs=soup.find_all('figure')[:2]
comp=pd.read_csv(O/'baseline_comparisons.csv')
body='''<h1>Transit and Employment Accessibility</h1><p>Abhijith Patlori — finalized main contribution</p>
<h2>Research question</h2><p>Do neighborhoods with higher shares of households without cars have suitable public-transit access to employment? This descriptive analysis examines historical neighborhood indicators; it does not directly measure individual trips or prove service adequacy.</p>
<h2>Methods</h2><p>The EPA Smart Location Database study extract contains 727 Census block groups across Douglas and Sarpy counties, Nebraska, and Pottawattamie County, Iowa. EPA missing codes (-99999) are treated as unavailable, never zero service. Each comparison uses valid observations for that indicator. Spearman rank correlations describe associations; group medians summarize measured conditions.</p>
<p>Higher-car-free areas have a household zero-vehicle share at or above the full-sample upper quartile, 8.68%. Review candidates additionally have a usable D5BR score below the observed study-area median of 9,975. These project-defined thresholds are not official planning standards. D5BR is modeled, travel-time-weighted employment accessibility, not a literal current job count. Automobile accessibility is context only; comparing modes does not yield a literal share of identical jobs accessible within identical travel conditions.</p>'''
body+=''.join(str(f) for f in figs)
body+='<h2>Supporting comparisons</h2>'+comp.to_html(index=False,float_format=lambda x:f'{x:,.3f}')
body+='''<p>D4A is walking distance to a qualifying transit stop in meters; D4C is peak-period service frequency; D5BR is modeled transit employment accessibility. Higher-car-free areas have shorter median stop distances (about 380 versus 506 meters) and higher observed median peak frequency (3.00 versus 1.33). These are different indicator-specific samples.</p>
<h2>Coverage and limitations</h2><p>Usable D5BR data exist for 362 of 727 block groups: 341/497 in Douglas, 20/137 in Sarpy and 1/93 in Pottawattamie. Of 182 higher-car-free areas, 131 are measured and 51 cannot be screened. Forty-seven of the 131 measured areas (35.9%) are candidates, not confirmed transit deserts. Missing Iowa-side scores cannot support a balanced Omaha–Council Bluffs comparison. Indicators are historical and do not establish current service or causal effects.</p>
<h2>Planning implications</h2><p>Transit provision generally aligns with higher car-free household shares among measured areas, but the 47 candidates warrant further investigation. Verify current routes, schedules, transfers, employment destinations, pedestrian access and rider experience before recommending changes. Address missing evidence, particularly the 51 unclassified higher-car-free areas, before drawing conclusions.</p>
<h2>Reproducibility and team handoff</h2><p>The pipeline verifies the unchanged 47 candidate identifiers, 727 unique study records and official 2010 geographic matches. Run python abhijith/run_final.py after installing requirements-final.txt. Noah can reuse streetcar/dashboard_blockgroups.csv and its compressed GeoJSON: the main indicators, missing-data flags and candidate flags remain separate from construction-AOI overlap fields.</p>
<h2>Optional extension</h2><p>The streetcar comparison is a supplementary exploratory extension, not the main analysis. See streetcar/Team_Paper_Addition.pdf. It compares the 47 historical candidates with a county area used for construction-closure monitoring. None overlap that administrative polygon. It does not measure passenger-service coverage or who benefits from the streetcar.</p>
<h2>Sources</h2><p>Repository EPA_SDL_OmahaCouncilBluffs.csv; original abhijith/reproduce_analysis.py and results tables; EPA Smart Location Database v3 documentation (https://www.epa.gov/smartgrowth/smart-location-mapping). The underlying 727-record extract, rather than a previously stated 728-record count, is the verified analytical sample.</p>'''
(R/'Final_Transit_Employment_Report.html').write_text('<!doctype html><meta charset="utf-8"><style>body{max-width:900px;margin:35px auto;font:16px/1.6 system-ui}img{width:100%}figure{margin:30px 0}figcaption{margin-top:12px}table{font-size:12px}</style>'+body)
soup=BeautifulSoup(body,'html.parser');styles=getSampleStyleSheet();styles['BodyText'].fontSize=10;styles['BodyText'].leading=14;story=[]
for el in soup.find_all(['h1','h2','p','figure','table']):
 if el.find_parent(['figure','table']):continue
 if el.name=='figure':
  im=Image(BytesIO(base64.b64decode(el.img['src'].split(',')[1])));scale=min(460/im.imageWidth,350/im.imageHeight);im.drawWidth=im.imageWidth*scale;im.drawHeight=im.imageHeight*scale;story.append(KeepTogether([im,Spacer(1,8),Paragraph(html.escape(el.figcaption.get_text()),styles['BodyText']),Spacer(1,12)]))
 elif el.name=='table':
  for row in comp.to_dict('records'):story.extend([Paragraph(html.escape('; '.join(f'{k}: {v}' for k,v in row.items())),styles['BodyText']),Spacer(1,6)])
 else:story.extend([Paragraph(html.escape(el.get_text()),styles['Heading1' if el.name=='h1' else 'Heading2' if el.name=='h2' else 'BodyText']),Spacer(1,7)])
SimpleDocTemplate(str(R/'Final_Transit_Employment_Report.pdf')).build(story)
print('Created separate main HTML and PDF reports.')
