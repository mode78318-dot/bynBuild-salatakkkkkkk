import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'hijri.dart';
import 'quran.dart' show arDigits, cacheFileFor, httpGetText;

// =====================================================================
// صفحة «اليوم»: حديث من صحيح البخاري + حدث في مثل هذا اليوم + موقف
// من حياة الصحابة. التواريخ الهجرية جدولية تقريبية (قد تختلف يومًا).
// =====================================================================

class HistEvent {
  final int month, day; // day = 0 يعني: «في هذا الشهر»
  final String year, title, text;
  const HistEvent(this.month, this.day, this.year, this.title, this.text);
}

const histEvents = <HistEvent>[
  HistEvent(1, 1, '17هـ', 'بداية التقويم الهجري',
      'اعتمد أمير المؤمنين عمر بن الخطاب رضي الله عنه التقويم الهجري في خلافته، وجعل بدايته هجرة النبي ﷺ من مكة إلى المدينة، وبدأ السنة بشهر محرم.'),
  HistEvent(1, 10, '', 'يوم عاشوراء',
      'صامه النبي ﷺ لما قدم المدينة وقال: «نحن أحق بموسى منكم» وأمر بصيامه، شكرًا لله على نجاة موسى عليه السلام. (رواه البخاري ومسلم)'),
  HistEvent(1, 0, '7هـ', 'غزوة خيبر',
      'في المحرم من السنة السابعة فتح الله على المسلمين حصون خيبر، وفيها أعطى النبي ﷺ الراية لعلي رضي الله عنه.'),
  HistEvent(3, 0, '1هـ', 'الهجرة النبوية',
      'في ربيع الأول من السنة الأولى خرج النبي ﷺ مع أبي بكر من غار ثور إلى المدينة، وقال لصاحبه في الغار: «لا تحزن إن الله معنا».'),
  HistEvent(3, 12, '', 'مولد النبي ﷺ',
      'وُلد النبي ﷺ عام الفيل، واشتُهر أن ذلك في 12 ربيع الأول، والأقوال في تحديد اليوم متعددة.'),
  HistEvent(3, 12, '1هـ', 'وصول النبي ﷺ إلى المدينة',
      'وصل النبي ﷺ مهاجرًا إلى قباء ثم المدينة، على قول ابن إسحاق أنه كان يوم الاثنين 12 ربيع الأول، واستقبله أهلها بالفرح.'),
  HistEvent(3, 12, '11هـ', 'وفاة النبي ﷺ',
      'توفي رسول الله ﷺ يوم الاثنين على أشهر الأقوال في 12 ربيع الأول من السنة 11هـ. وقال أبو بكر رضي الله عنه: «من كان يعبد محمدًا فإن محمدًا قد مات، ومن كان يعبد الله فإن الله حي لا يموت». (البخاري)'),
  HistEvent(5, 0, '8هـ', 'غزوة مؤتة',
      'في جمادى الأولى استشهد الأمراء الثلاثة: زيد بن حارثة، ثم جعفر بن أبي طالب، ثم عبد الله بن رواحة رضي الله عنهم، وأخذ الراية خالد بن الوليد فسمّاه النبي ﷺ سيف الله. (البخاري)'),
  HistEvent(6, 22, '13هـ', 'وفاة أبي بكر الصديق',
      'توفي الخليفة الأول أبو بكر الصديق رضي الله عنه على أشهر الأقوال في 22 جمادى الآخرة من السنة 13هـ، وكانت خلافته سنتين وأشهرًا جمع فيها القرآن وثبّت الدولة بعد وفاة النبي ﷺ.'),
  HistEvent(7, 0, '9هـ', 'غزوة تبوك',
      'في رجب خرج النبي ﷺ بجيش العُسرة إلى تبوك، وجهّز عثمان بن عفان رضي الله عنه جزءًا كبيرًا من الجيش بماله.'),
  HistEvent(7, 0, '15هـ', 'معركة اليرموك',
      'في رجب على أشهر الأقوال انتصر المسلمون على الروم في اليرموك بقيادة خالد بن الوليد وأبي عبيدة بن الجراح رضي الله عنهما، وكان فتحًا لبلاد الشام.'),
  HistEvent(7, 27, '', 'الإسراء والمعراج',
      'اشتُهر أن الإسراء والمعراج كان ليلة 27 رجب، ولا يوجد دليل قاطع على تحديد ليلته. وفي المعراج فُرضت الصلوات الخمس. (البخاري)'),
  HistEvent(8, 0, '2هـ', 'تحويل القبلة',
      'في شعبان من السنة الثانية على أرجح الأقوال أُمر النبي ﷺ والمسلمون بالتوجه في الصلاة إلى الكعبة بدل بيت المقدس، فنزل قوله تعالى: {فول وجهك شطر المسجد الحرام}.'),
  HistEvent(9, 17, '2هـ', 'غزوة بدر الكبرى',
      'في 17 رمضان انتصر المسلمون، وهم نحو ثلاثمائة وبضعة عشر رجلًا، على جيش قريش الذي بلغ نحو ألف مقاتل، وسُمّي اليوم «يوم الفرقان».'),
  HistEvent(9, 17, '40هـ', 'ضرب علي بن أبي طالب',
      'ضرب عبد الرحمن بن ملجم عليًّا رضي الله عنه فجر 17 رمضان وهو خارج إلى الصلاة، وتوفي بعد أيام.'),
  HistEvent(9, 20, '8هـ', 'فتح مكة',
      'دخل النبي ﷺ مكة فاتحًا على أشهر الأقوال في 20 رمضان، متواضعًا لله حتى كادت لحيته تمس راحلته، وعفا عن أهلها، وحطّم الأصنام حول الكعبة.'),
  HistEvent(9, 21, '40هـ', 'وفاة علي بن أبي طالب',
      'توفي أمير المؤمنين علي رضي الله عنه على أشهر الأقوال في 21 رمضان من السنة 40هـ، وهو رابع الخلفاء الراشدين وزوج فاطمة بنت رسول الله ﷺ.'),
  HistEvent(10, 7, '3هـ', 'غزوة أحد',
      'وقعت يوم السبت على أشهر الأقوال في 7 شوال، واستشهد فيها حمزة بن عبد المطلب ومصعب بن عمير وأنس بن النضر وغيرهم رضي الله عنهم.'),
  HistEvent(10, 0, '5هـ', 'غزوة الخندق',
      'في شوال حفر المسلمون الخندق حول المدينة بمشورة سلمان الفارسي رضي الله عنه، وردّ الله الأحزاب بريح وجنود لم يروها.'),
  HistEvent(11, 0, '6هـ', 'صلح الحديبية',
      'في ذي القعدة عقد النبي ﷺ صلح الحديبية مع قريش، ونزلت سورة الفتح: {إنا فتحنا لك فتحًا مبينًا}، وكان مقدمة لفتح مكة.'),
  HistEvent(12, 9, '10هـ', 'خطبة الوداع',
      'خطب النبي ﷺ في عرفة في حجة الوداع يوم عرفة، ونزل فيه قوله تعالى: {اليوم أكملت لكم دينكم وأتممت عليكم نعمتي}. (البخاري ومسلم)'),
  HistEvent(12, 18, '35هـ', 'استشهاد عثمان بن عفان',
      'استشهد ذو النورين عثمان بن عفان رضي الله عنه في الدار وهو يقرأ القرآن، على أشهر الأقوال في 18 ذي الحجة من السنة 35هـ.'),
  HistEvent(12, 26, '23هـ', 'طعن عمر بن الخطاب',
      'طعن أبو لؤلؤة المجوسي أمير المؤمنين عمر رضي الله عنه وهو يصلي الفجر، على أشهر الأقوال في 26 ذي الحجة 23هـ، ودُفن مع النبي ﷺ وأبي بكر مطلع المحرم من السنة 24هـ. (البخاري)'),
];

