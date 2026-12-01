import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

// ---------- التاريخ الهجري (حساب جدولي تقريبي، قد يختلف يومًا عن الرؤية) ----------
class HijriDate {
  final int y, m, d;
  const HijriDate(this.y, this.m, this.d);
}

const hijriMonths = [
  'محرم',
  'صفر',
  'ربيع الأول',
  'ربيع الآخر',
  'جمادى الأولى',
  'جمادى الآخرة',
  'رجب',
  'شعبان',
  'رمضان',
  'شوال',
  'ذو القعدة',
  'ذو الحجة',
];

HijriDate toHijri(DateTime g) {
  final jd = DateTime.utc(g.year, g.month, g.day)
          .difference(DateTime.utc(1970, 1, 1))
          .inDays +
      2440588;
  var l = jd - 1948440 + 10632;
  final n = (l - 1) ~/ 10631;
  l = l - 10631 * n + 354;
  final j = ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) +
      (l ~/ 5670) * ((43 * l) ~/ 15238);
  l = l -
      ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
      (j ~/ 16) * ((15238 * j) ~/ 43) +
      29;
  final m = (24 * l) ~/ 709;
  final d = l - (709 * m) ~/ 24;
  final y = 30 * n + j - 30;
  return HijriDate(y, m, d);
}

String hijriText(DateTime g) {
  final h = toHijri(g);
  final m = (h.m >= 1 && h.m <= 12) ? hijriMonths[h.m - 1] : '';
  return '${h.d} $m ${h.y} هـ';
}

const _weekdays = {
  1: 'الاثنين',
  2: 'الثلاثاء',
  3: 'الأربعاء',
  4: 'الخميس',
  5: 'الجمعة',
  6: 'السبت',
  7: 'الأحد',
};

String weekdayName(DateTime g) => _weekdays[g.weekday] ?? '';

/// ملاحظات اليوم المميّزة. [forNotif] = true يرجع المهم فقط للتنبيهات.
List<String> specialNotes(DateTime g, {bool forNotif = false}) {
  final h = toHijri(g);
  final out = <String>[];
  if (g.weekday == 5) {
    out.add('يوم الجمعة: أكثر من الصلاة على النبي ﷺ، واقرأ سورة الكهف، وبكّر للجمعة.');
  }
  if (h.m == 9 && h.d == 1) out.add('أول أيام رمضان المبارك (حسب الحساب التقريبي).');
  if (h.m == 10 && h.d == 1) out.add('عيد الفطر المبارك (حسب الحساب التقريبي).');
  if (h.m == 12 && h.d == 9) out.add('يوم عرفة: يُستحب صيامه لغير الحاج.');
  if (h.m == 12 && h.d == 10) out.add('عيد الأضحى المبارك (حسب الحساب التقريبي).');
  if (h.m == 1 && h.d == 10) out.add('يوم عاشوراء: يُستحب صيامه مع التاسع أو الحادي عشر.');
  if (h.d >= 13 && h.d <= 15 && h.m != 9 && !(h.m == 12 && h.d == 13)) {
    out.add('من الأيام البيض: يُستحب صيامها.');
  }
  if (!forNotif) {
    if (g.weekday == 1) out.add('يوم الاثنين: يُستحب صيامه.');
    if (g.weekday == 4) out.add('يوم الخميس: يُستحب صيامه.');
    if (h.m == 9) out.add('شهر رمضان: أكثر من القرآن والدعاء والصدقة.');
  }
  return out;
}

// ---------- تنبيهات الأيام المميّزة ----------
final _hnp = FlutterLocalNotificationsPlugin();
const _spBase = 200;
const _spDays = 30;

Future<void> scheduleSpecialNotifs() async {
  try {
    final p = await SharedPreferences.getInstance();
    for (var i = 0; i < _spDays; i++) {
      await _hnp.cancel(_spBase + i);
    }
    if (!(p.getBool('special_on') ?? true)) return;
    final now = tz.TZDateTime.now(tz.local);
    for (var i = 0; i < _spDays; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      final notes = specialNotes(day, forNotif: true);
      if (notes.isEmpty) continue;
      final when =
          tz.TZDateTime(tz.local, day.year, day.month, day.day, 8, 0);
      if (!when.isAfter(now)) continue;
      final body = notes.join('\n');
      await _hnp.zonedSchedule(
        _spBase + i,
        'اليوم ${weekdayName(day)} • ${hijriText(day)}',
        body,
        when,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'ch_special',
            'الأيام المميّزة',
            channelDescription: 'الجمعة والأيام البيض والمناسبات',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  } catch (_) {}
}

// ---------- بطاقة الصلاة القادمة + التاريخ الهجري ----------
const prayerNames = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];

class NextPrayerCard extends StatefulWidget {
  const NextPrayerCard({super.key});
  @override
  State<NextPrayerCard> createState() => _NextPrayerCardState();
}

class _NextPrayerCardState extends State<NextPrayerCard> {
  List<int?> mins = List<int?>.filled(5, null);
  late final Stream<int> _ticks =
      Stream<int>.periodic(const Duration(seconds: 1), (i) => i);

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        mins = [for (var k = 1; k <= 5; k++) p.getInt('rt$k')];
      });
    });
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return StreamBuilder<int>(
      stream: _ticks,
      builder: (context, _) {
        final now = DateTime.now();
        final notes = specialNotes(now);
        String title = 'حدّد مواقيت الصلاة لتظهر الصلاة القادمة';
        String sub = '';
        if (mins.any((e) => e != null)) {
          DateTime? best;
          var bestK = 0;
          for (var k = 0; k < 5; k++) {
            final m = mins[k];
            if (m == null) continue;
            var t = DateTime(now.year, now.month, now.day, m ~/ 60, m % 60);
            if (!t.isAfter(now)) t = t.add(const Duration(days: 1));
            if (best == null || t.isBefore(best)) {
              best = t;
              bestK = k;
            }
          }
          if (best != null) {
            final d = best.difference(now);
            title = 'الصلاة القادمة: ${prayerNames[bestK]}';
            sub =
                'بعد ${_two(d.inHours)}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';
          }
        }
        return Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: cs.onPrimaryContainer)),
              if (sub.isNotEmpty)
                Text(sub,
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                        color: cs.onPrimaryContainer)),
              const SizedBox(height: 6),
              Text('${weekdayName(now)} • ${hijriText(now)}',
                  style: TextStyle(color: cs.onPrimaryContainer)),
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(n,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: cs.onPrimaryContainer)),
                ),
            ]),
          ),
        );
      },
    );
  }
}
