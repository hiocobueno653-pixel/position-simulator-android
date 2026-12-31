import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

const _kAutoCheckUpdate = 'about.autoCheckUpdate';
const _repoUrl =
    'https://github.com/hiocobueno653-pixel/position-simulator-android';
const _releasesUrl =
    'https://github.com/hiocobueno653-pixel/position-simulator-android/releases/latest';
const _prismUrl = 'https://github.com/chen08209/prism_ui';
const _amapUrl = 'https://lbs.amap.com/';

/// 二级页「关于」：应用信息、检查更新与开源项目入口。
class AboutPage extends StatefulWidget {
  final AppState state;
  const AboutPage({super.key, required this.state});

  /// 判断远端 Release 标签是否比当前版本更新（供单元测试直接验证版本比较规则）。
  static bool isNewerVersion(String remoteTag, String current) =>
      _AboutPageState.isNewerVersion(remoteTag, current);

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static DateTime? _lastAutoCheckAt;
  static const _autoCheckCooldown = Duration(minutes: 10);

  AppState get state => widget.state;
  bool _autoCheckUpdate = true;
  bool _checking = false;
  bool _autoChecked = false;
  bool _inFlight = false;
  bool _interactiveCheck = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      final auto = p.getBool(_kAutoCheckUpdate) ?? true;
      setState(() => _autoCheckUpdate = auto);
      // 开启「自动检查更新」时，进入关于页静默检查一次（10 分钟冷却，避免反复进出触发限流）。
      final last = _lastAutoCheckAt;
      final cooledDown =
          last == null || DateTime.now().difference(last) >= _autoCheckCooldown;
      if (auto && !_autoChecked && cooledDown) {
        _autoChecked = true;
        _lastAutoCheckAt = DateTime.now();
        unawaited(_checkUpdate(silent: true));
      }
    });
  }

  Future<void> _setAutoCheck(bool value) async {
    setState(() => _autoCheckUpdate = value);
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kAutoCheckUpdate, value);
  }

  Future<void> _openUrl(String url) async {
    final ok = await NativeBridge.tryCall(
      'openUrl',
      url,
      const Duration(seconds: 5),
    );
    if (!mounted || ok == true) return;
    showPrismBanner(context, '无法打开浏览器，请手动访问：$url', level: BannerLevel.warning);
  }

  /// 检查 GitHub 最新 Release 与当前版本对比（正式版读取 latest，测试版读取全部 Release）。
  /// [silent] 为 true 时用于自动检查：不显示“检查中…”，失败也不打扰，只在新版本时弹窗；
  /// 若静默检查仍在途期间用户手动点按「检查更新」，直接升级为前台检查并回馈结果。
  Future<void> _checkUpdate({bool silent = false}) async {
    if (_inFlight) {
      if (!silent && !_interactiveCheck) {
        _interactiveCheck = true;
        triggerPrismHaptic(state.hapticFeedback);
        if (mounted) setState(() => _checking = true);
      }
      return;
    }
    _inFlight = true;
    _interactiveCheck = !silent;
    if (!silent) {
      triggerPrismHaptic(state.hapticFeedback);
      if (mounted) setState(() => _checking = true);
    }
    (String?, String?, String?) release;
    try {
      release = await _fetchLatestRelease(state.updateChannelIndex == 1);
    } catch (_) {
      release = (null, null, null);
    } finally {
      _inFlight = false;
    }
    final showFeedback = _interactiveCheck;
    _interactiveCheck = false;
    if (!mounted) return;
    if (_checking) setState(() => _checking = false);
    final tag = release.$1;
    if (tag == null || tag.isEmpty) {
      if (showFeedback) {
        showPrismBanner(context, '检查更新失败，请检查网络后重试', level: BannerLevel.warning);
      }
      return;
    }
    if (isNewerVersion(tag, state.appVersion)) {
      _showUpdateDialog(tag, release.$2 ?? _releasesUrl, release.$3 ?? '');
    } else if (showFeedback) {
      showPrismBanner(
        context,
        '已是最新版本 v${state.appVersion}',
        level: BannerLevel.success,
      );
    }
  }

  Future<(String?, String?, String?)> _fetchLatestRelease(
    bool includePrerelease,
  ) async {
    try {
      return await _fetchLatestReleaseInner(includePrerelease)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      return (null, null, null);
    }
  }

  Future<(String?, String?, String?)> _fetchLatestReleaseInner(
    bool includePrerelease,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse(
        includePrerelease
            ? 'https://api.github.com/repos/hiocobueno653-pixel/position-simulator-android/releases?per_page=10'
            : 'https://api.github.com/repos/hiocobueno653-pixel/position-simulator-android/releases/latest',
      );
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 8));
      req.headers.set('User-Agent', 'WaySpace');
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        await res.drain<void>().timeout(const Duration(seconds: 5));
        return (null, null, null);
      }
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final data = jsonDecode(body);
      Map<dynamic, dynamic>? rel;
      if (data is List) {
        for (final item in data) {
          if (item is Map &&
              item['draft'] != true &&
              (includePrerelease || item['prerelease'] != true)) {
            rel = item;
            break;
          }
        }
      } else if (data is Map) {
        rel = data;
      }
      if (rel == null) return (null, null, null);
      return (
        '${rel['tag_name'] ?? ''}',
        '${rel['html_url'] ?? ''}',
        '${rel['body'] ?? ''}',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 判断远端 Release 标签是否比当前版本更新（供单元测试直接验证版本比较规则）。
  static bool isNewerVersion(String remoteTag, String current) {
    // 解析 major.minor.patch[.build][-prerelease]：支持第 4 位版本号与预发布后缀，
    // 例如 6.2.0 高于 6.2.0-beta.1，第四位版本号也会参与比较。
    (List<int>, String?) parse(String s) {
      final text = s.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final dash = text.indexOf('-');
      final core = (dash >= 0 ? text.substring(0, dash) : text)
          .split('+')
          .first;
      final pre = dash >= 0 ? text.substring(dash + 1) : null;
      final nums = [
        for (final part in core.split('.'))
          int.tryParse(RegExp(r'\d+').stringMatch(part) ?? '') ?? 0,
      ];
      return (nums, pre);
    }

    final (a, aPre) = parse(remoteTag);
    final (b, bPre) = parse(current);
    final length = math.max(a.length, b.length);
    for (var i = 0; i < length; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    // 核心版本相同：正式版（无预发布后缀）高于测试版。
    final aText = aPre ?? '';
    final bText = bPre ?? '';
    final aStable = aText.isEmpty;
    final bStable = bText.isEmpty;
    if (aStable != bStable) return aStable;
    if (!aStable) return aText.compareTo(bText) > 0;
    return false;
  }

  void _showUpdateDialog(String tag, String url, String notes) {
    final cleanNotes = notes.trim();
    showFloatingDialog<void>(
      context: context,
      child: AlertDialog(
        title: '发现新版本 $tag',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_openUrl(url));
            },
            child: const Text('前往下载'),
          ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: SingleChildScrollView(
            child: Text(
              cleanNotes.isEmpty ? '点击「前往下载」打开最新版本发布页。' : cleanNotes,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '关于',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              const SizedBox(height: 8),
              Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: const Color(0xFF000000),
                    shape: AppShape.of(BorderRadius.circular(AppCorner.xxl)),
                    shadows: [
                      BoxShadow(
                        color: const Color(0xFF000000).withValues(alpha: 0.22),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppCorner.xxl),
                    child: SizedBox.square(
                      dimension: 92,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Image.asset(
                          'assets/icon/launcher_foreground.png',
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'WaySpace',
                textAlign: TextAlign.center,
                style: AppTextStyle.title2
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TonalChip(
                    label: 'v${state.appVersion}',
                    color: cs.primary,
                    foregroundColor: cs.onPrimary,
                  ),
                  const SizedBox(width: 8),
                  TonalChip(
                    label: 'GPL-3.0',
                    color: cs.surfaceContainerHighest,
                    foregroundColor: cs.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Android 定位模拟与 NFC 工具，数据仅保存在本机。',
                textAlign: TextAlign.center,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              Center(
                child: TonalButton(
                  glyph: _checking ? null : AppGlyphs.refresh,
                  label: _checking ? '检查中…' : '检查更新',
                  onPressed: _checking ? null : () => _checkUpdate(),
                ),
              ),
              const SizedBox(height: 18),
              generateSection(
                title: '更新',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.refresh,
                      tone: GlyphTone.connection,
                    ),
                    title: '自动检查更新',
                    trailing: Switch(
                      value: _autoCheckUpdate,
                      onChanged: (v) {
                        triggerPrismHaptic(state.hapticFeedback);
                        _setAutoCheck(v);
                      },
                    ),
                  ),
                  PrismPickRow(
                    glyph: AppGlyphs.swap,
                    tone: GlyphTone.data,
                    title: '更新渠道',
                    value: state.updateChannelIndex == 1 ? '测试版' : '正式版',
                    options: const ['正式版', '测试版'],
                    current: state.updateChannelIndex,
                    onPick: (i) {
                      triggerPrismHaptic(state.hapticFeedback);
                      state.setUpdateChannelIndex(i);
                    },
                  ),
                ],
              ),
              generateSection(
                title: '更多',
                last: true,
                footer: 'GPL-3.0 · 界面基于 Prism UI',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.gear,
                      tone: GlyphTone.connection,
                    ),
                    title: '项目',
                    subtitle: 'github.com/hiocobueno653-pixel/position-simulator-android',
                    showChevron: true,
                    onPressed: () => _openUrl(_repoUrl),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.palette,
                      tone: GlyphTone.data,
                    ),
                    title: 'UI',
                    subtitle: 'github.com/chen08209/prism_ui',
                    showChevron: true,
                    onPressed: () => _openUrl(_prismUrl),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.map,
                      tone: GlyphTone.system,
                    ),
                    title: '地图',
                    subtitle: '高德地图 Android SDK',
                    showChevron: true,
                    onPressed: () => _openUrl(_amapUrl),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
