package ro.csm.perseveo.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import ro.csm.perseveo.R
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * "Daily quote": RETIRED. Quotes are no longer part of Perseveo's first-run
 * path, so the widget is hidden from the picker (`hide_from_picker` in
 * `daily_quote_widget_info.xml`). It stays registered so a widget already on a
 * home screen keeps rendering: a static card that says it is retired and opens
 * the app (`perseveo://open`, the Today tab) when tapped. It reads no snapshot
 * data and schedules no refresh.
 */
class DailyQuoteWidget : GlanceAppWidget() {

    override val stateDefinition = HomeWidgetGlanceStateDefinition()

    override val sizeMode = SizeMode.Responsive(setOf(SMALL, WIDE, LARGE))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent { RetiredQuoteContent() }
    }

    override suspend fun providePreview(context: Context, widgetCategory: Int) {
        provideContent { RetiredQuoteContent() }
    }

    companion object {
        val SMALL = DpSize(110.dp, 110.dp)
        val WIDE = DpSize(250.dp, 110.dp)
        val LARGE = DpSize(250.dp, 200.dp)
    }
}

@Composable
private fun RetiredQuoteContent() {
    val context = LocalContext.current
    val size = LocalSize.current
    val small = size.width < DailyQuoteWidget.WIDE.width
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .appWidgetBackground()
            .cornerRadius(20.dp)
            .background(WidgetColors.background)
            .padding(horizontal = 14.dp, vertical = 12.dp)
            .clickable(openAppAction(context, WidgetContract.OPEN_URI)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = context.getString(R.string.widget_quote_title),
            style = TextStyle(
                color = WidgetColors.primary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold,
            ),
            maxLines = 1,
        )
        Spacer(GlanceModifier.height(6.dp))
        Text(
            text = context.getString(R.string.widget_quote_retired),
            style = TextStyle(color = WidgetColors.secondaryText, fontSize = 13.sp),
            maxLines = if (small) 4 else 3,
            modifier = GlanceModifier.fillMaxWidth(),
        )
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
}

class DailyQuoteWidgetReceiver : HomeWidgetGlanceWidgetReceiver<DailyQuoteWidget>() {
    override val glanceAppWidget = DailyQuoteWidget()

    override fun previewFingerprint(context: Context): String = "daily-quote-retired-v2"

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        super.onUpdate(context, appWidgetManager, appWidgetIds)
        // Retired: static content, nothing to refresh. Cancel what an older
        // version of the app armed for this widget.
        MidnightRefresh.cancel(context, javaClass.name)
        WidgetRefresh.cancelIfNoWidgets(context)
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        MidnightRefresh.cancel(context, javaClass.name)
        WidgetRefresh.cancelIfNoWidgets(context)
    }
}
