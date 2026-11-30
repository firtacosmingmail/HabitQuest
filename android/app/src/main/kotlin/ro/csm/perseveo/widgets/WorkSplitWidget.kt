package ro.csm.perseveo.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.text.format.DateFormat
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.lazy.items
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.state.updateAppWidgetState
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
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import ro.csm.perseveo.R
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as JavaTextStyle
import java.util.Locale

/**
 * "Work split": the projects' time-block sessions and goal deadlines from
 * `hq_widget_worksplit_v1` (docs/WIDGETS.md › Work split widget), in one of
 * three displays chosen per widget ([WorkSplitDisplayStore]): Today (a list),
 * Week (7 columns, blocks placed by time) or Month (a grid with dots).
 *
 * The day is always the device's local date (never the snapshot's `today`),
 * so the widget rolls over at midnight from the same snapshot; a needed day
 * outside `rangeStart..rangeEnd` shows "Open Perseveo".
 *
 * [SizeMode.Exact]: the Week timeline is laid out in dp from the real size.
 */
class WorkSplitWidget : GlanceAppWidget() {

    override val stateDefinition = HomeWidgetGlanceStateDefinition()

    override val sizeMode: SizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val appWidgetId = try {
            GlanceAppWidgetManager(context).getAppWidgetId(id)
        } catch (e: Exception) {
            AppWidgetManager.INVALID_APPWIDGET_ID
        }
        provideContent {
            val prefs = currentState<HomeWidgetGlanceState>().preferences
            // Read on every recomposition: the header toggle and the
            // configuration screen change it, then call update().
            val display = WorkSplitDisplayStore.get(LocalContext.current, appWidgetId)
            WorkSplitContent(
                snapshot = WorkSplitSnapshot.parse(prefs.getString(WorkSplitContract.SNAPSHOT_KEY, null)),
                display = display,
                today = LocalDate.now(),
                interactive = true,
            )
        }
    }

    /** Generated gallery preview on Android 15+ (sample data, never the user's). */
    override suspend fun providePreview(context: Context, widgetCategory: Int) {
        provideContent {
            val today = LocalDate.now()
            WorkSplitContent(WorkSplitSample.build(today), WorkSplitDisplay.WEEK, today, interactive = false)
        }
    }
}

/** Glance action: the header's D · W · M toggle. */
class WorkSplitSetDisplayAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val display = WorkSplitDisplay.fromKey(parameters[DISPLAY_KEY])
        val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(glanceId)
        WorkSplitDisplayStore.set(context, appWidgetId, display)
        // A fresh state object makes the running session recompose (as
        // HomeWidgetGlanceWidgetReceiver.onUpdate does), which re-reads the display.
        updateAppWidgetState(context, HomeWidgetGlanceStateDefinition(), glanceId) { it }
        WorkSplitWidget().update(context, glanceId)
    }

    companion object {
        val DISPLAY_KEY = ActionParameters.Key<String>("display")
    }
}

private val deadlineColor = WidgetColors.fixed(0xFFFF6B6B.toInt()) // the app's coral

@Composable
internal fun WorkSplitContent(
    snapshot: WorkSplitSnapshot,
    display: WorkSplitDisplay,
    today: LocalDate,
    interactive: Boolean,
) {
    val context = LocalContext.current
    val compact = LocalSize.current.width < 180.dp
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .appWidgetBackground()
            .cornerRadius(20.dp)
            .background(WidgetColors.background)
            .padding(horizontal = if (compact) 10.dp else 12.dp, vertical = 10.dp),
    ) {
        WsHeader(display, today, compact, interactive)
        Spacer(GlanceModifier.height(HEADER_GAP))
        val needed = when (display) {
            WorkSplitDisplay.TODAY -> listOf(today)
            WorkSplitDisplay.WEEK -> WorkSplitLayout.weekDays(today)
            WorkSplitDisplay.MONTH -> WorkSplitLayout.monthGrid(today).flatten()
        }
        when {
            !snapshot.isOk -> OpenAppPrompt(context.getString(R.string.widget_worksplit_signed_out))
            // Past rangeEnd (or before rangeStart): the data is unknown.
            !snapshot.coversAll(needed) -> OpenAppPrompt(
                message = context.getString(R.string.widget_worksplit_stale),
                uri = WorkSplitContract.calendarUri(today),
            )
            display == WorkSplitDisplay.TODAY -> TodayDisplay(snapshot, today, compact)
            display == WorkSplitDisplay.WEEK -> WeekDisplay(snapshot, today)
            else -> MonthDisplay(snapshot, today)
        }
    }
}

