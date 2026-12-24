import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/nfc_card.dart';
import '../state/app_state.dart';
import 'nfc_actions.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 一级页「NFC」：贴卡读取 → 保存卡片 → 点按直达对应应用页面；支持普通标签写入与 HCE 手机模拟。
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
  int _seenSeq = 0;
  final _writeCtrl = TextEditingController();
  bool _writeUri = false;
  bool _lastWriting = false;
  String _lastWriteStatus = '';

  @override
  void initState() {
    super.initState();
    _seenSeq = state.nfcReadSeq;
    _lastWriting = state.nfcWriting;
    _lastWriteStatus = state.nfcWriteStatus;
    state.addListener(_onState);
  }

  @override
  void dispose() {
    state.removeListener(_onState);
    state.nfcStopReader();
    if (state.nfcWriting) unawaited(state.nfcCancelWrite());
    _writeCtrl.dispose();
    super.dispose();
  }

  void _onState() {
    final writeChanged =
        state.nfcWriting != _lastWriting ||
        state.nfcWriteStatus != _lastWriteStatus;
    if (writeChanged) {
      final wasWriting = _lastWriting;
      _lastWriting = state.nfcWriting;
      _lastWriteStatus = state.nfcWriteStatus;
      if (mounted) {
        setState(() {});
        if (wasWriting &&
            !state.nfcWriting &&
            state.nfcWriteStatus.isNotEmpty) {
          final ok = state.nfcWriteStatus.contains('成功');
          final cancelled = state.nfcWriteStatus.contains('取消');
          showPrismBanner(
            context,
            state.nfcWriteStatus,
            level: ok
                ? BannerLevel.success
                : cancelled
                ? BannerLevel.info
                : BannerLevel.error,
          );
        }
      }
    }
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
    if (state.nfcWriting) {
      await state.nfcCancelWrite();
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

  Future<void> _startWriting() async {
    if (state.nfcWriting) {
      await state.nfcCancelWrite();
      return;
    }
    if (_reading) {
      await state.nfcStopReader();
      if (mounted) setState(() => _reading = false);
    }
    final content = _writeCtrl.text.trim();
    if (content.isEmpty) {
      if (!mounted) return;
      showPrismBanner(context, '请先输入要写入标签的内容', level: BannerLevel.warning);
      return;
    }
    final res = await state.nfcWriteTag(content: content, uriMode: _writeUri);
    if (!mounted) return;
    if (res['ok'] == true) {
      showPrismBanner(
        context,
        '已进入写入模式，请将 NFC 标签贴近手机背面',
        level: BannerLevel.info,
      );
    } else {
      showPrismBanner(
        context,
        '${res['error'] ?? '无法开始写入'}',
        level: BannerLevel.warning,
      );
    }
  }

  /// 写入普通标签表单抽屉：前台只保留一个入口行，模式、输入与状态都在抽屉里。
  void _showWriteSheet() {
    showFormSheet<void>(
      context: context,
      builder: (ctx) => PrismScaffold(
        bar: buildPrismSheetBar(
          title: '写入普通标签',
          actions: [prismCloseButton(ctx)],
        ),
        body: StatefulBuilder(
          builder: (ctx, setSheet) => ListenableBuilder(
            listenable: state,
            builder: (ctx, _) {
              final cs = ctx.colorScheme;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  ctx.listInsets.margin,
                  sheetBodyTopPadding(ctx),
                  ctx.listInsets.margin,
                  MediaQuery.paddingOf(ctx).bottom + 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Text(
                      '仅支持可写 NDEF 标签，写入后读回核验。',
                      style: AppTextStyle.caption1
                          .of(ctx)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    SegmentedControl<bool>(
                      segments: const [(false, '文字'), (true, '网址 / 深链')],
                      value: _writeUri,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        setState(() => _writeUri = v);
                        setSheet(() {});
                      },
                    ),
                    FilledInputTheme(
                      child: TextField(
                        controller: _writeCtrl,
                        enabled: !state.nfcWriting,
                        keyboardType: _writeUri
                            ? TextInputType.url
                            : TextInputType.text,
                        autocorrect: !_writeUri,
                        enableSuggestions: !_writeUri,
                        decoration: InputDecoration(
                          hintText: _writeUri
                              ? 'https://… 或 campus://checkin?id=1'
                              : '输入要写入标签的文字',
                        ),
                      ),
                    ),
                    PrismActionButton(
                      label: state.nfcWriting
                          ? '正在等待贴卡写入…（点按取消）'
                          : '开始写入标签',
                      glyph: state.nfcWriting
                          ? AppGlyphs.stop
                          : AppGlyphs.edit,
                      backgroundColor: state.nfcWriting
                          ? cs.errorFill
                          : cs.primary,
                      foregroundColor: state.nfcWriting
                          ? cs.onErrorFill
                          : cs.onPrimary,
                      onPressed: _startWriting,
                    ),
                    if (state.nfcWriteStatus.isNotEmpty)
                      Text(
                        '状态：${state.nfcWriteStatus}',
                        style: AppTextStyle.caption1
                            .of(ctx)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showSaveDialog(NfcReadResult read) async {
    final nameCtl = TextEditingController(text: _suggestName(read));
    final saved = await showFloatingDialog<bool>(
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
    if (saved == true && mounted) {
      triggerPrismHaptic(state, selection: false);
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
    WidgetsBinding.instance.addPostFrameCallback((_) => nameCtl.dispose());
  }

  Future<void> _runCard(NfcCard card) async {
    final handled = await runNfcCardWithFeedback(context, state, card);
    if (!handled && mounted) _showCardDetail(card);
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
    state.deleteNfcCard(card.id);
  }

  Future<void> _showCardDetail(NfcCard card) async {
    final active = state.nfcHceCardId == card.id;
    await showFormSheet<void>(
      context: context,
      builder: (ctx) {
        final cs = ctx.colorScheme;
        return PrismScaffold(
          bar: buildPrismSheetBar(
            title: card.name,
            actions: [prismCloseButton(ctx)],
          ),
          body: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              ctx.listInsets.margin,
              sheetBodyTopPadding(ctx),
              ctx.listInsets.margin,
              MediaQuery.paddingOf(ctx).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final kind in card.records.map((r) => r.label).toSet())
                      TonalChip(
                        label: kind,
                        color: cs.primaryContainer,
                        foregroundColor: cs.onPrimaryContainer,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TonalButton(
                      glyph: AppGlyphs.copy,
                      label: '复制摘要',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: card.summary));
                        Navigator.of(ctx).pop();
                        showPrismBanner(
                          context,
                          '已复制卡片摘要',
                          level: BannerLevel.success,
                        );
                      },
                    ),
                    TonalButton(
                      glyph: AppGlyphs.nfc,
                      label: active ? '停止手机模拟' : '手机模拟（HCE）',
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _toggleHce(card);
                      },
                    ),
                  ],
                ),
                if (card.canAutoRun) ...[
                  const SizedBox(height: 12),
                  PrismActionButton(
                    label: '立即运行跳转',
                    glyph: AppGlyphs.play,
                    backgroundColor: cs.primary,
                    foregroundColor: cs.onPrimary,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _runCard(card);
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _renameCard(NfcCard card) async {
    final name = await showPrismTextDialog(
      context,
      title: '重命名 NFC 卡片',
      initial: card.name,
      hint: '输入名称',
    );
    if (name != null) state.renameNfcCard(card.id, name);
  }

  Future<void> _toggleHce(NfcCard card) async {
    final active = state.nfcHceCardId == card.id;
    if (state.nfcWriting) await state.nfcCancelWrite();
    final res = await state.setNfcHceCard(active ? null : card);
    if (!mounted) return;
    if (res['ok'] == true) {
      showPrismBanner(
        context,
        active ? '已停止手机模拟 NFC 卡片' : '已设为手机模拟 NFC 卡片：${card.name}',
        level: BannerLevel.success,
      );
    } else {
      showPrismBanner(
        context,
        '${res['error'] ?? '无法启用手机模拟'}',
        level: BannerLevel.warning,
      );
    }
  }

  List<PrismMenuEntry> _menuEntries(NfcCard card, bool active) => [
    PrismMenuEntry(
      label: '重命名',
      glyph: AppGlyphs.edit,
      onPressed: () => _renameCard(card),
    ),
    PrismMenuEntry(
      label: active ? '停止手机模拟' : '手机模拟此卡片（HCE）',
      glyph: AppGlyphs.nfc,
      onPressed: () => _toggleHce(card),
    ),
    PrismMenuEntry(
      label: '删除',
      glyph: AppGlyphs.trash,
      danger: true,
      sectionStart: true,
      onPressed: () => _deleteCard(card),
    ),
  ];

  List<PopupMenuItem> _menuItems(NfcCard card, bool active) => [
    for (final e in _menuEntries(card, active))
      PopupMenuItem(
        label: e.label,
        glyph: e.glyph,
        danger: e.danger,
        section: e.sectionStart ? const PopupMenuSection() : null,
        onPressed: e.onPressed,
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
              TonalChip(
                label: '模拟中',
                color: cs.successContainer,
                foregroundColor: cs.onSuccessContainer,
              ),
            PrismMenuAnchor(
              alignEnd: true,
              targetBuilder: (context, open) => IconButton(
                tooltip: '更多',
                onPressed: open,
                icon: GlyphIcon(
                  Glyphs.more,
                  size: 19,
                  color: cs.onSurfaceVariant,
                ),
              ),
              menuBuilder: (_) => _menuEntries(card, active),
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
              onPressed: state.refreshStatus,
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
            startsWithSection: true,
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
                          scale: animation.drive(
                            Tween(begin: 0.96, end: 1.0),
                          ),
                          child: child,
                        ),
                      ),
                      child: PrismActionButton(
                        key: ValueKey(_reading),
                        label: _reading
                            ? '点按停止读取'
                            : (state.nfcOn ? '开始读取 NFC 标签' : '重新检查 NFC 状态'),
                        glyph: _reading ? AppGlyphs.stop : AppGlyphs.nfc,
                        backgroundColor: _reading
                            ? cs.errorFill
                            : cs.primary,
                        foregroundColor: _reading
                            ? cs.onErrorFill
                            : cs.onPrimary,
                        onPressed: () {
                          triggerPrismHaptic(state, selection: false);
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
                            triggerPrismHaptic(state);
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
                  footer: '点按运行 · 长按或 ⋯ 更多操作',
                  items: [for (final c in cards) _cardRow(context, c)],
                ),
              generateSection(
                title: '更多',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.edit,
                      tone: GlyphTone.data,
                    ),
                    title: state.nfcWriting ? '正在等待贴卡写入…' : '写入普通标签',
                    subtitle: state.nfcWriting
                        ? state.nfcWriteStatus
                        : (state.nfcWriteStatus.isEmpty
                              ? '写入文字或网址深链'
                              : '上次结果：${state.nfcWriteStatus}'),
                    subtitleColor: state.nfcWriting ? cs.primary : null,
                    showChevron: true,
                    onPressed: _showWriteSheet,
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
