"""Collect upstream notices from Cargo's locked dependency sources."""
from pathlib import Path
import subprocess
import json

root = Path(__file__).resolve().parents[1]
metadata = json.loads(subprocess.check_output(
    ['cargo','metadata','--locked','--format-version','1'], cwd=root))
seen = {}
lines = []
for pkg in sorted(metadata['packages'], key=lambda p:p['name']):
    if not pkg['source']:
        continue
    label = pkg['name'] + ' ' + pkg['version']
    lines.append(f"{label} — {pkg['license']}")
    for f in sorted(Path(pkg['manifest_path']).parent.iterdir()):
        if f.is_file() and f.name.upper().startswith(('LICENSE','LICENCE','COPYING','NOTICE')):
            text = f.read_text(encoding='utf-8',errors='replace').strip()
            seen.setdefault(text,[]).append(label + ' / ' + f.name)
for text, sources in seen.items():
    lines.extend(['','=' * 68,*sources,'',text])
(root/'RUST-NOTICES.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8')
