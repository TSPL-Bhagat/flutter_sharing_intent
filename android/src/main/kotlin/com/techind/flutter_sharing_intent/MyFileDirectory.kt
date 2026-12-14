package com.techind.flutter_sharing_intent

import android.content.ContentResolver
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID

/**
 **  Author - Bhagat Singh
 **  Contact - https://www.linkedin.com/in/bhagat-singh-79496a14b/
 **  Created On - 25/11/2022
 **  Purpose -  Resolves a shared [Uri] to a local file path the Flutter side can read.
 **
 **  `content://` URIs are always copied into the app cache through the
 **  [ContentResolver] using the permission grant the sender attached to the
 **  intent. That needs no storage permission and works under scoped storage,
 **  unlike reading the provider's `_data` column / raw paths.
 **
 **  Every copy goes into its own `cache/fsi/<uuid>/` folder, so two shared files
 **  with the same display name can never overwrite each other. Folders older
 **  than [MAX_AGE_MS] are removed by [cleanup].
 */
object MyFileDirectory {

    private const val TAG = "FileDirectory"
    private const val CACHE_DIR = "fsi"
    private const val MAX_AGE_MS = 7L * 24 * 60 * 60 * 1000
    private const val MAX_NAME_LENGTH = 150
    private const val META_ALLOW_OWN_PROVIDERS = "com.techind.flutter_sharing_intent.ALLOW_OWN_PROVIDERS"
    // Path separators, characters Windows-style file systems reject, and all control characters.
    private val UNSAFE_NAME_CHARS = Regex("[/\\\\:*?\"<>|\\u0000-\\u001F\\u007F]")

    /**
     * Returns a readable local path for [uri], or null when it cannot be resolved.
     * May throw (e.g. [java.io.FileNotFoundException], [SecurityException]) when the
     * source can't be read; callers are expected to handle that per item.
     */
    fun getAbsolutePath(context: Context, uri: Uri, persistent: Boolean = false): String? =
        when (uri.scheme?.lowercase()) {
            ContentResolver.SCHEME_CONTENT -> copyToCache(context, uri, persistent)
            ContentResolver.SCHEME_FILE, null -> localFilePath(context, uri)
            else -> null
        }

    /**
     * Creates (but does not write) a file named [name] inside a fresh, unique
     * folder of the plugin cache. [persistent] uses the app's files directory instead, which the
     * system never clears on its own (for shares that wait for the app to be opened).
     */
    fun newCacheFile(context: Context, name: String, persistent: Boolean = false): File {
        val dir = File(root(context, persistent), UUID.randomUUID().toString())
        dir.mkdirs()
        return File(dir, name)
    }

    private fun root(context: Context, persistent: Boolean) =
        File(if (persistent) context.filesDir else context.cacheDir, CACHE_DIR)

    /** Deletes copies older than [MAX_AGE_MS]. Safe to call from any thread. */
    fun cleanup(context: Context) {
        val cutoff = System.currentTimeMillis() - MAX_AGE_MS
        listOf(root(context, false), root(context, true)).forEach { root ->
            root.listFiles()?.forEach { entry ->
                if (entry.lastModified() < cutoff) entry.deleteRecursively()
            }
        }
    }

    // `file://` URIs are not copied. They are refused when they point inside this
    // app's own private storage, so another app can't trick the host app into
    // reading its databases / preferences through a crafted share.
    private fun localFilePath(context: Context, uri: Uri): String? {
        val path = uri.path ?: return null
        val file = File(path)
        return try {
            val canonical = file.canonicalFile
            val dataDir = File(context.applicationInfo.dataDir).canonicalFile
            when {
                canonical.path.startsWith(dataDir.path + File.separator) -> {
                    Log.w(TAG, "Refusing file:// uri inside the app's private storage")
                    null
                }
                !canonical.exists() -> null
                else -> path
            }
        } catch (e: IOException) {
            Log.w(TAG, "Could not resolve file uri: ${e.message}")
            null
        }
    }

    private fun copyToCache(context: Context, uri: Uri, persistent: Boolean): String? {
        if (isOwnProvider(context, uri) && !allowsOwnProviders(context)) {
            // A hostile sender can name one of THIS app's private providers (FileProvider, a
            // database provider...). Reading it would run with this app's own rights and hand the
            // content to Dart.
            Log.w(TAG, "Refusing a content:// uri that belongs to this app's own provider")
            return null
        }
        val resolver = context.contentResolver
        val name = sanitizeName(queryDisplayName(resolver, uri))
            ?: fallbackName(resolver.getType(uri))
        val target = newCacheFile(context, name, persistent)
        try {
            val input = resolver.openInputStream(uri) ?: run {
                target.parentFile?.deleteRecursively()
                return null
            }
            input.use { source ->
                FileOutputStream(target).use { out -> source.copyTo(out) }
            }
        } catch (e: Exception) {
            target.parentFile?.deleteRecursively()
            throw e
        }
        return target.path
    }

    private fun isOwnProvider(context: Context, uri: Uri): Boolean {
        // "user@authority" is a valid form: the part after the last '@' names the provider.
        val authority = uri.authority?.substringAfterLast('@')?.lowercase() ?: return false
        return try {
            val info = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PROVIDERS)
            info.providers?.any { p ->
                p.authority?.split(';')?.any { it.trim().lowercase() == authority } == true
            } == true
        } catch (e: Exception) {
            false
        }
    }

    // An app that really shares its own FileProvider files to itself can opt back in with
    // <meta-data android:name="com.techind.flutter_sharing_intent.ALLOW_OWN_PROVIDERS" android:value="true"/>
    // inside <application>.
    private fun allowsOwnProviders(context: Context): Boolean = try {
        @Suppress("DEPRECATION")
        context.packageManager.getApplicationInfo(context.packageName, PackageManager.GET_META_DATA)
            .metaData?.getBoolean(META_ALLOW_OWN_PROVIDERS, false) == true
    } catch (e: Exception) {
        false
    }

    // Some providers throw or return nothing for the display name (e.g. MMS);
    // the caller then falls back to a generated name.
    private fun queryDisplayName(resolver: ContentResolver, uri: Uri): String? =
        try {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                val index = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && c.moveToFirst()) c.getString(index) else null
            }
        } catch (e: Exception) {
            null
        }

    // The name comes from the sending app, so it is never trusted as a path: it is reduced to a
    // plain file name, and the copy always lives in its own fresh random folder, so even a
    // hostile name ("../../databases/x") cannot escape that folder or overwrite an existing file.
    internal fun sanitizeName(raw: String?): String? {
        val name = raw?.let { File(it).name }
            ?.replace(UNSAFE_NAME_CHARS, "_")
            ?.trim()
            ?: return null
        if (name.isEmpty() || name == "." || name == "..") return null
        // Keep the tail so the extension survives on very long names.
        return if (name.length > MAX_NAME_LENGTH) name.takeLast(MAX_NAME_LENGTH) else name
    }

    private fun fallbackName(mimeType: String?): String {
        val prefix = when {
            mimeType?.startsWith("image") == true -> "IMG"
            mimeType?.startsWith("video") == true -> "VID"
            else -> "FILE"
        }
        val extension = mimeType?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) } ?: "bin"
        return "${prefix}_${System.currentTimeMillis()}.$extension"
    }
}
