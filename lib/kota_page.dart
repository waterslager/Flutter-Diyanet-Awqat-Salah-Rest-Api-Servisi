// Diyanet Kota sayfası (kota.html + kota.css + kota.js karşılığı).
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'main.dart' show PlainText, bg1;
import 'prayer_logic.dart';
import 'zoom_scroll.dart';

const _bg = Color(0xFF0F172A), _card = Color(0xFF1E293B), _line = Color(0xFF334155);
const _text = Color(0xFFE2E8F0), _muted = Color(0xFF94A3B8), _accent = Color(0xFFFBBF24);
const _green = Color(0xFF22C55E), _err = Color(0xFFF87171), _ok = Color(0xFF4ADE80), _blue = Color(0xFF00BFFF);

const _kKey = 'kota.key.v1', _kIl = 'kota.il.v1', _kAppIl = 'kiyamul-leyl.ilpref.v1';
const _defaultState = '539';

class KotaPage extends StatefulWidget {
  final Api api;
  final String? initialIlAd;
  const KotaPage({super.key, required this.api, this.initialIlAd});
  @override
  State<KotaPage> createState() => _KotaPageState();
}

class _KotaPageState extends State<KotaPage> with WidgetsBindingObserver {
  late SharedPreferences prefs;
  bool ready = false, busy = false, keyFormOpen = false, showKey = false, rawOpen = false;
  String ilId = _defaultState;
  String? msg;
  bool msgErr = false;
  Map? report;
  String stamp = '';
  int lastLoadAt = 0, reqId = 0;
  final keyCtl = TextEditingController();
  final zc = PanZoomController();
  final keyFieldKey = GlobalKey();
  final keyFocus = FocusNode();
  String memKey = '';

