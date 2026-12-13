// Kıyâmü'l-Leyl — ana ekran (index.html + style.css + app.js birebir karşılığı).
import 'dart:async';
import 'dart:convert';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'kota_page.dart';
import 'main.dart' show bg1, bg2, bg3, bg4, PlainText;
import 'prayer_logic.dart';

// ---- renkler (style.css :root) ----
const cText = Colors.white;
const cDark = Colors.black;
const cMuted = Color(0xFFA5B4FC);
const cGreen = Color(0xFF00FF88);
const cGreenBar = Color(0xFF22C55E);
const cMutedBlue = Color(0xFF94A3C4);
const cBlue = Color(0xFF00BFFF);
const cBlueSoft = Color(0xFF60A5FA);
const cOrange = Color(0xFFFF7A00);
const cRed = Color(0xFFEF4444);
const cRedStrong = Color(0xFFE11D1D);
const cYellow = Color(0xFFFBD95E);
const cPrayerBg = Color(0xFF16224A);
const cRedBright = Color(0xFFFF4444);
const cSky = Color(0xFF64B5F6);
const cMutedLight = Color(0xFFA8B8D8);
const cSrcHl = Color(0xFFFDE047);
const cSub = Color(0xFFA6B9D9);
const cOrange2 = Color(0xFFF97316);
const mm1 = 3.78; // 1mm (CSS)

const _tab = [FontFeature.tabularFigures()];

TextStyle ts(double size,
        {Color color = cText, FontWeight w = FontWeight.w400, double? ls, double? h, List<Shadow>? shadows, bool tab = false}) =>
    TextStyle(
        fontSize: size, color: color, fontWeight: w, letterSpacing: ls, height: h, shadows: shadows,
        fontFeatures: tab ? _tab : null);

List<Shadow> glow(Color c, double a, double blur, [double? a2, double? blur2]) => [
      Shadow(color: c.withOpacity(a), blurRadius: blur),
      if (a2 != null) Shadow(color: c.withOpacity(a2), blurRadius: blur2!),
    ];

const kSrcKey = 'kiyamul-leyl.location.v1';
const kOffGunes = 'kiyamul-leyl.sabahOffset.gunes.v2';
const kOffImsak = 'kiyamul-leyl.sabahOffset.imsak.v2';
const kLegacyOff = 'kiyamul-leyl.sabahOffset.v1';
const kCamideMode = 'kiyamul-leyl.camideMode.v1';
const kIlPref = 'kiyamul-leyl.ilpref.v1';

class IlItem {
  final String id, ad;
  const IlItem(this.id, this.ad);
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final api = Api();
  late SharedPreferences prefs;
  bool ready = false;

  // durum
  String source = 'diyanet';
  AppLocation? location;
  List<PrayerDay>? times;
  String? timesIlceId, timesSource;
  bool loading = false;
  String statusMsg = '';
  bool statusErr = false;
  String? dataMode; // live | cache | last
  int? dataAt;
  String camideMode = 'gunes';
  List<IlItem> iller = [];
  bool illerLoaded = true;
  String? lastIlAd;
  ProxyMeta? proxyMeta;
  bool forceLiveNext = false; // app.js: yalnızca sayfa yenilenince (çekip yenileme) canlı; normal açılışta Worker önbelleği kullanılır
  int requestId = 0, sourceToken = 0, ilChangeToken = 0, retryCount = 0;
  bool retryPending = false;
  int? lastRenderedImsak;
  Timer? ticker;
  DateTime lastResume = DateTime.fromMillisecondsSinceEpoch(0);

