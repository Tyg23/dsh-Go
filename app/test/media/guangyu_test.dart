import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/media/guangyu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
  late HttpServer server;
  late GuangyuClient client;
  late Map<String, Object> status;
  late List<String> paths;
  late List<Map<String, dynamic>> posts;
  late List<String> outputs;
  late bool redirect;

  setUp(() async {
    paths = [];
    posts = [];
    outputs = ['new.png'];
    redirect = false;
    status = {
      'image': true,
      'video': true,
      'base': true,
      'queue': 0,
      'items': ['old.png'],
      'catalog': {
        'anime': ['Anime', 'image', true, 20],
        'edit': ['Edit', 'flux', true, 1],
        'bad/id': ['Bad', 'image', true],
        'movie': ['Movie', 'video', true],
        'turbo': ['Override', 'flux', true],
        'offline': ['Offline', 'flux', false],
      },
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = GuangyuClient('${server.address.address}:${server.port}');
    server.listen((request) async {
      expect(request.headers.value('X-Studio'), '1');
      paths.add(request.uri.path);
      final response = request.response;
      switch (request.uri.path) {
        case '/status':
          response.write(jsonEncode(status));
        case '/run':
          expect(request.method, 'POST');
          posts.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>);
          if (redirect) {
            response.statusCode = 303;
            response.headers.set('location', '/unexpected');
          } else {
            status['items'] = ['old.png', ...outputs];
            response.write('{}');
          }
        case '/media/new.png':
          response.add(png);
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('catalog excludes videos, unavailable and reserved overrides', () async {
    final models = await client.models();
    expect(models.map((m) => m.id), ['base', 'turbo', 'anime', 'edit']);
    expect(models.where((m) => m.supportsReference).single.id, 'edit');
    expect(models.where((m) => m.supportsNegative).map((m) => m.id), ['base', 'anime']);
    status['image'] = false;
    expect(await client.models(), isEmpty);
  });

  test('invalid input, incompatible locks and busy queues never submit', () async {
    await expectLater(client.generate(text: 'x', reference: Uint8List(5)), throwsFormatException);
    await expectLater(client.generate(text: 'x', aspect: '3'), throwsFormatException);
    expect(paths, isEmpty);
    await expectLater(client.generate(text: 'x', preset: 'offline'), throwsStateError);
    await expectLater(client.generate(text: 'x', preset: 'base', reference: png), throwsStateError);
    await expectLater(client.generate(text: 'x', preset: 'turbo', negative: 'blur'), throwsStateError);
    status['queue'] = 1;
    await expectLater(client.generate(text: 'x'), throwsStateError);
    expect(posts, isEmpty);
  });

  test('smart selection uses prompt, blocks concurrent jobs and fetches only the new PNG', () async {
    final pending = client.generate(text: '动漫竖图', negative: 'blur');
    await expectLater(client.generate(text: 'duplicate'), throwsStateError);
    expect(await pending, png);
    expect(posts.single['preset'], 'anime');
    expect(posts.single['aspect'], '1');
    expect(posts.single['negative'], 'blur');
    expect(paths, ['/status', '/run', '/status', '/media/new.png']);
  });

  test('reference forces Flux and ambiguous results are never downloaded', () async {
    outputs = ['one.png', 'two.png'];
    await expectLater(client.generate(text: '动漫', reference: png), throwsStateError);
    expect(posts.single['preset'], 'edit');
    expect(posts.single['image'], 'data:image/png;base64,${base64Encode(png)}');
    expect(paths, ['/status', '/run', '/status']);
  });

  test('explicit model and aspect win; redirects are not followed or retried', () async {
    redirect = true;
    await expectLater(client.generate(text: '动漫竖图', preset: 'base', aspect: '2'), throwsStateError);
    expect(posts.single['preset'], 'base');
    expect(posts.single['aspect'], '2');
    expect(paths, ['/status', '/run']);
  });
}