private val HEADER_HEIGHT = 22.dp
private val HEADER_GAP = 4.dp

@Composable
private fun WsHeader(display: WorkSplitDisplay, today: LocalDate, compact: Boolean, interactive: Boolean) {
    val context = LocalContext.current
    val locale = Locale.getDefault()
    val title = when (display) {
        WorkSplitDisplay.TODAY ->
            if (compact) context.getString(R.string.widget_worksplit_today)
            else context.getString(R.string.widget_worksplit_today) + " · " +
                today.format(DateTimeFormatter.ofPattern("EEE d MMM", locale))
        WorkSplitDisplay.WEEK -> weekTitle(WorkSplitLayout.weekDays(today), locale)
        WorkSplitDisplay.MONTH -> today.format(DateTimeFormatter.ofPattern(if (compact) "MMM yyyy" else "MMMM yyyy", locale))
    }
    Row(
        modifier = GlanceModifier.fillMaxWidth().height(HEADER_HEIGHT),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            style = TextStyle(color = WidgetColors.primary, fontSize = 14.sp, fontWeight = FontWeight.Bold),
            maxLines = 1,
            modifier = GlanceModifier
                .defaultWeight()
                .clickable(openAppAction(context, WorkSplitContract.calendarUri(today))),
        )
        WorkSplitDisplay.entries.forEach { d ->
            val selected = d == display
            val label = context.getString(
                when (d) {
                    WorkSplitDisplay.TODAY -> R.string.widget_worksplit_today_short
                    WorkSplitDisplay.WEEK -> R.string.widget_worksplit_week_short
                    WorkSplitDisplay.MONTH -> R.string.widget_worksplit_month_short
                },
            )
            val name = context.getString(
                when (d) {
                    WorkSplitDisplay.TODAY -> R.string.widget_worksplit_today
                    WorkSplitDisplay.WEEK -> R.string.widget_worksplit_week
                    WorkSplitDisplay.MONTH -> R.string.widget_worksplit_month
                },
            )
            var modifier = GlanceModifier
                .width(20.dp)
                .cornerRadius(10.dp)
                .padding(vertical = 2.dp)
                .semantics { contentDescription = context.getString(R.string.widget_worksplit_show, name) }
            if (selected) modifier = modifier.background(WidgetColors.primary)
            if (interactive && !selected) {
                modifier = modifier.clickable(
                    actionRunCallback<WorkSplitSetDisplayAction>(
                        actionParametersOf(WorkSplitSetDisplayAction.DISPLAY_KEY to d.key),
                    ),
                )
            }
            Text(
                text = label,
                style = TextStyle(
                    color = if (selected) WidgetColors.background else WidgetColors.secondaryText,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                ),
                maxLines = 1,
                modifier = modifier,
            )
        }
    }
}

private fun weekTitle(days: List<LocalDate>, locale: Locale): String {
    val first = days.first()
    val last = days.last()
    return if (first.month == last.month) {
        "${first.dayOfMonth}–" + last.format(DateTimeFormatter.ofPattern("d MMM", locale))
    } else {
        first.format(DateTimeFormatter.ofPattern("d MMM", locale)) + " – " +
            last.format(DateTimeFormatter.ofPattern("d MMM", locale))
    }
}

private fun formatTime(context: Context, minutes: Int): String {
    val h = minutes / 60
    val m = minutes % 60
    if (DateFormat.is24HourFormat(context)) return String.format(Locale.US, "%02d:%02d", h, m)
    val h12 = if (h % 12 == 0) 12 else h % 12
    val suffix = if (h % 24 < 12) "AM" else "PM"
    return if (m == 0) "$h12 $suffix" else String.format(Locale.US, "%d:%02d %s", h12, m, suffix)
}

