import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dsh_client/dsh_client.dart';

import '../state/artifact_files.dart' show maxThumbnailBytes;
import '../state/artifacts.dart' show resolveWorkspaceLink;

typedef FloatImage = ({String? path, ImageAttachment? attachment, String? markup});

final _image = RegExp(r'!\[[^\]\n]*\]\(\s*(<[^>\n]+>|[^)\s]+)\s*\)');
final _raster = RegExp(r'\.(png|jpe?g|webp|gif)$', caseSensitive: false);

/// Full-mode memory rows use `reply:<source>:<request>`. A different turn's
/// tool output, including a late result for an earlier call, is not her reply.
List<FloatImage> floatImageSources(Iterable<ChatItem> items, String source, String text) {
  final images = <String, FloatImage>{};
  int? input;
  for (final item in items) {
    if (item is UserChatItem) {
      if (input != null) break;
      final request = item.requestId;
      if (request != null && request.isNotEmpty && source.endsWith(':$request')) input = item.seq;
      continue;
    }
    if (input == null || item is! ToolChatItem || item.status != ToolStatus.succeeded ||
        (item.callSeq ?? item.seq ?? -1) <= input) continue;
    final media = MediaMeta.fromToolMeta(item.meta);
    if (media != null) {
      if (media.kind != MediaKind.image || media.status != MediaStatus.done) continue;
      for (final file in media.items) {
        if (!file.isVideo && _raster.hasMatch(file.path)) {
          images[file.path] = (path: file.path, attachment: null, markup: null);
        }
      }
    } else {
      for (final part in item.resultParts.whereType<ImagePart>()) {
        final ref = part.attachment;
        if (ref.attachmentId.isEmpty || (ref.bytes ?? 0) > maxThumbnailBytes) continue;
        images['attachment:${ref.attachmentId}'] = (path: null, attachment: ref, markup: null);
      }
    }
  }
  if (input == null) return const [];
  for (final match in _image.allMatches(text)) {
    final path = resolveWorkspaceLink(match[1]!);
    if (path != null && _raster.hasMatch(path)) {
      images[path] = (path: path, attachment: null, markup: match[0]);
    }
  }
  // Four 256px RGBA thumbnails cost at most 1 MiB in a bubble.
  return images.values.take(4).toList();
}

Future<List<Map<String, Object>>> companionFloatImages(
  DshClient client,
  String session,
  Iterable<ChatItem> items, {
  required String source,
  required String text,
  required bool Function() current,
}) async {
  final result = <Map<String, Object>>[];
  for (final image in floatImageSources(items, source, text)) {
    if (!current()) return const [];
    try {
      final Uint8List bytes;
      if (image.attachment case final attachment?) {
        bytes = (await client.attachment(session, attachment)).bytes;
      } else {
        // Even on this phone, the session's file service must grant the read.
        // Never pass a model-written path straight to Android's filesystem.
        final data = BytesBuilder(copy: false);
        await client.readFile(session, image.path!, maxBytes: maxThumbnailBytes, onChunk: (chunk) {
          if (data.length + chunk.length > maxThumbnailBytes || !current()) throw const FormatException('unavailable');
          data.add(chunk);
        });
        bytes = data.takeBytes();
      }
      if (bytes.isEmpty || bytes.length > maxThumbnailBytes || !current()) continue;
      final png = await _thumbnail(bytes);
      if (png != null) result.add({'png': png, 'markup': ?image.markup});
    } on Exception {
      // An unavailable attachment must not hide the text or the other images.
      continue;
    }
  }
  return current() ? result : const [];
}

Future<Uint8List?> _thumbnail(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (w, h) {
      if (w * h > 4096 * 4096) throw const FormatException('image too large');
      final scale = math.min(1.0, 256 / math.max(w, h));
      return ui.TargetImageSize(width: math.max(1, (w * scale).round()), height: math.max(1, (h * scale).round()));
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
