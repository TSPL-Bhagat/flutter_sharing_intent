package com.techind.flutter_sharing_intent

import android.app.SearchManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import android.webkit.URLUtil
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.URLConnection

/**
 * The index is sent to Dart as an int, so the order is part of the contract with
 * `SharedMediaType` in `lib/model/sharing_file.dart`: only ever append.
 */
enum class MediaType {
  TEXT, URL, IMAGE, VIDEO, FILE, WEB_SEARCH, OTHER, CONTACT;
}

/** `<meta-data>` key that names a share target (see [ShareIntentParser.resolveTarget]). */
const val META_TARGET = "com.techind.flutter_sharing_intent.TARGET"

/**
 * Turns a share [Intent] into the JSON the Dart side reads. It needs only a [Context], so it
 * works both inside the plugin (app is open) and in [SilentShareActivity] (no Flutter engine).
 *
 * Reading the intent ([read]) is cheap and runs on the calling thread; [build] copies files and
 * must run on a background thread.
 *
 * @param persistent copy files into `filesDir` instead of the cache, for shares that may sit
 * for a long time before the app is opened (the OS may clear the cache at any moment).
 */
class ShareIntentParser(private val context: Context, private val persistent: Boolean = false) {

  /** What an intent carries, read without touching any file. */
  class Request internal constructor(
    val uris: List<Uri>,
    val texts: List<String>,
    internal val kind: Kind,
    internal val textFirst: Boolean,
    internal val title: String?,
  )

  internal enum class Kind { SEND, VIEW_FILE, VIEW_URL, WEB_SEARCH, SENDTO }

  /** Every file of a share failed to copy, so there is nothing to hand to the app. */
  class UnreadableShareException(message: String) : Exception(message)

  /** Returns null when [intent] is not something this plugin handles. */
  fun read(intent: Intent): Request? {
    return when (intent.action) {
      Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> {
        // text/* (or untyped) shares list the text first; media shares list files first.
        val textFirst = intent.type == null || intent.type?.startsWith("text") == true
        Request(getStreamUris(intent), getSharedTexts(intent), Kind.SEND, textFirst, getTitle(intent))
      }
      // "Open with" on a file (content:// or file:// data) arrives as a file, like a share.
      // Any other VIEW intent (https, custom scheme) is a link — produces MediaType.URL.
      Intent.ACTION_VIEW -> {
        val fileUri = intent.data?.takeIf { it.scheme == "content" || it.scheme == "file" }
        if (fileUri != null) {
          Request(listOf(fileUri), emptyList(), Kind.VIEW_FILE, false, null)
        } else {
          Request(emptyList(), listOfNotNull(intent.dataString), Kind.VIEW_URL, true, null)
        }
      }
      // `tel:` links opened through the dialer action arrive as a URL item.
      Intent.ACTION_DIAL -> {
        val data = intent.dataString
        if (data == null || intent.data?.scheme?.lowercase() != "tel") return null
        Request(emptyList(), listOf(data), Kind.VIEW_URL, true, null)
      }
      // "Compose to" links: mailto: / sms: / smsto:. The address arrives as a URL item, and the
      // subject (title) and body (a text item) that came with it are kept.
      Intent.ACTION_SENDTO -> {
        val data = intent.dataString
        if (data == null || intent.data?.scheme?.lowercase() !in COMPOSE_SCHEMES) return null
        Request(emptyList(), listOf(data) + getSharedTexts(intent), Kind.SENDTO, true, getTitle(intent))
      }
      // Explicit handler for web-search intents — produces MediaType.WEB_SEARCH.
      Intent.ACTION_WEB_SEARCH ->
        Request(emptyList(), listOfNotNull(intent.getStringExtra(SearchManager.QUERY)), Kind.WEB_SEARCH, true, null)
      else -> null
    }
  }

