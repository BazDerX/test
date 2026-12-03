"""Explicit model download; inference never downloads weights automatically."""
import argparse
import hashlib
import json
import urllib.request
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('models', nargs='+', choices=['sam2', 'lama', 'base', 'controlnet', 'inpainting'])
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / 'models.lock.json').read_text())
target = root / 'models'; target.mkdir(exist_ok=True)
for name in args.models:
    model = manifest[name]
    if name in {'sam2', 'lama'}:
        file = target / model.get('filename', 'sam2.1_hiera_tiny.pt')
        download = file.with_suffix('.download') if not file.exists() else file
        try:
            if download != file:
                urllib.request.urlretrieve(model['checkpoint_url'], download)
            with download.open('rb') as checkpoint:
                digest = hashlib.file_digest(checkpoint, 'sha256').hexdigest()
            if digest != model['checkpoint_sha256']:
                raise RuntimeError(f'{file.name} checksum mismatch')
            if download != file:
                download.replace(file)
        finally:
            if download != file:
                download.unlink(missing_ok=True)
    else:
        from huggingface_hub import snapshot_download
        snapshot_download(repo_id=model['repo'], revision=model['revision'], local_dir=target / model['directory'], ignore_patterns=['*.bin', '*.msgpack', '*.onnx', '*.h5', '*.ckpt'])
    print(name, 'downloaded and pinned')
