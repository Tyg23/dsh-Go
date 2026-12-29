import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../media/guangyu.dart';
import '../../../media/guangyu_prefs.dart';
import '../../chat/widgets/image_actions.dart' show saveImageToGallery;

class GuangyuTile extends StatelessWidget {
  const GuangyuTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.palette_outlined),
    title: const Text('光屿 · ComfyUI'),
    subtitle: const Text('连接工作室，智能匹配或手动锁定预设'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GuangyuPage())),
  );
}

class GuangyuPage extends StatefulWidget {
  const GuangyuPage({super.key, this.initialPrompt = '', this.returnImage = false, this.reference});
  final String initialPrompt;
  final bool returnImage;
  final Uint8List? reference;

  @override
  State<GuangyuPage> createState() => _GuangyuPageState();
}

class _GuangyuPageState extends State<GuangyuPage> {
  final endpoint = TextEditingController();
  final prompt = TextEditingController();
  final negative = TextEditingController();
  final scroll = ScrollController();
  GuangyuClient? client;
  List<GuangyuModel> models = [];
  String? preset, aspect;
  bool ready = false, enabled = false, pro = false;
  String status = '';
  Uint8List? reference, result;

  @override
  void initState() {
    super.initState();
    prompt.text = widget.initialPrompt;
    reference = widget.reference;
    load();
  }

  Future<void> load() async {
    try {
      final prefs = await GuangyuPrefs.load();
      if (!mounted) return;
      endpoint.text = prefs.endpoint;
      enabled = prefs.enabled;
      preset = prefs.preset;
      aspect = prefs.aspect;
      negative.text = prefs.negative;
      pro = preset != null || aspect != null || negative.text.isNotEmpty;
    } catch (_) {
      status = '未能读取本机设置，请重新填写。';
    }
    if (mounted) setState(() => ready = true);
  }

