"""Verify that the downloaded detectors match the original raw model pins."""
import hashlib
import json
import os
from pathlib import Path

root = Path(os.environ.get('GLANCE_MODEL_DIR', 'build/test-models'))
revision = json.loads(Path('assets/languages.json').read_text())['asr']
for line in Path('scripts/models.sha256').read_text().splitlines():
    expected, name = line.split()
    path = root / f'{name}-{revision}' / name
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError(f'Detector checksum mismatch: {name}')
