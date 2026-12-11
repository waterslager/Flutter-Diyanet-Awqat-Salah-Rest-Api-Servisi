// Kıyâmü'l-Leyl — hesap mantığı (app.js'teki fonksiyonların birebir karşılığı).
// Türkiye saati sabit UTC+3 kabul edilir (app.js: TR_UTC_OFFSET_HOURS = 3).

const int trUtcOffsetHours = 3;
const int sabahOffsetMin = 1;
const int camideMin = 30;
const int imsakModuOffsetMax = 120;

const trMonths = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'
];
const trDays = [
  'Pazar', 'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi'
];
const hijriTr = [
  'Muharrem', 'Safer', 'Rebiülevvel', 'Rebiülahir', 'Cemaziyelevvel',
  'Cemaziyelahir', 'Recep', 'Şaban', 'Ramazan', 'Şevval', 'Zilkade', 'Zilhicce'
];

const ilTr = [
  'ADANA','ADIYAMAN','AFYONKARAHİSAR','AĞRI','AKSARAY','AMASYA','ANKARA','ANTALYA','ARDAHAN','ARTVİN','AYDIN','BALIKESİR','BARTIN','BATMAN','BAYBURT','BİLECİK','BİNGÖL','BİTLİS','BOLU','BURDUR','BURSA','ÇANAKKALE','ÇANKIRI','ÇORUM','DENİZLİ','DİYARBAKIR','DÜZCE','EDİRNE','ELAZIĞ','ERZİNCAN','ERZURUM','ESKİŞEHİR','GAZİANTEP','GİRESUN','GÜMÜŞHANE','HAKKARİ','HATAY','IĞDIR','ISPARTA','İSTANBUL','İZMİR','KAHRAMANMARAŞ','KARABÜK','KARAMAN','KARS','KASTAMONU','KAYSERİ','KİLİS','KIRIKKALE','KIRKLARELİ','KIRŞEHİR','KOCAELİ','KONYA','KÜTAHYA','MALATYA','MANİSA','MARDİN','MERSİN','MUĞLA','MUŞ','NEVŞEHİR','NİĞDE','ORDU','OSMANİYE','RİZE','SAKARYA','SAMSUN','ŞANLIURFA','SİİRT','SİNOP','ŞIRNAK','SİVAS','TEKİRDAĞ','TOKAT','TRABZON','TUNCELİ','UŞAK','VAN','YALOVA','YOZGAT','ZONGULDAK'
];

class Il {
  final String id; // 500 + sıra
  final String ad; // BÜYÜK HARF
  final String en;
  const Il(this.id, this.ad, this.en);
}

final List<Il> staticIller = [
  for (var i = 0; i < ilTr.length; i++)
    Il('${500 + i}', ilTr[i], trToEn(ilTr[i])),
];

String trToEn(String s) => s
    .replaceAll(RegExp('[İIıi]'), 'I')
    .replaceAll(RegExp('[Şş]'), 'S')
    .replaceAll(RegExp('[Ğğ]'), 'G')
    .replaceAll(RegExp('[Üü]'), 'U')
    .replaceAll(RegExp('[Öö]'), 'O')
    .replaceAll(RegExp('[Çç]'), 'C');

String trUpper(String s) => s
    .replaceAll('i', 'İ')
    .replaceAll('ı', 'I')
    .toUpperCase();

String trLower(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'ı')
    .toLowerCase();

bool sameIl(String? a, String? b) {
  String n(String? x) => trToEn(trUpper((x ?? '').trim()));
  return a != null && b != null && a.isNotEmpty && b.isNotEmpty && n(a) == n(b);
}

/// "ADANA" → "Adana", "AFYONKARAHİSAR" → "Afyonkarahisar" (app.js toTitle)
String toTitle(String s) {
  if (s.isEmpty) return s;
  final low = trLower(s);
  final sb = StringBuffer();
  var start = true;
  for (final r in low.runes) {
    final ch = String.fromCharCode(r);
    if (start && RegExp(r"[a-zçğıöşüâî]").hasMatch(ch)) {
      sb.write(trUpper(ch));
    } else {
      sb.write(ch);
    }
    start = ch == ' ' || ch == '-' || ch == "'";
  }
  return sb.toString();
}

String pad(int n) => n < 10 ? '0$n' : '$n';

/// "HH:MM" doğrula; geçersizse "--:--"
String hm(dynamic v) {
  if (v is! String) return '--:--';
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(v);
  if (m == null) return '--:--';
  final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
  if (h > 23 || mi > 59) return '--:--';
  return '${pad(h)}:${m.group(2)}';
}

