package ro.csm.perseveo.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.os.SystemClock
import android.util.TypedValue
import android.widget.RemoteViews
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.AndroidRemoteViews
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import es.antonborri.home_widget.HomeWidgetScheduler
import ro.csm.perseveo.R
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.TextStyle as DayTextStyle
import java.util.Locale

/**
 * "Focus": the running focus session counting down to `plannedEnd` with a
 * [android.widget.Chronometer] (in a RemoteViews, so it ticks without the app
 * or any update), the paused one frozen, or the next block and its start time
 * (docs/WIDGETS.md › Focus widget). A tap opens `perseveo://focus` (`/focus`).
 */
class FocusWidget : GlanceAppWidget() {

    override val stateDefinition = HomeWidgetGlanceStateDefinition()

    override val sizeMode = SizeMode.Responsive(setOf(ROW_NARROW, ROW, SMALL, MEDIUM))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent {
            val prefs = currentState<HomeWidgetGlanceState>().preferences
            val snapshot = FocusSnapshot.parse(prefs.getString(WidgetContract.SNAPSHOT_KEY, null))
            FocusContentView(snapshot.contentAt(System.currentTimeMillis()))
        }
    }

    override suspend fun providePreview(context: Context, widgetCategory: Int) {
        provideContent { FocusContentView(sample()) }
    }

    companion object {
        /** One row (the default, 4×1): label and status left, countdown right. */
        val ROW_NARROW = DpSize(110.dp, 40.dp)
        val ROW = DpSize(180.dp, 40.dp)

        /** Resized to two rows or more: the stacked layout. */
        val SMALL = DpSize(110.dp, 110.dp)
        val MEDIUM = DpSize(250.dp, 110.dp)

        fun sample(nowMs: Long = System.currentTimeMillis()) = FocusSnapshot.Content.Running(
            FocusSnapshot.Session(
                label = "Draft chapter",
                project = "Book",
                color = 0xFF7C4DFF.toInt(),
                plannedEndMs = nowMs + 25 * 60_000L,
                pausedAtMs = null,
                remainingSeconds = null,
            ),
        )
    }
}

