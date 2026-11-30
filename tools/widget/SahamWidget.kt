package mfz.sahamteori.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews

/**
 * Widget 4x1 minimalis, TANPA plugin tambahan. Aplikasi (Dart) menulis data ke SharedPreferences Flutter
 * ("FlutterSharedPreferences", kunci berawalan "flutter."), widget membaca file yang sama dan menggambar ulang
 * tiap ±1 menit (hanya saat HP aktif) lewat alarm tidak-presisi miliknya sendiri. Semua dibungkus try/catch agar tak pernah menjatuhkan proses.
 */
class SahamWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        try {
            for (id in ids) manager.updateAppWidget(id, build(context))
            schedule(context) // alarm hilang setelah update aplikasi/reboot; jadwalkan ulang (idempoten)
        } catch (e: Exception) {
        }
    }

    override fun onEnabled(context: Context) {
        try {
            schedule(context)
        } catch (e: Exception) {
        }
    }

    override fun onDisabled(context: Context) {
        try {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.cancel(refreshIntent(context))
        } catch (e: Exception) {
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_REFRESH) {
            try {
                val mgr = AppWidgetManager.getInstance(context)
                val ids = mgr.getAppWidgetIds(ComponentName(context, SahamWidget::class.java))
                onUpdate(context, mgr, ids)
            } catch (e: Exception) {
            }
        } else {
            super.onReceive(context, intent)
        }
    }

    companion object {
        const val ACTION_REFRESH = "mfz.sahamteori.widget.REFRESH"

        private fun refreshIntent(context: Context): PendingIntent {
            val i = Intent(context, SahamWidget::class.java).setAction(ACTION_REFRESH)
            return PendingIntent.getBroadcast(
                context, 77, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        fun schedule(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val every = 60 * 1000L
            am.setInexactRepeating(
                AlarmManager.ELAPSED_REALTIME,
                SystemClock.elapsedRealtime() + every,
                every,
                refreshIntent(context)
            )
        }

        fun build(context: Context): RemoteViews {
            val pkg = context.packageName
            val res = context.resources
            fun id(n: String) = res.getIdentifier(n, "id", pkg)
            val sp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            fun str(k: String, d: String): String = try { sp.getString("flutter.$k", d) ?: d } catch (e: Exception) { d }
            fun col(k: String, d: Int): Int = try { Color.parseColor(str(k, "")) } catch (e: Exception) { d }
            val v = RemoteViews(pkg, res.getIdentifier("saham_widget", "layout", pkg))
            val opts = str("wg_opts", "code,sub,price,chg,status,score,reco").split(",")
            fun on(k: String) = opts.contains(k)
            fun vis(n: String, show: Boolean) = v.setViewVisibility(id(n), if (show) View.VISIBLE else View.GONE)
            v.setTextViewText(id("wg_code"), str("wg_code", "Saham Teori"))
            v.setTextViewText(id("wg_sub"), str("wg_sub", "Buka aplikasi dulu"))
            v.setTextViewText(id("wg_price"), str("wg_price", "--"))
            v.setTextViewText(id("wg_chg"), str("wg_chg", ""))
            v.setTextColor(id("wg_chg"), col("wg_chg_col", Color.GRAY))
            val st = str("wg_st", "")
            val sc = str("wg_sc", "")
            val statusTxt = if (st.isEmpty()) str("wg_status", "") else st + (if (on("score") && sc.isNotEmpty()) "\nSkor " + sc else "")
            v.setTextViewText(id("wg_status"), statusTxt)
            v.setTextViewText(id("wg_setup"), str("wg_setup", ""))
            v.setTextViewText(id("wg_reco"), str("wg_reco", ""))
            vis("wg_reco", on("reco") && str("wg_reco", "").isNotEmpty())
            v.setTextViewText(id("wg_zone"), str("wg_zone", ""))
            vis("wg_zone", on("zone") && str("wg_zone", "").isNotEmpty())
            vis("wg_code", on("code"))
            vis("wg_sub", on("sub"))
            vis("wg_setup", on("setup") && str("wg_setup", "").isNotEmpty())
            vis("wg_price", on("price"))
            vis("wg_chg", on("chg"))
            vis("wg_right", on("price") || on("chg"))
            vis("wg_status", on("status") && statusTxt.isNotEmpty())
            v.setTextColor(id("wg_status"), col("wg_status_col", Color.WHITE))
            val intent = context.packageManager.getLaunchIntentForPackage(pkg)
            if (intent != null) {
                val pi = PendingIntent.getActivity(
                    context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                v.setOnClickPendingIntent(id("wg_root"), pi)
            }
            return v
        }
    }
}
