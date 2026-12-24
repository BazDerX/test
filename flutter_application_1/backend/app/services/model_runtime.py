import gc
import importlib.util
import threading
from pathlib import Path
from ..core.errors import ServiceError


class ModelRuntime:
    def __init__(self, settings):
        self.settings = settings
        self.lock = threading.Lock()
        self.predictor = None
        self.pipeline = None
        self.pipeline_kind = None

    def generation_model_path(self, model, filename):
        path = Path(model)
        if (path / filename).is_file():
            return path
        from huggingface_hub import try_to_load_from_cache
        from huggingface_hub.utils import HFValidationError

        cache = self.settings.hf_home
        try:
            cached = try_to_load_from_cache(
                model, filename, cache_dir=cache / 'hub' if cache else None,
            )
        except HFValidationError:
            return None
        return Path(cached).parent if isinstance(cached, str) else None

    def generation_models(self):
        return (
            self.generation_model_path(self.settings.base_model, 'model_index.json'),
            self.generation_model_path(self.settings.controlnet_model, 'config.json'),
        )

    def generation_ready(self):
        if not all(importlib.util.find_spec(package) is not None for package in
                   ('transformers', 'accelerate', 'huggingface_hub')):
            return False
        if not all(self.generation_models()):
            return False
        try:
            self.diffusion_device('generation')
        except (ServiceError, ImportError, OSError, RuntimeError):
            return False
        return True

    def capabilities(self):
        cfg = self.settings
        torch = importlib.util.find_spec('torch') is not None
        diffusion = torch and importlib.util.find_spec('diffusers') is not None
        removal_ready = (
            torch and cfg.lama_checkpoint.is_file() if cfg.removal_backend == 'lama'
            else diffusion and Path(cfg.inpaint_model, 'model_index.json').is_file()
        )
        return dict(
            segmentation=cfg.segmentation_enabled and torch and importlib.util.find_spec('sam2') is not None and Path(cfg.sam_checkpoint).is_file(),
            removal=cfg.removal_enabled and removal_ready,
            generation=cfg.generation_enabled and diffusion and self.generation_ready(),
            speech=False, inference_verified=False,
        )

    def require(self, capability):
        if not self.capabilities().get(capability, False):
            raise ServiceError(503, f'{capability}_unavailable', 'Шаардлагатай AI загвар эсвэл жин холбогдоогүй байна. Серверийн тохиргоог шалгана уу.')

    def diffusion_device(self, kind):
        import torch
        cfg = self.settings
        if cfg.device == 'cuda':
            if not torch.cuda.is_available():
                raise ServiceError(503, 'gpu_unavailable', 'CUDA GPU серверт боломжгүй байна.')
            if kind == 'generation':
                # GTX 16xx produced non-finite diffusion output in FP16. Use FP32 on pre-Ampere GPUs.
                return 'cuda', torch.float16 if torch.cuda.get_device_capability()[0] >= 8 else torch.float32
            total = torch.cuda.get_device_properties(0).total_memory / 1024**3
            if total < cfg.min_diffusion_vram_gb:
                raise ServiceError(503, 'insufficient_vram', 'SDXL ажиллуулах GPU санах ой хүрэлцэхгүй байна. Илүү их VRAM-тай сервер тохируулна уу.')
            return 'cuda', torch.float16
        if not cfg.diffusion_cpu_allowed:
            raise ServiceError(503, 'cpu_inference_disabled', 'CPU дээр зураг боловсруулах тохиргоо идэвхгүй байна.')
        return 'cpu', torch.float32

    def get_pipeline(self, kind):
        self.require('generation' if kind == 'generation' else 'removal')
        device, dtype = self.diffusion_device(kind)
        self.offload_sam()
        if self.pipeline_kind == kind:
            return self.pipeline
        self.release_diffusion()
        if kind == 'generation':
            import torch
            from diffusers import (
                ControlNetModel, DPMSolverMultistepScheduler,
                StableDiffusionControlNetImg2ImgPipeline,
            )
            base, controlnet = self.generation_models()
            try:
                control = ControlNetModel.from_pretrained(
                    str(controlnet), torch_dtype=dtype, local_files_only=True,
                )
                pipeline = StableDiffusionControlNetImg2ImgPipeline.from_pretrained(
                    str(base), controlnet=control, torch_dtype=dtype,
                    local_files_only=True, use_safetensors=True,
                )
            except OSError as error:
                raise ServiceError(
                    503, 'generation_unavailable',
                    'SD 1.5 эсвэл ControlNet загварын файлуудыг ачаалж чадсангүй.',
                ) from error
            if (control.config.cross_attention_dim != pipeline.unet.config.cross_attention_dim
                    or control.config.block_out_channels != pipeline.unet.config.block_out_channels
                    or pipeline.text_encoder.config.hidden_size != pipeline.unet.config.cross_attention_dim):
                raise ServiceError(503, 'incompatible_models', 'ControlNet болон үндсэн загвар тохирохгүй байна.')
            pipeline.scheduler = DPMSolverMultistepScheduler.from_config(
                pipeline.scheduler.config, algorithm_type='dpmsolver++', solver_order=2,
            )
            pipeline.enable_vae_slicing()
            pipeline.enable_vae_tiling()
            if device == 'cuda' and dtype == torch.float32:
                pipeline.enable_sequential_cpu_offload()
            elif device == 'cuda':
                # Do not keep the CLIP safety checker resident during denoising.
                pipeline._exclude_from_cpu_offload = []
                pipeline.model_cpu_offload_seq = 'text_encoder->unet->vae->safety_checker'
                pipeline.enable_model_cpu_offload()
        else:
            from diffusers import StableDiffusionXLInpaintPipeline
            pipeline = StableDiffusionXLInpaintPipeline.from_pretrained(self.settings.inpaint_model, torch_dtype=dtype, local_files_only=True, use_safetensors=True)
            pipeline.enable_attention_slicing()
            pipeline.enable_vae_tiling()
            if device == 'cuda':
                pipeline.enable_model_cpu_offload()
            else:
                pipeline.to('cpu')
        self.pipeline, self.pipeline_kind = pipeline, kind
        return pipeline

    def offload_sam(self):
        if self.predictor is not None and self.predictor.device.type == 'cuda':
            import torch
            self.predictor.reset_predictor()
            self.predictor.model.to('cpu')
            torch.cuda.empty_cache()

    def release_diffusion(self):
        if self.pipeline is not None:
            import torch
            self.pipeline = self.pipeline_kind = None
            gc.collect()
            if torch.cuda.is_available():
                torch.cuda.empty_cache()