  @override
  void dispose() {
    client?.close();
    for (final c in [endpoint, prompt, negative]) {
      c.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  Future<void> run({bool generate = false, bool save = false}) async {
    if (client != null) return;
    FocusScope.of(context).unfocus();
    GuangyuClient? task;
    try {
      final api = GuangyuClient(endpoint.text);
      task = api;
      setState(() {
        client = api;
        status = save ? '保存中…' : '正在检查光屿状态…';
      });
      if (save) {
        final ok = await GuangyuPrefs(endpoint: endpoint.text.trim(), enabled: enabled,
          preset: pro ? preset : null, aspect: pro ? aspect : null, negative: pro ? negative.text : '').save();
        if (mounted && client == api) setState(() => status = ok ? '设置已保存在本机' : '保存失败');
      } else if (!generate) {
        final list = await api.models();
        if (mounted && client == api) setState(() {
          models = list;
          status = list.isEmpty ? '已连接，暂无可用图片模型' : '已连接 · ${list.length} 个图片预设';
        });
      } else {
        final png = await api.generate(text: prompt.text, reference: reference,
          preset: pro ? preset : null, aspect: pro ? aspect : null, negative: pro ? negative.text : '',
          onProgress: (message) {
            if (mounted && client == api) setState(() => status = message);
          });
        if (!mounted || client != api) return;
        setState(() {
          result = png;
          status = '生成完成';
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
        });
      }
    } catch (e) {
      if (mounted && client == task) setState(() => status = switch (e) {
        FormatException() => e.message,
        StateError() => e.message,
        _ => '操作失败，请检查连接和工作室状态。',
      });
    } finally {
      task?.close();
      if (mounted && client == task) setState(() => client = null);
    }
  }

  Future<void> pick() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (!mounted || file == null) return;
      final length = await file.length();
      if (length != null && length > 11000000) throw const FormatException();
      final data = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (data.length + chunk.length > 11000000) throw const FormatException();
        data.add(chunk);
      }
      if (mounted) setState(() => reference = data.takeBytes());
    } catch (_) {
      if (mounted) setState(() => status = '请选择不超过 11 MB 的 PNG 或 JPEG 图片');
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = client != null;
    final selected = models.where((m) => m.id == preset).firstOrNull;
    final image = result;
    return Scaffold(
      appBar: AppBar(title: const Text('光屿 · ComfyUI'), actions: [
        TextButton(onPressed: !ready || busy ? null : () => run(save: true), child: const Text('保存设置')),
      ]),
      body: !ready ? const Center(child: CircularProgressIndicator()) : SafeArea(child: ListView(
        controller: scroll, padding: const EdgeInsets.all(16), children: [
          AbsorbPointer(absorbing: busy, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: endpoint, autocorrect: false, enableSuggestions: false, keyboardType: TextInputType.url,
              onChanged: (_) => setState(() { models = []; status = ''; }),
              decoration: InputDecoration(labelText: '光屿工作室地址', hintText: 'http://主机:端口',
                suffixIcon: IconButton(icon: const Icon(Icons.refresh), tooltip: '测试连接并刷新预设', onPressed: () => run()))),
            const Text('只连接你信任的工作室。HTTP 不加密；生成时发送提示词和选中的参考图。'),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('在聊天生成菜单中优先显示光屿'),
              value: enabled, onChanged: (v) => setState(() => enabled = v)),
            SegmentedButton<bool>(segments: const [ButtonSegment(value: false, label: Text('智能匹配')),
              ButtonSegment(value: true, label: Text('专业设置'))], selected: {pro},
              onSelectionChanged: (s) => setState(() => pro = s.single)),
            const SizedBox(height: 12),
            if (pro) ...[
              DropdownButtonFormField<String>(key: ValueKey(preset), initialValue: preset ?? '', isExpanded: true,
                decoration: const InputDecoration(labelText: '模型预设 · 点地址旁刷新获取'), items: [
                  const DropdownMenuItem(value: '', child: Text('自动匹配')),
                  if (preset != null && selected == null) DropdownMenuItem(value: preset, child: Text('$preset（待验证）')),
                  for (final m in models) DropdownMenuItem(value: m.id, child: Text(m.label, overflow: TextOverflow.ellipsis)),
                ], onChanged: (v) => setState(() => preset = v == '' ? null : v)),
              DropdownButtonFormField<String>(initialValue: aspect ?? '', decoration: const InputDecoration(labelText: '画幅'),
                items: [for (final entry in const {'': '自动', '0': '横图', '1': '竖图', '2': '方图'}.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value))],
                onChanged: (v) => setState(() => aspect = v == '' ? null : v)),
              TextField(controller: negative, decoration: InputDecoration(labelText: '反向提示词',
                helperText: selected?.supportsNegative == false ? '此模型不支持，请留空' : null)),
            ] else const Text('根据描述中的风格、画幅关键词和可用预设匹配，参考图只使用 Flux。'),
            TextField(controller: prompt, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: '画面描述')),
            if (reference case final bytes?) Image.memory(bytes, height: 100, cacheWidth: 320,
              errorBuilder: (_, _, _) => const Text('无法预览参考图')),
            TextButton.icon(onPressed: reference == null ? pick : () => setState(() => reference = null),
              icon: const Icon(Icons.image_outlined), label: Text(reference == null ? '添加参考图 · Flux' : '移除参考图')),
          ])),
          if (status.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(status)),
          if (busy) ...[
            const LinearProgressIndicator(),
            TextButton(onPressed: () { client?.close(); setState(() { client = null; status = '已停止等待，已提交的任务可能仍在工作室运行。'; }); },
              child: const Text('停止等待')),
          ] else FilledButton(onPressed: () => run(generate: true), child: Text(image == null ? '生成图片' : '重新生成')),
          if (image != null) ...[
            const SizedBox(height: 16),
            Image.memory(image, cacheWidth: 1080, errorBuilder: (_, _, _) => const Text('图片解码失败')),
            Wrap(alignment: WrapAlignment.center, children: [
              TextButton(onPressed: () => saveImageToGallery(context, () async => image, name: 'Guangyu-${DateTime.now().millisecondsSinceEpoch}.png'), child: const Text('保存到相册')),
              if (widget.returnImage) TextButton(onPressed: busy ? null : () => Navigator.pop(context, image), child: const Text('添加到对话')),
            ]),
          ],
        ],
      )),
    );
  }
}
