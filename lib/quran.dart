import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// =====================================================================
// المصحف: النص بالرسم العثماني مع ألوان التجويد من واجهة Quran.com،
// والتفسير من مستودع tafsir_api (عبر jsDelivr). يُحفظ كل سورة محليًا
// بعد أول تحميل للقراءة بدون إنترنت.
// =====================================================================

const surahNames = [
  'الفاتحة', 'البقرة', 'آل عمران', 'النساء', 'المائدة', 'الأنعام', 'الأعراف',
  'الأنفال', 'التوبة', 'يونس', 'هود', 'يوسف', 'الرعد', 'إبراهيم', 'الحجر',
  'النحل', 'الإسراء', 'الكهف', 'مريم', 'طه', 'الأنبياء', 'الحج', 'المؤمنون',
  'النور', 'الفرقان', 'الشعراء', 'النمل', 'القصص', 'العنكبوت', 'الروم',
  'لقمان', 'السجدة', 'الأحزاب', 'سبأ', 'فاطر', 'يس', 'الصافات', 'ص', 'الزمر',
  'غافر', 'فصلت', 'الشورى', 'الزخرف', 'الدخان', 'الجاثية', 'الأحقاف', 'محمد',
  'الفتح', 'الحجرات', 'ق', 'الذاريات', 'الطور', 'النجم', 'القمر', 'الرحمن',
  'الواقعة', 'الحديد', 'المجادلة', 'الحشر', 'الممتحنة', 'الصف', 'الجمعة',
  'المنافقون', 'التغابن', 'الطلاق', 'التحريم', 'الملك', 'القلم', 'الحاقة',
  'المعارج', 'نوح', 'الجن', 'المزمل', 'المدثر', 'القيامة', 'الإنسان',
  'المرسلات', 'النبأ', 'النازعات', 'عبس', 'التكوير', 'الانفطار', 'المطففين',
  'الانشقاق', 'البروج', 'الطارق', 'الأعلى', 'الغاشية', 'الفجر', 'البلد',
  'الشمس', 'الليل', 'الضحى', 'الشرح', 'التين', 'العلق', 'القدر', 'البينة',
  'الزلزلة', 'العاديات', 'القارعة', 'التكاثر', 'العصر', 'الهمزة', 'الفيل',
  'قريش', 'الماعون', 'الكوثر', 'الكافرون', 'النصر', 'المسد', 'الإخلاص',
  'الفلق', 'الناس',
];

String arDigits(int n) {
  const d = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  return n.toString().split('').map((c) => d[int.parse(c)]).join();
}

// ---------- ألوان التجويد (نفس ألوان Quran.com) ----------
const _tajweedColors = <String, Color>{
  'ham_wasl': Color(0xFFAAAAAA),
  'slnt': Color(0xFFAAAAAA),
  'laam_shamsiyah': Color(0xFFAAAAAA),
  'madda_normal': Color(0xFF537FFF),
  'madda_permissible': Color(0xFF4050FF),
  'madda_necessary': Color(0xFF000EBC),
  'madda_obligatory': Color(0xFF2144C1),
  'qalqalah': Color(0xFFDD0008),
  'ikhfa_shafawi': Color(0xFFD500B7),
  'ikhfa': Color(0xFF9400A8),
  'idgham_shafawi': Color(0xFF58B800),
  'iqlab': Color(0xFF26BFFD),
  'idgham_ghunnah': Color(0xFF169777),
  'idgham_wo_ghunnah': Color(0xFF169200),
  'idgham_mutajanisayn': Color(0xFFA1A1A1),
  'idgham_mutaqaribayn': Color(0xFFA1A1A1),
  'ghunnah': Color(0xFFFF7E1E),
};

