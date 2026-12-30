import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/nfc_card.dart';
import '../state/app_state.dart';
import 'nfc_actions.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页「NFC 卡片详情」：完整展示卡片记录、手机模拟（HCE）与运行 / 重命名 / 删除操作。
/// 列表页只显示类型摘要，详细 NDEF 内容集中在这里查看与操作。
class NfcCardDetailPage extends StatelessWidget {
  final AppState state;
  final String cardId;
  const NfcCardDetailPage({super.key, required this.state, required this.cardId});

  NfcCard? get _card {
    for (final c in state.nfcCards) {
      if (c.id == cardId) return c;
    }
    return null;
  }

  Glyph _glyphOf(NdefRecordView r) => switch (r.kind) {
    'text' => AppGlyphs.edit,
    'uri' => AppGlyphs.exportDoc,
    'app' => AppGlyphs.phone,
    _ => AppGlyphs.nfc,
  };

  Future<void> _toggleHce(BuildContext context, NfcCard card) async {
    final active = state.nfcHceCardId == card.id;
    if (state.nfcWriting) await state.nfcCancelWrite();
    final res = await state.setNfcHceCard(active ? null : card);
    if (!context.mounted) return;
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

  Future<void> _rename(BuildContext context, NfcCard card) async {
    final name = await showPrismTextDialog(
      context,
      title: '重命名 NFC 卡片',
      initial: card.name,
      hint: '输入名称',
    );
    if (name == null || !context.mounted) return;
    state.renameNfcCard(card.id, name);
    showPrismBanner(context, '已重命名为「$name」', level: BannerLevel.success);
  }

  Future<void> _delete(BuildContext context, NfcCard card) async {
    final ok = await showPrismConfirmDialog(
      context,
      title: '删除 NFC 卡片',
      message: '确定要删除「${card.name}」吗？此操作无法撤销。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    triggerPrismHaptic(state, selection: false);
    final name = card.name;
    state.deleteNfcCard(card.id);
    showPrismBanner(context, '已删除「$name」');
    Navigator.of(context).maybePop();
  }

  void _copySummary(BuildContext context, NfcCard card) {
    Clipboard.setData(ClipboardData(text: card.summary));
    showPrismBanner(context, '已复制卡片摘要', level: BannerLevel.success);
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '卡片详情',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final card = _card;
          if (card == null) {
            return PrismScrollBody(
              includeDockInset: false,
              children: const [
                PrismEmptyCard(
                  illustration: AppIllustration.nfc,
                  title: '卡片已不存在',
                  description: '这张 NFC 卡片可能已被删除。',
                ),
              ],
            );
          }
          final cs = context.colorScheme;
          final active = state.nfcHceCardId == card.id;
          final kinds = card.records.map((r) => r.label).toSet().toList();
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    GlyphBadge(
                      glyph: AppGlyphs.nfc,
                      tone: active ? GlyphTone.data : GlyphTone.connection,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.title3
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            active ? '${card.kindSummary} · 手机模拟中' : card.kindSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (active)
                      TonalChip(
                        label: '模拟中',
                        color: cs.successContainer,
                        foregroundColor: cs.onSuccessContainer,
                      ),
                  ],
                ),
              ),
              generateSection(
                title: '卡片内容（${card.records.length} 条记录）',
                footer: [
                  if (kinds.isNotEmpty) '类型：${kinds.join(' + ')}',
                  if (card.uid.isNotEmpty) 'UID：${card.uid}',
                  if (card.tech.isNotEmpty) '技术：${card.tech}',
                ].join(' · '),
                items: [
                  if (card.records.isEmpty)
                    const PrismRowCard(
                      leading: GlyphBadge(
                        glyph: AppGlyphs.nfc,
                        tone: GlyphTone.settings,
                      ),
                      title: '空 NDEF 卡片',
                      subtitle: '这张卡片中没有可读取的记录',
                    )
                  else
                    PrismGroupedCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < card.records.length; i++) ...[
                            if (i > 0) ...[
                              const SizedBox(height: 10),
                              const Divider(height: 1, thickness: 1),
                              const SizedBox(height: 10),
                            ],
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GlyphBadge(
                                  glyph: _glyphOf(card.records[i]),
                                  tone: GlyphTone.connection,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        card.records[i].label,
                                        style: AppTextStyle.caption1
                                            .of(context, emphasized: true)
                                            .copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      SelectableText(
                                        card.records[i].display.isEmpty
                                            ? '（空）'
                                            : card.records[i].display,
                                        style: AppTextStyle.subheadline
                                            .of(context)
                                            .copyWith(color: cs.onSurface),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
              if (card.canAutoRun)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: PrismActionButton(
                    label: '立即运行跳转',
                    glyph: AppGlyphs.play,
                    height: 46,
                    onPressed: () {
                      triggerPrismHaptic(state, selection: false);
                      runNfcCardWithFeedback(context, state, card);
                    },
                  ),
                ),
              generateSection(
                title: '卡片操作',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.nfc,
                      tone: GlyphTone.data,
                    ),
                    title: '手机模拟（HCE）',
                    subtitle: active
                        ? '已开启 · 其他设备贴手机可读取本卡'
                        : '让其他设备贴手机读取这张卡片',
                    trailing: Switch(
                      value: active,
                      onChanged: (_) {
                        triggerPrismHaptic(state);
                        _toggleHce(context, card);
                      },
                    ),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.copy,
                      tone: GlyphTone.system,
                    ),
                    title: '复制卡片摘要',
                    showChevron: true,
                    onPressed: () {
                      triggerPrismHaptic(state);
                      _copySummary(context, card);
                    },
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.edit,
                      tone: GlyphTone.connection,
                    ),
                    title: '重命名',
                    showChevron: true,
                    onPressed: () {
                      triggerPrismHaptic(state);
                      _rename(context, card);
                    },
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.trash,
                      tone: GlyphTone.settings,
                    ),
                    title: '删除卡片',
                    titleColor: cs.error,
                    showChevron: true,
                    onPressed: () => _delete(context, card),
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
