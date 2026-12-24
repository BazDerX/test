import 'dart:math' as math;
import 'dart:ui';

import 'package:vector_math/vector_math_64.dart' show Vector3;

import 'furniture.dart';

/// Photo coordinates are fractions of the contained image, never the screen.
Rect photoViewport(Size available, double aspect) {
  final w = math.min(available.width, available.height * aspect);
  return Rect.fromCenter(
    center: available.center(Offset.zero),
    width: w,
    height: w / aspect,
  );
}

Offset? photoPoint(Offset point, Rect viewport) {
  if (viewport.isEmpty || !viewport.contains(point)) return null;
  return Offset(
    (point.dx - viewport.left) / viewport.width,
    (point.dy - viewport.top) / viewport.height,
  );
}

double rotationStep(double from, double to) =>
    math.atan2(math.sin(to - from), math.cos(to - from));

/// Bounds are measured after all GLTF node transforms, in X/Y/Z order.
class ModelSize {
  const ModelSize(this.width, this.height, this.depth);
  final double width, height, depth;
  ModelSize scaled(double factor) =>
      ModelSize(width * factor, height * factor, depth * factor);

  double scaleFor(Furniture product) {
    final axes = [
      (product.widthCm, width),
      (product.heightCm, height),
      (product.depthCm, depth),
    ]..removeWhere((axis) => axis.$1 <= 0);
    if (axes.isEmpty) return 1;
    // Prefer the longest specified dimension for estimated silhouettes. Small
    // trim/leg discrepancies must not stretch one axis of the model.
    axes.sort((a, b) => b.$1.compareTo(a.$1));
    final ratios = axes.map((a) => a.$1 / 100 / a.$2).toList();
    if (!product.dimensionsVerified || product.modelIsRepresentative) {
      return ratios.first;
    }
    ratios.sort();
    return (ratios[(ratios.length - 1) ~/ 2] + ratios[ratios.length ~/ 2]) / 2;
  }

  String quality(Furniture p) {
    if (p.modelIsRepresentative) return 'representative';
    if (!p.dimensionsVerified || p.dimensionsEstimated) return 'approximate';
    final matches =
        [(p.widthCm, width), (p.heightCm, height), (p.depthCm, depth)].every(
          (a) =>
              a.$1 > 0 &&
              (a.$1 / 100 - a.$2).abs() <= math.max(.01, a.$1 * .0003),
        );
    return matches ? 'verified' : 'approximate';
  }

  Offset halfFootprint(double yaw) {
    final c = math.cos(yaw).abs(), s = math.sin(yaw).abs();
    return Offset((width * c + depth * s) / 2, (width * s + depth * c) / 2);
  }
}

/// Four points in image fractions, in near-left, near-right, far-right,
/// far-left order. Optional smaller reference is positioned within the room.
class PhotoCalibration {
  const PhotoCalibration({
    this.fov = 90,
    this.height = 1.80,
    this.tilt = 10,
    this.points = const [],
    this.refWidth,
    this.refDepth,
    this.left,
    this.rear,
  });
  final double fov, height, tilt;
  final List<Offset> points;
  final double? refWidth, refDepth, left, rear;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'floor_y': 0,
    'horizontal_fov': fov,
    'height_m': height,
    'tilt_deg': tilt,
    'reference': [
      for (final p in points) [p.dx, p.dy],
    ],
    'reference_width_m': refWidth,
    'reference_depth_m': refDepth,
    'left_m': left,
    'rear_m': rear,
  };
  factory PhotoCalibration.fromJson(Map<String, dynamic> j) => PhotoCalibration(
    fov: (j['horizontal_fov'] as num).toDouble(),
    height: (j['height_m'] as num).toDouble(),
    tilt: (j['tilt_deg'] as num).toDouble(),
    points: [
      for (final p in j['reference'] as List)
        Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ],
    refWidth: (j['reference_width_m'] as num?)?.toDouble(),
    refDepth: (j['reference_depth_m'] as num?)?.toDouble(),
    left: (j['left_m'] as num?)?.toDouble(),
    rear: (j['rear_m'] as num?)?.toDouble(),
  );
}

