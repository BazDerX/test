import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/models/ai_generation_job.dart';
import 'package:flutter_application_1/models/design_furniture.dart';
import 'package:flutter_application_1/models/room_design_project.dart';
import 'package:flutter_application_1/services/ai_api_service.dart';
import 'package:flutter_application_1/services/room_image_service.dart';
import 'package:flutter_application_1/screens/ai_processing_screen.dart';
import 'package:flutter_application_1/screens/ai_result_screen.dart';
import 'package:flutter_application_1/screens/ai_interior_screen.dart';
import 'package:flutter_application_1/screens/furniture_removal_screen.dart';
import 'package:flutter_application_1/screens/glb_placement_editor.dart';
import 'package:flutter_application_1/screens/room_removal_result_screen.dart';
import 'package:flutter_application_1/services/project_store.dart';
import 'package:flutter_application_1/theme/app_theme.dart';
import 'package:flutter_application_1/widgets/before_after_slider.dart';
import 'package:flutter_application_1/widgets/object_mask_editor.dart';

class JobApi extends AiApiService {
  int submissions = 0, polls = 0, cancellations = 0;
  bool failPoll = false;
  RoomDesignProject? submittedDraft;
  @override
  Future<Uint8List> imageBytes(String id, {bool overlay = false}) async =>
      File('assets/images/room_input.png').readAsBytesSync();
  @override
  Future<AiGenerationJob> generate(RoomDesignProject draft) async {
    submissions++;
    submittedDraft = draft;
    return const AiGenerationJob(id: 'job', status: 'running', progress: .3);
  }

  @override
  Future<AiGenerationJob> job(String id) async {
    polls++;
    if (failPoll) throw const AiApiException('Холболт тасарсан');
    return const AiGenerationJob(
      id: 'job',
      status: 'completed',
      progress: 1,
      outputImageId: 'output',
    );
  }

  @override
  Future<void> cancel(String id) async {
    cancellations++;
  }
}

class RemovalApi extends AiApiService {
  RemovalApi(this.output);
  final RoomImage output;
  final finishRemoval = Completer<void>();
  int removals = 0, healthChecks = 0;
  List<double>? prompt;

  @override
  Future<Map<String, dynamic>> health() async {
    healthChecks++;
    return {
      'capabilities': {'segmentation': true, 'removal': true},
    };
  }

  @override
  Future<void> prepareSource(RoomDesignProject draft) async {
    draft.roomId = 'room';
    draft.sourceImageId = draft.workingImageId = 'original';
  }

  @override
  Future<SelectedObjectMask> segment(
    RoomDesignProject draft, {
    List<double>? point,
    List<double>? box,
  }) async {
    prompt = point;
    return SelectedObjectMask(id: 'mask', overlay: output.bytes, manual: false);
  }

  @override
  Future<void> removeFurniture(RoomDesignProject draft) async {
    if (++removals == 1) throw const AiApiException('Алдаа гарлаа');
    await finishRemoval.future;
    draft.workingImage = output;
    draft.workingImageId = 'cleaned';
    draft.masks.clear();
  }
}

class SelectionApi extends RemovalApi {
  SelectionApi(super.output);
  final boxes = <List<double>>[];
  final submitted = <List<String>>[];
  final uploadGate = Completer<void>();
  int uploads = 0;
  bool failUpload = false;

  @override
  Future<Map<String, dynamic>> health() async => {
    'capabilities': {'segmentation': true, 'removal': true, 'detection': true},
  };

  @override
  Future<List<({String category, double confidence, List<double> box})>>
  detectFurniture(RoomDesignProject draft) async => [
    (category: 'chair', confidence: .9, box: <double>[10, 20, 80, 110]),
  ];

  @override
  Future<SelectedObjectMask> segment(
    RoomDesignProject draft, {
    List<double>? point,
    List<double>? box,
  }) async {
    boxes.add(box!);
    return SelectedObjectMask(
      id: 'box-${boxes.length}',
      overlay: output.bytes,
      manual: false,
    );
  }