  /** Copies the files and builds the JSON. Blocking: call from a background thread. */
  fun build(request: Request, target: String? = null): JSONArray? {
    val items: List<JSONObject> = when (request.kind) {
      // `isViewAction` tells a link or file that was OPENED with the app (a VIEW / DIAL intent:
      // an app link, a deep link, "Open with") from one that was SHARED to it.
      Kind.VIEW_URL -> request.texts.map {
        JSONObject().put("value", it).put("type", MediaType.URL.ordinal).put("isViewAction", true)
      }
      Kind.WEB_SEARCH -> request.texts.map { JSONObject().put("value", it).put("type", MediaType.WEB_SEARCH.ordinal) }
      Kind.SENDTO -> request.texts.mapIndexed { i, text ->
        JSONObject().put("value", text).put("type", if (i == 0) MediaType.URL.ordinal else MediaType.TEXT.ordinal)
      }
      Kind.SEND, Kind.VIEW_FILE -> {
        val files = request.uris.mapNotNull { uriToJson(it) }
        if (request.kind == Kind.VIEW_FILE) files.forEach { it.put("isViewAction", true) }
        val texts = request.texts.map { text ->
          JSONObject().put("value", text).put("type", getTypeForTextAndUrl(text))
        }
        if (request.textFirst) texts + files else files + texts
      }
    }
    if (items.isEmpty()) {
      // Files were shared but none could be read: tell the app instead of staying silent.
      if (request.uris.isNotEmpty()) throw UnreadableShareException("None of the ${request.uris.size} shared file(s) could be read")
      return null
    }
    val merged = JSONArray()
    items.forEach { item ->
      request.title?.let { item.put("title", it) }
      target?.let { item.put("target", it) }
      merged.put(item)
    }
    return merged
  }

  // One failing item (revoked permission, unreadable provider, corrupt video, ...)
  // is skipped and logged instead of failing the whole share.
  private fun uriToJson(uri: Uri): JSONObject? {
    return try {
      val path = MyFileDirectory.getAbsolutePath(context, uri, persistent) ?: return null
      val mimeType = context.contentResolver.getType(uri)
        ?: URLConnection.guessContentTypeFromName(path)
      val type = getMediaType(path, mimeType)
      JSONObject()
        .put("value", path)
        .put("type", type.ordinal)
        .apply { mimeType?.let { put("mimeType", it) } }
        .apply { mediaIdOf(uri)?.let { put("mediaId", it) } }
        .apply { getThumbnail(path, type)?.let { put("thumbnail", it) } }
        .apply { getDuration(path, type)?.let { put("duration", it) } }
    } catch (e: Exception) {
      Log.w(TAG, "Skipping shared item that could not be read", e)
      FSILogger.log(context, "skipped shared item: $e", TAG)
      null
    }
  }

