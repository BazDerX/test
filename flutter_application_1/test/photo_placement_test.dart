import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/services/project_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/data/furniture_catalog.dart';
import 'package:flutter_application_1/models/design_preferences.dart';
import 'package:flutter_application_1/models/furniture.dart';
import 'package:flutter_application_1/models/photo_geometry.dart';
import 'package:flutter_application_1/models/room_design_project.dart';
import 'package:flutter_application_1/widgets/photo_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Keep the entire reference square inside the photo at zero tilt.
  final quick = PhotoCamera(4 / 3, const PhotoCalibration(tilt: 0));
  test(
    'visual placement crosses the horizon and maps both photo orientations',
    () {
      for (final aspect in [.75, 1.6]) {
        final rect = photoViewport(const Size(390, 480), aspect);
        for (final tilt in [0.0, 5.0, 10.0, 15.0, 20.0]) {
          final camera = PhotoCamera(aspect, PhotoCalibration(tilt: tilt));
          final horizon =
              .5 - aspect * camera.focal * math.tan(tilt * math.pi / 180);
          expect(camera.floor(Offset(.5, horizon)), isNull);
          final above = camera.visualPlacement(Offset(.5, horizon - .0001));
          final below = camera.visualPlacement(Offset(.5, horizon + .0001));
          expect((above.point - below.point).length, lessThan(.01));
          for (final uv in [
            const Offset(.001, .1),
            const Offset(.999, .95),
            Offset(.2, horizon),
          ]) {
            final local =
                rect.topLeft + Offset(rect.width * uv.dx, rect.height * uv.dy);
            final (:point, :shift) = camera.visualPlacement(
              photoPoint(local, rect)!,
            );
            final projected = camera.project(Offset(point.x, point.z))!;
            expect(
              (projected + Offset(0, shift) - uv).distance,
              lessThan(1e-7),
            );
            expect(
              (camera.eye - point).dot(camera.back),
              inInclusiveRange(2.19999, 6.50001),
            );
          }
          final far = camera.visualPlacement(const Offset(.5, .25));
          final near = camera.visualPlacement(const Offset(.5, .85));
          expect((near.point - far.point).dot(camera.back), greaterThan(0));
        }
      }
    },
  );

  test('photo offset, uniform scale and rotation survive serialization', () {
    final p = PlacedFurniture(
      instanceId: 'one',
      furnitureId: 'table',
      worldX: 2,
      photoOffsetY: -.3,
      worldZ: -1,
      rotation: .35,
      scale: 1.3,
      modelScale: .01,
    );
    expect(
      PlacedFurniture.fromJson(jsonDecode(jsonEncode(p))).toJson(),
      p.toJson(),
    );
    expect(
      PlacedFurniture.fromJson({...p.toJson(), 'photo_offset_y': null})
          .photoOffsetY,
      0,
    );
  });

  final corners = [
    for (final p in const [
      Offset(-1, 1),
      Offset(1, 1),
      Offset(1, -1),
      Offset(-1, -1),
    ])
      quick.project(p)!,
  ];
  final calibration = PhotoCalibration(
    points: corners,
    refWidth: 2,
    refDepth: 2,
    left: 1.5,
    rear: 2,
  );
  PhotoCamera solve(PhotoCalibration c) =>
      PhotoCamera(quick.aspect, c, roomWidth: 5, roomDepth: 6);
  Furniture product(String name) =>
      furnitureCatalog.singleWhere((f) => f.id == '3d:$name');

  test(
    'letterboxing and side bars are excluded from normalized touch coordinates',
    () {
      final wide = photoViewport(const Size(300, 600), 1.5);
      expect(wide, const Rect.fromLTWH(0, 200, 300, 200));
      expect(photoPoint(const Offset(75, 350), wide), const Offset(.25, .75));
      expect(photoPoint(const Offset(20, 180), wide), isNull);
      final tall = photoViewport(const Size(600, 300), .5);
      expect(photoPoint(const Offset(300, 150), tall), const Offset(.5, .5));
      expect(photoPoint(const Offset(200, 150), tall), isNull);
    },
  );

  test('authored bounds use uniform physical scales and keep uncertainty', () {
    ModelSize measure(String name, ModelSize raw, String quality) {
      final f = product(name);
      final size = raw.scaled(raw.scaleFor(f));
      expect(size.quality(f), quality);
      expect(size.width / size.height, closeTo(raw.width / raw.height, 1e-8));
      expect(size.depth / size.height, closeTo(raw.depth / raw.height, 1e-8));
      return size;
    }

    final chair = measure(
      'woo_balance_chair',
      const ModelSize(.64, .69, .534),
      'verified',
    );
    final bed = measure(
      'woo_lake_s_160',
      const ModelSize(1.76, .82, 2.38),
      'verified',
    );
    final table = measure(
      'woo_root',
      const ModelSize(2, .736, 1),
      'approximate',
    );
    final sofa = measure(
      'sofa4_terra',
      const ModelSize(1.002, .235, .478),
      'approximate',
    );
    expect(chair.height, closeTo(.69, .001));
    expect(bed.width, closeTo(1.76, .001));
    expect(bed.depth, closeTo(2.38, .001));
    expect(table.height, closeTo(.74, .001));
    expect(sofa.width, closeTo(3.2, .001));
    expect(sofa.width / chair.width, closeTo(5, .01));
  });

  test(
    'projection, ray to floor, dragging and rotation respect room boundaries',
    () {
      const size = ModelSize(.64, .69, .534);
      const near = Offset(.2, 1), far = Offset(-.5, -2);
      double pixels(Offset p) =>
          quick.project(p)!.dy - quick.project(p, elevation: size.height)!.dy;
      expect(pixels(near), greaterThan(pixels(far)));
      expect(quick.floor(Offset.zero), isNull);
      expect(
        (quick.floor(quick.project(near)!)! - near).distance,
        lessThan(1e-8),
      );
      final delta = quick.project(far)! - quick.project(near)!;
      expect(
        (quick.drag(near, delta, size, 0)! - far).distance,
        lessThan(1e-8),
      );
      expect(quick.drag(near, const Offset(0, -1), size, 0), isNull);
      const table = ModelSize(2, .74, 1);
      const edge = Offset(10, -10);
      expect(quick.constrain(edge, table, 0), const Offset(1.5, -2.5));
      expect(quick.constrain(edge, table, math.pi / 2)!.dx, closeTo(2, .0001));
      expect(rotationStep(math.pi - .1, -math.pi + .1), closeTo(.2, 1e-8));
      expect(quick.constrain(near, const ModelSize(6, 1, 3), 0), isNull);
    },
  );

  test(
    'known partial floor rectangle recovers pose and responds to measurements',
    () {
      final recovered = solve(calibration);
      expect(recovered.eye.distanceTo(quick.eye), lessThan(1e-7));
      expect(
        (recovered.floor(corners[1])! - const Offset(1, 1)).distance,
        lessThan(1e-7),
      );
      final doubled = solve(
        PhotoCalibration(points: corners, refWidth: 4, refDepth: 4),
      );
      expect(doubled.eye.y, closeTo(2 * quick.eye.y, 1e-7));
      expect(doubled.floor(corners.first)!.dx, closeTo(-2, 1e-7));
      final shifted = solve(
        PhotoCalibration(
          points: corners,
          refWidth: 2,
          refDepth: 2,
          left: 0,
          rear: 0,
        ),
      );
      expect(shifted.floor(corners.first)!.dx, closeTo(-2.5, 1e-7));
      expect(shifted.floor(corners.first)!.dy, closeTo(-1, 1e-7));
    },
  );

  test(
    'reject missing, repeated, crossed, collinear and inconsistent corners',
    () {
      for (final points in [
        corners.take(3).toList(),
        [corners[0], ...corners.skip(2), corners[0]],
        [corners[0], corners[2], corners[1], corners[3]],
        List.generate(4, (i) => Offset(i * .1, .5)),
        corners.reversed.toList(),
      ]) {
        expect(
          () => solve(PhotoCalibration(points: points)),
          throwsFormatException,
        );
      }
      expect(
        () =>
            solve(PhotoCalibration(points: corners, refWidth: 4, refDepth: .2)),
        throwsFormatException,
      );
      expect(
        () =>
            solve(PhotoCalibration(points: corners, refWidth: 6, refDepth: 6)),
        throwsFormatException,
      );
    },
  );

  test('project JSON restores camera, distinct instances, dimensions and legacy fields', () async {
    const project = SavedDesignProject(
      id: 'room',
      name: 'test',
      jobId: 'job',
      sourceImageId: 'source',
      outputImageId: 'clean',
      preferences: DesignPreferences(),
      created: 1,
      emptyPath: 'room.jpg',
      backgroundImageId: 'clean',
    );
    final saved = project.changed(
      photoCalibration: calibration,
      roomDimensions: (width: 5.0, length: 6.0),
      placements: [
        for (var i = 0; i < 2; i++)
          PlacedFurniture(
            instanceId: 'id-$i',
            furnitureId: '3d:woo_balance_chair',
            worldX: i.toDouble(),
            worldZ: -1,
            modelScale: .99,
            rotation: i * .2,
            dimensionStatus: 'verified',
          ),
      ],
    );
    final read = SavedDesignProject.fromJson(
      jsonDecode(jsonEncode(saved.toJson())),
    );
    expect(read.toJson(), saved.toJson());
    SharedPreferences.setMockInitialValues({});
    await ProjectStore().put(saved);
    final reopened = ProjectStore();
    await reopened.load();
    expect(reopened.find(saved.id)!.toJson(), saved.toJson());
    expect(read.placements.last.toJson()['world_m'], [1, 0, -1]);
    expect(solve(read.photoCalibration!).toJson(), solve(calibration).toJson());
    final old = SavedDesignProject.fromJson({
      ...project.toJson(),
      'placements': [
        {
          'instance_id': 'old',
          'furniture_id': 'glb:chair',
          'x': .5,
          'y': .75,
          'rotation': .2,
          'scale': 1.2,
          'layer': 0,
        },
      ],
    });
    expect(old.placements.single.worldX, isNull);
    expect(old.placements.single.scale, 1.2);
    expect(old.photoCalibration, isNull);
  });

  test(
    'all catalog thumbnails decode and available GLBs are bundled',
    () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      for (final f in furnitureCatalog) {
        final bytes = await rootBundle.load(f.imagePaths.first);
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          targetWidth: 48,
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.height, greaterThan(0), reason: f.name);
        frame.image.dispose();
        codec.dispose();
        if (f.modelAvailable) {
          expect(manifest.listAssets(), contains(f.model3DPath));
        }
      }
    },
  );

  testWidgets(
    'catalog filters, searches, and returns the exact product on repeated taps',
    (tester) async {
      final picked = <Furniture>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PhotoCatalog(onPick: picked.add)),
        ),
      );
      await tester.tap(find.text('WOO Root'));
      await tester.tap(find.text('WOO Root'));
      expect(picked, [product('woo_root'), product('woo_root')]);
      await tester.tap(find.text(FurnitureCategory.bed));
      await tester.pumpAndSettle();
      expect(find.text('WOO Root'), findsNothing);
      await tester.tap(find.text('Бүгд'));
      await tester.tap(find.byIcon(Icons.manage_search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'terra');
      await tester.pumpAndSettle();
      await tester.tap(find.text(product('sofa4_terra').name).last);
      await tester.pumpAndSettle();
      expect(picked.last.model3DPath, 'assets/models/sofa4_terra.glb');
    },
  );
}
