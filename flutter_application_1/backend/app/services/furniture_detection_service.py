import importlib.util
from pathlib import Path

from ..core.errors import ServiceError
from ..models.schemas import FurnitureDetection


PRETRAINED_WEIGHTS = Path(__file__).resolve().parents[2] / 'ai_training' / 'yolo11n-seg.pt'
COCO_FURNITURE = {
    56: ('chair', 'chair'),
    57: ('couch', 'sofa'),
    59: ('bed', 'bed'),
    60: ('dining table', 'table'),
}


class FurnitureDetectionService:
    def __init__(self, runtime):
        self.runtime = runtime
        self.model = None

    def available(self):
        return (
            self.runtime.settings.furniture_detection_enabled
            and PRETRAINED_WEIGHTS.is_file()
            and importlib.util.find_spec('ultralytics') is not None
        )

    def detect(self, image):
        if not self.available():
            raise ServiceError(503, 'detection_unavailable', 'Тавилга илрүүлэх загвар холбогдоогүй байна.')
        with self.runtime.lock:
            if self.model is None:
                from ultralytics import YOLO

                model = YOLO(str(PRETRAINED_WEIGHTS))
                if (model.task != 'segment' or len(model.names) != 80
                        or any(model.names.get(i) != name for i, (name, _) in COCO_FURNITURE.items())):
                    raise RuntimeError('Expected the pretrained COCO segmentation checkpoint')
                self.model = model
            # Use CPU so optional suggestions do not compete with SAM 2 and LaMa for VRAM.
            result, = self.model.predict(
                image, device='cpu', imgsz=416, conf=0.25, classes=list(COCO_FURNITURE),
                max_det=15, verbose=False, save=False,
            )
            detections = []
            for x1, y1, x2, y2, confidence, class_id in result.boxes.data.tolist():
                coco_id = int(class_id)
                name, category = COCO_FURNITURE[coco_id]
                if 0 <= x1 < x2 <= image.width and 0 <= y1 < y2 <= image.height:
                    detections.append(FurnitureDetection(
                        coco_class_id=coco_id, coco_name=name, category=category,
                        confidence=confidence, box=(x1, y1, x2, y2),
                    ))
            return detections
