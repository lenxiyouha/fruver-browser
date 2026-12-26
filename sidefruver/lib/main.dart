import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'config.dart';
import 'version.dart';

/// 通过 iOS 原生通道打开外部链接 / 复制文本
class Launcher {
  static const _channel = MethodChannel('com.fruver.sidefruver/launcher');

  static Future<bool> openUrl(String url) async {
    try {
      final r = await _channel.invokeMethod<bool>('openUrl', {'url': url});
      return r ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> copyText(String text) async {
    try {
      final r = await _channel.invokeMethod<bool>('copyText', {'text': text});
      return r ?? true;
    } catch (_) {
      return false;
    }
  }

  /// 通过 iOS 原生文件选择器读取 .p12 / .pfx 证书，返回 Base64
  static Future<String?> pickCertificate() async {
    try {
      return await _channel.invokeMethod<String>('pickCertificate');
    } catch (_) {
      return null;
    }
  }
}

/// MD3 Expressive 主题
ThemeData _buildTheme(Brightness brightness) {
  const seed = Color(0xFF6750A4);
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'RobotoFlex',
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: scheme.onSurface,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outlineVariant),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 80,
      backgroundColor: scheme.surfaceContainer,
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          )),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SideFruverApp());
}

class SideFruverApp extends StatefulWidget {
  const SideFruverApp({super.key});

  @override
  State<SideFruverApp> createState() => _SideFruverAppState();
}

class _SideFruverAppState extends State<SideFruverApp> {
  ThemeMode _mode = ThemeMode.system;

  void toggleTheme() {
    setState(() {
      _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      themeMode: _mode,
      home: MainShell(toggleTheme: toggleTheme, themeMode: _mode),
    );
  }
}

class MainShell extends StatefulWidget {
  final VoidCallback toggleTheme;
  final ThemeMode themeMode;
  const MainShell({super.key, required this.toggleTheme, required this.themeMode});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  late AppConfig _config;
  late ApiService _api;

  @override
  void initState() {
    super.initState();
    _config = AppConfig();
    _api = ApiService(_config);
    _load();
  }

  Future<void> _load() async {
    final c = await AppConfig.load();
    if (!mounted) return;
    setState(() {
      _config = c;
      _api = ApiService(c);
    });
  }

  void updateConfig(AppConfig c) {
    c.save();
    setState(() {
      _config = c;
      _api = ApiService(c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeTab(config: _config, api: _api, onGo: (i) => setState(() => _index = i)),
      AnisetteTab(config: _config, api: _api, onConfig: updateConfig),
      LiveTab(config: _config, api: _api),
      RenewTab(config: _config, api: _api),
      SettingsTab(
        config: _config,
        api: _api,
        onConfig: updateConfig,
        toggleTheme: widget.toggleTheme,
        themeMode: widget.themeMode,
      ),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.space_dashboard_outlined),
              selectedIcon: Icon(Icons.space_dashboard), label: '主页'),
          NavigationDestination(icon: Icon(Icons.key_outlined),
              selectedIcon: Icon(Icons.key), label: 'Apple ID'),
          NavigationDestination(icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2), label: 'LiveContainer'),
          NavigationDestination(icon: Icon(Icons.autorenew_outlined),
              selectedIcon: Icon(Icons.autorenew), label: '续签'),
          NavigationDestination(icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune), label: '设置'),
        ],
      ),
    );
  }
}

