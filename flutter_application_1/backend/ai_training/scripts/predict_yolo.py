"""Example: python scripts/predict_yolo.py path/to/new_room.jpg"""
# 1. Зураг болон жингийн замыг командын мөрөөс авна.
import argparse
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('image', help='Input room JPG or PNG image')
    parser.add_argument('--weights', help='Path to trained best.pt (optional)')
    args = parser.parse_args()

    # 2. Оролтын зураг байгаа эсэхийг загвар ачаалахаас өмнө шалгана.
    root = Path(__file__).resolve().parents[1]
    image_path = Path(args.image).resolve()
    if not image_path.is_file():
        raise SystemExit(f'Image not found: {image_path}')

    # 3. --weights өгвөл тэр файлыг ашиглана. furniture_v2-ийн best.pt-г ингэж заана.
    if args.weights:
        weights_path = Path(args.weights).resolve()
    else:
        # Автомат хайлт зөвхөн sanaa_furniture* туршилтуудаас хамгийн сүүлд
        # өөрчлөгдсөн best.pt файлыг сонгоно.
        candidates = sorted(
            (root / 'runs' / 'segmentation').glob('sanaa_furniture*/weights/best.pt'),
            key=lambda path: path.stat().st_mtime,
        )
        if not candidates:
            raise SystemExit('No trained best.pt. Train first or pass --weights.')
        weights_path = candidates[-1]

    # 4. Замын шалгалт дууссаны дараа YOLO сан болон сургасан жинг ачаална.
    from ultralytics import YOLO
    model = YOLO(str(weights_path))

    # 5. Шинэ зураг дээр тавилга илрүүлж, тэмдэглэгээтэй зургийг хадгална.
    # Төхөөрөмжийг энд заагаагүй тул YOLO өөрөө сонгоно.
    model.predict(
        source=str(image_path),
        imgsz=416,       # Зургийн зорилтот хэмжээ, пикселээр.
        conf=0.25,       # Итгэлцлийн оноо 0.25-аас бага илрүүлэлтийг хасна.
        save=True,
        project=str(root / 'runs' / 'predictions'),
        name='room',
        exist_ok=True,   # room хавтсыг дахин ашиглаж болно.
    )
    print('Output in runs/predictions/room')


if __name__ == '__main__':
    main()