// ---------------------------------------------------------------------------
// Today
// ---------------------------------------------------------------------------

private sealed class TodayItem(val id: Long) {
    class Deadline(val deadline: WsDeadline, index: Int) : TodayItem(1000L + index)
    class Session(val session: WsSession, index: Int) : TodayItem(2000L + index)
    class More(val text: String, index: Int) : TodayItem(3000L + index)
    class Empty : TodayItem(4000L)
}

@Composable
private fun TodayDisplay(snapshot: WorkSplitSnapshot, today: LocalDate, compact: Boolean) {
    val context = LocalContext.current
    val day = snapshot.day(today)
    val calendar = openAppAction(context, WorkSplitContract.calendarUri(today))
    if (day.isEmpty) {
        Column(
            modifier = GlanceModifier.fillMaxSize().clickable(calendar),
            verticalAlignment = Alignment.CenterVertically,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = context.getString(R.string.widget_worksplit_empty_today),
                style = TextStyle(color = WidgetColors.secondaryText, fontSize = 13.sp, textAlign = TextAlign.Center),
                maxLines = 2,
            )
        }
        return
    }
    val items = buildList {
        day.deadlines.forEachIndexed { i, d -> add(TodayItem.Deadline(d, i)) }
        if (day.moreDeadlines > 0) {
            add(TodayItem.More(context.getString(R.string.widget_worksplit_more_deadlines, day.moreDeadlines), 0))
        }
        day.sessions.forEachIndexed { i, s -> add(TodayItem.Session(s, i)) }
        if (day.moreSessions > 0) {
            add(TodayItem.More(context.getString(R.string.widget_worksplit_more, day.moreSessions), 1))
        }
        if (day.sessionCount == 0) add(TodayItem.Empty())
    }
    LazyColumn(modifier = GlanceModifier.fillMaxSize()) {
        items(items, itemId = { it.id }) { item ->
            when (item) {
                is TodayItem.Deadline -> DeadlineRow(item.deadline, today)
                is TodayItem.Session -> SessionRow(snapshot, item.session, compact)
                is TodayItem.More -> Text(
                    text = item.text,
                    style = TextStyle(color = WidgetColors.secondaryText, fontSize = 12.sp),
                    maxLines = 1,
                    modifier = GlanceModifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 4.dp)
                        .clickable(calendar),
                )
                is TodayItem.Empty -> Text(
                    text = context.getString(R.string.widget_worksplit_empty_today),
                    style = TextStyle(color = WidgetColors.secondaryText, fontSize = 12.sp),
                    maxLines = 1,
                    modifier = GlanceModifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 6.dp)
                        .clickable(calendar),
                )
            }
        }
    }
}

@Composable
private fun SessionRow(snapshot: WorkSplitSnapshot, session: WsSession, compact: Boolean) {
    val context = LocalContext.current
    val color = snapshot.color(session.projectId)
    val time = formatTime(context, session.startMinute) + "–" + formatTime(context, session.endMinute)
    val title = snapshot.title(session)
    val description = buildString {
        append(title.inline).append(", ").append(time)
        if (session.attended) append(", ").append(context.getString(R.string.widget_worksplit_attended))
    }
    Column(modifier = GlanceModifier.fillMaxWidth().padding(vertical = 2.dp)) {
        Row(
            modifier = GlanceModifier
                .fillMaxWidth()
                .cornerRadius(12.dp)
                .background(WidgetColors.surface)
                .padding(start = 6.dp, end = 8.dp, top = 5.dp, bottom = 5.dp)
                .clickable(openAppAction(context, WorkSplitContract.projectUri(session.projectId)))
                .semantics { contentDescription = description },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = GlanceModifier
                    .width(4.dp)
                    .height(30.dp)
                    .cornerRadius(2.dp)
                    .background(WidgetColors.fixed(color)),
            ) {}
            Spacer(GlanceModifier.width(if (compact) 6.dp else 8.dp))
            // Wide: "Project ······ 09:00–10:30" over the block's own label
            // (when it differs). Compact: the time moves to the second line,
            // so the label joins the name ("Project · label").
            Column(modifier = GlanceModifier.defaultWeight()) {
                Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        text = if (compact) title.inline else title.project,
                        style = TextStyle(color = WidgetColors.onSurface, fontSize = 13.sp, fontWeight = FontWeight.Bold),
                        maxLines = 1,
                        modifier = GlanceModifier.defaultWeight(),
                    )
                    if (!compact) {
                        Spacer(GlanceModifier.width(6.dp))
                        Text(
                            text = time,
                            style = TextStyle(color = WidgetColors.secondaryText, fontSize = 11.sp),
                            maxLines = 1,
                        )
                    }
                }
                val second = if (compact) time else title.detail
                if (second != null) {
                    Text(
                        text = second,
                        style = TextStyle(color = WidgetColors.secondaryText, fontSize = 11.sp),
                        maxLines = 1,
                    )
                }
            }
            if (session.attended) {
                Spacer(GlanceModifier.width(4.dp))
                AttendedTick(color)
            }
        }
    }
}

