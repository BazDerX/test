"""Build the small Furniture_2 experiment without changing the COCO export."""
from collections import Counter, defaultdict
from hashlib import sha256
import json
import os
from pathlib import Path
import random
import shutil

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
NAMES = ("sofa", "table", "chair", "bed")
ALIASES = {"couch": "sofa", "dining table": "table", **{name: name for name in NAMES}}
SPLITS = {"test": ("test", 80), "valid": ("val", 60), "train": ("train", 250)}
COLORS = ("#ff6060", "#edb341", "#65b7ff", "#65db86")


def disk_path(path):
    return Path("\\\\?\\" + str(path)) if os.name == "nt" else path


def read_split(directory):
    data = json.loads((directory / "_annotations.coco.json").read_text(encoding="utf-8"))
    mapping = {}
    for category in data["categories"]:
        name = " ".join(category["name"].casefold().split())
        if name in ALIASES:
            mapping[category["id"]] = NAMES.index(ALIASES[name])
    images = {item["id"]: item for item in data["images"]}
    labels = defaultdict(list)
    for annotation in data["annotations"]:
        category = mapping.get(annotation["category_id"])
        if category is None:
            continue
        image = images[annotation["image_id"]]
        polygons = annotation["segmentation"]
        if annotation["iscrowd"] or len(polygons) != 1 or not isinstance(polygons, list):
            raise ValueError(f"Unsupported segment on annotation {annotation['id']}")
        polygon = polygons[0]
        coords = [float(f"{value / image[axis]:.8f}")
                  for value, axis in zip(polygon, ("width", "height") * (len(polygon) // 2))]
        points = list(zip(coords[::2], coords[1::2]))
        area = sum(x * ny - y * nx for (x, y), (nx, ny) in zip(points, points[1:] + points[:1]))
        if (len(coords) != len(polygon) or len(set(points)) < 3 or abs(area) < 1e-12
                or not all(0 <= value <= 1 for value in coords)):
            raise ValueError(f"Invalid polygon on annotation {annotation['id']}")
        labels[image["id"]].append((category, points))
    return list(images.values()), labels


def sample(items, labels, size, rng):
    rng.shuffle(items)
    positives = [item for item in items if labels[item["id"]]]
    negatives = [item for item in items if not labels[item["id"]]]
    presence = {item["id"]: {category for category, _ in labels[item["id"]]} for item in positives}
    selected = {}
    for category in sorted(range(len(NAMES)), key=lambda c: sum(c in group for group in presence.values())):
        already = sum(category in presence[image_id] for image_id in selected)
        candidates = [item for item in positives if item["id"] not in selected and category in presence[item["id"]]]
        for item in candidates[:max(0, size // 5 - already)]:
            selected[item["id"]] = item
    for item in negatives[:size // 10] + positives + negatives:
        if len(selected) == size:
            break
        selected[item["id"]] = item
    if len(selected) != size:
        raise ValueError(f"Requested {size} distinct images, found {len(selected)}")
    return list(selected.values())


def write_sample(path, segments, destination):
    with Image.open(path) as original:
        image = original.convert("RGBA")
    overlay = Image.new("RGBA", image.size)
    draw = ImageDraw.Draw(overlay)
    for category, points in segments:
        vertices = [(x * image.width, y * image.height) for x, y in points]
        draw.polygon(vertices, fill=COLORS[category] + "65", outline=COLORS[category])
        draw.text(vertices[0], NAMES[category], fill="white", stroke_width=2, stroke_fill="black")
    Image.alpha_composite(image, overlay).convert("RGB").save(destination)


def main():
    source = ROOT / "datasets" / "furniture_2_coco"
    destination = ROOT / "datasets" / "furniture_ready"
    if destination.exists():
        raise SystemExit(f"Output already exists: {destination}")
    # Reserve every original holdout image before considering earlier-priority
    # splits, even if that holdout image will not enter the small subset.
    seen_pixels, seen_names = {}, {}
    prepared, audit = {}, {}
    rng = random.Random(42)
    for original, (split, size) in SPLITS.items():
        directory = source / original
        items, labels = read_split(directory)
        eligible = []
        duplicates = Counter()
        missing = []
        for item in items:
            filename = item["file_name"]
            path = disk_path(directory / filename)
            if not path.is_file():
                missing.append(filename)
                continue
            with Image.open(path) as image:
                if image.size != (item["width"], item["height"]):
                    raise ValueError(f"COCO dimensions disagree for {filename}")
                pixel_key = (image.size, sha256(image.convert("RGB").tobytes()).hexdigest())
            name_key = filename.casefold().split(".rf.")[0]
            if pixel_key in seen_pixels or name_key in seen_names:
                duplicates["excluded"] += 1
                for check, seen, key in (("exact_pixels", seen_pixels, pixel_key),
                                         ("source_filename", seen_names, name_key)):
                    if key in seen:
                        duplicates[f"{check}_vs_{seen[key]}"] += 1
                continue
            seen_pixels[pixel_key] = split
            seen_names[name_key] = split
            eligible.append(item)
        selected = sample(eligible, labels, size, rng)
        counts = Counter(NAMES[c] for item in selected for c, _ in labels[item["id"]])
        image_counts = Counter(NAMES[c] for item in selected for c in {c for c, _ in labels[item["id"]]})
        audit[split] = dict(original_images=len(items), eligible_images=len(eligible),
                            images=len(selected), instances=counts, class_images=image_counts,
                            empty_labels=sum(not labels[item["id"]] for item in selected),
                            duplicates=duplicates, missing=missing, filenames=[item["file_name"] for item in selected])
        prepared[split] = directory, selected, labels

    for split, (directory, selected, labels) in prepared.items():
        images = destination / "images" / split
        target = destination / "labels" / split
        samples = destination / "samples" / split
        for folder in (images, target, samples):
            folder.mkdir(parents=True)
        shown = set()
        for item in selected:
            filename = item["file_name"]
            path = disk_path(directory / filename)
            segments = labels[item["id"]]
            shutil.copyfile(path, disk_path(images / filename))
            rows = []
            for category, points in segments:
                coordinates = " ".join(f"{value:.8f}" for point in points for value in point)
                rows.append(f"{category} {coordinates}\n")
            disk_path(target / Path(filename).with_suffix(".txt")).write_text("".join(rows), encoding="ascii")
            categories = {category for category, _ in segments}
            if categories - shown:
                write_sample(path, segments, disk_path(samples / filename))
                shown.update(categories)
    (destination / "data.yaml").write_text(
        f"path: '{destination.as_posix()}'\ntrain: images/train\nval: images/val\ntest: images/test\n"
        + "names:\n" + "".join(f"  {index}: {name}\n" for index, name in enumerate(NAMES)), encoding="utf-8")
    (destination / "conversion.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")
    print(json.dumps({split: {k: v for k, v in info.items() if k != "filenames"}
                      for split, info in audit.items()}, indent=2))


if __name__ == "__main__":
    main()

