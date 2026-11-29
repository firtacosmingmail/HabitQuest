package ro.csm.perseveo.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate

class WorkSplitSnapshotTest {

    // The example of docs/WIDGETS.md › Work split widget (plus an unknown field).
    private val json = """
        {
          "version": 1,
          "state": "ok",
          "today": "2026-11-29",
          "generatedAt": "2026-11-29T08:00:00.000Z",
          "weekStart": "2026-11-23",
          "nextWeekStart": "2026-11-30",
          "monthStart": "2026-11-01",
          "nextMonthStart": "2026-12-01",
          "rangeStart": "2026-10-26",
          "rangeEnd": "2027-01-03",
          "somethingNew": [1, 2, 3],
          "projects": {
            "book": { "name": "Book", "color": 4286336511, "colorHex": "#7C4DFF" },
            "gym": { "name": "Gym", "color": 4281255094, "colorHex": "#2EC4B6" }
          },
          "days": {
            "2026-11-29": {
              "sessionCount": 8,
              "sessions": [
                { "start": "09:00", "end": "10:30", "projectId": "book", "label": "Draft chapter", "attended": false },
                { "start": "07:15", "end": "08:00", "projectId": "gym", "label": "Gym", "attended": true }
              ],
              "deadlineCount": 0,
              "deadlines": []
            },
            "2026-12-15": {
              "sessionCount": 0,
              "sessions": [],
              "deadlineCount": 4,
              "deadlines": [
                { "goalId": "c81e", "projectId": "book", "title": "Ship v1", "done": true }
              ]
            },
            "not-a-day": { "sessionCount": 1, "sessions": [] }
          }
        }
    """.trimIndent()

    private fun d(s: String) = LocalDate.parse(s)

    @Test
    fun parsesTheContractExample() {
        val s = WorkSplitSnapshot.parse(json)
        assertTrue(s.isOk)
        assertEquals(d("2026-10-26"), s.rangeStart)
        assertEquals(d("2027-01-03"), s.rangeEnd)
        assertEquals(0xFF7C4DFF.toInt(), s.color("book"))
        assertEquals(0xFF2EC4B6.toInt(), s.color("gym"))
        assertEquals(WorkSplitContract.FALLBACK_COLOR, s.color("unknown"))
        assertEquals(2, s.days.size) // "not-a-day" is skipped

        val today = s.day(d("2026-11-29"))
        // Sorted by start time even if the JSON is not.
        assertEquals(listOf("Gym", "Draft chapter"), today.sessions.map { it.label })
        assertEquals(7 * 60 + 15, today.sessions[0].startMinute)
        assertEquals(10 * 60 + 30, today.sessions[1].endMinute)
        assertTrue(today.sessions[0].attended)
        assertEquals(6, today.moreSessions) // +N from sessionCount
        assertFalse(today.hasDeadlines)

        val deadline = s.day(d("2026-12-15"))
        assertTrue(deadline.hasDeadlines)
        assertEquals(3, deadline.moreDeadlines)
        assertTrue(deadline.deadlines.single().done)
    }

    @Test
    fun missingDayInsideTheRangeIsEmpty() {
        val s = WorkSplitSnapshot.parse(json)
        assertTrue(s.covers(d("2026-11-30")))
        assertSame(WsDay.EMPTY, s.day(d("2026-11-30")))
    }

    @Test
    fun coverageFollowsTheRange() {
        val s = WorkSplitSnapshot.parse(json)
        assertTrue(s.covers(d("2026-10-26")))
        assertTrue(s.covers(d("2027-01-03")))
        assertFalse(s.covers(d("2026-10-25")))
        assertFalse(s.covers(d("2027-01-04"))) // past rangeEnd: "Open Perseveo"
        // After the month rolls over, December's grid is still covered.
        assertTrue(s.coversAll(WorkSplitLayout.monthGrid(d("2026-12-01")).flatten()))
        // January's is not (its grid runs past rangeEnd).
        assertFalse(s.coversAll(WorkSplitLayout.monthGrid(d("2027-01-01")).flatten()))
    }

    @Test
    fun signedOutUnknownBrokenOrMissingSnapshot() {
        assertFalse(WorkSplitSnapshot.parse(null).isOk)
        assertFalse(WorkSplitSnapshot.parse("").isOk)
        assertFalse(WorkSplitSnapshot.parse("{not json").isOk)
        assertFalse(WorkSplitSnapshot.parse("""{"version":1,"state":"signedOut"}""").isOk)
        assertFalse(WorkSplitSnapshot.parse("""{"version":1,"state":"later"}""").isOk)
        assertFalse(WorkSplitSnapshot.parse("""{"version":1}""").isOk)
        // ok without a valid range: data unknown.
        assertFalse(WorkSplitSnapshot.parse("""{"state":"ok","rangeStart":"2026-02-30","rangeEnd":"2026-03-01"}""").isOk)
        assertFalse(WorkSplitSnapshot.SIGNED_OUT.covers(d("2026-11-29")))
    }