@Composable
private fun AttendedTick(color: Int) {
    Box(modifier = GlanceModifier.size(20.dp), contentAlignment = Alignment.Center) {
        Image(
            provider = ImageProvider(R.drawable.widget_checkbox_fill),
            contentDescription = null,
            colorFilter = ColorFilter.tint(WidgetColors.fixed(color)),
            modifier = GlanceModifier.size(20.dp),
        )
        Image(
            provider = ImageProvider(R.drawable.widget_check_mark),
            contentDescription = null,
            colorFilter = ColorFilter.tint(WidgetColors.checkMark),
            modifier = GlanceModifier.size(15.dp),
        )
    }
}

@Composable
private fun DeadlineRow(deadline: WsDeadline, today: LocalDate) {
    val context = LocalContext.current
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .padding(horizontal = 4.dp, vertical = 3.dp)
            // A deadline belongs to a goal: open its project (the calendar without one).
            .clickable(
                openAppAction(
                    context,
                    if (deadline.projectId.isNotBlank()) WorkSplitContract.projectUri(deadline.projectId)
                    else WorkSplitContract.calendarUri(today),
                ),
            )
            .semantics { contentDescription = context.getString(R.string.widget_worksplit_deadline, deadline.title) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text = "⚑", style = TextStyle(color = deadlineColor, fontSize = 13.sp, fontWeight = FontWeight.Bold))
        Spacer(GlanceModifier.width(6.dp))
        Text(
            text = deadline.title,
            style = TextStyle(
                color = if (deadline.done) WidgetColors.secondaryText else WidgetColors.onSurface,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                textDecoration = if (deadline.done) TextDecoration.LineThrough else TextDecoration.None,
            ),
            maxLines = 1,
            modifier = GlanceModifier.defaultWeight(),
        )
    }
}

// ---------------------------------------------------------------------------
// Week
// ---------------------------------------------------------------------------

private val WEEK_LABEL_HEIGHT = 28.dp
private val WEEK_FOOTER_HEIGHT = 12.dp
private val MIN_BLOCK = 3.dp
private val GUTTER_WIDTH = 26.dp

