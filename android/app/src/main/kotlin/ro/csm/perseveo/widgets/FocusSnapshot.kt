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
        /** Snapshot v3: more than one work / break phase. `false` for older snapshots. */
        val phased: Boolean = false,
        /** `work` or `break`: the phase at the write time (what a paused session shows). */
        val phase: String = PHASE_WORK,
        /** Paused: the frozen time left in [phase]. */
        val phaseRemainingSeconds: Int? = null,
        val cycles: Int = 1,
        /** Running: the phases from the write time to the block's end. */
        val phases: List<Phase> = emptyList(),
    ) {
        val paused: Boolean get() = pausedAtMs != null

        /** The frozen countdown while paused (seconds): the phase's when phased. */
        fun frozenSeconds(): Int =
            (if (phased) phaseRemainingSeconds else null)
                ?: remainingSeconds
                ?: maxOf(0L, (plannedEndMs - (pausedAtMs ?: plannedEndMs)) / 1000).toInt()

        /** The phase at [nowMs] (`null` when not phased or past the last one). */
        fun phaseAt(nowMs: Long): Phase? =
            if (!phased) null else phases.firstOrNull { nowMs < it.endsAtMs }
    }

    /** One work or break phase of the running session. */
    data class Phase(val kind: String, val cycle: Int, val startsAtMs: Long, val endsAtMs: Long) {
        val isBreak: Boolean get() = kind == PHASE_BREAK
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
        /** [phase]: the current work / break phase, `null` for a plain timer. Count down to [endMs]. */
        data class Running(val session: Session, val phase: Phase? = null) : Content() {
            val endMs: Long get() = phase?.endsAtMs ?: session.plannedEndMs
        }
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
            if (s.plannedEndMs > nowMs) return Content.Running(s, s.phaseAt(nowMs))
        }
        val b = next.firstOrNull { it.endsAtMs > nowMs } ?: return Content.Empty
        return Content.Next(b, inProgress = b.startsAtMs <= nowMs)
    }

    /** The moments after [nowMs] when [contentAt] changes by itself (for re-renders). */
    fun changesAfter(nowMs: Long): List<Long> {
        if (!signedIn || !enabled) return emptyList()
        val out = mutableSetOf<Long>()
        session?.takeIf { !it.paused }?.let { s ->
            out += s.plannedEndMs
            if (s.phased) s.phases.forEach { out += it.endsAtMs }
        }
        for (b in next) {
            out += b.startsAtMs
            out += b.endsAtMs
        }
        return out.filter { it > nowMs }.sorted().take(MAX_CHANGES)
    }

    companion object {
        const val FOCUS_URI = "perseveo://focus"
        private const val MAX_CHANGES = 12
        const val PHASE_WORK = "work"
        const val PHASE_BREAK = "break"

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
                remainingSeconds = o.optIntOrNull("remainingSeconds"),
                phased = o.optBoolean("phased", false),
                phase = o.str("phase") ?: PHASE_WORK,
                phaseRemainingSeconds = o.optIntOrNull("phaseRemainingSeconds"),
                cycles = o.optInt("cycles", 1),
                phases = o.optJSONArray("phases")?.let { arr ->
                    (0 until arr.length()).mapNotNull { i -> arr.optJSONObject(i)?.let(::parsePhase) }
                } ?: emptyList(),
            )
        }

        private fun parsePhase(o: JSONObject): Phase? {
            val startsAt = o.instantMs("startsAt") ?: return null
            val endsAt = o.instantMs("endsAt") ?: return null
            return Phase(o.str("kind") ?: PHASE_WORK, o.optInt("cycle", 1), startsAt, endsAt)
        }

        private fun JSONObject.optIntOrNull(key: String): Int? =
            if (!has(key) || isNull(key)) null else optInt(key)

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
