import cv2
import numpy as np
from PIL import Image
from .prompt_builder import build_prompt, NEGATIVE


class InteriorGenerationService:
    def __init__(self, runtime):
        self.runtime = runtime

    def generate(self, image, request, progress):
        import torch

        with self.runtime.lock:
            progress(None, 'Загварыг ачаалж байна.')
            pipeline = self.runtime.get_pipeline('generation')
            settings = self.runtime.settings
            scale = min(1, settings.generation_image_side / max(image.size))
            limit = settings.generation_image_side // 8 * 8
            size = tuple(min(limit, max(8, round(d * scale / 8) * 8)) for d in image.size)
            source = image.convert('RGB').resize(size, Image.Resampling.LANCZOS)
            gray = cv2.cvtColor(np.asarray(source), cv2.COLOR_RGB2GRAY)
            edges = cv2.Canny(gray, 100, 200)
            control = Image.fromarray(np.repeat(edges[:, :, None], 3, axis=2))
            prompt = build_prompt(request, pipeline.tokenizer)
            steps = settings.generation_inference_steps

            def callback(pipe, step, timestep, callback_kwargs):
                total = pipe.num_timesteps
                progress((step + 1) / total if total else None, 'AI тохижуулалт үүсгэж байна.')
                return callback_kwargs
            progress(None, 'AI тохижуулалт үүсгэж байна.')
            with torch.inference_mode():
                output = pipeline(
                    prompt=prompt, negative_prompt=NEGATIVE, image=source,
                    control_image=control, width=size[0], height=size[1],
                    strength=.65, controlnet_conditioning_scale=.75, guidance_scale=6.5,
                    num_inference_steps=steps,
                    generator=torch.Generator(device='cpu').manual_seed(request.seed),
                    callback_on_step_end=callback,
                ).images[0]
            parameters = dict(
                base_model=settings.base_model, controlnet=settings.controlnet_model,
                seed=request.seed, steps=steps, strength=.65,
                controlnet_conditioning_scale=.75, guidance_scale=6.5,
                inference_size=size, structured_prompt=prompt, negative_prompt=NEGATIVE,
                architecture_guaranteed=False, catalog_prices_verified=False,
            )
            return output, parameters
