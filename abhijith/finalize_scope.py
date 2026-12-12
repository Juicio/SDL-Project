"""Apply the verified county-boundary interpretation after regenerating analysis."""
from pathlib import Path
R=Path(__file__).resolve().parent/'streetcar'
text='The county describes this polygon as roughly a 1,500-foot buffer around the streetcar, created for General Services to view upcoming street closures and restrictions. It is a construction-monitoring area of interest (AOI), not an official passenger-service boundary, route alignment, or walking-access catchment. The overlay is an exploratory comparison with this administrative area. Zero overlap does not establish that residents cannot reach or benefit from the streetcar.'
for name in ['Final_Transit_Streetcar_Report.html','TEAM_REPORT_ADDITION.md']:
 p=R/name;s=p.read_text()
 for old,new in [('Streetcar Project Area','Streetcar Construction Area of Interest'),('streetcar project area','streetcar construction AOI'),('streetcar project-area','streetcar construction-AOI'),('county project area','county construction AOI'),('project-area overlap','construction-AOI overlap')]:s=s.replace(old,new)
 if 'roughly a 1,500-foot buffer' not in s:
  s=('<h2>Boundary purpose</h2><p>'+text+'</p>'+s) if name.endswith('.html') else '## Boundary purpose\n\n'+text+'\n\n'+s
 p.write_text(s)