@Composable
private fun WeekDisplay(snapshot: WorkSplitSnapshot, today: LocalDate) {
    val context = LocalContext.current
    val size = LocalSize.current
    val days = WorkSplitLayout.weekDays(today)
    val wsDays = days.map { snapshot.day(it) }
    val window = WorkSplitLayout.timeWindow(wsDays)
    // Padding (20) + header + gap + day labels + footer + a safety margin for
    // launchers that report a slightly larger size than they draw.
    val timelineHeight = (size.height - 20.dp - HEADER_HEIGHT - HEADER_GAP - WEEK_LABEL_HEIGHT -
        WEEK_FOOTER_HEIGHT - 8.dp).coerceAtLeast(24.dp)
    val showGutter = size.width >= 220.dp
    // Inner width of a block: widget minus its padding and the gutter, over
    // 7 columns, minus the column (1+1) and timeline (2+2) padding.
    val outerPadding = if (size.width < 180.dp) 20.dp else 24.dp
    val blockWidth = ((size.width - outerPadding - (if (showGutter) GUTTER_WIDTH else 0.dp)).value / 7f - 6f)
        .coerceAtLeast(0f)
    val fontScale = context.resources.configuration.fontScale
    val empty = wsDays.all { it.isEmpty }
    Box(modifier = GlanceModifier.fillMaxSize()) {
        Row(modifier = GlanceModifier.fillMaxSize()) {
            if (showGutter) HourGutter(context, window, timelineHeight)
            days.forEachIndexed { i, date ->
                WeekColumn(
                    modifier = GlanceModifier.defaultWeight().fillMaxHeight(),
                    snapshot = snapshot,
                    date = date,
                    day = wsDays[i],
                    isToday = date == today,
                    window = window,
                    timelineHeight = timelineHeight,
                    blockWidth = blockWidth,
                    fontScale = fontScale,
                )
            }
        }
        if (empty) {
            Column(
                modifier = GlanceModifier.fillMaxSize(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = context.getString(R.string.widget_worksplit_empty_week),
                    style = TextStyle(color = WidgetColors.secondaryText, fontSize = 12.sp, textAlign = TextAlign.Center),
                    maxLines = 2,
                )
            }
        }
    }
}

@Composable
private fun HourGutter(context: Context, window: IntRange, timelineHeight: Dp) {
    Column(modifier = GlanceModifier.width(GUTTER_WIDTH).fillMaxHeight()) {
        Spacer(GlanceModifier.height(WEEK_LABEL_HEIGHT))
        Column(modifier = GlanceModifier.fillMaxWidth().height(timelineHeight)) {
            Text(
                text = formatTime(context, window.first),
                style = TextStyle(color = WidgetColors.secondaryText, fontSize = 8.sp),
                maxLines = 1,
            )
            Spacer(GlanceModifier.defaultWeight())
            Text(
                text = formatTime(context, window.last),
                style = TextStyle(color = WidgetColors.secondaryText, fontSize = 8.sp),
                maxLines = 1,
            )
        }
    }
}