class PrayerDay {
  final DateTime date; // UTC, gün başı 00:00 (takvim günü)
  final String imsak, gunes, ogle, ikindi, aksam, yatsi, hijri;
  const PrayerDay({
    required this.date,
    required this.imsak,
    required this.gunes,
    required this.ogle,
    required this.ikindi,
    required this.aksam,
    required this.yatsi,
    this.hijri = '',
  });

  String byKey(String k) {
    switch (k) {
      case 'imsak': return imsak;
      case 'gunes': return gunes;
      case 'ogle': return ogle;
      case 'ikindi': return ikindi;
      case 'aksam': return aksam;
      case 'yatsi': return yatsi;
    }
    return '--:--';
  }
}

/// Şu an İstanbul'daki takvim günü (UTC+3 sabit)
DateTime istanbulNowShifted([DateTime? now]) =>
    (now ?? DateTime.now()).toUtc().add(const Duration(hours: trUtcOffsetHours));

DateTime istanbulToday([DateTime? now]) {
  final p = istanbulNowShifted(now);
  return DateTime.utc(p.year, p.month, p.day);
}

/// "gg.aa.yyyy" veya "yyyy-aa-gg…" → UTC tarihi; geçersizse null
DateTime? parseDay(String raw) {
  int y, m, d;
  var r = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(raw);
  if (r != null) {
    d = int.parse(r.group(1)!); m = int.parse(r.group(2)!); y = int.parse(r.group(3)!);
  } else {
    r = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (r == null) return null;
    y = int.parse(r.group(1)!); m = int.parse(r.group(2)!); d = int.parse(r.group(3)!);
  }
  final dt = DateTime.utc(y, m, d);
  final ok = y >= 2000 && y <= 2100 && dt.month == m && dt.day == d;
  return ok ? dt : null;
}

DateTime? parseTime(String hhmm, DateTime baseDate) {
  if (!RegExp(r'^\d{1,2}:\d{2}$').hasMatch(hhmm)) return null;
  final parts = hhmm.split(':').map(int.parse).toList();
  return DateTime.utc(baseDate.year, baseDate.month, baseDate.day,
      parts[0] - trUtcOffsetHours, parts[1]);
}

/// app.js mapDays: farklı kaynak biçimlerini PrayerDay listesine çevirir.
List<PrayerDay> mapDays(dynamic data) {
  if (data is! List) throw const FormatException('Sunucudan geçersiz yanıt geldi.');
  final today = istanbulToday();
  final byDate = <int, PrayerDay>{};
  for (final d in data) {
    if (d is! Map) continue;
    final t = (d['times'] is Map) ? d['times'] as Map : d;
    String pick(String a, String b) => hm(t[a] ?? t[b] ?? d[a] ?? d[b] ?? '');
    final raw = (d['date'] ?? d['MiladiTarihKisaIso8601'] ?? d['MiladiTarihUzunIso8601'] ?? '').toString();
    final date = raw.isNotEmpty ? parseDay(raw) : today;
    if (date == null) continue;
    String hijri = '';
    if (d['HicriTarihUzun'] is String && (d['HicriTarihUzun'] as String).isNotEmpty) {
      hijri = d['HicriTarihUzun'];
    } else if (d['hijri_date'] is Map && d['hijri_date']['full_date'] != null) {
      hijri = d['hijri_date']['full_date'].toString();
    } else if (d['hijriDate'] != null) {
      hijri = d['hijriDate'].toString();
    }
    final day = PrayerDay(
      date: date,
      imsak: pick('imsak', 'Imsak'),
      gunes: pick('gunes', 'Gunes'),
      ogle: pick('ogle', 'Ogle'),
      ikindi: pick('ikindi', 'Ikindi'),
      aksam: pick('aksam', 'Aksam'),
      yatsi: pick('yatsi', 'Yatsi'),
      hijri: hijri,
    );
    if (['imsak', 'gunes', 'ogle', 'ikindi', 'aksam', 'yatsi'].every((k) => day.byKey(k) == '--:--')) continue;
    byDate[date.millisecondsSinceEpoch] = day;
  }
  if (byDate.isEmpty) throw const FormatException('Sunucudan geçersiz yanıt geldi.');
  final list = byDate.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  return list;
}

String formatDate(DateTime d) =>
    '${d.day} ${trMonths[d.month - 1]} ${d.year}, ${trDays[d.weekday % 7]}';

String formatRemain(int ms) {
  if (ms < 0) ms = 0;
  final total = ms ~/ 1000;
  return '${pad(total ~/ 3600)}:${pad((total % 3600) ~/ 60)}:${pad(total % 60)}';
}

