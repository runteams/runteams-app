"""Regenerate both iOS editions' presets from the sibling Core catalog."""
import io
import json
from pathlib import Path

from PIL import Image

from runteams_core.employees import employee_avatars
from runteams_core.foundation.resources import root as resource_root
from runteams_core.pipelines import pipeline_avatars
from runteams_core.work.mobile_avatars import thumbnail


assets = Path(__file__).resolve().parents[1] / 'Assets.xcassets' / 'TaskAvatars'
source = resource_root() / 'web' / 'worker-avatars'
for group, names in (('colleague', employee_avatars.PRESETS), ('pipeline', pipeline_avatars.PRESET_IDS)):
    for key in sorted(names):
        target = assets / f'task-avatar-{group}-{key}.imageset'
        target.mkdir(parents=True, exist_ok=True)
        data = thumbnail((source / group / f'{key}.svg').read_bytes(), 'image/svg+xml')
        with Image.open(io.BytesIO(data)) as image:
            image.save(target / 'avatar.png', optimize=True)
        contents = {'images': [{'filename': 'avatar.png', 'idiom': 'universal'}],
                    'info': {'author': 'xcode', 'version': 1}}
        (target / 'Contents.json').write_text(json.dumps(contents, indent=2) + '\n')
