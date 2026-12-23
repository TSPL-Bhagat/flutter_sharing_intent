# Android setup

[← Back to the README](../README.md)

Everything for Android: the one intent filter that is needed, and collapsible sections for the optional ones (only specific types, app links, "Open with", `mailto:` / `sms:`).

## Android setup

Add **one** intent filter to your launcher activity in `android/app/src/main/AndroidManifest.xml`
and set `launchMode` to `singleTask`:

```xml
<activity
    android:name=".MainActivity"
    android:launchMode="singleTask"
    ... >

    <!-- flutter_sharing_intent: text, URLs, images, videos and any file (single or multiple) -->
    <intent-filter>
        <action android:name="android.intent.action.SEND" />
        <action android:name="android.intent.action.SEND_MULTIPLE" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="*/*" />
    </intent-filter>
</activity>
```

No storage permission is needed: shared files are copied through the temporary access the sending
app grants. Only add `READ_EXTERNAL_STORAGE` if a sender shares raw `file://` paths.

> **Note:** `android:launchMode="singleTask"` is required on your `MainActivity`. Without it, Android
> creates a new activity instance for each share intent instead of routing it to the running app,
> which means `getMediaStream()` never fires for background shares. If you need a different launch
> mode for another reason, `singleTop` also works.

> **Tip – Limiting which file types appear in the share sheet:** Each `<intent-filter>` block registers
> your app for that MIME type. The single `*/*` filter above accepts everything; to accept only some
> types, use the per-type filters below instead and keep just the ones you need. Your app then no longer
> appears in the system share sheet for the types you removed.

<details>
<summary><b>Optional: accept only specific types (Android)</b></summary>


Use these **instead of** the single `*/*` filter above, inside the same `<activity>`:

```xml
<!--TODO: Add this filter, if you want to support sharing text into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="text/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing images into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="image/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing multi images into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND_MULTIPLE" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="image/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing videos into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="video/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing multi videos into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND_MULTIPLE" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="video/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing any type of files-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="*/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing multiple files of any type-->
<intent-filter>
    <action android:name="android.intent.action.SEND_MULTIPLE" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="*/*" />
</intent-filter>
```

</details>

<details>
<summary><b>Optional: open links in your app (Android)</b></summary>


To also receive web links that open your app (for example `https://example.com/invite/...`), add this
second filter next to the one above, inside the same `<activity>`. It is **not** added by the setup
script, because the scheme and host are specific to your app:

```xml
<!--TODO:  Add this filter, if you want support opening urls into your app-->
<intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data
        android:scheme="https"
        android:host="example.com"
        android:pathPrefix="/invite" />
</intent-filter>
```

Change `scheme`, `host` and `pathPrefix` to your own link (a custom scheme such as `myapp://` also
works). The opened link arrives in `getInitialSharing()` / `getMediaStream()` as a `SharedFile` with
`type == SharedMediaType.URL` and the full link in `value`.

> This works on **Android only**. On iOS this plugin does not receive universal links; it only handles
> the URL its own Share Extension opens. Use your usual deep-link setup there.

**Shared link or opened link?** Both arrive as `SharedMediaType.URL`. `SharedFile.isViewAction` is `true`
when the link was *opened* with the app (an app link, a Firebase dynamic link, a `tel:` link) and `false` when
someone *shared* it, so you can route app links to your deep-link handling and ignore them as shares:

```dart
final shares = files.where((f) => !f.isViewAction);
```

For **`tel:` links** (the dialer action), add a filter with the `DIAL` action (or a `VIEW` filter with
`android:scheme="tel"`) inside the same `<activity>`; the number arrives as a `URL` item such as `tel:+15551234`:

```xml
<intent-filter>
    <action android:name="android.intent.action.DIAL" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:scheme="tel" />
</intent-filter>
```

</details>

<details>
<summary><b>Optional: "Open with" for files (Android)</b></summary>


To appear in a file's **Open with** list, add a `VIEW` filter for the types you accept (here PDF) to your
main activity. The file is copied into the app cache and arrives like a share: its `type` is `FILE` (or
`IMAGE` / `VIDEO`), `value` is the copied path and `mimeType` is set. A web link opened the same way
still arrives as a `URL`.

```xml
<intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="application/pdf" />
</intent-filter>
```

</details>

<details>
<summary><b>Optional: `mailto:` / `sms:` links (Android)</b></summary>


To appear when the user taps a mail or SMS link, add a `SENDTO` filter to your main activity. The
address arrives as a `URL` item (`mailto:ada@example.com`); the subject (as `title`) and the body (as a
`TEXT` item) that came with it are kept.

```xml
<intent-filter>
    <action android:name="android.intent.action.SENDTO" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:scheme="mailto" />
</intent-filter>
```

</details>
