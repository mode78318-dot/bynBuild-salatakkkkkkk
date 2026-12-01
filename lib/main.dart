import 'dart:async';

import 'package:adhan/adhan.dart' as ad;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'hijri.dart';
import 'qibla.dart';
import 'quran.dart';
import 'today.dart';
import 'weather.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const dedication =
    'إهداء هذا البرنامج من محمد صبح إلى حبيبتي نورهان بمناسبة خطوبتنا، جعله الله في ميزان حسناتنا جميعًا';

// ---------------- الإشعارات ----------------
final _np = FlutterLocalNotificationsPlugin();

AndroidFlutterLocalNotificationsPlugin? get _android =>
    _np.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

@pragma('vm:entry-point')
void notifBackground(NotificationResponse r) {}

Future<void> initNotif() async {
  tzdata.initializeTimeZones();
  try {
    tz.setLocalLocation(
        tz.getLocation(await FlutterTimezone.getLocalTimezone()));
  } catch (_) {}
  await _np.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveBackgroundNotificationResponse: notifBackground);
  await _android?.requestNotificationsPermission();
  if (!(await _android?.canScheduleExactNotifications() ?? true)) {
    await _android?.requestExactAlarmsPermission();
  }
}

String lastErr = '';

// الأذان يُجدوَل ويُشغَّل من كود أندرويد الأصلي (خدمة تشغيل صوت خاصة)
const _adhanCh = MethodChannel('tasbeeh/adhan');

Future<bool> schedule(int id, String title, String body, TimeOfDay t,
    {String? sound}) async {
  final now = tz.TZDateTime.now(tz.local);
  var d = tz.TZDateTime(tz.local, now.year, now.month, now.day, t.hour, t.minute);
  if (d.isBefore(now)) d = d.add(const Duration(days: 1));
  final adhan = sound != null;
  if (adhan) {
    final n = DateTime.now();
    return scheduleAdhanTimes(id, title, body, sound!, [
      for (var i = 0; i < 30; i++)
        DateTime(n.year, n.month, n.day + i, t.hour, t.minute),
    ]);
  }
  final snd = sound ?? 'notif_chime';
  final details = NotificationDetails(
    android: AndroidNotificationDetails(
      'ch_$snd',
      adhan ? 'الأذان' : 'التذكيرات',
      channelDescription: adhan ? 'أذان الصلوات' : 'تذكيرات الأذكار',
      importance: adhan ? Importance.max : Importance.high,
      priority: adhan ? Priority.max : Priority.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound(snd),
      audioAttributesUsage:
          adhan ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
      category: adhan ? AndroidNotificationCategory.alarm : null,
      ongoing: adhan,
      autoCancel: !adhan,
      timeoutAfter: adhan ? 330000 : null,
      // زر ✕ لإيقاف الأذان يدويًا؛ بدونه يكمل الأذان للنهاية
      actions: adhan
          ? const [
              AndroidNotificationAction('stop_adhan', '✕ إيقاف الأذان',
                  cancelNotification: true),
            ]
          : null,
    ),
  );
  Future<void> go(AndroidScheduleMode m) => _np.zonedSchedule(
        id,
        title,
        body,
        d,
        details,
        androidScheduleMode: m,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
  try {
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
    return true;
  } catch (e) {
    lastErr = e.toString();
    return false;
  }
}

/// يجدول الأذان لقائمة أوقات محددة (30 يومًا) في كود أندرويد الأصلي.
/// [sound] فارغ = تنبيه فقط بدون صوت أذان.
Future<bool> scheduleAdhanTimes(int id, String title, String body,
    String sound, List<DateTime> times) async {
  try {
    await _np.cancel(id); // إلغاء أي جدولة قديمة بالإشعارات
  } catch (_) {}
  try {
    await _adhanCh.invokeMethod('scheduleList', {
      'id': id,
      'sound': sound,
      'title': title,
      'body': body,
      'times': times.map((e) => e.millisecondsSinceEpoch).toList(),
    });
    return true;
  } catch (e) {
    lastErr = e.toString();
    return false;
  }
}

Future<String> adhanSound(int id) async {
  final p = await SharedPreferences.getInstance();
  if ((p.getString('mode$id') ?? 'sound') == 'silent') return '';
  final base = id == 1 ? 'adhan_fajr' : 'adhan_normal';
  return (p.getBool('dua_on') ?? true) ? '${base}_dua' : base;
}

// ---------- حساب مواقيت الصلاة تلقائيًا من الموقع (بدون إنترنت) ----------
const prayerMethods = {
  'egyptian': 'الهيئة المصرية العامة للمساحة',
  'umm_al_qura': 'أم القرى (السعودية)',
  'muslim_world_league': 'رابطة العالم الإسلامي',
  'karachi': 'جامعة العلوم الإسلامية - كراتشي',
  'north_america': 'أمريكا الشمالية',
};

ad.CalculationParameters _calcParams(String key) {
  switch (key) {
    case 'umm_al_qura':
      return ad.CalculationMethod.umm_al_qura.getParameters();
    case 'muslim_world_league':
      return ad.CalculationMethod.muslim_world_league.getParameters();
    case 'karachi':
      return ad.CalculationMethod.karachi.getParameters();
    case 'north_america':
      return ad.CalculationMethod.north_america.getParameters();
    default:
      return ad.CalculationMethod.egyptian.getParameters();
  }
}

/// يحسب مواقيت 30 يومًا من الإحداثيات المحفوظة ويضبط الأذان للصلوات الخمس.
Future<bool> autoUpdatePrayerTimes() async {
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('auto_loc') ?? false)) return false;
  final lat = p.getDouble('loc_lat');
  final lng = p.getDouble('loc_lng');
  if (lat == null || lng == null) return false;
  final params = _calcParams(p.getString('calc_method') ?? 'egyptian');
  final coords = ad.Coordinates(lat, lng);
  final now = DateTime.now();
  final perPrayer = List.generate(5, (_) => <DateTime>[]);
  for (var i = 0; i < 30; i++) {
    final day = DateTime(now.year, now.month, now.day + i);
    final pt = ad.PrayerTimes(
        coords, ad.DateComponents(day.year, day.month, day.day), params);
    final t = [pt.fajr, pt.dhuhr, pt.asr, pt.maghrib, pt.isha]
        .map((e) => e.toLocal())
        .toList();
    for (var k = 0; k < 5; k++) {
      final off = p.getInt('off${k + 1}') ?? 0;
      perPrayer[k].add(t[k].add(Duration(minutes: off)));
    }
  }
  var allOk = true;
  for (var k = 0; k < 5; k++) {
    final id = k + 1;
    final today = perPrayer[k].first;
    final ok = await scheduleAdhanTimes(
        id,
        'صلاة ${prayerNames[k]}',
        'حان الآن موعد صلاة ${prayerNames[k]}، حيّ على الصلاة',
        await adhanSound(id),
        perPrayer[k]);
    await p.setInt('rt$id', today.hour * 60 + today.minute);
    await p.setBool('rt${id}on', ok);
    if (!ok) allOk = false;
  }
  return allOk;
}