  @override
  Future<Uint8List> previewRemovalMask(RoomDesignProject draft) async =>
      output.bytes;

  @override
  Future<SelectedObjectMask> uploadMask(
    RoomDesignProject draft,
    Uint8List png,
  ) async {
    uploads++;
    await uploadGate.future;
    if (failUpload) throw const AiApiException('Сонголтыг илгээж чадсангүй.');
    return SelectedObjectMask(
      id: 'brush-$uploads',
      overlay: output.bytes,
      manual: true,
    );
  }

  @override
  Future<void> removeFurniture(RoomDesignProject draft) async {
    submitted.add(draft.masks.map((m) => m.id).toList());
    await super.removeFurniture(draft);
  }
}

Future<void> tapControl(WidgetTester tester, String text) async {
  final control = find.text(text);
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pump();
}

Future<void> waitForSelection(
  WidgetTester tester,
  bool Function() ready,
) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
}

Future<(SelectionApi, RoomDesignProject)> openSelection(
  WidgetTester tester,
) async {
  final room = RoomImage(
    path: 'test.png',
    bytes: File('assets/images/room_input.png').readAsBytesSync(),
  );
  final draft = RoomDesignProject(sourceImage: room)
    ..width = 340
    ..height = 216;
  final api = SelectionApi(room);
  addTearDown(api.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: FurnitureRemovalScreen(draft: draft, api: api),
    ),
  );
  await tapControl(tester, 'Арилгах тавилга сонгох');
  await tester.pumpAndSettle();
  return (api, draft);
}

