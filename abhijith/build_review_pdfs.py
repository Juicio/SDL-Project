"""Build portable review PDFs from the final HTML and Markdown sources."""
from bs4 import BeautifulSoup
from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Image,KeepTogether
from reportlab.lib.styles import getSampleStyleSheet
from pathlib import Path
from io import BytesIO
import base64,html,re,shutil
p=Path(__file__).resolve().parent/'streetcar';out=p.parents[2]/'review_files';out.mkdir(exist_ok=True)
st=getSampleStyleSheet();st['BodyText'].fontSize=10;st['BodyText'].leading=14

def picture(source):
 from PIL import Image as PILImage
 raw=PILImage.open(source).convert('RGB');raw.thumbnail((1800,1800));buf=BytesIO();raw.save(buf,format='JPEG',quality=82);buf.seek(0)
 im=Image(buf);scale=min(460/im.imageWidth,390/im.imageHeight);im.drawWidth=im.imageWidth*scale;im.drawHeight=im.imageHeight*scale;return im

def paragraph(text,style='BodyText'):return Paragraph(html.escape(text),st[style])

soup=BeautifulSoup((p/'Final_Transit_Streetcar_Report.html').read_text(),'html.parser');story=[]
for el in soup.find_all(['h1','h2','p','figure','table','li']):
 if el.find_parent(['figure','table','li']):continue
 if el.name=='figure':
  im=picture(BytesIO(base64.b64decode(el.img['src'].split(',')[1])));story.append(KeepTogether([im,Spacer(1,8),paragraph(el.figcaption.get_text()),Spacer(1,12)]))
 elif el.name=='table':
  rows=el.find_all('tr');headers=[c.get_text() for c in rows[0].find_all(['td','th'])]
  for row in rows[1:]:
   vals=[c.get_text() for c in row.find_all(['td','th'])];story.extend([paragraph('; '.join(f'{k}: {v}' for k,v in zip(headers,vals))),Spacer(1,6)])
 else:story.extend([paragraph(el.get_text(' ',strip=True),'Heading1' if el.name=='h1' else 'Heading2' if el.name=='h2' else 'BodyText'),Spacer(1,7)])
SimpleDocTemplate(str(out/'Transit_Streetcar_Report.pdf')).build(story)
story=[];paras=(p/'TEAM_REPORT_ADDITION.md').read_text().split('\n\n');i=0
while i<len(paras):
 para=paras[i]
 if para.startswith('!['):
  im=picture(str(p/re.search(r'\((.*?)\)',para).group(1)));story.append(KeepTogether([im,Spacer(1,8),paragraph(paras[i+1]),Spacer(1,10)]));i+=2
 else:
  story.extend([paragraph(para.lstrip('# '),'Heading2' if para.startswith('#') else 'BodyText'),Spacer(1,9)]);i+=1
SimpleDocTemplate(str(out/'Team_Paper_Addition.pdf')).build(story)
for name in ['Final_Transit_Streetcar_Report.html','TEAM_REPORT_ADDITION.md']:shutil.copyfile(p/name,out/name)
print(out)