@Composable
private fun FocusContentView(content: FocusSnapshot.Content) {
    val context = LocalContext.current
    val size = LocalSize.current
    val compact = size.height < FocusWidget.SMALL.height
    val small = size.width < (if (compact) FocusWidget.ROW.width else FocusWidget.MEDIUM.width)
    val uri = if (content is FocusSnapshot.Content.SignedOut) WidgetContract.OPEN_URI
    else FocusSnapshot.FOCUS_URI
    val accent = when (content) {
        is FocusSnapshot.Content.Running -> content.session.color
        is FocusSnapshot.Content.Paused -> content.session.color
        is FocusSnapshot.Content.Next -> content.block.color
        else -> null
    }
    Row(
        modifier = GlanceModifier
            .fillMaxSize()
            .appWidgetBackground()
            .cornerRadius(20.dp)
            .background(WidgetColors.background)
            .clickable(openAppAction(context, uri)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (accent != null) {
            Box(
                GlanceModifier.width(6.dp).fillMaxHeight().background(WidgetColors.fixed(accent)),
            ) {}
        }
        if (compact) {
            CompactContentView(content, narrow = small)
        } else Column(
            modifier = GlanceModifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            when (content) {
                FocusSnapshot.Content.SignedOut -> {
                    Header(context.getString(R.string.widget_focus_title))
                    Spacer(GlanceModifier.height(6.dp))
                    Secondary(context.getString(R.string.widget_focus_signed_out), maxLines = 3)
                    Spacer(GlanceModifier.height(4.dp))
                    Text(
                        text = context.getString(R.string.widget_open_app),
                        style = TextStyle(
                            color = WidgetColors.primary,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                }
                FocusSnapshot.Content.Empty -> {
                    Header(context.getString(R.string.widget_focus_title))
                    Spacer(GlanceModifier.height(6.dp))
                    Title(context.getString(R.string.widget_focus_empty), small)
                    Secondary(
                        context.getString(
                            if (small) R.string.widget_focus_empty_hint_short
                            else R.string.widget_focus_empty_hint,
                        ),
                        maxLines = 2,
                    )
                }
                is FocusSnapshot.Content.Running -> {
                    val s = content.session
                    Header(context.getString(R.string.widget_focus_title))
                    Spacer(GlanceModifier.height(4.dp))
                    Titles(s.label, s.project, small)
                    AndroidRemoteViews(
                        remoteViews = chronometer(context, content.endMs, s.color, timerSize(small)),
                        modifier = GlanceModifier.fillMaxWidth(),
                    )
                    Secondary(runningStatus(context, content), maxLines = 1)
                }
                is FocusSnapshot.Content.Paused -> {
                    val s = content.session
                    Header(context.getString(R.string.widget_focus_title))
                    Spacer(GlanceModifier.height(4.dp))
                    Titles(s.label, s.project, small)
                    Text(
                        text = frozen(s.frozenSeconds()),
                        style = TextStyle(
                            color = WidgetColors.fixed(s.color),
                            fontSize = timerSize(small),
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    Secondary(pausedStatus(context, s), maxLines = 1)
                }
                is FocusSnapshot.Content.Next -> {
                    val b = content.block
                    Header(
                        context.getString(
                            if (content.inProgress) R.string.widget_focus_now
                            else R.string.widget_focus_next,
                        ),
                    )
                    Spacer(GlanceModifier.height(4.dp))
                    Titles(b.label, b.project, small)
                    Spacer(GlanceModifier.height(2.dp))
                    val whenText = if (content.inProgress) {
                        context.getString(R.string.widget_focus_until, b.end)
                    } else {
                        "${dayLabel(context, b.startsAtMs)} · ${b.start}"
                    }
                    Text(
                        text = whenText,
                        style = TextStyle(
                            color = WidgetColors.fixed(b.color),
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    if (!small && !content.inProgress) {
                        Secondary("${b.start} – ${b.end}", maxLines = 1)
                    }
                }
            }
        }
    }
}

/**
 * The one-row layout (the default 4×1, and 2×1/3×1): two short lines on the
 * left (the label, then the state) and the countdown or frozen time on the
 * right, vertically centred with tight padding so a single cell row is
 * enough. [narrow] (2×1) drops the project and uses the shorter copy.
 */
@Composable
private fun CompactContentView(content: FocusSnapshot.Content, narrow: Boolean) {
    val context = LocalContext.current
    Row(
        modifier = GlanceModifier.fillMaxSize().padding(horizontal = 12.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = GlanceModifier.defaultWeight()) {
            when (content) {
                FocusSnapshot.Content.SignedOut -> {
                    CompactTitle(context.getString(R.string.widget_open_app), WidgetColors.primary)
                    Secondary(context.getString(R.string.widget_focus_signed_out), maxLines = 1)
                }
                FocusSnapshot.Content.Empty -> {
                    CompactTitle(context.getString(R.string.widget_focus_empty))
                    Secondary(
                        context.getString(
                            if (narrow) R.string.widget_focus_empty_hint_short
                            else R.string.widget_focus_empty_hint,
                        ),
                        maxLines = 1,
                    )
                }
                is FocusSnapshot.Content.Running -> {
                    val s = content.session
                    CompactTitle(s.label)
                    Secondary(withProject(runningStatus(context, content), s, narrow), maxLines = 1)
                }
                is FocusSnapshot.Content.Paused -> {
                    val s = content.session
                    CompactTitle(s.label)
                    Secondary(withProject(pausedStatus(context, s), s, narrow), maxLines = 1)
                }
                is FocusSnapshot.Content.Next -> {
                    val b = content.block
                    CompactTitle(b.label)
                    val whenText = if (content.inProgress) {
                        context.getString(R.string.widget_focus_until, b.end)
                    } else {
                        "${dayLabel(context, b.startsAtMs)} · ${b.start}"
                    }
                    val prefix = context.getString(
                        if (content.inProgress) R.string.widget_focus_now else R.string.widget_focus_next,
                    )
                    Text(
                        text = if (narrow) whenText else "$prefix · $whenText",
                        style = TextStyle(
                            color = WidgetColors.fixed(b.color),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                }
            }
        }
        when (content) {
            is FocusSnapshot.Content.Running -> {
                val s = content.session
                Spacer(GlanceModifier.width(8.dp))
                AndroidRemoteViews(
                    remoteViews = chronometer(
                        context,
                        content.endMs,
                        s.color,
                        compactTimerSize(narrow),
                        R.layout.widget_focus_chronometer_compact,
                    ),
                )
            }
            is FocusSnapshot.Content.Paused -> {
                val s = content.session
                Spacer(GlanceModifier.width(8.dp))
                Text(
                    text = frozen(s.frozenSeconds()),
                    style = TextStyle(
                        color = WidgetColors.fixed(s.color),
                        fontSize = compactTimerSize(narrow),
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
            }
            else -> {}
        }
    }
}

@Composable
private fun CompactTitle(text: String, color: androidx.glance.unit.ColorProvider = WidgetColors.onSurface) {
    Text(
        text = text,
        style = TextStyle(color = color, fontSize = 14.sp, fontWeight = FontWeight.Bold),
        maxLines = 1,
    )
}

/**
 * The state line of a running session: "Until 10:30" for a plain timer,
 * "Work 2/3 · until 10:50" or "Break · until 11:00" (the phase's end) with
 * work / break phases.
 */
private fun runningStatus(context: Context, c: FocusSnapshot.Content.Running): String {
    val p = c.phase ?: return context.getString(R.string.widget_focus_until, clock(c.session.plannedEndMs))
    return if (p.isBreak) {
        context.getString(R.string.widget_focus_break_until, clock(p.endsAtMs))
    } else {
        context.getString(R.string.widget_focus_work_until, p.cycle, c.session.cycles, clock(p.endsAtMs))
    }
}

/** "Paused", or "Paused · Work" / "Paused · Break" with phases. */
private fun pausedStatus(context: Context, s: FocusSnapshot.Session): String = context.getString(
    when {
        !s.phased -> R.string.widget_focus_paused
        s.phase == FocusSnapshot.PHASE_BREAK -> R.string.widget_focus_paused_break
        else -> R.string.widget_focus_paused_work
    },
)

/** "Until 10:30 · Book": the project after the state when it differs from the label. */
private fun withProject(state: String, s: FocusSnapshot.Session, narrow: Boolean): String {
    val project = s.project.trim()
    if (narrow || project.isEmpty() || project.equals(s.label.trim(), ignoreCase = true)) return state
    return "$state · $project"
}

private fun compactTimerSize(narrow: Boolean): TextUnit = if (narrow) 22.sp else 26.sp

@Composable
private fun Header(text: String) {
    Text(
        text = text,
        style = TextStyle(color = WidgetColors.primary, fontSize = 12.sp, fontWeight = FontWeight.Bold),
        maxLines = 1,
    )
}

@Composable
private fun Title(text: String, small: Boolean) {
    Text(
        text = text,
        style = TextStyle(
            color = WidgetColors.onSurface,
            fontSize = if (small) 14.sp else 16.sp,
            fontWeight = FontWeight.Bold,
        ),
        maxLines = if (small) 2 else 1,
    )
}

/** The label (or project) first; the project as a detail when it differs. */
@Composable
private fun Titles(label: String, project: String, small: Boolean) {
    Title(label, small)
    if (project.isNotBlank() && !project.trim().equals(label.trim(), ignoreCase = true)) {
        Secondary(project, maxLines = 1)
    }
}

@Composable
private fun Secondary(text: String, maxLines: Int) {
    Text(
        text = text,
        style = TextStyle(color = WidgetColors.secondaryText, fontSize = 12.sp),
        maxLines = maxLines,
    )
}

private fun timerSize(small: Boolean): TextUnit = if (small) 28.sp else 34.sp

/**
 * A countdown [android.widget.Chronometer] to [plannedEndMs] (the current
 * phase's end with work / break phases). Its base is on the
 * elapsed-realtime clock, so it keeps ticking (and survives wall-clock
 * changes) with no widget update. At that end a scheduled update
 * ([FocusWidgetReceiver.onUpdate]) replaces it before it goes negative.
 */
private fun chronometer(
    context: Context,
    plannedEndMs: Long,
    color: Int,
    size: TextUnit,
    layout: Int = R.layout.widget_focus_chronometer,
): RemoteViews {
    val base = SystemClock.elapsedRealtime() + (plannedEndMs - System.currentTimeMillis())
    return RemoteViews(context.packageName, layout).apply {
        setChronometer(R.id.focus_chronometer, base, null, true)
        setChronometerCountDown(R.id.focus_chronometer, true)
        setTextColor(R.id.focus_chronometer, color)
        setTextViewTextSize(R.id.focus_chronometer, TypedValue.COMPLEX_UNIT_SP, size.value)
    }
}

private fun frozen(seconds: Int): String {
    val h = seconds / 3600
    val m = (seconds % 3600) / 60
    val s = seconds % 60
    return if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
    else String.format(Locale.US, "%02d:%02d", m, s)
}

private fun clock(ms: Long): String {
    val t = Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault()).toLocalTime()
    return String.format(Locale.US, "%02d:%02d", t.hour, t.minute)
}

/** "Today", "Tomorrow" or the short weekday of [ms] (local). */
private fun dayLabel(context: Context, ms: Long): String {
    val zone = ZoneId.systemDefault()
    val day = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()
    val today = LocalDate.now(zone)
    return when (day) {
        today -> context.getString(R.string.widget_worksplit_today)
        today.plusDays(1) -> context.getString(R.string.widget_focus_tomorrow)
        else -> day.dayOfWeek.getDisplayName(DayTextStyle.SHORT, Locale.getDefault())
    }
}

class FocusWidgetReceiver : HomeWidgetGlanceWidgetReceiver<FocusWidget>() {
    override val glanceAppWidget = FocusWidget()

    override fun previewFingerprint(context: Context): String = "focus-v2"

    /**
     * Re-render at the moments the content changes by itself (the session's
     * planned end and phase ends, each next block's start and end) and at the next local
     * midnights (the "Today"/"Tomorrow" labels), through home_widget's
     * [HomeWidgetScheduler] (exact when allowed). Every update ends here
     * again, so the chain is re-armed from the latest snapshot.
     */
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        super.onUpdate(context, appWidgetManager, appWidgetIds)
        try {
            val prefs = context.getSharedPreferences(WidgetContract.PREFERENCES_NAME, Context.MODE_PRIVATE)
            val snapshot = FocusSnapshot.parse(prefs.getString(WidgetContract.SNAPSHOT_KEY, null))
            val now = System.currentTimeMillis()
            // A second after each change, so the content has surely switched.
            val times = (snapshot.changesAfter(now).map { it + 1_000L } + MidnightRefresh.nextMidnights())
                .distinct()
                .sorted()
            HomeWidgetScheduler.schedule(context, javaClass.name, times)
        } catch (e: Exception) {
            android.util.Log.w("HabitQuestWidgets", "Could not schedule the focus widget refresh", e)
        }
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        MidnightRefresh.cancel(context, javaClass.name)
    }
}
