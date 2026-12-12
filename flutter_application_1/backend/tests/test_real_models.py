import os
import importlib.util
import io
import time
from pathlib import Path
import pytest
from fastapi.testclient import TestClient
from PIL import Image
from app.core.config import Settings
from app.main import create_app
from app.services.model_runtime import ModelRuntime
from app.services.segmentation_service import ObjectSegmentationService


@pytest.mark.skipif(os.environ.get('SANAA_TEST_MODELS') != '1', reason='Explicit opt-in required for actual model inference')
def test_real_sam_preserves_mask_dimensions():
    cfg = Settings(segmentation_enabled=True)
    if not Path(cfg.sam_checkpoint).is_file() or importlib.util.find_spec('sam2') is None:
        pytest.skip('SAM 2 checkpoint/package missing')
    image = Image.open('../assets/images/room_input.png').convert('RGB')
    runtime = ModelRuntime(cfg)
    service = ObjectSegmentationService(runtime)
    mask, score = service.segment(image, point=(180, 145))
    assert mask.size == image.size
    assert mask.getbbox() is not None
    assert set(mask.getdata()) <= {0, 255}
    # This is a model confidence, not a measured ground-truth accuracy score.
    assert 0 <= score <= 1
    predictor = runtime.predictor
    service.segment(image, box=(105, 110, 250, 195))
    assert runtime.predictor is predictor


@pytest.mark.skipif(os.environ.get('SANAA_TEST_GENERATION') != '1',
                    reason='Explicit opt-in required for actual generation')
def test_real_generation_endpoint(tmp_path):
    settings = Settings(data_dir=tmp_path, api_tokens='generation-test',
                        generation_enabled=True, device='cuda', _env_file=None)
    with TestClient(create_app(settings)) as client:
        client.headers['Authorization'] = 'Bearer generation-test'
        assert client.get('/health').json()['capabilities']['generation']
        path = Path(__file__).resolve().parents[1] / 'empty_room.png'
        upload = client.post('/api/rooms', files={
            'file': ('room.png', path.read_bytes(), 'image/png'),
        })
        assert upload.status_code == 201, upload.text
        room = upload.json()
        response = client.post('/api/generate', json={
            'room_id': room['room_id'], 'image_id': room['image']['id'],
            'room_type': 'bedroom', 'style': 'scandinavian', 'palette': 'beige',
            'prompt': 'A wooden bed with white bedding and a small bedside table.',
            'seed': 42,
        })
        assert response.status_code == 202, response.text
        job = response.json()
        assert job['status'] == 'queued'
        deadline = time.monotonic() + 900
        while job['status'] in {'queued', 'running'} and time.monotonic() < deadline:
            time.sleep(1)
            response = client.get(f"/api/jobs/{job['id']}")
            assert response.status_code == 200, response.text
            job = response.json()
        assert job['status'] == 'completed', job
        result = client.get(f"/api/images/{job['output_image_id']}")
        assert result.status_code == 200
        assert result.headers['content-type'] == 'image/png'
        with Image.open(io.BytesIO(result.content)) as image:
            assert image.size == tuple(job['parameters']['inference_size'])
            assert image.convert('RGB').getextrema() != ((0, 0),) * 3
