// Kıyâmü'l-Leyl — veri kaynakları (app.js'teki getVakitler* fonksiyonlarının karşılığı).
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'prayer_logic.dart';

const apiBase = 'https://ezanvakti.imsakiyem.com/api';
const emushafBase = 'https://ezanvakti.emushaf.net';
const diyanetProxy = 'https://diyanet-awqat-salah.ertantan-tr.workers.dev';
const aladhanBase = 'https://api.aladhan.com/v1';
const turkeyId = '2';

/// Worker yalnızca bu Origin'den gelen istekleri kabul eder (ALLOWED_ORIGIN).
/// Tarayıcı bunu kendiliğinden gönderir; Flutter (native) göndermez, bu yüzden elle eklenir.
const workerOrigin = 'https://waterslager.github.io';

class AppException implements Exception {
  final String message;
  final bool transient;
  AppException(this.message, {this.transient = false});
  @override
  String toString() => message;
}

class ProxyMeta {
  final String src, city, err;
  final int at;
  const ProxyMeta(this.src, this.at, this.city, this.err);
}

class SourceInfo {
  final String label, note, domain, freq;
  const SourceInfo(this.label, this.note, this.domain, this.freq);
}

const sourceInfo = <String, SourceInfo>{
  'diyanet': SourceInfo('Diyanet Awqat Salah (Proxy - Önbellekli)', 'Diyanet İşleri Başkanlığı', 'awqatsalah.diyanet.gov.tr',
      "Açılışta ve yenilemede Worker'daki son kayıt gösterilir; canlı veri için “Anlık Canlı Veri” kaynağını seçin."),
  'diyanetlive': SourceInfo('Diyanet Awqat Salah (Proxy - Anlık Canlı Veri)', 'Diyanet İşleri Başkanlığı', 'awqatsalah.diyanet.gov.tr',
      "Her açılışta ve yenilemede Diyanet'ten anlık alınır."),
  'imsakiyem': SourceInfo('ezanvakti.imsakiyem.com', 'Diyanet İşleri Başkanlığı', 'ezanvakti.imsakiyem.com', 'Her açılışta otomatik güncellenir.'),
  'emushaf': SourceInfo('ezanvakti.emushaf.net', 'Diyanet İşleri Başkanlığı', 'ezanvakti.emushaf.net', 'Her açılışta otomatik güncellenir.'),
  'aladhan': SourceInfo('api.aladhan.com', 'AlAdhan · Diyanet yöntemi', 'api.aladhan.com', 'Her açılışta otomatik güncellenir.'),
};

class Api {
  final http.Client _client;
  Api([http.Client? c]) : _client = c ?? http.Client();

  ProxyMeta? proxyMeta;

