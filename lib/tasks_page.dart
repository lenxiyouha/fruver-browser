import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'config.dart';
import 'api.dart';
import 'models.dart';
import 'player_page.dart';

/// 下载 / 视频任务页
class TasksPage extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  final String? initialUrl;
  final String? initialKind;

  /// 当前是否正显示任务页。放在 IndexedStack 里时，非激活状态不轮询，
  /// 避免用户在浏览页时后台每 3 秒打服务器、失败还弹全局提示。
  final bool active;

  const TasksPage({
    super.key,
    required this.config,
    required this.api,
    this.initialUrl,
    this.initialKind,
    this.active = false,
  });

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  final TextEditingController _url = TextEditingController();
  String _kind = 'video';
  List<Task> _tasks = [];
  Timer? _poll;
  bool _busy = false;

  // 每个任务的本地下载进度
  final Map<String, int> _dlProgress = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null) _url.text = widget.initialUrl!;
    if (widget.initialKind != null) _kind = widget.initialKind!;
    if (widget.active) {
      _refresh(silent: true);
      _startPoll();
    }
  }

  @override
  void didUpdateWidget(covariant TasksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUrl != null && widget.initialUrl != oldWidget.initialUrl) {
      _url.text = widget.initialUrl!;
    }
    if (widget.initialKind != null && widget.initialKind != oldWidget.initialKind) {
      _kind = widget.initialKind!;
    }
    if (widget.active != oldWidget.active) {
      if (widget.active) {
        _refresh(silent: true);
        _startPoll();
      } else {
        _poll?.cancel();
        _poll = null;
      }
    }
  }

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _url.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (!widget.config.configured) return;
    try {
      final list = await widget.api.listTasks();
      if (mounted) setState(() => _tasks = list);
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('连接服务器失败: $e')),
        );
      }
    }
  }

  Future<void> _submit() async {
    final url = _url.text.trim();
    if (url.isEmpty) return;
    if (!widget.config.configured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在「设置」里填写服务器 IP')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.submitTask(url, _kind);
      _url.clear();
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('任务已提交，服务器正在处理')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('提交失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 服务器已完成 -> 下载到手机本地（支持进度显示）
  Future<void> _download(Task t) async {
    final dest = await _getLocalPath(t.filename);
    _dlProgress[t.id] = 0;
    if (mounted) setState(() {});

    try {
      final req = http.Request('GET', Uri.parse(widget.api.fileUrl(t.id)));
      if (widget.config.token.isNotEmpty) {
        req.headers['X-Token'] = widget.config.token;
      }
      final resp = await req.send();
      final total = resp.contentLength ?? t.size;
      final file = File(dest);
      final sink = file.openWrite();
      int received = 0;
      await resp.stream.listen((chunk) {
        sink.add(chunk);
        received += chunk.length;
        final p = total > 0 ? (received * 100 / total).round() : 0;
        _dlProgress[t.id] = p;
        if (mounted) setState(() {});
      }).asFuture<void>();
      await sink.close();
      _dlProgress.remove(t.id);
      if (mounted) setState(() {});

      if (t.kind == 'video' && mounted) {
        final play = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('下载完成'),
            content: const Text('视频已保存到手机，是否现在播放？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('稍后'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('播放'),
              ),
            ],
          ),
        );
        if (play == true && mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PlayerPage(path: dest, title: t.filename),
            ),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存到: $dest')),
        );
      }
    } catch (e) {
      _dlProgress.remove(t.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('下载失败: $e')));
      }
    }
  }

  Future<String> _getLocalPath(String filename) async {
    final dir = await getApplicationDocumentsDirectory();
    final safe = filename.replaceAll(RegExp(r'[^\w.\-]'), '_');
    return '${dir.path}/$safe';
  }

  Future<void> _delete(Task t) async {
    try {
      await widget.api.deleteTask(t.id);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('下载 / 视频'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: () => _refresh()),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  controller: _url,
                  decoration: const InputDecoration(
                    hintText: '粘贴视频或文件链接',
                    prefixIcon: Icon(Icons.link),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoSegmentedControl<String>(
                        groupValue: _kind,
                        onValueChanged: (v) => setState(() => _kind = v),
                        children: const {
                          'video': Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Text('视频(转码)'),
                          ),
                          'file': Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Text('文件'),
                          ),
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('提交'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _tasks.isEmpty
                ? const Center(child: Text('暂无任务'))
                : ListView.builder(
                    itemCount: _tasks.length,
                    itemBuilder: (context, i) => _taskTile(_tasks[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _taskTile(Task t) {
    final dl = _dlProgress[t.id];
    Color statusColor;
    switch (t.status) {
      case 'done':
        statusColor = Colors.green;
        break;
      case 'error':
        statusColor = Colors.red;
        break;
      default:
        statusColor = Colors.orange;
    }
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  t.kind == 'video' ? Icons.movie : Icons.insert_drive_file,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                Text(t.kind, style: TextStyle(fontSize: 11, color: statusColor)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: (dl ?? t.progress) / 100.0,
                    minHeight: 6,
                  ),
                ),
                const SizedBox(width: 10),
                Text('${dl ?? t.progress}%', style: const TextStyle(fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    dl != null
                        ? '正在下载到手机…'
                        : t.message.isNotEmpty
                            ? t.message
                            : t.status,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (t.isDone && dl == null)
                  TextButton.icon(
                    onPressed: () => _download(t),
                    icon: const Icon(Icons.download, size: 18),
                    label: Text('下载 ${formatBytes(t.size)}'),
                  ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => _delete(t),
                  tooltip: '删除',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
