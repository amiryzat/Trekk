package com.amiryzat.trekk

import android.content.Context
import org.json.JSONArray

internal data class ReleaseNotes(val build: Long, val version: String, val sections: List<Pair<String, List<String>>>) {
    val summary: String get() = (listOf("Build $build") + sections.map { (heading, entries) ->
        val label = when (heading) {
            "New features" -> if (entries.size == 1) "feature" else "features"
            "Improvements" -> if (entries.size == 1) "improvement" else "improvements"
            else -> if (entries.size == 1) "fix" else "fixes"
        }
        "${entries.size} $label"
    }).joinToString(" · ")

    companion object {
        fun current(context: Context): ReleaseNotes? {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            val releases = runCatching {
                context.assets.open("releases.json").bufferedReader().use { JSONArray(it.readText()) }
            }.getOrNull() ?: return null
            for (index in 0 until releases.length()) {
                val release = releases.optJSONObject(index) ?: continue
                if (release.optLong("androidBuild") != info.longVersionCode || release.optString("androidVersion") != info.versionName) continue
                val sections = listOf("features" to "New features", "improvements" to "Improvements", "fixes" to "Fixes").mapNotNull { (key, heading) ->
                    val entries = release.optJSONArray(key) ?: return@mapNotNull null
                    if (entries.length() == 0) null else heading to List(entries.length()) { entries.getString(it) }
                }
                return ReleaseNotes(info.longVersionCode, info.versionName.orEmpty(), sections)
            }
            return null
        }
    }
}