/// يُستدعى عند فتح التطبيق: يجدد جدولة الأذان لـ 30 يومًا قادمة.
Future<void> refreshAllPrayers() async {
  final p = await SharedPreferences.getInstance();
  if (p.getBool('auto_loc') ?? false) {
    await autoUpdatePrayerTimes();
    return;
  }
  for (var k = 0; k < 5; k++) {
    final id = k + 1;
    final m = p.getInt('rt$id');
    if (m != null && (p.getBool('rt${id}on') ?? false)) {
      await schedule(id, 'صلاة ${prayerNames[k]}',
          'حان الآن موعد صلاة ${prayerNames[k]}، حيّ على الصلاة',
          TimeOfDay(hour: m ~/ 60, minute: m % 60),
          sound: await adhanSound(id));
    }
  }
}

Future<void> cancelNotif(int id) async {
  try {
    await _np.cancel(id);
  } catch (_) {}
  try {
    await _adhanCh.invokeMethod('cancel', {'id': id});
  } catch (_) {}
}

// ---------------- التطبيق ----------------
/// يضبط مؤقت «صلِّ على النبي ﷺ» في كود أندرويد حسب الإعدادات المحفوظة.
Future<void> applySalawat() async {
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('sal_on') ?? false) {
      await _adhanCh.invokeMethod('salawatStart', {
        'interval': p.getInt('sal_int') ?? 15,
        'from': p.getInt('sal_from') ?? 360,
        'to': p.getInt('sal_to') ?? 1380,
        'sound': p.getBool('sal_sound') ?? false,
      });
    } else {
      await _adhanCh.invokeMethod('salawatStop');
    }
  } catch (_) {}
}

// ---------------- إعدادات عامة ----------------
final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
final adhkarScale = ValueNotifier<double>(1.0);
final hapticOn = ValueNotifier<bool>(true);
final remVer = ValueNotifier<int>(0); // لتحديث بطاقات التذكير بعد التعديل من الإعدادات

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final sp = await SharedPreferences.getInstance();
    final tm = sp.getString('theme_mode') ?? 'system';
    themeMode.value = tm == 'light'
        ? ThemeMode.light
        : tm == 'dark'
            ? ThemeMode.dark
            : ThemeMode.system;
    adhkarScale.value = sp.getDouble('adhkar_scale') ?? 1.0;
    hapticOn.value = sp.getBool('haptic_on') ?? true;
  } catch (_) {}
  try {
    await initNotif();
  } catch (_) {}
  try {
    await refreshAllPrayers();
  } catch (_) {}
  applySalawat();
  scheduleSpecialNotifs();
  scheduleWeatherNotifs(); // بدون await حتى لا يتأخر فتح التطبيق
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: themeMode,
        builder: (_, mode, __) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'المسبحة والأذكار',
        themeMode: mode,
        darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: const Color(0xFF0F766E)),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
            useMaterial3: true, colorSchemeSeed: const Color(0xFF0F766E)),
        home: const Shell(),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('المسبحة والأذكار'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'الإعدادات',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: IndexedStack(index: i, children: const [
            TasbeehPage(),
            PrayerPage(),
            AdhkarPage(),
            QuranPage(),
            TodayPage(),
            WeatherPage(),
            QiblaPage(),
          ]),
        ),
        Container(
          width: double.infinity,
          color: cs.secondaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(dedication,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13, color: cs.onSecondaryContainer, height: 1.5)),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => i = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.touch_app), label: 'المسبحة'),
          NavigationDestination(
              icon: Icon(Icons.access_time_filled), label: 'الصلاة'),
          NavigationDestination(
              icon: Icon(Icons.wb_twilight), label: 'الأذكار'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'المصحف'),
          NavigationDestination(icon: Icon(Icons.today), label: 'اليوم'),
          NavigationDestination(icon: Icon(Icons.cloud), label: 'الطقس'),
          NavigationDestination(icon: Icon(Icons.explore), label: 'القبلة'),
        ],
      ),
    );
  }
}

// ---------------- المسبحة ----------------
const dhikrs = [
  'سبحان الله',
  'الحمد لله',
  'الله أكبر',
  'لا إله إلا الله',
  'أستغفر الله',
  'أستغفر الله وأتوب إليه',
  'سبحان الله وبحمده',
  'سبحان الله العظيم',
  'سبحان الله وبحمده سبحان الله العظيم',
  'لا حول ولا قوة إلا بالله',
  'اللهم صل وسلم على نبينا محمد',
  'حسبي الله ونعم الوكيل',
];

class TasbeehPage extends StatefulWidget {
  const TasbeehPage({super.key});
  @override
  State<TasbeehPage> createState() => _TasbeehPageState();
}

