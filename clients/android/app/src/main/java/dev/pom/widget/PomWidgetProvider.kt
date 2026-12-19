package dev.pom.widget

import android.app.PendingIntent
import android.appwidget.*
import android.content.*
import android.widget.RemoteViews
import dev.pom.MainActivity
import dev.pom.R

class PomWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.pom_widget)
        val text = context.getSharedPreferences("widget", 0).getString("status", null)
        views.setTextViewText(R.id.summary, text ?: context.getString(R.string.open))
        views.setOnClickPendingIntent(R.id.summary, PendingIntent.getActivity(context, 0,
            Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
        manager.updateAppWidget(ids, views)
    }

    companion object {
        fun publish(context: Context, text: String?) {
            context.getSharedPreferences("widget", 0).edit().putString("status", text).apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PomWidgetProvider::class.java))
            if (ids.isNotEmpty()) PomWidgetProvider().onUpdate(context, manager, ids)
        }
    }
}
