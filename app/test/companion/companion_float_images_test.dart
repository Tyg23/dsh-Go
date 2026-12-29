import 'package:dsh_app/companion/companion_float_images.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  UserChatItem user(int seq, String request) => UserChatItem(
    seq: seq,
    requestId: request,
    time: DateTime.utc(2026),
    text: 'question',
    images: const [],
    files: const [],
  );

  ToolChatItem tool(int seq, {ToolStatus status = ToolStatus.succeeded, Object? meta}) => ToolChatItem(
    callId: 'call-$seq',
    callSeq: seq,
    name: 'generate_image',
    arguments: '{}',
    status: status,
    meta: meta,
    resultParts: [ImagePart(ImageAttachment(attachmentId: 'photo-$seq', mediaType: 'image/png'))],
  );

  test('only successful attachments in the requested exchange are shown, once', () {
    final items = [
      user(1, 'old'),
      tool(2),
      user(3, 'now'),
      tool(2),
      tool(4, status: ToolStatus.failed),
      tool(5),
      tool(5),
      user(6, 'next'),
      tool(7),
    ];
    final photos = floatImageSources(items, 'reply:input:now', '');
    expect(photos.single.attachment?.attachmentId, 'photo-5');
    expect(floatImageSources(items, 'reply:input:missing', '![](x.png)'), isEmpty);
  });

  test('generated media and its Markdown reference share one preview; URLs are not fetched', () {
    final items = [
      user(1, 'now'),
      tool(2, meta: {
        'dsh-go/media': {
          'kind': 'image',
          'items': [{'path': '/workspace/a b.png'}],
        },
      }),
    ];
    const link = '![art](</workspace/a b.png>)';
    final photos = floatImageSources(items, 'reply:input:now',
        '$link ![](https://example.org/a.png) ![](content://docs/a.png) ![](chart.webp)');
    expect(photos.map((image) => image.path), ['/workspace/a b.png', 'chart.webp']);
    expect(photos.first.markup, link);
  });
}