class _TasbeehPageState extends State<TasbeehPage> {
  SharedPreferences? p;
  final c = List<int>.filled(dhikrs.length, 0);
  int sel = 0;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((v) {
      p = v;
      if (!mounted) return;
      setState(() {
        for (var k = 0; k < c.length; k++) {
          c[k] = v.getInt('c$k') ?? 0;
        }
        sel = (v.getInt('sel') ?? 0).clamp(0, dhikrs.length - 1);
      });
    });
  }

  int get total => c.fold(0, (a, b) => a + b);

  static String _dayKey(DateTime d) =>
      'd_${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  void tap() {
    if (hapticOn.value) HapticFeedback.lightImpact();
    setState(() => c[sel]++);
    p?.setInt('c$sel', c[sel]);
    // إحصائيات لا تتأثر بالتصفير
    final dk = _dayKey(DateTime.now());
    p?.setInt(dk, (p?.getInt(dk) ?? 0) + 1);
    p?.setInt('life$sel', (p?.getInt('life$sel') ?? 0) + 1);
  }

  Widget _stats(ColorScheme cs) {
    final sp = p;
    if (sp == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final days = [
      for (var i = 6; i >= 0; i--)
        DateTime(now.year, now.month, now.day - i),
    ];
    final vals = [for (final d in days) sp.getInt(_dayKey(d)) ?? 0];
    final today = vals.last;
    final week = vals.fold<int>(0, (a, b) => a + b);
    final maxV = vals.fold<int>(1, (a, b) => a > b ? a : b);
    var top = -1, topV = 0;
    for (var k = 0; k < dhikrs.length; k++) {
      final v = sp.getInt('life$k') ?? 0;
      if (v > topV) {
        topV = v;
        top = k;
      }
    }
    const letters = ['ح', 'ن', 'ث', 'ر', 'خ', 'ج', 'س'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('إحصائياتك',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('اليوم: $today    •    آخر 7 أيام: $week'),
          if (top >= 0) Text('أكثر ذكر رددته: ${dhikrs[top]} ($topV)'),
          const SizedBox(height: 10),
          SizedBox(
            height: 70,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < 7; i++)
                  Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Container(
                      width: 22,
                      height: 4 + 44.0 * vals[i] / maxV,
                      decoration: BoxDecoration(
                          color: i == 6 ? cs.primary : cs.primaryContainer,
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    const SizedBox(height: 2),
                    Text(letters[days[i].weekday % 7],
                        style: const TextStyle(fontSize: 11)),
                  ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  void resetOne() {
    setState(() => c[sel] = 0);
    p?.setInt('c$sel', 0);
  }

  Future<void> resetAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تصفير كل الأذكار؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تصفير')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      for (var k = 0; k < c.length; k++) {
        c[k] = 0;
        p?.setInt('c$k', 0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SizedBox(
        height: 48,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: dhikrs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, k) => ChoiceChip(
            label: Text(c[k] > 0 ? '${dhikrs[k]} · ${c[k]}' : dhikrs[k]),
            selected: sel == k,
            onSelected: (_) {
              setState(() => sel = k);
              p?.setInt('sel', k);
            },
          ),
        ),
      ),
      const SizedBox(height: 20),
      Text(dhikrs[sel],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
      const SizedBox(height: 20),
      Center(
        child: SizedBox(
          width: 230,
          height: 230,
          child: FilledButton(
            onPressed: tap,
            style: FilledButton.styleFrom(shape: const CircleBorder()),
            child: Text('${c[sel]}', style: const TextStyle(fontSize: 64)),
          ),
        ),
      ),
      const SizedBox(height: 20),
      Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            Text('سبّحت بهذا الذكر: ${c[sel]} مرة',
                style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 4),
            Text('إجمالي كل الأذكار: $total',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      _stats(cs),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: resetOne,
            icon: const Icon(Icons.refresh),
            label: const Text('إعادة تعيين العدد'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: resetAll,
            icon: const Icon(Icons.delete_sweep),
            label: const Text('تصفير الكل'),
          ),
        ),
      ]),
    ]);
  }
}

// ---------------- التذكيرات ----------------
class ReminderTile extends StatefulWidget {
  final int id;
  final String title, body;
  final bool prayer;
  const ReminderTile(
      {super.key,
      required this.id,
      required this.title,
      required this.body,
      this.prayer = false});
  @override
  State<ReminderTile> createState() => _ReminderTileState();
}

class _ReminderTileState extends State<ReminderTile> {
  int? mins;
  bool on = false;
  bool silent = false;
  String get k => 'rt${widget.id}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        mins = p.getInt(k);
        on = p.getBool('${k}on') ?? false;
        silent = (p.getString('mode${widget.id}') ?? 'sound') == 'silent';
      });
    });
  }

  TimeOfDay _t(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60);

  Future<void> _toggleMode() async {
    final p = await SharedPreferences.getInstance();
    final nowSilent = !silent;
    await p.setString('mode${widget.id}', nowSilent ? 'silent' : 'sound');
    if (!mounted) return;
    setState(() => silent = nowSilent);
    if (on) {
      if (p.getBool('auto_loc') ?? false) {
        await autoUpdatePrayerTimes();
      } else if (mins != null) {
        await _set(mins!, true);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(nowSilent
            ? 'سيصلك تنبيه فقط بدون صوت الأذان'
            : 'سيعمل الأذان بالصوت')));
  }

  Future<void> _pick() async {
    final t = await showTimePicker(
        context: context, initialTime: mins == null ? TimeOfDay.now() : _t(mins!));
    if (t == null) return;
    await _set(t.hour * 60 + t.minute, true);
  }

  Future<void> _set(int m, bool enable) async {
    var ok = true;
    if (enable) {
      ok = await schedule(widget.id, widget.title, widget.body, _t(m),
          sound: widget.prayer ? await adhanSound(widget.id) : null);
    } else {
      await cancelNotif(widget.id);
    }
    final p = await SharedPreferences.getInstance();
    await p.setInt(k, m);
    await p.setBool('${k}on', enable && ok);
    if (!mounted) return;
    setState(() {
      mins = m;
      on = enable && ok;
    });
    if (enable && !ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 10),
          content: Text('تعذّر ضبط التذكير: $lastErr')));
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(on ? Icons.notifications_active : Icons.notifications_none),
          title: Text(widget.title),
          subtitle: Text(
              mins == null ? 'اضغط لتحديد الوقت' : _t(mins!).format(context)),
          onTap: _pick,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.prayer)
              IconButton(
                tooltip: silent ? 'تنبيه فقط (بدون أذان)' : 'أذان بالصوت',
                icon: Icon(silent ? Icons.notifications_off : Icons.volume_up),
                onPressed: _toggleMode,
              ),
            Switch(
              value: on,
              onChanged: (v) {
                if (v) {
                  mins == null ? _pick() : _set(mins!, true);
                } else {
                  _set(mins!, false);
                }
              },
            ),
          ]),
        ),
      );
}

