import 'package:flutter/material.dart';

/// Dikey kaydırılan sayfa + iki parmakla yakınlaştırma/uzaklaştırma (1x–4x).
/// Yakınlaşınca sayfa yatay da kaydırılabilir. Tarayıcıdaki sayfa yakınlaştırmasına benzer.
class ZoomScroll extends StatefulWidget {
  final Widget child;
  final EdgeInsets padding;
  final ScrollController controller;
  const ZoomScroll({super.key, required this.child, required this.controller, this.padding = EdgeInsets.zero});

  @override
  State<ZoomScroll> createState() => _ZoomScrollState();
}

class _ZoomScrollState extends State<ZoomScroll> {
  static const double _minZoom = 1.0, _maxZoom = 4.0;
  final ScrollController _hCtl = ScrollController();
  final Map<int, Offset> _pts = {};
  double _zoom = 1.0, _startZoom = 1.0, _startDist = 0.0;
  bool _pinching = false;

  @override
  void dispose() {
    _hCtl.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    _pts[e.pointer] = e.localPosition;
    if (_pts.length == 2) {
      final p = _pts.values.toList();
      _startDist = (p[0] - p[1]).distance;
      _startZoom = _zoom;
      if (!_pinching) setState(() => _pinching = true);
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pts.containsKey(e.pointer)) return;
    _pts[e.pointer] = e.localPosition;
    if (_pts.length != 2 || _startDist <= 0) return;
    final p = _pts.values.toList();
    final dist = (p[0] - p[1]).distance;
    final focal = (p[0] + p[1]) / 2;
    final newZoom = (_startZoom * dist / _startDist).clamp(_minZoom, _maxZoom).toDouble();
    if ((newZoom - _zoom).abs() < 0.004) return;
    final ratio = newZoom / _zoom;
    final v = widget.controller, h = _hCtl;
    final vOff = v.hasClients ? v.offset : 0.0;
    final hOff = h.hasClients ? h.offset : 0.0;
    // parmakların altındaki nokta yerinde kalsın
    final newV = (vOff + focal.dy) * ratio - focal.dy;
    final newH = (hOff + focal.dx) * ratio - focal.dx;
    setState(() => _zoom = newZoom);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (v.hasClients) v.jumpTo(newV.clamp(0.0, v.position.maxScrollExtent).toDouble());
      if (h.hasClients) h.jumpTo(newH.clamp(0.0, h.position.maxScrollExtent).toDouble());
    });
  }

  void _up(PointerEvent e) {
    _pts.remove(e.pointer);
    if (_pts.length < 2 && _pinching) setState(() => _pinching = false);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, cons) {
      final w = cons.maxWidth;
      return Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: SingleChildScrollView(
          controller: widget.controller,
          physics: _pinching ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: SingleChildScrollView(
            controller: _hCtl,
            scrollDirection: Axis.horizontal,
            physics: (_pinching || _zoom <= 1.001) ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
            child: SizedBox(
              width: w * _zoom,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topLeft,
                child: SizedBox(width: w, child: Padding(padding: widget.padding, child: widget.child)),
              ),
            ),
          ),
        ),
      );
    });
  }
}
