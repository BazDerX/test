# SANAA local-model backend

This implementation uses actual uploaded photos and local pretrained models. It has no commercial image-API fallback and never returns reference screenshots as generated output. Core API operations work without model weights; inference endpoints return structured HTTP 503 errors when their configured model is missing.

## Setup

Use Python 3.11. From `backend/`:

```powershell
python -m venv .venv
.venv/Scripts/python -m pip install -r requirements.txt
Copy-Item .env.example .env
.venv/Scripts/python -m uvicorn main:app --host 127.0.0.1 --port 8000 --workers 1
```

On Linux use `.venv/bin/python`. On this workspace Python was installed into `../.tools/python/`, and `.venv` has already been created. First startup generates `data/.dev-token` if `SANAA_API_TOKENS` is empty. Treat this file as a credential; do not commit it. Supply `Authorization: Bearer <token>` on every `/api/` request. `/health` and `/docs` are public. Multiple comma-separated tokens create separate asset/project namespaces. The existing Flutter mock login is **not** production authentication. For deployment use proper short-lived user authentication and map identities to namespaces.

## Flutter connection

### Run AI interior generation on Windows

Use the existing CUDA packages with the project's Python 3.11. On this machine the virtual environment launcher can point at an unavailable Microsoft Store Python.

```powershell
Set-Location 'D:\Downloads\test\flutter_application_1\backend'
$env:PYTHONPATH = (Resolve-Path .\.venv_gpu\Lib\site-packages).Path
$py = '..\.tools\python\python.exe'
$env:SANAA_CORS_ORIGINS = 'http://localhost:5188,http://127.0.0.1:5188'
$env:SANAA_CORS_ALLOW_LOOPBACK = 'true'
$env:SANAA_FURNITURE_DETECTION_ENABLED = 'true'
$env:SANAA_SEGMENTATION_ENABLED = 'true'
$env:SANAA_SAM_DEVICE = 'cuda'
$env:SANAA_REMOVAL_ENABLED = 'true'
$env:SANAA_REMOVAL_BACKEND = 'lama'
$env:SANAA_LAMA_DEVICE = 'cuda'
$env:SANAA_LAMA_IMAGE_SIDE = '768'
$env:SANAA_GENERATION_ENABLED = 'true'
$env:SANAA_DEVICE = 'cuda'
$env:HF_HOME = 'D:\SANAA_AI_Models'
$env:SANAA_BASE_MODEL = 'stable-diffusion-v1-5/stable-diffusion-v1-5'
$env:SANAA_CONTROLNET_MODEL = 'lllyasviel/control_v11p_sd15_canny'
$env:SANAA_GENERATION_IMAGE_SIDE = '448'
$env:SANAA_GENERATION_INFERENCE_STEPS = '20'
& $py -m uvicorn main:app --host 127.0.0.1 --port 8081 --workers 1
```

Generation defaults to disabled. These environment variables override existing `.env` values, including older SDXL generation paths. Repository IDs resolve to snapshots already present under `HF_HOME/hub`. Both model settings also accept local Diffusers directories. FastAPI loads the models on the first generation job and uses local files only. Review `GET /health` for configured availability. To verify real CUDA inference in the FastAPI app without starting a second server:

```powershell
$env:SANAA_TEST_GENERATION = '1'
& $py -m pytest -q tests/test_real_models.py -k real_generation_endpoint
```

From a second PowerShell window, build and serve the web app for Microsoft Edge. If `SANAA_API_TOKENS` is configured, use one of its tokens in the local Dart defines.

```powershell
Set-Location 'D:\Downloads\test\flutter_application_1'
$url = 'http://127.0.0.1:8081'
$token = (Get-Content -Raw .\backend\data\.dev-token).Trim()
New-Item -ItemType Directory -Force .tools | Out-Null
@{ SANAA_API_URL = $url; SANAA_API_TOKEN = $token } |
  ConvertTo-Json -Compress | Set-Content -Encoding Ascii .tools/flutter-local.json
$flutter = 'C:\Users\user\develop\flutter\bin\flutter.bat'
& $flutter build web --no-pub --no-web-resources-cdn --dart-define-from-file=.tools/flutter-local.json
if ($LASTEXITCODE -ne 0) { throw 'Flutter Web build failed' }
& .\.tools\python\python.exe -m http.server 5188 --bind 127.0.0.1 --directory build/web
```

Open `http://127.0.0.1:5188/#/room-design` in Edge. For the Android emulator set the API URL to `http://10.0.2.2:8081` and use the device ID shown by `flutter devices`. For a physical device, bind FastAPI to the computer's LAN interface and use its LAN URL.

