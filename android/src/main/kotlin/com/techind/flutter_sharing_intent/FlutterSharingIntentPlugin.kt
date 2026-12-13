package com.techind.flutter_sharing_intent

import android.app.SearchManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import android.webkit.URLUtil
import androidx.annotation.NonNull
import java.util.Objects
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.*
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.URLConnection

private const val EVENTS_CHANNEL_MEDIA = "flutter_sharing_intent/events-sharing"

// Set on an intent once it has been handled. The activity keeps returning its
// launch intent from getIntent() after a recreation (e.g. a uiMode / locale
// change), so without this marker the same share would be delivered again.
private const val EXTRA_CONSUMED = "com.techind.flutter_sharing_intent.CONSUMED"

/**
 **  Author - Bhagat Singh
 **  Contact - https://www.linkedin.com/in/bhagat-singh-79496a14b/
 **  Created On - 25/11/2022
 **  Purpose -  Created [FlutterSharingIntentPlugin] class to manage sharing intent
 */

class FlutterSharingIntentPlugin: FlutterPlugin, ActivityAware, MethodCallHandler,
  EventChannel.StreamHandler,
  PluginRegistry.NewIntentListener {
  private var TAG:String = javaClass.name

  /** To store initial & latest value when app is opened from background **/
  private var initialSharing: JSONArray? = null
  private var latestSharing: JSONArray? = null

  // The launch intent is processed on a background thread (copying a large video
  // can take seconds). While that runs, getInitialSharing() parks its Result in
  // [initialWaiter] and is answered as soon as processing finishes.
  private var initialLoading = false
  private var initialWaiter: Result? = null

  // Debounce duplicate intents from Samsung and other OEM launchers that
  // deliver the same intent more than once within a short window.
  private var lastIntentHash: Int = 0
  private var lastIntentTime: Long = 0

  /// The MethodChannel that will the communication between Flutter and native Android
  private lateinit var channel : MethodChannel
  private lateinit var eventChannel: EventChannel

  private var eventSinkSharing: EventChannel.EventSink? = null

  private var binding: ActivityPluginBinding? = null
  private lateinit var applicationContext: Context

  // Single thread keeps intents in arrival order.
  private var executor: ExecutorService? = null
  private val mainHandler by lazy { Handler(Looper.getMainLooper()) }
  private var detached = false

  /// To sel channel & event stream
  private fun setupCallbackChannels(binaryMessenger: BinaryMessenger) {
    channel = MethodChannel(binaryMessenger, "flutter_sharing_intent")
    channel.setMethodCallHandler(this)

    eventChannel = EventChannel(binaryMessenger, EVENTS_CHANNEL_MEDIA)
    eventChannel.setStreamHandler(this)

  }

  override fun onAttachedToEngine(@NonNull flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
    applicationContext = flutterPluginBinding.applicationContext
    detached = false
    executor = Executors.newSingleThreadExecutor().also { pool ->
      pool.execute { runCatching { MyFileDirectory.cleanup(applicationContext) } }
    }
    setupCallbackChannels(flutterPluginBinding.binaryMessenger)
  }

  override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
    when (call.method) {
      "getInitialSharing" -> {
        if (initialLoading) {
          // Launch intent is still being processed; answer when it is done.
          initialWaiter?.success(null)
          initialWaiter = result
        } else {
          val initial = initialSharing
          FSILogger.log(applicationContext, "getInitialSharing: returning ${initial?.length() ?: 0} item(s)", TAG)
          result.success(initial?.toString())
          /// Clear cache data to send only once
          initialSharing = null
          // Keep a newer warm share that arrived while the initial one was unread.
          if (latestSharing === initial) latestSharing = null
        }
      }
      "reset" -> {
        initialSharing = null
        latestSharing = null
        result.success(null)
      }
      "getDebugLogs" -> {
        result.success(FSILogger.readAll(applicationContext))
      }
      "clearDebugLogs" -> {
        FSILogger.clear(applicationContext)
        result.success(null)
      }
      "shareDebugLogs" -> {
        shareDebugLogsAsText(result)
      }
      else -> result.notImplemented()
    }
  }

  private fun shareDebugLogsAsText(result: Result) {
    val logs = FSILogger.readAll(applicationContext)
    if (logs.isEmpty()) {
      result.error("NO_LOGS", "No debug logs to share yet", null)
      return
    }
    val sendIntent = Intent(Intent.ACTION_SEND).apply {
      type = "text/plain"
      putExtra(Intent.EXTRA_TEXT, logs)
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    val chooser = Intent.createChooser(sendIntent, "Share debug logs").apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    (binding?.activity ?: applicationContext).startActivity(chooser)
    result.success(null)
  }

  override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
    detached = true
    executor?.shutdown()
    executor = null
    initialWaiter?.success(null)
    initialWaiter = null
    initialLoading = false
    channel.setMethodCallHandler(null)
    initialSharing = null
    latestSharing = null
    eventChannel.setStreamHandler(null)
  }

  private fun handleIntent(intent: Intent, initial: Boolean) {
    try {
      if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
      if (intent.getBooleanExtra(EXTRA_CONSUMED, false)) return

      // Everything that touches the (cheap) intent extras is read here on the
      // calling thread; only the file work is moved to the background.
      val job: (() -> JSONArray?)? = when (intent.action) {
        Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> {
          val uris = getStreamUris(intent)
          val texts = getSharedTexts(intent)
          // text/* (or untyped) shares list the text first; media shares list files first.
          val textFirst = intent.type == null || intent.type?.startsWith("text") == true
          if (isDuplicate(intent, uris, texts)) return
          ({ buildSharedItems(uris, texts, textFirst) })
        }
        // Explicit handler for URL intents — produces MediaType.URL.
        Intent.ACTION_VIEW -> {
          val data = intent.dataString
          if (isDuplicate(intent, emptyList(), listOfNotNull(data))) return
          ({ singleItem(data, MediaType.URL) })
        }
        // Explicit handler for web-search intents — produces MediaType.WEB_SEARCH.
        Intent.ACTION_WEB_SEARCH -> {
          val query = intent.getStringExtra(SearchManager.QUERY)
          if (isDuplicate(intent, emptyList(), listOfNotNull(query))) return
          ({ singleItem(query, MediaType.WEB_SEARCH) })
        }
        else -> null
      }
      if (job == null) return
      val pool = executor ?: return

      intent.putExtra(EXTRA_CONSUMED, true)
      Log.d(TAG, "handleIntent ==>> ${intent.action}, ${intent.type}")
      FSILogger.log(applicationContext, "handleIntent action=${intent.action} type=${intent.type} initial=$initial", TAG)

      if (initial) initialLoading = true
      pool.execute {
        val value = try {
          job()
        } catch (e: Throwable) {
          Log.e(TAG, "handleIntent: processing failed", e)
          FSILogger.log(applicationContext, "handleIntent processing failed: $e", TAG)
          null
        }
        mainHandler.post { deliver(value, initial) }
      }
    } catch (e: Exception) {
      // A malformed share must never take the host app down at launch.
      Log.e(TAG, "handleIntent: failed to read intent", e)
      FSILogger.log(applicationContext, "handleIntent failed to read intent: $e", TAG)
      if (initial) initialLoading = false
    }
  }

  // Skip duplicate intents delivered within 500ms — seen on Samsung and some other OEM devices.
  private fun isDuplicate(intent: Intent, uris: List<Uri>, texts: List<String>): Boolean {
    val hash = Objects.hash(intent.action, intent.type, intent.dataString, texts, uris.map { it.toString() })
    val now = System.currentTimeMillis()
    if (hash == lastIntentHash && (now - lastIntentTime) < 500L) {
      Log.d(TAG, "handleIntent: duplicate intent ignored (hash=$hash)")
      return true
    }
    lastIntentHash = hash
    lastIntentTime = now
    return false
  }

  // Runs on the main thread, after the intent has been processed.
  private fun deliver(value: JSONArray?, initial: Boolean) {
    if (detached) return
    if (initial) {
      initialLoading = false
      val waiter = initialWaiter
      initialWaiter = null
      if (waiter != null) {
        waiter.success(value?.toString())
        initialSharing = null
        latestSharing = null
      } else {
        // Cold-start data is handed out by getInitialSharing().
        initialSharing = value
        latestSharing = value
      }
      return
    }
    if (value == null) return
    val sink = eventSinkSharing
    if (sink != null) {
      sink.success(value.toString())
      // Delivered; don't replay it if the Dart side re-subscribes later.
      latestSharing = null
    } else {
      latestSharing = value
    }
  }

  private fun singleItem(value: String?, type: MediaType): JSONArray? {
    if (value == null) return null
    return JSONArray().put(JSONObject().put("value", value).put("type", type.ordinal))
  }

  // Combines file uris and text into one array so apps receive every shared item.
  private fun buildSharedItems(uris: List<Uri>, texts: List<String>, textFirst: Boolean): JSONArray? {
    val files = uris.mapNotNull { uriToJson(it) }
    val textItems = texts.map { text ->
      JSONObject().put("value", text).put("type", getTypeForTextAndUrl(text))
    }
    val merged = JSONArray()
    (if (textFirst) textItems + files else files + textItems).forEach { merged.put(it) }
    return if (merged.length() > 0) merged else null
  }

  // One failing item (revoked permission, unreadable provider, corrupt video, ...)
  // is skipped and logged instead of failing the whole share.
  private fun uriToJson(uri: Uri): JSONObject? {
    return try {
      val path = MyFileDirectory.getAbsolutePath(applicationContext, uri) ?: return null
      val mimeType = applicationContext.contentResolver.getType(uri)
        ?: URLConnection.guessContentTypeFromName(path)
      val type = getMediaType(path, mimeType)
      JSONObject()
        .put("value", path)
        .put("type", type.ordinal)
        .apply { mimeType?.let { put("mimeType", it) } }
        .apply { getThumbnail(path, type)?.let { put("thumbnail", it) } }
        .apply { getDuration(path, type)?.let { put("duration", it) } }
    } catch (e: Exception) {
      Log.w(TAG, "Skipping shared item that could not be read", e)
      FSILogger.log(applicationContext, "skipped shared item: $e", TAG)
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

  // To get type for text and url only
  // It will return MediaType.URL.ordinal if text is valid url other will return MediaType.TEXT.ordinal
  fun getTypeForTextAndUrl( value: String?) : Int
  {
    return if (value == null || !URLUtil.isValidUrl(value)) MediaType.TEXT.ordinal else MediaType.URL.ordinal;
  }

  // Called only for files shared via EXTRA_STREAM (not inline text or URL intents).
  // Text-MIME files (e.g. .txt / "text/plain") are classified as FILE so callers
  // receive a resolvable path rather than a null text payload; inline text is
  // handled by getSharedTexts() and URL/web-search by handleIntent() directly.
  // [mimeType] (from the ContentResolver) wins over a guess from the file name,
  // which matters for files saved without an extension.
  internal fun getMediaType(path: String?, mimeType: String? = null): MediaType {
    val resolved = mimeType ?: path?.let { URLConnection.guessContentTypeFromName(it) }
    return when {
      resolved?.startsWith("image") == true -> MediaType.IMAGE
      resolved?.startsWith("video") == true -> MediaType.VIDEO
      else -> MediaType.FILE
    }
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
      val targetFile = MyFileDirectory.newCacheFile(applicationContext, "${videoFile.name}.png")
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

  enum class MediaType {
    TEXT, URL, IMAGE, VIDEO, FILE, WEB_SEARCH ;
  }

  override fun onNewIntent(intent: Intent): Boolean {
    handleIntent(intent, false)
    return false
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    this.binding = binding
    binding.addOnNewIntentListener(this)
    binding.activity.intent?.let { handleIntent(it, true) }
  }

  override fun onDetachedFromActivityForConfigChanges() {
    binding?.removeOnNewIntentListener(this)
    binding = null
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    this.binding = binding
    binding.addOnNewIntentListener(this)
  }

  override fun onDetachedFromActivity() {
    binding?.removeOnNewIntentListener(this)
    binding = null
  }

  override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
    Log.d(TAG, "onListen: arguments=$arguments, initialSharing=${initialSharing != null}, latestSharing=${latestSharing != null}")
    if (events == null) return
    when (arguments) {
      "sharing" -> {
        eventSinkSharing = events
        // Deliver any share that arrived while no listener was registered, but
        // never the cold-start one: that is still pending for getInitialSharing()
        // (same object), which avoids delivering it twice.
        val pending = latestSharing
        if (pending != null && pending !== initialSharing) {
          Log.d(TAG, "onListen: sending cached sharing data, latestSharing=$pending")
          events.success(pending.toString())
          latestSharing = null
        }
      }
    }
  }

  override fun onCancel(arguments: Any?) {
    Log.d(TAG,"onCancel ==>> $arguments")
    when (arguments) {
      "sharing" -> eventSinkSharing = null
    }
  }


}
