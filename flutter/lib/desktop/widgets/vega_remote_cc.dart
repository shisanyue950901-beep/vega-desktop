// Vega 新增文件（AGPL-3.0，基于 RustDesk 1.5.3 修改版）：
// 把控制中心（vega_control_center.dart）接到真实远程会话。
// 能复用上游的就复用上游菜单项（Ctrl+Alt+Del、锁屏、重启、截图、隐私黑屏），
// 保证权限判断和对端版本兼容与原工具栏一致。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/desktop/widgets/vega_control_center.dart';
import 'package:get/get.dart';

class VegaRemoteCc extends StatefulWidget {
  final String id;
  final FFI ffi;
  final VoidCallback onMore;
  final ValueChanged<Offset>? onDrag;
  final VoidCallback? onDragEnd;

  const VegaRemoteCc(
      {Key? key,
      required this.id,
      required this.ffi,
      required this.onMore,
      this.onDrag,
      this.onDragEnd})
      : super(key: key);

  @override
  State<VegaRemoteCc> createState() => _VegaRemoteCcState();
}

class _VegaRemoteCcState extends State<VegaRemoteCc> {
  static const _kMinKey = 'vega-cc-minimized';
  Timer? _tick;
  String _quality = '';
  // 走中继时原生 4K 只对本次会话临时降到均衡（不写入保存的画质），每会话一次；
  // 用户手动切换画质后不再干预。按会话记，控制中心重建也不会重复降。
  static final Set<String> _relayCappedSessions = {};
  static final Set<String> _relayCapActive = {};

  FFI get ffi => widget.ffi;
  SessionID get sid => ffi.sessionId;

  static const _qualities = [
    kRemoteImageQualityBest,
    kRemoteImageQualityBalanced,
    kRemoteImageQualityLow,
  ];
  // 三档画质：流畅（低画质高帧率）/ 均衡 / 原生 4K（原分辨率、最佳画质、60 帧，
  // 走硬件编码，不开 4:4:4，因为上游 4:4:4 只支持软件 AV1/VP9）。
  static const _qualityLabel = {
    kRemoteImageQualityBest: '原生 4K',
    kRemoteImageQualityBalanced: '均衡',
    kRemoteImageQualityLow: '流畅',
  };
  static const _qualityFps = {
    kRemoteImageQualityBest: 60,
    kRemoteImageQualityBalanced: 30,
    kRemoteImageQualityLow: 60,
  };