/// Right-handed room: X across the room, Y up, Z toward the near wall.
/// The floor origin is its centre. The renderer uses this exact camera basis.
class PhotoCamera {
  PhotoCamera._(
    this.aspect,
    this.width,
    this.depth,
    this.focal,
    this.eye,
    this.right,
    this.up,
    this.back,
  );
  final double aspect, width, depth, focal;
  final Vector3 eye, right, up, back;

  factory PhotoCamera(
    double aspect,
    PhotoCalibration c, {
    double? roomWidth,
    double? roomDepth,
  }) {
    final w = roomWidth ?? 5.0, d = roomDepth ?? 6.0;
    final f = .5 / math.tan(c.fov * math.pi / 360);
    if (!aspect.isFinite ||
        aspect <= 0 ||
        !f.isFinite ||
        f <= 0 ||
        !w.isFinite ||
        !d.isFinite ||
        w <= 0 ||
        d <= 0) {
      throw const FormatException('Камер болон өрөөний хэмжээг шалгана уу.');
    }
    if (c.points.isEmpty) {
      final a = c.tilt * math.pi / 180;
      return PhotoCamera._(
        aspect,
        w,
        d,
        f,
        Vector3(0, c.height, d / 2 + .45),
        Vector3(1, 0, 0),
        Vector3(0, math.cos(a), -math.sin(a)),
        Vector3(0, math.sin(a), math.cos(a)),
      );
    }
    const invalid = FormatException(
      'Дөрвөн цэгийн дараалал, хэмжээс болон харах өнцгийг шалгана уу.',
    );
    final rw = c.refWidth ?? w, rd = c.refDepth ?? d;
    final left = c.left ?? (w - rw) / 2, rear = c.rear ?? (d - rd) / 2;
    if (roomWidth == null ||
        roomDepth == null ||
        c.points.length != 4 ||
        rw <= 0 ||
        rd <= 0 ||
        left < 0 ||
        rear < 0 ||
        left + rw > w + 1e-6 ||
        rear + rd > d + 1e-6) {
      throw invalid;
    }
    final p = c.points;
    for (var i = 0; i < 4; i++) {
      final a = p[(i + 1) % 4] - p[i], b = p[(i + 2) % 4] - p[(i + 1) % 4];
      if (!p[i].isFinite ||
          p[i].dx < 0 ||
          p[i].dx > 1 ||
          p[i].dy < 0 ||
          p[i].dy > 1 ||
          a.distance < .035 ||
          a.dx * b.dy - a.dy * b.dx >= -.002) {
        throw invalid;
      }
    }
    // Homography from a unit square to the image. Solve the two projective
    // coefficients by requiring H(1,1) to pass through the opposite corner.
    final a = p[1] - p[2], b = p[3] - p[2], v = p[0] - p[1] + p[2] - p[3];
    final det = a.dx * b.dy - a.dy * b.dx;
    final g = (v.dx * b.dy - v.dy * b.dx) / det,
        h = (a.dx * v.dy - a.dy * v.dx) / det;
    if ([1 + g, 1 + h, 1 + g + h].any((s) => s <= .01)) throw invalid;
    // K^-1 H, in Three.js camera coordinates. The second square axis is -Z.
    Vector3 ray(Offset q) =>
        Vector3((q.dx - .5) / f, (.5 - q.dy) / (aspect * f), -1);
    final t = ray(p[0]);
    final x = (ray(p[1]) * (1 + g) - t) / rw;
    final z = (t - ray(p[3]) * (1 + h)) / rd;
    final norm = (x.length + z.length) / 2;
    if (!norm.isFinite ||
        norm < 1e-6 ||
        (x.length / z.length - 1).abs() > .25 ||
        x.normalized().dot(z.normalized()).abs() > .2) {
      throw invalid;
    }
    // Project noisy measured axes onto an orthonormal rotation.
    x.normalize();
    final y = z.cross(x)..normalize();
    final orthZ = x.cross(y);
    final right = Vector3(x.x, y.x, orthZ.x),
        up = Vector3(x.y, y.y, orthZ.y),
        back = Vector3(x.z, y.z, orthZ.z);
    final corner = Vector3(left - w / 2, 0, rear + rd - d / 2);
    final eye = corner - Vector3(x.dot(t), y.dot(t), orthZ.dot(t)) / norm;
    final camera = PhotoCamera._(aspect, w, d, f, eye, right, up, back);
    if (!eye.y.isFinite ||
        eye.y < .15 ||
        eye.y > 8 ||
        up.y <= 0 ||
        back.z <= 0) {
      throw invalid;
    }
    for (var i = 0; i < 4; i++) {
      final projected = camera.project(
        Offset(
          corner.x + (i == 1 || i == 2 ? rw : 0),
          corner.z - (i >= 2 ? rd : 0),
        ),
      );
      if (projected == null || (projected - p[i]).distance > .045) {
        throw invalid;
      }
    }
    return camera;
  }