/// Saniye varsa bir sonraki dakikaya yuvarla (app.js ceilMin)
DateTime ceilMin(DateTime d) {
  final s = d.second;
  if (s == 0 && d.millisecond == 0) return d;
  return d.add(Duration(seconds: 60 - s));
}

String fmt(DateTime? d) {
  if (d == null) return '--:--';
  final c = ceilMin(d.toUtc()).add(const Duration(hours: trUtcOffsetHours));
  return '${pad(c.hour)}:${pad(c.minute)}';
}

String fmtMs(int ms) => fmt(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true));

int todayIndex(List<PrayerDay> list, [DateTime? now]) {
  final t = istanbulToday(now);
  return list.indexWhere((d) => d.date == t);
}

class Period {
  final PrayerDay aksamDay, imsakDay;
  const Period(this.aksamDay, this.imsakDay);
}

Period? findActivePeriod(List<PrayerDay> list, [DateTime? now]) {
  final idx = todayIndex(list, now);
  if (idx < 0) return null;
  final today = list[idx];
  final gunes = parseTime(today.gunes, today.date);
  final n = (now ?? DateTime.now()).toUtc();
  if (gunes != null && n.isBefore(gunes)) {
    if (idx > 0) return Period(list[idx - 1], today);
    return null;
  }
  if (idx + 1 < list.length) return Period(today, list[idx + 1]);
  return Period(idx > 0 ? list[idx - 1] : today, today);
}

class Derived {
  final DateTime teheccud, seher, sabah, cami, imsak, aksam, gunes;
  const Derived(this.teheccud, this.seher, this.sabah, this.cami, this.imsak, this.aksam, this.gunes);
}

/// [camideMode]: 'gunes' | 'imsak'; [sabahOnce]: kutudaki dakika (null = boş)
Derived? calcDerived(Period? p, String camideMode, int? sabahOnce) {
  if (p == null) return null;
  final aksam = parseTime(p.aksamDay.aksam, p.aksamDay.date);
  final imsak = parseTime(p.imsakDay.imsak, p.imsakDay.date);
  final gunes = parseTime(p.imsakDay.gunes, p.imsakDay.date);
  if (aksam == null || imsak == null || gunes == null) return null;
  final nightMs = imsak.millisecondsSinceEpoch - aksam.millisecondsSinceEpoch;
  if (nightMs <= 0) return null;
  final seher = DateTime.fromMillisecondsSinceEpoch(imsak.millisecondsSinceEpoch - nightMs ~/ 6, isUtc: true);
  final teheccud = DateTime.fromMillisecondsSinceEpoch(imsak.millisecondsSinceEpoch - nightMs ~/ 3, isUtc: true);
  final cami = camideMode == 'imsak'
      ? imsak.add(const Duration(minutes: camideMin))
      : gunes.subtract(const Duration(minutes: camideMin));
  final sabahRaw = sabahOnce != null ? cami.subtract(Duration(minutes: sabahOnce)) : imsak;
  final sabah = (camideMode == 'gunes' && sabahRaw.isBefore(imsak)) ? imsak : sabahRaw;
  return Derived(teheccud, seher, sabah, cami, imsak, aksam, gunes);
}

/// Teheccüd–Seher arası (tam orta)
DateTime arasi(Derived d) => DateTime.fromMillisecondsSinceEpoch(
    (d.teheccud.millisecondsSinceEpoch +
            (d.seher.millisecondsSinceEpoch - d.teheccud.millisecondsSinceEpoch) / 2)
        .round(),
    isUtc: true);

/// Güneş modunda kutu sınırı: camide vakti ile imsak arası (dk); yoksa null
int? offsetDayMax(Period? p) {
  if (p == null) return null;
  final imsak = parseTime(p.imsakDay.imsak, p.imsakDay.date);
  final gunes = parseTime(p.imsakDay.gunes, p.imsakDay.date);
  if (imsak == null || gunes == null) return null;
  final diff = gunes.difference(imsak).inMinutes - camideMin;
  return diff >= sabahOffsetMin ? diff : null;
}

class NextEvent {
  final String key, name;
  final DateTime time;
  const NextEvent(this.key, this.name, this.time);
}

List<NextEvent> getEvents(List<PrayerDay> times, [DateTime? now]) {
  final idx = todayIndex(times, now);
  if (idx < 0) return [];
  final t = times[idx];
  final out = <NextEvent>[];
  void add(String key, String name, String hhmm, DateTime date) {
    final x = parseTime(hhmm, date);
    if (x != null) out.add(NextEvent(key, name, x));
  }
  add('sabah', 'Sabah Namazı', t.imsak, t.date);
  add('ogle', 'Öğle', t.ogle, t.date);
  add('ikindi', 'İkindi', t.ikindi, t.date);
  add('aksam', 'Akşam', t.aksam, t.date);
  add('yatsi', 'Yatsı', t.yatsi, t.date);
  if (idx + 1 < times.length) {
    add('sabah', 'Sabah Namazı', times[idx + 1].imsak, times[idx + 1].date);
  }
  return out;
}