class Story {
  final String title, text, source;
  const Story(this.title, this.text, this.source);
}

const stories = <Story>[
  Story('أبو بكر ينفق ماله كله',
      'أمر النبي ﷺ بالصدقة، فجاء عمر بنصف ماله، وجاء أبو بكر بكل ما عنده، فسأله النبي ﷺ: «ما أبقيت لأهلك؟» قال: أبقيت لهم الله ورسوله.',
      'رواه أبو داود والترمذي'),
  Story('ثاني اثنين إذ هما في الغار',
      'قال أبو بكر وهما في الغار: لو أن أحدهم نظر إلى قدميه لأبصرنا. فقال النبي ﷺ: «ما ظنك يا أبا بكر باثنين الله ثالثهما؟» فاطمأن قلبه.',
      'متفق عليه'),
  Story('أبو طلحة وبستان بيرحاء',
      'لما نزلت: {لن تنالوا البر حتى تنفقوا مما تحبون} جاء أبو طلحة إلى النبي ﷺ وقال: أحب أموالي إلي بيرحاء، وهي صدقة لله. فقال له ﷺ: «بخ، ذلك مال رابح».',
      'رواه البخاري'),
  Story('كعب بن مالك وتوبة الله عليه',
      'تخلف كعب عن غزوة تبوك، وصدق في اعتذاره، وهُجر خمسين ليلة حتى ضاقت عليه الأرض بما رحبت، ثم نزلت توبته من الله، فبشّره النبي ﷺ بقوله: «أبشر بخير يوم مر عليك منذ ولدتك أمك».',
      'متفق عليه'),
  Story('مصعب بن عمير: من النعيم إلى الشهادة',
      'ترك مصعب نعيم مكة وهاجر مع النبي ﷺ، واستشهد يوم أحد ولم يجدوا ما يكفنونه به إلا نمرة قصيرة، إذا غطوا رأسه بدت رجلاه، وإذا غطوا رجليه بدا رأسه.',
      'رواه البخاري'),
  Story('أنس بن النضر: ريح الجنة',
      'يوم أحد قال أنس بن النضر: واهًا لريح الجنة، إني أجده دون أحد. ثم قاتل حتى قُتل، فما عرفته إلا أخته ببنانه.',
      'رواه البخاري'),
  Story('عمير بن الحمام يوم بدر',
      'سمع عمير النبي ﷺ يقول: «قوموا إلى جنة عرضها السماوات والأرض»، فقال: بخ بخ! وكان يأكل تمرات، فرمى بهنّ وقال: إنها لحياة طويلة إن حييت حتى آكلهن. فقاتل حتى قُتل.',
      'رواه مسلم'),
  Story('خبيب بن عدي: ركعتان قبل الشهادة',
      'أسره المشركون وأرادوا قتله، فطلب أن يصلي ركعتين، فكان أول من سنّ الركعتين عند القتل رضي الله عنه.',
      'رواه البخاري'),
  Story('بلال: أحدٌ أحد',
      'كان المشركون يعذبون بلالًا في حر مكة، وهو يقول: «أحد، أحد»، فاشتراه أبو بكر وأعتقه رضي الله عنهما.',
      'رواه أحمد وابن ماجه'),
  Story('سلمان الفارسي يبحث عن الحق',
      'خرج سلمان من فارس يبحث عن الدين الحق، وانتقل بين الرهبان والبلدان، وتحمل العبودية والغربة حتى وصل إلى النبي ﷺ فآمن به.',
      'رواه أحمد'),
  Story('عثمان وجيش العسرة',
      'جهّز عثمان رضي الله عنه جيش العسرة بمئات الإبل والأحلاس، فقال النبي ﷺ: «ما ضر عثمان ما عمل بعد اليوم».',
      'رواه الترمذي'),
  Story('عبد الرحمن بن عوف: دلوني على السوق',
      'لما هاجر إلى المدينة عرض عليه أخوه سعد بن الربيع نصف ماله، فقال: بارك الله لك في أهلك ومالك، دلوني على السوق. فعمل وربح وتصدق.',
      'رواه البخاري'),
  Story('خديجة رضي الله عنها تثبّت النبي ﷺ',
      'لما نزل الوحي وعاد النبي ﷺ خائفًا قالت له خديجة: «كلا والله ما يخزيك الله أبدًا، إنك لتصل الرحم وتحمل الكل وتكسب المعدوم وتقري الضيف وتعين على نوائب الحق».',
      'رواه البخاري'),
  Story('أسماء ذات النطاقين',
      'صنعت أسماء بنت أبي بكر زاد النبي ﷺ وأبي بكر في الهجرة، فلم تجد ما تربطه به فشقّت نطاقها نصفين، فسُمّيت ذات النطاقين.',
      'رواه البخاري'),
  Story('أبو عبيدة أمين الأمة',
      'قال النبي ﷺ: «لكل أمة أمين، وأمين هذه الأمة أبو عبيدة بن الجراح».',
      'رواه البخاري'),
  Story('زيد بن ثابت يجمع القرآن',
      'كلفه أبو بكر وعمر بجمع القرآن، فقال زيد: لو كلفوني نقل جبل ما كان أثقل عليّ. ثم تتبع القرآن يجمعه من العسب واللخاف وصدور الرجال حتى جمعه.',
      'رواه البخاري'),
  Story('أبو هريرة وحرصه على العلم',
      'كان أبو هريرة يلزم النبي ﷺ على شبع بطنه، لا يشغله تجارة ولا زرع، فحفظ من الحديث ما لم يحفظ غيره، وبارك الله في علمه.',
      'أصله في البخاري'),
  Story('جعفر بن أبي طالب أمام النجاشي',
      'قال جعفر للنجاشي: كنا قومًا أهل جاهلية نعبد الأصنام ونأكل الميتة، فبعث الله إلينا رسولًا نعرف صدقه وأمانته، فدعانا إلى توحيد الله... وتلا عليه سورة مريم فبكى النجاشي.',
      'رواه أحمد'),
  Story('عبد الله بن مسعود يجهر بالقرآن',
      'اجتمع الصحابة بمكة وقالوا: ما سمعت قريش هذا القرآن يُجهر لهم به. فقام ابن مسعود وقرأ سورة الرحمن عند الكعبة، وضربوه، فعاد وقال: ما كان أعداء الله أهون عليّ منهم الآن.',
      'ذكره ابن إسحاق في السيرة'),
];

