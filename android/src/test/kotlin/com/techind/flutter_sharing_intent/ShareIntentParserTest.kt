package com.techind.flutter_sharing_intent

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.os.Bundle
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE)
class ShareIntentParserTest {

    private val context: Context get() = RuntimeEnvironment.getApplication()
    private val parser get() = ShareIntentParser(context)

    // --- contacts ---------------------------------------------------------------------------

    @Test
    fun vcardMimeTypesAreContacts() {
        assertEquals(MediaType.CONTACT, ShareIntentParser.getMediaType("/c/x", "text/x-vcard"))
        assertEquals(MediaType.CONTACT, ShareIntentParser.getMediaType("/c/x", "text/vcard"))
        assertEquals(MediaType.CONTACT, ShareIntentParser.getMediaType("/c/x", "TEXT/X-VCARD"))
    }

    @Test
    fun vcfExtensionIsAContactEvenWithAGenericMimeType() {
        assertEquals(MediaType.CONTACT, ShareIntentParser.getMediaType("/c/Jane.vcf", "application/octet-stream"))
        assertEquals(MediaType.CONTACT, ShareIntentParser.getMediaType("/c/Jane.VCF", null))
    }

    @Test
    fun otherTextFilesAreStillFiles() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/c/a.txt", "text/plain"))
    }

    @Test
    fun contactIndexMatchesDart() {
        // SharedMediaType.CONTACT is index 7 in lib/model/sharing_file.dart.
        assertEquals(7, MediaType.CONTACT.ordinal)
        assertEquals(6, MediaType.OTHER.ordinal)
    }

    // --- media id ---------------------------------------------------------------------------

    @Test
    fun mediaIdFromMediaStoreUris() {
        assertEquals("1234", ShareIntentParser.mediaIdOf(Uri.parse("content://media/external/images/media/1234")))
        assertEquals("77", ShareIntentParser.mediaIdOf(Uri.parse("content://media/external/video/media/77")))
        assertEquals(
            "1000012345",
            ShareIntentParser.mediaIdOf(Uri.parse("content://media/picker/0/com.android.providers.media.photopicker/media/1000012345")),
        )
    }

    @Test
    fun mediaIdFromDocumentsProviderUris() {
        assertEquals(
            "42",
            ShareIntentParser.mediaIdOf(Uri.parse("content://com.android.providers.media.documents/document/image%3A42")),
        )
    }

    @Test
    fun noMediaIdForOtherUris() {
        assertNull(ShareIntentParser.mediaIdOf(Uri.parse("content://com.android.contacts/contacts/as_vcard/abc")))
        assertNull(ShareIntentParser.mediaIdOf(Uri.parse("file:///sdcard/a.png")))
        assertNull(ShareIntentParser.mediaIdOf(Uri.parse("content://media/external/file/not-a-number")))
        // A downloads "raw:" document id is a path, not a media id.
        assertNull(ShareIntentParser.mediaIdOf(Uri.parse("content://com.android.providers.media.documents/document/raw%3A%2Fx")))
    }

    // --- title ------------------------------------------------------------------------------

    private fun send(text: String?, subject: String? = null, title: String? = null) =
        Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            text?.let { putExtra(Intent.EXTRA_TEXT, it) }
            subject?.let { putExtra(Intent.EXTRA_SUBJECT, it) }
            title?.let { putExtra(Intent.EXTRA_TITLE, it) }
        }

    private fun built(intent: Intent, target: String? = null): JSONArray? =
        parser.build(parser.read(intent)!!, target)

    @Test
    fun pageTitleComesFromSubject() {
        val items = built(send("https://example.com", subject = "Example Domain"))!!
        assertEquals(1, items.length())
        val item = items.getJSONObject(0)
        assertEquals("https://example.com", item.getString("value"))
        assertEquals(MediaType.URL.ordinal, item.getInt("type"))
        assertEquals("Example Domain", item.getString("title"))
    }

    @Test
    fun titleFallsBackToExtraTitleAndIgnoresBlank() {
        assertEquals("From title", built(send("hi", title = "From title"))!!.getJSONObject(0).getString("title"))
        assertEquals("Subject wins", built(send("hi", subject = "Subject wins", title = "ignored"))!!.getJSONObject(0).getString("title"))
        assertTrue(!built(send("hi", subject = "   "))!!.getJSONObject(0).has("title"))
        assertTrue(!built(send("hi"))!!.getJSONObject(0).has("title"))
    }

    @Test
    fun titleAndTargetApplyToEveryItem() {
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "text/plain"
            putCharSequenceArrayListExtra(Intent.EXTRA_TEXT, arrayListOf("one", "two"))
            putExtra(Intent.EXTRA_SUBJECT, "Both")
        }
        val items = built(intent, target = "notes")!!
        assertEquals(2, items.length())
        for (i in 0 until 2) {
            assertEquals("Both", items.getJSONObject(i).getString("title"))
            assertEquals("notes", items.getJSONObject(i).getString("target"))
        }
    }

    // --- read() -----------------------------------------------------------------------------

    @Test
    fun unrelatedIntentsAreIgnored() {
        assertNull(parser.read(Intent(Intent.ACTION_MAIN)))
        assertNull(parser.read(Intent()))
    }

    @Test
    fun viewLinkIsAUrlAndViewFileIsAFile() {
        val link = parser.read(Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com/a")))!!
        assertEquals(listOf("https://example.com/a"), link.texts)
        assertTrue(link.uris.isEmpty())
        val items = parser.build(link)!!
        assertEquals(MediaType.URL.ordinal, items.getJSONObject(0).getInt("type"))

        val file = parser.read(Intent(Intent.ACTION_VIEW, Uri.parse("content://media/external/file/9")))!!
        assertEquals(1, file.uris.size)
        assertTrue(file.texts.isEmpty())
    }

    @Test
    fun emptyShareBuildsNothing() {
        assertNull(built(Intent(Intent.ACTION_SEND).apply { type = "text/plain" }))
    }

    // --- mailto / sms, unreadable files ----------------------------------------------------

    @Test
    fun mailtoComposeIsAUrlWithSubjectAndBody() {
        val intent = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:ada@example.com")).apply {
            putExtra(Intent.EXTRA_SUBJECT, "Hello")
            putExtra(Intent.EXTRA_TEXT, "Body text")
        }
        val items = built(intent)!!
        assertEquals(2, items.length())
        assertEquals("mailto:ada@example.com", items.getJSONObject(0).getString("value"))
        assertEquals(MediaType.URL.ordinal, items.getJSONObject(0).getInt("type"))
        assertEquals("Body text", items.getJSONObject(1).getString("value"))
        assertEquals(MediaType.TEXT.ordinal, items.getJSONObject(1).getInt("type"))
        assertEquals("Hello", items.getJSONObject(0).getString("title"))
    }

    @Test
    fun smsComposeIsHandledAndOtherSendToSchemesAreNot() {
        assertEquals("smsto:+1555", built(Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:+1555")))!!.getJSONObject(0).getString("value"))
        assertNull(parser.read(Intent(Intent.ACTION_SENDTO, Uri.parse("geo:0,0"))))
        assertNull(parser.read(Intent(Intent.ACTION_SENDTO)))
    }

    @Test
    fun telLinksAreUrlItemsAndOtherDialSchemesAreNot() {
        val item = built(Intent(Intent.ACTION_DIAL, Uri.parse("tel:+15551234")))!!.getJSONObject(0)
        assertEquals("tel:+15551234", item.getString("value"))
        assertEquals(MediaType.URL.ordinal, item.getInt("type"))
        assertNull(parser.read(Intent(Intent.ACTION_DIAL, Uri.parse("voicemail:1"))))
        assertNull(parser.read(Intent(Intent.ACTION_DIAL)))
    }

    @Test
    fun openedLinksAreMarkedViewActionButSharedOnesAreNot() {
        val opened = built(Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com/app-link")))!!.getJSONObject(0)
        assertTrue(opened.getBoolean("isViewAction"))
        val shared = built(Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, "https://example.com/app-link")
        })!!.getJSONObject(0)
        assertTrue(!shared.has("isViewAction"))
    }

    @Test
    fun sharedFilesThatAllFailAreReportedNotSilentlyDropped() {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, Uri.parse("content://no.such.provider/missing"))
        }
        val request = parser.read(intent)!!
        try {
            parser.build(request)
            org.junit.Assert.fail("expected UnreadableShareException")
        } catch (expected: ShareIntentParser.UnreadableShareException) {
            assertTrue(expected.message!!.contains("1 shared file"))
        }
    }

    @Test
    fun textSurvivesWhenItsAttachmentIsUnreadable() {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_TEXT, "caption")
            putExtra(Intent.EXTRA_STREAM, Uri.parse("content://no.such.provider/missing"))
        }
        val items = built(intent)!!
        assertEquals("caption", items.getJSONObject(0).getString("value"))
    }

    // --- targets ----------------------------------------------------------------------------

    private fun registerActivity(className: String, target: String?) {
        val info = ActivityInfo().apply {
            packageName = context.packageName
            name = className
            metaData = Bundle().apply { target?.let { putString(META_TARGET, it) } }
        }
        shadowOf(context.packageManager).addOrUpdateActivity(info)
    }

    @Test
    fun targetComesFromTheActivityMetaData() {
        registerActivity("com.example.NotesAlias", "notes")
        registerActivity("com.example.Main", null)
        val notes = ComponentName(context.packageName, "com.example.NotesAlias")
        val main = ComponentName(context.packageName, "com.example.Main")

        assertEquals("notes", parser.resolveTarget(null, notes))
        // The intent's own component wins over the activity's, and the plain one has no target.
        assertEquals("notes", parser.resolveTarget(Intent().setComponent(notes), main))
        assertNull(parser.resolveTarget(null, main))
        assertNull(parser.resolveTarget(null, null))
        assertNull(parser.resolveTarget(null, ComponentName(context.packageName, "com.example.Unknown")))
    }

    // --- pending store ----------------------------------------------------------------------

    @Test
    fun pendingSharesComeBackOldestFirstAndOnlyOnce() {
        PendingShares.drain(context) // start clean
        PendingShares.store(context, JSONArray("""[{"value":"first","type":0}]"""))
        Thread.sleep(2)
        PendingShares.store(context, JSONArray("""[{"value":"second","type":0}]"""))

        val drained = PendingShares.drain(context)
        assertEquals(listOf("first", "second"), drained.map { it.getJSONObject(0).getString("value") })
        assertTrue(PendingShares.drain(context).isEmpty())
    }
}
