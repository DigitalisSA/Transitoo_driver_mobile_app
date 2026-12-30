package com.example.driver_app

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppUpdatePlugin.registerWith(flutterEngine, this)
        UpdateDownloadPlugin.registerWith(flutterEngine, this)
    }

    override fun onDestroy() {
        // If the activity is truly finishing (swipe-away / back-exit), the
        // Dart download dies with the engine — stop the download service so
        // no stale progress notification lingers. The .part file survives;
        // the download resumes on next launch. The location background
        // service is untouched (it manages its own lifecycle).
        if (isFinishing) {
            stopService(Intent(this, UpdateDownloadService::class.java))
        }
        super.onDestroy()
    }
}