// ---------------- مواعيد الصلاة ----------------
class PrayerPage extends StatefulWidget {
  const PrayerPage({super.key});
  static const names = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
  @override
  State<PrayerPage> createState() => _PrayerPageState();
}

class _PrayerPageState extends State<PrayerPage> {
  bool dua = true;
  bool busy = false;
  bool auto = false;
  bool hasLoc = false;
  bool special = true;
  bool battOk = true;
  String method = 'egyptian';
  int ver = 0;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        dua = p.getBool('dua_on') ?? true;
        auto = p.getBool('auto_loc') ?? false;
        hasLoc = p.getDouble('loc_lat') != null;
        method = p.getString('calc_method') ?? 'egyptian';
        special = p.getBool('special_on') ?? true;
      });
    });
    _checkBattery();
  }

  Future<void> _checkBattery() async {
    try {
      final v = await _adhanCh.invokeMethod<bool>('batteryIgnored');
      if (mounted) setState(() => battOk = v ?? true);
    } catch (_) {}
  }

  Future<void> _requestBattery() async {
    try {
      await _adhanCh.invokeMethod('requestBattery');
    } catch (_) {}
    await Future.delayed(const Duration(seconds: 2));
    _checkBattery();
  }

  Future<void> _testAdhan() async {
    try {
      final snd = await adhanSound(2);
      await _adhanCh.invokeMethod(
          'test', {'sound': snd.isEmpty ? 'adhan_normal' : snd});
      _msg('يعمل الأذان الآن. اضغط ✕ في الإشعار لإيقافه');
    } catch (e) {
      _msg('تعذّر تشغيل التجربة: $e');
    }
  }

  Future<void> _setSpecial(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('special_on', v);
    setState(() => special = v);
    await scheduleSpecialNotifs();
  }

  Future<void> _offsets() async {
    final p = await SharedPreferences.getInstance();
    final offs = [for (var k = 1; k <= 5; k++) p.getInt('off$k') ?? 0];
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('تعديل المواقيت بالدقائق'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text(
                  'لمطابقة مواقيت مسجدك أو الجالية: أضف أو أنقص دقائق من الوقت المحسوب.',
                  style: TextStyle(fontSize: 13, height: 1.5)),
              for (var k = 0; k < 5; k++)
                Row(children: [
                  Expanded(child: Text(PrayerPage.names[k])),
                  IconButton(
                      onPressed: () => setD(() => offs[k]--),
                      icon: const Icon(Icons.remove_circle_outline)),
                  SizedBox(
                      width: 44,
                      child: Text(offs[k] > 0 ? '+${offs[k]}' : '${offs[k]}',
                          textAlign: TextAlign.center)),
                  IconButton(
                      onPressed: () => setD(() => offs[k]++),
                      icon: const Icon(Icons.add_circle_outline)),
                ]),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    for (var k = 0; k < 5; k++) {
      await p.setInt('off${k + 1}', offs[k]);
    }
    if (p.getBool('auto_loc') ?? false) await autoUpdatePrayerTimes();
    if (!mounted) return;
    setState(() => ver++);
    _msg('تم تعديل المواقيت');
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(duration: const Duration(seconds: 6), content: Text(t)));
  }

  Future<void> _locate() async {
    setState(() => busy = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _msg('فعّل خدمة الموقع (GPS) من إعدادات الهاتف ثم أعد المحاولة');
        await Geolocator.openLocationSettings();
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied) {
        _msg('لازم تسمح للتطبيق بالوصول للموقع عشان نحدد المواقيت');
        return;
      }
      if (perm == LocationPermission.deniedForever) {
        _msg('الموقع مرفوض نهائيًا، فعّله من إعدادات التطبيق');
        await Geolocator.openAppSettings();
        return;
      }
      Position pos;
      try {
        pos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.low,
            timeLimit: const Duration(seconds: 25));
      } catch (_) {
        final last = await Geolocator.getLastKnownPosition();
        if (last == null) rethrow;
        pos = last;
      }
      final p = await SharedPreferences.getInstance();
      await p.setDouble('loc_lat', pos.latitude);
      await p.setDouble('loc_lng', pos.longitude);
      await p.setBool('auto_loc', true);
      final ok = await autoUpdatePrayerTimes();
      if (!mounted) return;
      setState(() {
        auto = true;
        hasLoc = true;
        ver++;
      });
      _msg(ok
          ? 'تم ضبط مواقيت الصلاة حسب موقعك'
          : 'تم حساب المواقيت لكن تعذّر ضبط بعض التنبيهات: $lastErr');
    } catch (e) {
      _msg('تعذّر تحديد الموقع: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _setAuto(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('auto_loc', v);
    if (v) await autoUpdatePrayerTimes();
    if (!mounted) return;
    setState(() {
      auto = v;
      ver++;
    });
  }

  Future<void> _setMethod(String? v) async {
    if (v == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('calc_method', v);
    if (auto) await autoUpdatePrayerTimes();
    if (!mounted) return;
    setState(() {
      method = v;
      ver++;
    });
  }

  Future<void> _toggleDua(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('dua_on', v);
    for (var k = 0; k < PrayerPage.names.length; k++) {
      final id = k + 1;
      final m = p.getInt('rt$id');
      if (m != null && (p.getBool('rt${id}on') ?? false)) {
        await schedule(id, 'صلاة ${PrayerPage.names[k]}',
            'حان الآن موعد صلاة ${PrayerPage.names[k]}، حيّ على الصلاة',
            TimeOfDay(hour: m ~/ 60, minute: m % 60),
            sound: await adhanSound(id));
      }
    }
    if (mounted) setState(() => dua = v);
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          NextPrayerCard(key: ValueKey('np$ver')),
          const SizedBox(height: 8),
          if (!battOk)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.battery_alert),
                title: const Text('وفّر الأذان من قتل البطارية'),
                subtitle: const Text(
                    'بعض الهواتف توقف التطبيق في الخلفية فيفوتك الأذان. اضغط واختر «سماح».'),
                onTap: _requestBattery,
              ),
            ),
          const Text('حدّد موقعك ليحسب التطبيق مواقيت الصلاة تلقائيًا، أو أدخل كل موعد بنفسك، وسيشغّل التطبيق الأذان في وقته يوميًا.',
              style: TextStyle(fontSize: 16, height: 1.6)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : _locate,
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                    label: Text(busy ? 'جارٍ تحديد الموقع...' : 'تحديد المواقيت من موقعي'),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: method,
                  decoration: const InputDecoration(
                      labelText: 'طريقة الحساب', border: OutlineInputBorder()),
                  items: [
                    for (final e in prayerMethods.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: _setMethod,
                ),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _offsets,
                      icon: const Icon(Icons.tune),
                      label: const Text('تعديل بالدقائق'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _testAdhan,
                      icon: const Icon(Icons.play_circle),
                      label: const Text('جرّب الأذان'),
                    ),
                  ),
                ]),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تنبيهات الجمعة والأيام المميزة'),
                  subtitle: const Text('الجمعة، الأيام البيض، رمضان، الأعياد'),
                  value: special,
                  onChanged: _setSpecial,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تحديث المواقيت تلقائيًا كل يوم'),
                  subtitle: const Text('الأذان يُجدول 30 يومًا، ويتجدد كلما فتحت التطبيق'),
                  value: auto,
                  onChanged: hasLoc ? _setAuto : null,
                ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.volunteer_activism),
              title: const Text('تشغيل الدعاء بعد الأذان'),
              value: dua,
              onChanged: _toggleDua,
            ),
          ),
          for (var k = 0; k < PrayerPage.names.length; k++)
            ReminderTile(
              key: ValueKey('t${k}_$ver'),
              id: k + 1,
              prayer: true,
              title: 'صلاة ${PrayerPage.names[k]}',
              body: 'حان الآن موعد صلاة ${PrayerPage.names[k]}، حيّ على الصلاة',
            ),
        ],
      );
}

