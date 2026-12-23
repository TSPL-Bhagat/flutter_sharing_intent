# Share targets and sharing without opening the app

[← Back to the README](../README.md)

Two optional features for Android and iOS: several entries in the share sheet (so you know which one the user picked), and an entry that saves the content without opening the app.

## Multiple share targets

An app can show several entries in the share sheet, each opening the app and telling it which one the
user picked. Declare an `<activity-alias>` per extra target, with its own label and a `TARGET` entry;
the value arrives as `SharedFile.target` (`null` for the main activity).

```xml
<activity-alias
    android:name=".NotesShareAlias"
    android:targetActivity=".MainActivity"
    android:label="Send to Notes"
    android:exported="true">
    <intent-filter>
        <action android:name="android.intent.action.SEND" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="text/*" />
    </intent-filter>
    <meta-data android:name="com.techind.flutter_sharing_intent.TARGET" android:value="notes" />
</activity-alias>
```

On iOS each Share Extension is a separate target: give each its own `FSIShareTarget` string in its
`Info.plist` (or override `shareTarget` in its `ShareViewController`).

## Share without opening the app

A share target can save the content and close, leaving the user where they were. The app receives it
through `sharedFiles` the next time it is on screen (at once if it is running in the background).

**Android:** declare the plugin's `SilentShareActivity` with the filters you want and a label the user
will recognise. The optional `SAVED_MESSAGE` shows a short toast.

```xml
<activity
    android:name="com.techind.flutter_sharing_intent.SilentShareActivity"
    android:label="Save for later"
    android:exported="true"
    android:theme="@android:style/Theme.Translucent.NoTitleBar"
    android:excludeFromRecents="true"
    android:taskAffinity=""
    android:noHistory="true">
    <intent-filter>
        <action android:name="android.intent.action.SEND" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="*/*" />
    </intent-filter>
    <meta-data android:name="com.techind.flutter_sharing_intent.TARGET" android:value="later" />
    <meta-data android:name="com.techind.flutter_sharing_intent.SAVED_MESSAGE" android:value="Saved for later" />
</activity>
```

Saved files are kept in the app's private storage (not the cache, which the system may clear) and are
removed after 7 days if never delivered.

**iOS:** set `FSIOpenHostApp` to `NO` in the Share Extension's `Info.plist` (or override `opensHostApp`
to return `false`). The extension saves the content and closes; several shares made before the app is
opened are all kept.

```xml
<key>FSIOpenHostApp</key>
<false/>
```
