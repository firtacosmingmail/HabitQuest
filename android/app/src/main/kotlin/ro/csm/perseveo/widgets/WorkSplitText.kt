package ro.csm.perseveo.widgets

import kotlin.math.floor
import kotlin.math.pow

/**
 * What a session shows as text: the [project] name as the main line and the
 * block's own label as [detail], only when it differs from the project name
 * (the snapshot's `label` falls back to the project name, so a block without
 * a label has no detail).
 */
data class WsSessionTitle(val project: String, val detail: String?) {
    /** One line, for tight space: "Project · label" (or just "Project"). */
    val inline: String get() = if (detail == null) project else "$project · $detail"
}

/** A coloured week block's text: [text] (already cut with "…") in [color] (ARGB). */
data class WsBlockText(val text: String, val color: Int)

/**
 * Text helpers of the Work split widget (pure JVM, unit-tested in
 * `WorkSplitTextTest`): session titles, the text colour on a project colour
 * and the fitting of a project name inside a Week block.
 */
object WorkSplitText {
    /** Text on light project colours (the app's near-black). */
    const val DARK_TEXT = 0xFF1C1B1F.toInt()

    /** Text on dark project colours. */
    const val LIGHT_TEXT = 0xFFFFFFFF.toInt()

    /** Font size (sp) of the project name inside a Week block: the readable minimum. */
    const val BLOCK_FONT_SP = 10f

    /** Horizontal padding (dp) inside a Week block, each side. */
    const val BLOCK_PADDING_H = 2f

    /** Vertical padding (dp) inside a Week block, each side. */
    const val BLOCK_PADDING_V = 1f

    /** Fewer characters than this fit: the block stays colour-only. */
    const val MIN_BLOCK_CHARS = 3

    // Conservative glyph metrics for the system sans-serif, in em: the
    // average width of a mixed-case character and the line height (with the
    // font padding TextView adds).
    private const val CHAR_WIDTH_EM = 0.58f
    private const val LINE_HEIGHT_EM = 1.25f

    /**
     * The title of a session of project [projectName] (null or blank when
     * the project is missing from the snapshot) with the snapshot [label].
     */
    fun title(projectName: String?, label: String): WsSessionTitle {
        val name = projectName?.trim().orEmpty()
        val own = label.trim()
        if (name.isEmpty()) return WsSessionTitle(own, null)
        if (own.isEmpty() || own.equals(name, ignoreCase = true)) return WsSessionTitle(name, null)
        return WsSessionTitle(name, own)
    }

    /** WCAG relative luminance (0..1) of an opaque ARGB colour. */
    fun luminance(argb: Int): Double {
        fun channel(shift: Int): Double {
            val c = ((argb shr shift) and 0xFF) / 255.0
            return if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    /**
     * [LIGHT_TEXT] or [DARK_TEXT], whichever contrasts more with [background]
     * (WCAG contrast ratio). The block colour is the same in light and dark
     * themes, so the choice is too.
     */
    fun textColorOn(background: Int): Int {
        val bg = luminance(background)
        val withLight = (luminance(LIGHT_TEXT) + 0.05) / (bg + 0.05)
        val withDark = (bg + 0.05) / (luminance(DARK_TEXT) + 0.05)
        return if (withLight >= withDark) LIGHT_TEXT else DARK_TEXT
    }

    /** Cuts [text] to at most [maxChars] characters, the last one "…" when cut. */
    fun ellipsize(text: String, maxChars: Int): String {
        val t = text.trim()
        if (maxChars <= 0) return ""
        if (t.length <= maxChars) return t
        if (maxChars == 1) return "…"
        return t.take(maxChars - 1).trimEnd() + "…"
    }

    /** How many characters of [fontSp] text fit in [widthDp] at [fontScale]. */
    fun charsFitting(widthDp: Float, fontSp: Float, fontScale: Float): Int {
        val charWidth = fontSp * fontScale * CHAR_WIDTH_EM
        if (charWidth <= 0f || widthDp <= 0f) return 0
        return floor(widthDp / charWidth).toInt()
    }

    /** Height (dp) a one-line block label needs, padding included. */
    fun minBlockHeight(fontScale: Float): Float =
        BLOCK_FONT_SP * fontScale * LINE_HEIGHT_EM + 2 * BLOCK_PADDING_V

    /**
     * The project name to draw inside a Week block of [widthDp] × [heightDp]
     * filled with [color], or null when the block is too short or too narrow
     * for readable text (colour-only).
     */
    fun blockText(name: String, color: Int, widthDp: Float, heightDp: Float, fontScale: Float): WsBlockText? {
        if (name.isBlank()) return null
        if (heightDp < minBlockHeight(fontScale)) return null
        val chars = charsFitting(widthDp - 2 * BLOCK_PADDING_H, BLOCK_FONT_SP, fontScale)
        if (chars < MIN_BLOCK_CHARS) return null
        return WsBlockText(ellipsize(name, chars), textColorOn(color))
    }
}