// ---------- جلب الحديث ----------
const _hBase =
    'https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/ara-bukhari';

List<Map<String, dynamic>> _extractHadiths(dynamic j) {
  if (j is Map) {
    final h = j['hadiths'];
    if (h is List) {
      return h
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (j['text'] is String) return [Map<String, dynamic>.from(j)];
  }
  if (j is List) {
    return j
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return [];
}

Future<List<Map<String, dynamic>>> loadBukhariBook(int n) async {
  final f = cacheFileFor('h_sec_$n.json');
  try {
    if (f != null && f.existsSync()) {
      final l = _extractHadiths(jsonDecode(await f.readAsString()));
      if (l.isNotEmpty) return l;
    }
  } catch (_) {}
  final body = await httpGetText('$_hBase/sections/$n.json');
  final l = _extractHadiths(jsonDecode(body));
  if (l.isEmpty) throw 'لم تصل أحاديث هذا الكتاب';
  try {
    await f?.writeAsString(jsonEncode(l));
  } catch (_) {}
  return l;
}

Future<Map<String, dynamic>> loadBukhariHadith(int hnum) async {
  final f = cacheFileFor('h_$hnum.json');
  try {
    if (f != null && f.existsSync()) {
      final l = _extractHadiths(jsonDecode(await f.readAsString()));
      if (l.isNotEmpty) return l.first;
    }
  } catch (_) {}
  final body = await httpGetText('$_hBase/$hnum.json');
  final l = _extractHadiths(jsonDecode(body));
  if (l.isEmpty) throw 'لا يوجد حديث بهذا الرقم';
  try {
    await f?.writeAsString(jsonEncode(l.first));
  } catch (_) {}
  return l.first;
}

/// يجرب عدة أرقام لو لم يوجد الرقم المطلوب.
Future<Map<String, dynamic>> loadHadithNear(int start) async {
  Object? last;
  for (var i = 0; i < 6; i++) {
    try {
      return await loadBukhariHadith(start + i);
    } catch (e) {
      last = e;
    }
  }
  throw last ?? 'تعذّر تحميل الحديث';
}

const bukhariBooks = [
  'بدء الوحي', 'الإيمان', 'العلم', 'الوضوء', 'الغسل', 'الحيض', 'التيمم',
  'الصلاة', 'مواقيت الصلاة', 'الأذان', 'الجمعة', 'صلاة الخوف', 'العيدين',
  'الوتر', 'الاستسقاء', 'الكسوف', 'سجود القرآن', 'تقصير الصلاة', 'التهجد',
  'فضل الصلاة في مسجد مكة والمدينة', 'العمل في الصلاة', 'السهو', 'الجنائز',
  'الزكاة', 'الحج', 'العمرة', 'المحصر', 'جزاء الصيد', 'فضائل المدينة',
  'الصوم', 'صلاة التراويح', 'فضل ليلة القدر', 'الاعتكاف', 'البيوع', 'السلم',
  'الشفعة', 'الإجارة', 'الحوالات', 'الكفالة', 'الوكالة', 'المزارعة',
  'المساقاة', 'الاستقراض', 'الخصومات', 'اللقطة', 'المظالم', 'الشركة',
  'الرهن', 'العتق', 'المكاتب', 'الهبة', 'الشهادات', 'الصلح', 'الشروط',
  'الوصايا', 'الجهاد والسير', 'فرض الخمس', 'الجزية والموادعة', 'بدء الخلق',
  'أحاديث الأنبياء', 'المناقب', 'فضائل الصحابة', 'مناقب الأنصار', 'المغازي',
  'تفسير القرآن', 'فضائل القرآن', 'النكاح', 'الطلاق', 'النفقات', 'الأطعمة',
  'العقيقة', 'الذبائح والصيد', 'الأضاحي', 'الأشربة', 'المرضى', 'الطب',
  'اللباس', 'الأدب', 'الاستئذان', 'الدعوات', 'الرقاق', 'القدر',
  'الأيمان والنذور', 'كفارات الأيمان', 'الفرائض', 'الحدود', 'الديات',
  'استتابة المرتدين', 'الإكراه', 'الحيل', 'التعبير', 'الفتن', 'الأحكام',
  'التمني', 'أخبار الآحاد', 'الاعتصام بالكتاب والسنة', 'التوحيد',
];

// =====================================================================
class TodayPage extends StatefulWidget {
  const TodayPage({super.key});
  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  Future<Map<String, dynamic>>? hadith;
  int storyIdx = 0;
  int hadithNum = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(2020, 1, 1))
        .inDays;
    storyIdx = days % stories.length;
    hadithNum = (days * 7919) % 7000 + 1;
    hadith = loadHadithNear(hadithNum);
  }

  void _anotherHadith() {
    final n = math.Random().nextInt(7000) + 1;
    setState(() {
      hadithNum = n;
      hadith = loadHadithNear(n);
    });
  }

  List<HistEvent> _eventsFor(DateTime d, {bool monthLevel = false}) {
    final h = toHijri(d);
    return histEvents
        .where((e) => e.month == h.m && (monthLevel ? e.day == 0 : e.day == h.d))
        .toList();
  }

  Widget _eventTile(HistEvent e, ColorScheme cs) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.year.isEmpty ? e.title : '${e.title} (${e.year})',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.bold, color: cs.primary)),
          const SizedBox(height: 2),
          Text(e.text, style: const TextStyle(fontSize: 15, height: 1.7)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final today = _eventsFor(now);
    final month = _eventsFor(now, monthLevel: true);
    // أقرب أحداث قادمة محددة اليوم
    final upcoming = <MapEntry<int, HistEvent>>[];
    for (var i = 1; i <= 400 && upcoming.length < 3; i++) {
      final d = now.add(Duration(days: i));
      for (final e in _eventsFor(d)) {
        if (upcoming.length < 3) upcoming.add(MapEntry(i, e));
      }
    }
    final story = stories[storyIdx];
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Center(
            child: Text('${weekdayName(now)} • ${hijriText(now)}',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: cs.onPrimaryContainer)),
          ),
        ),
      ),
      // ----- حديث اليوم -----
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.auto_stories, color: cs.primary),
              const SizedBox(width: 8),
              const Text('حديث من صحيح البخاري',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 8),
            FutureBuilder<Map<String, dynamic>>(
              future: hadith,
              builder: (_, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()));
                }
                if (snap.hasError) {
                  return Column(children: [
                    Text('تعذّر تحميل الحديث، تأكد من الإنترنت (${snap.error})',
                        style: TextStyle(color: cs.error)),
                    TextButton(
                        onPressed: () => setState(
                            () => hadith = loadHadithNear(hadithNum)),
                        child: const Text('إعادة المحاولة')),
                  ]);
                }
                final h = snap.data!;
                final text = (h['text'] ?? '').toString();
                final hn = h['hadithnumber'] ?? h['arabicnumber'] ?? '';
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SelectableText(text,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(fontSize: 20, height: 2.0)),
                  const SizedBox(height: 6),
                  Text('صحيح البخاري • حديث رقم $hn',
                      style: const TextStyle(fontSize: 13)),
                  Row(children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(
                            text: '$text\n\nصحيح البخاري، حديث رقم $hn'));
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم النسخ')));
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('نسخ'),
                    ),
                    TextButton.icon(
                      onPressed: _anotherHadith,
                      icon: const Icon(Icons.shuffle, size: 18),
                      label: const Text('حديث آخر'),
                    ),
                  ]),
                ]);
              },
            ),
            const Divider(),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const BukhariPage())),
                icon: const Icon(Icons.menu_book),
                label: const Text('تصفح كتب صحيح البخاري'),
              ),
            ),
          ]),
        ),
      ),
      // ----- حدث في مثل هذا اليوم -----
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.history_edu, color: cs.primary),
              const SizedBox(width: 8),
              const Text('حدث في مثل هذا اليوم',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ]),
            if (today.isNotEmpty) ...[
              for (final e in today) _eventTile(e, cs),
            ] else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('لا يوجد حدث مسجّل لهذا اليوم بالتحديد.'),
              ),
            if (month.isNotEmpty) ...[
              const Divider(),
              Text('في هذا الشهر (${hijriMonths[toHijri(now).m - 1]})',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final e in month) _eventTile(e, cs),
            ],
            if (upcoming.isNotEmpty) ...[
              const Divider(),
              const Text('أحداث قادمة', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final u in upcoming)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event, size: 20),
                  title: Text(u.value.title),
                  subtitle: Text(
                      'بعد ${arDigits(u.key)} يومًا • ${u.value.day} ${hijriMonths[u.value.month - 1]}'),
                ),
            ],
            const Text('التواريخ الهجرية تقريبية، والأقوال في بعضها متعددة.',
                style: TextStyle(fontSize: 12)),
          ]),
        ),
      ),
      // ----- موقف تشجيعي -----
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.favorite, color: cs.primary),
              const SizedBox(width: 8),
              const Text('موقف من حياة الصحابة',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 8),
            Text(story.title,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold, color: cs.primary)),
            const SizedBox(height: 4),
            Text(story.text, style: const TextStyle(fontSize: 16, height: 1.8)),
            const SizedBox(height: 4),
            Text(story.source, style: const TextStyle(fontSize: 12)),
            TextButton.icon(
              onPressed: () =>
                  setState(() => storyIdx = (storyIdx + 1) % stories.length),
              icon: const Icon(Icons.navigate_next),
              label: const Text('موقف آخر'),
            ),
          ]),
        ),
      ),
    ]);
  }
}

