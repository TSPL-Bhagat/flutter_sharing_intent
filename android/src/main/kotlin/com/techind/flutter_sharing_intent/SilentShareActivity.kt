package com.techind.flutter_sharing_intent

import android.app.Activity
import android.content.pm.PackageManager
import android.os.Bundle
import android.util.Log
import android.widget.Toast
import java.util.concurrent.Executors

/**
 * A share target that does **not** open the app. The user picks it in the share sheet, the
 * content is copied and saved, and the sheet closes. The app receives it through the normal
 * `sharedFiles` stream the next time it is on screen (or at once, if it is running in the
 * background).
 *
 * It is not declared by the plugin: add it to the app's manifest with the intent filters you
 * want, and an `android:label` the user will recognise in the share sheet:
 *
 * ```xml
 * <activity
 *     android:name="com.techind.flutter_sharing_intent.SilentShareActivity"
 *     android:label="Save for later"
 *     android:exported="true"
 *     android:theme="@android:style/Theme.Translucent.NoTitleBar"
 *     android:excludeFromRecents="true"
 *     android:taskAffinity=""
 *     android:noHistory="true">
 *   <intent-filter>
 *     <action android:name="android.intent.action.SEND" />
 *     <category android:name="android.intent.category.DEFAULT" />
 *     <data android:mimeType="*&#47;*" />
 *   </intent-filter>
 *   <!-- optional: tell the app which target was used, and confirm to the user -->
 *   <meta-data android:name="com.techind.flutter_sharing_intent.TARGET" android:value="later" />
 *   <meta-data android:name="com.techind.flutter_sharing_intent.SAVED_MESSAGE" android:value="Saved" />
 * </activity>
 * ```
 */
class SilentShareActivity : Activity() {

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val app = applicationContext
    val parser = ShareIntentParser(app, persistent = true)
    val request = try {
      intent?.let { parser.read(it) }
    } catch (e: Exception) {
      Log.e(TAG, "Could not read the shared intent", e)
      null
    }
    if (request == null) {
      finish()
      return
    }
    val target = parser.resolveTarget(intent, componentName)
    val savedMessage = savedMessage()

    // The sender's read permission lasts only while this activity is alive, so the copy has to
    // finish before finish() is called. The window is fully transparent meanwhile.
    Executors.newSingleThreadExecutor().execute {
      var saved = false
      try {
        val items = parser.build(request, target)
        if (items != null) {
          PendingShares.store(app, items)
          saved = true
          FSILogger.log(app, "SilentShareActivity: saved ${items.length()} item(s)", TAG)
        }
      } catch (e: Throwable) {
        Log.e(TAG, "Could not save the shared content", e)
        FSILogger.log(app, "SilentShareActivity failed: $e", TAG)
      }
      runOnUiThread {
        if (saved) {
          if (savedMessage != null) Toast.makeText(app, savedMessage, Toast.LENGTH_SHORT).show()
          FlutterSharingIntentPlugin.onPendingSaved()
        }
        finish()
      }
    }
  }

  private fun savedMessage(): String? = try {
    @Suppress("DEPRECATION")
    packageManager.getActivityInfo(componentName, PackageManager.GET_META_DATA)
      .metaData?.getString(META_SAVED_MESSAGE)?.takeIf { it.isNotBlank() }
  } catch (e: Exception) {
    null
  }

  private companion object {
    const val TAG = "SilentShareActivity"
    const val META_SAVED_MESSAGE = "com.techind.flutter_sharing_intent.SAVED_MESSAGE"
  }
}