const _legendItems = <List<dynamic>>[
  ['حروف لا تُنطق (همزة الوصل، لام شمسية، ساكنة)', Color(0xFFAAAAAA)],
  ['مدّ طبيعي', Color(0xFF537FFF)],
  ['مدّ جائز (منفصل / عارض)', Color(0xFF4050FF)],
  ['مدّ واجب متصل', Color(0xFF2144C1)],
  ['مدّ لازم (6 حركات)', Color(0xFF000EBC)],
  ['قلقلة', Color(0xFFDD0008)],
  ['إخفاء', Color(0xFF9400A8)],
  ['إخفاء شفوي', Color(0xFFD500B7)],
  ['إدغام بغنة', Color(0xFF169777)],
  ['إدغام بلا غنة', Color(0xFF169200)],
  ['إدغام شفوي', Color(0xFF58B800)],
  ['إقلاب', Color(0xFF26BFFD)],
  ['غنّة', Color(0xFFFF7E1E)],
  ['إدغام متجانسين / متقاربين', Color(0xFFA1A1A1)],
];

// ---------- تحليل نص التجويد ----------
class Seg {
  final String t;
  final String? c;
  const Seg(this.t, this.c);
}

class ParsedVerse {
  final List<List<Seg>> words;
  final String? end;
  ParsedVerse(this.words, this.end);
}

final _tok = RegExp(
    r'''<tajweed class=["']?([a-z_]+)["']?>(.*?)</tajweed>|<span class=["']?end["']?>(.*?)</span>|<[^>]+>|([^<\s]+)|(\s+)''',
    dotAll: true);

ParsedVerse parseTajweed(String html) {
  final words = <List<Seg>>[];
  var cur = <Seg>[];
  String? end;
  void flush() {
    if (cur.isNotEmpty) {
      words.add(cur);
      cur = <Seg>[];
    }
  }

  for (final m in _tok.allMatches(html)) {
    if (m.group(1) != null) {
      cur.add(Seg(m.group(2) ?? '', m.group(1)));
    } else if (m.group(3) != null) {
      flush();
      end = m.group(3);
    } else if (m.group(4) != null) {
      cur.add(Seg(m.group(4)!, null));
    } else if (m.group(5) != null) {
      flush();
    }
  }
  flush();
  return ParsedVerse(words, end);
}

// ---------- الشبكة والتخزين ----------
Future<String> _httpGet(String url) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await c.getUrl(Uri.parse(url));
    req.headers.set('Accept', 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 40));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    return body;
  } finally {
    c.close();
  }
}

Directory? _cacheDir() {
  try {
    final d = Directory('${Directory.systemTemp.path}/quran_cache');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  } catch (_) {
    return null;
  }
}

File? _cacheFile(String name) {
  final d = _cacheDir();
  return d == null ? null : File('${d.path}/$name');
}

Future<String> httpGetText(String url) => _httpGet(url);
File? cacheFileFor(String name) => _cacheFile(name);

bool isSurahCached(int n) {
  try {
    return _cacheFile('q_$n.json')?.existsSync() ?? false;
  } catch (_) {
    return false;
  }
}

/// يرجع قائمة الآيات: كل آية {k, n, t, w:[{x, m}]}
Future<List<Map<String, dynamic>>> loadSurah(int n) async {
  final f = _cacheFile('q_$n.json');
  try {
    if (f != null && f.existsSync()) {
      final j = jsonDecode(await f.readAsString()) as List;
      if (j.isNotEmpty) return j.cast<Map<String, dynamic>>();
    }
  } catch (_) {}
  final out = <Map<String, dynamic>>[];
  var page = 1;
  while (true) {
    final body = await _httpGet(
        'https://api.quran.com/api/v4/verses/by_chapter/$n'
        '?words=true&language=en&word_fields=text_uthmani'
        '&fields=text_uthmani_tajweed&per_page=50&page=$page');
    final j = jsonDecode(body) as Map<String, dynamic>;
    final verses = (j['verses'] as List?) ?? const [];
    for (final v in verses) {
      final vm = v as Map<String, dynamic>;
      final words = <Map<String, String>>[];
      for (final w in (vm['words'] as List? ?? const [])) {
        final wm = w as Map<String, dynamic>;
        if (wm['char_type_name'] != 'word') continue;
        final tr = wm['translation'];
        words.add({
          'x': (wm['text_uthmani'] ?? wm['text'] ?? '').toString(),
          'm': tr is Map ? (tr['text'] ?? '').toString() : '',
        });
      }
      var t = (vm['text_uthmani_tajweed'] ?? '').toString();
      if (t.isEmpty) t = words.map((e) => e['x']).join(' ');
      out.add({
        'k': vm['verse_key'],
        'n': vm['verse_number'],
        't': t,
        'w': words,
      });
    }
    final next = (j['pagination'] as Map?)?['next_page'];
    if (next == null || verses.isEmpty) break;
    page = (next as num).toInt();
  }
  if (out.isEmpty) throw 'لم تصل بيانات السورة';
  try {
    await f?.writeAsString(jsonEncode(out));
  } catch (_) {}
  return out;
}