NextEvent? findNext(List<NextEvent> events, [DateTime? now]) {
  final n = (now ?? DateTime.now()).toUtc();
  for (final e in events) {
    if (e.time.isAfter(n)) return e;
  }
  return null;
}

const temkinMin = {'ogle': 5, 'ikindi': 4, 'aksam': 7};

/// Duha / kerahat günü (ms, epoch)
class DkDay {
  final int duha, duhaEnd, gunes, sabahEnd, ogleK, ogle, ikindiK, aksam;
  const DkDay(this.duha, this.duhaEnd, this.gunes, this.sabahEnd, this.ogleK, this.ogle, this.ikindiK, this.aksam);
  int byKey(String k) {
    switch (k) {
      case 'duha': return duha;
      case 'duhaEnd': return duhaEnd;
      case 'gunes': return gunes;
      case 'sabahEnd': return sabahEnd;
      case 'ogleK': return ogleK;
      case 'ogle': return ogle;
      case 'ikindiK': return ikindiK;
      case 'aksam': return aksam;
    }
    return 0;
  }
}

DkDay? dkDay(PrayerDay d) {
  int? t(String hhmm) => parseTime(hhmm, d.date)?.millisecondsSinceEpoch;
  final imsak = t(d.imsak), gunes = t(d.gunes), ogle = t(d.ogle), aksam = t(d.aksam);
  if (imsak == null || gunes == null || ogle == null || aksam == null) return null;
  final ogleK = ogle - 20 * 60000;
  final duhaRaw = DateTime.fromMillisecondsSinceEpoch((imsak + (aksam - imsak) / 4).round(), isUtc: true);
  return DkDay(
    ceilMin(duhaRaw).millisecondsSinceEpoch, ogleK, gunes, gunes + 52 * 60000,
    ogleK, ogle, aksam - 52 * 60000, aksam,
  );
}

class DkCardSpec {
  final String id, s, e, title;
  final List<String> show;
  final bool k;
  final String n;
  const DkCardSpec(this.id, this.s, this.e, this.show, this.title, {this.k = false, this.n = ''});
}

const dkList = [
  DkCardSpec('dkDuha', 'duha', 'duhaEnd', ['duha', 'duhaEnd'], 'Duha (Kuşluk) Namazı Vakti'),
  DkCardSpec('dkSabah', 'gunes', 'sabahEnd', ['sabahEnd'], 'Sabah Kerahat Vakti Çıkışı', k: true, n: 'Sabah'),
  DkCardSpec('dkOgle', 'ogleK', 'ogle', ['ogleK'], 'Öğle Kerahat Vakti Girişi', k: true, n: 'Öğle'),
  DkCardSpec('dkIkindi', 'ikindiK', 'aksam', ['ikindiK'], 'İkindi Kerahat Vakti Girişi', k: true, n: 'İkindi'),
];

class DkState {
  final String rng;
  final bool on;
  final bool red;
  final String title;
  final String? countdown;
  const DkState(this.rng, this.on, this.red, this.title, this.countdown);
}

/// app.js refreshDuhaKerahat: her kart için görünüm durumu
Map<String, DkState> computeDk(List<PrayerDay>? times, [DateTime? now]) {
  final n = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
  DkDay? t0, t1;
  if (times != null && times.isNotEmpty) {
    final idx = todayIndex(times, now);
    if (idx >= 0) {
      t0 = dkDay(times[idx]);
      if (idx + 1 < times.length && times[idx + 1].date.difference(times[idx].date).inHours == 24) {
        t1 = dkDay(times[idx + 1]);
      }
      t1 ??= t0;
    }
  }
  final out = <String, DkState>{};
  for (final c in dkList) {
    final day = t0 == null ? null : (n >= t0.aksam ? t1 : t0);
    final on = day != null && n >= day.byKey(c.s) && n < day.byKey(c.e);
    final red = day != null && (c.k == on);
    var title = c.title;
    if (c.k && on) title = '${c.n} Kerahat Vakti (Aktif)';
    final rng = day == null ? '--:--' : c.show.map((k) => fmtMs(day.byKey(k))).join(' – ');
    out[c.id] = DkState(rng, on, red, title, (on && !c.k) ? formatRemain(day!.byKey(c.e) - n) : null);
  }
  return out;
}
