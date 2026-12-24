"""Offline, same-room, same-seed comparison. Run from backend with python -m scripts.compare_interiors."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageOps

from app.core.config import Settings
from app.models.schemas import GenerateRequest
from app.services.interior_generation_service import InteriorGenerationService, prepare_images
from app.services.model_runtime import ModelRuntime

PROMPTS = [
    "Modern living room with a dark green velvet sofa and white marble coffee table.",
    "Scandinavian living room with a beige sofa, oak furniture and indoor plants.",
    "Minimalist living room with a black sofa and a round wooden table.",
    "Бараан ногоон хилэн буйдан, цагаан гантиг кофены ширээтэй орчин үеийн зочны өрөө."
]
TRIALS = {
    'conservative': dict(generation_strength=.72, generation_guidance=6.5,
                         generation_control_scale=.75, generation_inference_steps=25),
    'strong': dict(generation_strength=.85, generation_guidance=8.,
                   generation_control_scale=.45, generation_inference_steps=30),
    'balanced': {},
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--room', type=Path, default=Path('empty_room.png'))
    parser.add_argument('--out', type=Path, default=Path('experiments/interior_quality'))
    parser.add_argument('--profiles', choices=TRIALS, nargs='+', default=['balanced'])
    parser.add_argument('--seed', type=int, default=42)
    parser.add_argument('--cases', type=int, choices=range(1, len(PROMPTS) + 1), nargs='+',
                        help='One-based prompt indices, e.g. --cases 1 4')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    image = ImageOps.exif_transpose(Image.open(args.room)).convert('RGB')
    image.save(args.out / 'input.png')
    cfg = Settings()
    runtime = ModelRuntime(cfg)
    service = InteriorGenerationService(runtime)
    for profile in args.profiles:
        runtime.settings = cfg.model_copy(update=TRIALS[profile])
        source, control = prepare_images(image, runtime.settings.generation_image_side)
        source.save(args.out / f'{profile}_source.png')
        control.save(args.out / f'{profile}_control.png')
        for index, prompt in enumerate(PROMPTS if profile == 'balanced' else PROMPTS[:1], 1):
            if args.cases and index not in args.cases:
                continue
            name = f'{profile}_{index}'
            request = GenerateRequest(room_id='comparison', prompt=prompt, seed=args.seed)
            print(name, prompt, flush=True)
            output, params = service.generate(image, request, lambda *_: None)
            output.save(args.out / f'{name}.png')
            params.update(input='input.png', control=f'{profile}_control.png',
                          source=f'{profile}_source.png', output=f'{name}.png')
            (args.out / f'{name}.json').write_text(
                json.dumps(params, ensure_ascii=False, indent=2), encoding='utf-8')
            print(params, flush=True)


if __name__ == '__main__':
    main()
