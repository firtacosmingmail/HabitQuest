package ro.csm.perseveo.widgets

import org.json.JSONObject
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.time.temporal.TemporalAdjusters

/**
 * Read-only view of the Work split snapshot (`hq_widget_worksplit_v1`) the
 * Dart bridge writes (`work_split_snapshot.dart`). Schema and rules:
 * `docs/WIDGETS.md` › "Work split widget". Pure JVM code (no `android.*`), so
 * it is covered by plain unit tests (`src/test/.../WorkSplitSnapshotTest.kt`).
 */
object WorkSplitContract {
    const val SNAPSHOT_KEY = "hq_widget_worksplit_v1"
    const val STATE_OK = "ok"

    /** Fallback colour for a session whose project is missing from `projects` (the app's primary). */
    const val FALLBACK_COLOR = 0xFF7C4DFF.toInt()

    /** `perseveo://calendar/work-split?date=yyyy-MM-dd`: a day, a column or the header. */
    fun calendarUri(day: LocalDate): String = "perseveo://calendar/work-split?date=$day"

    /** `perseveo://projects/<projectId>`: a session. */
    fun projectUri(projectId: String): String =
        "perseveo://projects/" + java.net.URLEncoder.encode(projectId, "UTF-8").replace("+", "%20")
}

/** The three displays of the widget; [key] is what the per-widget setting stores. */
enum class WorkSplitDisplay(val key: String) {
    TODAY("today"),
    WEEK("week"),
    MONTH("month");

    /** The header toggle cycles Today → Week → Month → Today. */
    fun next(): WorkSplitDisplay = entries[(ordinal + 1) % entries.size]

    companion object {
        val DEFAULT = TODAY

        fun fromKey(key: String?): WorkSplitDisplay = entries.firstOrNull { it.key == key } ?: DEFAULT
    }
}

data class WsProject(val name: String, /** ARGB, narrowed to a signed Int. */ val color: Int)

data class WsSession(
    val start: String,
    val end: String,
    /** Minutes since midnight (wall clock, DST-proof; see the contract). */
    val startMinute: Int,
    val endMinute: Int,
    val projectId: String,
    val label: String,
    val attended: Boolean,
)

data class WsDeadline(val goalId: String, val projectId: String, val title: String, val done: Boolean)

data class WsDay(
    val sessionCount: Int,
    val sessions: List<WsSession>,
    val deadlineCount: Int,
    val deadlines: List<WsDeadline>,
) {
    /** Sessions not listed in [sessions] (the snapshot caps them at 6). */
    val moreSessions: Int get() = (sessionCount - sessions.size).coerceAtLeast(0)
    val moreDeadlines: Int get() = (deadlineCount - deadlines.size).coerceAtLeast(0)
    val hasDeadlines: Boolean get() = deadlineCount > 0 || deadlines.isNotEmpty()
    val isEmpty: Boolean get() = sessionCount == 0 && sessions.isEmpty() && !hasDeadlines

    companion object {
        val EMPTY = WsDay(0, emptyList(), 0, emptyList())
    }
}

