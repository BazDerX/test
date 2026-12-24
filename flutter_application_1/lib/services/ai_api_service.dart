import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'room_image_service.dart';

import '../models/ai_generation_job.dart';
import '../models/room_design_project.dart';

class AiApiException implements Exception {
  const AiApiException(this.message, {this.status, this.code});
  final String message;
  final int? status;
  final String? code;
  @override
  String toString() => message;
}

class AiApiService {
  AiApiService({
    http.Client? client,
    String? baseUrl,
    String? token,
    RoomImageService? images,
  }) : _client = client ?? http.Client(),
       _images = images ?? RoomImageService.instance,
       baseUrl = (baseUrl ?? const String.fromEnvironment('SANAA_API_URL'))
           .replaceAll(RegExp(r'/$'), ''),
       token = token ?? const String.fromEnvironment('SANAA_API_TOKEN');
  static final instance = AiApiService();
  final http.Client _client;
  final RoomImageService _images;
  final String baseUrl, token;
  bool get configured => baseUrl.isNotEmpty && token.isNotEmpty;
  Map<String, String> get headers => {'Authorization': 'Bearer $token'};
  Uri _uri(String path) {
    if (!configured) {
      throw const AiApiException(
        'AI сервер тохируулаагүй байна. Серверийн хаяг болон хандалтын түлхүүрийг тохируулна уу.',
      );
    }
    final uri = Uri.tryParse('$baseUrl$path');
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw const AiApiException('Серверийн хаяг буруу байна.');
    }
    return uri;
  }

  Future<http.Response> _send(
    http.BaseRequest request, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    try {
      final response = await (() async => http.Response.fromStream(
        await _client.send(request),
      ))().timeout(timeout);
      if (response.statusCode >= 400) {
        String message =
            'Сервер хүсэлтийг гүйцэтгэсэнгүй (${response.statusCode}).';
        String? code;
        try {
          final error =
              (jsonDecode(utf8.decode(response.bodyBytes)) as Map)['error']
                  as Map?;
          message = error?['message'] as String? ?? message;
          code = error?['code'] as String?;
        } catch (_) {}
        throw AiApiException(message, status: response.statusCode, code: code);
      }
      return response;
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw const AiApiException(
        'Серверийн хариу удаж байна. Холболтоо шалгаад дахин оролдоно уу.',
      );
    } catch (_) {
      throw const AiApiException(
        'AI сервертэй холбогдож чадсангүй. Хаяг болон сүлжээг шалгана уу.',
      );
    }
  }

  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final request = http.Request(method, _uri(path))
      ..headers.addAll({...headers, 'Content-Type': 'application/json'});
    if (body != null) request.body = jsonEncode(body);
    return _decode(await _send(request, timeout: timeout));
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      throw const AiApiException('Сервер буруу хэлбэрийн хариу буцаалаа.');
    }
  }

  Future<Map<String, dynamic>> health() => _json('GET', '/health');
  Future<void> ensureUploaded(RoomDesignProject draft) async {
    if (draft.roomId != null) return;
    final request = http.MultipartRequest('POST', _uri('/api/rooms'))
      ..headers.addAll(headers)
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          draft.sourceImage.bytes,
          filename: 'room.jpg',
        ),
      );
    final response = await _send(request);
    final json = _decode(response);
    final image = json['image'];
    if (json['room_id'] case final String roomId when roomId.isNotEmpty) {
      if (image
          case {
            'id': final String id,
            'width': final int width,
            'height': final int height,
          }
          when id.isNotEmpty && width > 0 && height > 0) {
        draft.roomId = roomId;
        draft.sourceImageId = draft.workingImageId = id;
        draft.width = width;
        draft.height = height;
        return;
      }
    }
    throw const AiApiException('Сервер зургийн мэдээллийг буруу буцаалаа.');
  }

  Future<void> prepareSource(RoomDesignProject draft) async {
    await ensureUploaded(draft);
    if (draft.sourceNormalized) return;
    final id = draft.sourceImageId!;
    final source = await storedImage(id);
    draft.sourceImage = source;
    if (draft.workingImageId == id) draft.workingImage = source;
    draft.sourceNormalized = true;
  }

  Future<Uint8List> imageBytes(String id, {bool overlay = false}) async {
    final request = http.Request(
      'GET',
      _uri('/api/images/$id${overlay ? '?overlay=true' : ''}'),
    )..headers.addAll(headers);
    return (await _send(request)).bodyBytes;
  }

  Future<RoomImage> storedImage(String id) async {
    final bytes = await imageBytes(id);
    return _images.importImage(
      XFile.fromData(bytes, name: '$id.png', path: '$id.png'),
      fromServer: true,
    );
  }

  Future<SelectedObjectMask> segment(
    RoomDesignProject draft, {
    List<double>? point,
    List<double>? box,
  }) async {
    await ensureUploaded(draft);
    final json = await _json(
      'POST',
      '/api/segment',
      body: {
        'room_id': draft.roomId,
        'image_id': draft.workingImageId,
        'point': ?point,
        'box': ?box,
      },
      timeout: const Duration(minutes: 3),
    );
    final id = json['id'] as String;
    return SelectedObjectMask(
      id: id,
      overlay: await imageBytes(id, overlay: true),
      manual: false,
    );
  }

  Future<List<({String category, double confidence, List<double> box})>>
  detectFurniture(RoomDesignProject draft) async {
    await ensureUploaded(draft);
    final result = await _json(
      'POST',
      '/api/detect-furniture',
      body: {'room_id': draft.roomId, 'image_id': draft.workingImageId},
    );
    return [
      for (final item in result['detections'] as List)
        (
          category: item['category'] as String,
          confidence: (item['confidence'] as num).toDouble(),
          box: (item['box'] as List)
              .map((value) => (value as num).toDouble())
              .toList(),
        ),
    ];
  }

  Future<SelectedObjectMask> uploadMask(
    RoomDesignProject draft,
    Uint8List png,
  ) async {
    await ensureUploaded(draft);
    final request = http.MultipartRequest('POST', _uri('/api/masks'))
      ..headers.addAll(headers)
      ..fields.addAll({
        'room_id': draft.roomId!,
        'image_id': draft.workingImageId!,
      })
      ..files.add(
        http.MultipartFile.fromBytes('file', png, filename: 'mask.png'),
      );
    final json = _decode(await _send(request));
    final id = json['id'] as String;
    return SelectedObjectMask(
      id: id,
      overlay: await imageBytes(id, overlay: true),
      manual: true,
    );
  }

  final _pendingRemoval = Expando<(String, String)>('pending removal');

  Map<String, Object?> _removalMaskRequest(RoomDesignProject draft) => {
    'room_id': draft.roomId,
    'image_id': draft.workingImageId,
    'mask_ids': draft.masks.map((mask) => mask.id).toList(),
    'dilation_at_1024': draft.removalMargin,
  };

  Future<Uint8List> previewRemovalMask(RoomDesignProject draft) async {
    final request = http.Request('POST', _uri('/api/masks/preview'))
      ..headers.addAll(headers)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(_removalMaskRequest(draft));
    final result = await _send(request);
    if (result.statusCode != 200) _decode(result);
    return result.bodyBytes;
  }

  Future<void> removeFurniture(RoomDesignProject draft) async {
    if (draft.masks.isEmpty) {
      throw const AiApiException('Арилгах хэсгээ сонгоно уу.');
    }
    final maskIds = draft.masks.map((m) => m.id).toList();
    final request = {
      ..._removalMaskRequest(draft),
      'seed': draft.preferences.seed,
    };
    final key = jsonEncode(request);
    final pending = _pendingRemoval[draft];
    late final String id;
    if (pending != null && pending.$1 == key) {
      id = pending.$2;
    } else {
      final json = await _json(
        'POST',
        '/api/remove-furniture',
        body: request,
        timeout: const Duration(minutes: 15),
      );
      if (json
          case {
            'id': final String outputId,
            'kind': 'cleaned',
            'room_id': final String roomId,
            'width': final int width,
            'height': final int height,
          }
          when outputId.isNotEmpty &&
              roomId == draft.roomId &&
              width == draft.width &&
              height == draft.height) {
        id = outputId;
        _pendingRemoval[draft] = (key, id);
      } else {
        throw const AiApiException(
          'Сервер боловсруулсан зургийн мэдээллийг буруу буцаалаа.',
        );
      }
    }
    final image = await storedImage(id);
    draft.acceptedMaskIds.addAll(maskIds);
    draft.workingImageId = id;
    draft.workingImage = image;
    draft.masks.clear();
    _pendingRemoval[draft] = null;
  }

  Future<AiGenerationJob> generate(RoomDesignProject draft) async {
    final preferences = draft.preferences;
    final fromSource = draft.workflow == DesignWorkflow.generation;
    await ensureUploaded(draft);
    final result = await _json(
      'POST',
      '/api/generate',
      body: {
        ...preferences.toJson(),
        'room_id': draft.roomId,
        'image_id': fromSource ? draft.sourceImageId : draft.workingImageId,
        'mask_ids': fromSource
            ? <String>[]
            : draft.masks.map((m) => m.id).toList(),
      },
    );
    final job = AiGenerationJob.fromJson(result);
    if (job.id.isEmpty || draft.previousJobIds.contains(job.id)) {
      throw const AiApiException('Сервер шинэ ажил үүсгэсэнгүй.');
    }
    return job;
  }

  Future<AiGenerationJob> job(String id) async =>
      AiGenerationJob.fromJson(await _json('GET', '/api/jobs/$id'));
  Future<void> cancel(String id) async {
    await _json('POST', '/api/jobs/$id/cancel');
  }

  Future<SavedDesignProject> saveProject(String jobId, String name) async =>
      SavedDesignProject.fromJson(
        await _json(
          'POST',
          '/api/projects',
          body: {'job_id': jobId, 'name': name},
        ),
      );
  Future<List<SavedDesignProject>> projects() async =>
      ((await _json('GET', '/api/projects'))['projects'] as List)
          .map(
            (j) => SavedDesignProject.fromJson(
              Map<String, dynamic>.from(j as Map),
            ),
          )
          .toList();
  void close() => _client.close();
}
