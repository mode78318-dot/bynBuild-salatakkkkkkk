package com.sobh.tasbeeh

import android.content.Context
import android.content.Intent
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var sensorListener: SensorEventListener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "tasbeeh/adhan").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "scheduleList" -> {
                        val times = (call.argument<List<Number>>("times") ?: emptyList())
                            .map { it.toLong() }
                        AdhanScheduler.schedule(
                            applicationContext,
                            call.argument<Int>("id")!!,
                            times,
                            call.argument<String>("sound") ?: "",
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: ""
                        )
                        result.success(true)
                    }
                    "cancel" -> {
                        AdhanScheduler.cancel(applicationContext, call.argument<Int>("id")!!)
                        result.success(true)
                    }
                    "test" -> {
                        val svc = Intent(applicationContext, AdhanService::class.java)
                            .putExtra("sound", call.argument<String>("sound") ?: "adhan_normal")
                            .putExtra("title", "تجربة الأذان")
                            .putExtra("body", "هذه تجربة، اضغط ✕ لإيقاف الأذان")
                        if (Build.VERSION.SDK_INT >= 26) {
                            startForegroundService(svc)
                        } else {
                            startService(svc)
                        }
                        result.success(true)
                    }
                    "salawatStart" -> {
                        SalawatScheduler.start(
                            applicationContext,
                            call.argument<Int>("interval") ?: 15,
                            call.argument<Int>("from") ?: 360,
                            call.argument<Int>("to") ?: 1380,
                            call.argument<Boolean>("sound") ?: false
                        )
                        result.success(true)
                    }
                    "salawatStop" -> {
                        SalawatScheduler.stop(applicationContext)
                        result.success(true)
                    }
                    "batteryIgnored" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(
                            if (Build.VERSION.SDK_INT >= 23)
                                pm.isIgnoringBatteryOptimizations(packageName)
                            else true
                        )
                    }
                    "requestBattery" -> {
                        try {
                            val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                .setData(Uri.parse("package:$packageName"))
                            startActivity(i)
                        } catch (e: Exception) {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("adhan", e.toString(), null)
            }
        }

        // بوصلة القبلة: يبث اتجاه الهاتف (بالدرجات عن الشمال الحقيقي)
        EventChannel(messenger, "tasbeeh/compass").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
                    val sensor = sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
                    if (sensor == null) {
                        sink.error("nosensor", "لا يوجد حساس اتجاه في هذا الهاتف", null)
                        return
                    }
                    var decl = 0f
                    val m = args as? Map<*, *>
                    if (m != null) {
                        val lat = (m["lat"] as? Number)?.toFloat()
                        val lng = (m["lng"] as? Number)?.toFloat()
                        if (lat != null && lng != null) {
                            decl = GeomagneticField(lat, lng, 0f, System.currentTimeMillis())
                                .declination
                        }
                    }
                    val rot = FloatArray(9)
                    val ori = FloatArray(3)
                    val l = object : SensorEventListener {
                        override fun onSensorChanged(e: SensorEvent) {
                            SensorManager.getRotationMatrixFromVector(rot, e.values)
                            SensorManager.getOrientation(rot, ori)
                            var deg = Math.toDegrees(ori[0].toDouble()) + decl
                            deg = (deg + 360.0) % 360.0
                            sink.success(deg)
                        }

                        override fun onAccuracyChanged(s: Sensor?, a: Int) {}
                    }
                    sensorListener = l
                    sm.registerListener(l, sensor, SensorManager.SENSOR_DELAY_UI)
                }

                override fun onCancel(args: Any?) {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
                    sensorListener?.let { sm.unregisterListener(it) }
                    sensorListener = null
                }
            }
        )
    }
}
