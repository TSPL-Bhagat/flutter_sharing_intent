package com.techind.flutter_sharing_intent

import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE)
class FlutterSharingIntentPluginTest {

    @Test
    fun getMediaType_returnsFile_forNullPath() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType(null))
    }

    @Test
    fun getMediaType_returnsFile_forPathWithNoExtension() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/path/to/filewithoutextension"))
    }

    @Test
    fun getMediaType_returnsImage_forJpgFile() {
        assertEquals(MediaType.IMAGE, ShareIntentParser.getMediaType("/path/to/photo.jpg"))
    }

    @Test
    fun getMediaType_returnsImage_forPngFile() {
        assertEquals(MediaType.IMAGE, ShareIntentParser.getMediaType("/path/to/image.png"))
    }

    @Test
    fun getMediaType_returnsImage_forGifFile() {
        assertEquals(MediaType.IMAGE, ShareIntentParser.getMediaType("/path/to/animation.gif"))
    }

    // Text-MIME *files* are FILE: inline text never goes through getMediaType().
    @Test
    fun getMediaType_returnsFile_forTxtFile() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/path/to/document.txt"))
    }

    @Test
    fun getMediaType_returnsFile_forHtmlFile() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/path/to/page.html"))
    }

    @Test
    fun getMediaType_returnsFile_forPdfFile() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/path/to/document.pdf"))
    }

    @Test
    fun getMediaType_returnsFile_forDocxFile() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/path/to/document.docx"))
    }

    @Test
    fun getMediaType_returnsFile_forUnknownExtension() {
        assertEquals(MediaType.FILE, ShareIntentParser.getMediaType("/path/to/file.unknownxyz123"))
    }

    @Test
    fun getMediaType_returnsVideo_forMp4File() {
        assertEquals(MediaType.VIDEO, ShareIntentParser.getMediaType("/path/to/clip.mp4"))
    }

    // The MIME type reported by the ContentResolver wins over the file name, so
    // media saved without an extension is still classified correctly.
    @Test
    fun getMediaType_prefersResolverMimeType_overFileName() {
        assertEquals(
            MediaType.IMAGE,
            ShareIntentParser.getMediaType("/cache/fsi/1/IMG_1234", "image/jpeg")
        )
        assertEquals(
            MediaType.VIDEO,
            ShareIntentParser.getMediaType("/cache/fsi/1/VID_1234", "video/mp4")
        )
        assertEquals(
            MediaType.FILE,
            ShareIntentParser.getMediaType("/cache/fsi/1/photo.jpg", "application/octet-stream")
        )
    }

    @Test
    fun getTypeForTextAndUrl_detectsUrls() {
        assertEquals(
            MediaType.URL.ordinal,
            ShareIntentParser.getTypeForTextAndUrl("https://example.com/path?q=1")
        )
    }

    @Test
    fun getTypeForTextAndUrl_treatsPlainTextAsText() {
        assertEquals(
            MediaType.TEXT.ordinal,
            ShareIntentParser.getTypeForTextAndUrl("just some words")
        )
        assertEquals(
            MediaType.TEXT.ordinal,
            ShareIntentParser.getTypeForTextAndUrl(null)
        )
    }
}