```powershell
& $flutter run -d edge --web-port=5188 --dart-define-from-file=.tools/flutter-local.json
& $flutter devices
& $flutter run -d emulator-5554 --dart-define=SANAA_API_URL=http://10.0.2.2:8081 "--dart-define=SANAA_API_TOKEN=$token"
```

After confirming a room photo, select **AI-аар интерьер үүсгэх**. Choose a style and palette, enter a description, and press **Шинэ интерьер үүсгэх**. Generation uses the original photo. The result screen opens after the job completes and Flutter downloads the PNG.

With SAM 2, LaMa and generation enabled, the live Flutter test checks that two prompts produce different images from the same original and seed. It saves a generated project and exercises removal independently. Run from the project root:

```powershell
& $flutter test --no-pub test/ai_live_backend_test.dart --dart-define=SANAA_LIVE_TEST=true --dart-define=SANAA_LIVE_GENERATION=true --dart-define=SANAA_TEST_API_URL=http://127.0.0.1:8081 --dart-define=SANAA_TEST_TOKEN_FILE=backend/data/.dev-token
```

For manual placement, choose **Өөрөө тавилга байрлуулах** and then **Арилгах тавилга сонгох**. **Тавилга санал болгох** uses the existing YOLO model to suggest a SAM 2 box. You can also select a point or box and refine the mask with the brush and eraser. Confirm the selection to run LaMa and compare the result. If the room is empty, use **Өрөө хоосон · Байрлуулах руу**. Both paths open the placement editor from **Тавилга байрлуулах**.

For a large bed, use **SAM хүрээ** to cover the headboard, pillows, mattress and frame. The margin options are 0, 8, 16 and 24 pixels at an image width of 1024 pixels. **Эцсийн маскыг харах, засах** shows the backend-computed mask. Paint missed furniture and shadows and erase overlap with neighboring objects or architectural details. Confirming this edited preview bakes in the margin and resets further dilation to 0. After removal, **Тавилга байрлуулах** opens the existing Flutter Web placement editor.

LaMa preserves source dimensions and copies the source pixels outside the final mask exactly. Use `SANAA_LAMA_IMAGE_SIDE=576` for lower inference memory use, or `SANAA_LAMA_DEVICE=cpu` to run on CPU. A CUDA out-of-memory error triggers a CPU retry at the configured resolution. Large masked regions can still have soft textures and incomplete wall or floor lines.

### API configuration

Create an ignored local JSON file, for example `.tools/flutter-local.json`, containing `SANAA_API_URL` and `SANAA_API_TOKEN`; use `flutter run --dart-define-from-file=.tools/flutter-local.json`. Never add AI-provider credentials to Flutter. This token is a development backend credential, not a private provider API key.

For local Flutter Web development, start FastAPI with `SANAA_CORS_ALLOW_LOOPBACK=true` to accept HTTP origins on `localhost` and `127.0.0.1` at variable ports, including `http://localhost:62000`. Restart FastAPI after changing the setting. For production, keep `SANAA_CORS_ALLOW_LOOPBACK=false` (the default) and set `SANAA_CORS_ORIGINS` to the comma-separated list of deployed frontend origins, with scheme and port where applicable.

- Chrome on the server machine: `http://127.0.0.1:8000`; allow its exact origin in `SANAA_CORS_ORIGINS` (default app port 5188).
- Android emulator: `http://10.0.2.2:8000`. Android debug builds allow cleartext HTTP; release builds should use HTTPS.
- Physical Android: bind the server to `0.0.0.0`, use its LAN hostname/IP, and explicitly allow the local port in the host firewall. No firewall rules are changed by this project.
- iOS simulator: `http://localhost:8000`. A physical iPhone needs a reachable local `.local` hostname with local-network permission or a valid HTTPS endpoint. ATS local-network access is configured, not unrestricted HTTP access. Prefer HTTPS for remote hosts.

Camera capture stays local. Flutter uploads the photo when the user starts generation or opens the removal tools. An empty room can proceed to placement with its local image. Source photos, cleaned images and masks stay distinct. Accepted mask IDs are validated against both the owning room and source image revision. Native drafts persist image paths and settings. Web drafts also store image bytes and are subject to browser storage quota.

## Model installation and compatibility

`models.lock.json` records the legacy checkpoints. The generation repository IDs are listed above. The CPU environment includes Torch 2.6.0+cpu, torchvision 0.21.0+cpu, Diffusers 0.35.1 and Transformers 4.56.2. `requirements-resolved.txt` records that environment.

