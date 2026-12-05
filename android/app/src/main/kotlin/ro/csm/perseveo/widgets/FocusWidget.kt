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

    override val sizeMode = SizeMode.Responsive(setOf(SMALL, MEDIUM))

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
    val small = LocalSize.current.width < FocusWidget.MEDIUM.width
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
        Column(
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
                        remoteViews = chronometer(context, s.plannedEndMs, s.color, small),
                        modifier = GlanceModifier.fillMaxWidth(),
                    )
                    Secondary(
                        context.getString(R.string.widget_focus_until, clock(s.plannedEndMs)),
                        maxLines = 1,
                    )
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
                    Secondary(context.getString(R.string.widget_focus_paused), maxLines = 1)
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
 * A countdown [android.widget.Chronometer] to [plannedEndMs]. Its base is on
 * the elapsed-realtime clock, so it keeps ticking (and survives wall-clock
 * changes) with no widget update. At [plannedEndMs] a scheduled update
 * ([FocusWidgetReceiver.onUpdate]) replaces it before it goes negative.
 */
private fun chronometer(context: Context, plannedEndMs: Long, color: Int, small: Boolean): RemoteViews {
    val base = SystemClock.elapsedRealtime() + (plannedEndMs - System.currentTimeMillis())
    return RemoteViews(context.packageName, R.layout.widget_focus_chronometer).apply {
        setChronometer(R.id.focus_chronometer, base, null, true)
        setChronometerCountDown(R.id.focus_chronometer, true)
        setTextColor(R.id.focus_chronometer, color)
        setTextViewTextSize(
            R.id.focus_chronometer,
            TypedValue.COMPLEX_UNIT_SP,
            timerSize(small).value,
        )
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

    override fun previewFingerprint(context: Context): String = "focus-v1"

    /**
     * Re-render at the moments the content changes by itself (the session's
     * planned end, each next block's start and end) and at the next local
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
