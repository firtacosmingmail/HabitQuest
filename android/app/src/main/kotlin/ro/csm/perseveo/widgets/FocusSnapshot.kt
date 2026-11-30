package ro.csm.perseveo.widgets

import org.json.JSONObject
import java.time.Instant

/**
 * The `focus` object of `hq_widget_snapshot` (docs/WIDGETS.md › Focus
 * widget), read-only. Every field is optional: a snapshot written by an
 * older app (no `focus`) shows the empty state.
 */
data class FocusSnapshot(
    /** `false` when the snapshot says signed out (or there is none). */
    val signedIn: Boolean,
    /** `FeatureFlags.focusTimer`; off means the empty state. */
    val enabled: Boolean,
    val session: Session?,
    val next: List<Block>,
) {
    data class Session(
        val label: String,
        val project: String,
        /** ARGB, narrowed to a signed Int for Android colour APIs. */
        val color: Int,
        val plannedEndMs: Long,
        val pausedAtMs: Long?,
        val remainingSeconds: Int?,
    ) {
        val paused: Boolean get() = pausedAtMs != null

        /** The frozen countdown while paused (seconds). */
        fun frozenSeconds(): Int =
            remainingSeconds ?: maxOf(0L, (plannedEndMs - (pausedAtMs ?: plannedEndMs)) / 1000).toInt()
    }

    data class Block(
        val label: String,
        val project: String,
        val color: Int,
        /** Local wall-clock `HH:mm`. */
        val start: String,
        val end: String,
        val startsAtMs: Long,
        val endsAtMs: Long,
    )

    /** What the widget shows at [nowMs]. */
    sealed class Content {
        object SignedOut : Content()
        object Empty : Content()
        data class Running(val session: Session) : Content()
        data class Paused(val session: Session) : Content()
        data class Next(val block: Block, val inProgress: Boolean) : Content()
    }

    fun contentAt(nowMs: Long): Content {
        if (!signedIn) return Content.SignedOut
        if (!enabled) return Content.Empty
        val s = session
        if (s != null) {
            if (s.paused) return Content.Paused(s)
            // Past its planned end the app finishes it on its next run; show
            // what comes next meanwhile.
            if (s.plannedEndMs > nowMs) return Content.Running(s)
        }
        val b = next.firstOrNull { it.endsAtMs > nowMs } ?: return Content.Empty
        return Content.Next(b, inProgress = b.startsAtMs <= nowMs)
    }

    /** The moments after [nowMs] when [contentAt] changes by itself (for re-renders). */
    fun changesAfter(nowMs: Long): List<Long> {
        if (!signedIn || !enabled) return emptyList()
        val out = mutableSetOf<Long>()
        session?.takeIf { !it.paused }?.let { out += it.plannedEndMs }
        for (b in next) {
            out += b.startsAtMs
            out += b.endsAtMs
        }
        return out.filter { it > nowMs }.sorted().take(MAX_CHANGES)
    }

    companion object {
        const val FOCUS_URI = "perseveo://focus"
        private const val MAX_CHANGES = 12

        val SIGNED_OUT = FocusSnapshot(false, false, null, emptyList())

        fun parse(json: String?): FocusSnapshot {
            if (json.isNullOrBlank()) return SIGNED_OUT
            return try {
                val root = JSONObject(json)
                val state = root.optString("state", WidgetContract.STATE_SIGNED_OUT)
                if (state != WidgetContract.STATE_OK && state != WidgetContract.STATE_NO_HABITS) {
                    return SIGNED_OUT
                }
                val focus = root.optJSONObject("focus")
                    ?: return FocusSnapshot(true, false, null, emptyList())
                val session = focus.optJSONObject("session")?.let(::parseSession)
                val next = mutableListOf<Block>()
                focus.optJSONArray("next")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        arr.optJSONObject(i)?.let(::parseBlock)?.let { next += it }
                    }
                }
                FocusSnapshot(true, focus.optBoolean("enabled", false), session, next)
            } catch (e: Exception) {
                SIGNED_OUT
            }
        }

        private fun parseSession(o: JSONObject): Session? {
            val plannedEnd = o.instantMs("plannedEnd") ?: return null
            return Session(
                label = o.str("label") ?: o.str("project") ?: "Focus",
                project = o.str("project") ?: "",
                color = o.optLong("color", 0xFF7C4DFFL).toInt(),
                plannedEndMs = plannedEnd,
                pausedAtMs = o.instantMs("pausedAt"),
                remainingSeconds = if (o.isNull("remainingSeconds") || !o.has("remainingSeconds")) null
                else o.optInt("remainingSeconds"),
            )
        }

        private fun parseBlock(o: JSONObject): Block? {
            val startsAt = o.instantMs("startsAt") ?: return null
            val endsAt = o.instantMs("endsAt") ?: return null
            return Block(
                label = o.str("label") ?: o.str("project") ?: "Focus",
                project = o.str("project") ?: "",
                color = o.optLong("color", 0xFF7C4DFFL).toInt(),
                start = o.str("start") ?: "",
                end = o.str("end") ?: "",
                startsAtMs = startsAt,
                endsAtMs = endsAt,
            )
        }

        private fun JSONObject.str(key: String): String? =
            if (isNull(key)) null else optString(key).takeIf { it.isNotEmpty() }

        private fun JSONObject.instantMs(key: String): Long? =
            str(key)?.let { runCatching { Instant.parse(it).toEpochMilli() }.getOrNull() }
    }
}
