"""Run from anywhere: python abhijith/run_final.py. Map tiles need internet on first run."""
from pathlib import Path
import subprocess,sys,shutil
r=Path(__file__).resolve().parent
for script in ['finalize_analysis.py','finalize_scope.py','redesign_figures.py','pack_final.py','build_review_pdfs.py','build_main_report.py']:
 subprocess.run([sys.executable,str(r/script)],check=True)
for name in ['Transit_Streetcar_Report.pdf','Team_Paper_Addition.pdf']:
 shutil.copyfile(r.parent.parent/'review_files'/name,r/'streetcar'/name)
