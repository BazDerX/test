import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/models/design_preferences.dart';
import 'package:flutter_application_1/models/room_design_project.dart';
import 'package:flutter_application_1/services/ai_api_service.dart';
import 'package:flutter_application_1/services/design_draft_store.dart';
import 'package:flutter_application_1/services/room_image_service.dart';
import 'package:flutter_application_1/screens/style_selection_screen.dart';
import 'package:flutter_application_1/screens/ai_interior_screen.dart';
import 'package:flutter_application_1/screens/furniture_removal_screen.dart';
import 'package:flutter_application_1/screens/room_confirmation_screen.dart';
import 'package:flutter_application_1/widgets/object_mask_editor.dart';
import 'package:flutter_application_1/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<RoomDesignProject> draft() async => RoomDesignProject(
    sourceImage: RoomImage(
      path: File('assets/images/room_input.png').absolute.path,
      bytes: await File('assets/images/room_input.png').readAsBytes(),
    ),
  );

  test(
    'Generation sends UTF-8 instructions and rejects a reused job',
    () async {
      final room = await draft();
      room.workflow = DesignWorkflow.generation;
      room.roomId = 'room';
      room.sourceImageId = 'source';
      room.previousJobIds.add('old-job');
      const prompt = 'Хар буйдан, дугуй модон ширээтэй зочны өрөө';
      room.preferences = room.preferences.copyWith(prompt: prompt, seed: 123);
      final api = AiApiService(
        baseUrl: 'http://127.0.0.1:8000',
        token: 'test',
        client: MockClient((request) async {
          final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
          expect(body['prompt'], prompt);
          expect(body['seed'], 123);
          return http.Response('{"id":"old-job","status":"completed"}', 202);
        }),
      );
      addTearDown(api.close);
      await expectLater(api.generate(room), throwsA(isA<AiApiException>()));
    },
  );

  test('Cover touch mapping accounts for centered source crop', () {
    final mapping = ImageCoverTransform(
      const Size(1200, 600),
      const Size(300, 300),
    );
    expect(mapping.toImage(Offset.zero), const Offset(300, 0));
    expect(mapping.toImage(const Offset(150, 150)), const Offset(600, 300));
    expect(mapping.toImage(const Offset(300, 300)), const Offset(900, 599));
    final portrait = ImageCoverTransform(
      const Size(600, 1200),
      const Size(300, 300),
    );
    expect(portrait.toImage(Offset.zero), const Offset(0, 300));
  });

  test(
    'Draft round trip preserves image, preferences and server identifiers',
    () async {
      final original = await draft();
      original.workflow = DesignWorkflow.generation;
      original.preferences = const DesignPreferences(
        roomType: 'bedroom',
        style: 'classic',
        palette: 'sage',
        budget: 3500000,
        prompt: 'A calm bedroom',
      );
      original.roomId = 'room-id';
      original.sourceImageId = 'source-id';
      original.workingImageId = 'source-id';
      await DesignDraftStore.save(original);
      final restored = await DesignDraftStore.load();
      expect(restored!.preferences.toJson(), original.preferences.toJson());
      expect(restored.workflow, DesignWorkflow.generation);
      expect(restored.preferences.summary, 'Сонгодог · Зөөлөн ногоон');
      expect(restored.sourceImage.bytes, original.sourceImage.bytes);
      expect(restored.roomId, 'room-id');
    },
  );

  test(
    'Generation posts the original image and prompt without removal masks',
    () async {
      final room = await draft();
      room.workflow = DesignWorkflow.generation;
      room.roomId = 'room';
      room.sourceImageId = 'original';
      room.workingImageId = 'cleaned';
      room.masks.add(
        SelectedObjectMask(
          id: 'mask',
          overlay: room.sourceImage.bytes,
          manual: true,
        ),
      );
      const prompt = 'A reading chair next to a warm floor lamp.';
      room.preferences = room.preferences.copyWith(
        prompt: prompt,
        style: 'classic',
      );
      final api = AiApiService(
        baseUrl: 'http://127.0.0.1:8000',
        token: 'test',
        client: MockClient((request) async {
          expect(request.url.path, '/api/generate');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['image_id'], 'original');
          expect(body['mask_ids'], isEmpty);
          expect(body['prompt'], prompt);
          expect(body['style'], 'classic');
          return http.Response('{"id":"job","status":"queued"}', 202);
        }),
      );
      addTearDown(api.close);
      expect((await api.generate(room)).id, 'job');
    },
  );

  test(
    'API uses bearer auth and preserves structured unavailable errors',
    () async {
      final api = AiApiService(
        baseUrl: 'http://127.0.0.1:8000',
        token: 'test',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer test');
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'generation_unavailable',
                'message': 'Загвар холбогдоогүй.',
              },
            }),
            503,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(api.close);
      await expectLater(
        api.health(),
        throwsA(
          isA<AiApiException>()
              .having((error) => error.status, 'status', 503)
              .having((error) => error.code, 'code', 'generation_unavailable'),
        ),
      );
    },
  );

  testWidgets('Dragging a SAM box on the photo takes priority over scrolling', (
    tester,
  ) async {
    final room = await tester.runAsync(draft);
    final controller = ObjectMaskEditorController();
    addTearDown(controller.dispose);
    Rect? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(
                  width: 342,
                  child: ObjectMaskEditor(
                    image: room!.sourceImage,
                    width: 340,
                    height: 216,
                    controller: controller,
                    tool: MaskTool.box,
                    masks: const [],
                    onPoint: (_) {},
                    onBox: (box) => selected = box,
                  ),
                ),
                const SizedBox(height: 850),
              ],
            ),
          ),
        ),
      ),
    );
    final editor = find.byType(ObjectMaskEditor);
    final location = tester.getTopLeft(editor);
    await tester.dragFrom(
      location + const Offset(100, 50),
      const Offset(50, 120),
    );
    await tester.pumpAndSettle();
    expect(selected, isNotNull);
    expect(selected!.height, closeTo(120 * 340 / 342, 1));
    expect(tester.getTopLeft(editor), location);
  });

  testWidgets('Manual brush mask uses image coordinates and supports erasing', (
    tester,
  ) async {
    final controller = ObjectMaskEditorController()
      ..imageSize = const Size(100, 100);
    controller.strokes.add(
      MaskStroke(
        erase: false,
        width: 20,
        points: [const Offset(20, 50), const Offset(80, 50)],
      ),
    );
    controller.strokes.add(
      MaskStroke(erase: true, width: 10, points: [const Offset(50, 50)]),
    );
    final data = await tester.runAsync(() async {
      final image = await controller.renderMask();
      try {
        return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        image.dispose();
      }
    });
    int red(int x, int y) => data!.getUint8((y * 100 + x) * 4);
    expect(red(25, 50), 255);
    expect(red(50, 50), 0);
    expect(red(0, 0), 0);
    controller.dispose();
  });

  test(
    'Upload and removal retry the image GET without repeating successful POSTs',
    () async {
      final room = await draft();
      var uploads = 0, removals = 0, sourceDownloads = 0, resultDownloads = 0;
      http.Response asset(String id, String kind) => http.Response(
        jsonEncode({
          'id': id,
          'room_id': 'room',
          'kind': kind,
          'width': 340,
          'height': 216,
        }),
        201,
      );
      final api = AiApiService(
        baseUrl: 'http://127.0.0.1:8081',
        token: 'test',
        images: RoomImageService(store: (_, _, path) async => path),
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer test');
          switch (request.url.path) {
            case '/api/rooms':
              uploads++;
              expect(request.method, 'POST');
              expect(
                request.bodyBytes.length,
                greaterThan(room.sourceImage.bytes.length),
              );
              return http.Response(
                jsonEncode({
                  'room_id': 'room',
                  'image': jsonDecode(asset('source', 'source').body),
                }),
                201,
              );
            case '/api/images/source':
              return ++sourceDownloads == 1
                  ? http.Response('', 503)
                  : http.Response.bytes(room.sourceImage.bytes, 200);
            case '/api/remove-furniture':
              removals++;
              final body = jsonDecode(request.body) as Map;
              expect(body['room_id'], 'room');
              expect(body['image_id'], 'source');
              expect(body['mask_ids'], ['mask']);
              return asset('cleaned', 'cleaned');
            case '/api/images/cleaned':
              return ++resultDownloads == 1
                  ? http.Response('', 503)
                  : http.Response.bytes(room.sourceImage.bytes, 200);
            default:
              throw StateError('Unexpected endpoint ${request.url.path}');
          }
        }),
      );
      addTearDown(api.close);
      await expectLater(
        api.prepareSource(room),
        throwsA(isA<AiApiException>()),
      );
      expect(room.roomId, 'room');
      expect(room.sourceNormalized, isFalse);
      await api.prepareSource(room);
      expect(room.sourceNormalized, isTrue);
      room.masks.add(
        SelectedObjectMask(
          id: 'mask',
          overlay: room.sourceImage.bytes,
          manual: false,
        ),
      );
      await expectLater(
        api.removeFurniture(room),
        throwsA(isA<AiApiException>()),
      );
      expect(room.workingImageId, 'source');
      expect(room.masks.single.id, 'mask');
      await api.removeFurniture(room);
      expect(room.workingImageId, 'cleaned');
      expect(room.masks, isEmpty);
      expect(room.acceptedMaskIds, ['mask']);
      expect(
        (uploads, removals, sourceDownloads, resultDownloads),
        (1, 1, 2, 2),
      );
    },
  );

  testWidgets('Confirmation shows actual room and neutral quality guidance', (
    tester,
  ) async {
    final room = await tester.runAsync(draft);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: RoomConfirmationScreen(image: room!.sourceImage),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    expect(find.text('Ямар өрөө вэ?'), findsOneWidget);
    expect(find.textContaining('автоматаар таниагүй'), findsOneWidget);
    await tester.ensureVisible(find.text('Унтлагын өрөө'));
    await tester.tap(find.text('Унтлагын өрөө'));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Унтлагын өрөө'))
          .selected,
      isTrue,
    );
    Future<void> tapLabel(String label) async {
      final control = find.text(label);
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tapLabel('AI-аар интерьер үүсгэх');
    expect(find.byType(StyleSelectionScreen), findsOneWidget);
    await tapLabel('Интерьерээ тайлбарлах');
    const prompt = 'Wood furniture and afternoon light';
    await tester.enterText(find.byType(TextField), prompt);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.tap(find.byTooltip('Буцах'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Буцах'));
    await tester.pumpAndSettle();
    await tapLabel('Өөрөө тавилга байрлуулах');
    expect(find.byType(FurnitureRemovalScreen), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    final removal = tester.widget<FurnitureRemovalScreen>(
      find.byType(FurnitureRemovalScreen),
    );
    expect(removal.draft.previousJobIds, isEmpty);
    expect(removal.draft.preferences.prompt, isNot(prompt));
    await tester.tap(find.byTooltip('Буцах'));
    await tester.pumpAndSettle();
    await tapLabel('AI-аар интерьер үүсгэх');
    await tapLabel('Интерьерээ тайлбарлах');
    expect(find.byType(AiInteriorScreen), findsOneWidget);
    expect(find.text(prompt), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Style and palette remain editable without a budget slider', (
    tester,
  ) async {
    final room = await tester.runAsync(draft);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: StyleSelectionScreen(draft: room!),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Сонгодог'));
    await tester.tap(find.text('Сонгодог'));
    await tester.pumpAndSettle();
    expect(room.preferences.style, 'classic');
    await tester.ensureVisible(find.bySemanticsLabel('Ойн ногоон'));
    await tester.tap(find.bySemanticsLabel('Ойн ногоон'));
    await tester.pumpAndSettle();
    expect(room.preferences.palette, 'forest');
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Таны төсөв'), findsNothing);
    expect(room.preferences.toJson()['budget'], 2000000);
    expect(tester.takeException(), isNull);
  });
}