  Future<dynamic> fetchJson(String url,
      {int timeoutMs = 15000, Map<String, String>? headers, bool worker = false, Future<void>? cancel}) async {
    final h = <String, String>{
      'Cache-Control': 'no-cache',
      if (worker) 'Origin': workerOrigin,
      ...?headers,
    };
    http.Response res;
    try {
      res = await _client.get(Uri.parse(url), headers: h).timeout(Duration(milliseconds: timeoutMs));
    } on TimeoutException {
      throw AppException('Bağlantı zaman aşımına uğradı, tekrar deneyin.', transient: true);
    } catch (e) {
      throw AppException('Ağ hatası: $e', transient: true);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      var detail = '';
      try {
        final ej = jsonDecode(utf8.decode(res.bodyBytes));
        if (ej is Map && ej['message'] is String) {
          detail = (ej['message'] as String);
          if (detail.length > 160) detail = detail.substring(0, 160);
        }
      } catch (_) {}
      final s = res.statusCode;
      throw AppException('API hatası: $s${detail.isNotEmpty ? ' – $detail' : ''}',
          transient: s >= 500 || s == 429 || s == 408);
    }
    if (worker) {
      proxyMeta = ProxyMeta(
        res.headers['x-source'] ?? '',
        int.tryParse(res.headers['x-cached-at'] ?? '') ?? 0,
        res.headers['x-city'] ?? '',
        _safeDecode(res.headers['x-error'] ?? ''),
      );
    }
    dynamic json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw AppException('Sunucudan geçersiz yanıt geldi.', transient: true);
    }
    if (json is Map && json.containsKey('data')) {
      if (json['success'] == false) throw AppException((json['message'] ?? 'API başarısız').toString());
      return json['data'];
    }
    return json;
  }

  String _safeDecode(String s) {
    try { return Uri.decodeComponent(s); } catch (_) { return ''; }
  }

  // ---- imsakiyem ----
  Future<List<Map<String, String>>> getIller() async {
    final data = await fetchJson('$apiBase/locations/states?countryId=$turkeyId', timeoutMs: 6000);
    if (data is! List) throw AppException('Sunucudan geçersiz yanıt geldi.', transient: true);
    final list = data.whereType<Map>().map((s) => {'id': '${s['_id']}', 'ad': '${s['name'] ?? ''}'}).toList();
    list.sort((a, b) => trLower(a['ad']!).compareTo(trLower(b['ad']!)));
    return list;
  }

  ({String id, String ad, bool exact})? _pickMerkez(List<Map> list, String Function(Map) nameOf, String idKey, String ilAd) {
    if (list.isEmpty) return null;
    String up(String x) => trUpper(x.trim());
    final aranan = up(ilAd);
    Map? x = list.cast<Map?>().firstWhere((i) => up(nameOf(i!)) == aranan, orElse: () => null) ??
        list.cast<Map?>().firstWhere((i) => up(nameOf(i!)) == 'MERKEZ', orElse: () => null) ??
        list.cast<Map?>().firstWhere((i) => up(nameOf(i!)).contains('MERKEZ'), orElse: () => null);
    final item = x ?? list.first;
    return (id: '${item[idKey]}', ad: nameOf(item), exact: x != null);
  }

  Future<({String id, String ad, bool exact})?> getIlAdindakiIlce(String ilId, String ilAd) async {
    final data = await fetchJson('$apiBase/locations/districts?stateId=${Uri.encodeComponent(ilId)}');
    if (data is! List || data.isEmpty) return null;
    return _pickMerkez(data.whereType<Map>().toList(), (i) => '${i['name'] ?? ''}', '_id', ilAd);
  }

  Future<({String id, String ad, bool exact})?> getIlMerkezEmushaf(String ilId, String ilAd) async {
    final data = await fetchJson('$emushafBase/ilceler/${Uri.encodeComponent(ilId)}', timeoutMs: 10000);
    if (data is! List || data.isEmpty) return null;
    return _pickMerkez(data.whereType<Map>().toList(), (i) => '${i['IlceAdi'] ?? ''}', 'IlceID', ilAd);
  }

  String _isoDate(DateTime d) => '${d.year}-${pad(d.month)}-${pad(d.day)}';

  Future<List<PrayerDay>> vakitlerImsakiyem(String ilceId) async {
    final today = istanbulToday();
    final start = today.subtract(const Duration(days: 1));
    final end = today.add(const Duration(days: 3));
    final url = '$apiBase/prayer-times/${Uri.encodeComponent(ilceId)}/range?startDate=${_isoDate(start)}&endDate=${_isoDate(end)}';
    return mapDays(await fetchJson(url));
  }

  Future<List<PrayerDay>> vakitlerEmushaf(String ilceId) async =>
      mapDays(await fetchJson('$emushafBase/vakitler/${Uri.encodeComponent(ilceId)}', timeoutMs: 10000));

  Future<List<PrayerDay>> vakitlerAladhan(String ilEn) async {
    final p = istanbulToday();
    final dim = DateTime.utc(p.year, p.month + 1, 0).day;
    final months = <List<int>>[[p.year, p.month]];
    if (p.day <= 1) months.insert(0, p.month == 1 ? [p.year - 1, 12] : [p.year, p.month - 1]);
    if (dim - p.day < 3) months.add(p.month == 12 ? [p.year + 1, 1] : [p.year, p.month + 1]);
    final city = Uri.encodeComponent(ilEn.toLowerCase().replaceAllMapped(
        RegExp(r'(^|[ \-])([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}'));
    final lists = await Future.wait(months.map((ym) => fetchJson(
        '$aladhanBase/calendarByCity/${ym[0]}/${ym[1]}?city=$city&country=Turkey&method=13',
        timeoutMs: 10000)));
    final out = <PrayerDay>[];
    for (final data in lists) {
      if (data is! List) throw AppException('Sunucudan geçersiz yanıt geldi.', transient: true);
      for (final d in data) {
        if (d is! Map) continue;
        final t = d['timings'] is Map ? d['timings'] as Map : {};
        final g = (d['date'] is Map) ? d['date']['gregorian'] : null;
        final h = (d['date'] is Map) ? d['date']['hijri'] : null;
        final gm = (g is Map && g['date'] is String) ? RegExp(r'^(\d{2})-(\d{2})-(\d{4})$').firstMatch(g['date']) : null;
        if (gm == null) continue;
        var hijri = '';
        if (h is Map && h['month'] is Map && h['day'] != null && h['year'] != null) {
          final mn = int.tryParse('${h['month']['number']}') ?? 0;
          hijri = '${int.tryParse('${h['day']}') ?? h['day']} ${(mn >= 1 && mn <= 12) ? hijriTr[mn - 1] : (h['month']['en'] ?? '')} ${h['year']}';
        }
        out.add(PrayerDay(
          date: DateTime.utc(int.parse(gm.group(3)!), int.parse(gm.group(2)!), int.parse(gm.group(1)!)),
          imsak: hm(t['Fajr']), gunes: hm(t['Sunrise']), ogle: hm(t['Dhuhr']),
          ikindi: hm(t['Asr']), aksam: hm(t['Maghrib']), yatsi: hm(t['Isha']), hijri: hijri,
        ));
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  Future<List<PrayerDay>> vakitlerProxy(String ilId, String ilAd, bool live) async {
    final url = '$diyanetProxy/?stateId=${Uri.encodeComponent(ilId)}&il=${Uri.encodeComponent(ilAd)}${live ? '&nocache=1' : ''}';
    proxyMeta = null;
    return mapDays(await fetchJson(url, timeoutMs: 25000, worker: true));
  }

  Future<List<PrayerDay>> getVakitler(String src, AppLocation loc, bool forceLive) {
    if (src == 'diyanet' || src == 'diyanetlive') {
      return vakitlerProxy(loc.ilId, loc.ilAd, src == 'diyanetlive');
    }
    if (src == 'emushaf') return vakitlerEmushaf(loc.ilceId);
    if (src == 'aladhan') return vakitlerAladhan(loc.ilEn);
    return vakitlerImsakiyem(loc.ilceId);
  }

  // ---- kota sayfası ----
  Future<({int status, dynamic body})> kota(String stateId, String key) async {
    final headers = <String, String>{'Origin': workerOrigin, if (key.isNotEmpty) 'Authorization': 'Bearer $key'};
    final res = await _client
        .get(Uri.parse('$diyanetProxy/?kota=1&stateId=$stateId'), headers: headers)
        .timeout(const Duration(seconds: 15));
    dynamic body;
    try { body = jsonDecode(utf8.decode(res.bodyBytes)); } catch (_) {}
    return (status: res.statusCode, body: body);
  }
}

class AppLocation {
  final String ilId, ilAd, ilceId, ilceAd, ilEn;
  const AppLocation({required this.ilId, required this.ilAd, required this.ilceId, this.ilceAd = '', this.ilEn = ''});

  Map<String, String> toJson() => {'ilId': ilId, 'ilAd': ilAd, 'ilceId': ilceId, 'ilceAd': ilceAd, 'ilEn': ilEn};
  static AppLocation? fromJson(dynamic j) {
    if (j is! Map || j['ilId'] == null) return null;
    return AppLocation(
        ilId: '${j['ilId']}', ilAd: '${j['ilAd'] ?? ''}', ilceId: '${j['ilceId'] ?? ''}',
        ilceAd: '${j['ilceAd'] ?? ''}', ilEn: '${j['ilEn'] ?? ''}');
  }
}
