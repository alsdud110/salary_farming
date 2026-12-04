package com.salaryfarming.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import java.text.NumberFormat

/**
 * 홈 화면 위젯 "오늘의 총 수확"(iOS SalaryWidget.swift 와 같은 계산·문구).
 * 금액·막대는 1분마다 다시 그리고, 퇴근까지 남은 시간은 Chronometer 가 1초마다 줄어든다.
 * 앱이 넘긴 하루별 데이터만으로 계산하므로 앱을 열지 않아도 이어서 오른다.
 */
class HarvestWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_TICK -> render(context)
            ACTION_REFRESH -> render(context, exact = true)
        }
    }

    override fun onDisabled(context: Context) {
        alarms(context).cancel(tickIntent(context))
    }

    private class Day(val day: Long, val start: Long, val end: Long, val pay: Double, val bonus: Double) {
        val isWorkday get() = pay > 0 && end > start
        fun ratio(now: Long) = if (!isWorkday) 0.0 else ((now - start).toDouble() / (end - start)).coerceIn(0.0, 1.0)
        fun total(now: Long) = pay * ratio(now) + bonus
    }

    companion object {
        private const val PREFS = "salary_widget"
        private const val ACTION_TICK = "com.salaryfarming.app.WIDGET_TICK"
        private const val ACTION_REFRESH = "com.salaryfarming.app.WIDGET_REFRESH"

        fun save(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("days", json).apply()
            render(context, exact = true)
        }

        private fun load(context: Context): List<Day>? {
            val json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("days", null) ?: return null
            return try {
                val a = JSONArray(json)
                (0 until a.length()).map {
                    val o = a.getJSONObject(it)
                    Day(o.getLong("day"), o.getLong("start"), o.getLong("end"), o.getDouble("pay"), o.getDouble("bonus"))
                }
            } catch (e: Exception) {
                null
            }
        }

        private const val MAX_COINS = 10

        /** 닢마다 좌우로 어긋나는 정도(동전 폭 대비). 반듯하지 않게 대충 쌓인 느낌. iOS 와 같은 값. */
        private val JITTER = floatArrayOf(0f, 0.09f, -0.06f, 0.12f, -0.1f, 0.04f, -0.13f, 0.08f, -0.03f, 0.11f)

        /** 쌓인 동전 수(0~10). 근무를 시작했으면 적어도 1닢. iOS CoinStack 과 같다. */
        private fun coins(ratio: Double) =
            if (ratio <= 0) 0 else maxOf(1, Math.ceil(ratio * MAX_COINS).toInt())

        /** 동전 탑 그림(iOS CoinStack 과 같은 모양). RemoteViews 는 도형을 그릴 수 없어 비트맵으로 만든다. */
        private fun coinStack(context: Context, count: Int): Bitmap {
            val d = context.resources.displayMetrics.density
            val size = 52 * d // 동전 폭
            val h = size * 0.36f
            val t = size * 0.14f
            val w = (size * 1.6f).toInt()
            val height = (size * 0.42f + size * 0.1f + MAX_COINS * t + size * 0.4f).toInt()
            val bmp = Bitmap.createBitmap(w, height, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            val cx = w / 2f
            // 바닥 그림자
            p.shader = RadialGradient(cx, height - size * 0.21f, size * 0.85f, 0x38000000, 0x00000000, Shader.TileMode.CLAMP)
            c.save()
            c.scale(1f, 0.25f, cx, height - size * 0.21f)
            c.drawCircle(cx, height - size * 0.21f, size * 0.85f, p)
            c.restore()
            val edge = 0xB37E5612.toInt()
            val shine = 0xCCFFF0B8.toInt()
            val sideColors = intArrayOf(0xFFA87720.toInt(), 0xFFE9BE55.toInt(), 0xFFF6D37A.toInt(), 0xFFC8952E.toInt(), 0xFF946715.toInt())
            val topColors = intArrayOf(0xFFFBE08E.toInt(), 0xFFEDBF4F.toInt(), 0xFFD9A23A.toInt())
            // 동전이 없으면(출근 전·쉬는 날) 흐린 한 닢으로 빈 자리를 보여 준다.
            if (count == 0) c.saveLayerAlpha(0f, 0f, w.toFloat(), height.toFloat(), 64)
            for (i in 0 until maxOf(count, 1)) {
                // 아래 동전부터: 옆면(금속 그라데이션) → 아래 테두리 → 윗면 → 윗면 안쪽 테두리
                val top = height - size * 0.1f - i * t - (h + t)
                val x = cx + JITTER[i] * size
                val l = x - size / 2
                val r = x + size / 2
                p.style = Paint.Style.FILL
                p.shader = LinearGradient(l, 0f, r, 0f, sideColors, null, Shader.TileMode.CLAMP)
                c.drawOval(RectF(l, top + t, r, top + t + h), p)
                c.drawRect(RectF(l, top + h / 2, r, top + h / 2 + t), p)
                p.shader = null
                // 아래 테두리. 위 동전이 윗부분을 덮어 닢 사이 경계만 남는다.
                p.style = Paint.Style.STROKE
                p.strokeWidth = 0.8f * d
                p.color = edge
                c.drawOval(RectF(l, top + t, r, top + t + h), p)
                p.style = Paint.Style.FILL
                p.shader = LinearGradient(l, top, r, top + h, topColors, null, Shader.TileMode.CLAMP)
                c.drawOval(RectF(l, top, r, top + h), p)
                p.shader = null
                p.style = Paint.Style.STROKE
                p.color = shine
                c.drawOval(RectF(x - size * 0.37f, top + h * 0.18f, x + size * 0.37f, top + h * 0.82f), p)
                if (i == maxOf(count, 1) - 1) {
                    p.style = Paint.Style.FILL
                    p.color = 0xFFB07D22.toInt()
                    p.textAlign = Paint.Align.CENTER
                    p.textSize = h * 0.55f
                    p.typeface = Typeface.DEFAULT_BOLD
                    c.drawText("₩", x, top + h / 2 - (p.descent() + p.ascent()) / 2, p)
                }
            }
            if (count == 0) c.restore()
            return bmp
        }

        private fun alarms(context: Context) = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        private fun broadcast(context: Context, action: String, code: Int) = PendingIntent.getBroadcast(
            context, code,
            Intent(context, HarvestWidget::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        private fun tickIntent(context: Context) = broadcast(context, ACTION_TICK, 1)

        /** [exact] 면 지금 이 순간 금액(새로고침), 아니면 iOS 위젯처럼 이번 분 정각 기준 금액. */
        fun render(context: Context, exact: Boolean = false) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, HarvestWidget::class.java))
            if (ids.isEmpty()) return
            val nowMs = System.currentTimeMillis()
            val now = nowMs / 1000
            val today = load(context)?.firstOrNull { it.day <= now && now < it.day + 86400 }
            val working = today?.takeIf { it.isWorkday && it.start <= now && now < it.end }

            val v = RemoteViews(context.packageName, R.layout.harvest_widget)
            // 새로고침으로 정각보다 늦은 시각 금액을 보여 줬으면, 그 분 안에서는 그보다 작아지지 않게 한다.
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (exact) prefs.edit().putLong("exactAt", now).apply()
            val at = if (exact) now else maxOf(now / 60 * 60, prefs.getLong("exactAt", 0).takeIf { it <= now } ?: 0)
            val total = today?.total(at) ?: 0.0
            // 금액이 바뀌면 숨어 있던 칸에 새 금액을 넣고 넘겨, 아래에서 굴러 올라오게 한다.
            val text = NumberFormat.getIntegerInstance().format(total.toLong()) + "원"
            val amountIds = intArrayOf(R.id.amount0, R.id.amount1)
            var shown = prefs.getInt("shown", 0)
            if (text != prefs.getString("shownText", null)) {
                shown = 1 - shown
                prefs.edit().putInt("shown", shown).putString("shownText", text).apply()
            }
            v.setTextViewText(amountIds[shown], text)
            v.setDisplayedChild(R.id.amount_flipper, shown)
            val ratio = today?.ratio(now) ?: 0.0
            v.setProgressBar(R.id.bar, 1000, (ratio * 1000).toInt(), false)
            v.setImageViewBitmap(R.id.coins, coinStack(context, coins(ratio)))
            if (working != null) {
                // 퇴근까지 남은 시간을 시스템이 1초마다 센다.
                val left = (working.end * 1000 - nowMs)
                v.setChronometer(R.id.countdown, SystemClock.elapsedRealtime() + left, "퇴근까지 %s 남음", true)
                v.setChronometerCountDown(R.id.countdown, true)
                v.setViewVisibility(R.id.countdown, View.VISIBLE)
                v.setViewVisibility(R.id.status, View.GONE)
            } else {
                v.setChronometer(R.id.countdown, SystemClock.elapsedRealtime(), null, false)
                v.setViewVisibility(R.id.countdown, View.GONE)
                v.setViewVisibility(R.id.status, View.VISIBLE)
                v.setTextViewText(
                    R.id.status,
                    when {
                        today == null -> "앱을 열면 다시 계산해요"
                        !today.isWorkday -> "오늘은 쉬는 날이에요!"
                        now < today.start -> "아직 출근 전, 커피 한 잔 어때요?"
                        else -> "오늘 하루도 고생하셨어요!"
                    },
                )
            }
            v.setOnClickPendingIntent(R.id.refresh, broadcast(context, ACTION_REFRESH, 2))
            v.setOnClickPendingIntent(
                R.id.root,
                PendingIntent.getActivity(
                    context, 0, Intent(context, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            manager.updateAppWidget(ids, v)

            // 근무 중에는 15초마다(금액), 아니면 1분마다(출근 전·퇴근 후·쉬는 날 문구) 다시 그린다.
            // 정확한 알람 권한이 없어 set()은 남은 시간의 75%까지 늦게 울릴 수 있다. 그래서 먼 출근 시각에 한 번 예약하지 않고
            // 짧게 나눠 확인한다(15초 → 정각 분에서 10초 남짓, 1분 → 출근·퇴근 시각에서 1분 안).
            // shortcut: RTC(깨우지 않음)라 화면이 꺼진 동안은 멈췄다가 켜면 따라잡는다.
            val next = minOf((nowMs / 60000 + 1) * 60000, nowMs + if (working != null) 15000 else 60000)
            alarms(context).set(AlarmManager.RTC, next, tickIntent(context))
        }
    }
}
