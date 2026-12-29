import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class GuangyuModel {
  const GuangyuModel(this.id, this.label, {required this.supportsNegative, this.supportsReference = false});

  final String id;
  final String label;
  final bool supportsNegative;
  final bool supportsReference;
}

typedef _Status = ({List<GuangyuModel> models, Set<String> items, int queue});

class GuangyuClient {
  GuangyuClient(String endpoint) : _origin = _parseOrigin(endpoint.trim());

  final Uri _origin;
  final _connections = <HttpClient>{};
  final _closed = Completer<void>();

  // /run has no job ID. Two simultaneous callers could claim the same new file.
  static final _busy = <Uri>{};
  static const _png = [137, 80, 78, 71, 13, 10, 26, 10];

  static Uri _parseOrigin(String value) {
    final uri = Uri.tryParse(value.contains('://') ? value : 'http://$value');
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException('请填写光屿服务地址（主机和端口），不含账号、路径或参数');
    }
    return uri.replace(path: '/');
  }

  void close() {
    if (_closed.isCompleted) return;
    _closed.complete();
    for (final client in _connections) {
      client.close(force: true);
    }
  }

  Future<Uint8List> _request(String path, {List<int>? body, int limit = 2000000}) async {
    if (_closed.isCompleted) throw StateError('光屿连接已关闭');
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    _connections.add(client);
    Future<Uint8List> send() async {
      final request = await client.openUrl(body == null ? 'GET' : 'POST', _origin.replace(path: path));
      request.followRedirects = false;
      request.headers.set('X-Studio', '1');
      request.headers.contentType = ContentType.json;
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close();
      if (response.statusCode != 200 || response.contentLength > limit) throw const FormatException();
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > limit) throw const FormatException();
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    }

    try {
      return await send().timeout(Duration(seconds: path == '/status' ? 3 : 60));
    } finally {
      _connections.remove(client);
      client.close(force: true);
    }
  }

  Future<_Status> _status() async {
    try {
      final data = jsonDecode(utf8.decode(await _request('/status')));
      if (data is! Map || data['items'] is! List || data['queue'] is! int || !data.containsKey('base')) {
        throw const FormatException();
      }
      final int queue = data['queue'];
      final items = Set<String>.from(data['items']);
      final models = <GuangyuModel>[];
      if (data['image'] == true && queue >= 0) {
        if (data['base'] == true) {
          models.add(const GuangyuModel('base', 'Z-Image Base', supportsNegative: true));
        }
        models.add(const GuangyuModel('turbo', 'Z-Image Turbo', supportsNegative: false));
        final catalog = data['catalog'];
        if (catalog is Map) {
          final validId = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
          for (final entry in catalog.entries) {
            final String id = entry.key;
            final row = entry.value;
            if (!validId.hasMatch(id) || const {'base', 'turbo', 'wan', 'ask'}.contains(id)) continue;
            if (row case [String label, String kind, true, ...] when kind != 'video') {
              models.add(GuangyuModel(id, label,
                supportsNegative: row.length < 4 || row[3] != 1,
                supportsReference: kind == 'flux',
              ));
            }
          }
        }
      }
      return (models: models, items: items, queue: queue);
    } catch (_) {
      throw StateError('无法获取光屿状态，请检查服务地址与连接');
    }
  }

  Future<List<GuangyuModel>> models() async => (await _status()).models;

  static String _aspect(String text) {
    if (RegExp(r'方图|方形|1[:：]1|square', caseSensitive: false).hasMatch(text)) return '2';
    if (RegExp(r'横版|横屏|横图|宽屏|16[:：]9|landscape', caseSensitive: false).hasMatch(text)) return '0';
    if (RegExp(r'竖版|竖屏|竖图|手机壁纸|人像|自拍|9[:：]16|portrait', caseSensitive: false).hasMatch(text)) return '1';
    return '0';
  }

  static GuangyuModel _select(List<GuangyuModel> choices, String text, String? preset) {
    if (preset != null) {
      return choices.firstWhere((m) => m.id == preset,
        orElse: () => throw StateError('指定模型未就绪或不支持当前参数，未提交'));
    }
    if (choices.isEmpty) throw StateError('没有支持当前参数的可用图片模型，参考图需要 Flux，未提交');
    final prompt = text.toLowerCase();
    final styles = {
      '动漫|二次元|动画|漫画|anime': 'anime|动漫|二次元|pony|illustrious',
      '摄影|写实|照片|真人|photo': 'photo|real|写实|摄影',
      '快速|草稿|预览|fast': 'turbo|lightning',
      'flux': 'flux',
    };
    for (final style in styles.entries) {
      if (!RegExp(style.key).hasMatch(prompt)) continue;
      final matches = RegExp(style.value, caseSensitive: false);
      for (final model in choices) {
        if (matches.hasMatch('${model.id} ${model.label}')) return model;
      }
    }
    return choices.first;
  }

  static bool _startsWith(Uint8List bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  Future<Uint8List> generate({
    required String text,
    String? preset,
    String? aspect,
    String negative = '',
    Uint8List? reference,
    void Function(String)? onProgress,
  }) async {
    if (text.trim().isEmpty || text.trim().runes.length > 4000 || negative.runes.length > 2000 ||
        !const {null, '0', '1', '2'}.contains(aspect)) {
      throw const FormatException('请检查提示词（1–4000 字）、负面词（最多 2000 字）和画幅');
    }
    String? format;
    if (reference != null) {
      if (reference.length > 11000000) throw const FormatException('参考图不能超过 11 MB');
      if (_startsWith(reference, _png)) format = 'png';
      if (_startsWith(reference, const [255, 216, 255])) format = 'jpeg';
      if (format == null) throw const FormatException('参考图仅支持 PNG 或 JPEG');
    }
    if (!_busy.add(_origin)) throw StateError('光屿已有任务，请勿重复提交');
    try {
      final before = await _status();
      if (before.queue != 0) throw StateError('光屿队列非空或服务未就绪，未提交');
      final choices = before.models.where((m) =>
        (reference == null || m.supportsReference) && (negative.isEmpty || m.supportsNegative)).toList();
      final model = _select(choices, text, preset);
      final body = utf8.encode(jsonEncode({
        'mode': 'image', 'preset': model.id, 'aspect': aspect ?? _aspect(text),
        'seconds': '5', 'text': text.trim(), 'negative': negative, 'camera': 'Zoom In', 'seed': '',
        if (reference != null) 'image': 'data:image/$format;base64,${base64Encode(reference)}',
      }));
      onProgress?.call('正在提交 · ${model.label}');
      try {
        final reply = jsonDecode(utf8.decode(await _request('/run', body: body)));
        if (reply is! Map || !const {null, false, '', 0}.contains(reply['error'])) throw const FormatException();
        onProgress?.call('等待光屿生成 · ${model.label}');
        return await _result(before.items);
      } catch (_) {
        throw StateError('无法确认光屿任务或唯一结果，请在工作室查看，勿重复提交');
      }
    } finally {
      _busy.remove(_origin);
    }
  }

  Future<Uint8List> _result(Set<String> old) async {
    final elapsed = Stopwatch()..start();
    final added = <String>{};
    while (elapsed.elapsed < const Duration(minutes: 30)) {
      await _closed.future.timeout(const Duration(seconds: 5), onTimeout: () {});
      final status = await _status();
      added.addAll(status.items.difference(old));
      if (added.length > 1 || status.queue < 0) throw const FormatException();
      if (status.queue != 0 || added.isEmpty) continue;
      final name = added.single;
      if (!status.items.contains(name) || !RegExp(r'^[\p{L}\p{N}_.-]+\.png$', unicode: true).hasMatch(name)) {
        throw const FormatException();
      }
      final bytes = await _request('/media/$name', limit: 250000000);
      if (!_startsWith(bytes, _png)) throw const FormatException();
      return bytes;
    }
    throw TimeoutException('光屿等待超时');
  }
}
