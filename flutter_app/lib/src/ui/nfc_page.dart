import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/nfc_card.dart';
import '../state/app_state.dart';
import 'nfc_actions.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 一级页「NFC」：贴卡读取 → 保存卡片 → 点按直达对应应用页面；卡片可设为 HCE 手机模拟。
class NfcPage extends StatefulWidget {
  final AppState state;
  const NfcPage({super.key, required this.state});

  @override
  State<NfcPage> createState() => _NfcPageState();
}

class _NfcPageState extends State<NfcPage> {
  AppState get state => widget.state;
  bool _reading = false;
  bool _compat = false;
  bool _saveDialogOpen = false;
  bool _hceBusy = false;
  int _seenSeq = 0;

  @override
  void initState() {
    super.initState();
    _seenSeq = state.nfcReadSeq;
    state.addListener(_onState);
  }

  @override
  void dispose() {
    state.removeListener(_onState);
    state.nfcStopReader();
    super.dispose();
  }

  void _onState() {
    if (state.nfcReadSeq == _seenSeq) return;
    _seenSeq = state.nfcReadSeq;
    final read = state.nfcLastRead;
    if (read != null) {
      if (_reading) {
        _reading = false;
        state.nfcStopReader();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showSaveDialog(read);
      });
    } else if (state.nfcError.isNotEmpty && mounted) {
      showPrismBanner(context, state.nfcError, level: BannerLevel.error);
    }
  }

  String _suggestName(NfcReadResult read) {
    for (final r in read.records) {
      if (r.kind == 'uri' && r.value.isNotEmpty) {
        final u = Uri.tryParse(r.value);
        if (u != null && u.host.isNotEmpty) return u.host;
      }
      if (r.kind == 'text' && r.value.trim().isNotEmpty) {
        final v = r.value.trim();
        return v.length > 16 ? v.substring(0, 16) : v;
      }
      if (r.kind == 'app' && r.value.isNotEmpty) return r.value;
    }
    return 'NFC 卡片 ${state.nfcCards.length + 1}';
  }

  Future<void> _startReading() async {
    if (_reading) {
      await state.nfcStopReader();
      setState(() => _reading = false);
      return;
    }
    if (!state.hasNfc) {
      showPrismBanner(context, '此设备没有 NFC 硬件', level: BannerLevel.warning);
      return;
    }
    if (!state.nfcOn) {
      showPrismBanner(context, '请先在系统设置中开启 NFC', level: BannerLevel.warning);
      return;
    }
    final ok = await state.nfcStartReader(compat: _compat);
    if (!mounted) return;
    setState(() => _reading = ok);
    if (!ok) {
      showPrismBanner(
        context,
        '无法开始读取：请确认 NFC 已开启',
        level: BannerLevel.warning,
      );
    }
  }

  Future<void> _showSaveDialog(NfcReadResult read) async {
    // 保存弹窗未关闭时再次贴卡：不叠加第二个弹窗，提示用户先处理当前卡片。
    if (_saveDialogOpen) {
      if (mounted) {
        showPrismBanner(context, '请先保存或取消当前读取的卡片', level: BannerLevel.info);
      }
      return;
    }
    _saveDialogOpen = true;
    final nameCtl = TextEditingController(text: _suggestName(read));
    bool? saved;
    try {
      saved = await showFloatingDialog<bool>(
        context: context,
        child: AlertDialog(
          title: '保存 NFC 卡片',
          hasFields: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('保存'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtl,
                autofocus: true,
                decoration: const InputDecoration(hintText: '卡片名称'),
              ),
            ],
          ),
        ),
      );
    } finally {
      _saveDialogOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => nameCtl.dispose());
    }
    if (saved == true && mounted) {
      triggerPrismHaptic(state.hapticFeedback, selection: false);
      state.addNfcCard(
        name: nameCtl.text,
        bytes: read.bytes,
        records: read.records,
        uid: read.uid,
        tech: read.tech,
      );
      showPrismBanner(
        context,
        '已保存 NFC 卡片，点按即可直接运行',
        level: BannerLevel.success,
      );
    }
  }

  Future<void> _runCard(NfcCard card) async {
    final handled = await runNfcCardWithFeedback(context, state, card);
    if (!handled && mounted) {
      showPrismBanner(
        context,
        '「${card.name}」没有可自动跳转的内容，长按可复制摘要或设为手机模拟',
        level: BannerLevel.info,
      );
    }
  }

  Future<void> _deleteCard(NfcCard card) async {
    final ok = await showPrismConfirmDialog(
      context,
      title: '删除 NFC 卡片',
      message: '确定要删除「${card.name}」吗？此操作无法撤销。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    triggerPrismHaptic(state.hapticFeedback, selection: false);
    final deleted = await state.deleteNfcCard(card.id);
    if (!mounted) return;
    if (deleted) {
      showPrismBanner(context, '已删除「${card.name}」');
    } else {
      showPrismBanner(
        context,
        '无法停止手机模拟，卡片未删除，请重试',
        level: BannerLevel.warning,
      );
    }
  }

  Future<void> _renameCard(NfcCard card) async {
    final name = await showPrismTextDialog(
      context,
      title: '重命名 NFC 卡片',
      initial: card.name,
      hint: '输入名称',
    );
    if (name != null && mounted) {
      state.renameNfcCard(card.id, name);
      showPrismBanner(context, '已重命名为「$name」', level: BannerLevel.success);
    }
  }

  /// 复制卡片摘要到剪贴板（详情页移除后由长按 / ⋮ 菜单保留该入口）。
  Future<void> _copySummary(NfcCard card) async {
    try {
      await Clipboard.setData(ClipboardData(text: card.summary));
      if (!mounted) return;
      showPrismBanner(context, '已复制卡片摘要', level: BannerLevel.success);
    } catch (_) {
      if (!mounted) return;
      showPrismBanner(context, '复制失败，请重试', level: BannerLevel.error);
    }
  }

  Future<void> _toggleHce(NfcCard card) async {
    if (_hceBusy) return;
    final active = state.nfcHceCardId == card.id;
    if (!active && !state.hceSupported) {
      if (mounted) {
        showPrismBanner(
          context,
          '此设备不支持手机模拟标签（HCE）',
          level: BannerLevel.warning,
        );
      }
      return;
    }
    _hceBusy = true;
    try {
      if (!active && _reading) {
        // 开启手机模拟会结束读卡模式：先收起本页的“等待贴卡”状态，避免界面与原生不一致。
        await state.nfcStopReader();
        if (mounted) setState(() => _reading = false);
      }
      final res = await state.setNfcHceCard(active ? null : card);
      if (!mounted) return;
      if (res['ok'] == true) {
        triggerPrismHaptic(state.hapticFeedback, selection: false);
        showPrismBanner(
          context,
          active
              ? '已停止手机模拟 NFC 卡片'
              : '已设为手机模拟 NFC 卡片：${card.name} · 保持本应用在前台，另一台设备贴靠即可读取',
          level: BannerLevel.success,
        );
      } else {
        final fallback = active ? '无法停止手机模拟，请重试' : '无法启用手机模拟';
        showPrismBanner(
          context,
          '${res['error'] ?? fallback}',
          level: BannerLevel.warning,
        );
      }
    } finally {
      _hceBusy = false;
    }
  }

  Future<void> _openNfcSettings() async {
    final ok = await state.openNfcSettings();
    if (!ok && mounted) {
      showPrismBanner(
        context,
        '无法打开 NFC 设置，请手动前往系统设置',
        level: BannerLevel.warning,
      );
    }
  }

  List<PopupMenuItem> _menuItems(NfcCard card, bool active) => [
    PopupMenuItem(
      label: '复制摘要',
      glyph: AppGlyphs.copy,
      onPressed: () => _copySummary(card),
    ),
    PopupMenuItem(
      label: '重命名',
      glyph: AppGlyphs.edit,
      onPressed: () => _renameCard(card),
    ),
    PopupMenuItem(
      label: active ? '停止手机模拟' : '手机模拟此卡片（HCE）',
      glyph: AppGlyphs.nfc,
      onPressed: () => _toggleHce(card),
    ),
    PopupMenuItem(
      label: '删除',
      glyph: AppGlyphs.trash,
      danger: true,
      section: const PopupMenuSection(),
      onPressed: () => _deleteCard(card),
    ),
  ];

  Widget _cardRow(BuildContext context, NfcCard card) {
    final cs = context.colorScheme;
    final active = state.nfcHceCardId == card.id;
    return ContextMenuRegion(
      menuBuilder: (_) => _menuItems(card, active),
      child: PrismRowCard(
        leading: GlyphBadge(
          glyph: AppGlyphs.nfc,
          tone: active ? GlyphTone.data : GlyphTone.connection,
        ),
        title: card.name,
        subtitle: card.canAutoRun
            ? '${card.kindSummary} · 点按运行'
            : '${card.kindSummary} · 仅查看',
        onPressed: () => _runCard(card),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active)
              // 行尾宽度受限时允许状态胶囊收缩并省略，避免窄屏/大字号下把 ⋯ 按钮挤出溢出。
              Flexible(
                child: TonalChip(
                  label: _reading
                      ? '读取中暂停'
                      : !state.nfcOn
                      ? 'NFC 未开启'
                      : !state.hcePreferred
                      ? '待前台激活'
                      : '模拟中',
                  color: _reading || !state.nfcOn || !state.hcePreferred
                      ? cs.warningContainer
                      : cs.successContainer,
                  foregroundColor:
                      _reading || !state.nfcOn || !state.hcePreferred
                      ? cs.onWarningContainer
                      : cs.onSuccessContainer,
                ),
              ),
            ElasticPress(
              child: PopupAnchor(
                bare: true,
                placement: PopupPlacement.overAnchorEnd,
                targetBuilder: (open) => IconButton(
                  tooltip: '更多',
                  onPressed: open,
                  icon: GlyphIcon(
                    Glyphs.more,
                    size: 19,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                popupBuilder: (_) => PopupMenu(items: _menuItems(card, active)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: 'NFC 卡片',
        listenable: state,
        actions: [
          AppBarActionButton(
            data: IconButtonData(
              glyph: AppGlyphs.refresh,
              tooltip: '刷新 NFC 状态',
              onPressed: state.refreshNfcStatus,
            ),
          ),
        ],
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final cards = state.nfcCards;
          final statusLabel = !state.hasNfc
              ? '无硬件'
              : !state.nfcOn
              ? '未开启'
              : _reading
              ? '等待中'
              : '已就绪';
          final goodStatus = state.hasNfc && state.nfcOn;
          final statusChipBg = !goodStatus
              ? cs.warningContainer
              : _reading
              ? cs.primaryContainer
              : cs.successContainer;
          final statusChipFg = !goodStatus
              ? cs.onWarningContainer
              : _reading
              ? cs.onPrimaryContainer
              : cs.onSuccessContainer;
          return PrismScrollBody(
            children: [
              PrismGlassCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        GlyphBadge(
                          glyph: AppGlyphs.nfc,
                          tone: _reading
                              ? GlyphTone.data
                              : GlyphTone.connection,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _reading ? '等待贴卡' : '读取 NFC 标签',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.headline.of(context),
                              ),
                              Text(
                                _reading ? '请将标签贴近手机背面' : '贴卡读取并保存',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_reading) ...[
                              PrismStatusDot(color: cs.primary, active: true),
                              const SizedBox(width: 2),
                            ],
                            TonalChip(
                              label: statusLabel,
                              color: statusChipBg,
                              foregroundColor: statusChipFg,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: context.disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: animation.drive(Tween(begin: 0.96, end: 1.0)),
                          child: child,
                        ),
                      ),
                      child: PrismActionButton(
                        key: ValueKey(_reading),
                        label: _reading
                            ? '点按停止读取'
                            : (state.nfcOn ? '开始读取 NFC 标签' : '重新检查 NFC 状态'),
                        glyph: _reading ? AppGlyphs.stop : AppGlyphs.nfc,
                        backgroundColor: _reading ? cs.errorFill : cs.primary,
                        foregroundColor: _reading
                            ? cs.onErrorFill
                            : cs.onPrimary,
                        onPressed: () {
                          triggerPrismHaptic(
                            state.hapticFeedback,
                            selection: false,
                          );
                          if (!state.nfcOn && !_reading) {
                            state.refreshStatus();
                            return;
                          }
                          _startReading();
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '兼容读取手机模拟标签',
                                style: AppTextStyle.subheadline.of(context),
                              ),
                              Text(
                                '读取手机 HCE 标签时开启',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption2
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _compat,
                          onChanged: (v) {
                            triggerPrismHaptic(state.hapticFeedback);
                            setState(() => _compat = v);
                            if (_reading) {
                              state.nfcStopReader();
                              setState(() => _reading = false);
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (cards.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: PrismEmptyCard(
                    illustration: AppIllustration.nfc,
                    dimension: 84,
                    title: '还没有保存的 NFC 卡片',
                    description: '读取并保存后，点按卡片即可直达对应页面。',
                    action: TonalButton(
                      glyph: AppGlyphs.nfc,
                      label: '读取第一个标签',
                      onPressed: _startReading,
                    ),
                  ),
                )
              else
                generateSection(
                  title: '已保存 NFC 卡片（${cards.length}）',
                  last: true,
                  footer: state.nfcHceCardId == null
                      ? '点按运行 · 长按或 ⋯ 更多操作'
                      : (_reading
                            ? '读卡中 · 手机模拟已暂停'
                            : !state.nfcOn
                            ? 'NFC 已关闭 · 开启 NFC 后恢复手机模拟'
                            : !state.hcePreferred
                            ? '手机模拟待激活 · 请保持本应用在前台'
                            : '手机模拟中 · 保持本应用在前台，另一台设备贴靠背面即可读取'),
                  items: [for (final c in cards) _cardRow(context, c)],
                ),
              if (state.nfcHceCardId != null && !_reading)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: PrismGlassRow(
                    glyph: AppGlyphs.layers,
                    tone: GlyphTone.settings,
                    title: '手机模拟提示',
                    subtitle: !state.nfcOn
                        ? 'NFC 已关闭 · 点按打开系统 NFC 设置'
                        : (state.hcePreferred
                              ? '模拟仅在本应用前台生效 · 点按查看系统 NFC 设置'
                              : '回到前台自动激活 · 点按查看系统 NFC 设置'),
                    onTap: _openNfcSettings,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
