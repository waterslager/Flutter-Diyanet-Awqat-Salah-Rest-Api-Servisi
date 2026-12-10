// Diyanet Kota sayfası (kota.html + kota.css + kota.js karşılığı).
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'prayer_logic.dart';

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
  final scroll = ScrollController();
  String memKey = '';

  String get savedKey => prefs.getString(_kKey) ?? memKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keyCtl.dispose();
    scroll.dispose();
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

  Widget _h3(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: const TextStyle(fontSize: 15, color: _accent, fontWeight: FontWeight.w700)));
  TextStyle get _body => const TextStyle(fontSize: 15, color: _text, height: 1.3);
  TextStyle get _note => const TextStyle(fontSize: 13, color: _muted, height: 1.3);

  String _dagitimEki(int n) {
    const birler = ['', 'er', 'şer', 'er', 'er', 'er', 'şar', 'şer', 'er', 'ar'];
    const onlar = ['', 'ar', 'şer', 'ar', 'ar', 'şer', 'ar', 'er', 'er', 'ar'];
    if (n % 10 != 0) return birler[n % 10];
    return n % 100 != 0 ? onlar[(n % 100) ~/ 10] : (n != 0 ? 'er' : 'ar');
  }

  num? _asNum(dynamic x) => (x == null || x == '' || num.tryParse('$x') == null) ? null : num.parse('$x');

  Widget _workerCard(Map d) {
    final il = d['il'] as Map, ilce = d['ilce'] as Map?, s = d['sayac'] as Map;
    final kim = '${il['ad']} (${ilce != null ? '${ilce['ad']} · ${ilce['id']}' : 'henüz vakit istenmedi'})';
    final limit = (_asNum(s['limit']) ?? 0).toInt();
    return _cardBox([
      _h3('Worker Sayacı'),
      Text('$kim · Kalan ${s['kalan']} / ${s['limit']}', style: _body.copyWith(color: _blue, fontWeight: FontWeight.w700)),
      Text.rich(TextSpan(style: _body, children: [const TextSpan(text: 'Bugün Diyanet’e Gidilen: '), TextSpan(text: '${s['kullanilan']}', style: const TextStyle(fontWeight: FontWeight.w700))])),
      Text('Sayaç 00:00’da (Türkiye saatiyle “UTC+3”) sıfırlanır.', style: _note),
      if (s['toplamLimit'] != null && s['toplamLimit'] != 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text.rich(TextSpan(style: _body, children: [
            const TextSpan(text: 'Tüm İller Toplamı: '),
            TextSpan(text: '${s['tumIller']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: ' / ${s['toplamLimit']}'),
          ])),
        )
      else
        Text('(her il için $limit’${_dagitimEki(limit)} kota hakkı vardır)', style: _note),
    ]);
  }

  Widget _diyanetCard(Map dq) {
    final kids = <Widget>[_h3('Diyanet’in Kendi Kota Sorgusu')];
    if (dq['ok'] != true) {
      kids.addAll([
        Text('Alınamadı: ${dq['hata'] ?? 'bilinmeyen hata'}', style: _body),
        Text('Diyanet bu uç noktayı sunmuyor ya da erişim izni yok olabilir. Yukarıdaki Worker sayacı geçerli.', style: _note),
      ]);
      return _cardBox(kids);
    }
    final v = (dq['veri'] is Map) ? dq['veri'] as Map : {};
    if (v['daily'] is List) {
      kids.add(Text.rich(TextSpan(style: _body, children: [const TextSpan(text: 'Rol: '), TextSpan(text: '${v['role'] ?? '?'}', style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' · Günlük Hak')])));
      for (final d in (v['daily'] as List).whereType<Map>()) {
        final ad = '${d['resultName'] ?? d['controllerName'] ?? '?'}';
        final hak = (_asNum(d['benefit']) ?? 0).toInt();
        final lines = (d['lines'] is List && (d['lines'] as List).isNotEmpty) ? (d['lines'] as List) : [null];
        for (final l in lines) {
          final used = (_asNum(l is Map ? l['used'] : d['totalUsed']) ?? 0).toInt();
          final rem = l is Map ? _asNum(l['remainingUse']) : null;
          final left = rem != null ? rem.toInt() : (hak - used < 0 ? 0 : hak - used);
          kids.add(Text.rich(TextSpan(style: _body, children: [
            TextSpan(text: l != null ? '$ad ' : ad),
            if (l is Map) TextSpan(text: '(${l['parameter'] ?? ''})', style: const TextStyle(color: _blue, fontWeight: FontWeight.w700, fontSize: 13)),
            const TextSpan(text: ': '),
            TextSpan(text: 'Kalan $left / $hak', style: const TextStyle(color: _blue, fontWeight: FontWeight.w700)),
          ])));
        }
        if ((_asNum(d['totalExceeded']) ?? 0) > 0) kids.add(Text('Aşım sayısı: ${_asNum(d['totalExceeded'])!.toInt()}', style: _body.copyWith(color: _err)));
      }
      if ((v['daily'] as List).isEmpty) kids.add(Text('Bugün kullanım yok', style: _body));
    } else {
      kids.add(Text('Diyanet yanıt verdi:', style: _body));
    }
    kids.add(Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap: () {
          setState(() => rawOpen = !rawOpen);
          if (rawOpen) {
            Future.delayed(const Duration(milliseconds: 100), () {
              if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
            });
          }
        },
        child: Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: rawOpen ? _err.withOpacity(.5) : _ok.withOpacity(.45)),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(rawOpen ? 'Ham yanıtı gizle ▴' : 'Ham yanıtı göster ▾', style: TextStyle(fontSize: 14, color: rawOpen ? _err : _ok)),
        ),
      ),
    ));
    if (rawOpen) {
      kids.add(Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText(const JsonEncoder.withIndent('  ').convert(v), style: const TextStyle(fontSize: 13, height: 1.3, color: _text, fontFamily: 'monospace'))));
    }
    return _cardBox(kids);
  }

  Widget _errorCard(Map? le) {
    String t = 'Yok';
    if (le != null) {
      final z = DateTime.fromMillisecondsSinceEpoch((_asNum(le['zaman']) ?? 0).toInt(), isUtc: true).add(const Duration(hours: 3));
      t = '${le['mesaj']} (${z.year}-${pad(z.month)}-${pad(z.day)} ${pad(z.hour)}:${pad(z.minute)})';
    }
    return _cardBox([Text.rich(TextSpan(children: [TextSpan(text: 'Son Hata  ', style: const TextStyle(color: _accent, fontSize: 14, fontWeight: FontWeight.w700)), TextSpan(text: t, style: const TextStyle(fontSize: 14, color: _text))]))], line: true);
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
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: ghost ? const BorderSide(color: _line) : BorderSide.none),
          ),
          child: Text(t, style: TextStyle(fontWeight: ghost ? FontWeight.w500 : FontWeight.w600, fontSize: 16)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(backgroundColor: _bg);
    final ilIdx = int.parse(ilId) - 500;
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: SingleChildScrollView(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(16, 16, 16, rawOpen ? MediaQuery.of(context).size.height * .25 : 0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Diyanet Kota', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _text))),
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(12)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('İl', style: TextStyle(fontSize: 13, color: _muted)),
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
                                child: Row(children: [Expanded(child: Text(_titleCase(ilTr[ilIdx]), style: const TextStyle(fontSize: 16, color: _text))), const Icon(Icons.keyboard_arrow_down, size: 18, color: _text)]),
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
                          const Text('Kota şifresi (KOTA_KEY)', style: TextStyle(fontSize: 13, color: _muted)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: keyCtl,
                            obscureText: !showKey,
                            autocorrect: false,
                            enableSuggestions: false,
                            style: const TextStyle(fontSize: 16, color: _text),
                            decoration: InputDecoration(
                              filled: true, fillColor: _bg, isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line)),
                            ),
                          ),
                          Row(children: [
                            Checkbox(value: showKey, onChanged: (v) => setState(() => showKey = v ?? false), activeColor: _green),
                            const Text('Şifreyi göster', style: TextStyle(fontSize: 14, color: _text)),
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
                        child: Text(msg!, style: TextStyle(fontSize: 15, color: msgErr ? const Color(0xFFFECACA) : const Color(0xFFFDE68A))),
                      ),
                    if (busy) const Padding(padding: EdgeInsets.fromLTRB(2, 8, 2, 8), child: Text('Yükleniyor…', style: TextStyle(fontSize: 15, color: _muted))),
                    if (report != null) ...[
                      const Padding(padding: EdgeInsets.only(top: 16, bottom: 6), child: Text('Diyanet Kota Durumu', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _text))),
                      _workerCard(report!),
                      _diyanetCard((report!['diyanet'] as Map?) ?? {'ok': false}),
                      if (report!['sonHata'] != null) _errorCard(report!['sonHata'] as Map),
                    ],
                  ]),
                ),
              ),
            ),
          ),
          // alt sabit çubuk
          Container(
            color: _bg,
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (stamp.isNotEmpty) _pill(stamp, null),
              if (stamp.isNotEmpty) const SizedBox(width: 8),
              _pill('← Uygulamaya Dön', () => Navigator.of(context).pop(), back: true),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _pill(String t, VoidCallback? on, {bool back = false}) => GestureDetector(
        onTap: on,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: back ? Colors.transparent : _card,
            border: Border.all(color: back ? const Color(0xFF3B82F6).withOpacity(.3) : _line),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(t, style: TextStyle(fontSize: 12, color: back ? _blue : _text)),
        ),
      );
}
