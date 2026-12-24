import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_application_1/models/design_preferences.dart';
import 'package:flutter_application_1/models/photo_geometry.dart';
import 'package:flutter_application_1/models/room_design_project.dart';
import 'package:flutter_application_1/screens/photo_calibration_screen.dart';
import 'package:flutter_application_1/screens/glb_placement_editor.dart';
import 'package:flutter_application_1/services/project_store.dart';

void main() {
  testWidgets(
    'photo editor gestures and save/reopen across Android platform calls',
    (tester) async {
      tester.view.physicalSize = const Size(390, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final store = ProjectStore.instance;
      const image = 'assets/images/room_input.png';
      final bytes = File(image).readAsBytesSync();
      final temp = Directory.systemTemp.createTempSync('photo-editor-');
      addTearDown(() => temp.deleteSync(recursive: true));
      await store.put(
        const SavedDesignProject(
          id: 'editor',
          name: 'room',
          jobId: 'test',
          sourceImageId: 'source',
          outputImageId: 'clean',
          backgroundImageId: 'clean',
          preferences: DesignPreferences(),
          created: 1,
          emptyPath: image,
        ),
      );

      // Mock the native transport only. The separate Edge smoke test exercises
      // actual mesh selection, dimensions and pixels for both JS entry points.
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => temp.path,
      );
      List placed = [];
      Map camera = {};
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final id = call.arguments['id'];
          messenger.setMockMethodCallHandler(
            MethodChannel('sanaa/photo_placement/$id'),
            (event) async {
              switch (event.method) {
                case 'load':
                  expect(event.arguments, 'assets/models/woo_root.glb');
                  return '[2,0.736,1]';
                case 'draw':
                  final frame = jsonDecode(event.arguments[0]);
                  placed = frame['placements'];
                  camera = frame['camera'];
                  break;
                case 'pick':
                  return placed.last['instance_id'];
                case 'preview':
                  return bytes;
              }
              return null;
            },
          );
          return 1;
        }
        return null;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        const GlbPlacementEditor(projectId: 'editor'),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      Future<void> waitFor(bool Function() condition) async {
        for (var i = 0; i < 100 && !condition(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(condition(), isTrue);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('open'));
      await waitFor(() => camera.isNotEmpty);
      expect(camera['eye'][1], 1.8);
      expect(camera['back'][1], closeTo(.173648, .00001));
      expect(const PhotoCalibration().points, isEmpty);
      expect(camera['focal'], closeTo(.5, 1e-8));
      expect(find.byType(PhotoCalibrationScreen), findsNothing);
      expect(find.text('Өрөө ба камерын тохиргоо'), findsNothing);
      expect(find.text('Шалны 4 цэгээр тохируулах'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('WOO Root').last);
        await tester.pumpAndSettle();
      }
      expect(placed, hasLength(2));
      final first = placed.first;
      final original = placed.last;
      expect(first['instance_id'], isNot(original['instance_id']));
      final start = tester.getCenter(find.byType(AndroidView));
      final finger = await tester.startGesture(start);
      await tester.pump();
      await finger.moveBy(const Offset(25, 12));
      await tester.pump();
      expect(placed.last['world_m'], isNot(original['world_m']));
      expect(placed.last['world_m'][1], 0);
      final translated = (placed.last['world_m'] as List)
          .map((v) => closeTo(v, 1e-7))
          .toList();
      final second = await tester.startGesture(start + const Offset(75, 12));
      await second.moveBy(const Offset(-15, 32));
      await tester.pump();
      await second.up();
      await finger.moveBy(const Offset(-115, -100));
      await tester.pump();
      expect(placed.last['photo_offset_y'], lessThan(0));
      expect(placed.last['world_m'][1], 0);
      expect(placed.last['y'], lessThan(.5));
      await finger.moveBy(const Offset(115, 100));
      await tester.pump();
      await finger.up();
      expect(placed.last['rotation'], isNot(0));
      expect(placed.last['scale'], closeTo(.9481, .001));
      expect(placed.last['world_m'], translated);
      await tester.tap(find.byIcon(Icons.straighten));
      await tester.pumpAndSettle();
      expect(placed.last['scale'], 1);
      expect(placed.last['world_m'], translated);
      expect(placed.first, first);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(placed, [first]);
      await tester.tapAt(start);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.rotate_right));
      await tester.pumpAndSettle();
      expect(placed.single['rotation'], closeTo(.261799, .0001));
      Future<void> openSettings() async {
        await tester.tap(find.byTooltip('Нэмэлт тохиргоо'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Өрөө ба камерын тохиргоо'));
        await tester.pumpAndSettle();
      }

      await openSettings();

      await tester.enterText(find.byType(TextField).first, '6');
      await tester.enterText(find.byType(TextField).last, '7');
      await tester.tap(find.text('Хэрэглэх'));
      await tester.pumpAndSettle();
      expect(camera['eye'].last, 7 / 2 + .45);
      // Calibrate using a known 2 m square inside the measured room.
      final reference = PhotoCamera(
        camera['aspect'],
        const PhotoCalibration(height: 1.62),
        roomWidth: 6,
        roomDepth: 7,
      );
      await openSettings();

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      final photo = find.descendant(
        of: find.byType(PhotoCalibrationScreen),
        matching: find.byType(Image),
      );
      await tester.ensureVisible(photo);
      await tester.pumpAndSettle();
      final rect = tester.getRect(photo);
      for (final p in const [
        Offset(-1, 1),
        Offset(1, 1),
        Offset(1, -1),
        Offset(-1, -1),
      ]) {
        final uv = reference.project(p)!;
        await tester.tapAt(
          rect.topLeft + Offset(uv.dx * rect.width, uv.dy * rect.height),
        );
        await tester.pump();
      }
      expect(find.byType(CircleAvatar), findsNWidgets(4));
      for (final name in ['Лавлах өргөн', 'Лавлах урт']) {
        final field = find.widgetWithText(TextField, name);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, '2');
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Хэрэглэх'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Хэрэглэх'));
      await tester.pumpAndSettle();
      expect(camera['eye'][1], closeTo(1.62, .0001));
      final saved = placed;
      final pose = camera;
      await tester.tap(find.byTooltip('Төслийг хадгалах'));
      await waitFor(() => store.find('editor')!.previewPath != null);
      store.loaded = false;
      await store.load();
      final project = store.find('editor')!;
      expect(project.emptyPath, image);
      expect(project.photoCalibration!.points, hasLength(4));
      expect(project.roomWidthMeters, 6);
      expect(project.roomLengthMeters, 7);
      expect(File(project.previewPath!).existsSync(), isTrue);
      camera = {};
      placed = [];
      await tester.tap(find.text('open'));
      await waitFor(() => placed.isNotEmpty);
      expect(camera, pose);
      expect(placed, saved);
    },
  );
}
