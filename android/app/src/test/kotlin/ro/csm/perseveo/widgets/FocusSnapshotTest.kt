package ro.csm.perseveo.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class FocusSnapshotTest {

    private fun ms(iso: String) = Instant.parse(iso).toEpochMilli()

    private val next = """
        "next": [
          { "timeBlockId": "b1", "label": "Draft chapter", "project": "Book", "color": 4286336511,
            "date": "2026-11-29", "start": "09:00", "end": "10:30",
            "startsAt": "2026-11-29T08:00:00.000Z", "endsAt": "2026-11-29T09:30:00.000Z" },
          { "timeBlockId": "b3", "label": "Gym", "project": "Gym", "color": 4281255094,
            "date": "2026-11-29", "start": "18:00", "end": "19:00",
            "startsAt": "2026-11-29T17:00:00.000Z", "endsAt": "2026-11-29T18:00:00.000Z" },
          { "broken": true }
        ]
    """

    private fun json(session: String = "null", enabled: Boolean = true, state: String = "ok") = """
        { "version": 2, "state": "$state",
          "focus": { "enabled": $enabled, "uri": "perseveo://focus", "session": $session, $next } }
    """.trimIndent()

    private val running = """
        { "label": "Draft chapter", "project": "Book", "color": 4286336511,
          "startedAt": "2026-11-29T08:05:00.000Z", "plannedEnd": "2026-11-29T09:35:00.000Z",
          "paused": false, "pausedAt": null, "remainingSeconds": null }
    """

    private val paused = """
        { "label": "Draft chapter", "project": "Book", "color": 4286336511,
          "startedAt": "2026-11-29T08:05:00.000Z", "plannedEnd": "2026-11-29T09:35:00.000Z",
          "paused": true, "pausedAt": "2026-11-29T08:20:00.000Z", "remainingSeconds": 4500 }
    """

    @Test
    fun noSnapshotOrSignedOut() {
        assertSame(FocusSnapshot.SIGNED_OUT, FocusSnapshot.parse(null))
        assertSame(FocusSnapshot.SIGNED_OUT, FocusSnapshot.parse("{oops"))
        val s = FocusSnapshot.parse(json(state = "signedOut"))
        assertEquals(FocusSnapshot.Content.SignedOut, s.contentAt(0))
    }

    @Test
    fun olderAppWithoutFocusOrFlagOffIsEmpty() {
        val old = FocusSnapshot.parse("""{ "version": 1, "state": "noHabits" }""")
        assertEquals(FocusSnapshot.Content.Empty, old.contentAt(0))
        val off = FocusSnapshot.parse(json(enabled = false))
        assertEquals(FocusSnapshot.Content.Empty, off.contentAt(ms("2026-11-29T07:00:00Z")))
        assertTrue(off.changesAfter(0).isEmpty())
    }

    @Test
    fun nextBlockThenInProgressThenTheOneAfterThenEmpty() {
        val s = FocusSnapshot.parse(json())
        assertEquals(2, s.next.size) // the broken entry is skipped
        val before = s.contentAt(ms("2026-11-29T07:00:00Z")) as FocusSnapshot.Content.Next
        assertEquals("Draft chapter", before.block.label)
        assertFalse(before.inProgress)
        val during = s.contentAt(ms("2026-11-29T08:30:00Z")) as FocusSnapshot.Content.Next
        assertTrue(during.inProgress)
        val after = s.contentAt(ms("2026-11-29T10:00:00Z")) as FocusSnapshot.Content.Next
        assertEquals("Gym", after.block.label)
        assertEquals(FocusSnapshot.Content.Empty, s.contentAt(ms("2026-11-29T19:00:00Z")))
    }

    @Test
    fun runningCountsDownUntilPlannedEndThenShowsNext() {
        val s = FocusSnapshot.parse(json(session = running))
        val r = s.contentAt(ms("2026-11-29T08:30:00Z")) as FocusSnapshot.Content.Running
        assertEquals(ms("2026-11-29T09:35:00Z"), r.session.plannedEndMs)
        val later = s.contentAt(ms("2026-11-29T09:40:00Z")) as FocusSnapshot.Content.Next
        assertEquals("Gym", later.block.label)
        assertEquals(
            listOf(ms("2026-11-29T09:30:00Z"), ms("2026-11-29T09:35:00Z"), ms("2026-11-29T17:00:00Z"), ms("2026-11-29T18:00:00Z")),
            s.changesAfter(ms("2026-11-29T08:30:00Z")),
        )
    }

    @Test
    fun pausedIsFrozen() {
        val s = FocusSnapshot.parse(json(session = paused))
        val p = s.contentAt(ms("2026-11-29T12:00:00Z")) as FocusSnapshot.Content.Paused
        assertEquals(4500, p.session.frozenSeconds())
        assertFalse(s.changesAfter(ms("2026-11-29T08:30:00Z")).contains(ms("2026-11-29T09:35:00Z")))
    }

    // 08:05–09:35 UTC at 50/10: work –08:55, break –09:05, work –09:35 (v3).
    private val phased = """
        { "label": "Draft chapter", "project": "Book", "color": 4286336511,
          "startedAt": "2026-11-29T08:05:00.000Z", "plannedEnd": "2026-11-29T09:35:00.000Z",
          "paused": false, "pausedAt": null, "remainingSeconds": null,
          "phased": true, "phase": "work", "phaseEndsAt": "2026-11-29T08:55:00.000Z",
          "phaseRemainingSeconds": null, "nextPhase": "break", "cycle": 1, "cycles": 2,
          "phases": [
            { "kind": "work", "cycle": 1, "startsAt": "2026-11-29T08:05:00.000Z", "endsAt": "2026-11-29T08:55:00.000Z" },
            { "kind": "break", "cycle": 1, "startsAt": "2026-11-29T08:55:00.000Z", "endsAt": "2026-11-29T09:05:00.000Z" },
            { "kind": "work", "cycle": 2, "startsAt": "2026-11-29T09:05:00.000Z", "endsAt": "2026-11-29T09:35:00.000Z" }
          ] }
    """

    @Test
    fun phasedCountsDownThePhaseAndSwitchesAtItsEnd() {
        val s = FocusSnapshot.parse(json(session = phased))
        val work = s.contentAt(ms("2026-11-29T08:30:00Z")) as FocusSnapshot.Content.Running
        assertEquals("work", work.phase!!.kind)
        assertEquals(ms("2026-11-29T08:55:00Z"), work.endMs)
        assertEquals(2, work.session.cycles)
        val rest = s.contentAt(ms("2026-11-29T09:00:00Z")) as FocusSnapshot.Content.Running
        assertTrue(rest.phase!!.isBreak)
        assertEquals(ms("2026-11-29T09:05:00Z"), rest.endMs)
        val work2 = s.contentAt(ms("2026-11-29T09:10:00Z")) as FocusSnapshot.Content.Running
        assertEquals(2, work2.phase!!.cycle)
        assertEquals(ms("2026-11-29T09:35:00Z"), work2.endMs)
        val changes = s.changesAfter(ms("2026-11-29T08:30:00Z"))
        assertTrue(changes.contains(ms("2026-11-29T08:55:00Z")))
        assertTrue(changes.contains(ms("2026-11-29T09:05:00Z")))
    }

    @Test
    fun aV2SessionIsAPlainTimer() {
        val s = FocusSnapshot.parse(json(session = running))
        val r = s.contentAt(ms("2026-11-29T08:30:00Z")) as FocusSnapshot.Content.Running
        assertEquals(null, r.phase)
        assertEquals(ms("2026-11-29T09:35:00Z"), r.endMs)
    }

    @Test
    fun pausedPhasedShowsThePhaseTimeLeft() {
        val p = paused.replace(
            "\"remainingSeconds\": 4500",
            "\"remainingSeconds\": 4500, \"phased\": true, \"phase\": \"work\", \"phaseRemainingSeconds\": 2100, \"phases\": []",
        )
        val s = FocusSnapshot.parse(json(session = p))
        val c = s.contentAt(ms("2026-11-29T12:00:00Z")) as FocusSnapshot.Content.Paused
        assertEquals(2100, c.session.frozenSeconds())
        assertEquals("work", c.session.phase)
    }
}
