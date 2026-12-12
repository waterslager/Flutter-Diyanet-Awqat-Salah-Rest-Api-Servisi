import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

/// Dışarıdan kaydırma komutu vermek için (ör. bir kartın üstüne git).
class PanZoomController {
  _PanZoomViewState? _state;

  /// İçerikte [y] noktasını ekranın üstüne getirir (yakınlaştırma 1x iken y = kaydırma miktarı).
  void animateTo(double y, {Duration duration = const Duration(milliseconds: 300), Curve curve = Curves.easeInOut}) =>
      _state?._animateToOffset(y, duration, curve);

  /// [key] ile işaretli widget'ın üstünü ekranın [alignment] (0=üst, 1=alt) oranına getirir.
  void scrollToKey(GlobalKey key, {double alignment = 0}) => _state?._scrollToKey(key, alignment, onlyIfHidden: false);

  /// Widget ekranda görünmüyorsa (ör. klavyenin altında kaldıysa) görünür yere getirir.
  void reveal(GlobalKey key) => _state?._scrollToKey(key, 0.3, onlyIfHidden: true);
}

/// Tek dokunma sistemiyle: tek parmak kaydırma (her yöne, ivmeli), iki parmak yakınlaştırma (1x–4x),
/// ve sayfanın en üstünde aşağı çekerek yenileme.
class PanZoomView extends StatefulWidget {
  final Widget child;
  final EdgeInsets padding;
  final PanZoomController? controller;
  final Future<void> Function()? onRefresh;
  const PanZoomView({super.key, required this.child, this.controller, this.padding = EdgeInsets.zero, this.onRefresh});

  @override
  State<PanZoomView> createState() => _PanZoomViewState();
}

class _PanZoomViewState extends State<PanZoomView> with SingleTickerProviderStateMixin {
  static const double _maxScale = 4.0;
  static const double _pullTrigger = 55.0;

  final GlobalKey _contentKey = GlobalKey();
  late Ticker _ticker;
  bool Function(Duration)? _tickFn;

  double _s = 1.0, _tx = 0.0, _ty = 0.0; // yakınlaştırma ve kaydırma (tx, ty <= 0)
  double _vw = 0.0, _vh = 0.0; // görünür alan
  double _pull = 0.0; // aşağı çekme (yenileme) mesafesi
  bool _refreshing = false;

