package app.taskblocks

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * Item 114 C: "Do now", the What should I do now? pick on the home screen; Next goes through them.
 *
 * The app shares what to choose from, best first ("doNow" in the widget data). Item 116: the rest is
 * worked out here each time the widget draws (every 15 minutes at least), as whatNow does in
 * lib/auto_plan.dart, so it stays right without the app being opened: the time free until the next
 * planned task, meeting or calendar event, a meeting that is on, what fits, and what has been
 * ticked on another widget or is hidden by the focus mode in force.
 */
class DoNowWidget : AppWidgetProvider() {
  override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
    val snap = WidgetData.snapshot(context)
    for (id in ids) update(context, manager, id, snap)
  }

  override fun onReceive(context: Context, intent: Intent) {
    if (intent.action == ACTION_NEXT) {
      val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1)
      if (id >= 0) {
        val snap = WidgetData.snapshot(context)
        val picks = advice(context, snap).second
        if (picks.isNotEmpty()) {
          val at = picks.indexOf(shown(context, id, snap, picks))
          context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
              .edit()
              .putString("k$id", picks[(at + 1) % picks.size].key)
              .putString("s$id", signature(snap))
              .apply()
        }
        update(context, AppWidgetManager.getInstance(context), id, snap)
      }
      return
    }
    super.onReceive(context, intent)
  }

  override fun onEnabled(context: Context) = WidgetRefreshJob.schedule(context)

  override fun onDisabled(context: Context) = WidgetRefreshJob.cancelIfNoWidgets(context)

  override fun onDeleted(context: Context, ids: IntArray) {
    val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
    for (id in ids) prefs.remove("i$id").remove("k$id").remove("s$id")
    prefs.apply()
  }

  /** Redraws straight away when the launcher resizes the widget (e.g. folding the phone). */
  override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: android.os.Bundle) =
      onUpdate(context, manager, intArrayOf(id))

  companion object {
    const val ACTION_NEXT = "app.taskblocks.DO_NOW_NEXT"
    private const val PREFS = "do_now_widget"

    fun updateAll(c: Context) {
      val m = AppWidgetManager.getInstance(c)
      val ids = m.getAppWidgetIds(ComponentName(c, DoNowWidget::class.java))
      if (ids.isEmpty()) return
      val snap = WidgetData.snapshot(c)
      for (id in ids) update(c, m, id, snap)
    }

    /** One suggestion as it is drawn. */
    class NowPick(val id: String, val step: String?, val title: String, val meta: String, val color: Int, val score: Double) {
      val key = "$id/${step ?: ""}"
    }

    /** Changes when the app shares other suggestions, or the day does: Next then starts over. */
    private fun signature(snap: Snapshot): String {
      val arr = snap.root.optJSONObject("doNow")?.optJSONArray("picks") ?: return ""
      return WidgetData.todayKey() + (0 until arr.length()).joinToString("") { val o = arr.getJSONObject(it); "|" + o.optString("id") + "/" + o.optString("step") }
    }

    /** The pick Next stopped at, else the best. */
    private fun shown(c: Context, id: Int, snap: Snapshot, picks: List<NowPick>): NowPick {
      val prefs = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
      if (prefs.getString("s$id", null) != signature(snap)) return picks.first()
      val key = prefs.getString("k$id", null)
      return picks.firstOrNull { it.key == key } ?: picks.first()
    }

    private fun length(minutes: Int): String =
        if (minutes < 60) "$minutes min" else if (minutes % 60 == 0) "${minutes / 60} h" else "${minutes / 60} h ${minutes % 60} min"

    /** The heading ("Do now · 40 min free") and the suggestions for this moment, best first. */
    private fun advice(c: Context, whole: Snapshot): Pair<String, List<NowPick>> {
      val snap = whole.inForce()
      val now = System.currentTimeMillis()
      // Today's planned times, meetings and events; not free stretches or all-day events.
      val rows = WidgetData.planRows(c, snap).filter { !it.free && it.due != null && !(it.event && (it.end ?: 0L) - it.due >= 23 * 3_600_000L) }
      var from = now
      var busy: WidgetTask? = null
      while (true) {
        val e = rows.firstOrNull { it.event && it.due!! <= from && (it.end ?: it.due) > from } ?: break
        if (busy == null) busy = e
        from = e.end!!
      }
      val next = rows.filter { it.due!! > now && it.due >= from }.minOfOrNull { it.due!! }
      val free = next?.let { ((it - from) / 60_000L).toInt() }
      val head =
          when {
            busy != null -> "In ${busy.title} until ${WidgetData.timeRange(from, null)}"
            free != null -> "Do now · ${length(free)} free"
            else -> "Do now"
          }
      val out = ArrayList<NowPick>()
      val arr = snap.root.optJSONObject("doNow")?.optJSONArray("picks")
      if (arr != null) {
        for (i in 0 until arr.length()) {
          val o = arr.getJSONObject(i)
          val t = snap.tasks.firstOrNull { it.id == o.optString("id") } ?: continue
          val step = o.optString("step").ifEmpty { null }
          if (step != null && t.steps.any { it.id == step && it.done }) continue
          val min = o.optInt("min")
          var score = o.optDouble("score", 0.0)
          if (free != null) {
            score += if (min <= free) 25 else -20
            if (free <= 30 && min <= 15) score += 10
          }
          val due = t.due
          val meta = ArrayList<String>()
          if (step != null) meta.add(o.optString("stepTitle"))
          meta.add(o.optString("len"))
          if (due != null && due < now) meta.add("Overdue") else if (due != null && due < now + 7 * WidgetData.DAY) meta.add("Due " + WidgetData.dueLabel(due))
          val why = o.optJSONArray("why")
          if (why != null) for (j in 0 until why.length()) if (meta.size < (if (step != null) 4 else 3)) meta.add(why.optString(j))
          out.add(NowPick(t.id, step, t.title, meta.joinToString(" · "), WidgetData.color(snap, t), score))
        }
      }
      // What is planned for right now comes first.
      val current = rows.firstOrNull { it.planned && it.due!! <= now && (it.end ?: it.due) > now }
      if (current != null) {
        val t = snap.tasks.firstOrNull { it.id == current.id }
        if (t != null) {
          out.removeAll { it.id == t.id && it.step == current.stepId }
          val meta = listOfNotNull(if (current.stepId != null) current.title else null, "Planned now", "to " + WidgetData.timeRange(current.end!!, null))
          out.add(NowPick(t.id, current.stepId, t.title, meta.joinToString(" · "), WidgetData.color(snap, t), Double.MAX_VALUE))
        }
      }
      out.sortByDescending { it.score }
      return head to out.take(4)
    }

    private fun open(c: Context, uri: String): PendingIntent =
        HomeWidgetLaunchIntent.getActivity(c, MainActivity::class.java, Uri.parse(uri))

    fun update(c: Context, m: AppWidgetManager, id: Int, snap: Snapshot) {
      val views = RemoteViews(c.packageName, R.layout.widget_do_now)
      val look = WidgetData.look(c, id)
      val dn = snap.root.optJSONObject("doNow")
      val (head, picks) = if (dn == null) Pair("Do now", emptyList<NowPick>()) else advice(c, snap)
      views.setOnClickPendingIntent(R.id.dn_text, open(c, "taskblocks://now"))
      if (picks.isEmpty()) {
        look.apply(views, R.id.dn_root, intArrayOf(R.id.dn_title), intArrayOf(R.id.dn_head, R.id.dn_meta))
        views.setTextViewText(R.id.dn_head, head)
        views.setTextViewText(R.id.dn_title, if (dn == null) "Turned off in Settings" else "Nothing to suggest")
        views.setTextViewText(R.id.dn_meta, "")
        views.setViewVisibility(R.id.dn_buttons, View.GONE)
        m.updateAppWidget(id, views)
        return
      }
      val p = shown(c, id, snap, picks)
      views.setInt(R.id.dn_root, "setBackgroundColor", p.color)
      for (v in intArrayOf(R.id.dn_title)) views.setTextColor(v, 0xDD000000.toInt())
      for (v in intArrayOf(R.id.dn_head, R.id.dn_meta)) views.setTextColor(v, 0xAA000000.toInt())
      views.setTextViewText(R.id.dn_head, head)
      views.setTextViewText(R.id.dn_title, p.title)
      views.setTextViewText(R.id.dn_meta, p.meta)
      views.setViewVisibility(R.id.dn_buttons, View.VISIBLE)
      val step = p.step ?: ""
      views.setOnClickPendingIntent(
          R.id.dn_focus,
          open(c, "taskblocks://focus?op=start&id=${Uri.encode(p.id)}" + if (step.isEmpty()) "" else "&step=${Uri.encode(step)}"),
      )
      views.setOnClickPendingIntent(R.id.dn_open, open(c, "taskblocks://open?id=${Uri.encode(p.id)}"))
      val next = Intent(c, DoNowWidget::class.java).setAction(ACTION_NEXT).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
      views.setOnClickPendingIntent(
          R.id.dn_next,
          PendingIntent.getBroadcast(c, id, next, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
      )
      views.setViewVisibility(R.id.dn_next, if (picks.size > 1) View.VISIBLE else View.GONE)
      m.updateAppWidget(id, views)
    }
  }
}
