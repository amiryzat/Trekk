package com.amiryzat.trekk

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Before

/** Trekk as the user sees it, read and tapped through Android's accessibility tree. */
open class PretendScreen : PretendPhone() {
    val phone = InstrumentationRegistry.getInstrumentation()
    var app: Activity? = null

    fun nodes(): List<AccessibilityNodeInfo> {
        phone.uiAutomation.clearCache() // or it answers with what was there before
        val all = mutableListOf<AccessibilityNodeInfo>()
        fun add(node: AccessibilityNodeInfo?) { node ?: return; if (node.isVisibleToUser) all += node; for (i in 0 until node.childCount) add(node.getChild(i)) }
        for (window in phone.uiAutomation.windows) if (window.root?.packageName == context.packageName) add(window.root)
        return all
    }
    fun AccessibilityNodeInfo.says(words: String) = text?.toString() == words || contentDescription?.toString() == words
    fun find(words: String) = nodes().firstOrNull { it.says(words) }
    fun sees(words: String): AccessibilityNodeInfo {
        repeat(100) { find(words)?.let { return it }; Thread.sleep(100) }
        throw AssertionError("“$words” isn't on screen. There is: ${nodes().mapNotNull { it.text ?: it.contentDescription }}")
    }
    /** Waits for one that can be tapped: while pages slide, the old one is there too. */
    fun tap(words: String) {
        repeat(100) {
            for (found in nodes()) if (found.says(words)) {
                var node: AccessibilityNodeInfo? = found
                while (node != null && !node.isClickable) node = node.parent
                if (node?.isEnabled == true && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return Thread.sleep(900)
            }
            Thread.sleep(100)
        }
        throw AssertionError("“$words” can't be tapped. There is: ${nodes().mapNotNull { it.text ?: it.contentDescription }}")
    }
    fun type(field: String, words: String) {
        var node = sees(field)
        while (!node.isEditable) node = node.parent
        assertTrue(node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, words) })); Thread.sleep(200)
    }
    /** A new activity decides again what to show, from what was saved. */
    fun open() { close(); app = phone.startActivitySync(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)); Thread.sleep(1000) }
    fun close() { app?.let { phone.runOnMainSync { it.finish() }; phone.waitForIdleSync() }; app = null }
    fun back() { phone.uiAutomation.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK); Thread.sleep(900) }

    /** As on the day Trekk was installed. */
    @Before fun installed() {
        // Only ReleaseNotesTest starts from an earlier acknowledged build.
        ReleaseNotes.acknowledge(prefs, context.packageManager.getPackageInfo(context.packageName, 0).longVersionCode)
        phone.uiAutomation.serviceInfo = phone.uiAutomation.serviceInfo.apply { flags = flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS }
        phone.uiAutomation.grantRuntimePermission(context.packageName, "android.permission.POST_NOTIFICATIONS")
    }
    @After fun leave() = close()
}
