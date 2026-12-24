import logging
import time

import cv2
import numpy as np
from PIL import Image, ImageOps

from ..core.errors import JobCancelled, ServiceError
from .prompt_builder import build_prompt, negative_prompt, prompt_inputs

logger = logging.getLogger('uvicorn.error.interior_generation')


def prepare_images(image, side):
    limit = side // 8 * 8
    source = image.convert('RGB')
    if max(source.size) > limit:
        source = ImageOps.contain(source, (limit, limit), Image.Resampling.LANCZOS)
    if min(source.size) < 64:
        raise ServiceError(422, 'image_too_small', 'Зургийн богино тал 64 пикселээс бага байна.')
    # Match VAE stride without stretching the photo or upscaling small inputs.
    dx, dy = -source.width % 8, -source.height % 8
    if dx or dy:
        source = Image.fromarray(cv2.copyMakeBorder(
            np.asarray(source), dy // 2, dy - dy // 2, dx // 2, dx - dx // 2,
            cv2.BORDER_REPLICATE,
        ))
    gray = cv2.cvtColor(np.asarray(source), cv2.COLOR_RGB2GRAY)
    edges = cv2.Canny(cv2.GaussianBlur(gray, (5, 5), 1.2), 55, 130)
    # Reduce constraints over the furniture zone, keeping upper and perimeter edges.
    w, h = source.size
    edges[int(.56 * h):, int(.12 * w):int(.88 * w)] = 0
    return source, Image.fromarray(edges).convert('RGB')


class InteriorGenerationService:
    def __init__(self, runtime):
        self.runtime = runtime

    def generate(self, image, request, progress):
        import torch

        with self.runtime.lock:
            try:
                return self._run(image, request, progress)
            except torch.cuda.OutOfMemoryError as error:
                self.runtime.release_diffusion()
                raise ServiceError(503, 'generation_oom',
                                   'GPU санах ой хүрэлцэхгүй байна. Бусад GPU програмыг хааж дахин оролдоно уу.') from error
            except JobCancelled:
                # A callback interrupt skips Diffusers' normal offload cleanup.
                self.runtime.release_diffusion()
                raise

    def _run(self, image, request, progress):
        import torch

        start = time.perf_counter()
        cfg = self.runtime.settings
        logger.info('Interior request prompt=%r style=%s room=%s palette=%s',
                    request.prompt, request.style, request.room_type, request.palette)
        prompt = build_prompt(request)
        source, control = prepare_images(image, cfg.generation_image_side)
        cuda = cfg.device == 'cuda'
        if cuda:
            torch.cuda.reset_peak_memory_stats()
        progress(None, 'Загварыг ачаалж байна.')
        pipe = self.runtime.get_pipeline('generation')
        params = dict(
            base_model=cfg.base_model, controlnet=cfg.controlnet_model,
            pipeline=type(pipe).__name__, scheduler=type(pipe.scheduler).__name__,
            device=cfg.device, dtype=str(pipe.unet.dtype),
            seed=request.seed, steps=cfg.generation_inference_steps, strength=cfg.generation_strength,
            controlnet_conditioning_scale=cfg.generation_control_scale, control_guidance_end=.8,
            guidance_scale=cfg.generation_guidance, inference_size=source.size, input_size=image.size,
            original_prompt=request.prompt, structured_prompt=prompt, negative_prompt=negative_prompt(prompt),
            style=request.style, palette=request.palette, room_type=request.room_type,
            architecture_guaranteed=False, catalog_prices_verified=False,
        )

        def callback(pipeline, step, timestep, kwargs):
            params['denoising_steps'] = pipeline.num_timesteps
            progress((step + 1) / pipeline.num_timesteps, 'AI тохижуулалт үүсгэж байна.')
            return kwargs

        progress(None, 'AI тохижуулалт үүсгэж байна.')
        inference_start = time.perf_counter()
        with torch.inference_mode():
            inputs, tokens, chunks = prompt_inputs(pipe, prompt, params['negative_prompt'])
            params.update(prompt_tokens=tokens, clip_chunks=chunks)
            logger.info('Interior generation settings %s', params)
            result = pipe(
                **inputs, image=source, control_image=control, width=source.width, height=source.height,
                strength=params['strength'], controlnet_conditioning_scale=params['controlnet_conditioning_scale'],
                control_guidance_end=params['control_guidance_end'], guidance_scale=params['guidance_scale'],
                num_inference_steps=params['steps'],
                generator=torch.Generator(device='cpu').manual_seed(request.seed),
                callback_on_step_end=callback,
            )
        if cuda:
            torch.cuda.synchronize()
        output = result.images[0]
        if result.nsfw_content_detected and result.nsfw_content_detected[0]:
            raise ServiceError(422, 'generation_filtered', 'Үр дүнг шүүлтүүр хориглолоо. Тайлбараа өөрчилнө үү.')
        if output.getextrema() == ((0, 0),) * 3 or np.array_equal(np.asarray(output), np.asarray(source)):
            raise ServiceError(500, 'invalid_generation', 'Шинэ зураг үүссэнгүй. Дахин оролдоно уу.')
        params.update(
            duration_s=round(time.perf_counter() - inference_start, 3),
            including_load_s=round(time.perf_counter() - start, 3),
            peak_allocated_mib=round(torch.cuda.max_memory_allocated() / 2**20, 1) if cuda else None,
            peak_reserved_mib=round(torch.cuda.max_memory_reserved() / 2**20, 1) if cuda else None,
        )
        logger.info('Interior complete seed=%s seconds=%s allocated_MiB=%s reserved_MiB=%s',
                    request.seed, params['duration_s'], params['peak_allocated_mib'], params['peak_reserved_mib'])
        return output, params
