"""Compare three segmentation checkpoints on the same Furniture_2 holdout."""
# 1. Үнэлгээ, зураг харьцуулах болон тайлан хадгалахад хэрэгтэй сангууд.
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageOps
import torch
from ultralytics import YOLO
from ultralytics.models.yolo.segment import SegmentationValidator

from prepare_furniture_v2 import ALIASES, NAMES, ROOT

# 2. Нэг өгөгдөл дээр суурь загвар болон хоёр сургасан загварыг харьцуулна.
RUNS = ROOT / "runs"
DATASET = ROOT / "datasets" / "furniture_ready"
MODELS = {
    "pretrained": ROOT / "yolo11n-seg.pt",
    "smoke5": RUNS / "segment" / "runs" / "train" / "smoke5" / "weights" / "best.pt",
    "furniture_v2": RUNS / "segmentation" / "furniture_v2" / "weights" / "best.pt",
}


# 3. Загвар бүрийн ангийг бэлтгэлийн үеийн 0–3 дугаарт тааруулна.
def class_mapping(names):
    mapping = {
        native_id: NAMES.index(ALIASES[name.casefold()])
        for native_id, name in names.items()
        if name.casefold() in ALIASES
    }
    if set(mapping.values()) != set(range(len(NAMES))):
        raise ValueError(f"Checkpoint does not cover all four target classes: {mapping}")
    return mapping


class FurnitureValidator(SegmentationValidator):
    def init_metrics(self, model):
        super().init_metrics(model)
        mapping = class_mapping(model.names)
        # Зургийн шошго аль хэдийн 0–3 дугаартай. Өгөгдөл уншигчийг үүсгэсний
        # дараа шүүлтүүр тавьж, зөвхөн загварын таамаглалыг шүүнэ.
        self.args.classes = list(mapping)
        self.names = self.metrics.names = dict(enumerate(NAMES))
        # Хүснэгтийн индекс нь загварын анги, утга нь SANAA анги. -1 бол тохироогүй анги.
        self.class_lookup = torch.full((len(model.names),), -1, device=self.device)
        for native, target in mapping.items():
            self.class_lookup[native] = target

    def postprocess(self, preds):
        predictions = super().postprocess(preds)
        for prediction in predictions:
            prediction["cls"] = self.class_lookup[prediction["cls"].long()].float()
        return predictions


# 4. Эх зураг болон гурван загварын илрүүлэлтийг нэг зурагт зэрэгцүүлнэ.
def save_comparisons(destination, rooms):
    comparisons = destination / "predictions"
    comparisons.mkdir(exist_ok=True)
    panels = {}
    for key, room in rooms.items():
        with Image.open(room) as image:
            panels[key] = [("Original", image.convert("RGB"))]
    keys = {room.name: key for key, room in rooms.items()}
    for name, weight in MODELS.items():
        model = YOLO(str(weight))
        mapping = class_mapping(model.names)
        results = model.predict(
            source=[str(room) for room in rooms.values()],
            imgsz=416,
            batch=1,
            device=0,
            half=False,
            conf=0.25,  # Жишээ зурагт харуулах итгэлцлийн босго.
            iou=0.7,
            classes=list(mapping),
            verbose=False,
            stream=True,  # Зураг бүрийн үр дүнг дарааллаар нь авна.
        )
        for result in results:
            room = keys[Path(result.path).name]
            result.names = {native: NAMES[target] for native, target in mapping.items()}
            rendered = result.plot(pil=True)
            rendered.save(comparisons / f"{room}__{name}.jpg")
            panels[room].append((name, rendered))
    for room, images in panels.items():
        sheet = Image.new("RGB", (960, 780), "#202833")
        draw = ImageDraw.Draw(sheet)
        for i, (label, image) in enumerate(images):
            x, y = (i % 2) * 480, (i // 2) * 390
            draw.text((x + 10, y + 8), label, fill="white")
            fitted = ImageOps.contain(image, (460, 354))
            sheet.paste(fitted, (x + (480 - fitted.width) // 2, y + 28))
        sheet.save(comparisons / f"{room}__comparison.jpg")


def main():
    # 5. --name нь үндсэн загварын туршилтыг сонгоно. Гурван жинг бүгдийг шалгана.
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", default="furniture_v2")
    args = parser.parse_args()
    MODELS["furniture_v2"] = RUNS / "segmentation" / args.name / "weights" / "best.pt"
    destination = RUNS / "evaluations" / args.name
    for weight in MODELS.values():
        if not weight.is_file():
            raise FileNotFoundError(weight)
    destination.mkdir(parents=True, exist_ok=True)

    # 6. Загвар бүрийг ижил тестийн зураг дээр үнэлнэ.
    report = {}
    for name, weight in MODELS.items():
        model = YOLO(str(weight))
        metrics = model.val(
            validator=FurnitureValidator,
            data=str(DATASET / "data.yaml"),
            split="test",   # val() функцэд тестийн 80 зургийг сонгож өгнө.
            imgsz=416,
            batch=1,        # Нэг удаад нэг зураг.
            device=0,       # Эхний CUDA GPU.
            workers=0,      # Зургийг үндсэн процесс уншина.
            half=False,     # FP16 горимыг ашиглахгүй.
            conf=0.001,     # PR муруй тооцоход бага оноотой таамаглалыг ч үлдээнэ.
            iou=0.7,        # Давхардсан хүрээг шүүх NMS-ийн давхцлын босго.
            max_det=300,    # Нэг зурагт үлдээх илрүүлэлтийн дээд тоо.
            plots=False,
            save_json=False,  # YOLO-ийн таамаглалын JSON-ийг тусад нь үүсгэхгүй.
            project=str(destination),
            name=name,
            exist_ok=True,
        )

        # 7. YOLO дүнг терминалд харуулна. Загвар бүрийн дараа metrics.json-ийг шинэчилнэ.
        # box нь хүрээ, seg нь маск. Precision нь илрүүлэлтүүдийн зөв хувь,
        # recall нь бодит объектуудаас олсон хувь. mAP50 нь IoU 0.50 дээрх дундаж AP.
        report[name] = {
            "weights": str(weight),
            "native_to_target": class_mapping(model.names),
            "box_precision": float(metrics.box.mp),
            "box_recall": float(metrics.box.mr),
            "box_map50": float(metrics.box.map50),
            "mask_precision": float(metrics.seg.mp),
            "mask_recall": float(metrics.seg.mr),
            "mask_map50": float(metrics.seg.map50),
            "inference_ms_per_image": float(metrics.speed["inference"]),
            "speed_ms_per_image": metrics.speed,
            "per_class": {NAMES[int(c)]: [float(v) for v in metrics.class_result(i)]
                          for i, c in enumerate(metrics.ap_class_index)},
        }
        (destination / "metrics.json").write_text(json.dumps(report, indent=2), encoding="utf-8")

    # 8. Жишээний нэрсийг samples-аас авч, тэмдэглэгээгүй эх зургаар таамаглуулна.
    # new_room_test.png нь зөвхөн харьцуулалтын зурагт орно.
    candidates = sorted((DATASET / "samples" / "test").iterdir())
    rooms = {"new_room_test": ROOT / "new_room_test.png"}
    rooms.update({f"holdout_{i:02d}": DATASET / "images" / "test" / path.name
                  for i, path in enumerate(candidates, start=1)})
    (destination / "prediction_sources.json").write_text(
        json.dumps({key: str(path) for key, path in rooms.items()}, indent=2), encoding="utf-8")
    save_comparisons(destination, rooms)


if __name__ == "__main__":
    main()
