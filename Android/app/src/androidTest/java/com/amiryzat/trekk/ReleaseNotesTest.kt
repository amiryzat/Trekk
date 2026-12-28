package com.amiryzat.trekk

import android.app.Notification
import android.app.NotificationManager
import org.junit.Assert.*
import org.junit.Test
import java.io.File

class ReleaseNotesTest : PretendScreen() {
    @Test fun acknowledgesSkippedReleasesAndUsesConciseNotification() {
        server.add("reader@example.com", password, "reader")
        logIn("reader@example.com")
        val build = context.packageManager.getPackageInfo(context.packageName, 0).longVersionCode
        val manager = context.getSystemService(NotificationManager::class.java)
        val expected = ReleaseNotes.presentation(context)!!.releases.take(3).map { it.build }
        assertEquals(3, expected.size)
        val keys = listOf("trekk.update.acknowledged", "trekk.update.build", "trekk.appearance")
        val saved = prefs.all.filterKeys { it in keys }
        try {
            for (appearance in listOf("dark", "light")) {
                prefs.edit().putString("trekk.appearance", appearance).putLong(keys[0], expected.last() - 1).commit()
                open()
                sees("What's New")
                sees("Continue")
                val file = File(context.getExternalFilesDir(null), "whats-new-$appearance.png")
                phone.uiAutomation.takeScreenshot().let { image ->
                    file.outputStream().use { image.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
                }
                val notes = ReleaseNotes.presentation(context, prefs)!!
                assertEquals(expected, notes.releases.map { it.build })
                tap("Continue")
                open()
                assertNull(find("Continue"))
            }
            prefs.edit().putLong(keys[1], build - 1).commit()
            Notices.updated(context)
            val notice = manager.activeNotifications.single { it.id == "updated".hashCode() }.notification
            assertEquals("Trekk updated", notice.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString())
            assertEquals("Build $build is ready to use.", notice.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString())
            notice.contentIntent.send()
            sees("Home")
            Thread.sleep(600)
            assertNull(find("What's New"))
            assertNull(find("Continue"))
        } finally {
            manager.cancel("updated".hashCode())
            prefs.edit().apply {
                keys.forEach { key ->
                    when (val value = saved[key]) {
                        is Long -> putLong(key, value)
                        is String -> putString(key, value)
                        else -> remove(key)
                    }
                }
            }.commit()
        }
    }
}
