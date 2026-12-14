package com.music.kuro

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import android.widget.RemoteViews

// The home-screen widget: the song that plays and previous / play / next.
//
// The app sends the song and the play state through the "widget" channel (see
// MainActivity); they are kept here so the widget can draw itself again after a
// restart. The buttons are media-button presses sent to the media session's
// receiver, so they work with the app closed. Tapping the rest opens the app.
class KuroWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) manager.updateAppWidget(id, views(context))
    }

    companion object {
        private const val PREFS = "kuro_widget"
        private const val RECEIVER = "androidx.media.session.MediaButtonReceiver"

        /** Keeps what the widget shows and draws every placed widget again. */
        fun update(context: Context, title: String, artist: String, playing: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("title", title)
                .putString("artist", artist)
                .putBoolean("playing", playing)
                .apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, KuroWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val views = views(context)
            for (id in ids) manager.updateAppWidget(id, views)
        }

        private fun views(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = prefs.getString("title", "") ?: ""
            val artist = prefs.getString("artist", "") ?: ""
            val playing = prefs.getBoolean("playing", false)
            val views = RemoteViews(context.packageName, R.layout.kuro_widget)
            val hasSong = title.isNotEmpty()
            views.setTextViewText(
                R.id.kuro_widget_title,
                if (hasSong) title else context.getString(R.string.kuro_widget_idle_title),
            )
            views.setTextViewText(
                R.id.kuro_widget_artist,
                if (hasSong) artist else context.getString(R.string.kuro_widget_idle_artist),
            )
            views.setImageViewResource(
                R.id.kuro_widget_play,
                if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            views.setContentDescription(
                R.id.kuro_widget_play,
                context.getString(if (playing) R.string.kuro_widget_pause else R.string.kuro_widget_play),
            )
            views.setOnClickPendingIntent(R.id.kuro_widget_previous, key(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
            views.setOnClickPendingIntent(R.id.kuro_widget_play, key(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
            views.setOnClickPendingIntent(R.id.kuro_widget_next, key(context, KeyEvent.KEYCODE_MEDIA_NEXT))
            views.setOnClickPendingIntent(R.id.kuro_widget_root, open(context))
            views.setOnClickPendingIntent(R.id.kuro_widget_icon, open(context))
            return views
        }

        /** A media-button press for the media session's receiver. */
        private fun key(context: Context, code: Int): PendingIntent {
            val intent = Intent(Intent.ACTION_MEDIA_BUTTON)
                .setComponent(ComponentName(context.packageName, RECEIVER))
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, code))
            return PendingIntent.getBroadcast(
                context,
                code,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun open(context: Context): PendingIntent {
            val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent()
            return PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
