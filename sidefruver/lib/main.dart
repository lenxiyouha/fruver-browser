import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'config.dart';
import 'version.dart';

/// 通过 iOS 原生通道打开外部链接 / 复制文本 / 选择证书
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

  static Future<String?> pickCertificate() async {
    try {
      return await _channel.invokeMethod<String>('pickCertificate');
    } catch (_) {
      return null;
    }
  }
}

/// MD3 Expressive 主题（自定义色彩层次 + 表达性排版 + 大圆角）
ThemeData _buildTheme(Brightness brightness) {
  const seed = Color(0xFF6750A4);
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    primary: brightness == Brightness.light ? const Color(0xFF5B3FA8) : const Color(0xFFD0BCFF),
    tertiary: brightness == Brightness.light ? const Color(0xFF7D5260) : const Color(0xFFEFB8C8),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surfaceContainerLowest,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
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
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: scheme.primary, width: 2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 84,
      backgroundColor: scheme.surfaceContainer,
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      indicatorColor: scheme.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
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

  void toggleTheme() => setState(() => _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);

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
    setState(() { _config = c; _api = ApiService(c); });
  }

  void updateConfig(AppConfig c) {
    c.save();
    setState(() { _config = c; _api = ApiService(c); });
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

/// ===================== MD3 Expressive 通用组件 =====================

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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  const StatusPill({super.key, required this.label, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(color: color.withOpacity(0.16), shape: const StadiumBorder()),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// 页面大标题 + 副标题
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const PageHeader({super.key, required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 20, 10),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: cs.onSurface)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.4)),
            ],
          ])),
          if (trailing != null) trailing!,
        ]),
      ),
    );
  }
}

/// 表达性图标徽章（squircle 圆角容器）
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color? background;
  final double size;
  const IconBadge({super.key, required this.icon, required this.color, this.background, this.size = 26});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: background ?? color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Icon(icon, color: color, size: size),
    );
  }
}

/// 分节小标题
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel({super.key, required this.text});

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 10),
          child: Text(text.toUpperCase(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.1,
                  color: Theme.of(context).colorScheme.primary)),
        ),
      );
}

/// 可复制代码框
class CodeBox extends StatelessWidget {
  final String text;
  final String? copyLabel;
  const CodeBox({super.key, required this.text, this.copyLabel});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        Expanded(child: SelectableText(text, style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: cs.primary))),
        if (copyLabel != null) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: '复制',
            onPressed: () async {
              await Launcher.copyText(text);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已复制$copyLabel')));
              }
            },
            icon: Icon(Icons.copy_rounded, color: cs.primary, size: 20),
          ),
        ],
      ]),
    );
  }
}

/// 步骤条目
Widget stepRow(BuildContext context, String n, String text) {
  final cs = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 26, height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
        child: Text(n, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer)),
      ),
      const SizedBox(width: 12),
      Expanded(child: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(text, style: TextStyle(height: 1.45, color: cs.onSurfaceVariant, fontSize: 13)),
      )),
    ]),
  );
}

/// 表达性渐变 Hero 容器
class ExpressiveHero extends StatelessWidget {
  final Widget child;
  final List<Color>? colors;
  const ExpressiveHero({super.key, required this.child, this.colors});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        gradient: LinearGradient(
          colors: colors ?? [cs.primary, cs.tertiary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.all(24),
      child: child,
    );
  }
}

/// 脉冲在线圆点
class PulseDot extends StatefulWidget {
  final Color color;
  const PulseDot({super.key, required this.color});

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Container(
          width: 10, height: 10,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            boxShadow: [BoxShadow(color: widget.color.withOpacity(0.5 * (1 - _c.value)), blurRadius: 10 * _c.value + 2)],
          ),
        ),
      );
}

