from threading import Lock
from types import SimpleNamespace

import pytest
from PIL import Image

from app.core.errors import ServiceError
from app.models.schemas import GenerateRequest
from app.services.interior_generation_service import InteriorGenerationService, prepare_images
from app.services.prompt_builder import build_prompt, negative_prompt, prompt_inputs, NEGATIVE


def prompt(text):
    return build_prompt(GenerateRequest(room_id='r', prompt=text))


@pytest.mark.parametrize('text,expected', [
    ('Бараан ногоон хилэн буйдан, цагаан гантиг кофены ширээтэй орчин үеийн зочны өрөө.',
     ['dark green velvet sofa', 'white marble coffee table', 'modern living room']),
    ('Шаргал буйдан, царсан тавилга, тасалгааны ургамалтай Скандинав зочны өрөө.',
     ['beige sofa', 'oak furniture', 'indoor plants', 'Scandinavian living room']),
    ('Хар буйдан, дугуй модон ширээтэй минималист зочны өрөө.',
     ['black sofa', 'round wooden table', 'minimalist living room']),
    ('Цэлгэр энгийн буйдан, дугуй модон ширээтэй, гэрэлтэй, тухтай зочны өрөө болгоорой. Цонх болон шалыг хэвээр үлдээ.',
     ['sofa', 'round wooden table', 'window and floor keep unchanged']),
    ('Модон ор, цагаан хөнжил, зөөлөн гэрэлтэй тухтай унтлагын өрөө.', ['bedroom', 'white duvet']),
])
def test_mongolian(text, expected):
    effective = prompt(text)
    for term in expected:
        assert term in effective


def test_custom_instructions_override_conflicting_presets():
    text = 'Modern bedroom with black velvet furniture and dim lighting.'
    result = prompt(text)
    assert result.startswith(text)
    for conflict in ('Scandinavian', 'beige', 'living room', 'natural daylight'):
        assert conflict not in result
    default = prompt('Add a reading chair')
    assert all(term in default for term in ('living room', 'Scandinavian', 'beige'))


def test_unknown_words_are_reported():
    with pytest.raises(ServiceError, match='үлтаних'):
        prompt('Хар буйдан үлтаних')


def test_control_size_and_color():
    original = Image.new('RGB', (1167, 807), (40, 20, 80))
    source, control = prepare_images(original, 608)
    assert source.size == control.size == (608, 424)
    assert source.getpixel((0, 0)) == (40, 20, 80)
    assert control.getbbox() is None
    assert prepare_images(Image.new('RGB', (256, 192)), 608)[0].size == (256, 192)


def test_padding_preserves_original_geometry():
    image = Image.new('RGB', (105, 71), 'white')
    image.putpixel((44, 18), (3, 4, 5))
    source, control = prepare_images(image, 608)
    assert source.size == control.size == (112, 72)
    assert source.getpixel((47, 18)) == (3, 4, 5)


def test_negative_prompt_does_not_block_requested_text():
    assert 'text' not in negative_prompt(prompt('A wall with text on it'))
    assert 'watermark' in negative_prompt(prompt('A room with green plants'))


@pytest.mark.parametrize('response', ['source', 'black', 'blocked'])
def test_invalid_result_does_not_complete(response):
    torch = pytest.importorskip('torch')
    from app.core.config import Settings

    class Tokenizer:
        model_max_length = 77

        def __call__(self, text, **kwargs):
            return SimpleNamespace(input_ids=text.split())

    class Pipe:
        tokenizer = Tokenizer()
        scheduler = object()
        unet = SimpleNamespace(dtype=torch.float32)

        def __call__(self, **kwargs):
            image = kwargs['image']
            assert kwargs['prompt'].startswith('A bright room')
            assert kwargs['control_image'].size == image.size
            if response == 'black':
                image = Image.new('RGB', image.size)
            return SimpleNamespace(images=[image], nsfw_content_detected=[response == 'blocked'])

    runtime = SimpleNamespace(lock=Lock(), settings=Settings(_env_file=None, device='cpu'),
                              get_pipeline=lambda _: Pipe())
    service = InteriorGenerationService(runtime)
    request = GenerateRequest(room_id='r', prompt='A bright room')
    with pytest.raises(ServiceError) as error:
        service.generate(Image.new('RGB', (256, 128), 'white'), request, lambda *_: None)
    assert error.value.code == ('generation_filtered' if response == 'blocked' else 'invalid_generation')


def test_oom_unloads_pipeline_and_reports_error(monkeypatch):
    torch = pytest.importorskip('torch')
    released = []
    runtime = SimpleNamespace(lock=Lock(), release_diffusion=lambda: released.append(True))
    service = InteriorGenerationService(runtime)

    def fail(*args):
        raise torch.cuda.OutOfMemoryError('simulated')

    monkeypatch.setattr(service, '_run', fail)
    with pytest.raises(ServiceError) as error:
        service.generate(None, None, None)
    assert error.value.code == 'generation_oom'
    assert released == [True]
    assert not runtime.lock.locked()


def test_long_prompt_reaches_encoder_without_cutting_tail():
    torch = pytest.importorskip('torch')

    class Tokenizer:
        model_max_length = 77
        bos_token_id, eos_token_id, pad_token_id = 1, 2, 2

        def __call__(self, text, **kwargs):
            return SimpleNamespace(input_ids=[ord(c) for c in text])

    pipe = SimpleNamespace(tokenizer=Tokenizer(), _execution_device='cpu',
                           text_encoder=lambda rows: (rows.unsqueeze(-1),))
    inputs, tokens, chunks = prompt_inputs(pipe, 'a' * 150 + 'Z', NEGATIVE)
    assert (tokens, chunks) == (151, 3)
    assert inputs['prompt_embeds'].shape == inputs['negative_prompt_embeds'].shape
    assert inputs['prompt_embeds'][0, 155, 0] == ord('Z')
    with pytest.raises(ServiceError):
        prompt_inputs(pipe, 'x' * 601, NEGATIVE)
