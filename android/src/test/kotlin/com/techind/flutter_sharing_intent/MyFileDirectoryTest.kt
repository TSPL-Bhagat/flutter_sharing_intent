package com.techind.flutter_sharing_intent

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// A file name supplied by the sending app must never be able to point outside the
// folder the plugin copies it into (the "Dirty Stream" class of vulnerability).
class MyFileDirectoryTest {

    @Test
    fun keepsAnOrdinaryName() {
        assertEquals("holiday photo (1).jpg", MyFileDirectory.sanitizeName("holiday photo (1).jpg"))
    }

    @Test
    fun stripsDirectoryTraversal() {
        assertEquals("x.db", MyFileDirectory.sanitizeName("../../databases/x.db"))
        assertEquals("passwd", MyFileDirectory.sanitizeName("/etc/passwd"))
        // A backslash is not a separator on Android, but it is replaced anyway.
        assertEquals(".._.._evil.txt", MyFileDirectory.sanitizeName("..\\..\\evil.txt"))
    }

    @Test
    fun rejectsNamesThatAreNotFiles() {
        assertNull(MyFileDirectory.sanitizeName(null))
        assertNull(MyFileDirectory.sanitizeName(""))
        assertNull(MyFileDirectory.sanitizeName("   "))
        assertNull(MyFileDirectory.sanitizeName("."))
        assertNull(MyFileDirectory.sanitizeName(".."))
        assertNull(MyFileDirectory.sanitizeName("../.."))
    }

    @Test
    fun replacesSeparatorsAndControlCharacters() {
        val name = MyFileDirectory.sanitizeName("a:b*c?d\"e<f>g|h\u0000i\u001Fj\u007Fk.txt")!!
        assertFalse(name.any { it in "/\\:*?\"<>|" || it.code < 0x20 || it.code == 0x7F })
        assertTrue(name.endsWith(".txt"))
    }

    @Test
    fun longNamesKeepTheirExtension() {
        val name = MyFileDirectory.sanitizeName("a".repeat(400) + ".pdf")!!
        assertTrue(name.length <= 150)
        assertTrue(name.endsWith(".pdf"))
    }
}