// ---------- التفسير ----------
class TafsirEd {
  final String slug, name;
  const TafsirEd(this.slug, this.name);
}

const tafsirEditions = [
  TafsirEd('ar-tafsir-muyassar', 'التفسير الميسر'),
  TafsirEd('ar-tafsir-as-saadi', 'تفسير السعدي'),
  TafsirEd('ar-tafsir-ibn-kathir', 'تفسير ابن كثير'),
  TafsirEd('ar-tafsir-al-tabari', 'تفسير الطبري'),
  TafsirEd('ar-tafseer-al-qurtubi', 'تفسير القرطبي'),
  TafsirEd('ar-tafsir-al-baghawi', 'تفسير البغوي'),
  TafsirEd('ar-tafsir-al-wasit', 'التفسير الوسيط'),
];

final _tafsirMem = <String, String>{};

String? _bestString(dynamic j) {
  if (j is String) return j;
  if (j is Map) {
    for (final k in ['text', 'tafsir', 'content']) {
      if (j[k] is String && (j[k] as String).trim().isNotEmpty) {
        return j[k] as String;
      }
    }
    String? best;
    for (final v in j.values) {
      final s = _bestString(v);
      if (s != null && (best == null || s.length > best.length)) best = s;
    }
    return best;
  }
  if (j is List) {
    String? best;
    for (final v in j) {
      final s = _bestString(v);
      if (s != null && (best == null || s.length > best.length)) best = s;
    }
    return best;
  }
  return null;
}