/// ===================== 主页 =====================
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
  void initState() { super.initState(); _refresh(); }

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
    final self = _health?['sidefruver'] as Map<String, dynamic>?;
    final selfReady = self?['available'] == true;

    return CustomScrollView(
      slivers: [
        PageHeader(
          title: 'SideFruver',
          subtitle: '自建 Apple ID 服务器 · 一键续签 · LiveContainer',
          trailing: IconButton.filledTonal(
            onPressed: _refresh,
            tooltip: '刷新',
            icon: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ),
        // 主 Hero：一键续签本软件
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            child: ExpressiveHero(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(22)),
                    child: const Icon(Icons.autorenew_rounded, color: Colors.white, size: 28),
                  ),
                  StatusPill(
                    label: anisetteOnline ? '服务器在线' : (_error != null ? '未连接' : '检测中'),
                    color: Colors.white,
                    icon: anisetteOnline ? Icons.check_circle : Icons.cloud_off,
                  ),
                ]),
                const SizedBox(height: 20),
                Text('一键续签本软件', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 8),
                Text('点一下即可让 SideFruver 用你的 Apple ID 开发证书重新签名安装，'
                    '7 天有效期立即刷新，数据不丢失。',
                    style: TextStyle(color: Colors.white.withOpacity(0.92), height: 1.5)),
                const SizedBox(height: 20),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: cs.primary,
                    minimumSize: const Size.fromHeight(56),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => widget.onGo(3),
                  icon: const Icon(Icons.autorenew_rounded),
                  label: const Text('立即续签 SideFruver'),
                ),
              ]),
            ),
          ),
        ),
        // 状态磁贴
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, mainAxisSpacing: 14, crossAxisSpacing: 14, childAspectRatio: 1.24),
            delegate: SliverChildListDelegate([
              _statCard(context, 'Anisette 服务', anisetteOnline ? '运行中' : '离线',
                  Icons.key_rounded, anisetteOnline ? cs.primary : cs.error, () => widget.onGo(1)),
              _statCard(context, 'LiveContainer', lcReady ? (lc?['version'] ?? '就绪') : '待命',
                  Icons.layers_rounded, lcReady ? cs.tertiary : cs.outline, () => widget.onGo(2)),
              _statCard(context, '续签引擎', selfReady ? '可用' : '待配置',
                  Icons.verified_user_rounded, selfReady ? cs.primary : cs.outline, () => widget.onGo(3)),
              _statCard(context, '版本', appVersionLabel.split(' ').first,
                  Icons.info_rounded, cs.secondary, () => widget.onGo(4)),
            ]),
          ),
        ),
        const SectionLabel(text: '服务器'),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Md3Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    IconBadge(icon: Icons.dns_rounded, color: cs.primary, size: 20),
                    const SizedBox(width: 12),
                    Text('连接配置', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 14),
                  CodeBox(text: widget.config.normalizedBase, copyLabel: '服务器地址'),
                  const SizedBox(height: 10),
                  Text('Anisette 后端：${widget.config.anisetteBackend}   ·   $appVersionLabel',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text('连接失败：$_error', style: TextStyle(color: cs.error, fontSize: 12)),
                  ],
                ]),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }

  Widget _statCard(BuildContext context, String title, String value, IconData icon, Color color, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(30),
      child: Md3Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconBadge(icon: icon, color: color, size: 22),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              const SizedBox(height: 2),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: cs.onSurface)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// ===================== Apple ID / Anisette =====================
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
  void dispose() { _urlCtrl.dispose(); super.dispose(); }

  Future<void> _test() async {
    setState(() { _testing = true; _result = ''; });
    final c = AppConfig(serverBase: _urlCtrl.text, token: widget.config.token,
        anisetteBackend: widget.config.anisetteBackend);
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
    return CustomScrollView(slivers: [
      PageHeader(title: 'Apple ID 服务器', subtitle: '自建 Rust Anisette，为 SideStore 提供签名能力'),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconBadge(icon: Icons.key_rounded, color: cs.primary),
                  const SizedBox(width: 14),
                  Text('服务器地址', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 18),
                TextField(controller: _urlCtrl, keyboardType: TextInputType.url,
                  decoration: const InputDecoration(hintText: 'http://85.137.246.102:8898')),
                const SizedBox(height: 18),
                Text('Anisette 后端', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, children: ['windows', 'android', 'macos'].map((b) {
                  final sel = widget.config.anisetteBackend == b;
                  return ChoiceChip(
                    label: Text(b),
                    selected: sel,
                    onSelected: (_) => widget.onConfig(AppConfig(
                      serverBase: _urlCtrl.text, token: widget.config.token, anisetteBackend: b)),
                  );
                }).toList()),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _testing ? null : _test,
                  icon: _testing
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.network_check_rounded),
                  label: const Text('测试 Anisette 连接'),
                ),
                if (_result.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity, padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _ok ? cs.primaryContainer : cs.errorContainer,
                      borderRadius: BorderRadius.circular(18)),
                    child: Text(_result, style: TextStyle(fontFamily: 'monospace', fontSize: 12,
                        color: _ok ? cs.onPrimaryContainer : cs.onErrorContainer)),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('在 SideStore 中使用', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                stepRow(context, '1', '打开 LiveContainer+SideStore 合包 → 设置 → Anisette Servers'),
                stepRow(context, '2', '选择 Custom，填入下方服务器地址（无需查询参数）'),
                stepRow(context, '3', '使用你的免费 Apple ID 登录，即可签名与刷新 App'),
                const SizedBox(height: 6),
                CodeBox(text: widget.config.anisetteUrl, copyLabel: 'Anisette 地址'),
              ]),
            ),
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
    ]);
  }
}

