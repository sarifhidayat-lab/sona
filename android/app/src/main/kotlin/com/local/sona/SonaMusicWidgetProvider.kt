package com.local.sona

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.widget.RemoteViews
import java.io.File

class SonaMusicWidgetProvider : AppWidgetProvider() {
    companion object {
        const val PREFS_NAME = "sona_home_widget"
        const val EXTRA_WIDGET_ACTION = "com.local.sona.WIDGET_ACTION"

        fun requestUpdate(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, SonaMusicWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            val intent = Intent(context, SonaMusicWidgetProvider::class.java).apply {
                action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            }
            context.sendBroadcast(intent)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val widgetData = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val title = widgetData.getString("title", "Sona") ?: "Sona"
        val artist = widgetData.getString("artist", "Tap to play") ?: "Tap to play"
        val isPlaying = widgetData.getBoolean("isPlaying", false)
        val artworkPath = widgetData.getString("artworkPath", "") ?: ""

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.sona_widget).apply {
                setTextViewText(R.id.widget_title, title)
                setTextViewText(R.id.widget_artist, artist)
                setImageViewResource(
                    R.id.widget_play_pause,
                    if (isPlaying) android.R.drawable.ic_media_pause
                    else android.R.drawable.ic_media_play
                )

                if (artworkPath.isNotEmpty()) {
                    val file = File(artworkPath)
                    if (file.exists()) {
                        val bitmap = BitmapFactory.decodeFile(file.absolutePath)
                        if (bitmap != null) {
                            setImageViewBitmap(R.id.widget_artwork, bitmap)
                        }
                    }
                }

                setOnClickPendingIntent(
                    R.id.widget_root,
                    buildActionIntent(context, requestCode = 0, action = null)
                )
                setOnClickPendingIntent(
                    R.id.widget_prev,
                    buildActionIntent(context, requestCode = 1, action = "previous")
                )
                setOnClickPendingIntent(
                    R.id.widget_play_pause,
                    buildActionIntent(context, requestCode = 2, action = "play_pause")
                )
                setOnClickPendingIntent(
                    R.id.widget_next,
                    buildActionIntent(context, requestCode = 3, action = "next")
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun buildActionIntent(
        context: Context,
        requestCode: Int,
        action: String?
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (action != null) {
                data = Uri.parse("sona://$action")
                putExtra(EXTRA_WIDGET_ACTION, action)
            }
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