/// MD3 Expressive 统一圆角卡片（规避 Flutter 3.24/3.50 的 CardTheme 类型差异）
class Md3Card extends StatelessWidget {
  final Widget? child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  const Md3Card({super.key, this.child, this.padding, this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: color ?? cs.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

/// 通用状态徽章
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  const StatusPill({super.key, required this.label, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(
        color: color.withOpacity(0.14),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// 主页
class HomeTab extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  final ValueChanged<int> onGo;
  const HomeTab({super.key, required this.config, required this.api, required this.onGo});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  Map<String, dynamic>? _health;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant HomeTab old) {
    super.didUpdateWidget(old);
    if (old.config.serverBase != widget.config.serverBase) _refresh();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final h = await widget.api.health();
      if (!mounted) return;
      setState(() { _health = h; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = '$e'; _loading = false; _health = null; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final anisetteOnline = _health?['anisette'] == 'online';
    final lc = _health?['livecontainer'] as Map<String, dynamic>?;
    final lcReady = lc?['available'] == true;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SideFruver', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text('自建 Apple ID 服务器 · LiveContainer', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: _refresh,
                  tooltip: '刷新',
                  icon: _loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
        ),
        // Expressive Hero 卡片
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                gradient: LinearGradient(
                  colors: [cs.primary, cs.tertiary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(Icons.cloud_download_rounded, color: Colors.white, size: 28),
                      ),
                      StatusPill(
                        label: anisetteOnline ? '服务器在线' : (_error != null ? '未连接' : '检测中'),
                        color: Colors.white,
                        icon: anisetteOnline ? Icons.check_circle : Icons.cloud_off,
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text('一键侧载中心', style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text('由你自己的 Rust Anisette 服务器提供 Apple ID 签名能力，'
                      '搭配 LiveContainer 突破免费账号 App 数量限制。',
                      style: TextStyle(color: Colors.white.withOpacity(0.9), height: 1.5)),
                  const SizedBox(height: 22),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: cs.primary,
                      minimumSize: const Size.fromHeight(54),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => widget.onGo(2),
                    icon: const Icon(Icons.download_rounded),
                    label: Text(lcReady ? '安装 LiveContainer ${lc?['version'] ?? ''}' : '安装 LiveContainer'),
                  ),
                ],
              ),
            ),
          ),
        ),
        // 状态卡片
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, mainAxisSpacing: 14, crossAxisSpacing: 14, childAspectRatio: 1.25),
            delegate: SliverChildListDelegate([
              _statCard(context, 'Anisette 服务', anisetteOnline ? '运行中' : '离线',
                  Icons.key_rounded, anisetteOnline ? cs.primary : cs.error, () => widget.onGo(1)),
              _statCard(context, 'LiveContainer', lcReady ? (lc?['version'] ?? '就绪') : '待命',
                  Icons.inventory_2_rounded, lcReady ? cs.tertiary : cs.outline, () => widget.onGo(2)),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.dns_outlined, color: cs.primary),
                      const SizedBox(width: 10),
                      Text('服务器', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 12),
                    Text(widget.config.normalizedBase, style: TextStyle(fontFamily: 'monospace', color: cs.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Text('Anisette 后端：${widget.config.anisetteBackend}   ·   版本 $appVersionLabel',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text('连接失败：$_error', style: TextStyle(color: cs.error, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _statCard(BuildContext context, String title, String value, IconData icon, Color color, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: Md3Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(16)),
                child: Icon(icon, color: color, size: 22),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 2),
                  Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Apple ID / Anisette 服务器页
class AnisetteTab extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  final ValueChanged<AppConfig> onConfig;
  const AnisetteTab({super.key, required this.config, required this.api, required this.onConfig});

  @override
  State<AnisetteTab> createState() => _AnisetteTabState();
}

class _AnisetteTabState extends State<AnisetteTab> {
  late TextEditingController _urlCtrl;
  String _result = '';
  bool _testing = false;
  bool _ok = false;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.config.serverBase);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    setState(() { _testing = true; _result = ''; });
    final c = AppConfig(
      serverBase: _urlCtrl.text,
      token: widget.config.token,
      anisetteBackend: widget.config.anisetteBackend,
    );
    widget.onConfig(c);
    try {
      final api = ApiService(c);
      final v1 = await api.anisetteV1();
      final v3 = await api.anisetteClientInfo();
      setState(() {
        _ok = v1['ok'] == true;
        _testing = false;
        _result = 'Anisette V1: HTTP ${v1['status']} ${v1['ok'] == true ? '✓ 已生成头' : '✗'}\n'
            'Anisette V3 client_info: HTTP ${v3['status']}\n'
            '${v3['ok'] == true ? v3['body'] : '（V3 未就绪，可切换后端重试）'}';
      });
    } catch (e) {
      setState(() { _testing = false; _ok = false; _result = '测试失败：$e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text('Apple ID 服务器', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Text('自建 Rust Anisette 服务器，为 SideStore / LiveContainer 提供 Apple ID 登录与签名所需的 Anisette 头。',
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.5)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('服务器地址', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 14),
                    TextField(controller: _urlCtrl, keyboardType: TextInputType.url,
                      decoration: const InputDecoration(hintText: 'http://85.137.246.102:8898')),
                    const SizedBox(height: 18),
                    Text('Anisette 后端', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: ['windows', 'android', 'macos'].map((b) {
                        final sel = widget.config.anisetteBackend == b;
                        return ChoiceChip(
                          label: Text(b),
                          selected: sel,
                          onSelected: (_) {
                            widget.onConfig(AppConfig(
                              serverBase: _urlCtrl.text,
                              token: widget.config.token,
                              anisetteBackend: b,
                            ));
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _testing ? null : _test,
                      icon: _testing
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.network_check),
                      label: const Text('测试 Anisette 连接'),
                    ),
                    if (_result.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _ok ? cs.primaryContainer : cs.errorContainer,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(_result,
                            style: TextStyle(fontFamily: 'monospace', fontSize: 12,
                                color: _ok ? cs.onPrimaryContainer : cs.onErrorContainer)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('在 SideStore 中使用', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    _step('1', '打开 SideStore / LiveContainer+SideStore → 设置 → Anisette Servers'),
                    _step('2', '选择 Custom，填入下方服务器地址（无需查询参数）'),
                    _step('3', '使用你的免费 Apple ID 登录，即可签名与刷新 App'),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: SelectableText(widget.config.anisetteUrl,
                          style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: cs.primary)),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await Launcher.copyText(widget.config.anisetteUrl);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制 Anisette 地址')));
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('复制 Anisette 地址'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _step(String n, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 13, child: Text(n, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
          const SizedBox(width: 12),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, style: const TextStyle(height: 1.4)))),
        ],
      ),
    );
  }
}

/// LiveContainer 一键安装页
class LiveTab extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  const LiveTab({super.key, required this.config, required this.api});

  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> {
  bool _busy = false;
  String _msg = '';

  Future<void> _refreshServer() async {
    setState(() { _busy = true; _msg = '正在让服务器拉取最新 LiveContainer IPA…'; });
    try {
      final r = await widget.api.refreshLiveContainer();
      setState(() { _busy = false; _msg = r.toString(); });
    } catch (e) {
      setState(() { _busy = false; _msg = '失败：$e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text('LiveContainer', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Text('无需占用额外侧载名额，在 LiveContainer 内运行多个 App。'
                '服务器已备好 IPA 与 AltStore/SideStore 软件源，一键安装。',
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.5)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(20)),
                          child: Icon(Icons.layers_rounded, color: cs.onTertiaryContainer, size: 26),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('一键添加到软件源', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            Text('AltStore / SideStore 添加源后即可安装', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                          ]),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => Launcher.openUrl('altstore://source?url=${Uri.encodeComponent(widget.config.sourceUrl)}'),
                      icon: const Icon(Icons.add_link_rounded),
                      label: const Text('添加到 AltStore / SideStore'),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: () => Launcher.openUrl(widget.config.liveContainerIpaUrl),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('直接下载 LiveContainer IPA'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _refreshServer,
                      icon: _busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.sync_rounded),
                      label: const Text('服务器一键拉取 / 更新 IPA'),
                    ),
                    if (_msg.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(_msg, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('软件源地址', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(18)),
                      child: SelectableText(widget.config.sourceUrl,
                          style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: cs.primary)),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await Launcher.copyText(widget.config.sourceUrl);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制软件源地址')));
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('复制源地址'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

/// 设置页
class SettingsTab extends StatelessWidget {
  final AppConfig config;
  final ApiService api;
  final ValueChanged<AppConfig> onConfig;
  final VoidCallback toggleTheme;
  final ThemeMode themeMode;
  const SettingsTab({super.key, required this.config, required this.api, required this.onConfig,
    required this.toggleTheme, required this.themeMode});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ctrl = TextEditingController(text: config.serverBase);
    final tok = TextEditingController(text: config.token);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text('设置', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('服务器连接', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 14),
                    TextField(controller: ctrl, keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: '服务器地址')),
                    const SizedBox(height: 12),
                    TextField(controller: tok,
                      decoration: const InputDecoration(labelText: '访问令牌（可选）')),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () {
                        onConfig(AppConfig(serverBase: ctrl.text, token: tok.text,
                            anisetteBackend: config.anisetteBackend));
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
                      },
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('保存'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Md3Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(themeMode == ThemeMode.dark ? Icons.dark_mode : Icons.light_mode, color: cs.primary),
                    title: const Text('深色主题'),
                    trailing: Switch(value: themeMode == ThemeMode.dark, onChanged: (_) => toggleTheme()),
                  ),
                  const Divider(indent: 20, endIndent: 20),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('关于 SideFruver'),
                    subtitle: Text('$appVersionLabel · MD3 Expressive · Rust Anisette 服务端'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

/// 续签与证书直导页：把本机 .p12 签名证书直接导入 LiveContainer，并引导完成 7 天续签
class RenewTab extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  const RenewTab({super.key, required this.config, required this.api});

  @override
  State<RenewTab> createState() => _RenewTabState();
}

class _RenewTabState extends State<RenewTab> {
  String? _certBase64;
  String? _certName;
  final _pwdCtrl = TextEditingController();
  bool _busy = false;
  String _msg = '';

  @override
  void dispose() {
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCert() async {
    setState(() { _msg = ''; });
    final b64 = await Launcher.pickCertificate();
    if (b64 == null || b64.isEmpty) {
      setState(() { _msg = '未选择证书文件'; });
      return;
    }
    setState(() {
      _certBase64 = b64;
      _certName = '已读取签名证书（Base64 ${b64.length} 字符）';
      _msg = '证书已就绪，请输入证书密码后点击「导入到 LiveContainer」';
    });
  }

  Future<void> _importToLiveContainer() async {
    final cert = _certBase64;
    if (cert == null || cert.isEmpty) {
      setState(() { _msg = '请先选择 .p12 / .pfx 证书文件'; });
      return;
    }
    final pwd = _pwdCtrl.text;
    // LiveContainer 3.8.0 原生支持 livecontainer://certificate?cert=<BASE64>&password=<PWD>
    final url = 'livecontainer://certificate?cert=${Uri.encodeComponent(cert)}'
        '&password=${Uri.encodeComponent(pwd)}';
    final ok = await Launcher.openUrl(url);
    setState(() {
      _msg = ok
          ? '已唤起 LiveContainer 导入证书，若未自动跳转请确认已安装 LiveContainer+SideStore'
          : '无法打开 LiveContainer，请先安装 LiveContainer+SideStore 合包';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text('7 天续签', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Text('由内置 SideStore 续签引擎 + 自建 Anisette 服务器完成免费 Apple ID 的 7 天刷新；'
                '并可将签名证书直接从 SideFruver 导入 LiveContainer。',
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.5)),
          ),
        ),
        // 证书直导
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(20)),
                        child: Icon(Icons.badge_rounded, color: cs.onPrimaryContainer, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('从 SideFruver 导入证书', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        Text('p12 证书直传 LiveContainer', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      ])),
                    ]),
                    const SizedBox(height: 20),
                    FilledButton.tonalIcon(
                      onPressed: _pickCert,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('选择 .p12 / .pfx 签名证书'),
                    ),
                    if (_certName != null) ...[
                      const SizedBox(height: 12),
                      Row(children: [
                        Icon(Icons.check_circle, size: 16, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_certName!, style: TextStyle(fontSize: 12, color: cs.primary))),
                      ]),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _pwdCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(hintText: '证书密码（无密码可留空）'),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _busy ? null : () async {
                        setState(() { _busy = true; });
                        await _importToLiveContainer();
                        setState(() { _busy = false; });
                      },
                      icon: const Icon(Icons.move_to_inbox_rounded),
                      label: const Text('导入到 LiveContainer'),
                    ),
                    if (_msg.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(_msg, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        // 续签引导
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('续签步骤', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 14),
                    _step('1', '安装服务器提供的「LiveContainer + SideStore」合包（已内置续签引擎）'),
                    _step('2', '打开 LiveContainer → 左上角 SideStore → 设置 → Anisette Servers 填写下方地址'),
                    _step('3', '用你的免费 Apple ID 登录，在 My Apps 点击「7 DAYS」即可完成续签'),
                    _step('4', '如需在 LiveContainer 免 JIT 运行 App：设置 → 从 SideStore 导入证书，或用上方证书直导'),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(18)),
                      child: SelectableText(widget.config.anisetteUrl,
                          style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: cs.primary)),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: FilledButton.tonalIcon(
                        onPressed: () async {
                          await Launcher.copyText(widget.config.anisetteUrl);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制 Anisette 地址')));
                          }
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('复制 Anisette'),
                      )),
                    ]),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => Launcher.openUrl(widget.config.sourceUrl),
                      icon: const Icon(Icons.get_app_rounded),
                      label: const Text('打开软件源安装合包'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _step(String n, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 24, height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
          child: Text(n, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer)),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(height: 1.45, color: cs.onSurfaceVariant, fontSize: 13))),
      ]),
    );
  }
}
