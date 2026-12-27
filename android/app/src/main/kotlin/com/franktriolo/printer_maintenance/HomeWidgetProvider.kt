package com.franktriolo.printer_maintenance

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The PrintTender home-screen widget.
 *
 * Flutter keeps the SQLite database, so it computes the small snapshot this
 * widget needs (counts, the top few attention items, and when it was written)
 * and writes it to SharedPreferences through MainActivity. The widget itself
 * reads only that snapshot, which means it renders instantly even when the app
 * process is not running. [updatePeriodMillis] makes Android re-draw it
 * periodically so the "updated ago" label stays honest, and tapping anywhere
 * opens the app, whose dashboard rewrites the snapshot.
 */
class HomeWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (widgetId in appWidgetIds) {
            render(context, appWidgetManager, widgetId)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle,
    ) {
        // Resized (compact <-> tall): redraw with the layout that fits.
        render(context, appWidgetManager, appWidgetId)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_CONFIGURATION_CHANGED) {
            // Light/dark appearance changed; re-inflate with the night colours.
            updateAll(context)
            return
        }
        super.onReceive(context, intent)
    }

    companion object {
        private const val TAG = "HomeWidgetProvider"
        const val PREFS_NAME = "printtender_widget"
        const val KEY_SNAPSHOT = "snapshot"

        /** Below this height (dp) the widget shows the compact layout. */
        private const val COMPACT_MAX_HEIGHT_DP = 150

        /** Height of the fixed part of the tall layout, in dp. */
        private const val TALL_BASE_HEIGHT_DP = 133
        private const val ROW_HEIGHT_DP = 32
        private const val MAX_ROWS = 4

        /** Redraws every placed widget from the stored snapshot. */
        fun updateAll(context: Context) {
            val appContext = context.applicationContext
            val manager = AppWidgetManager.getInstance(appContext)
            val component = ComponentName(appContext, HomeWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) render(appContext, manager, id)
        }

        private data class WidgetItem(
            val title: String,
            val subtitle: String,
            val level: String,
        )

        private data class Snapshot(
            val updatedAt: Long,
            val overdue: Int,
            val dueSoon: Int,
            val hasSchedule: Boolean,
            val items: List<WidgetItem>,
        ) {
            val total: Int get() = overdue + dueSoon
        }

        private fun render(
            context: Context,
            manager: AppWidgetManager,
            widgetId: Int,
        ) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val snapshot = parseSnapshot(prefs.getString(KEY_SNAPSHOT, null))
                val options = manager.getAppWidgetOptions(widgetId)
                val minHeight = options.getInt(
                    AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
                    0,
                )
                val maxHeight = options.getInt(
                    AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
                    0,
                )
                // The options carry the short (landscape) and tall (portrait)
                // heights; use the one for the orientation on screen now.
                val heightDp =
                    if (context.resources.configuration.orientation ==
                        Configuration.ORIENTATION_LANDSCAPE
                    ) {
                        if (minHeight > 0) minHeight else maxHeight
                    } else {
                        if (maxHeight > 0) maxHeight else minHeight
                    }
                val views = if (heightDp in 1 until COMPACT_MAX_HEIGHT_DP) {
                    buildCompact(context, snapshot)
                } else {
                    buildTall(context, snapshot, heightDp)
                }
                manager.updateAppWidget(widgetId, views)
            } catch (error: Exception) {
                Log.w(TAG, "Could not render widget $widgetId", error)
            }
        }

        private fun parseSnapshot(raw: String?): Snapshot? {
            if (raw.isNullOrBlank()) return null
            return try {
                val json = JSONObject(raw)
                val array = json.optJSONArray("items") ?: JSONArray()
                val items = ArrayList<WidgetItem>()
                for (i in 0 until array.length()) {
                    val item = array.optJSONObject(i) ?: continue
                    items.add(
                        WidgetItem(
                            title = item.optString("title"),
                            subtitle = item.optString("subtitle"),
                            level = item.optString("level"),
                        ),
                    )
                }
                Snapshot(
                    updatedAt = json.optLong("updatedAt", 0L),
                    overdue = json.optInt("overdue", 0),
                    dueSoon = json.optInt("dueSoon", 0),
                    hasSchedule = json.optBoolean("hasSchedule", false),
                    items = items,
                )
            } catch (error: Exception) {
                Log.w(TAG, "Ignoring malformed widget snapshot", error)
                null
            }
        }

        private fun bindClick(context: Context, views: RemoteViews) {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
        }

        private fun buildCompact(context: Context, snapshot: Snapshot?): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_compact)
            bindClick(context, views)
            if (snapshot == null) {
                views.setTextViewText(R.id.widget_overdue_count, "–")
                views.setTextViewText(R.id.widget_due_soon_count, "–")
                views.setTextViewText(R.id.widget_updated, "")
                views.setTextViewText(
                    R.id.widget_compact_note,
                    "Open PrintTender to set up",
                )
                return views
            }

            views.setTextViewText(R.id.widget_overdue_count, snapshot.overdue.toString())
            views.setTextViewText(R.id.widget_due_soon_count, snapshot.dueSoon.toString())
            views.setTextViewText(
                R.id.widget_updated,
                shortUpdated(snapshot.updatedAt, System.currentTimeMillis()),
            )
            val note = when {
                snapshot.items.isNotEmpty() -> {
                    val top = snapshot.items[0]
                    if (top.subtitle.isBlank()) top.title else "${top.title} · ${top.subtitle}"
                }
                snapshot.hasSchedule -> "All caught up"
                else -> "No maintenance scheduled yet"
            }
            views.setTextViewText(R.id.widget_compact_note, note)
            return views
        }

        private fun buildTall(
            context: Context,
            snapshot: Snapshot?,
            heightDp: Int,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_tall)
            bindClick(context, views)

            if (snapshot == null) {
                views.setTextViewText(R.id.widget_overdue_count, "–")
                views.setTextViewText(R.id.widget_due_soon_count, "–")
                views.removeAllViews(R.id.widget_items)
                views.setViewVisibility(R.id.widget_empty, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_empty,
                    "Open PrintTender to set up the widget.",
                )
                views.setTextViewText(R.id.widget_footer, "Tap to open PrintTender")
                return views
            }

            views.setTextViewText(R.id.widget_overdue_count, snapshot.overdue.toString())
            views.setTextViewText(R.id.widget_due_soon_count, snapshot.dueSoon.toString())
            views.removeAllViews(R.id.widget_items)

            if (snapshot.items.isEmpty()) {
                views.setViewVisibility(R.id.widget_empty, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_empty,
                    if (snapshot.hasSchedule) {
                        "All caught up — nothing needs attention."
                    } else {
                        "No maintenance scheduled yet. Open PrintTender to add printers and tasks."
                    },
                )
                views.setTextViewText(
                    R.id.widget_footer,
                    "${updatedLabel(snapshot.updatedAt, System.currentTimeMillis())} · Tap to open",
                )
                return views
            }

            views.setViewVisibility(R.id.widget_empty, View.GONE)
            val maxRows = if (heightDp <= 0) {
                1
            } else {
                ((heightDp - TALL_BASE_HEIGHT_DP) / ROW_HEIGHT_DP)
                    .coerceIn(1, MAX_ROWS)
            }
            val shown = minOf(snapshot.items.size, maxRows)
            for (i in 0 until shown) {
                val item = snapshot.items[i]
                val row = RemoteViews(context.packageName, R.layout.widget_row)
                row.setTextViewText(R.id.widget_row_title, item.title)
                row.setTextViewText(R.id.widget_row_subtitle, item.subtitle)
                val barColor = if (item.level == "overdue") {
                    context.getColor(R.color.widget_overdue)
                } else {
                    context.getColor(R.color.widget_due_soon)
                }
                row.setInt(R.id.widget_row_bar, "setBackgroundColor", barColor)
                views.addView(R.id.widget_items, row)
            }

            val remaining = (snapshot.total - shown).coerceAtLeast(0)
            val updated = updatedLabel(snapshot.updatedAt, System.currentTimeMillis())
            views.setTextViewText(
                R.id.widget_footer,
                if (remaining > 0) "$remaining more · $updated" else "$updated · Tap to open",
            )
            return views
        }

        private fun shortUpdated(updatedAt: Long, now: Long): String {
            if (updatedAt <= 0L) return ""
            val minutes = ((now - updatedAt).coerceAtLeast(0L)) / 60_000L
            return when {
                minutes < 1 -> "just now"
                minutes < 60 -> "${minutes}m ago"
                minutes < 24 * 60 -> "${minutes / 60}h ago"
                else -> SimpleDateFormat("MMM d", Locale.getDefault()).format(Date(updatedAt))
            }
        }

        private fun updatedLabel(updatedAt: Long, now: Long): String {
            if (updatedAt <= 0L) return "Not synced yet"
            val minutes = ((now - updatedAt).coerceAtLeast(0L)) / 60_000L
            return when {
                minutes < 1 -> "Updated just now"
                minutes == 1L -> "Updated 1 min ago"
                minutes < 60 -> "Updated $minutes min ago"
                minutes < 24 * 60 -> {
                    val hours = minutes / 60
                    if (hours == 1L) "Updated 1 h ago" else "Updated $hours h ago"
                }
                minutes < 48 * 60 -> "Updated yesterday"
                else -> "Updated " +
                    SimpleDateFormat("MMM d", Locale.getDefault()).format(Date(updatedAt))
            }
        }
    }
}
