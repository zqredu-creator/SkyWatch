package com.skywatch.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import kotlinx.coroutines.*

class SkyWidget:AppWidgetProvider() {
    override fun onUpdate(context:Context,manager:AppWidgetManager,ids:IntArray){ ids.forEach { render(context,manager,it) } }
    override fun onReceive(context:Context,intent:Intent) {
        super.onReceive(context,intent)
        if(intent.action=="com.skywatch.app.REFRESH") {
            val token=goAsync()
            CoroutineScope(Dispatchers.IO).launch {
                try { val store=Store(context);val p=store.read().firstOrNull();if(p!=null) store.merge(p.id,runCatching { Feed.fetch(p.code) }.getOrNull())
                    val manager=AppWidgetManager.getInstance(context);manager.getAppWidgetIds(android.content.ComponentName(context,SkyWidget::class.java)).forEach { render(context,manager,it) }
                } finally { token.finish() }
            }
        }
    }
    companion object {
        fun render(context:Context,manager:AppWidgetManager,id:Int) {
            val p=Store(context).read().firstOrNull();val q=p?.quote
            val views=RemoteViews(context.packageName,R.layout.widget)
            views.setTextViewText(R.id.title,(q?.sky ?: "天气")+"  "+(p?.alias ?: "打开添加"))
            views.setTextViewText(R.id.price,q?.price?.number()?.plus("°") ?: "—°")
            views.setTextViewText(R.id.change,q?.let { it.change.signed()+"°  "+it.percent.signed()+"%" } ?: "")
            views.setTextViewText(R.id.stamp,q?.let { stamp(it.fetched) } ?: "点此刷新")
            val refresh=Intent(context,SkyWidget::class.java).setAction("com.skywatch.app.REFRESH")
            views.setOnClickPendingIntent(R.id.stamp,PendingIntent.getBroadcast(context,0,refresh,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            views.setOnClickPendingIntent(R.id.title,PendingIntent.getActivity(context,0,Intent(context,MainActivity::class.java),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            manager.updateAppWidget(id,views)
        }
    }
}
