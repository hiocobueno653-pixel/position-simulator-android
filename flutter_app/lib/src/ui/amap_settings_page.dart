import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import '../platform/native_bridge.dart';
import 'amap_consent.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页「高德地图设置」：本机 Key 状态、包名 / SHA1 绑定信息、Key 录入与隐私授权。
/// 此前这些配置挤在一个确认对话框里，现改为独立页面，便于阅读说明与核对绑定信息。
class AmapSettingsPage extends StatefulWidget {
  final AmapSettings settings;
  const AmapSettingsPage({super.key, required this.settings});

  @override
  State<AmapSettingsPage> createState() => _AmapSettingsPageState();
}

class _AmapSettingsPageState extends State<AmapSettingsPage> {
  final _key = TextEditingController();
  String? _error;
  bool _obscure = true;
  bool _saving = false;
  bool _clearing = false;
  bool _consentBusy = false;

  AmapSettings get settings => widget.settings;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  String get _pkg => '${settings.config['package'] ?? ''}';
  String get _sha1 => '${settings.config['sha1'] ?? ''}';

  static String _describeError(Object error) =>
      error is AmapSettingsException ? error.message : '操作失败，请重试';

  Future<void> _saveKey() async {
    if (_saving) return;
    // 释放输入焦点并收起键盘，避免短屏/横屏下弹窗或错误提示被键盘遮挡。
    FocusManager.instance.primaryFocus?.unfocus();
    final trimmed = _key.text.trim();
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(trimmed)) {
      setState(() => _error = '请输入有效的 32 位高德 Android SDK Key');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await settings.setKey(trimmed);
    } catch (e) {
      // 保存失败：恢复按钮可点击状态，保留已输入的 Key 供用户直接重试。
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _describeError(e);
      });
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _key.clear();
    HapticFeedback.lightImpact();
    showPrismBanner(context, '高德 Key 已保存', level: BannerLevel.success);
    // 填写 Key 后若尚未同意隐私说明，自动弹出高德地图隐私协议；同意后地图立即生效。
    if (!settings.consent && mounted) {
      final agreed = await requestMapConsent(context, settings);
      if (!mounted) return;
      if (agreed && settings.consent) {
        showPrismBanner(
          context,
          settings.hasKey ? '已同意高德隐私说明，地图已启用' : '已同意高德隐私说明，请继续填写高德 Key',
          level: BannerLevel.success,
        );
      } else if (!settings.consent) {
        showPrismBanner(context, '尚未同意隐私说明，地图暂未启用', level: BannerLevel.info);
      }
    }
  }

  Future<void> _clearKey() async {
    if (_clearing || _saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final ok = await showPrismConfirmDialog(
      context,
      title: '清除本机高德 Key',
      message: '清除后地图将不可用，需要重新填写 32 位 Key。路线与运行记录不受影响。',
      confirmLabel: '清除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await settings.setKey('');
    } catch (e) {
      if (mounted) {
        setState(() => _clearing = false);
        showPrismBanner(context, _describeError(e), level: BannerLevel.error);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _clearing = false);
    HapticFeedback.lightImpact();
    showPrismBanner(context, '已清除本机 Key');
  }

  Future<void> _toggleConsent(bool consent) async {
    if (_consentBusy) return;
    if (consent) {
      // 撤回前确认，避免误触导致地图立即不可用。
      final ok = await showPrismConfirmDialog(
        context,
        title: '撤回高德隐私同意',
        message: '撤回后标准／卫星地图、地点搜索将不可用，已填写的 Key 会保留在本机。',
        confirmLabel: '撤回',
        destructive: true,
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _consentBusy = true);
    try {
      if (!consent) {
        final agreed = await requestMapConsent(context, settings);
        if (!mounted) return;
        if (agreed && settings.consent) {
          showPrismBanner(
            context,
            settings.hasKey ? '已同意高德隐私说明，地图已启用' : '已同意高德隐私说明，请继续填写高德 Key',
            level: BannerLevel.success,
          );
        }
        return;
      }
      await settings.setConsent(false);
      if (!mounted) return;
      showPrismBanner(context, '已撤回高德隐私同意', level: BannerLevel.info);
    } catch (e) {
      if (mounted) {
        showPrismBanner(context, _describeError(e), level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _consentBusy = false);
    }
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

  void _copyBinding() {
    Clipboard.setData(ClipboardData(text: '包名：$_pkg\nSHA1：$_sha1'));
    showPrismBanner(context, '已复制包名与 SHA1', level: BannerLevel.success);
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '高德地图设置',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final cs = context.colorScheme;
          final hasKey = settings.hasKey;
          final consent = settings.consent;
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GlyphBadge(
                          glyph: AppGlyphs.map,
                          tone: hasKey ? GlyphTone.data : GlyphTone.settings,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hasKey
                                    ? '本机 Key：已配置${settings.keyHint.isEmpty ? '' : '（${settings.keyHint}）'}'
                                    : '本机 Key：未配置（需自行填写）',
                                style: AppTextStyle.headline
                                    .of(context, emphasized: true)
                                    .copyWith(
                                      color: hasKey ? cs.success : cs.warning,
                                    ),
                              ),
                              Text(
                                settings.stateLabel,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(
                                      color:
                                          settings.mapStatus ==
                                              AmapMapStatus.error
                                          ? cs.destructive
                                          : (settings.mapLoaded
                                                ? cs.success
                                                : cs.onSurfaceVariant),
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (settings.loadError != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              settings.loadError!,
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: cs.warning),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TonalButton(
                            glyph: AppGlyphs.refresh,
                            label: '重试',
                            onPressed: settings.refresh,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Surface(
                      color: SurfaceLevel.block.colorOf(cs),
                      shape: AppShape.md,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              '包名：$_pkg\nSHA1：$_sha1',
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TonalButton(
                          glyph: AppGlyphs.copy,
                          label: '复制包名/SHA1',
                          onPressed: _copyBinding,
                        ),
                        TonalButton(
                          glyph: AppGlyphs.info,
                          label: '申请指南',
                          onPressed: () => _openUrl(
                            'https://lbs.amap.com/api/android-sdk/guide/create-project/get-key/',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '填写 Key',
                footer: '本应用不内置 Key，仅保存在本机。请在高德开放平台创建 Android 平台 Key 并绑定上方包名与 SHA1。',
                items: [
                  PrismGroupedCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledInputTheme(
                          child: TextField(
                            controller: _key,
                            obscureText: _obscure,
                            autocorrect: false,
                            enableSuggestions: false,
                            onChanged: (_) {
                              if (_error != null) setState(() => _error = null);
                            },
                            onSubmitted: (_) => _saveKey(),
                            decoration: InputDecoration(
                              hintText: '高德 Android SDK Key（32 位）',
                              errorText: _error,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            child: Text(_obscure ? '显示 Key' : '隐藏 Key'),
                          ),
                        ),
                        const SizedBox(height: 6),
                        PrismActionButton(
                          label: '保存 Key',
                          loading: _saving,
                          height: 46,
                          onPressed: _saving ? null : _saveKey,
                        ),
                        if (hasKey) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              style: ButtonStyle(
                                foregroundColor: WidgetStatePropertyAll(
                                  cs.destructive,
                                ),
                              ),
                              onPressed: (_clearing || _saving)
                                  ? null
                                  : _clearKey,
                              child: Text(_clearing ? '正在清除…' : '清除 Key'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '隐私与授权',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.info,
                      tone: GlyphTone.connection,
                    ),
                    title: '高德地图隐私说明',
                    subtitle: consent ? '已同意 · 地图功能已授权' : '未同意 · 地图功能不可用',
                    subtitleColor: consent ? cs.success : null,
                    trailing: TonalButton(
                      label: consent ? '撤回隐私同意' : '同意隐私说明',
                      onPressed: _consentBusy
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              _toggleConsent(consent);
                            },
                    ),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.exportDoc,
                      tone: GlyphTone.settings,
                    ),
                    title: '高德隐私政策',
                    subtitle: '在浏览器中查看官方说明',
                    showChevron: true,
                    onPressed: () =>
                        _openUrl('https://lbs.amap.com/pages/privacy/'),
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

/// 打开「高德地图设置」二级页面（Key 状态、包名 / SHA1、Key 录入与隐私授权）。
Future<void> showAmapSettings(
  BuildContext context,
  AmapSettings settings,
) async {
  // 刷新配置期间重复点按（各入口共用同一 settings）只打开一个设置页。
  if (!settings.beginOpen()) return;
  try {
    await settings.refresh();
    if (!context.mounted) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      CardPageRoute<void>(builder: (_) => AmapSettingsPage(settings: settings)),
    );
  } finally {
    settings.endOpen();
  }
}
