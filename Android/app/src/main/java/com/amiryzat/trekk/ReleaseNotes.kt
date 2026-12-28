package com.amiryzat.trekk

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray

internal data class ReleaseNotes(val build: Long, val version: String, val sections: List<Pair<String, List<String>>>) {
    data class Presentation(val build: Long, val version: String, val releases: List<ReleaseNotes>)

    companion object {
        private const val acknowledgement = "trekk.update.acknowledged"
        private const val updateBuild = "trekk.update.build"

        fun acknowledge(prefs: SharedPreferences, build: Long) {
            prefs.edit().putLong(acknowledgement, maxOf(build, prefs.getLong(acknowledgement, 0))).apply()
        }

        fun seedAcknowledgement(context: Context, prefs: SharedPreferences) {
            if (prefs.contains(acknowledgement)) return
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            val current = info.longVersionCode
            val previous = prefs.getLong(updateBuild, 0).takeIf { it in 1 until current }
            val baseline = previous ?: if (info.firstInstallTime < info.lastUpdateTime) {
                // Older builds didn't record an acknowledgement. Offer the installed release on upgrade.
                current - 1
            } else current
            acknowledge(prefs, baseline)
        }

        fun presentation(context: Context, prefs: SharedPreferences? = null): Presentation? {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            val entries = runCatching {
                context.assets.open("releases.json").bufferedReader().use { JSONArray(it.readText()) }
            }.getOrNull() ?: return null
            val releases = (0 until entries.length()).mapNotNull { index ->
                val release = entries.optJSONObject(index) ?: return@mapNotNull null
                val number = release.optLong("androidBuild")
                val version = release.optString("androidVersion")
                if (number <= 0 || version.isBlank()) return@mapNotNull null
                val sections = listOf("features" to "New features", "improvements" to "Improvements", "fixes" to "Fixes").mapNotNull { (key, heading) ->
                    val items = release.optJSONArray(key) ?: return@mapNotNull null
                    if (items.length() == 0) null else heading to List(items.length()) { items.optString(it) }
                }
                ReleaseNotes(number, version, sections)
            }
            return presentation(releases, info.versionName.orEmpty(), info.longVersionCode, prefs?.getLong(acknowledgement, 0) ?: 0)
        }

        fun presentation(entries: List<ReleaseNotes>, version: String, build: Long, after: Long): Presentation? {
            if (build <= after) return null
            val current = entries.firstOrNull { it.build == build && it.version == version } ?: return null
            val earlier = entries.filter { it.build > after && it.build < build }.sortedByDescending { it.build }
            return Presentation(build, version, listOf(current) + earlier)
        }
    }
}
