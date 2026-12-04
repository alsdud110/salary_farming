package com.salaryfarming.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 홈 화면 위젯 데이터(lib/home_widget_sync.dart widgetDays)를 저장하고 위젯을 다시 그린다.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "salary_farming/widget")
            .setMethodCallHandler { call, result ->
                val json = call.arguments as? String
                if (call.method != "update" || json == null) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                HarvestWidget.save(this, json)
                result.success(null)
            }
    }
}
