"""Package the optional GLM-OCR reader separately from the signed Mac application."""
from pathlib import Path
import sys
import zipfile
import os

project = Path(__file__).resolve().parent.parent
resources = Path(sys.argv[1]).resolve()
package = Path(sys.argv[2])
if (not resources.is_relative_to((project / 'dist').resolve()) or
        resources.parts[-4:] != ('Contents', 'Resources', 'PageOCRRuntime', 'Resources')):
    raise SystemExit('Expected the staged Target Note desktop runtime in dist.')
worker = resources / 'ocr_worker.py'
weights = resources / 'HandwrittenFormula'
if weights.is_symlink() or worker.is_symlink() or not (weights / 'model.safetensors').is_file():
    raise SystemExit('Missing staged model or unsafe link')
original = worker.read_text()
needle = '    formula_weights = args.model.parent / "HandwrittenFormula"'
if original.count(needle) != 1:
    raise SystemExit('Unexpected Page OCR worker. Review the optional model lookup.')
patched = original.replace(needle, needle + '''
    # Target Note 2 can load the optional second reader from user storage.
    if not (formula_weights / "model.safetensors").is_file():
        formula_weights = Path.home() / "Library/Application Support/Target Note 2/HandwrittenFormula"''')
compile(patched, str(worker), 'exec')
temp = package.with_suffix('.tmp')
with zipfile.ZipFile(temp, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=1) as z:
    for f in sorted(weights.iterdir()):
        if f.name == '.DS_Store':
            continue
        if not f.is_file() or f.is_symlink() or f.suffix not in ('.json', '.safetensors', '.jinja'):
            raise SystemExit('Unexpected model file ' + f.name)
        z.write(f, 'HandwrittenFormula/' + f.name)
    for name in ('GLM-OCR-Model-Card.md', 'GLM-OCR-MIT.txt'):
        z.write(project / 'licenses' / name, 'HandwrittenFormula/' + name)
with zipfile.ZipFile(temp) as z:
    if z.testzip() or temp.stat().st_size >= 2**31:
        raise SystemExit('Model archive verification failed')
os.replace(temp,package)
worker.write_text(patched)
# Move only the generated copy. Never modify the input Page OCR app.
weights.rename(package.parent / 'HandwrittenFormula')
