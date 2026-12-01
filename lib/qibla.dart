import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather.dart' show locateAndSave;

const _kaabaLat = 21.4225;
const _kaabaLng = 39.8262;

/// اتجاه القبلة بالدرجات من الشمال الحقيقي (0..360).
double qiblaBearing(double lat, double lng) {
  final p1 = lat * math.pi / 180;
  final p2 = _kaabaLat * math.pi / 180;
  final dl = (_kaabaLng - lng) * math.pi / 180;
  final y = math.sin(dl);
  final x = math.cos(p1) * math.tan(p2) - math.sin(p1) * math.cos(dl);
  final b = math.atan2(y, x) * 180 / math.pi;
  return (b + 360) % 360;
}

/// المسافة التقريبية إلى الكعبة بالكيلومتر.
double kaabaDistanceKm(double lat, double lng) {
  const r = 6371.0;
  final p1 = lat * math.pi / 180;
  final p2 = _kaabaLat * math.pi / 180;
  final dp = p2 - p1;
  final dl = (_kaabaLng - lng) * math.pi / 180;
  final a = math.pow(math.sin(dp / 2), 2) +
      math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 2 * r * math.asin(math.sqrt(a.toDouble()));
}

class QiblaPage extends StatefulWidget {
  const QiblaPage({super.key});
  @override
  State<QiblaPage> createState() => _QiblaPageState();
}

class _QiblaPageState extends State<QiblaPage> {
  static const _compass = EventChannel('tasbeeh/compass');
  StreamSubscription? _sub;
  double? lat, lng;
  double? heading;
  double smooth = 0;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    lat = p.getDouble('loc_lat');
    lng = p.getDouble('loc_lng');
    if (mounted) setState(() {});
    if (lat != null) _listen();
  }

  void _listen() {
    _sub?.cancel();
    _sub = _compass
        .receiveBroadcastStream({'lat': lat, 'lng': lng}).listen((v) {
      if (!mounted) return;
      final h = (v as num).toDouble();
      // تنعيم الحركة لتقليل الاهتزاز
      if (heading == null) {
        smooth = h;
      } else {
        var diff = h - smooth;
        while (diff > 180) {
          diff -= 360;
        }
        while (diff < -180) {
          diff += 360;
        }
        smooth = (smooth + diff * 0.25 + 360) % 360;
      }
      setState(() => heading = smooth);
    }, onError: (e) {
      if (mounted) {
        setState(() => error = 'تعذّر قراءة البوصلة: لا يوجد حساس اتجاه في هذا الهاتف');
      }
    });
  }

  Future<void> _locate() async {
    setState(() {
      busy = true;
      error = null;
    });
    final err = await locateAndSave();
    if (err != null) {
      if (mounted) {
        setState(() {
          busy = false;
          error = err;
        });
      }
      return;
    }
    await _load();
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final la = lat, ln = lng;
    final bearing = (la != null && ln != null) ? qiblaBearing(la, ln) : null;
    final h = heading;
    final aligned = bearing != null &&
        h != null &&
        (((bearing - h + 540) % 360) - 180).abs() < 5;
    return ListView(padding: const EdgeInsets.all(16), children: [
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
          label: Text(busy ? 'جارٍ تحديد الموقع...' : 'تحديد موقعي'),
        ),
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(error!, style: TextStyle(color: cs.error)),
        ),
      const SizedBox(height: 16),
      if (bearing == null)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('اضغط «تحديد موقعي» لحساب اتجاه القبلة.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
        )
      else ...[
        Center(
          child: SizedBox(
            width: 280,
            height: 280,
            child: Stack(alignment: Alignment.center, children: [
              // قرص البوصلة يدور عكس اتجاه الهاتف ليبقى الشمال ثابتًا
              Transform.rotate(
                angle: -(h ?? 0) * math.pi / 180,
                child: Stack(alignment: Alignment.center, children: [
                  Container(
                    width: 280,
                    height: 280,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cs.surfaceContainerHighest,
                      border: Border.all(color: cs.outline, width: 2),
                    ),
                  ),
                  Positioned(
                      top: 8,
                      child: Text('ش',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                              color: cs.error))),
                  const Positioned(bottom: 8, child: Text('ج')),
                  const Positioned(right: 10, child: Text('شرق')),
                  const Positioned(left: 10, child: Text('غرب')),
                  // سهم القبلة على القرص
                  Transform.rotate(
                    angle: bearing * math.pi / 180,
                    child: Icon(Icons.navigation,
                        size: 150,
                        color: aligned ? Colors.green : cs.primary),
                  ),
                ]),
              ),
              // علامة ثابتة أعلى الهاتف
              Positioned(
                  top: -4,
                  child: Icon(Icons.arrow_drop_down, size: 36, color: cs.tertiary)),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          color: aligned ? Colors.green.shade100 : cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Text(
                  aligned
                      ? 'أنت تواجه القبلة ✅'
                      : h == null
                          ? 'جارٍ قراءة البوصلة...'
                          : 'أدر هاتفك حتى يشير السهم لأعلى',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text('اتجاه القبلة: ${bearing.round()}° من الشمال'),
              Text('المسافة إلى الكعبة: ${kaabaDistanceKm(la!, ln!).round()} كم'),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
            'ضع الهاتف أفقيًا على كف يدك بعيدًا عن المعادن والمغناطيس. لو الاتجاه غير دقيق حرّك الهاتف على شكل رقم 8 لمعايرة البوصلة.',
            style: TextStyle(fontSize: 14, height: 1.6)),
      ],
    ]);
  }
}
