import cv2
import numpy as np
from PIL import Image

from ..core.errors import ServiceError


class LamaInpainting:
    def __init__(self, settings):
        self.settings = settings
        self.model = None
        self.model_device = None

    def inpaint(self, image, mask):
        import torch

        image = image.convert('RGB')
        mask = mask.convert('L').point([0] * 128 + [255] * 128)
        if image.size != mask.size or not mask.getbbox():
            raise ServiceError(422, 'invalid_mask', 'Mask must select pixels and match the image dimensions.')

        ratio = min(1, self.settings.lama_image_side / max(image.size))
        size = tuple(max(1, round(d * ratio)) for d in image.size)
        rgb = np.asarray(image)
        selected = np.asarray(mask)
        if size != image.size:
            # Area sampling limits color bleed across the mask edge. Float
            # coverage keeps small selected regions from rounding to zero.
            rgb = cv2.resize(rgb, size, interpolation=cv2.INTER_AREA)
            selected = cv2.resize(selected.astype(np.float32), size, interpolation=cv2.INTER_AREA)
        rgb = rgb.astype(np.float32) / 255
        selected = selected > 0
        width, height = size
        pad = ((0, -height % 8), (0, -width % 8))
        rgb = np.pad(rgb, (*pad, (0, 0)), mode='edge')
        selected = np.pad(selected, pad, mode='edge')
        image_tensor = torch.from_numpy(rgb).permute(2, 0, 1).unsqueeze(0).contiguous()
        mask_tensor = torch.from_numpy(selected.astype(np.float32))[None, None]

        requested_device = self.settings.lama_device
        device = requested_device if torch.cuda.is_available() else 'cpu'
        fallback = 'cuda_unavailable' if requested_device != device else None
        try:
            result = self._predict(image_tensor, mask_tensor, device)
        except (torch.cuda.OutOfMemoryError, RuntimeError, torch.jit.Error) as error:
            message = str(error).lower()
            memory_error = isinstance(error, torch.cuda.OutOfMemoryError) or any(
                token in message for token in ('out of memory', 'cufft_alloc_failed', 'cudnn_status_alloc_failed')
            )
            if device != 'cuda' or not memory_error:
                if device == 'cuda':
                    self.model = self.model_device = None
                    torch.cuda.empty_cache()
                raise
            fallback = 'cuda_out_of_memory'

        # Run after leaving the exception handler so failed CUDA tensors are freed.
        if fallback == 'cuda_out_of_memory':
            self.model = self.model_device = None
            torch.cuda.empty_cache()
            device = 'cpu'
            result = self._predict(image_tensor, mask_tensor, device)
        elif device == 'cuda':
            self.model.to('cpu')
            self.model_device = 'cpu'
            torch.cuda.empty_cache()

        pixels = result[0, :, :height, :width].permute(1, 2, 0).numpy()
        if not np.isfinite(pixels).all():
            raise RuntimeError('LaMa returned non-finite pixels')
        prediction = Image.fromarray(np.rint(pixels.clip(0, 1) * 255).astype(np.uint8))
        cleaned = Image.composite(prediction.resize(image.size, Image.Resampling.LANCZOS), image, mask)
        return cleaned, dict(model='big-lama', device=device, fallback=fallback,
                             inference_size=size, unmasked_pixels_preserved=True)

    def _predict(self, image, mask, device):
        import torch

        with torch.inference_mode():
            if self.model is None:
                self.model = torch.jit.load(str(self.settings.lama_checkpoint), map_location='cpu').eval()
                self.model_device = 'cpu'
            if self.model_device != device:
                self.model.to(device)
                self.model_device = device
            return self.model(image.to(device), mask.to(device)).cpu()