/// ===================== LiveContainer =====================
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
    return CustomScrollView(slivers: [
      PageHeader(title: 'LiveContainer', subtitle: '内含 SideStore 续签引擎 · 突破免费账号数量限制'),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  IconBadge(icon: Icons.layers_rounded, color: cs.tertiary,
                      background: cs.tertiaryContainer),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('一键添加到软件源', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text('AltStore / SideStore 添加源后即可安装', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ])),
                ]),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => Launcher.openUrl('sidestore://source?url=${Uri.encodeComponent(widget.config.sourceUrl)}'),
                  icon: const Icon(Icons.add_link_rounded),
                  label: const Text('添加到 SideStore / LiveContainer'),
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
              ]),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('软件源地址', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                CodeBox(text: widget.config.sourceUrl, copyLabel: '软件源地址'),
              ]),
            ),
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
    ]);
  }
}

/// ===================== 设置 =====================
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
    return CustomScrollView(slivers: [
      const PageHeader(title: '设置', subtitle: '服务器连接与外观'),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconBadge(icon: Icons.dns_rounded, color: cs.primary, size: 20),
                  const SizedBox(width: 12),
                  Text('服务器连接', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 16),
                TextField(controller: ctrl, keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: '服务器地址')),
                const SizedBox(height: 12),
                TextField(controller: tok, decoration: const InputDecoration(labelText: '访问令牌（可选）')),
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
              ]),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Md3Card(
            child: Column(children: [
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
            ]),
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
    ]);
  }
}

/// ===================== 一键续签 + 证书直导 =====================
/// 核心：通过 sidestore://install?url=<SideFruver.ipa> 唤起设备上内置 SideStore，
/// 用当前 Apple ID 开发证书重签并覆盖安装 SideFruver 本体（bundle id 相同 -> 保留数据），
/// 实现真正的「一键给本软件续签 7 天」。
class RenewTab extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  const RenewTab({super.key, required this.config, required this.api});

  @override
  State<RenewTab> createState() => _RenewTabState();
}

class _RenewTabState extends State<RenewTab> {
  static const _lastRenewKey = 'last_renew_ts';
  String? _certBase64;
  String? _certName;
  final _pwdCtrl = TextEditingController();
  bool _busy = false;
  String _msg = '';
  int? _lastRenewTs;

  @override
  void initState() {
    super.initState();
    _loadLastRenew();
  }

