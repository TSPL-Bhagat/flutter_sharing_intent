package com.techind.flutter_sharing_intent

import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE)
class FlutterSharingIntentPluginTest {

    private lateinit var plugin: FlutterSharingIntentPlugin

    @Before
    fun setUp() {
        plugin = FlutterSharingIntentPlugin()
    }

    @Test
    fun getMediaType_returnsFile_forNullPath() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType(null))
    }

    @Test
    fun getMediaType_returnsFile_forPathWithNoExtension() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType("/path/to/filewithoutextension"))
    }

    @Test
    fun getMediaType_returnsImage_forJpgFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.IMAGE, plugin.getMediaType("/path/to/photo.jpg"))
    }

    @Test
    fun getMediaType_returnsImage_forPngFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.IMAGE, plugin.getMediaType("/path/to/image.png"))
    }

    @Test
    fun getMediaType_returnsImage_forGifFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.IMAGE, plugin.getMediaType("/path/to/animation.gif"))
    }

    // Text-MIME *files* are FILE: inline text never goes through getMediaType().
    @Test
    fun getMediaType_returnsFile_forTxtFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType("/path/to/document.txt"))
    }

    @Test
    fun getMediaType_returnsFile_forHtmlFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType("/path/to/page.html"))
    }

    @Test
    fun getMediaType_returnsFile_forPdfFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType("/path/to/document.pdf"))
    }

    @Test
    fun getMediaType_returnsFile_forDocxFile() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType("/path/to/document.docx"))
    }

    @Test
    fun getMediaType_returnsFile_forUnknownExtension() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.FILE, plugin.getMediaType("/path/to/file.unknownxyz123"))
    }

    @Test
    fun getMediaType_returnsVideo_forMp4File() {
        assertEquals(FlutterSharingIntentPlugin.MediaType.VIDEO, plugin.getMediaType("/path/to/clip.mp4"))
    }

    // The MIME type reported by the ContentResolver wins over the file name, so
    // media saved without an extension is still classified correctly.
    @Test
    fun getMediaType_prefersResolverMimeType_overFileName() {
        assertEquals(
            FlutterSharingIntentPlugin.MediaType.IMAGE,
            plugin.getMediaType("/cache/fsi/1/IMG_1234", "image/jpeg")
        )
        assertEquals(
            FlutterSharingIntentPlugin.MediaType.VIDEO,
            plugin.getMediaType("/cache/fsi/1/VID_1234", "video/mp4")
        )
        assertEquals(
            FlutterSharingIntentPlugin.MediaType.FILE,
            plugin.getMediaType("/cache/fsi/1/photo.jpg", "application/octet-stream")
        )
    }

    @Test
    fun getTypeForTextAndUrl_detectsUrls() {
        assertEquals(
            FlutterSharingIntentPlugin.MediaType.URL.ordinal,
            plugin.getTypeForTextAndUrl("https://example.com/path?q=1")
        )
    }

    @Test
    fun getTypeForTextAndUrl_treatsPlainTextAsText() {
        assertEquals(
            FlutterSharingIntentPlugin.MediaType.TEXT.ordinal,
            plugin.getTypeForTextAndUrl("just some words")
        )
        assertEquals(
            FlutterSharingIntentPlugin.MediaType.TEXT.ordinal,
            plugin.getTypeForTextAndUrl(null)
        )
    }
}
