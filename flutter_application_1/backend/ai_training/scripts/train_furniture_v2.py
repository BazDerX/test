"""Fine-tune the four-class Furniture_2 subset on CUDA."""
import argparse
from pathlib import Path

import torch
from ultralytics import YOLO

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--imgsz", type=int, default=416)
    parser.add_argument("--name", default="furniture_v2")
    args = parser.parse_args()
    if not torch.cuda.is_available():
        raise SystemExit("CUDA is unavailable")
    project = ROOT / "runs" / "segmentation"
    if (project / args.name).exists():
        raise SystemExit("Run directory already exists. Use --name for a fresh run.")
    
    YOLO(str(ROOT / "yolo11n-seg.pt")).train(
        data=str(ROOT / "datasets" / "furniture_ready" / "data.yaml"),
        epochs=10, imgsz=args.imgsz, batch=1, device=0, workers=0,
        amp=False, cache=False, seed=42, plots=False,
        project=str(project), name=args.name,
    )


if __name__ == "__main__":
    main()
