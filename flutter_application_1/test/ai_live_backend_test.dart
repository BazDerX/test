import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/room_design_project.dart';
import 'package:flutter_application_1/services/ai_api_service.dart';
import 'package:flutter_application_1/services/room_image_service.dart';
import 'package:flutter_application_1/widgets/object_mask_editor.dart';

void main() {
  test(
    'Flutter client uploads the bedroom, previews SAM masks and retrieves real LaMa results',
    () async {
      final folder = await Directory.systemTemp.createTemp('sanaa-live-');
      addTearDown(() => folder.delete(recursive: true));
      final api = AiApiService(
        baseUrl: const String.fromEnvironment(
          'SANAA_TEST_API_URL',
          defaultValue: 'http://127.0.0.1:8081',
        ),
        token: await File(const String.fromEnvironment('SANAA_TEST_TOKEN_FILE'))
            .readAsString()
            .then((token) => token.trim()),
        images: RoomImageService(
          store: (bytes, extension, sourcePath) async {
            final file = await File(
              '${folder.path}/${sourcePath.split('/').last}',
            ).writeAsBytes(bytes);
            return file.path;
          },
        ),
      );
      addTearDown(api.close);
      final health = await api.health();
      expect((health['capabilities'] as Map)['segmentation'], isTrue);
      expect((health['capabilities'] as Map)['removal'], isTrue);
      final source = File('backend/ai_training/new_room_test.png');
      final draft = RoomDesignProject(
        sourceImage: RoomImage(
          path: source.absolute.path,
          bytes: await source.readAsBytes(),
        ),
      );
      await api.prepareSource(draft);
      expect(draft.width, 1167);
      expect(draft.height, 807);
      final originalId = draft.sourceImageId;
      final roomId = draft.roomId;
      final mapping = ImageCoverTransform(
        const Size(1167, 807),
        const Size(342, 260),
      );
      final point = mapping.toImage(const Offset(198, 182));
      for (var pass = 0; pass < 2; pass++) {
        final mask = await api.segment(draft, point: [point.dx, point.dy]);
        expect(mask.manual, isFalse);
        expect(mask.overlay.length, greaterThan(100));
        draft.masks.add(mask);
        await api.removeFurniture(draft);
        expect(draft.roomId, roomId);
        expect(draft.workingImageId, isNot(originalId));
        expect(draft.cleaned, isTrue);
        expect(draft.masks, isEmpty);
        expect(
          draft.workingImage.bytes,
          isNot(orderedEquals(draft.sourceImage.bytes)),
        );
        expect(
          draft.workingImage.bytes,
          await api.imageBytes(draft.workingImageId!),
        );
        draft.workingImage = draft.sourceImage;
        draft.workingImageId = originalId;
      }
    },
    skip: !const bool.fromEnvironment('SANAA_LIVE_TEST'),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