String _cleanHtml(String s) {
  return s
      .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>|</h\d>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

Future<String> loadTafsir(String slug, int surah, int ayah) async {
  final key = '$slug/$surah/$ayah';
  final mem = _tafsirMem[key];
  if (mem != null) return mem;
  final f = _cacheFile('t_${slug}_${surah}_$ayah.txt');
  try {
    if (f != null && f.existsSync()) {
      final t = await f.readAsString();
      if (t.isNotEmpty) return _tafsirMem[key] = t;
    }
  } catch (_) {}
  final body = await _httpGet(
      'https://cdn.jsdelivr.net/gh/spa5k/tafsir_api@main/tafsir/$slug/$surah/$ayah.json');
  final raw = _bestString(jsonDecode(body));
  final text = _cleanHtml(raw ?? '');
  if (text.isEmpty) throw 'لا يوجد تفسير لهذه الآية في هذا الكتاب';
  _tafsirMem[key] = text;
  try {
    await f?.writeAsString(text);
  } catch (_) {}
  return text;
}

// =====================================================================
// قائمة السور
// =====================================================================
class QuranPage extends StatefulWidget {
  const QuranPage({super.key});
  @override
  State<QuranPage> createState() => _QuranPageState();
}

class _QuranPageState extends State<QuranPage> {
  String q = '';
  int? last;
  final progress = ValueNotifier<int>(0);
  bool cancel = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => last = p.getInt('q_last'));
    });
  }

  Future<void> _open(int n) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => SurahReader(surah: n)));
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() => last = p.getInt('q_last'));
  }

  Future<void> _downloadAll() async {
    cancel = false;
    progress.value = 0;
    String? err;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('تحميل المصحف كاملًا'),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v / 114),
            const SizedBox(height: 10),
            Text('$v / 114 سورة'),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => cancel = true, child: const Text('إيقاف')),
        ],
      ),
    );
    for (var n = 1; n <= 114 && !cancel; n++) {
      if (!isSurahCached(n)) {
        try {
          await loadSurah(n);
        } catch (e) {
          err = '$e';
          break;
        }
        await Future.delayed(const Duration(milliseconds: 150));
      }
      progress.value = n;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err != null
            ? 'توقف التحميل: $err'
            : cancel
                ? 'تم إيقاف التحميل'
                : 'تم تحميل المصحف كاملًا للقراءة بدون إنترنت')));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = <int>[
      for (var i = 0; i < 114; i++)
        if (q.isEmpty ||
            surahNames[i].contains(q.trim()) ||
            '${i + 1}' == q.trim())
          i + 1,
    ];
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(
        decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'ابحث باسم السورة أو رقمها',
            border: OutlineInputBorder()),
        onChanged: (v) => setState(() => q = v),
      ),
      const SizedBox(height: 8),
      if (last != null)
        Card(
          color: cs.primaryContainer,
          child: ListTile(
            leading: const Icon(Icons.bookmark),
            title: Text('متابعة القراءة: سورة ${surahNames[last! - 1]}'),
            onTap: () => _open(last!),
          ),
        ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.download_for_offline),
          title: const Text('تحميل المصحف كاملًا للقراءة بدون إنترنت'),
          subtitle: const Text(
              'يحتاج إنترنت مرة واحدة. قد يمسحه النظام لو امتلأ التخزين.'),
          onTap: _downloadAll,
        ),
      ),
      for (final n in items)
        Card(
          child: ListTile(
            leading: CircleAvatar(
                backgroundColor: cs.primaryContainer,
                child: Text(arDigits(n),
                    style: TextStyle(
                        fontSize: 13, color: cs.onPrimaryContainer))),
            title: Text('سورة ${surahNames[n - 1]}',
                style: const TextStyle(fontSize: 18)),
            trailing: isSurahCached(n)
                ? const Icon(Icons.offline_pin, size: 18)
                : null,
            onTap: () => _open(n),
          ),
        ),
    ]);
  }
}

// =====================================================================
// شاشة قراءة السورة
// =====================================================================
class SurahReader extends StatefulWidget {
  final int surah;
  const SurahReader({super.key, required this.surah});
  @override
  State<SurahReader> createState() => _SurahReaderState();
}

