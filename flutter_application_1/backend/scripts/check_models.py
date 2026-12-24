"""Check imports, resolve local generation weights and report settings without downloading."""
import importlib.metadata
import json
import sys
from pathlib import Path

import torch
from diffusers import ControlNetModel, StableDiffusionControlNetImg2ImgPipeline, StableDiffusionXLInpaintPipeline
from transformers import CLIPTextModel, CLIPTokenizer

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app.core.config import Settings
from app.services.model_runtime import ModelRuntime


def main():
    cfg = Settings(_env_file=Path(__file__).resolve().parents[1] / '.env')
    runtime = ModelRuntime(cfg)
    base, control = runtime.generation_models()
    ready = runtime.generation_ready()
    print(json.dumps({
        'torch': torch.__version__,
        'diffusers': importlib.metadata.version('diffusers'),
        'transformers': importlib.metadata.version('transformers'),
        'cuda_available': torch.cuda.is_available(),
        'pipeline_imports': 'ok',
        'generation_enabled': cfg.generation_enabled,
        'generation_ready': ready,
        'inference_verified': False,
        'base_snapshot': base,
        'controlnet_snapshot': control,
        'hf_home': cfg.hf_home,
        'pipeline': StableDiffusionControlNetImg2ImgPipeline.__name__,
        'device': cfg.device,
        'dtype': runtime.diffusion_device('generation')[1] if ready else None,
        'settings': cfg.model_dump(include={key for key in Settings.model_fields if key.startswith('generation_')}),
    }, default=str, indent=2))


if __name__ == '__main__':
    main()
