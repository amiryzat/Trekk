package com.amiryzat.fakebank

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Bundle

/**
 * Test tool only: posts whatever made-up alert it is given, the way a bank app would.
 * adb shell "am start -n com.amiryzat.fakebank.ryt/com.amiryzat.fakebank.PostActivity --ei id 1 --es title 'T' --es text 'RM1.00 ...'"
 */
class PostActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("pay", "Payments", NotificationManager.IMPORTANCE_DEFAULT))
        intent.getStringExtra("text")?.let { text ->
            manager.notify(intent.getIntExtra("id", 1), Notification.Builder(this, "pay")
                .setSmallIcon(android.R.drawable.ic_dialog_info).setContentTitle(intent.getStringExtra("title")).setContentText(text)
                .apply { intent.getLongExtra("when", 0).takeIf { it > 0 }?.let(::setWhen) }.build())
        }
        finish()
    }
}