// =====================================================================
// تصفح كتب صحيح البخاري
// =====================================================================
class BukhariPage extends StatefulWidget {
  const BukhariPage({super.key});
  @override
  State<BukhariPage> createState() => _BukhariPageState();
}

class _BukhariPageState extends State<BukhariPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final items = <int>[
      for (var i = 0; i < bukhariBooks.length; i++)
        if (q.isEmpty || bukhariBooks[i].contains(q.trim()) || '${i + 1}' == q.trim())
          i + 1,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('صحيح البخاري')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'ابحث باسم الكتاب أو رقمه',
              border: OutlineInputBorder()),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 8),
        for (final n in items)
          Card(
            child: ListTile(
              leading: CircleAvatar(
                  child: Text(arDigits(n), style: const TextStyle(fontSize: 12))),
              title: Text('كتاب ${bukhariBooks[n - 1]}'),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => BukhariBookPage(book: n))),
            ),
          ),
      ]),
    );
  }
}

class BukhariBookPage extends StatefulWidget {
  final int book;
  const BukhariBookPage({super.key, required this.book});
  @override
  State<BukhariBookPage> createState() => _BukhariBookPageState();
}

class _BukhariBookPageState extends State<BukhariBookPage> {
  late Future<List<Map<String, dynamic>>> fut = loadBukhariBook(widget.book);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('كتاب ${bukhariBooks[widget.book - 1]}')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: fut,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.cloud_off, size: 48, color: cs.error),
                  const SizedBox(height: 10),
                  Text('تعذّر تحميل الكتاب، تأكد من الإنترنت\n(${snap.error})',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  FilledButton(
                      onPressed: () => setState(
                          () => fut = loadBukhariBook(widget.book)),
                      child: const Text('إعادة المحاولة')),
                ]),
              ),
            );
          }
          final list = snap.data!;
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final h = list[i];
              final text = (h['text'] ?? '').toString();
              final hn = h['hadithnumber'] ?? h['arabicnumber'] ?? '';
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SelectableText(text,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(fontSize: 19, height: 2.0)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Text('حديث رقم $hn', style: const TextStyle(fontSize: 12)),
                      const Spacer(),
                      IconButton(
                        tooltip: 'نسخ',
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(
                              text: '$text\n\nصحيح البخاري، حديث رقم $hn'));
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('تم النسخ')));
                        },
                      ),
                    ]),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