  private fun getStreamUris(intent: Intent): List<Uri> {
    return when (intent.action) {
      Intent.ACTION_SEND -> {
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
          intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
          @Suppress("DEPRECATION")
          intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }
        listOfNotNull(uri)
      }
      Intent.ACTION_SEND_MULTIPLE -> {
        val uris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
          intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
          @Suppress("DEPRECATION")
          intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }
        uris?.filterNotNull() ?: emptyList()
      }
      else -> emptyList()
    }
  }

  // EXTRA_TEXT is a CharSequence: apps such as Gmail, Docs and Keep send a
  // Spanned text, for which getStringExtra() returns null and the text would be lost.
  private fun getSharedTexts(intent: Intent): List<String> {
    val single = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
    if (single != null) return if (single.isEmpty()) emptyList() else listOf(single)
    return intent.getCharSequenceArrayListExtra(Intent.EXTRA_TEXT)
      ?.mapNotNull { it?.toString()?.takeIf { text -> text.isNotEmpty() } }
      ?: emptyList()
  }

  // Chrome, Firefox, Samsung Internet and most apps put the page title in EXTRA_SUBJECT and
  // the link in EXTRA_TEXT. EXTRA_TITLE is the (rarer) title meant for the share preview.
  private fun getTitle(intent: Intent): String? {
    val subject = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()
      ?: intent.getCharSequenceExtra(Intent.EXTRA_TITLE)?.toString()
    return subject?.trim()?.takeIf { it.isNotEmpty() }
  }

  /**
   * The share target the intent came in through. Declare an `<activity-alias>` per target and
   * give each a `<meta-data android:name="com.techind.flutter_sharing_intent.TARGET"
   * android:value="notes"/>`. Null for the plain activity.
   */
  fun resolveTarget(intent: Intent?, activity: ComponentName?): String? {
    val pm = context.packageManager
    for (component in listOfNotNull(intent?.component, activity).distinct()) {
      val value = try {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
          pm.getActivityInfo(component, PackageManager.ComponentInfoFlags.of(PackageManager.GET_META_DATA.toLong()))
        } else {
          @Suppress("DEPRECATION")
          pm.getActivityInfo(component, PackageManager.GET_META_DATA)
        }
        info.metaData?.getString(META_TARGET)
      } catch (e: Exception) {
        null
      }
      if (!value.isNullOrBlank()) return value
    }
    return null
  }

  private fun getThumbnail(path: String, type: MediaType): String? {
    if (type != MediaType.VIDEO) return null // get video thumbnail only

    return try {
      val videoFile = File(path)
      val bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        ThumbnailUtils.createVideoThumbnail(videoFile, Size(512, 384), null)
      } else {
        @Suppress("DEPRECATION")
        ThumbnailUtils.createVideoThumbnail(path, MediaStore.Video.Thumbnails.MINI_KIND)
      } ?: return null
      val targetFile = MyFileDirectory.newCacheFile(context, "${videoFile.name}.png", persistent)
      try {
        FileOutputStream(targetFile).use { out -> bitmap.compress(Bitmap.CompressFormat.PNG, 100, out) }
      } finally {
        bitmap.recycle()
      }
      targetFile.path
    } catch (e: Exception) {
      Log.w(TAG, "Could not create video thumbnail", e)
      null
    }
  }

  private fun getDuration(path: String, type: MediaType): Long? {
    if (type != MediaType.VIDEO) return null // get duration for video only
    val retriever = MediaMetadataRetriever()
    return try {
      retriever.setDataSource(path)
      retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
    } catch (e: Exception) {
      Log.w(TAG, "Could not read video duration", e)
      null
    } finally {
      retriever.release()
    }
  }

  companion object {
    private const val TAG = "ShareIntentParser"

    private val COMPOSE_SCHEMES = setOf("mailto", "sms", "smsto")

    private val CONTACT_MIME_TYPES = setOf("text/x-vcard", "text/vcard", "text/directory", "text/directory;profile=vcard")

    // To get type for text and url only
    // It will return MediaType.URL.ordinal if text is valid url other will return MediaType.TEXT.ordinal
    @JvmStatic
    fun getTypeForTextAndUrl(value: String?): Int =
      if (value == null || !URLUtil.isValidUrl(value)) MediaType.TEXT.ordinal else MediaType.URL.ordinal

    // Called only for files shared via EXTRA_STREAM (not inline text or URL intents).
    // Text-MIME files (e.g. .txt / "text/plain") are classified as FILE so callers
    // receive a resolvable path rather than a null text payload; inline text is
    // handled by getSharedTexts() and URL/web-search by read() directly.
    // [mimeType] (from the ContentResolver) wins over a guess from the file name,
    // which matters for files saved without an extension.
    // vCards (what the Contacts app shares) are CONTACT.
    @JvmStatic
    fun getMediaType(path: String?, mimeType: String? = null): MediaType {
      val resolved = (mimeType ?: path?.let { URLConnection.guessContentTypeFromName(it) })?.lowercase()
      return when {
        resolved?.startsWith("image") == true -> MediaType.IMAGE
        resolved?.startsWith("video") == true -> MediaType.VIDEO
        resolved != null && resolved in CONTACT_MIME_TYPES -> MediaType.CONTACT
        // The extension is not in the platform's table, and some senders label a .vcf generically.
        path?.endsWith(".vcf", ignoreCase = true) == true -> MediaType.CONTACT
        else -> MediaType.FILE
      }
    }

    /**
     * The media library id behind a shared uri, or null when it is not a library item.
     *
     *  - `content://media/external/images/media/1234` (MediaStore)       -> "1234"
     *  - `content://com.android.providers.media.documents/document/image:1234` -> "1234"
     *  - `content://media/picker/0/com.android.providers.media.photopicker/media/1234` -> "1234"
     */
    @JvmStatic
    fun mediaIdOf(uri: Uri): String? {
      val authority = uri.authority ?: return null
      if (uri.scheme != "content") return null
      return try {
        when {
          authority == "media" -> uri.lastPathSegment?.takeIf { it.isNotEmpty() && it.all(Char::isDigit) }
          authority == "com.android.providers.media.documents" ->
            DocumentsContract.getDocumentId(uri).substringAfter(':', "").takeIf { it.isNotEmpty() && it.all(Char::isDigit) }
          else -> null
        }
      } catch (e: Exception) {
        null
      }
    }
  }
}
