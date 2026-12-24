import secrets
from pathlib import Path
from typing import Literal
from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix='SANAA_', env_file='.env', extra='ignore')
    data_dir: Path = Path('data')
    api_tokens: str = ''
    cors_origins: str = 'http://localhost:5188,http://127.0.0.1:5188'
    cors_allow_loopback: bool = False
    max_upload_bytes: int = 30 * 1024 * 1024
    max_pixels: int = 40_000_000
    furniture_detection_enabled: bool = False
    segmentation_enabled: bool = False
    sam_checkpoint: str = 'models/sam2.1_hiera_tiny.pt'
    sam_config: str = 'configs/sam2.1/sam2.1_hiera_t.yaml'
    removal_enabled: bool = False
    generation_enabled: bool = False
    base_model: str = 'stable-diffusion-v1-5/stable-diffusion-v1-5'
    controlnet_model: str = 'lllyasviel/control_v11p_sd15_canny'
    hf_home: Path | None = Field(None, validation_alias='HF_HOME')
    generation_image_side: int = Field(608, ge=256, le=1024)
    generation_inference_steps: int = Field(25, ge=25, le=40)
    generation_strength: float = Field(.82, ge=.65, le=.85)
    generation_guidance: float = Field(7.5, ge=6.5, le=8.5)
    generation_control_scale: float = Field(.70, ge=.4, le=.8)
    inpaint_model: str = 'models/sdxl-inpainting'
    removal_backend: Literal['sdxl', 'lama'] = 'lama'
    lama_checkpoint: Path = Path('models/big-lama.pt')
    lama_device: Literal['cpu', 'cuda'] = 'cuda'
    lama_image_side: int = Field(768, ge=64)
    device: str = 'cpu'
    sam_device: str = 'cpu'
    min_diffusion_vram_gb: float = 8
    diffusion_cpu_allowed: bool = False
    inference_steps: int = 25
    image_side: int = 768
    asset_retention_days: int = 30

    @field_validator('cors_origins')
    @classmethod
    def reject_wildcard_origin(cls, value: str) -> str:
        if any(origin.strip() == '*' for origin in value.split(',')):
            raise ValueError('Set SANAA_CORS_ORIGINS to explicit origins')
        return value

    def tokens(self) -> list[str]:
        if self.api_tokens:
            return [t.strip() for t in self.api_tokens.split(',') if t.strip()]
        self.data_dir.mkdir(parents=True, exist_ok=True)
        token_file = self.data_dir / '.dev-token'
        if not token_file.exists():
            token_file.write_text(secrets.token_urlsafe(32), encoding='utf-8')
        return [token_file.read_text(encoding='utf-8').strip()]
