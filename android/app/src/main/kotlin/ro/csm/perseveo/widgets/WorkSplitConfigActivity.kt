package ro.csm.perseveo.widgets

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.view.View
import androidx.glance.appwidget.GlanceAppWidgetManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import ro.csm.perseveo.R

/**
 * The Work split display (Today / Week / Month) of each widget, keyed by
 * `appWidgetId`. Its own SharedPreferences file: native code never writes
 * `HomeWidgetPreferences` (the app's snapshots live there).
 */
object WorkSplitDisplayStore {
    private const val PREFS = "WorkSplitWidget"
    private fun key(appWidgetId: Int) = "display_$appWidgetId"

    fun get(context: Context, appWidgetId: Int): WorkSplitDisplay =
        WorkSplitDisplay.fromKey(
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(key(appWidgetId), null),
        )

    fun set(context: Context, appWidgetId: Int, display: WorkSplitDisplay) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(key(appWidgetId), display.key).apply()
    }

    fun remove(context: Context, appWidgetIds: IntArray) {
        val editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        appWidgetIds.forEach { editor.remove(key(it)) }
        editor.apply()
    }
}

/**
 * Configuration screen of the Work split widget: shown when the widget is
 * placed, and again from the launcher's "Reconfigure" on Android 12+
 * (`widgetFeatures="reconfigurable"`). One tap picks the display and closes.
 */
class WorkSplitConfigActivity : Activity() {
    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Backing out cancels the placement (the launcher removes the widget).
        setResult(RESULT_CANCELED)
        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        setContentView(R.layout.activity_work_split_config)
        val current = WorkSplitDisplayStore.get(this, appWidgetId)
        bind(R.id.work_split_option_today, R.id.work_split_check_today, WorkSplitDisplay.TODAY, current)
        bind(R.id.work_split_option_week, R.id.work_split_check_week, WorkSplitDisplay.WEEK, current)
        bind(R.id.work_split_option_month, R.id.work_split_check_month, WorkSplitDisplay.MONTH, current)
    }

    private fun bind(optionId: Int, checkId: Int, display: WorkSplitDisplay, current: WorkSplitDisplay) {
        findViewById<View>(checkId).visibility = if (display == current) View.VISIBLE else View.INVISIBLE
        findViewById<View>(optionId).setOnClickListener { choose(display) }
    }

    private fun choose(display: WorkSplitDisplay) {
        val app = applicationContext
        val id = appWidgetId
        WorkSplitDisplayStore.set(app, id, display)
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
        // Draw it now: the system does not always send onUpdate after a configuration.
        CoroutineScope(SupervisorJob() + Dispatchers.Default).launch {
            try {
                WorkSplitWidget().update(app, GlanceAppWidgetManager(app).getGlanceIdBy(id))
            } catch (e: Exception) {
                Log.w("HabitQuestWidgets", "Could not update the Work split widget", e)
            }
        }
        MidnightRefresh.schedule(app, WorkSplitWidgetReceiver::class.java.name)
        finish()
    }
}
