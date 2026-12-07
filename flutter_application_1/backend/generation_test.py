
import sys
from pathlib import Path

import torch
from PIL import Image, ImageOps
from diffusers import StableDiffusionImg2ImgPipeline

# 1. Турших өрөөний зургийн зам
if len(sys.argv) < 2:
    raise SystemExit(
        'Usage: python generation_test.py "D:\\path\\empty_room.jpg"'
    )

input_path = Path(sys.argv[1])
if not input_path.is_file():
    raise FileNotFoundError(f"Зураг олдсонгүй: {input_path}")

# 2. Зураг бэлтгэх
image = ImageOps.exif_transpose(
    Image.open(input_path)
).convert("RGB")

# 4 GB GPU-д зориулж дүрсний хэмжээг багасгах
scale = min(512 / image.width, 512 / image.height, 1.0)
width = max(256, int(image.width * scale) // 8 * 8)
height = max(256, int(image.height * scale) // 8 * 8)
image = image.resize((width, height))

# 3. Stable Diffusion 1.5 ачаалах
model_id = "stable-diffusion-v1-5/stable-diffusion-v1-5"

pipe = StableDiffusionImg2ImgPipeline.from_pretrained(
    model_id,
    torch_dtype=torch.float32,
    use_safetensors=True,
)

# GPU 4GB тул модель хэсгүүдийг CPU/GPU хооронд шилжүүлэх
pipe.enable_sequential_cpu_offload()
# GPU memory хэрэглээг багасгах
pipe.enable_attention_slicing("max")
pipe.enable_vae_slicing()

# 4. Интерьерийн prompt
prompt = (
    "Realistic Scandinavian bedroom interior, "
    "one large wooden bed with white bedding, "
    "small bedside table, warm beige colors, "
    "natural daylight, realistic furniture proportions, "
    "preserve the original window, walls and floor."
)

negative_prompt = (
    "distorted bed, duplicate furniture, floating objects, "
    "warped walls, extra windows, blurry, cartoon"
)

# 5. Бодит AI generation
print("AI зураг үүсгэж эхэллээ...")

with torch.inference_mode():
    result = pipe(
        prompt=prompt,
        negative_prompt=negative_prompt,
        image=image,
        strength=0.55,
        guidance_scale=7.0,
        num_inference_steps=25,
    ).images[0]

# 6. Зураг хадгалах
output_dir = Path("generation_test")
output_dir.mkdir(exist_ok=True)

output_path = output_dir / "result.png"
result.save(output_path)

print(f"Generated image: {output_path.resolve()}")