  Future<void> _loadLastRenew() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() { _lastRenewTs = p.getInt(_lastRenewKey); });
  }

  @override
  void dispose() { _pwdCtrl.dispose(); super.dispose(); }

  Future<void> _renewSelf() async {
    final ok = await Launcher.openUrl(widget.config.renewSelfUrl);
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = await SharedPreferences.getInstance();
    await p.setInt(_lastRenewKey, now);
    if (!mounted) return;
    setState(() { _lastRenewTs = now; });
    _showRenewDialog(ok);
  }

  void _showRenewDialog(bool opened) {
    final cs = Theme.of(context).colorScheme;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        icon: Icon(opened ? Icons.autorenew_rounded : Icons.warning_amber_rounded,
            color: opened ? cs.primary : cs.error, size: 32),
        title: Text(opened ? '已唤起续签' : '无法唤起 SideStore'),
        content: Text(opened
            ? 'SideStore 正在下载 SideFruver IPA，用你的 Apple ID 开发证书重新签名并覆盖安装。'
                '完成后回到主屏幕打开 SideFruver，7 天有效期即已刷新，应用数据保持不变。'
            : '请确认已安装「LiveContainer + SideStore」合包并在其中登录了 Apple ID；'
                '也可以先用下方「直接下载 SideFruver IPA」手动安装。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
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
    final url = 'livecontainer://certificate?cert=${Uri.encodeComponent(cert)}'
        '&password=${Uri.encodeComponent(pwd)}';
    final ok = await Launcher.openUrl(url);
    setState(() {
      _msg = ok ? '已唤起 LiveContainer 导入证书' : '无法打开 LiveContainer，请先安装合包';
    });
  }

  String _daysLabel() {
    final ts = _lastRenewTs;
    if (ts == null) return '尚未从此发起续签';
    final days = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ts)).inDays;
    if (days < 1) return '刚刚续签 · 有效期 7 天';
    return '距上次续签 $days 天 · 建议每 7 天续签一次';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomScrollView(slivers: [
      PageHeader(title: '一键续签', subtitle: '给 SideFruver 本软件刷新 7 天签名'),
      // 主续签 Hero
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
          child: ExpressiveHero(
            colors: [cs.primary, cs.tertiary],
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(22)),
                  child: const Icon(Icons.autorenew_rounded, color: Colors.white, size: 28),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: ShapeDecoration(color: Colors.white.withOpacity(0.2), shape: const StadiumBorder()),
                  child: Row(mainAxisSize: MainAxisSize.min, children: const [
                    PulseDot(color: Colors.white),
                    SizedBox(width: 7),
                    Text('7 天有效期', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
              const SizedBox(height: 20),
              Text('续签 SideFruver 自己', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 8),
              Text('点击下方按钮，SideStore 会自动重签并覆盖安装 SideFruver，'
                  '无需电脑、无需手动找「7 DAYS」，数据完整保留。',
                  style: TextStyle(color: Colors.white.withOpacity(0.92), height: 1.5)),
              const SizedBox(height: 22),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: cs.primary,
                  minimumSize: const Size.fromHeight(58),
                  shape: const StadiumBorder(),
                ),
                onPressed: _busy ? null : () async {
                  setState(() { _busy = true; });
                  await _renewSelf();
                  setState(() { _busy = false; });
                },
                icon: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.autorenew_rounded),
                label: const Text('一键续签 SideFruver'),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Icon(Icons.schedule_rounded, size: 14, color: Colors.white.withOpacity(0.85)),
                const SizedBox(width: 6),
                Text(_daysLabel(), style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.9))),
              ]),
            ]),
          ),
        ),
      ),
      // 备选操作
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('其他方式', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () => Launcher.openUrl(
                      'sidestore://install?url=${Uri.encodeComponent(widget.config.selfIpaUrl)}'),
                  icon: const Icon(Icons.system_update_alt_rounded),
                  label: const Text('通过 SideStore 重装 / 续签'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => Launcher.openUrl(widget.config.selfIpaUrl),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('直接下载 SideFruver IPA'),
                ),
              ]),
            ),
          ),
        ),
      ),
      const SectionLabel(text: '续签前准备'),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                stepRow(context, '1', '安装服务器软件源中的「LiveContainer + SideStore」合包（已内置续签引擎）'),
                stepRow(context, '2', '在合包内设置 → Anisette Servers 填入下方地址，用免费 Apple ID 登录一次'),
                stepRow(context, '3', '回到本页点「一键续签 SideFruver」，之后每 7 天点一次即可'),
                const SizedBox(height: 6),
                CodeBox(text: widget.config.anisetteUrl, copyLabel: 'Anisette 地址'),
              ]),
            ),
          ),
        ),
      ),
      const SectionLabel(text: '证书直导 LiveContainer'),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Md3Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  IconBadge(icon: Icons.badge_rounded, color: cs.primary),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('从 SideFruver 导入证书', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text('p12 证书直传 LiveContainer', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ])),
                ]),
                const SizedBox(height: 18),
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
                TextField(controller: _pwdCtrl, obscureText: true,
                  decoration: const InputDecoration(hintText: '证书密码（无密码可留空）')),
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
              ]),
            ),
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
    ]);
  }
}
