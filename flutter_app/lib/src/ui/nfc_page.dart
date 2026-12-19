import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/nfc_card.dart';
import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页「NFC 卡片」：读取 NFC → 保存 NDEF 信息 → 之后点击已保存卡片即可自动运行（网址 / 应用跳转）。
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
    nameCtl.dispose();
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
    triggerPrismHaptic(state);
    if (card.canAutoRun) {
      final res = await state.runNfcCard(card);
      if (!mounted) return;
      final ok = (res['ok'] as num?)?.toInt() ?? 0;
      final notes = (res['notes'] as List? ?? const []).join('；');
      if (ok > 0) {
        showPrismBanner(
          context,
          '已运行「${card.name}」：${notes.isEmpty ? '已自动跳转' : notes}',
          level: BannerLevel.success,
        );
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

  Future<void> _showCardDetail(NfcCard card) async {
    final cs = context.colorScheme;
    await showFloatingDialog<void>(
      context: context,
      child: AlertDialog(
        title: card.name,
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: card.summary));
              Navigator.of(context).pop();
            },
            child: const Text('复制摘要'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _recordPreview(context, card.records),
            const SizedBox(height: 4),
            Text(
              '${card.sizeText}${card.uid.isEmpty ? '' : ' · UID ${card.uid}'}${card.tech.isEmpty ? '' : ' · ${card.tech}'}',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              card.canAutoRun
                  ? '点击卡片时自动执行：${card.actionSummary}'
                  : '该卡片没有可自动跳转的网址或应用记录',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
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

  Widget _cardRow(BuildContext context, NfcCard card) {
    final cs = context.colorScheme;
    final active = state.nfcHceCardId == card.id;
    return PrismRowCard(
      leading: const PrismGlyphBadge(
        glyph: AppGlyphs.nfc,
        tone: PrismGlyphTone.connection,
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
              color: cs.primaryContainer,
              foregroundColor: cs.onPrimaryContainer,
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
            popupBuilder: (ctx) => PopupMenu(
              items: [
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
                  onPressed: () => state.deleteNfcCard(card.id),
                ),
              ],
            ),
          ),
        ],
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
          return PrismScrollBody(
            startsWithSection: true,
            includeDockInset: false,
            children: [
              generateSection(
                title: '读取 NFC 标签',
                footer:
                    '普通模式读取普通 NDEF 标签；另一台手机发出的 HCE 模拟标签可开启「兼容读取」。'
                    ' 读取成功后立即弹出保存框，保存后无需再次贴卡。',
                items: [
                  PrismGroupedCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const PrismGlyphBadge(
                              glyph: AppGlyphs.nfc,
                              tone: PrismGlyphTone.connection,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    state.hasNfc
                                        ? (state.nfcOn ? 'NFC 已开启' : 'NFC 已关闭')
                                        : '此设备没有 NFC 硬件',
                                    style: AppTextStyle.headline.of(context),
                                  ),
                                  Text(
                                    state.hasNfc && state.nfcOn
                                        ? '把 NFC 标签贴近手机背部即可读取'
                                        : (state.hasNfc
                                              ? '请到系统设置开启 NFC 后重试'
                                              : '当前设备或模拟器不支持 NFC；可查看已保存卡片'),
                                    style: AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        PrismActionButton(
                          label: _reading
                              ? '正在等待 NFC 标签…（点按停止）'
                              : (state.nfcOn ? '开始读取 NFC 标签' : '重新检查 NFC 状态'),
                          glyph: _reading ? AppGlyphs.stop : AppGlyphs.nfc,
                          backgroundColor: _reading
                              ? cs.destructive
                              : cs.primary,
                          foregroundColor: cs.onPrimary,
                          onPressed: () {
                            if (!state.nfcOn && !_reading) {
                              state.refreshStatus();
                              return;
                            }
                            _startReading();
                          },
                        ),
                        const SizedBox(height: 8),
                        PrismRowCard(
                          title: '兼容读取手机模拟标签',
                          subtitle: '普通贴纸标签用普通模式；另一台手机 HCE 的 AID 标签需开启此项',
                          trailing: Switch(
                            value: _compat,
                            onChanged: (v) {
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
                  ),
                ],
              ),
              if (cards.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Card(
                    inert: true,
                    radius: AppCorner.xl,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 26,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        children: [
                          const PrismGlyphBadge(
                            glyph: AppGlyphs.nfc,
                            tone: PrismGlyphTone.connection,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '还没有保存的 NFC 卡片',
                            style: AppTextStyle.headline.of(context),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '读取一次 NFC 标签并保存后，下次点击卡片即可自动运行其中的网址 / 应用跳转。',
                            textAlign: TextAlign.center,
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                generateSection(
                  title: '已保存 NFC 卡片（${cards.length}）',
                  footer: '点击卡片 → 自动执行它保存的网址或应用跳转。右侧 ⋯ 可重命名、手机模拟（HCE）或删除。',
                  items: [for (final c in cards) _cardRow(context, c)],
                ),
            ],
          );
        },
      ),
    );
  }
}