Future<void> paintSelection(WidgetTester tester) async {
  final editor = find.byType(ObjectMaskEditor);
  await tester.ensureVisible(editor);
  await tester.drag(editor, const Offset(52, 30));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'Detection, rectangle and added brush selections work together on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 750);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final (api, draft) = await openSelection(tester);
      api.uploadGate.complete();
      expect(find.byType(Slider), findsNothing);
      expect(find.text('Арилгах тавилга дээр дарна уу.'), findsOneWidget);
      final tools = ['Дарж сонгох', 'Хүрээлэх', 'Будах', 'Баллуур'];
      final centers = tools
          .map((t) => tester.getCenter(find.text(t)).dy)
          .toList();
      for (final y in centers) {
        expect(y, closeTo(centers.first, 3));
      }
      await tapControl(tester, 'Тавилга санал болгох');
      await tester.pumpAndSettle();
      await tapControl(tester, 'Сандал 1');
      await tester.pumpAndSettle();
      expect(api.boxes.single, [10, 20, 80, 110]);
      await tapControl(tester, 'Хүрээлэх');
      await paintSelection(tester);
      expect(api.boxes, hasLength(2));
      expect(find.text('Сонголт 2'), findsOneWidget);
      expect(find.text('16 px'), findsNothing);
      await tapControl(tester, 'Нэмэлт тохиргоо');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '16 px'))
            .selected,
        isTrue,
      );
      await tapControl(tester, '8 px');
      expect(draft.removalMargin, 8);
      await tapControl(tester, 'Будах');
      await paintSelection(tester);
      await tapControl(tester, 'Сонголт нэмэх');
      await waitForSelection(tester, () => draft.masks.length == 3);
      await tester.pumpAndSettle();
      await paintSelection(tester);
      await tapControl(tester, 'Сонгосон тавилгыг арилгах · 4');
      await waitForSelection(tester, () => api.submitted.isNotEmpty);
      expect(api.submitted.single, ['box-1', 'box-2', 'brush-1', 'brush-2']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Direct brush removal awaits upload, blocks repeats and retries without duplicate masks',
    (tester) async {
      final (api, draft) = await openSelection(tester);
      await tapControl(tester, 'Будах');
      expect(find.text('Бийрийн хэмжээ'), findsOneWidget);
      await paintSelection(tester);
      await tapControl(tester, 'Баллуур');
      expect(find.byType(Slider), findsOneWidget);
      await paintSelection(tester);
      final editor = tester
          .widget<ObjectMaskEditor>(find.byType(ObjectMaskEditor))
          .controller;
      expect(editor.strokes.last.erase, isTrue);
      await tapControl(tester, 'Буцаах');
      expect(editor.strokes.single.erase, isFalse);
      await tapControl(tester, 'Цэвэрлэх');
      expect(editor.strokes, isEmpty);
      await tapControl(tester, 'Будах');
      await paintSelection(tester);
      const button = 'Сонгосон тавилгыг арилгах · 1';
      final target = find.text(button);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.tap(target);
      await waitForSelection(tester, () => api.uploads == 1);
      expect(api.submitted, isEmpty);
      api.uploadGate.complete();
      await waitForSelection(tester, () => api.submitted.isNotEmpty);
      await tester.pumpAndSettle();
      expect(api.submitted.single, ['brush-1']);
      expect(draft.removalMargin, 16);
      expect(editor.strokes, isEmpty);
      await tapControl(tester, button);
      expect(api.uploads, 1);
      expect(api.submitted.last, ['brush-1']);
      api.finishRemoval.complete();
      await tester.pumpAndSettle();
      expect(find.byType(RoomRemovalResultScreen), findsOneWidget);
    },
  );

  testWidgets(
    'A failed manual upload keeps paint for retry and never submits removal',
    (tester) async {
      final (api, draft) = await openSelection(tester);
      api.failUpload = true;
      api.uploadGate.complete();
      await tapControl(tester, 'Будах');
      await paintSelection(tester);
      await tapControl(tester, 'Сонгосон тавилгыг арилгах · 1');
      await waitForSelection(
        tester,
        () => find.text('Сонголтыг илгээж чадсангүй.').evaluate().isNotEmpty,
      );
      expect(api.submitted, isEmpty);
      expect(draft.masks, isEmpty);
      expect(
        tester
            .widget<ObjectMaskEditor>(find.byType(ObjectMaskEditor))
            .controller
            .strokes,
        isNotEmpty,
      );
    },
  );

  testWidgets('Fully erased paint cannot be uploaded or removed', (
    tester,
  ) async {
    final (api, draft) = await openSelection(tester);
    api.uploadGate.complete();
    await tapControl(tester, 'Будах');
    await paintSelection(tester);
    await tapControl(tester, 'Баллуур');
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(slider.max);
    await tester.pump();
    await paintSelection(tester);
    await tapControl(tester, 'Сонгосон тавилгыг арилгах · 1');
    await waitForSelection(
      tester,
      () => find.text('Арилгах хэсгээ будаж сонгоно уу.').evaluate().isNotEmpty,
    );
    expect(api.uploads, 0);
    expect(api.submitted, isEmpty);
    expect(draft.masks, isEmpty);
  });

  testWidgets(
    'Review includes pending paint and edited preview is not expanded twice',
    (tester) async {
      final (api, draft) = await openSelection(tester);
      api.uploadGate.complete();
      await tapControl(tester, 'Будах');
      await paintSelection(tester);
      await tapControl(tester, 'Нэмэлт тохиргоо');
      await tester.pumpAndSettle();
      await tapControl(tester, 'Сонголтоо шалгах');
      final editor = tester
          .widget<ObjectMaskEditor>(find.byType(ObjectMaskEditor))
          .controller;
      await waitForSelection(tester, () => editor.baseMask != null);
      await tester.pumpAndSettle();
      expect(draft.masks.single.id, 'brush-1');
      expect(draft.removalMargin, 16);
      await tapControl(tester, 'Баллуур');
      await paintSelection(tester);
      await tapControl(tester, 'Сонгосон тавилгыг арилгах · 1');
      await waitForSelection(tester, () => api.submitted.isNotEmpty);
      expect(api.submitted.single, ['brush-2']);
      expect(draft.removalMargin, 0);
    },
  );

  testWidgets('Tap, preview, confirm, retry and save the removal result', (
    tester,
  ) async {
    final bytes = File('assets/images/room_input.png').readAsBytesSync();
    final draft =
        RoomDesignProject(
            sourceImage: RoomImage(path: 'before.png', bytes: bytes),
          )
          ..width = 340
          ..height = 216;
    final api = RemovalApi(RoomImage(path: 'after.png', bytes: bytes));
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: FurnitureRemovalScreen(draft: draft, api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    final choose = find.text('Арилгах тавилга сонгох');
    await tester.ensureVisible(choose);
    await tester.tap(choose);
    await tester.pumpAndSettle();
    final editor = find.byType(ObjectMaskEditor);
    await tester.ensureVisible(editor);
    await tester.tapAt(tester.getCenter(editor));
    await tester.pumpAndSettle();
    expect(api.prompt![0], closeTo(170, .1));
    expect(api.prompt![1], closeTo(108, .1));
    expect(draft.masks.single.id, 'mask');
    expect(api.removals, 0);
    final confirm = find.text('Сонгосон тавилгыг арилгах · 1');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Алдаа гарлаа'), findsOneWidget);
    final retry = confirm;
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(find.text('Сонгосон тавилгыг арилгаж байна…'), findsOneWidget);
    expect(find.byType(RoomRemovalResultScreen), findsNothing);
    api.finishRemoval.complete();
    await tester.pumpAndSettle();
    final comparison = tester.widget<BeforeAfterSlider>(
      find.byType(BeforeAfterSlider),
    );
    expect(comparison.before, same(draft.sourceImage.bytes));
    expect(comparison.after, same(api.output.bytes));
    final save = find.text('Өрөөг хадгалах');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final project = ProjectStore.instance.find('local-removal-cleaned')!;
    expect(project.roomId, 'room');
    expect(project.backgroundImageId, 'cleaned');
    expect(project.emptyPath, 'after.png');
    final restart = find.text('Дахин боловсруулах');
    await tester.ensureVisible(restart);
    await tester.tap(restart);
    await tester.pumpAndSettle();
    expect(draft.workingImageId, 'original');
    expect(find.byType(RoomRemovalResultScreen), findsNothing);
  });
  testWidgets('Completed server job automatically opens real output', (
    tester,
  ) async {
    final bytes = File('assets/images/room_input.png').readAsBytesSync();
    final draft = RoomDesignProject(
      sourceImage: RoomImage(path: 'room.png', bytes: bytes),
    );
    final api = JobApi();
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AiInteriorScreen(draft: draft, api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ObjectMaskEditor), findsNothing);
    const prompt = 'Use a deep green sofa and soft wall lighting.';
    await tester.enterText(find.byType(TextField), prompt);
    final generate = find.text('Шинэ интерьер үүсгэх');
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(AiResultScreen), findsOneWidget);
    expect(api.submissions, 1);
    expect(api.submittedDraft!.preferences.prompt, prompt);
    expect(api.submittedDraft!.workingImage, same(draft.sourceImage));
    expect(api.submittedDraft!.masks, isEmpty);
    expect(api.cancellations, 0);
    expect(draft.sourceImage.bytes, bytes);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Empty room opens Android GLB placement without calling removal',
    (tester) async {
      final bytes = File('assets/images/room_input.png').readAsBytesSync();
      final source = RoomImage(path: 'room.png', bytes: bytes);
      final draft = RoomDesignProject(
        sourceImage: source,
        workflow: DesignWorkflow.furniture,
      );
      final api = RemovalApi(source);
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          home: FurnitureRemovalScreen(draft: draft, api: api),
        ),
      );
      final empty = find.text('Өрөө хоосон · Байрлуулах руу');
      await tester.ensureVisible(empty);
      await tester.tap(empty);
      await tester.pumpAndSettle();
      expect(find.byType(RoomRemovalResultScreen), findsOneWidget);
      expect(find.byType(BeforeAfterSlider), findsNothing);
      final place = find.text('Тавилга байрлуулах');
      await tester.ensureVisible(place);
      await tester.tap(place);
      // Check the route before the native surface attaches.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(GlbPlacementEditor), findsOneWidget);
      final project = ProjectStore.instance.find(draft.projectId!)!;
      expect(project.emptyPath, source.path);
      expect(project.roomId, isNull);
      expect(api.healthChecks, 0);
      expect(api.removals, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
  testWidgets(
    'A removal opened from a saved project keeps its name and placements',
    (tester) async {
      final bytes = File('assets/images/room_input.png').readAsBytesSync();
      final draft =
          RoomDesignProject(
              sourceImage: RoomImage(path: 'original.png', bytes: bytes),
            )
            ..projectId = 'existing-project'
            ..roomId = 'room'
            ..sourceImageId = 'original'
            ..workingImageId = 'new-background'
            ..workingImage = RoomImage(
              path: 'new-background.png',
              bytes: bytes,
            );
      await ProjectStore.instance.put(
        SavedDesignProject(
          id: draft.projectId!,
          name: 'Миний төсөл',
          jobId: '',
          sourceImageId: 'original',
          outputImageId: 'old-background',
          preferences: draft.preferences,
          created: 1,
          placements: [
            PlacedFurniture(instanceId: 'placed', furnitureId: 'item'),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: RoomRemovalResultScreen(draft: draft)),
      );
      final save = find.text('Өрөөг хадгалах');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final updated = ProjectStore.instance.find('existing-project')!;
      expect(updated.name, 'Миний төсөл');
      expect(updated.backgroundImageId, 'new-background');
      expect(updated.placements.single.instanceId, 'placed');
    },
  );

  test('Furniture records preserve quantities and optional unit prices', () {
    expect(
      DesignFurniture.fromJob(
        const AiGenerationJob(id: '1', status: 'completed'),
      ),
      isNull,
    );
    final items = DesignFurniture.fromJob(
      const AiGenerationJob(
        id: '1',
        status: 'completed',
        parameters: {
          'furniture': [
            {'name': 'Сандал', 'quantity': 2, 'unit_price_mnt': 100000},
            {'name': 'Ширээ', 'quantity': 1},
          ],
        },
      ),
    )!;
    expect(items.fold<int>(0, (n, item) => n + item.quantity), 3);
    expect(items.first.unitPrice, 100000);
    expect(items.last.unitPrice, isNull);
  });

  testWidgets('Polling failure retries existing job and cancel reaches API', (
    tester,
  ) async {
    final bytes = File('assets/images/room_input.png').readAsBytesSync();
    final draft = RoomDesignProject(
      sourceImage: RoomImage(path: 'room.png', bytes: bytes),
    );
    final api = JobApi()..failPoll = true;
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AiProcessingScreen(draft: draft, api: api),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Холболт тасарсан'), findsOneWidget);
    await tester.ensureVisible(find.text('Дахин оролдох'));
    await tester.tap(find.text('Дахин оролдох'));
    await tester.pump();
    expect(api.submissions, 1);
    expect(api.polls, 2);
    await tester.ensureVisible(find.text('Буцах'));
    await tester.tap(find.text('Буцах'));
    await tester.pump();
    expect(api.cancellations, 1);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Result comparison responds to image drag at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bytes = File('assets/images/room_input.png').readAsBytesSync();
    final draft = RoomDesignProject(
      sourceImage: RoomImage(path: 'room.png', bytes: bytes),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AiResultScreen(
          draft: draft,
          job: const AiGenerationJob(
            id: '1',
            status: 'completed',
            outputImageId: 'out',
          ),
          generatedBytes: bytes,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Таны шинэ орон зай'), findsOneWidget);
    final slider = find.descendant(
      of: find.byType(BeforeAfterSlider),
      matching: find.byType(Slider),
    );
    expect(tester.widget<Slider>(slider).value, .5);
    await tester.dragFrom(
      tester.getCenter(find.byType(Image).first),
      const Offset(70, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, greaterThan(.5));
    expect(find.text('Тооцоолсон үнэ'), findsNothing);
    expect(find.text('Тодорхойгүй'), findsNothing);
    final furniture = find.text('Тавилгуудыг үзэх');
    await tester.ensureVisible(furniture);
    await tester.tap(furniture);
    await tester.pumpAndSettle();
    expect(find.text('Тохижуулалтын тавилгууд'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
