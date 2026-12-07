
import os
import sys
from pathlib import Path

import cv2
import numpy as np
import torch
from PIL import Image, ImageOps
from diffusers import (
    ControlNetModel,
    StableDiffusionControlNetImg2ImgPipeline,
)

os.environ.setdefault("HF_HOME", r"D:\SANAA_AI_Models")

# Өрөөний зураг
image_path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("empty_room.png")
image = ImageOps.exif_transpose(Image.open(image_path)).convert("RGB")

# GTX 1650 4GB: жижиг хэмжээгээр эхлэх
scale = min(448 / image.width, 448 / image.height)
w = max(256, round(image.width * scale / 8) * 8)
h = max(256, round(image.height * scale / 8) * 8)
image = image.resize((w, h))

# Canny ирмэгийн зураг
rgb = np.array(image)
gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
edges = cv2.Canny(gray, 100, 200)
control_image = Image.fromarray(
    np.stack([edges] * 3, axis=-1)
)

output_dir = Path("generation_controlnet_test")
output_dir.mkdir(exist_ok=True)
control_image.save(output_dir / "canny.png")

print("ControlNet model ачаалж байна...")

controlnet = ControlNetModel.from_pretrained(
    "lllyasviel/control_v11p_sd15_canny",
    torch_dtype=torch.float32,
)

pipe = StableDiffusionControlNetImg2ImgPipeline.from_pretrained(
    "stable-diffusion-v1-5/stable-diffusion-v1-5",
    controlnet=controlnet,
    torch_dtype=torch.float32,
    use_safetensors=True,
)

# GPU санах ой бага ашиглах
pipe.enable_sequential_cpu_offload()
pipe.enable_vae_slicing()

prompt = (
    "Photorealistic Scandinavian bedroom interior, "
    "one elegant wooden bed with white bedding, "
    "small bedside table, warm beige colors, "
    "natural daylight, realistic interior photography"
)

negative_prompt = (
    "distorted furniture, warped walls, duplicate beds, "
    "floating objects, extra windows, blurry, cartoon"
)

print("ControlNet AI generation эхэллээ...")

with torch.inference_mode():
    result = pipe(
        prompt=prompt,
        negative_prompt=negative_prompt,
        image=image,
        control_image=control_image,
        strength=0.65,
        controlnet_conditioning_scale=0.75,
        guidance_scale=6.5,
        num_inference_steps=20,
        generator=torch.Generator(device="cpu").manual_seed(42),
    ).images[0]

result.save(output_dir / "result.png")
print("Generated:", (output_dir / "result.png").resolve())
