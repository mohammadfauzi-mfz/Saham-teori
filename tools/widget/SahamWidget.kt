package mfz.sahamteori.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/** Widget 4x1 minimalis: kode, harga, perubahan, dan status SMC. Datanya ditulis oleh aplikasi (Dart). */
class SahamWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val pkg = context.packageName
        fun id(n: String) = context.resources.getIdentifier(n, "id", pkg)
        fun col(s: String?, d: Int): Int = try { Color.parseColor(s) } catch (e: Exception) { d }
        val layout = context.resources.getIdentifier("saham_widget", "layout", pkg)
        for (wid in appWidgetIds) {
            val v = RemoteViews(pkg, layout)
            v.setTextViewText(id("wg_code"), widgetData.getString("wg_code", "Saham Teori"))
            v.setTextViewText(id("wg_sub"), widgetData.getString("wg_sub", "Buka aplikasi dulu"))
            v.setTextViewText(id("wg_price"), widgetData.getString("wg_price", "--"))
            v.setTextViewText(id("wg_chg"), widgetData.getString("wg_chg", ""))
            v.setTextColor(id("wg_chg"), col(widgetData.getString("wg_chg_col", null), Color.GRAY))
            v.setTextViewText(id("wg_status"), widgetData.getString("wg_status", ""))
            v.setTextColor(id("wg_status"), col(widgetData.getString("wg_status_col", null), Color.WHITE))
            val intent = context.packageManager.getLaunchIntentForPackage(pkg)
            if (intent != null) {
                val pi = PendingIntent.getActivity(
                    context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                v.setOnClickPendingIntent(id("wg_root"), pi)
            }
            appWidgetManager.updateAppWidget(wid, v)
        }
    }
}
