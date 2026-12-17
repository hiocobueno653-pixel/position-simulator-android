import 'package:flutter/material.dart';

import '../core/ndef_codec.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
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
        appBar: AppBar(title: const Text('NFC 工具')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            _stateCard(),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _tab('读取标签', 0)),
                Expanded(child: _tab('写入标签', 1)),
                Expanded(child: _tab('手机模拟', 2)),
              ],
            ),
            const SizedBox(height: 10),
            if (_mode == 2) _emulate() else _reader(),
          ],
        ),
      ),
    );
  }

  Widget _stateCard() => GlassCard(
    child: Text(
      !s.hasNfc
          ? '此设备不支持 NFC，无法读写实体标签'
          : (!s.nfcOn
                ? 'NFC 已关闭，请在系统设置中开启'
                : (_mode == 2
                      ? (s.nfcEnabled ? '手机模拟已启用 · 请保存内容并保持解锁' : '手机模拟未启用')
                      : (_mode == 1 ? '写入模式 · 等待你确认后才写入' : '读取模式 · 等待标签'))),
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  );

  Widget _tab(String label, int m) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: PillButton(
      label: label,
      primary: _mode == m,
      onTap: () => _selectMode(m),
    ),
  );

  Widget _reader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _mode == 0
                    ? '将普通标签贴近手机 NFC 感应区。读取结果只在本机显示，不会自动打开网址。'
                    : '填写内容，点击开始写入后再贴近标签。',
                style: const TextStyle(fontSize: 14, color: Palette.muted),
              ),
              if (_mode == 0) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('读取另一台手机的模拟标签'),
                  subtitle: const Text(
                    '普通贴纸标签保持关闭；手机模拟标签可开启 ISO-DEP 兼容读取',
                    style: TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                  value: _compat,
                  onChanged: (v) {
                    setState(() => _compat = v);
                    _selectMode(_mode);
                  },
                ),
              ],
              if (_mode == 1) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('文字')),
                    ButtonSegment(value: true, label: Text('网址')),
                  ],
                  selected: {_uri},
                  onSelectionChanged: (v) => setState(() => _uri = v.first),
                ),
                TextField(
                  controller: _text,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: '输入文字或 https:// 网址',
                  ),
                ),
                const SizedBox(height: 8),
                PillButton(
                  label: '开始写入',
                  primary: true,
                  icon: Icons.edit,
                  onTap: _prepareWrite,
                ),
                if (s.nfcWriteResult.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      s.nfcWriteResult,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              if (_mode == 0) ...[
                const SizedBox(height: 8),
                Text(
                  s.nfcReadResult.isEmpty ? '等待标签…' : s.nfcReadResult,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        PillButton(
          label: _readerStarted ? '重新开始读取' : '开始读取',
          icon: Icons.nfc,
          onTap: _startReader,
        ),
      ],
    );
  }

  Future<void> _prepareWrite() async {
    if (!s.hasNfc || !s.nfcOn) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('此设备不支持 NFC 或 NFC 未开启')));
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('准备写入标签'),
        content: Text(
          '会覆盖所贴标签上的现有 NDEF 内容，需要 ${bytes.length} 字节。不会锁定标签或修改 UID。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('准备好了'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await NativeBridge.call('nfcPrepareWrite', bytes);
      s.nfcWriteResult = '正在等待标签，请贴近并保持不动…';
      s.touch();
    }
  }

  Widget _emulate() {
    final supported = s.hceSupported;
    final last = (s.native['hceLastReadAt'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('文字')),
                  ButtonSegment(value: true, label: Text('网址')),
                ],
                selected: {_uri},
                onSelectionChanged: (v) => setState(() => _uri = v.first),
              ),
              TextField(
                controller: _text,
                maxLines: 3,
                decoration: const InputDecoration(hintText: '模拟标签内容'),
              ),
              const SizedBox(height: 8),
              PillButton(
                label: '保存模拟内容',
                primary: true,
                icon: Icons.save,
                onTap: () async {
                  try {
                    if (_uri) {
                      NdefCodec.uri(_text.text);
                    } else {
                      NdefCodec.text(_text.text);
                    }
                  } catch (e) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(e.toString())));
                    return;
                  }
                  try {
                    await s.nfcConfigure(_text.text, _uri);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('$e')));
                    }
                    return;
                  }
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('模拟内容已保存，下一次贴靠读取生效')),
                    );
                  }
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用手机 NDEF 标签模拟'),
                value: s.nfcEnabled,
                onChanged: !supported || !s.nfcOn
                    ? null
                    : (v) async {
                        Map<String, dynamic> r;
                        try {
                          r = await s.nfcSetEnabled(v);
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text('$e')));
                          }
                          return;
                        }
                        if (v && r['ok'] != true && mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('${r['error'] ?? '无法启用 HCE'}'),
                            ),
                          );
                        }
                        if (mounted) setState(() {});
                      },
              ),
              Text(
                last == 0
                    ? '尚无外部设备读取记录'
                    : '上次被读取：${DateTime.fromMillisecondsSinceEpoch(last)}',
                style: const TextStyle(fontSize: 12, color: Palette.muted),
              ),
              const SizedBox(height: 4),
              const Text(
                '模拟只读 NDEF 文字／网址标签。请保持 NFC 开启、屏幕点亮并解锁，将另一台手机或读卡器靠近感应区。此功能使用普通标签类别，无需更改默认付款应用。',
                style: TextStyle(fontSize: 12, color: Palette.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        row2(
          PillButton(
            label: '打开系统 NFC 设置',
            icon: Icons.settings,
            onTap: () => NativeBridge.call('openNfcSettings'),
          ),
          PillButton(
            label: '刷新状态',
            icon: Icons.refresh,
            onTap: () => s.refreshStatus(),
          ),
        ),
        if (!supported)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '此设备不支持 NFC HCE。',
              style: TextStyle(color: Palette.error),
            ),
          ),
      ],
    );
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