// ---------------- أذكار الصباح والمساء ----------------
class Z {
  final String t;
  final int n;
  const Z(this.t, this.n);
}

const _both = [
  Z('اللهم أنت ربي لا إله إلا أنت، خلقتني وأنا عبدك، وأنا على عهدك ووعدك ما استطعت، أعوذ بك من شر ما صنعت، أبوء لك بنعمتك علي، وأبوء بذنبي فاغفر لي فإنه لا يغفر الذنوب إلا أنت.', 1),
  Z('بسم الله الذي لا يضر مع اسمه شيء في الأرض ولا في السماء وهو السميع العليم.', 3),
  Z('رضيت بالله ربًا، وبالإسلام دينًا، وبمحمد صلى الله عليه وسلم نبيًا.', 3),
  Z('اللهم عافني في بدني، اللهم عافني في سمعي، اللهم عافني في بصري، لا إله إلا أنت.', 3),
  Z('حسبي الله لا إله إلا هو عليه توكلت وهو رب العرش العظيم.', 7),
  Z('سبحان الله وبحمده.', 100),
  Z('أستغفر الله وأتوب إليه.', 100),
  Z('لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.', 10),
  Z('اللهم صل وسلم على نبينا محمد.', 10),
];

const _head = [
  Z('اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ ۗ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيمُ', 1),
  Z('قُلْ هُوَ اللَّهُ أَحَدٌ ۝ اللَّهُ الصَّمَدُ ۝ لَمْ يَلِدْ وَلَمْ يُولَدْ ۝ وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ', 3),
  Z('قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ ۝ مِن شَرِّ مَا خَلَقَ ۝ وَمِن شَرِّ غَاسِقٍ إِذَا وَقَبَ ۝ وَمِن شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ ۝ وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ', 3),
  Z('قُلْ أَعُوذُ بِرَبِّ النَّاسِ ۝ مَلِكِ النَّاسِ ۝ إِلَٰهِ النَّاسِ ۝ مِن شَرِّ الْوَسْوَاسِ الْخَنَّاسِ ۝ الَّذِي يُوَسْوِسُ فِي صُدُورِ النَّاسِ ۝ مِنَ الْجِنَّةِ وَالنَّاسِ', 3),
];

final morningZ = [
  ..._head,
  const Z('اللهم بك أصبحنا وبك أمسينا وبك نحيا وبك نموت وإليك النشور.', 1),
  ..._both,
];

final eveningZ = [
  ..._head,
  const Z('اللهم بك أمسينا وبك أصبحنا وبك نحيا وبك نموت وإليك المصير.', 1),
  const Z('أعوذ بكلمات الله التامات من شر ما خلق.', 3),
  ..._both,
];

const _baqarahEnd =
    'آمَنَ الرَّسُولُ بِمَا أُنزِلَ إِلَيْهِ مِن رَّبِّهِ وَالْمُؤْمِنُونَ ۚ كُلٌّ آمَنَ بِاللَّهِ وَمَلَائِكَتِهِ وَكُتُبِهِ وَرُسُلِهِ لَا نُفَرِّقُ بَيْنَ أَحَدٍ مِّن رُّسُلِهِ ۚ وَقَالُوا سَمِعْنَا وَأَطَعْنَا ۖ غُفْرَانَكَ رَبَّنَا وَإِلَيْكَ الْمَصِيرُ ۝ لَا يُكَلِّفُ اللَّهُ نَفْسًا إِلَّا وُسْعَهَا ۚ لَهَا مَا كَسَبَتْ وَعَلَيْهَا مَا اكْتَسَبَتْ ۗ رَبَّنَا لَا تُؤَاخِذْنَا إِن نَّسِينَا أَوْ أَخْطَأْنَا ۚ رَبَّنَا وَلَا تَحْمِلْ عَلَيْنَا إِصْرًا كَمَا حَمَلْتَهُ عَلَى الَّذِينَ مِن قَبْلِنَا ۚ رَبَّنَا وَلَا تُحَمِّلْنَا مَا لَا طَاقَةَ لَنَا بِهِ ۖ وَاعْفُ عَنَّا وَاغْفِرْ لَنَا وَارْحَمْنَا ۚ أَنتَ مَوْلَانَا فَانصُرْنَا عَلَى الْقَوْمِ الْكَافِرِينَ';

