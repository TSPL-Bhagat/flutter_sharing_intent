package com.techind.flutter_sharing_intent

import android.content.Context
import org.json.JSONArray
import java.io.File
import java.util.UUID

/**
 * Shares that were saved by [SilentShareActivity] while the app was not showing. Each share is
 * one small JSON file in the app's private files directory; the plugin hands them to Dart the
 * next time the app is on screen and deletes them.
 */
internal object PendingShares {
  private const val DIR = "fsi_pending"

  private fun dir(context: Context) = File(context.filesDir, DIR)

  fun store(context: Context, items: JSONArray) {
    val dir = dir(context).apply { mkdirs() }
    // Written to a temp name first, so a reader never sees half a file.
    val name = "${System.currentTimeMillis()}-${UUID.randomUUID()}"
    val tmp = File(dir, "$name.tmp")
    tmp.writeText(items.toString())
    if (!tmp.renameTo(File(dir, "$name.json"))) tmp.delete()
  }

  /** Reads and removes every pending share, oldest first. Call from one thread at a time. */
  fun drain(context: Context): List<JSONArray> {
    val files = dir(context).listFiles { f -> f.name.endsWith(".json") }?.sortedBy { it.name } ?: return emptyList()
    return files.mapNotNull { file ->
      try {
        JSONArray(file.readText())
      } catch (e: Exception) {
        null // corrupt file: drop it below
      } finally {
        file.delete()
      }
    }
  }
}