class _SurahReaderState extends State<SurahReader> {
  List<Map<String, dynamic>>? verses;
  String? error;
  double scale = 1.0;
  bool tajweed = true;
  final ctrl = ScrollController();
  SharedPreferences? prefs;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    scale = prefs!.getDouble('quran_scale') ?? 1.0;
    tajweed = prefs!.getBool('quran_tajweed') ?? true;
    await prefs!.setInt('q_last', widget.surah);
    if (mounted) setState(() {});
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      error = null;
      verses = null;
    });
    try {
      final v = await loadSurah(widget.surah);
      if (!mounted) return;
      setState(() => verses = v);
      final off = prefs?.getDouble('q_off_${widget.surah}') ?? 0;
      if (off > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (ctrl.hasClients) {
            ctrl.jumpTo(off.clamp(0.0, ctrl.position.maxScrollExtent).toDouble());
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  void dispose() {
    if (ctrl.hasClients) {
      prefs?.setDouble('q_off_${widget.surah}', ctrl.offset);
    }
    ctrl.dispose();
    super.dispose();
  }

  void _setScale(double v) {
    v = v.clamp(0.7, 2.0);
    setState(() => scale = v);
    prefs?.setDouble('quran_scale', v);
  }

  void _legend() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ألوان التجويد'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in _legendItems)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                          color: e[1] as Color, shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(e[0] as String)),
                ]),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('حسنًا'))
        ],
      ),
    );
  }

  Future<void> _onWord(Map<String, dynamic> verse, int wordIndex) async {
    final words = (verse['w'] as List).cast<Map>();
    final w = wordIndex < words.length ? words[wordIndex] : null;
    final parsed = parseTajweed(verse['t'] as String);
    final plain = parsed.words.map((ws) => ws.map((s) => s.t).join()).toList();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => TafsirSheet(
        surah: widget.surah,
        ayah: (verse['n'] as num).toInt(),
        word: wordIndex < plain.length ? plain[wordIndex] : '',
        meaning: (w?['m'] ?? '').toString(),
        verseText: plain.join(' '),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = widget.surah;
    return Scaffold(
      appBar: AppBar(
        title: Text('سورة ${surahNames[n - 1]}'),
        actions: [
          IconButton(
              tooltip: 'تصغير الخط',
              icon: const Icon(Icons.text_decrease),
              onPressed: () => _setScale(scale - 0.1)),
          IconButton(
              tooltip: 'تكبير الخط',
              icon: const Icon(Icons.text_increase),
              onPressed: () => _setScale(scale + 0.1)),
          IconButton(
              tooltip: tajweed ? 'إيقاف ألوان التجويد' : 'تشغيل ألوان التجويد',
              icon: Icon(tajweed ? Icons.palette : Icons.palette_outlined),
              onPressed: () {
                setState(() => tajweed = !tajweed);
                prefs?.setBool('quran_tajweed', tajweed);
              }),
          IconButton(
              tooltip: 'دليل الألوان',
              icon: const Icon(Icons.info_outline),
              onPressed: _legend),
        ],
      ),
      body: error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.cloud_off, size: 48, color: cs.error),
                  const SizedBox(height: 12),
                  Text('تعذّر تحميل السورة، تأكد من الإنترنت\n($error)',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                ]),
              ),
            )
          : verses == null
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  controller: ctrl,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
                  itemCount: verses!.length + 1,
                  itemBuilder: (_, i) {
                    if (i == 0) return _header(cs, n);
                    final v = verses![i - 1];
                    return VerseView(
                      key: ValueKey('v${n}_$i'),
                      verse: v,
                      scale: scale,
                      tajweed: tajweed,
                      onWord: (wi) => _onWord(v, wi),
                    );
                  },
                ),
    );
  }

  Widget _header(ColorScheme cs, int n) => Column(children: [
        Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Center(
              child: Text('سورة ${surahNames[n - 1]}',
                  style: TextStyle(
                      fontSize: 24 * scale,
                      fontWeight: FontWeight.bold,
                      color: cs.onPrimaryContainer)),
            ),
          ),
        ),
        if (n != 1 && n != 9)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 28 * scale, height: 1.8)),
          ),
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text('اضغط على أي كلمة لعرض معناها وتفسير الآية',
              style: TextStyle(fontSize: 12)),
        ),
      ]);
}

// ---------- عرض الآية بالتجويد ----------
class VerseView extends StatefulWidget {
  final Map<String, dynamic> verse;
  final double scale;
  final bool tajweed;
  final Future<void> Function(int wordIndex) onWord;
  const VerseView({
    super.key,
    required this.verse,
    required this.scale,
    required this.tajweed,
    required this.onWord,
  });
  @override
  State<VerseView> createState() => _VerseViewState();
}

class _VerseViewState extends State<VerseView> {
  late final ParsedVerse parsed = parseTajweed(widget.verse['t'] as String);
  final List<TapGestureRecognizer> _recs = [];
  int? sel;

  void _disposeRecs() {
    for (final r in _recs) {
      r.dispose();
    }
    _recs.clear();
  }

