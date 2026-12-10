import 'package:flutter_test/flutter_test.dart';
import 'package:kiyamul_leyl/prayer_logic.dart';

void main() {
  PrayerDay day(DateTime d, {String imsak = '05:00', String gunes = '06:30', String aksam = '17:00'}) => PrayerDay(
      date: d, imsak: imsak, gunes: gunes, ogle: '12:00', ikindi: '15:00', aksam: aksam, yatsi: '18:30');

  test('Teheccüd / Seher / Camide hesabı', () {
    final p = Period(day(DateTime.utc(2026, 1, 9)), day(DateTime.utc(2026, 1, 10)));
    final d = calcDerived(p, 'gunes', null)!;
    expect(fmt(d.teheccud), '01:00'); // gece 12 saat: imsak − 4 sa
    expect(fmt(d.seher), '03:00'); //   imsak − 2 sa
    expect(fmt(arasi(d)), '02:00');
    expect(fmt(d.cami), '06:00'); //    güneşten 30 dk önce
    expect(fmt(d.sabah), '05:00'); //   süre boşken imsak
    final d2 = calcDerived(p, 'imsak', 20)!;
    expect(fmt(d2.cami), '05:30');
    expect(fmt(d2.sabah), '05:10');
  });

  test('Güneş modunda uyanma saati imsaktan önceye inmez', () {
    final p = Period(day(DateTime.utc(2026, 1, 9)), day(DateTime.utc(2026, 1, 10)));
    expect(fmt(calcDerived(p, 'gunes', 500)!.sabah), '05:00');
    expect(offsetDayMax(p), 60);
  });

  test('Geçersiz saat ve tarih', () {
    expect(hm('25:00'), '--:--');
    expect(hm('5:07'), '05:07');
    expect(parseDay('31.02.2026'), isNull);
    expect(parseDay('10.01.2026'), DateTime.utc(2026, 1, 10));
  });

  test('Türkçe büyük/küçük harf', () {
    expect(toTitle('AFYONKARAHİSAR'), 'Afyonkarahisar');
    expect(toTitle('ŞANLIURFA'), 'Şanlıurfa');
    expect(sameIl('İstanbul', 'ISTANBUL'), isTrue);
  });
}
