"""Run the local room upload, SAM 2 segmentation and LaMa removal APIs."""
import argparse
import hashlib
import io
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from fastapi.testclient import TestClient
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app.core.config import Settings
from app.main import create_app


def png(raw):
    with Image.open(io.BytesIO(raw)) as image:
        return image.copy()


def polygon(value):
    try:
        points = [tuple(map(int, point.split(','))) for point in value.split()]
        if len(points) >= 3 and all(len(point) == 2 for point in points):
            return points
    except ValueError:
        pass
    raise argparse.ArgumentTypeError('Use at least three space-separated x,y pairs')


def checked(response):
    if not response.is_success:
        raise RuntimeError(f'{response.request.url.path}: HTTP {response.status_code}: {response.text}')
    return response


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--image', type=Path, default=Path('ai_training/new_room_test.png'))
    parser.add_argument('--output', type=Path, default=Path('ai_training/runs/removal_demo'))
    prompt = parser.add_mutually_exclusive_group(required=True)
    prompt.add_argument('--box', type=int, nargs=4)
    prompt.add_argument('--point', type=int, nargs=2)
    parser.add_argument('--include', type=polygon, action='append', default=[])
    parser.add_argument('--exclude', type=polygon, action='append', default=[])
    parser.add_argument('--dilation', type=int, choices=range(26), default=5, metavar='0..25')
    parser.add_argument('--lama-device', choices=['cpu', 'cuda'], default='cuda')
    parser.add_argument('--lama-side', type=int, default=768)
    args = parser.parse_args()

    args.output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix='api-', dir=args.output) as data_dir:
        settings = Settings(
            data_dir=Path(data_dir), api_tokens='local-removal-demo',
            segmentation_enabled=True, removal_enabled=True, removal_backend='lama',
            generation_enabled=False, lama_device=args.lama_device, lama_image_side=args.lama_side,
        )
        with TestClient(create_app(settings), headers={'Authorization': 'Bearer local-removal-demo'}) as api:
            upload = checked(api.post('/api/rooms', files={'file': (args.image.name, args.image.read_bytes())})).json()
            source_ids = dict(room_id=upload['room_id'], image_id=upload['image']['id'])
            original = checked(api.get(f"/api/images/{source_ids['image_id']}")).content
            selection = dict(box=args.box) if args.box else dict(point=args.point)
            segmented = checked(api.post('/api/segment', json={**source_ids, **selection})).json()
            print(f"SAM 2 score: {segmented['metadata']['score']:.4f}", flush=True)
            mask_id = segmented['id']
            mask = png(checked(api.get(f'/api/images/{mask_id}')).content)
            if args.include or args.exclude:
                draw = ImageDraw.Draw(mask)
                for points in args.include:
                    draw.polygon(points, fill=255)
                for points in args.exclude:
                    draw.polygon(points, fill=0)
                data = io.BytesIO()
                mask.save(data, format='PNG')
                mask_id = checked(api.post('/api/masks', data=source_ids, files={
                    'file': ('bed_mask.png', data.getvalue(), 'image/png'),
                })).json()['id']

            before = png(original)
            mask_pixels = np.asarray(mask)
            if mask.size != before.size or set(np.unique(mask_pixels)) != {0, 255}:
                raise RuntimeError('Expected a nonempty binary mask at the original image dimensions')
            removed = checked(api.post('/api/remove-furniture', json={
                **source_ids, 'mask_ids': [mask_id], 'dilation': args.dilation,
            })).json()
            result = checked(api.get(f"/api/images/{removed['id']}")).content
            after = png(result)
            if after.size != before.size or np.array_equal(np.asarray(before)[mask_pixels > 0],
                                                          np.asarray(after)[mask_pixels > 0]):
                raise RuntimeError('Expected a changed image at the original image dimensions')
            (args.output / 'original.png').write_bytes(original)
            mask.save(args.output / 'bed_mask.png')
            (args.output / 'empty_room.png').write_bytes(result)
            overlay = Image.blend(before, Image.new('RGB', before.size, 'magenta'), 0.45)
            Image.composite(overlay, before, mask).save(args.output / 'mask_overlay.png')
            print(f"{after.width}x{after.height}, {np.count_nonzero(mask_pixels)} mask pixels")
            print(removed['metadata'])
            print(f"Result SHA-256: {hashlib.sha256(result).hexdigest()}")


if __name__ == '__main__':
    main()
