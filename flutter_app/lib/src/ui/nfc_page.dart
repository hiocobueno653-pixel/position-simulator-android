import 'package:flutter/material.dart';

import '../core/ndef_codec.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'ios_dialog.dart';
import 'theme.dart';

class NfcPage extends StatefulWidget {
  final AppState state;
  const NfcPage({super.key, required this.state});

  @override
  State<NfcPage> createState() => _NfcPageState();
}

class _NfcPageState extends State<NfcPage> with WidgetsBindingObserver {
  int _mode = 0; // 0 read 1 write 2 emulate
  bool _compat = false;
  bool _uri = false;
  final _text = TextEditingController();
  bool _readerStarted = false;

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _text.text = s.nfcText;
    _uri = s.nfcUriMode;
    _selectMode(0);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _text.dispose();
    NativeBridge.call('nfcStopReader');
    NativeBridge.call('keepScreenOn', false);
    super.dispose();
  }

  void _selectMode(int m) {
    _mode = m;
    NativeBridge.call('nfcStopReader');
    NativeBridge.call('nfcCancelWrite');
    _readerStarted = false;
    if (m != 2) {
      NativeBridge.call('keepScreenOn', false);
      _startReader();
    } else {
      NativeBridge.call('keepScreenOn', true);
    }
    setState(() {});
  }

  Future<void> _startReader() async {
    if (_mode == 2) return;
    final ok = await NativeBridge.call('nfcStartReader', {
      'compat': _mode == 0 && _compat,
    });
    if (!mounted) return;
    _readerStarted = ok == true;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) => Scaffold(
        backgroundColor: Palette.bg,
        appBar: AppBar(
          title: const Text('NFC 工具'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 40),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _stateCard(),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: IosSegmentedControl<int>(
                values: const [0, 1, 2],
                labels: const ['读取标签', '写入标签', '手机模拟'],
                selected: _mode,
                onChanged: _selectMode,
              ),
            ),
            const SizedBox(height: 12),
            if (_mode == 2)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _emulate(),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _reader(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stateCard() {
    final (icon, color, text) = !s.hasNfc
        ? (Icons.nfc_rounded, Palette.gray, '此设备不支持 NFC，无法读写实体标签')
        : (!s.nfcOn
              ? (Icons.nfc_rounded, Palette.orange, 'NFC 已关闭，请在系统设置中开启')
              : (_mode == 2
                    ? (
                        Icons.smartphone_rounded,
                        s.nfcEnabled ? Palette.ok : Palette.gray,
                        s.nfcEnabled ? '手机模拟已启用 · 请保存内容并保持解锁' : '手机模拟未启用',
                      )
                    : (_mode == 1
                          ? (
                              Icons.edit_rounded,
                              Palette.primary,
                              '写入模式 · 等待你确认后才写入',
                            )
                          : (
                              Icons.sensors_rounded,
                              Palette.primary,
                              '读取模式 · 等待标签',
                            ))));
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: IosText.headline.copyWith(fontSize: 15.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _mode == 0
                    ? '将普通标签贴近手机 NFC 感应区。读取结果只在本机显示，不会自动打开网址。'
                    : '填写内容，点击开始写入后再贴近标签。',
                style: IosText.footnote.copyWith(fontSize: 14),
              ),
              if (_mode == 0) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '读取另一台手机的模拟标签',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: Palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '普通贴纸标签保持关闭；手机模拟标签可开启 ISO-DEP 兼容读取',
                            style: IosText.caption,
                          ),
                        ],
                      ),
                    ),
                    IosSwitch(
                      value: _compat,
                      onChanged: (v) {
                        setState(() => _compat = v);
                        _selectMode(_mode);
                      },
                    ),
                  ],
                ),
              ],
              if (_mode == 1) ...[
                const SizedBox(height: 12),
                IosSegmentedControl<bool>(
                  values: const [false, true],
                  labels: const ['文字', '网址'],
                  selected: _uri,
                  onChanged: (v) => setState(() => _uri = v),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _text,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: '输入文字或 https:// 网址',
                  ),
                ),
                const SizedBox(height: 10),
                PillButton(
                  label: '开始写入',
                  primary: true,
                  icon: Icons.edit_rounded,
                  expand: true,
                  onTap: _prepareWrite,
                ),
                if (s.nfcWriteResult.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      s.nfcWriteResult,
                      style: IosText.bodySmall.copyWith(fontSize: 14),
                    ),
                  ),
              ],
              if (_mode == 0) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Palette.gray6,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    s.nfcReadResult.isEmpty ? '等待标签…' : s.nfcReadResult,
                    style: IosText.bodySmall.copyWith(
                      fontSize: 13.5,
                      color: s.nfcReadResult.isEmpty
                          ? Palette.secondaryLabel
                          : Palette.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                PillButton(
                  label: _readerStarted ? '重新开始读取' : '开始读取',
                  icon: Icons.nfc_rounded,
                  expand: true,
                  onTap: _startReader,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _prepareWrite() async {
    if (!s.hasNfc || !s.nfcOn) {
      _toast('此设备不支持 NFC 或 NFC 未开启');
      return;
    }
    final value = _text.text;
    List<int> bytes;
    try {
      bytes = _uri
          ? NdefCodec.uri(value).toList()
          : NdefCodec.text(value).toList();
      if (bytes.length > 4096) throw ArgumentError('标签内容最多支持 4096 个 NDEF 字节');
    } catch (e) {
      _toast(e.toString());
      return;
    }
    final ok = await showIosConfirm(
      context,
      title: '准备写入标签',
      message:
          '会覆盖所贴标签上的现有 NDEF 内容，需要 ${bytes.length} 字节。不会锁定标签或修改 UID。',
      confirmLabel: '准备好了',
    );
    if (ok) {
      await NativeBridge.call('nfcPrepareWrite', bytes);
      s.nfcWriteResult = '正在等待标签，请贴近并保持不动…';
      s.touch();
    }
  }

  Widget _emulate() {
    final supported = s.hceSupported;
    final last = (s.native['hceLastReadAt'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IosSegmentedControl<bool>(
                values: const [false, true],
                labels: const ['文字', '网址'],
                selected: _uri,
                onChanged: (v) => setState(() => _uri = v),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _text,
                maxLines: 3,
                decoration: const InputDecoration(hintText: '模拟标签内容'),
              ),
              const SizedBox(height: 10),
              PillButton(
                label: '保存模拟内容',
                primary: true,
                icon: Icons.save_rounded,
                expand: true,
                onTap: () async {
                  try {
                    if (_uri) {
                      NdefCodec.uri(_text.text);
                    } else {
                      NdefCodec.text(_text.text);
                    }
                  } catch (e) {
                    _toast(e.toString());
                    return;
                  }
                  try {
                    await s.nfcConfigure(_text.text, _uri);
                  } catch (e) {
                    if (mounted) _toast('$e');
                    return;
                  }
                  if (mounted) _toast('模拟内容已保存，下一次贴靠读取生效');
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '启用手机 NDEF 标签模拟',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Palette.ink,
                      ),
                    ),
                  ),
                  IosSwitch(
                    value: s.nfcEnabled,
                    onChanged: !supported || !s.nfcOn
                        ? null
                        : (v) async {
                            Map<String, dynamic> r;
                            try {
                              r = await s.nfcSetEnabled(v);
                            } catch (e) {
                              if (mounted) _toast('$e');
                              return;
                            }
                            if (v && r['ok'] != true && mounted) {
                              _toast('${r['error'] ?? '无法启用 HCE'}');
                            }
                            if (mounted) setState(() {});
                          },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                last == 0
                    ? '尚无外部设备读取记录'
                    : '上次被读取：${DateTime.fromMillisecondsSinceEpoch(last)}',
                style: IosText.caption,
              ),
              const SizedBox(height: 8),
              Text(
                '模拟只读 NDEF 文字／网址标签。请保持 NFC 开启、屏幕点亮并解锁，将另一台手机或读卡器靠近感应区。此功能使用普通标签类别，无需更改默认付款应用。',
                style: IosText.footnote,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        row2(
          PillButton(
            label: '系统 NFC 设置',
            icon: Icons.settings_rounded,
            onTap: () => NativeBridge.call('openNfcSettings'),
          ),
          PillButton(
            label: '刷新状态',
            icon: Icons.refresh_rounded,
            onTap: () => s.refreshStatus(),
          ),
        ),
        if (!supported)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              '此设备不支持 NFC HCE。',
              style: TextStyle(color: Palette.error, fontSize: 13),
            ),
          ),
      ],
    );
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      s.refreshStatus();
      if (_mode == 2) {
        NativeBridge.call('keepScreenOn', true);
      } else {
        _startReader();
      }
    }
    if (state == AppLifecycleState.paused) NativeBridge.call('nfcCancelWrite');
  }
}