final afterPrayerZ = [
  const Z('أستغفر الله.', 3),
  const Z('اللهم أنت السلام ومنك السلام، تباركت يا ذا الجلال والإكرام.', 1),
  const Z('لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير، اللهم لا مانع لما أعطيت، ولا معطي لما منعت، ولا ينفع ذا الجد منك الجد.', 1),
  _head[0],
  Z(_head[1].t, 1),
  Z(_head[2].t, 1),
  Z(_head[3].t, 1),
  const Z('سبحان الله.', 33),
  const Z('الحمد لله.', 33),
  const Z('الله أكبر.', 33),
  const Z('لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير. (تمام المئة)', 1),
  const Z('اللهم أعني على ذكرك وشكرك وحسن عبادتك.', 1),
];

final sleepZ = [
  ..._head,
  const Z(_baqarahEnd, 1),
  const Z('باسمك ربي وضعت جنبي، وبك أرفعه، فإن أمسكت نفسي فارحمها، وإن أرسلتها فاحفظها بما تحفظ به عبادك الصالحين.', 1),
  const Z('اللهم إنك خلقت نفسي وأنت توفاها، لك مماتها ومحياها، إن أحييتها فاحفظها، وإن أمتها فاغفر لها، اللهم إني أسألك العافية.', 1),
  const Z('اللهم قني عذابك يوم تبعث عبادك.', 3),
  const Z('باسمك اللهم أموت وأحيا.', 1),
  const Z('سبحان الله.', 33),
  const Z('الحمد لله.', 33),
  const Z('الله أكبر.', 34),
  const Z('اللهم أسلمت نفسي إليك، وفوضت أمري إليك، ووجهت وجهي إليك، وألجأت ظهري إليك، رغبة ورهبة إليك، لا ملجأ ولا منجا منك إلا إليك، آمنت بكتابك الذي أنزلت، وبنبيك الذي أرسلت.', 1),
];

class AdhkarPage extends StatefulWidget {
  const AdhkarPage({super.key});
  @override
  State<AdhkarPage> createState() => _AdhkarPageState();
}

class _AdhkarPageState extends State<AdhkarPage> {
  int sel = 0; // 0 صباح، 1 مساء، 2 بعد الصلاة، 3 النوم
  late final List<List<Z>> lists = [morningZ, eveningZ, afterPrayerZ, sleepZ];
  late final List<List<int>> rem =
      lists.map((l) => l.map((e) => e.n).toList()).toList();
  static const names = ['أذكار الصباح', 'أذكار المساء', 'بعد الصلاة', 'أذكار النوم'];
  static const icons = [
    Icons.wb_sunny,
    Icons.nights_stay,
    Icons.mosque,
    Icons.bedtime
  ];
  static const reminderIds = [10, 11, null, 12];
  static const reminderTitles = [
    'تذكير أذكار الصباح',
    'تذكير أذكار المساء',
    '',
    'تذكير أذكار النوم'
  ];
  static const reminderBodies = [
    'حان وقت أذكار الصباح، لا تنسَ وِردك',
    'حان وقت أذكار المساء، لا تنسَ وِردك',
    '',
    'قبل أن تنام: لا تنسَ أذكار النوم'
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final list = lists[sel];
    final r = rem[sel];
    final rid = reminderIds[sel];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (var k = 0; k < names.length; k++)
          ChoiceChip(
            avatar: Icon(icons[k], size: 18),
            label: Text(names[k]),
            selected: sel == k,
            onSelected: (_) => setState(() => sel = k),
          ),
      ]),
      const SizedBox(height: 12),
      if (rid != null)
        ValueListenableBuilder<int>(
          valueListenable: remVer,
          builder: (_, v, __) => ReminderTile(
            key: ValueKey('rem${sel}_$v'),
            id: rid,
            title: reminderTitles[sel],
            body: reminderBodies[sel],
          ),
        ),
      const SizedBox(height: 8),
      const Text('اضغط على الذكر لتنقص عدّاده.',
          style: TextStyle(fontSize: 14)),
      const SizedBox(height: 8),
      for (var k = 0; k < list.length; k++)
        Card(
          color: r[k] == 0 ? cs.primaryContainer : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: r[k] == 0
                ? null
                : () {
                    if (hapticOn.value) HapticFeedback.selectionClick();
                    setState(() => r[k]--);
                  },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ValueListenableBuilder<double>(
                      valueListenable: adhkarScale,
                      builder: (_, sc, __) => Text(list[k].t,
                          style: TextStyle(fontSize: 19 * sc, height: 1.9)),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Text('التكرار: ${list[k].n}'),
                      const Spacer(),
                      r[k] == 0
                          ? Icon(Icons.check_circle, color: cs.primary)
                          : CircleAvatar(
                              radius: 16, child: Text('${r[k]}')),
                    ]),
                  ]),
            ),
          ),
        ),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        onPressed: () => setState(() {
          rem[sel] = list.map((e) => e.n).toList();
        }),
        icon: const Icon(Icons.refresh),
        label: const Text('إعادة تعيين الأذكار'),
      ),
    ]);
  }
}