@Composable
private fun WeekColumn(
    modifier: GlanceModifier,
    snapshot: WorkSplitSnapshot,
    date: LocalDate,
    day: WsDay,
    isToday: Boolean,
    window: IntRange,
    timelineHeight: Dp,
    blockWidth: Float,
    fontScale: Float,
) {
    val context = LocalContext.current
    val locale = Locale.getDefault()
    var columnModifier = modifier
        .padding(horizontal = 1.dp)
        .clickable(openAppAction(context, WorkSplitContract.calendarUri(date)))
    if (isToday) columnModifier = columnModifier.cornerRadius(8.dp).background(WidgetColors.surface)
    Column(modifier = columnModifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Column(
            modifier = GlanceModifier.fillMaxWidth().height(WEEK_LABEL_HEIGHT),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = date.dayOfWeek.getDisplayName(JavaTextStyle.NARROW, locale),
                style = TextStyle(color = WidgetColors.secondaryText, fontSize = 9.sp, textAlign = TextAlign.Center),
                maxLines = 1,
            )
            Text(
                text = date.dayOfMonth.toString(),
                style = TextStyle(
                    color = if (isToday) WidgetColors.primary else WidgetColors.onSurface,
                    fontSize = 12.sp,
                    fontWeight = if (isToday) FontWeight.Bold else FontWeight.Medium,
                    textAlign = TextAlign.Center,
                ),
                maxLines = 1,
            )
        }
        // The timeline: each block is a (gap, block) pair, so a day of 6
        // sessions stays under Glance's 10-children limit.
        Column(modifier = GlanceModifier.fillMaxWidth().height(timelineHeight).padding(horizontal = 2.dp)) {
            val span = (window.last - window.first).coerceAtLeast(1)
            val dpPerMinute = timelineHeight.value / span
            var bottom = 0f
            WorkSplitLayout.blocks(day.sessions, window).forEach { block ->
                val top = bottom + block.gapBefore * dpPerMinute
                val height = (block.duration * dpPerMinute).coerceAtLeast(MIN_BLOCK.value)
                val session = block.session
                val color = snapshot.color(session.projectId)
                val title = snapshot.title(session)
                // The project name when the block fits a readable line, else colour-only.
                val text = WorkSplitText.blockText(title.project, color, blockWidth, height, fontScale)
                Column(modifier = GlanceModifier.fillMaxWidth()) {
                    if (top - bottom > 0.5f) Spacer(GlanceModifier.height((top - bottom).dp))
                    Box(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .height(height.dp)
                            .cornerRadius(3.dp)
                            .background(WidgetColors.fixed(color))
                            .clickable(openAppAction(context, WorkSplitContract.projectUri(session.projectId)))
                            .semantics {
                                contentDescription = title.inline + ", " +
                                    formatTime(context, session.startMinute) + "–" +
                                    formatTime(context, session.endMinute)
                            },
                    ) {
                        if (text != null) {
                            Text(
                                text = text.text,
                                style = TextStyle(
                                    color = WidgetColors.fixed(text.color),
                                    fontSize = WorkSplitText.BLOCK_FONT_SP.sp,
                                    fontWeight = FontWeight.Medium,
                                ),
                                maxLines = 1,
                                modifier = GlanceModifier.padding(
                                    horizontal = WorkSplitText.BLOCK_PADDING_H.dp,
                                    vertical = WorkSplitText.BLOCK_PADDING_V.dp,
                                ),
                            )
                        }
                    }
                }
                bottom = top + height
            }
        }
        Row(
            modifier = GlanceModifier.fillMaxWidth().height(WEEK_FOOTER_HEIGHT),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (day.hasDeadlines) {
                Text(
                    text = "⚑",
                    style = TextStyle(color = deadlineColor, fontSize = 9.sp, fontWeight = FontWeight.Bold),
                    maxLines = 1,
                )
            }
            if (day.moreSessions > 0) {
                Text(
                    text = "+${day.moreSessions}",
                    style = TextStyle(color = WidgetColors.secondaryText, fontSize = 8.sp),
                    maxLines = 1,
                )
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Month
// ---------------------------------------------------------------------------

private const val MONTH_MAX_DOTS = 3

@Composable
private fun MonthDisplay(snapshot: WorkSplitSnapshot, today: LocalDate) {
    val context = LocalContext.current
    val locale = Locale.getDefault()
    val weeks = WorkSplitLayout.monthGrid(today)
    val narrow = LocalSize.current.width < 220.dp
    Column(modifier = GlanceModifier.fillMaxSize()) {
        Row(modifier = GlanceModifier.fillMaxWidth()) {
            weeks.first().forEach { d ->
                Text(
                    text = d.dayOfWeek.getDisplayName(JavaTextStyle.NARROW, locale),
                    style = TextStyle(color = WidgetColors.secondaryText, fontSize = 9.sp, textAlign = TextAlign.Center),
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        }
        weeks.forEach { week ->
            Row(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
                week.forEach { date ->
                    MonthCell(
                        modifier = GlanceModifier.defaultWeight().fillMaxHeight(),
                        context = context,
                        snapshot = snapshot,
                        date = date,
                        inMonth = date.month == today.month,
                        isToday = date == today,
                        maxDots = if (narrow) 2 else MONTH_MAX_DOTS,
                    )
                }
            }
        }
    }
}

@Composable
private fun MonthCell(
    modifier: GlanceModifier,
    context: Context,
    snapshot: WorkSplitSnapshot,
    date: LocalDate,
    inMonth: Boolean,
    isToday: Boolean,
    maxDots: Int,
) {
    val day = snapshot.day(date)
    Column(
        modifier = modifier.clickable(openAppAction(context, WorkSplitContract.calendarUri(date))),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            var numberModifier = GlanceModifier.padding(horizontal = 3.dp)
            if (isToday) numberModifier = numberModifier.cornerRadius(7.dp).background(WidgetColors.primary)
            Text(
                text = date.dayOfMonth.toString(),
                style = TextStyle(
                    color = when {
                        isToday -> WidgetColors.background
                        inMonth -> WidgetColors.onSurface
                        else -> WidgetColors.outline
                    },
                    fontSize = 10.sp,
                    fontWeight = if (isToday) FontWeight.Bold else FontWeight.Medium,
                    textAlign = TextAlign.Center,
                ),
                maxLines = 1,
                modifier = numberModifier,
            )
            if (day.hasDeadlines) {
                Text(
                    text = "⚑",
                    style = TextStyle(color = deadlineColor, fontSize = 8.sp, fontWeight = FontWeight.Bold),
                    maxLines = 1,
                )
            }
        }
        if (day.sessionCount > 0) {
            val shown = day.sessions.take(maxDots)
            val more = day.sessionCount - shown.size
            Row(verticalAlignment = Alignment.CenterVertically, modifier = GlanceModifier.height(8.dp)) {
                shown.forEachIndexed { i, s ->
                    if (i > 0) Spacer(GlanceModifier.width(1.dp))
                    Box(
                        modifier = GlanceModifier
                            .size(5.dp)
                            .cornerRadius(3.dp)
                            .background(WidgetColors.fixed(snapshot.color(s.projectId))),
                    ) {}
                }
                if (more > 0) {
                    Text(
                        text = "+$more",
                        style = TextStyle(color = WidgetColors.secondaryText, fontSize = 7.sp),
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Receiver
// ---------------------------------------------------------------------------

class WorkSplitWidgetReceiver : HomeWidgetGlanceWidgetReceiver<WorkSplitWidget>() {
    override val glanceAppWidget = WorkSplitWidget()

    /** Generated preview (Android 15+): register once per version (see HomeWidgetPreviews). */
    override fun previewFingerprint(context: Context): String = "work-split-v1"

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        super.onUpdate(context, appWidgetManager, appWidgetIds)
        // Midnight re-render only: the widget rolls over from the snapshot it
        // has (next week and month are in it). The Dart background refresh
        // (WidgetRefresh) does not rewrite this snapshot, so it is not armed here.
        MidnightRefresh.schedule(context, javaClass.name)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WorkSplitDisplayStore.remove(context, appWidgetIds)
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        MidnightRefresh.cancel(context, javaClass.name)
    }
}

/** Sample data for the gallery previews (never the user's). */
internal object WorkSplitSample {
    private const val BOOK = "sample-book"
    private const val GYM = "sample-gym"
    private const val COURSE = "sample-course"

    fun build(today: LocalDate): WorkSplitSnapshot {
        val projects = mapOf(
            BOOK to WsProject("Book", 0xFF7C4DFF.toInt()),
            GYM to WsProject("Gym", 0xFF2EC4B6.toInt()),
            COURSE to WsProject("Course", 0xFFFF8C42.toInt()),
        )
        val grid = WorkSplitLayout.monthGrid(today).flatten()
        val first = grid.first()
        val last = WorkSplitLayout.monthGrid(today.plusMonths(1)).last().last()
        val days = mutableMapOf<LocalDate, WsDay>()
        var d = first
        while (!d.isAfter(last)) {
            val dow = d.dayOfWeek.value // 1 = Monday
            val sessions = mutableListOf<WsSession>()
            if (dow in listOf(1, 3, 5)) sessions += session("07:00", "08:00", GYM, "Gym", d.isBefore(today) || d == today)
            if (dow <= 5) sessions += session("09:00", "11:30", BOOK, "Draft chapter", d.isBefore(today))
            if (dow == 2 || dow == 4) sessions += session("14:00", "16:00", COURSE, "Course module", d.isBefore(today))
            if (dow == 6) sessions += session("10:00", "12:00", BOOK, "Edit", false)
            val deadlines = if (d.dayOfMonth == 15) listOf(WsDeadline("g", BOOK, "Ship v1", false)) else emptyList()
            if (sessions.isNotEmpty() || deadlines.isNotEmpty()) {
                days[d] = WsDay(sessions.size, sessions, deadlines.size, deadlines)
            }
            d = d.plusDays(1)
        }
        return WorkSplitSnapshot(WorkSplitContract.STATE_OK, first, last, projects, days)
    }

    private fun session(start: String, end: String, project: String, label: String, attended: Boolean) =
        WsSession(
            start, end,
            WorkSplitLayout.minutes(start)!!, WorkSplitLayout.minutes(end)!!,
            project, label, attended,
        )
}
