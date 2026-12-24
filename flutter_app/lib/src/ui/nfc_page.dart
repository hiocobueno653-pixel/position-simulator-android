import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/nfc_card.dart';
import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页「NFC 卡片」：读取 NFC → 保存 NDEF 信息 → 点击已保存卡片自动运行，支持长按菜单与抽屉详情。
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
  bool _launching = false;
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
              decoration: const InputDecoration(hintText: '给这张 NFC 卡片起个名字'),
            ),
            const SizedBox(height: 10),
            _recordPreview(context, read.records),
            const SizedBox(height: 8),
            Text(
              '保存后无需再次贴卡：在 NFC 卡片列表点击它，就会自动执行其中的网址 / 应用跳转。',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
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
        '已保存 NFC 卡片，下次点击即可直接运行',
        level: BannerLevel.success,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => nameCtl.dispose());
  }

  Widget _recordPreview(BuildContext context, List<NdefRecordView> records) {
    final cs = context.colorScheme;
    if (records.isEmpty) {
      return Text(
        '未解析到 NDEF 记录',
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: cs.onSurfaceVariant),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in records)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TonalChip(
                  label: r.label,
                  color: cs.primaryContainer,
                  foregroundColor: cs.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    r.display,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: cs.onSurface),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _runCard(NfcCard card) async {
    if (_launching) return;
    triggerPrismHaptic(state);
    if (card.canAutoRun) {
      _launching = true;
      Map<String, dynamic> res;
      try {
        res = await state.runNfcCard(card);
      } finally {
        _launching = false;
      }
      if (!mounted) return;
      final ok = (res['ok'] as num?)?.toInt() ?? 0;
      final notes = (res['notes'] as List? ?? const []).join('；');
      final exact = res['exact'] == true;
      final launchedBy = '${res['launchedBy'] ?? ''}';
      if (ok > 0) {
        if (exact) {
          showPrismBanner(
            context,
            launchedBy == 'web' || launchedBy == 'scheme'
                ? '已打开「${card.name}」的链接页面'
                : launchedBy == 'ndef'
                ? '已按系统 NFC 标签方式打开「${card.name}」对应页面'
                : '已打开「${card.name}」对应的应用内页面',
            level: BannerLevel.success,
          );
        } else {
          final fallback = '${res['fallbackReason'] ?? ''}';
          showPrismBanner(
            context,
            fallback.isEmpty
                ? '「${card.name}」仅匹配到应用首页，未找到卡片中的页面直达入口'
                : '未匹配到页面直达入口（$fallback），已启动应用首页',
            level: BannerLevel.warning,
          );
        }
        return;
      } else {
        showPrismBanner(
          context,
          notes.isEmpty ? '「${card.name}」没有可自动跳转的内容' : notes,
          level: BannerLevel.warning,
        );
      }
    }
    if (mounted) _showCardDetail(card);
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
              ctx.sectionsTopPadding,
              ctx.listInsets.margin,
              MediaQuery.paddingOf(ctx).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                generateSection(
                  title: 'NDEF 记录',
                  atTop: true,
                  footer:
                      '${card.sizeText}${card.uid.isEmpty ? '' : ' · UID ${card.uid}'}${card.tech.isEmpty ? '' : ' · ${card.tech}'}\n'
                      '${card.canAutoRun ? '点击卡片时自动执行：${card.actionSummary}' : '该卡片没有可自动跳转的网址或应用记录'}',
                  items: [
                    PrismGroupedCard(
                      padding: EdgeInsets.all(ctx.listInsets.leading),
                      child: _recordPreview(ctx, card.records),
                    ),
                  ],
                ),
                if (card.autoActions.isNotEmpty)
                  generateSection(
                    title: '跳转执行顺序',
                    footer: '优先按系统 NFC 标签方式直达（与贴卡时系统派发 ACTION_NDEF_DISCOVERED 一致），其次原始链接与深链；只有全部页面入口不可用时才启动应用首页兜底。',
                    items: [
                      for (var i = 0; i < card.autoActions.length; i++)
                        PrismRowCard(
                          title: _actionTitle(card.autoActions[i], i),
                          subtitle: card.autoActions[i]['value'] ?? '',
                        ),
                    ],
                  ),
                const SizedBox(height: 14),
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

  String _actionTitle(Map<String, String> action, int index) {
    final type = action['type'];
    final value = action['value'] ?? '';
    final pkg = action['package'] ?? '';
    if (type == 'package') return '${index + 1}. 启动应用首页兜底（$value）';
    if (type == 'ndef') {
      return '${index + 1}. 系统 NFC 标签直达${pkg.isEmpty ? '' : '（$pkg）'}';
    }
    final isWeb = value.startsWith('http://') || value.startsWith('https://');
    return isWeb
        ? '${index + 1}. App Link / 网页链接${pkg.isEmpty ? '' : '（限定 $pkg）'}'
        : '${index + 1}. 应用内页面直达${pkg.isEmpty ? '' : '（限定 $pkg）'}';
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

  List<PopupMenuItem> _menuItems(NfcCard card, bool active) => [
    PopupMenuItem(
      label: '查看详情',
      glyph: AppGlyphs.info,
      onPressed: () => _showCardDetail(card),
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
        subtitle: card.canAutoRun ? '${card.summary} · 点击运行' : card.summary,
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
            PopupAnchor(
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
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final cards = state.nfcCards;
          final statusLabel = !state.hasNfc
              ? '无 NFC 硬件'
              : !state.nfcOn
              ? 'NFC 未开启'
              : _reading
              ? '等待贴卡…'
              : '已就绪';
          final statusChipBg = !state.hasNfc || !state.nfcOn
              ? cs.warningContainer
              : _reading
              ? cs.primaryContainer
              : cs.successContainer;
          final statusChipFg = !state.hasNfc || !state.nfcOn
              ? cs.onWarningContainer
              : _reading
              ? cs.onPrimaryContainer
              : cs.onSuccessContainer;
          return PrismScrollBody(
            startsWithSection: true,
            includeDockInset: false,
            children: [
              generateSection(
                title: '读取 NFC 标签',
                atTop: true,
                footer:
                    '普通模式读取普通 NDEF 标签；另一台手机发出的 HCE 模拟标签可开启「兼容读取」。'
                    '读取成功后立即弹出保存框，保存后无需再次贴卡。',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.leading,
                      14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const GlyphBadge(
                              glyph: AppGlyphs.nfc,
                              tone: GlyphTone.connection,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _reading ? '请将 NFC 标签贴近手机背面' : '贴卡读取并保存',
                                    style: AppTextStyle.headline.of(context),
                                  ),
                                  Text(
                                    state.hceSupported
                                        ? '支持读卡保存与手机模拟（HCE）'
                                        : '当前设备支持读卡保存',
                                    style: AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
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
                        PrismActionButton(
                          label: _reading
                              ? '正在等待 NFC 标签…（点按停止）'
                              : (state.nfcOn ? '开始读取 NFC 标签' : '重新检查 NFC 状态'),
                          glyph: _reading ? AppGlyphs.stop : AppGlyphs.nfc,
                          backgroundColor: _reading ? cs.errorFill : cs.primary,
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
                      ],
                    ),
                  ),
                  PrismRowCard(
                    title: '兼容读取手机模拟标签',
                    subtitle: '普通贴纸标签用普通模式；另一台手机 HCE 的 AID 标签需开启此项',
                    trailing: Switch(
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
                  ),
                ],
              ),
              if (cards.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: PrismEmptyCard(
                    illustration: AppIllustration.nfc,
                    title: '还没有保存的 NFC 卡片',
                    description: '读取一次 NFC 标签并保存后，下次点击卡片即可自动运行其中的网址或应用跳转。',
                  ),
                )
              else
                generateSection(
                  title: '已保存 NFC 卡片（${cards.length}）',
                  footer: '点按卡片立即运行跳转；长按或点右侧 ⋯ 可查看详情、重命名、启用手机模拟（HCE）或删除。',
                  items: [for (final c in cards) _cardRow(context, c)],
                ),
              generateSection(
                title: '写入普通标签',
                footer: '写入前请确认标签为可写 NDEF 或可格式化标签，且容量足够；只读标签会明确报错。写入成功后会读回核验。',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.leading,
                      14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Row(
                          children: [
                            const GlyphBadge(
                              glyph: AppGlyphs.edit,
                              tone: GlyphTone.data,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    state.nfcWriting
                                        ? '写入模式 · 请贴卡'
                                        : '写入文字 / 网址 / 应用深链',
                                    style: AppTextStyle.headline.of(context),
                                  ),
                                  Text(
                                    state.nfcWriting
                                        ? state.nfcWriteStatus
                                        : (state.nfcWriteStatus.isEmpty
                                              ? '普通 NDEF 标签写入，支持 URL 与自定义 Scheme'
                                              : '上次结果：${state.nfcWriteStatus}'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(
                                          color: state.nfcWriting
                                              ? cs.primary
                                              : cs.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: segmentedControlOverhangY / 2,
                          ),
                          child: SegmentedControl<bool>(
                            segments: const [(false, '文字'), (true, '网址 / 深链')],
                            value: _writeUri,
                            onChanged: (v) {
                              triggerPrismHaptic(state);
                              setState(() => _writeUri = v);
                            },
                          ),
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
                      ],
                    ),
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