// ---------------- الإعدادات ----------------
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool dua = true;
  bool special = true;
  bool battOk = true;
  bool? notifOk;
  bool salOn = false;
  bool salSound = false;
  int salInt = 15;
  int salFrom = 360;
  int salTo = 1380;
  final Map<int, int?> remMins = {};
  final Map<int, bool> remOn = {};

  // تذكيرات الأذكار: المعرّف، الاسم، نص الإشعار
  static const _rems = [
    [10, 'أذكار الصباح', 'تذكير أذكار الصباح', 'حان وقت أذكار الصباح، لا تنسَ وِردك'],
    [11, 'أذكار المساء', 'تذكير أذكار المساء', 'حان وقت أذكار المساء، لا تنسَ وِردك'],
    [12, 'أذكار النوم', 'تذكير أذكار النوم', 'قبل أن تنام: لا تنسَ أذكار النوم'],
  ];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        dua = p.getBool('dua_on') ?? true;
        special = p.getBool('special_on') ?? true;
        salOn = p.getBool('sal_on') ?? false;
        salSound = p.getBool('sal_sound') ?? false;
        salInt = p.getInt('sal_int') ?? 15;
        salFrom = p.getInt('sal_from') ?? 360;
        salTo = p.getInt('sal_to') ?? 1380;
        for (final r in _rems) {
          final id = r[0] as int;
          remMins[id] = p.getInt('rt$id');
          remOn[id] = p.getBool('rt${id}on') ?? false;
        }
      });
    });
    _checkBattery();
    _checkNotif();
  }

  Future<void> _saveSal() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('sal_on', salOn);
    await p.setBool('sal_sound', salSound);
    await p.setInt('sal_int', salInt);
    await p.setInt('sal_from', salFrom);
    await p.setInt('sal_to', salTo);
    await applySalawat();
  }

  Future<void> _pickSalTime(bool from) async {
    final cur = from ? salFrom : salTo;
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60));
    if (t == null) return;
    setState(() {
      if (from) {
        salFrom = t.hour * 60 + t.minute;
      } else {
        salTo = t.hour * 60 + t.minute;
      }
    });
    await _saveSal();
  }

  Future<void> _checkNotif() async {
    try {
      final v = await _android?.areNotificationsEnabled();
      if (mounted) setState(() => notifOk = v);
    } catch (_) {}
  }

  Future<void> _requestNotif() async {
    try {
      await _android?.requestNotificationsPermission();
    } catch (_) {}
    await Future.delayed(const Duration(seconds: 1));
    _checkNotif();
  }

  String _fmt(int? m) => m == null
      ? 'لم يُحدَّد وقت'
      : TimeOfDay(hour: m ~/ 60, minute: m % 60).format(context);

  Future<void> _setRem(List r, bool enable, {bool pickTime = false}) async {
    final id = r[0] as int;
    final p = await SharedPreferences.getInstance();
    var m = remMins[id];
    if (enable && (m == null || pickTime)) {
      final t = await showTimePicker(
          context: context,
          initialTime: m == null
              ? const TimeOfDay(hour: 6, minute: 0)
              : TimeOfDay(hour: m ~/ 60, minute: m % 60));
      if (t == null) return;
      m = t.hour * 60 + t.minute;
    }
    var ok = true;
    if (enable && m != null) {
      ok = await schedule(id, r[2] as String, r[3] as String,
          TimeOfDay(hour: m ~/ 60, minute: m % 60));
    } else {
      await cancelNotif(id);
    }
    if (m != null) await p.setInt('rt$id', m);
    await p.setBool('rt${id}on', enable && ok);
    if (!mounted) return;
    setState(() {
      remMins[id] = m;
      remOn[id] = enable && ok;
    });
    remVer.value++;
    if (enable && !ok) _msg('تعذّر ضبط التذكير: $lastErr');
  }

  Future<void> _allRems(bool enable) async {
    for (final r in _rems) {
      final id = r[0] as int;
      if (enable && remMins[id] == null) continue; // بدون وقت لا يُفعَّل
      await _setRem(r, enable);
    }
  }

  Future<void> _checkBattery() async {
    try {
      final v = await _adhanCh.invokeMethod<bool>('batteryIgnored');
      if (mounted) setState(() => battOk = v ?? true);
    } catch (_) {}
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
        child: Text(t,
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary)),
      );

  Future<void> _setTheme(ThemeMode m) async {
    themeMode.value = m;
    final p = await SharedPreferences.getInstance();
    await p.setString('theme_mode',
        m == ThemeMode.light ? 'light' : m == ThemeMode.dark ? 'dark' : 'system');
    if (mounted) setState(() {});
  }

  Future<void> _setScale(double v) async {
    adhkarScale.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setDouble('adhkar_scale', v);
    if (mounted) setState(() {});
  }

  Future<void> _setHaptic(bool v) async {
    hapticOn.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('haptic_on', v);
    if (mounted) setState(() {});
  }

  Future<void> _setDua(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('dua_on', v);
    setState(() => dua = v);
    await refreshAllPrayers();
    _msg(v ? 'سيُشغَّل الدعاء بعد الأذان' : 'الأذان بدون دعاء');
  }

  Future<void> _setSpecial(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('special_on', v);
    setState(() => special = v);
    await scheduleSpecialNotifs();
  }

  Future<void> _test() async {
    try {
      final snd = await adhanSound(2);
      await _adhanCh.invokeMethod(
          'test', {'sound': snd.isEmpty ? 'adhan_normal' : snd});
      _msg('يعمل الأذان الآن. اضغط ✕ في الإشعار لإيقافه');
    } catch (e) {
      _msg('تعذّر تشغيل التجربة: $e');
    }
  }

  Future<void> _battery() async {
    try {
      await _adhanCh.invokeMethod('requestBattery');
    } catch (_) {}
    await Future.delayed(const Duration(seconds: 2));
    _checkBattery();
  }

  Future<void> _resetStats() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح الإحصائيات؟'),
        content: const Text('سيتم مسح عدّاد الأيام وأكثر ذكر رددته.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('مسح')),
        ],
      ),
    );
    if (ok != true) return;
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().toList()) {
      if (k.startsWith('d_') || k.startsWith('life')) await p.remove(k);
    }
    _msg('تم مسح الإحصائيات (أعد فتح التطبيق لتحديث الشاشة)');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات'), centerTitle: true),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        _section('المظهر'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('وضع الألوان'),
              const SizedBox(height: 8),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('تلقائي'),
                      icon: Icon(Icons.brightness_auto)),
                  ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('نهاري'),
                      icon: Icon(Icons.light_mode)),
                  ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text('ليلي'),
                      icon: Icon(Icons.dark_mode)),
                ],
                selected: {themeMode.value},
                onSelectionChanged: (s) => _setTheme(s.first),
              ),
              const SizedBox(height: 16),
              Text('حجم خط الأذكار: ${(adhkarScale.value * 100).round()}٪'),
              Slider(
                value: adhkarScale.value,
                min: 0.8,
                max: 1.6,
                divisions: 8,
                label: '${(adhkarScale.value * 100).round()}٪',
                onChanged: (v) => _setScale(v),
              ),
              ValueListenableBuilder<double>(
                valueListenable: adhkarScale,
                builder: (_, sc, __) => Text(
                    'سبحان الله وبحمده، سبحان الله العظيم',
                    style: TextStyle(fontSize: 19 * sc, height: 1.8)),
              ),
            ]),
          ),
        ),
        _section('الأذان'),
        Card(
          child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Icons.volunteer_activism),
              title: const Text('تشغيل الدعاء بعد الأذان'),
              value: dua,
              onChanged: _setDua,
            ),
            ListTile(
              leading: const Icon(Icons.play_circle),
              title: const Text('جرّب الأذان الآن'),
              subtitle: const Text('للتأكد من الصوت والإشعار'),
              onTap: _test,
            ),
            ListTile(
              leading: Icon(battOk ? Icons.battery_full : Icons.battery_alert,
                  color: battOk ? null : Theme.of(context).colorScheme.error),
              title: const Text('استثناء من توفير البطارية'),
              subtitle: Text(battOk
                  ? 'مفعّل: الأذان محمي من إيقاف النظام'
                  : 'غير مفعّل: قد يفوتك الأذان، اضغط للتفعيل'),
              onTap: battOk ? null : _battery,
            ),
          ]),
        ),
        _section('تذكيرات الأذكار'),
        Card(
          child: Column(children: [
            if (notifOk == false)
              ListTile(
                leading: Icon(Icons.notifications_off,
                    color: Theme.of(context).colorScheme.error),
                title: const Text('إشعارات التطبيق مغلقة'),
                subtitle: const Text('لن تصلك أي تذكيرات. اضغط للسماح.'),
                onTap: _requestNotif,
              ),
            for (final r in _rems)
              SwitchListTile(
                secondary: Icon(remOn[r[0]] == true
                    ? Icons.notifications_active
                    : Icons.notifications_off_outlined),
                title: Text(r[1] as String),
                subtitle: Text(remOn[r[0]] == true
                    ? 'شغّال • ${_fmt(remMins[r[0]])}'
                    : 'متوقف • ${_fmt(remMins[r[0]])}'),
                value: remOn[r[0]] == true,
                onChanged: (v) => _setRem(r, v),
              ),
            Row(children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _allRems(true),
                  icon: const Icon(Icons.notifications_active),
                  label: const Text('تشغيل الكل'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _allRems(false),
                  icon: const Icon(Icons.notifications_off),
                  label: const Text('إيقاف الكل'),
                ),
              ),
            ]),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text('لتغيير وقت التذكير: افتح تبويب «الأذكار» واضغط على التذكير.',
                  style: TextStyle(fontSize: 12)),
            ),
          ]),
        ),
        _section('الصلاة على النبي ﷺ'),
        Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              secondary: const Icon(Icons.favorite),
              title: const Text('تذكير «صلِّ على محمد ﷺ»'),
              subtitle: Text(salOn
                  ? 'شغّال: ${salInt == 60 ? 'كل ساعة' : salInt == 1 ? 'كل دقيقة' : 'كل $salInt دقيقة'}'
                  : 'متوقف'),
              value: salOn,
              onChanged: (v) {
                setState(() => salOn = v);
                _saveSal();
              },
            ),
            if (salOn) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final m in const [1, 5, 10, 15, 30, 60])
                    ChoiceChip(
                      label: Text(m == 60
                          ? 'ساعة'
                          : m == 1
                              ? 'دقيقة'
                              : '$m دقيقة'),
                      selected: salInt == m,
                      onSelected: (_) {
                        setState(() => salInt = m);
                        _saveSal();
                      },
                    ),
                ]),
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('يبدأ من الساعة'),
                trailing: Text(TimeOfDay(hour: salFrom ~/ 60, minute: salFrom % 60)
                    .format(context)),
                onTap: () => _pickSalTime(true),
              ),
              ListTile(
                leading: const Icon(Icons.bedtime),
                title: const Text('يتوقف عند الساعة'),
                trailing: Text(TimeOfDay(hour: salTo ~/ 60, minute: salTo % 60)
                    .format(context)),
                onTap: () => _pickSalTime(false),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.volume_up),
                title: const Text('تنبيه بصوت'),
                subtitle: const Text('إيقافه يعني اهتزازًا وإشعارًا صامتًا'),
                value: salSound,
                onChanged: (v) {
                  setState(() => salSound = v);
                  _saveSal();
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(
                    'التكرار كل دقيقة يستهلك البطارية، وقد يؤخره النظام قليلًا عند توفير الطاقة. استثناء التطبيق من توفير البطارية يحسّن الدقة.',
                    style: TextStyle(fontSize: 12, height: 1.5)),
              ),
            ],
          ]),
        ),
        _section('التنبيهات'),
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.event),
            title: const Text('تنبيهات الجمعة والأيام المميزة'),
            subtitle: const Text('الجمعة، الأيام البيض، رمضان، الأعياد'),
            value: special,
            onChanged: _setSpecial,
          ),
        ),
        _section('المسبحة'),
        Card(
          child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Icons.vibration),
              title: const Text('الاهتزاز عند الضغط'),
              value: hapticOn.value,
              onChanged: _setHaptic,
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('مسح الإحصائيات'),
              onTap: _resetStats,
            ),
          ]),
        ),
        _section('عن التطبيق'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(dedication,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.7)),
          ),
        ),
        const SizedBox(height: 4),
        const Center(child: Text('المسبحة والأذكار • الإصدار 1.0')),
        const SizedBox(height: 12),
        const Text(
            'إعدادات المواقيت (الموقع وطريقة الحساب وتعديل الدقائق) في تبويب «الصلاة»، وإعدادات الطقس في تبويب «الطقس».',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.6)),
      ]),
    );
  }
}