  Map<String, dynamic> toJson() => {
    'aspect': aspect,
    'focal': focal,
    'eye': eye.storage.toList(),
    'right': right.storage.toList(),
    'up': up.storage.toList(),
    'back': back.storage.toList(),
  };

  Vector3 _ray(Offset p) =>
      right * ((p.dx - .5) / focal) +
      up * ((.5 - p.dy) / (focal * aspect)) -
      back;

  Offset? floor(Offset p) {
    final dir = _ray(p);
    if (dir.y >= -1e-5) return null;
    final t = -eye.y / dir.y;
    if (!t.isFinite || t <= .03 || t > 100) return null;
    return Offset(eye.x + t * dir.x, eye.z + t * dir.z);
  }

  /// For unmeasured photos only. Ray parameter is optical depth because
  /// the projection of the ray onto the camera forward axis is one.
  /// Bounding inverse depth keeps the apparent scale continuous across
  /// the horizon, while the base still follows the finger on the image.
  ({Vector3 point, double shift}) visualPlacement(Offset target) {
    final ray = _ray(
      Offset(target.dx.clamp(.0, 1.0), target.dy.clamp(.0, 1.0)),
    );
    final inverseDepth = -ray.y / eye.y;
    final depth = 1 / inverseDepth.clamp(1 / 6.5, 1 / 2.2);
    final point = eye + ray * depth;
    // Keep the model on the ground at this depth. Move the projection
    // vertically instead of raising the mesh and exposing its underside.
    final height = point.y.abs() < 1e-8 ? 0.0 : point.y;
    point.sub(up * (height / up.y));
    point.y = 0;
    return (point: point, shift: -height * focal * aspect / (depth * up.y));
  }

  Offset? project(Offset position, {double elevation = 0}) {
    final delta = Vector3(position.dx, elevation, position.dy) - eye;
    final dist = -delta.dot(back);
    if (dist <= .03) return null;
    return Offset(
      .5 + focal * delta.dot(right) / dist,
      .5 - focal * aspect * delta.dot(up) / dist,
    );
  }

  /// Project the eight corners of the upright bounding box. Prefer a spawn
  /// point with the whole product in view, without changing its size.
  bool fitsPhoto(Offset center, ModelSize size, double yaw) {
    final c = math.cos(yaw), s = math.sin(yaw);
    for (final x in [-size.width / 2, size.width / 2]) {
      for (final z in [-size.depth / 2, size.depth / 2]) {
        final corner = center + Offset(c * x + s * z, c * z - s * x);
        for (final y in [0.0, size.height]) {
          final p = project(corner, elevation: y);
          if (p == null ||
              p.dx < .02 ||
              p.dx > .98 ||
              p.dy < .02 ||
              p.dy > .98) {
            return false;
          }
        }
      }
    }
    return true;
  }

  // Reproject the base so a grab above the horizon keeps its screen offset.
  Offset? drag(Offset origin, Offset delta, ModelSize size, double yaw) {
    final base = project(origin);
    if (base == null) return null;
    final hit = floor(base + delta);
    return hit == null ? null : constrain(hit, size, yaw);
  }

  Offset? constrain(Offset target, ModelSize size, double yaw) {
    final half = size.halfFootprint(yaw);
    final mx = width / 2 - half.dx, mz = depth / 2 - half.dy;
    if (mx < 0 || mz < 0 || !target.isFinite) return null;
    final point = Offset(target.dx.clamp(-mx, mx), target.dy.clamp(-mz, mz));
    final p = project(point);
    if (p == null || p.dx < .01 || p.dx > .99 || p.dy < .01 || p.dy > .99) {
      return null;
    }
    return point;
  }
}
