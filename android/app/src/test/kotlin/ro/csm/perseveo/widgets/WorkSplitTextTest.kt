package ro.csm.perseveo.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkSplitTextTest {

    // --- title ---------------------------------------------------------------

    @Test
    fun titleShowsProjectAndDifferentLabel() {
        val t = WorkSplitText.title("Book", "Draft chapter")
        assertEquals("Book", t.project)
        assertEquals("Draft chapter", t.detail)
        assertEquals("Book · Draft chapter", t.inline)
    }

    @Test
    fun titleDoesNotRepeatLabelEqualToProjectName() {
        val t = WorkSplitText.title("Gym", "Gym")
        assertEquals("Gym", t.project)
        assertNull(t.detail)
        assertEquals("Gym", t.inline)
        // Case and surrounding spaces do not make it different.
        assertNull(WorkSplitText.title("Gym", " gym ").detail)
        assertNull(WorkSplitText.title("Gym", "").detail)
    }

    @Test
    fun titleFallsBackToLabelWithoutProject() {
        assertEquals(WsSessionTitle("Draft chapter", null), WorkSplitText.title(null, "Draft chapter"))
        assertEquals(WsSessionTitle("Draft chapter", null), WorkSplitText.title("  ", "Draft chapter"))
    }

    // --- contrast ------------------------------------------------------------

    @Test
    fun luminanceBounds() {
        assertEquals(0.0, WorkSplitText.luminance(0xFF000000.toInt()), 1e-9)
        assertEquals(1.0, WorkSplitText.luminance(0xFFFFFFFF.toInt()), 1e-9)
    }

    @Test
    fun darkColoursGetLightText() {
        listOf(0xFF7C4DFF, 0xFF000000, 0xFF1565C0, 0xFFB00020, 0xFF2E7D32).forEach {
            assertEquals("%08X".format(it), WorkSplitText.LIGHT_TEXT, WorkSplitText.textColorOn(it.toInt()))
        }
    }

    @Test
    fun lightColoursGetDarkText() {
        // The app's teal and orange project colours, yellow and white.
        listOf(0xFF2EC4B6, 0xFFFF8C42, 0xFFFFD166, 0xFFFFFFFF).forEach {
            assertEquals("%08X".format(it), WorkSplitText.DARK_TEXT, WorkSplitText.textColorOn(it.toInt()))
        }
    }

    @Test
    fun alphaIsIgnored() {
        assertEquals(
            WorkSplitText.textColorOn(0xFFFFD166.toInt()),
            WorkSplitText.textColorOn(0x00FFD166),
        )
    }

    // --- truncation ----------------------------------------------------------

    @Test
    fun ellipsizeKeepsShortText() {
        assertEquals("Book", WorkSplitText.ellipsize("Book", 4))
        assertEquals("Book", WorkSplitText.ellipsize(" Book ", 10))
    }

    @Test
    fun ellipsizeCutsWithEllipsis() {
        assertEquals("Cont…", WorkSplitText.ellipsize("Content business", 5))
        // No space left before the ellipsis.
        assertEquals("Content…", WorkSplitText.ellipsize("Content business", 9))
    }

    @Test
    fun ellipsizeEdgeCases() {
        assertEquals("", WorkSplitText.ellipsize("Book", 0))
        assertEquals("…", WorkSplitText.ellipsize("Book", 1))
        assertEquals("", WorkSplitText.ellipsize("", 3))
    }

    @Test
    fun charsFittingScalesWithFont() {
        val normal = WorkSplitText.charsFitting(34f, 10f, 1f)
        val large = WorkSplitText.charsFitting(34f, 10f, 1.3f)
        assertTrue(normal in 5..6)
        assertTrue(large < normal)
        assertEquals(0, WorkSplitText.charsFitting(0f, 10f, 1f))
    }

    // --- week block ----------------------------------------------------------

    @Test
    fun blockTextInATallEnoughBlock() {
        val text = WorkSplitText.blockText("Content business", 0xFF7C4DFF.toInt(), 38f, 40f, 1f)
        assertNotNull(text)
        assertTrue(text!!.text.endsWith("…"))
        assertTrue(text.text.startsWith("Con"))
        assertEquals(WorkSplitText.LIGHT_TEXT, text.color)
    }

    @Test
    fun blockTextShortNameIsNotCut() {
        val text = WorkSplitText.blockText("Gym", 0xFF2EC4B6.toInt(), 38f, 40f, 1f)
        assertEquals(WsBlockText("Gym", WorkSplitText.DARK_TEXT), text)
    }

    @Test
    fun shortBlocksStayColourOnly() {
        // Under ~14.5 dp at 10 sp there is no room for a line.
        assertNull(WorkSplitText.blockText("Book", 0xFF7C4DFF.toInt(), 38f, 12f, 1f))
        assertNotNull(WorkSplitText.blockText("Book", 0xFF7C4DFF.toInt(), 38f, 15f, 1f))
        // A larger font scale needs a taller block.
        assertNull(WorkSplitText.blockText("Book", 0xFF7C4DFF.toInt(), 38f, 15f, 1.5f))
    }

    @Test
    fun narrowBlocksStayColourOnly() {
        assertNull(WorkSplitText.blockText("Book", 0xFF7C4DFF.toInt(), 15f, 40f, 1f))
    }

    @Test
    fun blankNameHasNoText() {
        assertNull(WorkSplitText.blockText(" ", 0xFF7C4DFF.toInt(), 38f, 40f, 1f))
    }
}