/** The decoded snapshot. Only [STATE_OK][WorkSplitContract.STATE_OK] with a valid range [isOk]. */
data class WorkSplitSnapshot(
    val state: String,
    val rangeStart: LocalDate?,
    val rangeEnd: LocalDate?,
    val projects: Map<String, WsProject>,
    val days: Map<LocalDate, WsDay>,
) {
    /** Signed in. Anything else (signed out, unknown state, no or broken JSON) is the sign-in state. */
    val isOk: Boolean get() = state == WorkSplitContract.STATE_OK && rangeStart != null && rangeEnd != null

    /** Whether the snapshot knows [day]: inside `rangeStart..rangeEnd`. Outside, the data is unknown. */
    fun covers(day: LocalDate): Boolean =
        isOk && !day.isBefore(rangeStart) && !day.isAfter(rangeEnd)

    fun coversAll(days: List<LocalDate>): Boolean = days.all { covers(it) }

    /** A day inside the range that is not in `days` is empty. Call only for covered days. */
    fun day(date: LocalDate): WsDay = days[date] ?: WsDay.EMPTY

    fun color(projectId: String): Int = projects[projectId]?.color ?: WorkSplitContract.FALLBACK_COLOR

    /** The project name as the main text, the block's own label as detail (see [WorkSplitText.title]). */
    fun title(session: WsSession): WsSessionTitle = WorkSplitText.title(projects[session.projectId]?.name, session.label)

    companion object {
        val SIGNED_OUT = WorkSplitSnapshot("signedOut", null, null, emptyMap(), emptyMap())

        /**
         * Parses [json]. A missing or broken snapshot, or an unknown state, is
         * [SIGNED_OUT]. Unknown fields are ignored. Broken entries (bad day
         * key, unparseable time) are skipped; the day's counts are kept, so a
         * skipped session still shows in "+N".
         */
        fun parse(json: String?): WorkSplitSnapshot {
            if (json.isNullOrBlank()) return SIGNED_OUT
            return try {
                val root = JSONObject(json)
                if (root.optString("state") != WorkSplitContract.STATE_OK) return SIGNED_OUT
                val projects = mutableMapOf<String, WsProject>()
                root.optJSONObject("projects")?.let { p ->
                    for (id in p.keys()) {
                        val o = p.optJSONObject(id) ?: continue
                        projects[id] = WsProject(
                            name = o.optString("name", ""),
                            // Unsigned 32-bit in JSON: read as Long, keep the low 32 bits.
                            color = o.optLong("color", WorkSplitContract.FALLBACK_COLOR.toLong() and 0xFFFFFFFFL).toInt(),
                        )
                    }
                }
                val days = sortedMapOf<LocalDate, WsDay>()
                root.optJSONObject("days")?.let { d ->
                    for (key in d.keys()) {
                        val date = parseDate(key) ?: continue
                        val o = d.optJSONObject(key) ?: continue
                        days[date] = parseDay(o)
                    }
                }
                WorkSplitSnapshot(
                    state = WorkSplitContract.STATE_OK,
                    rangeStart = parseDate(root.optString("rangeStart")),
                    rangeEnd = parseDate(root.optString("rangeEnd")),
                    projects = projects,
                    days = days,
                )
            } catch (e: Exception) {
                SIGNED_OUT
            }
        }

        private fun parseDay(o: JSONObject): WsDay {
            val sessions = mutableListOf<WsSession>()
            o.optJSONArray("sessions")?.let { a ->
                for (i in 0 until a.length()) {
                    val s = a.optJSONObject(i) ?: continue
                    val start = s.optString("start")
                    val end = s.optString("end")
                    val startMin = WorkSplitLayout.minutes(start) ?: continue
                    val endMin = WorkSplitLayout.minutes(end) ?: continue
                    sessions += WsSession(
                        start = start,
                        end = end,
                        startMinute = startMin,
                        endMinute = endMin.coerceAtLeast(startMin),
                        projectId = s.optString("projectId", ""),
                        label = s.optString("label", ""),
                        attended = s.optBoolean("attended", false),
                    )
                }
            }
            sessions.sortWith(compareBy({ it.startMinute }, { it.endMinute }))
            val deadlines = mutableListOf<WsDeadline>()
            o.optJSONArray("deadlines")?.let { a ->
                for (i in 0 until a.length()) {
                    val g = a.optJSONObject(i) ?: continue
                    deadlines += WsDeadline(
                        goalId = g.optString("goalId", ""),
                        projectId = g.optString("projectId", ""),
                        title = g.optString("title", ""),
                        done = g.optBoolean("done", false),
                    )
                }
            }
            return WsDay(
                sessionCount = o.optInt("sessionCount", sessions.size).coerceAtLeast(sessions.size),
                sessions = sessions,
                deadlineCount = o.optInt("deadlineCount", deadlines.size).coerceAtLeast(deadlines.size),
                deadlines = deadlines,
            )
        }

        /** Strict `yyyy-MM-dd` (`2026-02-30` is rejected), else `null`. */
        fun parseDate(s: String?): LocalDate? {
            if (s == null || !DATE.matches(s)) return null
            return try {
                LocalDate.parse(s)
            } catch (e: DateTimeParseException) {
                null
            }
        }

        private val DATE = Regex("""\d{4}-\d{2}-\d{2}""")
    }
}