    @Test
    fun badSessionTimesAreSkippedButCounted() {
        val s = WorkSplitSnapshot.parse(
            """{"state":"ok","rangeStart":"2026-11-23","rangeEnd":"2026-11-29","days":{"2026-11-24":
               {"sessionCount":2,"sessions":[{"start":"9am","end":"10:00","projectId":"a","label":"x"},
               {"start":"10:00","end":"11:00","projectId":"a","label":"y"}]}}}""",
        )
        val day = s.day(d("2026-11-24"))
        assertEquals(listOf("y"), day.sessions.map { it.label })
        assertEquals(1, day.moreSessions)
    }

    @Test
    fun strictDatesAndTimes() {
        assertNull(WorkSplitSnapshot.parseDate("2026-02-30"))
        assertNull(WorkSplitSnapshot.parseDate("2026-2-3"))
        assertEquals(d("2024-02-29"), WorkSplitSnapshot.parseDate("2024-02-29"))
        assertEquals(0, WorkSplitLayout.minutes("00:00"))
        assertEquals(1440, WorkSplitLayout.minutes("24:00"))
        assertEquals(9 * 60 + 5, WorkSplitLayout.minutes("09:05"))
        assertNull(WorkSplitLayout.minutes("24:30"))
        assertNull(WorkSplitLayout.minutes("12:60"))
        assertNull(WorkSplitLayout.minutes("noon"))
    }

    @Test
    fun weekIsMondayFirst() {
        val week = WorkSplitLayout.weekDays(d("2026-11-29")) // a Sunday
        assertEquals(d("2026-11-23"), week.first())
        assertEquals(d("2026-11-29"), week.last())
        assertEquals(d("2026-11-30"), WorkSplitLayout.weekDays(d("2026-11-30")).first())
    }

    @Test
    fun monthGridHasWholeMondayFirstWeeks() {
        val nov = WorkSplitLayout.monthGrid(d("2026-11-29"))
        assertEquals(6, nov.size) // Nov 2026 starts on a Sunday
        assertEquals(d("2026-10-26"), nov.first().first())
        assertEquals(d("2026-12-06"), nov.last().last())
        assertTrue(nov.all { it.size == 7 })
        // February 2027 starts on a Monday and has exactly 4 weeks.
        val feb = WorkSplitLayout.monthGrid(d("2027-02-10"))
        assertEquals(4, feb.size)
        assertEquals(d("2027-02-01"), feb.first().first())
        assertEquals(d("2027-02-28"), feb.last().last())
    }

    private fun session(start: String, end: String) = WsSession(
        start, end, WorkSplitLayout.minutes(start)!!, WorkSplitLayout.minutes(end)!!, "p", "l", false,
    )

    private fun dayOf(vararg s: WsSession) = WsDay(s.size, s.toList(), 0, emptyList())

    @Test
    fun timeWindowRoundsToHoursWithAMinimumSpan() {
        assertEquals(8 * 60..18 * 60, WorkSplitLayout.timeWindow(emptyList()))
        assertEquals(
            7 * 60..17 * 60,
            WorkSplitLayout.timeWindow(listOf(dayOf(session("07:15", "08:00")), dayOf(session("15:00", "16:30")))),
        )
        // A single short session still gets a 4 h window around it.
        val w = WorkSplitLayout.timeWindow(listOf(dayOf(session("10:00", "11:00"))))
        assertTrue(w.last - w.first >= 4 * 60)
        assertTrue(w.first <= 10 * 60 && w.last >= 11 * 60)
        // Clamped to the day.
        val late = WorkSplitLayout.timeWindow(listOf(dayOf(session("23:00", "24:00"))))
        assertEquals(24 * 60, late.last)
        assertEquals(20 * 60, late.first)
    }

    @Test
    fun blocksArePlacedByWallClockMinutes() {
        val window = 8 * 60..12 * 60
        val blocks = WorkSplitLayout.blocks(
            listOf(session("07:00", "08:30"), session("09:00", "10:00"), session("09:30", "10:30"), session("11:30", "13:00")),
            window,
        )
        // 07:00–08:30 is cut to 08:00–08:30; the overlapping 09:30 one starts at 10:00; 11:30–13:00 is cut at 12:00.
        assertEquals(listOf(0, 30, 0, 60), blocks.map { it.gapBefore })
        assertEquals(listOf(30, 60, 30, 30), blocks.map { it.duration })
        // Fully outside the window: dropped.
        assertTrue(WorkSplitLayout.blocks(listOf(session("13:00", "14:00")), window).isEmpty())
    }

    @Test
    fun displayKeysAndCycle() {
        assertEquals(WorkSplitDisplay.TODAY, WorkSplitDisplay.fromKey(null))
        assertEquals(WorkSplitDisplay.TODAY, WorkSplitDisplay.fromKey("bogus"))
        assertEquals(WorkSplitDisplay.MONTH, WorkSplitDisplay.fromKey("month"))
        assertEquals(WorkSplitDisplay.WEEK, WorkSplitDisplay.TODAY.next())
        assertEquals(WorkSplitDisplay.TODAY, WorkSplitDisplay.MONTH.next())
    }

    @Test
    fun deepLinksMatchTheContract() {
        assertEquals("perseveo://calendar/work-split?date=2026-11-29", WorkSplitContract.calendarUri(d("2026-11-29")))
        assertEquals(
            "perseveo://projects/3f6c0e1a-1b2c-4d5e-8f90-123456789abc",
            WorkSplitContract.projectUri("3f6c0e1a-1b2c-4d5e-8f90-123456789abc"),
        )
    }
}
