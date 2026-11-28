package com.lapak8new.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    createNotificationChannel()
    super.onCreate(savedInstanceState)
  }

  private fun createNotificationChannel() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

    val channel = NotificationChannel(
      "lapak8_notifications",
      "Notifikasi LAPAK8",
      NotificationManager.IMPORTANCE_HIGH,
    ).apply {
      description = "Pemberitahuan peminjaman dan persetujuan LAPAK8"
    }
    getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
  }
}