/** A session placed on a time axis: [gapBefore] and [duration] in minutes, from the window start. */
data class WsBlock(val session: WsSession, val gapBefore: Int, val duration: Int)

/** Date maths and timeline layout shared by the three displays (pure, unit-tested). */
object WorkSplitLayout {
    private const val DEFAULT_START = 8 * 60
    private const val DEFAULT_END = 18 * 60
    private const val MIN_SPAN = 4 * 60
    private const val DAY_END = 24 * 60

    /** `HH:mm` → minutes since midnight (0..1440), else `null`. `24:00` is accepted as an end. */
    fun minutes(hhmm: String?): Int? {
        if (hhmm == null) return null
        val m = Regex("""^(\d{1,2}):(\d{2})$""").find(hhmm) ?: return null
        val h = m.groupValues[1].toInt()
        val min = m.groupValues[2].toInt()
        if (min > 59 || h > 24 || (h == 24 && min != 0)) return null
        return h * 60 + min
    }

    /** The Monday of [date]'s ISO week. */
    fun weekStart(date: LocalDate): LocalDate =
        date.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))

    /** The 7 days of [date]'s week, Monday first. */
    fun weekDays(date: LocalDate): List<LocalDate> {
        val monday = weekStart(date)
        return (0L until 7L).map { monday.plusDays(it) }
    }

    /**
     * The Monday-first grid of [date]'s month: whole weeks from the Monday on
     * or before the 1st to the Sunday on or after the last day (4 to 6 rows).
     */
    fun monthGrid(date: LocalDate): List<List<LocalDate>> {
        val first = date.withDayOfMonth(1)
        val last = date.with(TemporalAdjusters.lastDayOfMonth())
        var monday = weekStart(first)
        val weeks = mutableListOf<List<LocalDate>>()
        while (!monday.isAfter(last)) {
            weeks += (0L until 7L).map { monday.plusDays(it) }
            monday = monday.plusWeeks(1)
        }
        return weeks
    }

    /**
     * The visible time window (minutes) for a set of days: from the earliest
     * start (floored to the hour) to the latest end (rounded up), at least
     * 4 h, within 0..24 h. 08:00–18:00 when there are no sessions.
     */
    fun timeWindow(days: List<WsDay>): IntRange {
        val sessions = days.flatMap { it.sessions }
        if (sessions.isEmpty()) return DEFAULT_START..DEFAULT_END
        var start = sessions.minOf { it.startMinute } / 60 * 60
        var end = (sessions.maxOf { it.endMinute } + 59) / 60 * 60
        if (end - start < MIN_SPAN) {
            val missing = MIN_SPAN - (end - start)
            start -= missing / 2
            end += missing - missing / 2
            if (start < 0) { end -= start; start = 0 }
            if (end > DAY_END) { start -= end - DAY_END; end = DAY_END }
            start = start / 60 * 60
            end = (end + 59) / 60 * 60
        }
        return start.coerceAtLeast(0)..end.coerceAtMost(DAY_END)
    }

    /**
     * Places [sessions] (sorted by start) on [window]: the gap since the
     * previous block and each block's duration. Parts outside the window are
     * cut; an overlap with the previous block is cut from the later one, so
     * blocks never stack (the app forbids overlapping time blocks anyway).
     */
    fun blocks(sessions: List<WsSession>, window: IntRange): List<WsBlock> {
        val out = mutableListOf<WsBlock>()
        var cursor = window.first
        for (s in sessions) {
            val start = s.startMinute.coerceIn(window.first, window.last).coerceAtLeast(cursor)
            val end = s.endMinute.coerceIn(window.first, window.last)
            if (end <= start) continue
            out += WsBlock(s, gapBefore = start - cursor, duration = end - start)
            cursor = end
        }
        return out
    }
}