```powershell
# CPU SAM test environment; use the CUDA Torch wheel on a GPU server instead.
.venv/Scripts/python -m pip install torch==2.6.0 torchvision==0.21.0 --index-url https://download.pytorch.org/whl/cpu
.venv/Scripts/python -m pip install -r requirements-ai.txt
.venv/Scripts/python -m pip install wheel
$env:SAM2_BUILD_CUDA='0'
.venv/Scripts/python -m pip install --no-build-isolation 'git+https://github.com/facebookresearch/sam2.git@2b90b9f5ceec907a1c18123530e92e794ad901a4'
.venv/Scripts/python scripts/download_models.py sam2
```

Set `SANAA_SEGMENTATION_ENABLED=true`. SAM 2.1 Hiera tiny must use `configs/sam2.1/sam2.1_hiera_t.yaml`, not an unrelated SAM/SAM 2 configuration. It is cached once per worker. CPU is the default SAM device to avoid competing with diffusion VRAM. The optional CUDA postprocessing extension is disabled; the real image-predictor inference still runs.

If the existing SD 1.5 snapshots are missing, review the model licenses and populate the cache with the Hugging Face CLI from the AI environment:

```powershell
$env:HF_HOME = 'D:\SANAA_AI_Models'
hf download stable-diffusion-v1-5/stable-diffusion-v1-5
hf download lllyasviel/control_v11p_sd15_canny
```

Generation uses `StableDiffusionControlNetImg2ImgPipeline` in float32 with sequential CPU offload, VAE slicing and a CPU generator seeded from the job request. LaMa is the default removal backend. The optional SDXL inpainting backend uses its own model, settings and VRAM threshold.

References and licenses:

- [Meta SAM 2 source and Apache 2.0 checkpoint licensing](https://github.com/facebookresearch/sam2).
- [Stable Diffusion 1.5 model card](https://huggingface.co/stable-diffusion-v1-5/stable-diffusion-v1-5).
- [ControlNet 1.1 Canny model card](https://huggingface.co/lllyasviel/control_v11p_sd15_canny).
- [SDXL inpainting checkpoint and its model card](https://huggingface.co/diffusers/stable-diffusion-xl-1.0-inpainting-0.1).

Open RAIL licenses include use restrictions; they are not interchangeable with Apache/MIT terms. Retain the downloaded license files. No model is claimed to have been trained from scratch by this application.

## Hardware and limits

The GTX 1650 with 4 GB VRAM ran the FastAPI generation test. SAM 2, LaMa and generation share the inference lock. The worker clears SAM 2 image embeddings after each prediction and offloads SAM 2 before removal or generation. LaMa returns its weights to CPU after use and retries on CPU when CUDA memory is insufficient. Use one backend worker to reuse model instances. The 8 GB threshold applies to optional SDXL inpainting.

`compose.gpu.yaml` and `Dockerfile` provide an unverified remote GPU configuration. Run behind TLS, keep the port private, configure real authentication, model/data volumes and backups, and set a reverse-proxy body limit (31 MB). The Docker image and GPU deployment have not been run here.

The English prompt includes style, palette and room type. User instructions are appended in the entered language within the SD 1.5 CLIP token limit. Canny conditions the Flutter AI workflow on the original photo. Windows, walls and other geometry may change in the generated image.

## API

`/docs` contains the generated OpenAPI schemas.

| Method and route | Behavior |
| --- | --- |
| GET `/health` | Server health and configured model capabilities; not a claim that GPU inference was tested |
| POST `/api/rooms` | Multipart `file`; decode, normalize EXIF orientation, store PNG and compute real brightness/sharpness metrics |
| POST `/api/segment` | JSON `room_id`, optional `image_id`, exactly one `point` or `box` in original pixel coordinates; real SAM mask |
| POST `/api/masks` | Multipart `room_id`, `image_id`, PNG `file`; explicitly manual mask |
| POST `/api/remove-furniture` | JSON room/image, `mask_ids`, seed, dilation; real inpainting and exact original pixels outside the dilated mask |
| POST `/api/generate` | Typed preferences, prompt, seed and optional masks; persist job and return 202 |
| GET `/api/jobs/{id}` | Persisted queued/running/completed/failed/cancelled status; measured denoising-step progress when available |
| POST `/api/jobs/{id}/cancel` | Cooperative cancellation; checked between actual inference steps |
| GET `/api/images/{id}` | Owner-checked PNG; `?overlay=true` returns a transparent green mask visualization |
| POST `/api/projects` | Save only a genuinely completed job and its metadata |
| GET `/api/projects`, GET `/api/projects/{id}` | List/retrieve owner-specific projects |

File contents and decoded pixel limits are validated; filename extensions are not trusted. Metadata uses SQLite WAL and image filenames are generated IDs. Path traversal and cross-owner access are rejected. No walls/geometry are claimed by the image-quality checks. The UI therefore uses neutral guidance.

Development execution is one SQLite queue consumer, one Uvicorn process and a serialized model lock. Queued jobs survive restarts; interrupted running jobs become failed. Cancellation cannot interrupt a checkpoint load immediately, and synchronous removal can continue after a client timeout; retry is safe because the source stays unchanged. For production use a separate durable worker service (for example Celery/RQ), transactional job claiming, per-user quotas, idempotency, storage limits and monitoring. Do not run multiple consumers against this development queue.

`scripts/cleanup.py` lists expired unreferenced/orphan PNG files; `--apply` removes them. It protects saved projects and recorded source/job references. Removing a Flutter selection clears its current state, not archived server files. Retention defaults to 30 days and should be scheduled deliberately. No hidden background deletion is enabled.

### SAM 2 and LaMa bed removal demo

From the backend directory, use the existing GPU Python environment. The downloader checks both checkpoint hashes. The demo runs the existing FastAPI routes in-process with temporary storage for its room and image IDs.

```powershell
$py = '.\.venv_gpu\Scripts\python.exe'
& $py scripts/download_models.py sam2 lama
& $py scripts/removal_demo.py --box 480 450 805 690 `
  --include '752,506 767,454 803,459 803,565 737,518 725,509' `
  --include '482,564 508,565 508,607 482,608' `
  --include '480,554 510,507 538,508 537,548 508,618 480,618' `
  --include '480,657 800,644 804,713 478,714' `
  --include '135,514 265,508 265,550 141,566' `
  --dilation 7 --lama-side 576
```

The demo reads `ai_training/new_room_test.png` and saves `original.png`, `bed_mask.png`, `empty_room.png` and `mask_overlay.png` under `ai_training/runs/removal_demo/`. The saved binary mask records the SAM 2 selection with additions for the headboard, edges, bed shadow and mirror reflection. Removal expands this mask by 7 pixels. Adjust the box or pass `--point X Y` for another SAM 2 prompt. Repeat `--include` and `--exclude` to paint polygons in source pixels. Use `--lama-device cpu` to run LaMa directly on the CPU.

To select LaMa in the running backend, set `SANAA_REMOVAL_ENABLED=true` and `SANAA_REMOVAL_BACKEND=lama`. The default checkpoint is `models/big-lama.pt` and can be overridden with `SANAA_LAMA_CHECKPOINT`. LaMa uses the existing PyTorch installation and retries on CPU if CUDA is unavailable or runs out of memory. It records the device and retry reason in the returned image metadata. Upload an edited mask with `POST /api/masks` for the same room and image, then pass its ID to `POST /api/remove-furniture`. [LaMa source](https://github.com/advimman/lama) · [TorchScript export and input conventions](https://github.com/Sanster/IOPaint/blob/main/iopaint/model/lama.py)

## Verification and experiments

```powershell
.venv/Scripts/python -m pytest -q tests
$env:SANAA_TEST_MODELS='1'
.venv/Scripts/python -m pytest -q tests/test_real_models.py
.venv/Scripts/python scripts/check_models.py
$env:SANAA_SEGMENTATION_ENABLED='true'
.venv/Scripts/python scripts/experiment.py --input ../assets/images/room_input.png --point 180 145 --output data/experiments/sam2-room
```

The experiment saves the real binary mask, overlay, input SHA-256, model confidence and wall-clock time. SAM confidence is **not** ground-truth segmentation accuracy. Add `--ground-truth-mask annotations/room-mask.png` to measure IoU against a manually annotated mask. Add `--generate` only after configuring compatible checkpoints/hardware; it saves an actual generated image, seed, structured prompt, inference settings and a simple before/after pixel comparison. Pixel difference is not aesthetic quality. Compare multiple fixed seeds, manually inspect architecture changes and furniture placement, and record peak VRAM on the GPU host.

Custom application work comprises typed state, access control, persistence, safe image handling, crop-coordinate mapping, brush correction, mask union/dilation, exact unmasked-region compositing, structured prompts, durable jobs, comparison and exports. SAM 2 and diffusion inference are pretrained model capabilities. Future fine-tuning should use consented paired interior images and mask annotations, a held-out room split, a small SDXL LoRA baseline, fixed-seed comparisons and quality/structure assessments. No fine-tuning or training from scratch has been performed.

Optional SDXL removal, remote GPU deployment, native iOS networking/export and the physical mobile camera-to-AI flow still need hardware verification. Modern and classic cards use local example photographs. Speech input is disabled.