  @override
  void initState() {
    super.initState();
    PrivacyModeState.init(widget.id);
    _loadQuality();
    // 延迟、帧率、开关状态来自会话，1 秒刷新一次足够。
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      _capForRelay();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _loadQuality() async {
    final q = await bind.sessionGetImageQuality(sessionId: sid) ?? '';
    if (mounted) setState(() => _quality = q);
  }

  bool _opt(String key) =>
      bind.sessionGetToggleOptionSync(sessionId: sid, arg: key);

  int _num(String? s) =>
      int.tryParse(RegExp(r'\d+').firstMatch(s ?? '')?.group(0) ?? '') ?? 0;

  // 在上游菜单里按 actionId 找到对应项并执行，没有（无权限/对端不支持）就为 null。
  VoidCallback? _upstream(String actionId) {
    try {
      final items = toolbarControls(context, widget.id, ffi);
      for (final m in items) {
        if (m.actionId == actionId) return m.onPressed;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _toggle(String key, bool value) async {
    switch (key) {
      case 'audio':
        await bind.sessionToggleOption(sessionId: sid, value: 'disable-audio');
        break;
      case 'clipboard':
        await bind.sessionToggleOption(
            sessionId: sid, value: 'disable-clipboard');
        break;
      case 'view_only':
        await bind.sessionToggleOption(
            sessionId: sid, value: kOptionToggleViewOnly);
        ffi.ffiModel.setViewOnly(widget.id, value);
        break;
      case 'privacy':
        final items = toolbarPrivacyMode(
            PrivacyModeState.find(widget.id), context, widget.id, ffi);
        if (items.isNotEmpty) items.first.onChanged?.call(value);
        break;
      case 'recording':
        await ffi.recordingModel.toggle();
        break;
      case 'fit':
        // 关掉即 1:1 原始尺寸；对端屏幕比窗口大时会随鼠标滚动。
        await bind.sessionSetViewStyle(
            sessionId: sid,
            value: value ? kRemoteViewStyleAdaptive : kRemoteViewStyleOriginal);
        await ffi.canvasModel.updateViewStyle();
        break;
    }
    if (mounted) setState(() {});
  }

  void _capForRelay() {
    final key = sid.toString();
    if (ffi.ffiModel.direct != false) return;
    if (_quality != kRemoteImageQualityBest) return;
    if (_relayCappedSessions.contains(key)) return;
    _relayCappedSessions.add(key);
    _relayCapActive.add(key);
    bind.sessionSetImageQualityTransient(
        sessionId: sid, value: kRemoteImageQualityBalanced);
  }

  Future<void> _nextQuality() async {
    _relayCapActive.remove(sid.toString());
    final i = _qualities.indexOf(_quality);
    final next = _qualities[(i + 1) % _qualities.length];
    await bind.sessionSetImageQuality(sessionId: sid, value: next);
    await bind.sessionSetCustomFps(sessionId: sid, fps: _qualityFps[next]!);
    if (mounted) setState(() => _quality = next);
  }

  // 原生 4K 需要直连；走中继时带宽不够，画质会被自动压低，直接写明。
  String _qualityText(bool direct) {
    final label = _qualityLabel[_quality] ?? '自定义';
    if (_quality == kRemoteImageQualityBest &&
        _relayCapActive.contains(sid.toString())) {
      return '均衡 · 中继自动';
    }
    if (_quality == kRemoteImageQualityBest && !direct) {
      return '4K · 中继受限';
    }
    return label;
  }

  void _nextDisplay() {
    final pi = ffi.ffiModel.pi;
    final n = pi.displays.length;
    if (n <= 1) return;
    final cur = pi.currentDisplay == kAllDisplayValue ? 0 : pi.currentDisplay;
    openMonitorInTheSameTab((cur + 1) % n, ffi, pi);
    setState(() {});
  }

  // 远程开机：让当前连着的这台电脑（代理）给同一局域网里的目标设备发开机信号。
  // 代理按自己记录的局域网设备 MAC 发送，结果由对端回传后弹窗显示。
  Future<void> _wake() async {
    List<Map<String, dynamic>> peers = [];
    try {
      final raw = await bind.mainLoadRecentPeersForAb(filter: '');
      if (raw.isNotEmpty) {
        peers = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) => (e['id'] ?? '') != widget.id)
            .toList();
      }
    } catch (_) {}
    final ctrl = TextEditingController();
    // 与上游自定义 ID 规则一致：允许 Unicode 字母数字，只排除空白与过长输入，最终由对端校验。
    final valid = RegExp(r'^[^\s]{1,64}$');
    ffi.dialogManager.show((setState, close, context) {
      void send(String id) {
        id = id.replaceAll(' ', '').trim();
        if (!valid.hasMatch(id)) return;
        bind.sessionVegaWake(sessionId: sid, targetId: id);
        close();
        showToast('已发出请求，等待这台电脑回复');
      }

      String label(Map<String, dynamic> p) {
        final a = (p['alias'] ?? '').toString();
        final h = (p['hostname'] ?? '').toString();
        return a.isNotEmpty ? a : (h.isNotEmpty ? h : p['id'].toString());
      }

      return CustomAlertDialog(
        title: const Text('远程开机'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '由当前连接的电脑代发开机信号。目标电脑需要和它在同一局域网、插网线，并在 BIOS 里打开网络唤醒。',
                style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                    labelText: '目标设备 ID', isDense: true),
                onSubmitted: send,
              ),
              if (peers.isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView(
                    shrinkWrap: true,
                    children: peers
                        .map((p) => ListTile(
                              dense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              leading: const Icon(
                                  Icons.desktop_windows_outlined,
                                  size: 18),
                              title: Text(label(p),
                                  overflow: TextOverflow.ellipsis),
                              subtitle: Text(p['id'].toString()),
                              onTap: () => send(p['id'].toString()),
                            ))
                        .toList(),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          dialogButton('取消', onPressed: close, isOutline: true),
          dialogButton('发送', onPressed: () => send(ctrl.text)),
        ],
        onSubmit: () => send(ctrl.text),
        onCancel: close,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final model = ffi.ffiModel;
    final pi = model.pi;
    final q = ffi.qualityMonitorModel.data;
    final n = pi.displays.length;
    final cur = pi.currentDisplay == kAllDisplayValue
        ? '全部'
        : '${pi.currentDisplay + 1}';
    final state = VegaCcState(
      peerName: pi.hostname.isNotEmpty ? pi.hostname : widget.id,
      direct: model.direct == true,
      latencyMs: _num(q.delay),
      fps: _num(q.fps),
      quality: _qualityText(model.direct == true),
      display: n > 1 ? '显示器 $cur / $n' : '显示器 1',
      audio: !_opt('disable-audio'),
      clipboard: !_opt('disable-clipboard'),
      viewOnly: model.viewOnly,
      privacy: PrivacyModeState.find(widget.id).value.isNotEmpty,
      recording: ffi.recordingModel.start,
      fit: ffi.canvasModel.viewStyle.style != kRemoteViewStyleOriginal,
    );
    return VegaControlCenter(
      state: state,
      // 不再自动隐藏；是否收起成小圆点由用户决定，记在本机设置里。
      initiallyMinimized: bind.mainGetLocalOption(key: _kMinKey) == 'Y',
      onMinimizedChanged: (v) =>
          bind.mainSetLocalOption(key: _kMinKey, value: v ? 'Y' : 'N'),
      onDrag: widget.onDrag,
      onDragEnd: widget.onDragEnd,
      actions: VegaCcActions(
        onQuality: _nextQuality,
        onDisplay: n > 1 ? _nextDisplay : null,
        onFiles: () => connect(context, widget.id, isFileTransfer: true),
        onToggle: (k, v) => _toggle(k, v),
        onCtrlAltDel: _upstream(kShortcutActionSendCtrlAltDel),
        onLock: _upstream(kShortcutActionInsertLock),
        onRestart: _upstream(kShortcutActionRestartRemote),
        onScreenshot: _upstream(kShortcutActionScreenshot),
        onDisconnect: () => closeConnection(id: widget.id),
        // Web 端没有实现，旧版代理也不会回复，入口只给原生桌面端。
        onWake: isWeb ? null : _wake,
        onMore: widget.onMore,
      ),
    );
  }
}

/// 设置里可以彻底关掉灵动岛，远程窗口改用原版工具栏（下次连接生效）。
const kVegaCcOffKey = 'vega-cc-off';
bool vegaCcEnabled() => bind.mainGetLocalOption(key: kVegaCcOffKey) != 'Y';

/// 让灵动岛可以拖到远程窗口里任意位置，位置按比例记在本机设置里。
class VegaCcPositioner extends StatefulWidget {
  final Widget Function(ValueChanged<Offset> onDrag, VoidCallback onDragEnd)
      builder;

  const VegaCcPositioner({Key? key, required this.builder}) : super(key: key);

  @override
  State<VegaCcPositioner> createState() => _VegaCcPositionerState();
}

class _VegaCcPositionerState extends State<VegaCcPositioner> {
  static const _kPosKey = 'vega-cc-pos';
  static const _pad = EdgeInsets.fromLTRB(8, 6, 8, 8);
  final _childKey = GlobalKey();
  Size _area = Size.zero;
  // Alignment 坐标：x、y 都在 -1..1，默认顶部居中。
  late Offset _pos = _load();

  Offset _load() {
    final parts = bind.mainGetLocalOption(key: _kPosKey).split(',');
    if (parts.length == 2) {
      final x = double.tryParse(parts[0]);
      final y = double.tryParse(parts[1]);
      if (x != null && y != null && x.isFinite && y.isFinite) {
        return Offset(x.clamp(-1.0, 1.0).toDouble(), y.clamp(-1.0, 1.0).toDouble());
      }
    }
    return const Offset(0, -1);
  }

  void _onDrag(Offset d) {
    final child = _childKey.currentContext?.size ?? Size.zero;
    final freeW = _area.width - _pad.horizontal - child.width;
    final freeH = _area.height - _pad.vertical - child.height;
    setState(() {
      _pos = Offset(
        freeW > 0 ? (_pos.dx + d.dx * 2 / freeW).clamp(-1.0, 1.0).toDouble() : _pos.dx,
        freeH > 0 ? (_pos.dy + d.dy * 2 / freeH).clamp(-1.0, 1.0).toDouble() : _pos.dy,
      );
    });
  }

  void _onDragEnd() {
    bind.mainSetLocalOption(
        key: _kPosKey,
        value:
            '${_pos.dx.toStringAsFixed(4)},${_pos.dy.toStringAsFixed(4)}');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      _area = Size(c.maxWidth, c.maxHeight);
      return Padding(
        padding: _pad,
        child: Align(
          alignment: Alignment(_pos.dx, _pos.dy),
          child: KeyedSubtree(
              key: _childKey, child: widget.builder(_onDrag, _onDragEnd)),
        ),
      );
    });
  }
}