  // hareket başlangıcı
  double _startScale = 1.0, _startTx = 0.0, _startTy = 0.0;
  Offset _startFocal = Offset.zero;
  bool _unfocused = false, _pullAllowed = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(covariant PanZoomView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?._state = null;
      widget.controller?._state = this;
    }
  }

  @override
  void dispose() {
    widget.controller?._state = null;
    _ticker.dispose();
    super.dispose();
  }

  double get _contentH => _contentKey.currentContext?.size?.height ?? 0.0;

  void _clamp() {
    final minTx = math.min(0.0, _vw - _vw * _s);
    final minTy = math.min(0.0, _vh - _contentH * _s);
    _tx = _tx.clamp(minTx, 0.0).toDouble();
    _ty = _ty.clamp(minTy, 0.0).toDouble();
  }

  // ---------- zamanlayıcı (ivme / kaydırma animasyonları) ----------
  void _onTick(Duration el) {
    final f = _tickFn;
    if (f == null || !mounted) {
      _ticker.stop();
      return;
    }
    if (f(el)) {
      _ticker.stop();
      _tickFn = null;
    }
  }

  void _startTicker(bool Function(Duration) fn) {
    if (_ticker.isActive) _ticker.stop();
    _tickFn = fn;
    _ticker.start();
  }

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
    _tickFn = null;
  }

  // ---------- dışarıdan kaydırma ----------
  void _animateToOffset(double yOff, Duration d, Curve c) {
    final from = _ty;
    final to = -yOff * _s;
    _startTicker((el) {
      final p = d.inMicroseconds == 0 ? 1.0 : (el.inMicroseconds / d.inMicroseconds).clamp(0.0, 1.0).toDouble();
      _ty = from + (to - from) * c.transform(p);
      _clamp();
      setState(() {});
      return p >= 1.0;
    });
  }

  void _scrollToKey(GlobalKey key, double alignment, {required bool onlyIfHidden}) {
    final ctx = key.currentContext;
    final cctx = _contentKey.currentContext;
    if (ctx == null || cctx == null) return;
    final box = ctx.findRenderObject();
    final cbox = cctx.findRenderObject();
    if (box is! RenderBox || cbox is! RenderBox) return;
    final y = box.localToGlobal(Offset.zero, ancestor: cbox).dy; // içerik koordinatı
    final h = box.size.height;
    if (onlyIfHidden) {
      final top = _ty + y * _s;
      final bottom = top + h * _s;
      if (top >= 8 && bottom <= _vh - 8) return;
    }
    _animateToOffset(y - alignment * _vh / _s, const Duration(milliseconds: 250), Curves.easeInOut);
  }

  // ---------- yenileme ----------
  void _animatePullTo(double target) {
    final from = _pull;
    const d = Duration(milliseconds: 200);
    _startTicker((el) {
      final p = (el.inMicroseconds / d.inMicroseconds).clamp(0.0, 1.0).toDouble();
      _pull = from + (target - from) * Curves.easeOut.transform(p);
      setState(() {});
      return p >= 1.0;
    });
  }

  Future<void> _doRefresh() async {
    _refreshing = true;
    _animatePullTo(48.0);
    try {
      await widget.onRefresh!();
    } catch (_) {}
    _refreshing = false;
    if (mounted) _animatePullTo(0.0);
  }

  // ---------- dokunma ----------
  void _onStart(ScaleStartDetails d) {
    _stopTicker();
    _startScale = _s;
    _startTx = _tx;
    _startTy = _ty;
    _startFocal = d.localFocalPoint;
    _unfocused = false;
    _pullAllowed = _s <= 1.001 && _ty >= -0.5 && !_refreshing && widget.onRefresh != null;
  }

  void _onUpdate(ScaleUpdateDetails d) {
    if (!_unfocused) {
      FocusManager.instance.primaryFocus?.unfocus(); // kaydırınca klavye/imleç kapansın
      _unfocused = true;
    }
    final ns = (_startScale * d.scale).clamp(1.0, _maxScale).toDouble();
    // başlangıçta parmakların altındaki içerik noktası, parmaklar hareket ettikçe altında kalır
    final cx = (_startFocal.dx - _startTx) / _startScale;
    final cy = (_startFocal.dy - _startTy) / _startScale;
    final ntx = d.localFocalPoint.dx - cx * ns;
    final nty = d.localFocalPoint.dy - cy * ns;
    _s = ns;
    final minTx = math.min(0.0, _vw - _vw * ns);
    final minTy = math.min(0.0, _vh - _contentH * ns);
    _tx = ntx.clamp(minTx, 0.0).toDouble();
    if (nty > 0 && _pullAllowed && ns <= 1.001) {
      _pull = (nty * 0.5).clamp(0.0, 120.0).toDouble();
      _ty = 0.0;
    } else {
      if (!_refreshing) _pull = 0.0;
      _ty = nty.clamp(minTy, 0.0).toDouble();
    }
    setState(() {});
  }

  void _onEnd(ScaleEndDetails d) {
    if (d.pointerCount > 0) return; // bir parmak kalktı, diğeri devam ediyor
    if (_pull > 0 && !_refreshing) {
      if (_pull >= _pullTrigger && widget.onRefresh != null) {
        _doRefresh();
      } else {
        _animatePullTo(0.0);
      }
      return;
    }
    final v = d.velocity.pixelsPerSecond;
    if (v.distance < 80) return;
    final simX = FrictionSimulation(0.135, _tx, v.dx);
    final simY = FrictionSimulation(0.135, _ty, v.dy);
    _startTicker((el) {
      final t = el.inMicroseconds / 1000000.0;
      final minTx = math.min(0.0, _vw - _vw * _s);
      final minTy = math.min(0.0, _vh - _contentH * _s);
      final ux = simX.x(t), uy = simY.x(t);
      _tx = ux.clamp(minTx, 0.0).toDouble();
      _ty = uy.clamp(minTy, 0.0).toDouble();
      final doneX = simX.isDone(t) || ux != _tx;
      final doneY = simY.isDone(t) || uy != _ty;
      setState(() {});
      return doneX && doneY;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, cons) {
      _vw = cons.maxWidth;
      _vh = cons.maxHeight;
      _clamp(); // klavye açılınca / içerik değişince sınırlar yeniden uygulanır
      final m = Matrix4(_s, 0, 0, 0, 0, _s, 0, 0, 0, 0, 1, 0, _tx, _ty + _pull, 0, 1);
      final showIndicator = _pull > 4 || _refreshing;
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onScaleStart: _onStart,
        onScaleUpdate: _onUpdate,
        onScaleEnd: _onEnd,
        child: ClipRect(
          child: Stack(children: [
            OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: _vw,
              maxWidth: _vw,
              minHeight: 0,
              maxHeight: double.infinity,
              child: Transform(
                transform: m,
                child: KeyedSubtree(
                  key: _contentKey,
                  child: Padding(padding: widget.padding, child: widget.child),
                ),
              ),
            ),
            if (showIndicator)
              Positioned(
                top: _pull * 0.9 - 34,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 30,
                      height: 30,
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(color: Color(0xFF1C2A56), shape: BoxShape.circle),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: const Color(0xFF22C55E),
                        value: _refreshing ? null : (_pull / _pullTrigger).clamp(0.0, 1.0).toDouble(),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}
