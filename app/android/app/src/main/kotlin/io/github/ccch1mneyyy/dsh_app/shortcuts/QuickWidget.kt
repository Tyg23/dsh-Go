package io.github.ccch1mneyyy.dsh_app.shortcuts

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews
import io.github.ccch1mneyyy.dsh_app.R

class QuickWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        fun page(id: String) = Intent(Intent.ACTION_VIEW, Uri.parse("dshgo://open/$id")).setPackage(context.packageName)
        val views = RemoteViews(context.packageName, R.layout.quick_widget)
        for ((button, intent) in listOf(
            R.id.quick_companion to page("companion"),
            R.id.quick_hive to page("quick-hive"),
            R.id.quick_new to EntryActivity.newChat(context),
            R.id.quick_settings to page("quick-settings"),
        )) {
            views.setOnClickPendingIntent(button, PendingIntent.getActivity(
                context, button, intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ))
        }
        manager.updateAppWidget(ids, views)
    }
}