  String get savedKey => prefs.getString(_kKey) ?? memKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    keyFocus.addListener(() {
      if (keyFocus.hasFocus) {
        Future.delayed(const Duration(milliseconds: 350), () {
          if (mounted && keyFocus.hasFocus) zc.reveal(keyFieldKey);
        });
      }
    });
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keyFocus.dispose();
    keyCtl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && report != null && DateTime.now().millisecondsSinceEpoch - lastLoadAt > 30000) _load();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kIl);
    if (saved != null && RegExp(r'^5\d\d$').hasMatch(saved) && int.parse(saved) >= 500 && int.parse(saved) <= 580) {
      ilId = saved;
    } else {
      final pref = trUpper(prefs.getString(_kAppIl) ?? widget.initialIlAd ?? '');
      final i = ilTr.indexWhere((ad) => trUpper(ad) == pref);
      ilId = i >= 0 ? '${500 + i}' : _defaultState;
    }
    setState(() => ready = true);
    _load();
  }

  void _showMsg(String t, bool err) => setState(() { msg = t; msgErr = err; });

  Future<void> _load() async {
    final my = ++reqId;
    setState(() { busy = true; msg = null; });
    final key = savedKey;
    try {
      final r = await widget.api.kota(ilId, key);
      if (my != reqId) return;
      final body = r.body;
      if (r.status >= 200 && r.status < 300 && body is Map && body['success'] == true && body['sayac'] != null) {
        setState(() {
          report = body;
          keyFormOpen = false;
          rawOpen = false;
          lastLoadAt = DateTime.now().millisecondsSinceEpoch;
          final n = DateTime.now().toUtc().add(const Duration(hours: 3));
          stamp = 'Son güncelleme: ${pad(n.hour)}:${pad(n.minute)}:${pad(n.second)}';
        });
      } else if (r.status >= 200 && r.status < 300) {
        setState(() => report = null);
        _showMsg('Worker’dan beklenmeyen yanıt geldi. Worker’ı güncelle ya da biraz sonra yeniden dene.', true);
      } else {
        _handleError(r.status, (body is Map ? body['message'] : null)?.toString() ?? '', key.isNotEmpty);
      }
    } on TimeoutException {
      if (my != reqId) return;
      setState(() => report = null);
      _showMsg('Bağlantı zaman aşımına uğradı. Birazdan Yenile’ye bas.', true);
    } catch (_) {
      if (my != reqId) return;
      setState(() => report = null);
      _showMsg('Worker’a ulaşılamadı. İnternet bağlantını kontrol et.', true);
    } finally {
      if (my == reqId && mounted) setState(() => busy = false);
    }
  }

  void _handleError(int status, String m, bool hadKey) {
    if (status == 403 && RegExp('anahtar', caseSensitive: false).hasMatch(m)) {
      if (hadKey) { prefs.remove(_kKey); memKey = ''; }
      setState(() { report = null; keyFormOpen = true; keyCtl.clear(); });
      _showMsg(hadKey ? 'Şifre yanlış. Tekrar dene.' : 'Bu sayfa için şifre gerekli.', false);
      return;
    }
    setState(() => report = null);
    if (status == 403) {
      _showMsg('Bu adres Worker’da izinli değil (ALLOWED_ORIGIN).', true);
      return;
    }
    _showMsg(m.isNotEmpty ? m : 'Sunucu hatası ($status).', true);
  }

  String _titleCase(String s) {
    final low = trLower(s);
    return trUpper(low.substring(0, 1)) + low.substring(1);
  }

  Future<void> _pickIl() async {
    final sel = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: _card,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
          child: ListView.builder(
            itemCount: ilTr.length,
            itemBuilder: (_, i) => ListTile(
              dense: true,
              title: Text(_titleCase(ilTr[i]), style: TextStyle(color: '${500 + i}' == ilId ? _accent : _text, fontSize: 16)),
              onTap: () => Navigator.pop(ctx, i),
            ),
          ),
        ),
      ),
    );
    if (sel != null) {
      ilId = '${500 + sel}';
      prefs.setString(_kIl, ilId);
      setState(() {});
      _load();
    }
  }

  // ---- kartlar ----
  Widget _cardBox(List<Widget> kids, {bool line = false}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: line ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6) : const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: kids),
      );

  static const _fam = 'serif';
  static const _famFb = ['Noto Serif', 'Times New Roman'];
  final diyanetKey = GlobalKey();

  TextStyle _t(double size, {Color color = _text, FontWeight? w}) => TextStyle(
      fontFamily: _fam, fontFamilyFallback: _famFb, fontSize: size, color: color, fontWeight: w, height: 1.4, letterSpacing: 0);

  Widget _h3(String t, {double size = 15, double bottom = 8}) =>
      Padding(padding: EdgeInsets.only(bottom: bottom), child: Text(t, style: _t(size, color: _accent, w: FontWeight.w700)));
  TextStyle get _body => _t(16);
  TextStyle get _note => _t(13, color: _muted);

  /// Kartlardaki tek satır kalması gereken satırlar sığmazsa hepsi birlikte küçülür (en az 10px) — kota.js fitLines
  double _fitSize(double avail, List<TextSpan Function(double)> fits) {
    var size = 16.0;
    bool over(double sz) => fits.any((f) {
          final tp = TextPainter(text: f(sz), textDirection: TextDirection.ltr, maxLines: 1)..layout();
          return tp.width > avail + 0.5;
        });
    while (size > 10 && over(size)) {
      size -= 0.5;
    }
    return size;
  }

  String _dagitimEki(int n) {
    const birler = ['', 'er', 'şer', 'er', 'er', 'er', 'şar', 'şer', 'er', 'ar'];
    const onlar = ['', 'ar', 'şer', 'ar', 'ar', 'şer', 'ar', 'er', 'er', 'ar'];
    if (n % 10 != 0) return birler[n % 10];
    return n % 100 != 0 ? onlar[(n % 100) ~/ 10] : (n != 0 ? 'er' : 'ar');
  }

  num? _asNum(dynamic x) => (x == null || x == '' || num.tryParse('$x') == null) ? null : num.parse('$x');

  TextSpan _b(String t, {Color? color}) => TextSpan(text: t, style: TextStyle(fontWeight: FontWeight.w700, color: color));

  Widget _report(Map d, double avail) {
    final fits = <TextSpan Function(double)>[];
    Widget Function(double) row(TextSpan Function(double) f, {bool fit = false}) {
      if (fit) fits.add(f);
      return (sz) => Text.rich(f(sz));
    }

    // ---- Worker sayacı ----
    final il = d['il'] as Map, ilce = d['ilce'] as Map?, s = d['sayac'] as Map;
    final kim = '${il['ad']} (${ilce != null ? '${ilce['ad']} · ${ilce['id']}' : 'henüz vakit istenmedi'})';
    final limit = (_asNum(s['limit']) ?? 0).toInt();
    final wRows = <Widget Function(double)>[
      row((sz) => TextSpan(text: '$kim · Kalan ${s['kalan']} / ${s['limit']}', style: _t(sz, color: _blue, w: FontWeight.w700)), fit: true),
      row((sz) => TextSpan(style: _t(sz), children: [const TextSpan(text: 'Bugün Diyanet’e Gidilen: '), _b('${s['kullanilan']}')])),
    ];
    final hasTotal = s['toplamLimit'] != null && s['toplamLimit'] != 0;

    // ---- Diyanet'in kendi sorgusu ----
    final dq = (d['diyanet'] as Map?) ?? {'ok': false};
    final dRows = <Widget Function(double)>[];
    final v = (dq['veri'] is Map) ? dq['veri'] as Map : {};
    if (dq['ok'] != true) {
      dRows.add(row((sz) => TextSpan(text: 'Alınamadı: ${dq['hata'] ?? 'bilinmeyen hata'}', style: _t(sz))));
    } else if (v['daily'] is List) {
      dRows.add(row((sz) => TextSpan(style: _t(sz), children: [const TextSpan(text: 'Rol: '), _b('${v['role'] ?? '?'}'), const TextSpan(text: ' · Günlük Hak')])));
      for (final dd in (v['daily'] as List).whereType<Map>()) {
        final ad = '${dd['resultName'] ?? dd['controllerName'] ?? '?'}';
        final hak = (_asNum(dd['benefit']) ?? 0).toInt();
        final lines = (dd['lines'] is List && (dd['lines'] as List).isNotEmpty) ? (dd['lines'] as List) : [null];
        for (final l in lines) {
          final used = (_asNum(l is Map ? l['used'] : dd['totalUsed']) ?? 0).toInt();
          final rem = l is Map ? _asNum(l['remainingUse']) : null;
          final left = rem != null ? rem.toInt() : (hak - used < 0 ? 0 : hak - used);
          dRows.add(row(
              (sz) => TextSpan(style: _t(sz), children: [
                    TextSpan(text: l != null ? '$ad ' : ad),
                    if (l is Map) _b('(${l['parameter'] ?? ''})', color: _blue),
                    const TextSpan(text: ': '),
                    _b('Kalan $left / $hak', color: _blue),
                  ]),
              fit: true));
        }
        if ((_asNum(dd['totalExceeded']) ?? 0) > 0) {
          dRows.add(row((sz) => TextSpan(text: 'Aşım sayısı: ${_asNum(dd['totalExceeded'])!.toInt()}', style: _t(sz, color: _err))));
        }
      }
      if ((v['daily'] as List).isEmpty) dRows.add(row((sz) => TextSpan(text: 'Bugün kullanım yok', style: _t(sz))));
    } else {
      dRows.add(row((sz) => TextSpan(text: 'Diyanet yanıt verdi:', style: _t(sz))));
    }

    final size = _fitSize(avail, fits);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _cardBox([
        _h3('Worker Sayacı'),
        for (final r in wRows) r(size),
        Text('Sayaç 00:00’da (Türkiye saatiyle “UTC+3”) sıfırlanır.', style: _note),
        if (hasTotal)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text.rich(TextSpan(style: _t(size), children: [const TextSpan(text: 'Tüm İller Toplamı: '), _b('${s['tumIller']}'), TextSpan(text: ' / ${s['toplamLimit']}')])),
          )
        else
          Text('(her il için $limit’${_dagitimEki(limit)} kota hakkı vardır)', style: _note),
      ]),
      KeyedSubtree(
        key: diyanetKey,
        child: _cardBox([
          _h3('Diyanet’in Kendi Kota Sorgusu'),
          for (final r in dRows) r(size),
          if (dq['ok'] != true) Text('Diyanet bu uç noktayı sunmuyor ya da erişim izni yok olabilir. Yukarıdaki Worker sayacı geçerli.', style: _note),
          if (dq['ok'] == true) _rawToggle(v),
          if (dq['ok'] == true && rawOpen)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText(const JsonEncoder.withIndent('  ').convert(v).replaceAll('-', '-\u200B'),
                  style: const TextStyle(fontSize: 13, height: 1.3, color: _text, fontFamily: 'monospace', letterSpacing: 0)),
            ),
        ]),
      ),
      if (report!['sonHata'] != null) _errorCard(report!['sonHata'] as Map),
    ]);
  }

  Widget _rawToggle(Map v) => Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          onTap: _toggleRaw,
          child: Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: rawOpen ? _err.withOpacity(.5) : _ok.withOpacity(.45)),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(rawOpen ? 'Ham yanıtı gizle ▴' : 'Ham yanıtı göster ▾', style: _t(14, color: rawOpen ? _err : _ok)),
          ),
        ),
      );

  /// Açılınca kartın üstü ekranın üstüne gelir (scrollIntoView block:start), kapanınca en başa döner.
  void _toggleRaw() {
    setState(() => rawOpen = !rawOpen);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (rawOpen) {
        zc.scrollToKey(diyanetKey, alignment: 0);
      } else {
        zc.animateTo(0);
      }
    });
  }

  Widget _errorCard(Map? le) {
    String t = 'Yok';
    if (le != null) {
      final z = DateTime.fromMillisecondsSinceEpoch((_asNum(le['zaman']) ?? 0).toInt(), isUtc: true).add(const Duration(hours: 3));
      t = '${le['mesaj']} (${z.year}-${pad(z.month)}-${pad(z.day)} ${pad(z.hour)}:${pad(z.minute)})';
    }
    return _cardBox([
      Text.rich(TextSpan(style: _t(14).copyWith(height: 1.25), children: [
        TextSpan(text: 'Son Hata  ', style: const TextStyle(color: _accent, fontWeight: FontWeight.w700)),
        TextSpan(text: t),
      ]))
    ], line: true);
  }

  Widget _btn(String t, VoidCallback? on, {bool ghost = false}) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: TextButton(
          onPressed: on,
          style: TextButton.styleFrom(
            backgroundColor: ghost ? Colors.transparent : _green,
            foregroundColor: ghost ? _text : Colors.black,
            disabledForegroundColor: Colors.black54,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: ghost ? const BorderSide(color: _line) : BorderSide.none),
          ),
          child: Text(t, style: _t(16, color: ghost ? _text : Colors.black, w: ghost ? FontWeight.w500 : FontWeight.w600)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(backgroundColor: _bg);
    final mq = MediaQuery.of(context);
    final ilIdx = int.parse(ilId) - 500;
    final pf = (mq.size.width * 0.032).clamp(10.0, 12.0).toDouble();
    return Scaffold(
      backgroundColor: _bg,
      body: PlainText(
        height: 1.4,
        child: Column(children: [
          SizedBox(height: mq.viewPadding.top),
          Expanded(
            child: PanZoomView(
              controller: zc,
              padding: EdgeInsets.fromLTRB(16, 14.5, 16, rawOpen ? mq.size.height * .25 : 0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(bottom: 9.5), child: Text('Diyanet Kota', style: _t(20, w: FontWeight.w700))),
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(12)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('İl', style: _t(13, color: _muted)),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: _pickIl,
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 44),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                alignment: Alignment.centerLeft,
                                decoration: BoxDecoration(color: _bg, border: Border.all(color: _line), borderRadius: BorderRadius.circular(10)),
                                child: Row(children: [
                                  Expanded(child: Text(_titleCase(ilTr[ilIdx]), style: _t(16))),
                                  const Icon(Icons.keyboard_arrow_down, size: 18, color: _text),
                                ]),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _btn('Yenile', busy ? null : _load),
                        ]),
                        const SizedBox(height: 10),
                        Row(children: [_btn('Şifre', () => setState(() { keyFormOpen = !keyFormOpen; keyCtl.clear(); }), ghost: true)]),
                      ]),
                    ),
                    if (keyFormOpen)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(12)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Kota şifresi (KOTA_KEY)', style: _t(13, color: _muted)),
                          const SizedBox(height: 6),
                          KeyedSubtree(key: keyFieldKey, child: TextField(
                            focusNode: keyFocus,
                            controller: keyCtl,
                            obscureText: !showKey,
                            autocorrect: false,
                            enableSuggestions: false,
                            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                            style: _t(16),
                            decoration: InputDecoration(
                              filled: true, fillColor: _bg, isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line)),
                            ),
                          )),
                          Row(children: [
                            Checkbox(value: showKey, onChanged: (v) => setState(() => showKey = v ?? false), activeColor: _green),
                            Text('Şifreyi göster', style: _t(14)),
                          ]),
                          Row(children: [
                            _btn('Kaydet ve göster', () {
                              final v = keyCtl.text.trim();
                              if (v.isEmpty) { _showMsg('Şifre boş olamaz.', true); return; }
                              prefs.setString(_kKey, v);
                              keyCtl.clear();
                              _load();
                            }),
                            const SizedBox(width: 8),
                            if (savedKey.isNotEmpty)
                              _btn('Şifreyi sil', () { prefs.remove(_kKey); memKey = ''; setState(() {}); _showMsg('Şifre bu cihazdan silindi.', false); }, ghost: true),
                          ]),
                        ]),
                      ),
                    if (msg != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: (msgErr ? _err : _accent).withOpacity(msgErr ? .12 : .10),
                          border: Border.all(color: msgErr ? _err : _accent),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(msg!, style: _t(15, color: msgErr ? const Color(0xFFFECACA) : const Color(0xFFFDE68A))),
                      ),
                    if (busy) Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 8), child: Text('Yükleniyor…', style: _t(15, color: _muted))),
                    if (report != null) ...[
                      Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text('Diyanet Kota Durumu', style: _t(18, w: FontWeight.w700))),
                      LayoutBuilder(builder: (ctx, cons) => _report(report!, cons.maxWidth - 28)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
          // alt çubuk: içerik altından solarak çıkar, her zaman ekranın altında durur
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: double.infinity,
              color: _bg,
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (stamp.isNotEmpty) _pill(stamp, null, pf),
                if (stamp.isNotEmpty) const SizedBox(width: 8),
                _pill('← Uygulamaya Dön', () => Navigator.of(context).pop(), pf, back: true),
              ]),
            ),
            Positioned(
              left: 0, right: 0, top: -14, height: 14,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_bg.withOpacity(0), _bg])),
                ),
              ),
            ),
          ]),
          // sistem gezinme çubuğu alanı (HTML sürümündeki gibi lacivert)
          Container(height: mq.viewPadding.bottom, color: bg1),
        ]),
      ),
    );
  }

  Widget _pill(String t, VoidCallback? on, double size, {bool back = false}) => GestureDetector(
        onTap: on,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: back ? Colors.transparent : _card,
            border: Border.all(color: back ? const Color(0xFF3B82F6).withOpacity(.3) : _line),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(t, style: _t(size, color: back ? _blue : _text)),
        ),
      );
}
