package com.techind.flutter_sharing_intent

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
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

// Error code Dart receives (as a PlatformException) when files were shared but none could be read.
private const val UNREADABLE_SHARE = "UNREADABLE_SHARE"

private const val EVENTS_CHANNEL_MEDIA = "flutter_sharing_intent/events-sharing"

// Set on an intent once it has been handled. The activity keeps returning its
// launch intent from getIntent() after a recreation (e.g. a uiMode / locale
// change), so without this marker the same share would be delivered again.
private const val EXTRA_CONSUMED = "com.techind.flutter_sharing_intent.CONSUMED"

// Saved with the activity state: which share this activity already delivered. If Android kills
// the app process and later restores the activity, it hands back the ORIGINAL launch intent
// (without EXTRA_CONSUMED), which would be delivered a second time, before the new share.
private const val STATE_CONSUMED_HASH = "com.techind.flutter_sharing_intent.CONSUMED_HASH"

/**
 **  Author - Bhagat Singh
 **  Contact - https://www.linkedin.com/in/bhagat-singh-79496a14b/
 **  Created On - 25/11/2022
 **  Purpose -  Created [FlutterSharingIntentPlugin] class to manage sharing intent
 */

class FlutterSharingIntentPlugin: FlutterPlugin, ActivityAware, MethodCallHandler,
  EventChannel.StreamHandler,
  PluginRegistry.NewIntentListener,
  ActivityPluginBinding.OnSaveInstanceStateListener {
  private var TAG:String = javaClass.name

  /** To store initial & latest value when app is opened from background **/
  private var initialSharing: JSONArray? = null

  // Signature of the share this activity last delivered (saved with the activity state), and the
  // one found in the restored state, if any. See STATE_CONSUMED_HASH.
  private var lastConsumedHash: Int? = null
  private var restoredConsumedHash: Int? = null
  private var latestSharing: JSONArray? = null

  // The launch intent is processed on a background thread (copying a large video
  // can take seconds). While that runs, getInitialSharing() parks its Result in
  // [initialWaiter] and is answered as soon as processing finishes.
  private var initialLoading = false
  private var initialWaiter: Result? = null
  // The launch share could not be read; reported to the next getInitialSharing().
  private var initialUnreadable: String? = null

  // Debounce duplicate intents from Samsung and other OEM launchers that
  // deliver the same intent more than once within a short window.
  private var lastIntentHash: Int = 0
  private var lastIntentTime: Long = 0

  /// The MethodChannel that will the communication between Flutter and native Android
  private lateinit var channel : MethodChannel
  private lateinit var eventChannel: EventChannel

  private var eventSinkSharing: EventChannel.EventSink? = null

  // Shares saved by SilentShareActivity that arrived while no Dart listener could take them.
  private val queuedPending = ArrayList<JSONArray>()
  private var lifecycleCallbacks: Application.ActivityLifecycleCallbacks? = null

  private var binding: ActivityPluginBinding? = null
  private lateinit var applicationContext: Context
  private val parser by lazy { ShareIntentParser(applicationContext) }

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
    active = this
    // A share saved by SilentShareActivity is handed over whenever the app comes to the front.
    val callbacks = object : Application.ActivityLifecycleCallbacks {
      override fun onActivityResumed(activity: Activity) = drainPending()
      override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
      override fun onActivityStarted(activity: Activity) {}
      override fun onActivityPaused(activity: Activity) {}
      override fun onActivityStopped(activity: Activity) {}
      override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
      override fun onActivityDestroyed(activity: Activity) {}
    }
    lifecycleCallbacks = callbacks
    (applicationContext as? Application)?.registerActivityLifecycleCallbacks(callbacks)
  }

  override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
    when (call.method) {
      "getInitialSharing" -> {
        val unreadable = initialUnreadable
        if (unreadable != null) {
          initialUnreadable = null
          result.error(UNREADABLE_SHARE, unreadable, null)
        } else if (initialLoading) {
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
    if (active === this) active = null
    lifecycleCallbacks?.let { (applicationContext as? Application)?.unregisterActivityLifecycleCallbacks(it) }
    lifecycleCallbacks = null
    queuedPending.clear()
    executor?.shutdown()
    executor = null
    initialWaiter?.success(null)
    initialWaiter = null
    initialLoading = false
    initialUnreadable = null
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
      val request = parser.read(intent) ?: return
      val signature = signatureOf(intent, request.uris, request.texts)
      val restored = if (initial) restoredConsumedHash else null
      if (initial) restoredConsumedHash = null
      if (restored == signature) {
        // The activity was restored after the process was killed and this is the share it
        // already delivered before: not a new share.
        Log.d(TAG, "handleIntent: restored launch intent was already delivered, ignored")
        intent.putExtra(EXTRA_CONSUMED, true)
        return
      }
      if (isDuplicate(signature)) return
      lastConsumedHash = signature
      val pool = executor ?: return
      val target = parser.resolveTarget(intent, binding?.activity?.componentName)

      intent.putExtra(EXTRA_CONSUMED, true)
      Log.d(TAG, "handleIntent ==>> ${intent.action}, ${intent.type}")
      FSILogger.log(applicationContext, "handleIntent action=${intent.action} type=${intent.type} initial=$initial target=$target", TAG)

      if (initial) initialLoading = true
      pool.execute {
        var unreadable: String? = null
        val value = try {
          parser.build(request, target)
        } catch (e: ShareIntentParser.UnreadableShareException) {
          unreadable = e.message ?: "The shared content could not be read"
          FSILogger.log(applicationContext, "handleIntent: $unreadable", TAG)
          null
        } catch (e: Throwable) {
          Log.e(TAG, "handleIntent: processing failed", e)
          FSILogger.log(applicationContext, "handleIntent processing failed: $e", TAG)
          null
        }
        mainHandler.post {
          if (unreadable != null) deliverUnreadable(unreadable, initial) else deliver(value, initial)
        }
      }
    } catch (e: Exception) {
      // A malformed share must never take the host app down at launch.
      Log.e(TAG, "handleIntent: failed to read intent", e)
      FSILogger.log(applicationContext, "handleIntent failed to read intent: $e", TAG)
      if (initial) initialLoading = false
    }
  }

  // Skip duplicate intents delivered within 500ms — seen on Samsung and some other OEM devices.
  private fun signatureOf(intent: Intent, uris: List<Uri>, texts: List<String>): Int =
    Objects.hash(intent.action, intent.type, intent.dataString, texts, uris.map { it.toString() })

  private fun isDuplicate(hash: Int): Boolean {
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
  private fun deliverUnreadable(message: String, initial: Boolean) {
    if (detached) return
    if (initial) {
      initialLoading = false
      val waiter = initialWaiter
      initialWaiter = null
      if (waiter != null) waiter.error(UNREADABLE_SHARE, message, null) else initialUnreadable = message
    } else {
      eventSinkSharing?.error(UNREADABLE_SHARE, message, null)
    }
  }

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

  // Shares saved by SilentShareActivity. Runs on the plugin's single thread (so a share is never
  // read twice), then hands the result to the main thread.
  private fun drainPending() {
    val pool = executor ?: return
    try {
      pool.execute {
        val shares = try {
          PendingShares.drain(applicationContext)
        } catch (e: Throwable) {
          Log.w(TAG, "Could not read pending shares", e)
          emptyList()
        }
        if (shares.isNotEmpty()) mainHandler.post { deliverPending(shares) }
      }
    } catch (e: java.util.concurrent.RejectedExecutionException) {
      // Engine is shutting down.
    }
  }

  private fun deliverPending(shares: List<JSONArray>) {
    if (detached) return
    FSILogger.log(applicationContext, "pending: delivering ${shares.size} saved share(s)", TAG)
    val sink = eventSinkSharing
    for (share in shares) {
      if (sink != null) sink.success(share.toString()) else queuedPending.add(share)
    }
  }

  override fun onNewIntent(intent: Intent): Boolean {
    handleIntent(intent, false)
    return false
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    this.binding = binding
    binding.addOnNewIntentListener(this)
    binding.addOnSaveStateListener(this)
    // Handled one main-loop turn later: Flutter restores the saved activity state right after
    // attaching, and that tells us whether this launch intent was already delivered.
    binding.activity.intent?.let { launch -> mainHandler.post { if (!detached) handleIntent(launch, true) } }
  }

  override fun onSaveInstanceState(bundle: Bundle) {
    lastConsumedHash?.let { bundle.putInt(STATE_CONSUMED_HASH, it) }
  }

  override fun onRestoreInstanceState(bundle: Bundle?) {
    restoredConsumedHash = if (bundle != null && bundle.containsKey(STATE_CONSUMED_HASH)) {
      bundle.getInt(STATE_CONSUMED_HASH)
    } else null
  }

  override fun onDetachedFromActivityForConfigChanges() {
    binding?.removeOnNewIntentListener(this)
    binding?.removeOnSaveStateListener(this)
    binding = null
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    this.binding = binding
    binding.addOnNewIntentListener(this)
    binding.addOnSaveStateListener(this)
  }

  override fun onDetachedFromActivity() {
    binding?.removeOnNewIntentListener(this)
    binding?.removeOnSaveStateListener(this)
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
        queuedPending.forEach { events.success(it.toString()) }
        queuedPending.clear()
      }
    }
  }

  override fun onCancel(arguments: Any?) {
    Log.d(TAG,"onCancel ==>> $arguments")
    when (arguments) {
      "sharing" -> eventSinkSharing = null
    }
  }

  companion object {
    @Volatile
    private var active: FlutterSharingIntentPlugin? = null

    /** Called by [SilentShareActivity] once a share is saved, to wake a running engine. */
    internal fun onPendingSaved() {
      active?.drainPending()
    }
  }
}