  final offsetCtl = TextEditingController();
  final offsetFocus = FocusNode();
  late AnimationController shimmer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
    offsetFocus.addListener(() {
      if (!offsetFocus.hasFocus) _onOffsetChanged(finalize: true);
    });
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker?.cancel();
    shimmer.dispose();
    offsetCtl.dispose();
    offsetFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _resumeRefresh();
      if (times != null && ticker == null) _startCountdown();
    } else if (s == AppLifecycleState.paused) {
      _stopCountdown();
    }
  }

  // ---------------- başlangıç ----------------
  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    _migrateLegacy();
    camideMode = prefs.getString(kCamideMode) == 'imsak' ? 'imsak' : 'gunes';
    _loadOffsetForMode();
    setState(() => ready = true);
    await _activateSource('diyanet', initial: true);
  }

  void _migrateLegacy() {
    final eski = prefs.getString(kLegacyOff);
    if (eski == null) return;
    final n = int.tryParse(eski);
    if (n != null && n > 0 && prefs.getString(kOffGunes) == null) {
      prefs.setString(kOffGunes, '${(n - camideMin) < sabahOffsetMin ? sabahOffsetMin : n - camideMin}');
    }
    prefs.remove(kLegacyOff);
  }

  String get _offKey => camideMode == 'imsak' ? kOffImsak : kOffGunes;

  void _loadOffsetForMode() {
    offsetCtl.text = prefs.getString(_offKey) ?? '';
    if (_clampOffset(final_: true)) prefs.setString(_offKey, offsetCtl.text);
  }

  // ---------------- süre kutusu ----------------
  Period? get _period => times == null ? null : findActivePeriod(times!);

  double get _offsetMax {
    if (camideMode == 'imsak') return imsakModuOffsetMax.toDouble();
    final m = offsetDayMax(_period);
    return m == null ? double.infinity : m.toDouble();
  }

  String get _offsetLimitText => camideMode == 'imsak'
      ? 'En fazla $imsakModuOffsetMax dk girilebilir.'
      : 'Bugün için en fazla ${offsetDayMax(_period)} dk girilebilir (imsak vaktine kadar).';

  int? get _sabahOffset {
    final v = int.tryParse(offsetCtl.text);
    if (v == null || v <= 0) return null;
    final max = _offsetMax;
    return v.clamp(sabahOffsetMin, max.isFinite ? max.toInt() : 1 << 30).toInt();
  }

  bool _clampOffset({bool final_ = false}) {
    final v = int.tryParse(offsetCtl.text);
    if (v == null) return false;
    final max = _offsetMax;
    var c = v;
    if (v > max) {
      c = max.toInt();
    } else if (final_ && v < sabahOffsetMin) {
      c = sabahOffsetMin;
    }
    if (c == v) return false;
    offsetCtl.text = '$c';
    offsetCtl.selection = TextSelection.collapsed(offset: offsetCtl.text.length);
    return true;
  }

  void _onOffsetChanged({bool finalize = false}) {
    if (_clampOffset(final_: finalize) && _offsetMax.isFinite && statusMsg.trim().isEmpty) {
      final msg = _offsetLimitText;
      _setStatus(msg, false);
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted && statusMsg == msg) _setStatus('');
      });
    }
    prefs.setString(_offKey, offsetCtl.text);
    setState(() {});
  }

  void _applyOffsetLimit() {
    if (_offsetMax.isFinite && !offsetFocus.hasFocus) {
      final v = int.tryParse(offsetCtl.text);
      if (v != null && v > _offsetMax) {
        offsetCtl.text = '${_offsetMax.toInt()}';
        prefs.setString(_offKey, offsetCtl.text);
      }
    }
  }

  void _setCamideMode(String m) {
    camideMode = m == 'imsak' ? 'imsak' : 'gunes';
    prefs.setString(kCamideMode, camideMode);
    _loadOffsetForMode();
    setState(() {});
  }

  // ---------------- durum satırı ----------------
  void _setStatus(String msg, [bool err = false]) {
    if (!mounted) return;
    setState(() {
      statusMsg = msg;
      statusErr = err;
    });
  }

  void _setDataMode(String? mode, [int? ts]) {
    dataMode = mode;
    if (mode != null && mode != 'last') dataAt = ts ?? DateTime.now().millisecondsSinceEpoch;
    if (mode != null) dataStamp = ts ?? DateTime.now().millisecondsSinceEpoch;
  }

  int? dataStamp;

  String get _badgeText {
    final d = DateTime.fromMillisecondsSinceEpoch(dataStamp ?? 0, isUtc: true).add(const Duration(hours: 3));
    final time = '${pad(d.hour)}:${pad(d.minute)}';
    final day = '${d.day} ${trMonths[d.month - 1].substring(0, 3)}';
    return dataMode == 'live'
        ? 'Canlı veri · $time itibarıyla'
        : '${dataMode == 'last' ? 'Son veri · ' : 'Kayıtlı veri · '}$day $time itibarıyla';
  }

  // ---------------- il listesi / kaynak ----------------
  Future<bool> _populateIller() async {
    final mySrc = source;
    if (mySrc != 'imsakiyem') {
      iller = staticIller.map((i) => IlItem(i.id, i.ad)).toList();
      return true;
    }
    try {
      final list = await api.getIller();
      if (mySrc != source) return true;
      iller = list.map((m) => IlItem(m['id']!, m['ad']!)).toList();
      return true;
    } catch (e) {
      if (mySrc != source) return true;
      iller = [];
      if (location == null) _setStatus('İl listesi alınamadı: ${e is AppException ? e.message : 'Bağlantı hatası'}', true);
      return false;
    }
  }

  AppLocation? _loadSaved() {
    try {
      return AppLocation.fromJson(jsonDecode(prefs.getString(kSrcKey) ?? 'null'));
    } catch (_) {
      return null;
    }
  }

  void _rememberIl(String ilAd) {
    if (ilAd.isEmpty) return;
    lastIlAd = ilAd;
    prefs.setString(kIlPref, ilAd);
  }

  Future<void> _activateSource(String newSrc, {bool initial = false}) async {
    final myToken = ++sourceToken;
    if (initial && lastIlAd == null) lastIlAd = prefs.getString(kIlPref);
    if (initial && lastIlAd == null) {
      final sv = _loadSaved();
      if (sv != null && sv.ilAd.isNotEmpty) lastIlAd = sv.ilAd;
    }
    final prevIlAd = location?.ilAd ?? lastIlAd;
    source = newSrc;
    requestId++;
    ilChangeToken++;
    if (!initial) {
      location = null;
      _resetTimes();
      _setStatus('');
    }
    setState(() {});

    final listFuture = _populateIller();
    AppLocation? loc;
    if (newSrc == 'imsakiyem') {
      final saved = _loadSaved();
      final savedOk = saved != null && saved.ilId.isNotEmpty && saved.ilceId.isNotEmpty;
      if (savedOk && (prevIlAd == null || sameIl(prevIlAd, saved.ilAd))) {
        loc = saved;
      } else if (prevIlAd != null) {
        final ok = await listFuture;
        if (myToken != sourceToken) return;
        final opt = ok ? iller.where((o) => sameIl(o.ad, prevIlAd)).cast<IlItem?>().firstWhere((_) => true, orElse: () => null) : null;
        if (opt != null) {
          await _selectIl(opt.id, opt.ad);
          return;
        }
        loc = savedOk ? saved : null;
      } else if (savedOk) {
        loc = saved;
      }
    } else if (prevIlAd != null) {
      final il = staticIller.where((x) => sameIl(x.ad, prevIlAd)).cast<Il?>().firstWhere((_) => true, orElse: () => null);
      if (il != null) {
        await _selectIl(il.id, il.ad);
        return;
      }
    }

    if (loc == null) {
      location = null;
      _setStatus(initial ? 'İl seçerek başlayın. Bu seçim hatırlanacaktır.' : 'Bu kaynak için il seçin.');
      listFuture.then((ok) {
        if (myToken == sourceToken) illerLoaded = ok;
      });
      return;
    }

    location = loc;
    _rememberIl(loc.ilAd);
    setState(() {});
    listFuture.then((ok) {
      if (myToken != sourceToken) return;
      illerLoaded = ok;
      if (!ok || location == null) return;
      if (!iller.any((o) => o.id == location!.ilId)) {
        requestId++;
        location = null;
        _resetTimes();
        _setStatus('Kayıtlı şehriniz artık bulunamadı, lütfen tekrar seçin.', true);
      } else {
        setState(() {});
      }
    });
    await _loadAndRender();
  }

  Future<void> _selectIl(String ilId, String ilAd) async {
    final myToken = ++ilChangeToken;
    final mySource = source;
    _rememberIl(ilAd);
    _setStatus('Vakit verisi alınıyor…');
    try {
      AppLocation loc;
      var exact = true;
      if (mySource == 'aladhan' || mySource == 'diyanet' || mySource == 'diyanetlive') {
        final il = staticIller.where((x) => x.id == ilId).cast<Il?>().firstWhere((_) => true, orElse: () => null);
        loc = AppLocation(ilId: ilId, ilAd: ilAd, ilceId: ilId, ilEn: il?.en ?? trToEn(ilAd));
      } else {
        final ilce = mySource == 'emushaf' ? await api.getIlMerkezEmushaf(ilId, ilAd) : await api.getIlAdindakiIlce(ilId, ilAd);
        if (myToken != ilChangeToken || mySource != source) return;
        if (ilce == null) {
          location = null;
          _resetTimes();
          _setStatus('Bu il için veri bulunamadı.', true);
          return;
        }
        exact = ilce.exact;
        loc = AppLocation(ilId: ilId, ilAd: ilAd, ilceId: ilce.id, ilceAd: ilce.ad);
      }
      if (myToken != ilChangeToken || mySource != source) return;
      location = loc;
      if (mySource == 'imsakiyem') prefs.setString(kSrcKey, jsonEncode(loc.toJson()));
      retryCount = 0;
      setState(() {});
      await _loadAndRender();
      if (myToken == ilChangeToken && !exact) {
        _setStatus(
            '"${toTitle(ilAd)}" için merkez ilçe otomatik seçilemedi, "${loc.ilceAd}" ilçesinin vakitleri gösteriliyor. '
            'Farklı bir ilçe istiyorsanız il listesinden tekrar seçim yapın.');
      }
    } catch (err) {
      if (myToken != ilChangeToken) return;
      _setStatus('Vakit verisi alınamadı: ${err is AppException ? err.message : err}', true);
    }
  }

  // ---------------- veri yükleme ----------------
  Future<void> _loadAndRender([bool forceLive = false]) async {
    if (location == null) {
      _setStatus('Lütfen il seçin.');
      return;
    }
    if (location!.ilceId.isEmpty) {
      _setStatus('Vakit verisi hazırlanıyor…');
      return;
    }
    final myId = ++requestId;
    final mySource = source;
    final myLoc = location!;

    final haveShown = times != null && timesIlceId == myLoc.ilceId && timesSource == mySource;
    if (!haveShown) setState(() => loading = true);
    _setStatus(haveShown ? 'Güncel vakitler alınıyor…' : 'Vakitler çekiliyor…');

    try {
      final list = await api.getVakitler(mySource, myLoc, false);
      if (myId != requestId) return;
      times = list;
      timesIlceId = myLoc.ilceId;
      timesSource = mySource;
      final period = findActivePeriod(list);
      if (period == null) throw AppException('Bugün için veri bulunamadı.');
      proxyMeta = api.proxyMeta;
      final ok = calcDerived(period, camideMode, null) != null;
      if (ok) {
        lastRenderedImsak = period.imsakDay.date.millisecondsSinceEpoch;
        loading = false;
        _applyOffsetLimit();
        _setStatus('');
        _startCountdown();
        final pm = (mySource == 'diyanet' || mySource == 'diyanetlive') ? proxyMeta : null;
        if (pm != null && pm.src.isNotEmpty && pm.src != 'live' && pm.at != 0) {
          _setDataMode('cache', pm.at);
          if (pm.src == 'stale' || pm.src == 'limit') {
            _setStatus(
                (pm.src == 'limit'
                        ? "Günlük canlı veri sınırına ulaşıldı: Worker'daki son kayıt gösteriliyor."
                        : "Diyanet'ten taze veri alınamadı: Worker'daki son kayıt gösteriliyor.") +
                    (pm.err.isNotEmpty ? ' (${pm.err})' : ''),
                true);
          }
        } else {
          _setDataMode('live', pm != null && pm.at != 0 ? pm.at : DateTime.now().millisecondsSinceEpoch);
        }
      } else {
        _resetTimes();
        _setStatus('Vakit verisi eksik geldi, sayfayı yenileyin.', true);
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (myId != requestId) return;
      final msg = e is AppException ? e.message : '$e';
      final isTransient = (e is AppException && e.transient) ||
          RegExp(r'Ağ hatası|zaman aşımı|API hatası: (?:5\d\d|429|408)|geçersiz yanıt', caseSensitive: false).hasMatch(msg);
      final keepTimes = times != null && timesIlceId == myLoc.ilceId && timesSource == mySource;
      if (!keepTimes) _resetTimes();
      if (times != null && dataMode == 'live') _setDataMode('last', dataAt);
      if (isTransient) {
        _setStatus(
            'Vakitler alınamadı.${times != null ? ' Ekrandaki vakitler son çekilen verilerdir.' : ''}'
            ' İnternet bağlantınızı kontrol edin; '
            'bazı işyeri/kurumsal ağlar bu veri kaynağına erişimi engelleyebilir. '
            'Yukarıdan farklı bir veri kaynağı seçebilirsiniz.'
            '${msg.contains(' – ') ? ' (${msg.split(' – ')[1]})' : ''}',
            true);
      } else {
        _setStatus('Vakitler alınamadı: $msg', true);
      }
      if (keepTimes && isTransient) _scheduleReload();
      if (mounted) setState(() => loading = false);
    }
  }

  void _resetTimes() {
    times = null;
    timesIlceId = null;
    timesSource = null;
    dataMode = null;
    _stopCountdown();
    loading = false;
    if (mounted) setState(() {});
  }

  void _scheduleReload() {
    if (retryPending) return;
    retryPending = true;
    final delay = (5000 * (1 << retryCount)).clamp(5000, 60000).toInt();
    retryCount++;
    Future.delayed(Duration(milliseconds: delay), () {
      retryPending = false;
      if (mounted) _loadAndRender();
    });
  }

  void _resumeRefresh() {
    if (!illerLoaded) {
      illerLoaded = true;
      _populateIller().then((ok) {
        illerLoaded = ok;
        if (mounted) setState(() {});
      });
    }
    if (location == null || location!.ilceId.isEmpty) return;
    final now = DateTime.now();
    if (now.difference(lastResume).inMilliseconds < 2000) return;
    lastResume = now;
    final p = _period;
    if (p == null) {
      retryCount = 0;
      _loadAndRender();
      return;
    }
    _startCountdown();
  }

  // ---------------- geri sayım ----------------
  void _startCountdown() {
    _stopCountdown();
    _tick();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _stopCountdown() {
    ticker?.cancel();
    ticker = null;
  }

  void _tick() {
    if (!mounted || times == null) return;
    final p = findActivePeriod(times!);
    if (p == null) {
      _scheduleReload();
      return;
    }
    if (lastRenderedImsak != p.imsakDay.date.millisecondsSinceEpoch) {
      lastRenderedImsak = p.imsakDay.date.millisecondsSinceEpoch;
      _applyOffsetLimit();
    }
    if (findNext(getEvents(times!)) == null) {
      _scheduleReload();
    } else {
      retryCount = 0;
    }
    setState(() {});
  }

  // ---------------- il seçici ----------------
  Future<void> _pickIl() async {
    if (iller.isEmpty) return;
    final sel = await _pickFrom<IlItem>('İl seçimi', iller, (i) => toTitle(i.ad), location?.ilId, (i) => i.id);
    if (sel != null) {
      setState(() {});
      _selectIl(sel.id, sel.ad);
    }
  }

  Future<void> _pickSource() async {
    final keys = sourceInfo.keys.toList();
    final sel = await _pickFrom<String>('Veri kaynağı seçimi', keys, (k) => sourceInfo[k]!.label, source, (k) => k);
    if (sel != null && sel != source) _activateSource(sel);
  }

  Future<T?> _pickFrom<T>(String title, List<T> items, String Function(T) label, String? current, String Function(T) idOf) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: bg1,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, i) {
              final it = items[i];
              final selected = idOf(it) == current;
              return ListTile(
                dense: true,
                title: Text(label(it), style: ts(16, w: selected ? FontWeight.w700 : FontWeight.w400, color: selected ? cYellow : cText)),
                onTap: () => Navigator.pop(ctx, it),
              );
            },
          ),
        ),
      ),
    );
  }

  // ---------------- arayüz ----------------
  Widget _skel(Widget child, bool on) {
    if (!on) return child;
    return AnimatedBuilder(
      animation: shimmer,
      builder: (_, __) {
        final t = shimmer.value;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            gradient: LinearGradient(
              begin: Alignment(2 - 4 * t - 1, 0),
              end: Alignment(2 - 4 * t + 1, 0),
              colors: const [Color(0x0AFFFFFF), Color(0x24FFFFFF), Color(0x0AFFFFFF)],
            ),
          ),
          child: Opacity(opacity: 0, child: child),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(backgroundColor: bg1);
    final p = _period;
    final d = calcDerived(p, camideMode, _sabahOffset);
    final nowEvents = times == null ? <NextEvent>[] : getEvents(times!);
    final next = findNext(nowEvents);
    final today = times == null ? null : (todayIndex(times!) >= 0 ? times![todayIndex(times!)] : null);
    final dk = computeDk(times);
    final info = sourceInfo[source]!;
    final cityText = location != null && iller.any((i) => i.id == location!.ilId)
        ? toTitle(location!.ilAd)
        : (location != null ? toTitle(location!.ilAd) : 'Şehir seçin...');

    return Scaffold(
      backgroundColor: bg1,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bg1, bg2, bg1], stops: [0, .6, 1]),
        ),
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(.8, -1.1), radius: 1.1, colors: [bg3, bg3.withOpacity(0)], stops: const [0, .6]),
          ),
          child: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: const Alignment(-1.1, 1.1), radius: 1.0, colors: [bg4, bg4.withOpacity(0)], stops: const [0, .6]),
            ),
            child: PlainText(child: Column(children: [
              Container(height: MediaQuery.of(context).viewPadding.top, color: bg1),
              Expanded(child: RefreshIndicator(
                color: cGreenBar,
                backgroundColor: bg1,
                onRefresh: () async {
                  if (location == null || location!.ilceId.isEmpty) return;
                  retryCount = 0;
                  await _loadAndRender(true);
                },
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _header(),
                        _ilCard(cityText),
                        _srcCard(),
                        _locationBar(p, today),
                        _nextBar(next),
                        _teheccudCard(d),
                        _arasiCard(d),
                        _seherCard(d),
                        _sabahCard(d),
                        _dkBox(dk),
                        _prayerCard(today),
                        _footer(info),
                        if (dataMode != null) _badge(),
                        if (source == 'diyanet' || source == 'diyanetlive') _kotaLink(),
                        if (statusMsg.isNotEmpty) _status(),
                      ]),
                    ),
                  ),
                ),
              )),
              Container(height: MediaQuery.of(context).viewPadding.bottom, color: bg1),
            ])),
          ),
        ),
      ),
    );
  }

  Widget _header() => Column(children: [
        Directionality(
          textDirection: TextDirection.rtl,
          child: Text('لَا إِلَٰهَ إِلَّا اللَّهُ مُحَمَّدٌ رَسُولُ اللَّهِ',
              textAlign: TextAlign.center,
              style: ts(12, color: cGreen, ls: 1.5, h: 1.15, shadows: glow(cGreen, .6, 10)).copyWith(fontFamily: 'Scheherazade New', fontFamilyFallback: const ['Traditional Arabic', 'Noto Naskh Arabic', 'serif'])),
        ),
        FittedBox(fit: BoxFit.scaleDown, child: Text('Teheccüd ve Sabah Namazı Vakitleri', maxLines: 1, style: ts(20, h: 1.3, w: FontWeight.w700))),
        const SizedBox(height: 4.5),
      ]);

  Widget _pillCard({required Color bg, required double radius, required Widget child, VoidCallback? onTap, Border? border, double bottom = mm1}) => Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius), border: border ?? Border.all(color: Colors.white.withOpacity(.12))),
            child: child,
          ),
        ),
      );

  Widget _ilCard(String city) => _pillCard(
        bg: cYellow,
        radius: 10,
        onTap: _pickIl,
        child: Row(children: [
          Text('İL', style: ts(11, color: cRedStrong, w: FontWeight.w700)),
          const SizedBox(width: 6),
          Expanded(child: Text(city, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: cDark, w: FontWeight.w700))),
        ]),
      );

  Widget _srcCard() {
    final label = sourceInfo[source]!.label;
    return _pillCard(
      bg: Colors.white,
      radius: 10,
      onTap: _pickSource,
      child: Row(children: [
        Text('Veri Kaynağı Seç', style: ts(9.5, color: cRedStrong, w: FontWeight.w700)),
        const SizedBox(width: 6),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(label.length > 36 ? 9.5 : 11, color: cDark, w: FontWeight.w700))),
      ]),
    );
  }

  Widget _locationBar(Period? p, PrayerDay? today) {
    final day = p?.imsakDay;
    return _pillCard(
      bg: cOrange,
      radius: 14,
      border: Border.all(color: const Color(0xFF3B82F6).withOpacity(.3)),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Expanded(child: Text(day != null ? formatDate(day.date) : '-', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: cDark, w: FontWeight.w700))),
        const SizedBox(width: 12),
        Text(day != null && day.hijri.isNotEmpty ? 'Hicrî: ${day.hijri}' : '', style: ts(11, color: cDark, w: FontWeight.w700)),
      ]),
    );
  }

  Widget _nextBar(NextEvent? n) {
    final now = DateTime.now().toUtc();
    final temkin = (source == 'aladhan' || n == null) ? null : temkinMin[n.key];
    return _pillCard(
      bg: cGreenBar,
      radius: 10,
      bottom: mm1 + 1.2,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: n == null ? '— ' : '${n.key == 'sabah' ? 'Sabah' : n.name} Vakti '),
              TextSpan(text: n == null ? '--:--' : fmt(n.time), style: const TextStyle(fontSize: 16)),
              if (temkin != null) TextSpan(text: ' /${fmt(n!.time.subtract(Duration(minutes: temkin)))}', style: const TextStyle(fontSize: 16, color: Color(0xFF991B1B))),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ts(11, color: cDark, w: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 10),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Kalan Süre: '),
            TextSpan(text: n == null ? '--:--:--' : formatRemain(n.time.difference(now).inMilliseconds), style: const TextStyle(fontSize: 16)),
          ]),
          style: ts(11, color: cDark, w: FontWeight.w700, tab: true),
        ),
      ]),
    );
  }

  Widget _resultCard({
    required Widget icon,
    required String sub,
    required String label,
    required Color labelColor,
    required String time,
    required Color timeColor,
    required List<Shadow> timeShadow,
    required String foot,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: mm1),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13.5),
          decoration: BoxDecoration(color: cDark, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withOpacity(.08))),
          child: Stack(clipBehavior: Clip.none, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sub, style: ts(10, color: cOrange2, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(label, style: ts(16, color: labelColor, w: FontWeight.w700, ls: .3))),
              _skel(Text(time, style: ts(29, color: timeColor, w: FontWeight.w700, ls: 1.7, shadows: timeShadow, tab: true)), loading),
              const SizedBox(height: 3),
              Text(foot, style: ts(9, color: cSub, h: 1.4)),
            ]),
            Positioned(right: -5, top: -2, child: icon),
          ]),
        ),
      );

  Widget _teheccudCard(Derived? d) => _resultCard(
        icon: Image.asset('assets/icons/teheccud.png', width: 23, height: 23),
        sub: "Salâtü'l-Leyl",
        label: 'Teheccüd Vakti',
        labelColor: cRed,
        time: d == null ? '--:--' : fmt(d.teheccud),
        timeColor: cBlue,
        timeShadow: glow(cBlue, .5, 10),
        foot: "Gecenin son 1/3'ü — İmsâk'a kadar",
      );

  Widget _arasiCard(Derived? d) => _resultCard(
        icon: Image.asset('assets/icons/arasi.png', width: 30, height: 29),
        sub: "Kıyâmü'l-Leyl",
        label: 'Teheccüd-Seher Arası',
        labelColor: cRed,
        time: d == null ? '--:--' : fmt(arasi(d)),
        timeColor: cBlue,
        timeShadow: glow(cBlue, .5, 10),
        foot: "Teheccüd ile Seher'in tam ortası",
      );

  Widget _seherCard(Derived? d) => _resultCard(
        icon: const Text('🌙', style: TextStyle(fontSize: 20)),
        sub: 'İstiğfar Duâ Zikir',
        label: 'Seher Vakti',
        labelColor: cGreen,
        time: d == null ? '--:--' : fmt(d.seher),
        timeColor: cGreen,
        timeShadow: glow(cGreen, .6, 20, .3, 40),
        foot: "Gecenin son 1/6'sı — İmsâk'a kadar",
      );

  Widget _sabahCard(Derived? d) {
    final big = ts(29, w: FontWeight.w700, tab: true, ls: 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: mm1),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: cDark, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withOpacity(.1))),
        child: Stack(clipBehavior: Clip.none, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Farz Namaz', style: ts(10, color: cOrange2, w: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Sabah Namazı', style: ts(16, color: cRed, w: FontWeight.w700)),
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(border: Border.all(color: cOrange, width: 2), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Uyanma ve Hazırlık Saati', style: ts(8.5, color: cSrcHl, w: FontWeight.w600, h: 1.2)),
                  const SizedBox(height: 1),
                  _skel(Text(d == null ? '--:--' : fmt(d.sabah), style: big.copyWith(color: cOrange, shadows: glow(cOrange, .5, 10))), loading),
                ]),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Süre Ayarla', maxLines: 1, style: ts(8.5, color: cSrcHl, w: FontWeight.w600, h: 1.2)),
                    const SizedBox(height: 1),
                    Row(children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 84.8),
                        child: Text('Camide Farz Namazı Vaktinden Önce (dk):', style: ts(8, color: cSub, h: 1.2)),
                      ),
                      const SizedBox(width: 4),
                      _offsetBox(),
                    ]),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 6.2),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Flexible(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Camide Farz Namazı Vakti', maxLines: 1, style: ts(11.5, color: cGreen, w: FontWeight.w700, ls: .3, shadows: glow(cGreen, .5, 12))),
                  const SizedBox(height: 3),
                  _skel(Text(d == null ? '--:--' : fmt(d.cami), style: big.copyWith(color: cGreen, height: 1, shadows: glow(cGreen, .6, 20, .3, 40))), loading),
                  _camideOpt('gunes', '(Güneşten 30 dk önce)'),
                  _camideOpt('imsak', '(İmsaktan 30 dk sonra)'),
                ]),
              ),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('İmsak', style: ts(9, color: cGreenBar, w: FontWeight.w600, h: 1.2)),
                _skel(Text(d == null ? '--:--' : fmt(d.imsak), style: ts(9, color: cGreenBar, w: FontWeight.w600, h: 1.2)), loading),
                const SizedBox(height: 4),
                Text('Güneş', style: ts(9, color: cRed, w: FontWeight.w600, h: 1.2)),
                _skel(Text(d == null ? '--:--' : fmt(d.gunes), style: ts(9, color: cRed, w: FontWeight.w600, h: 1.2)), loading),
              ]),
            ]),
          ]),
          const Positioned(right: -5, top: -5, child: Text('🌄', style: TextStyle(fontSize: 20))),
        ]),
      ),
    );
  }

  Widget _offsetBox() => Container(
        width: 23.5,
        height: 16,
        decoration: BoxDecoration(color: cOrange, borderRadius: BorderRadius.circular(4)),
        alignment: Alignment.center,
        child: TextField(
          controller: offsetCtl,
          focusNode: offsetFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          enableInteractiveSelection: false,
          contextMenuBuilder: (c, e) => const SizedBox.shrink(),
          onTapOutside: (_) => offsetFocus.unfocus(),
          cursorWidth: 1.5,
          textAlign: TextAlign.center,
          maxLength: 3,
          onChanged: (_) => _onOffsetChanged(),
          onSubmitted: (_) => _onOffsetChanged(finalize: true),
          style: ts(11.5, color: cDark, w: FontWeight.w900, h: 1, ls: 0),
          cursorColor: cDark,
          decoration: const InputDecoration(isCollapsed: true, counterText: '', border: InputBorder.none, contentPadding: EdgeInsets.fromLTRB(4, 0, 1, 0)),
        ),
      );

  Widget _camideOpt(String mode, String text) {
    final on = camideMode == mode;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setCamideMode(mode),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 0.5),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(color: on ? cGreenBar : cRed, borderRadius: BorderRadius.circular(3)),
            child: on ? const Icon(Icons.check, size: 11, color: Colors.black) : null,
          ),
          const SizedBox(width: 6),
          // serif yazının satır kutusu görsel merkezinin ~1 dp altında kalır; tik kutusuyla aynı hizaya çıkarılır
          Flexible(child: Transform.translate(offset: const Offset(0, -1.1), child: Text(text, style: ts(10.5, color: cSub, h: 1.4)))),
        ]),
      ),
    );
  }

  Widget _dkBox(Map<String, DkState> dk) => Padding(
        padding: const EdgeInsets.only(bottom: mm1),
        child: Column(children: [
          for (var i = 0; i < dkList.length; i++) ...[
            if (i > 0) const SizedBox(height: mm1),
            _dkCard(dkList[i], dk[dkList[i].id]!),
          ]
        ]),
      );

  Widget _dkCard(DkCardSpec c, DkState s) {
    Color bg = c.k ? cOrange2 : cGreenBar;
    if (s.red) bg = c.id == 'dkDuha' ? cYellow : cRed;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)),
      child: Column(children: [
        LayoutBuilder(builder: (ctx, cons) {
          final left = (cons.maxWidth + 16) * .69 > 206 ? (cons.maxWidth + 16) * .69 : 206.0;
          return Stack(alignment: Alignment.centerLeft, children: [
            Row(children: [
              Transform.translate(offset: const Offset(0, -0.8), child: Text(s.title, maxLines: 1, style: ts(12, color: cDark, w: FontWeight.w700))),
              const Spacer(),
              Transform.translate(offset: const Offset(0, 0.75), child: Text(s.rng, maxLines: 1, style: ts(17.6, color: cDark, w: FontWeight.w700, h: 1.1, tab: true))),
            ]),
            if (c.k && s.on) Positioned(left: left - 8 - 8, child: const Text('⛔', style: TextStyle(fontSize: 16, height: 1))),
          ]);
        }),
        if (s.countdown != null)
          Container(
            margin: const EdgeInsets.only(top: 1),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.center, children: [
              Transform.translate(offset: const Offset(0, -0.6), child: Text('Duha vaktinin çıkmasına kalan süre', style: ts(9.92, color: cDark, w: FontWeight.w700, h: 1.15))),
              Transform.translate(offset: const Offset(0, 0.4), child: Text(s.countdown!, style: ts(14.4, color: cDark, w: FontWeight.w800, h: 1.15, tab: true))),
            ]),
          ),
      ]),
    );
  }

  Widget _prayerCard(PrayerDay? day) {
    String? current;
    if (day != null) {
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final imsak = parseTime(day.imsak, day.date);
      if (imsak == null || nowMs >= imsak.millisecondsSinceEpoch) {
        for (final k in ['imsak', 'gunes', 'ogle', 'ikindi', 'aksam', 'yatsi']) {
          final t = parseTime(day.byKey(k), day.date);
          if (t != null && t.millisecondsSinceEpoch <= nowMs) current = k;
        }
      }
    }
    const names = {'imsak': 'İmsak', 'gunes': 'Güneş', 'ogle': 'Öğle', 'ikindi': 'İkindi', 'aksam': 'Akşam', 'yatsi': 'Yatsı'};
    return Padding(
      padding: const EdgeInsets.only(bottom: mm1),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 13, 24, 5),
        decoration: BoxDecoration(color: cPrayerBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withOpacity(.14))),
        child: Stack(clipBehavior: Clip.none, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('📿 NAMAZ VAKİTLERİ', style: ts(12, color: cRedBright, w: FontWeight.w600, ls: 1.2)),
            const SizedBox(height: 3),
            Text(day != null ? formatDate(day.date) : '-', style: ts(11, color: cSky)),
            const SizedBox(height: 4),
            Text(day != null && day.hijri.isNotEmpty ? 'Hicrî: ${day.hijri}' : '', style: ts(10, color: cMutedLight)),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(children: [
                for (final row in [['imsak', 'gunes', 'ogle'], ['ikindi', 'aksam', 'yatsi']])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 1),
                    child: Row(children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            decoration: BoxDecoration(
                              color: current == row[i] ? const Color(0xFF64B5F6).withOpacity(.10) : null,
                              borderRadius: BorderRadius.circular(10),
                              border: current == row[i] ? Border.all(color: const Color(0xFF64B5F6).withOpacity(.55)) : null,
                            ),
                            child: Column(children: [
                              Text(trUpper(names[row[i]]!), style: ts(8, color: cSky, w: FontWeight.w900, ls: 1)),
                              const SizedBox(height: 2),
                              _skel(Text(day?.byKey(row[i]) ?? '--:--', style: ts(12, w: FontWeight.w600, tab: true)), loading),
                            ]),
                          ),
                        ),
                      ]
                    ]),
                  ),
              ]),
            ),
          ]),
          const Positioned(right: -11, top: -1, child: Text('🕋', style: TextStyle(fontSize: 22))),
        ]),
      ),
    );
  }

  Widget _footer(SourceInfo info) {
    final loc = location;
    String locText = '';
    if (loc != null && times != null && timesSource == source) {
      final il = toTitle(loc.ilAd);
      if (source == 'diyanet' || source == 'diyanetlive') {
        final m = proxyMeta != null && proxyMeta!.city.isNotEmpty ? RegExp(r'^(\d+)\s+(.+?)\s+\((\w+)\)$').firstMatch(proxyMeta!.city) : null;
        if (m != null) {
          locText = (m.group(3) == 'exact' || m.group(3) == 'merkez')
              ? '$il (Merkez · ${m.group(1)})'
              : '$il (${toTitle(m.group(2)!)} · ${m.group(1)}) – merkez ilçe bulunamadı';
        }
      } else if ((source == 'imsakiyem' || source == 'emushaf') && loc.ilceAd.isNotEmpty) {
        locText = il + (sameIl(loc.ilceAd, loc.ilAd) ? ' (Merkez)' : ' (${toTitle(loc.ilceAd)})');
      } else if (source == 'aladhan') {
        locText = il;
      }
    }
    TextSpan line1(double sz) => TextSpan(style: ts(sz, color: cMutedBlue), children: [
          const TextSpan(text: 'Veri Kaynağı: '),
          TextSpan(text: info.note, style: const TextStyle(color: cSrcHl)),
          const TextSpan(text: ' ('),
          TextSpan(text: info.domain, style: const TextStyle(color: cBlueSoft, fontWeight: FontWeight.w700)),
          const TextSpan(text: ').'),
        ]);
    TextSpan line2(double sz) => TextSpan(text: info.freq, style: ts(sz, color: cMutedBlue));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Column(children: [
        // app.js fitSourceNote: iki satır tek satıra sığacak en büyük ortak boyuta küçülür (en az 7), sığmazsa alt satıra kayar
        LayoutBuilder(builder: (ctx, cons) {
          final avail = cons.maxWidth;
          bool fits(double sz) => [line1, if (info.freq.isNotEmpty) line2].every((f) {
                final tp = TextPainter(
                    text: TextSpan(style: const TextStyle(fontFamily: 'serif', fontFamilyFallback: ['Noto Serif', 'Times New Roman']), children: [f(sz)]),
                    textDirection: TextDirection.ltr,
                    maxLines: 1)
                  ..layout();
                return tp.width <= avail + 0.5;
              });
          var size = 10.08;
          while (!fits(size) && size > 7) {
            size -= 0.25;
          }
          final wrap = !fits(size);
          return Column(children: [
            SizedBox(width: double.infinity, child: Text.rich(line1(size), textAlign: TextAlign.center, softWrap: wrap)),
            if (info.freq.isNotEmpty) SizedBox(width: double.infinity, child: Text.rich(line2(size), textAlign: TextAlign.center, softWrap: wrap)),
          ]);
        }),
        if (locText.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text.rich(
              TextSpan(style: ts(10, color: const Color(0xFF8AA3D6)), children: [
                const TextSpan(text: 'Konum: '),
                TextSpan(text: locText, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.w700)),
              ]),
              textAlign: TextAlign.center,
            ),
          ),
      ]),
    );
  }

  Widget _badge() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(color: Colors.white.withOpacity(.05), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white.withOpacity(.1))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: dataMode == 'live' ? cGreenBar : const Color(0xFFF59E0B))),
              const SizedBox(width: 6),
              Text(_badgeText, style: ts(10.56, color: cSub)),
            ]),
          ),
        ),
      );

  Widget _kotaLink() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Center(
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => KotaPage(api: api, initialIlAd: location?.ilAd ?? lastIlAd))),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFF3B82F6).withOpacity(.3)), borderRadius: BorderRadius.circular(999)),
              child: Text('Diyanet Kotası', style: ts(10.88, color: cBlue, w: FontWeight.w700)),
            ),
          ),
        ),
      );

  Widget _status() => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: statusErr ? cRed.withOpacity(.15) : Colors.white.withOpacity(.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: statusErr ? cRed.withOpacity(.3) : Colors.white.withOpacity(.1)),
        ),
        child: Text(statusMsg, textAlign: TextAlign.center, style: ts(13.6, color: statusErr ? const Color(0xFFFCA5A5) : cMuted)),
      );
}