  @override
  void dispose() {
    _disposeRecs();
    super.dispose();
  }

  Future<void> _tap(int i) async {
    setState(() => sel = i);
    await widget.onWord(i);
    if (mounted) setState(() => sel = null);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    _disposeRecs();
    final spans = <InlineSpan>[];
    for (var i = 0; i < parsed.words.length; i++) {
      final rec = TapGestureRecognizer()..onTap = () => _tap(i);
      _recs.add(rec);
      final bg = sel == i ? cs.primary.withOpacity(0.25) : null;
      for (final seg in parsed.words[i]) {
        final color =
            widget.tajweed && seg.c != null ? _tajweedColors[seg.c] : null;
        spans.add(TextSpan(
          text: seg.t,
          style: TextStyle(color: color, backgroundColor: bg),
          recognizer: rec,
        ));
      }
      spans.add(const TextSpan(text: ' '));
    }
    final vn = (widget.verse['n'] as num).toInt();
    spans.add(TextSpan(
      text: '﴿${arDigits(vn)}﴾',
      style: TextStyle(color: cs.primary, fontSize: 22 * widget.scale),
    ));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: RichText(
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.start,
        text: TextSpan(
          style: TextStyle(
              fontSize: 30 * widget.scale,
              height: 2.0,
              color: cs.onSurface),
          children: spans,
        ),
      ),
    );
  }
}

// ---------- نافذة المعنى والتفسير ----------
class TafsirSheet extends StatefulWidget {
  final int surah, ayah;
  final String word, meaning, verseText;
  const TafsirSheet({
    super.key,
    required this.surah,
    required this.ayah,
    required this.word,
    required this.meaning,
    required this.verseText,
  });
  @override
  State<TafsirSheet> createState() => _TafsirSheetState();
}

class _TafsirSheetState extends State<TafsirSheet> {
  int ed = 0;
  Future<String>? fut;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      ed = (p.getInt('tafsir_ed') ?? 0).clamp(0, tafsirEditions.length - 1);
      _reload();
    });
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      fut = loadTafsir(tafsirEditions[ed].slug, widget.surah, widget.ayah);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final h = MediaQuery.of(context).size.height * 0.78;
    return SizedBox(
      height: h,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Center(
          child: Text(widget.word,
              style: TextStyle(
                  fontSize: 38, color: cs.primary, height: 1.8)),
        ),
        if (widget.meaning.isNotEmpty)
          Center(
            child: Text('معنى الكلمة (إنجليزي): ${widget.meaning}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15)),
          ),
        const Divider(height: 24),
        Text('الآية ${arDigits(widget.ayah)} من سورة ${surahNames[widget.surah - 1]}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(widget.verseText,
            textDirection: TextDirection.rtl,
            style: const TextStyle(fontSize: 22, height: 1.9)),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: ed,
          decoration: const InputDecoration(
              labelText: 'كتاب التفسير', border: OutlineInputBorder()),
          items: [
            for (var i = 0; i < tafsirEditions.length; i++)
              DropdownMenuItem(value: i, child: Text(tafsirEditions[i].name)),
          ],
          onChanged: (v) async {
            if (v == null) return;
            ed = v;
            final p = await SharedPreferences.getInstance();
            await p.setInt('tafsir_ed', v);
            _reload();
          },
        ),
        const SizedBox(height: 12),
        const Text('التفسير يكون للآية كاملة، والمعنى أعلاه للكلمة المضغوطة.',
            style: TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        FutureBuilder<String>(
          future: fut,
          builder: (_, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return Column(children: [
                Text('تعذّر تحميل التفسير (${snap.error})',
                    style: TextStyle(color: cs.error)),
                TextButton(onPressed: _reload, child: const Text('إعادة المحاولة')),
              ]);
            }
            return SelectableText(snap.data ?? '',
                textDirection: TextDirection.rtl,
                style: const TextStyle(fontSize: 19, height: 2.0));
          },
        ),
      ]),
    );
  }
}
