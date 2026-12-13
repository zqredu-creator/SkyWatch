package com.skywatch.app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

data class Place(val id:String, val code:String, val name:String, val alias:String, val cost:String="", val quantity:String="", val quote:Quote?=null, val failed:Boolean=false)
data class Quote(val price:Double,val previous:Double,val low:Double,val high:Double,val time:String,val fetched:Long, val points:List<Double>) {
    val change get() = price-previous
    val percent get() = change/previous*100
    val sky get() = if(change>0) "晴天" else if(change<0) "雨天" else "阴天"
}
fun Double.number() = String.format(Locale.US,"%.2f",this)
fun Double.signed() = (if(this>0) "+" else "")+number()
fun stamp(t:Long) = SimpleDateFormat("HH:mm:ss",Locale.getDefault()).format(Date(t))

class Store(context:Context) {
    private val prefs=context.getSharedPreferences("skywatch",Context.MODE_PRIVATE)
    @Synchronized fun read():List<Place> {
        if (!prefs.contains("places")) write(listOf(
            Place(UUID.randomUUID().toString(),"sh000001","上证指数","山茶"),
            Place(UUID.randomUUID().toString(),"hkHSI","恒生指数","远山"),
            Place(UUID.randomUUID().toString(),"usIXIC","纳斯达克综合指数","白露")))
        val a=JSONArray(prefs.getString("places","[]"))
        return (0 until a.length()).map { i ->
            val o=a.getJSONObject(i); val q=o.optJSONObject("quote")
            Place(o.getString("id"),o.getString("code"),o.getString("name"),o.getString("alias"),o.optString("cost"),o.optString("quantity"),
                q?.let { Quote(it.getDouble("price"),it.getDouble("previous"),it.getDouble("low"),it.getDouble("high"),it.getString("time"),it.getLong("fetched"),it.optJSONArray("points")?.let { v -> (0 until v.length()).map { n -> v.getDouble(n) } } ?: emptyList()) },o.optBoolean("failed"))
        }
    }
    @Synchronized fun write(items:List<Place>) {
        val a=JSONArray()
        items.forEach { p ->
            val o=JSONObject().put("id",p.id).put("code",p.code).put("name",p.name).put("alias",p.alias).put("cost",p.cost).put("quantity",p.quantity).put("failed",p.failed)
            p.quote?.let { q-> o.put("quote",JSONObject().put("price",q.price).put("previous",q.previous).put("low",q.low).put("high",q.high).put("time",q.time).put("fetched",q.fetched).put("points",JSONArray(q.points))) }
            a.put(o)
        }
        prefs.edit().putString("places",a.toString()).commit()
    }
    @Synchronized fun save(place:Place) { val all=read().toMutableList();val index=all.indexOfFirst { it.id==place.id };if(index<0) all.add(place) else all[index]=place;write(all) }
    @Synchronized fun merge(id:String,quote:Quote?) { val list=read().toMutableList();val i=list.indexOfFirst{it.id==id};if(i<0)return;val p=list[i];list[i]=p.copy(quote=quote?:p.quote,failed=quote==null);write(list) }
    fun style()=prefs.getString("style","折线")!!
    fun style(v:String){prefs.edit().putString("style",v).apply()}
}
object Feed {
    private fun get(url:String):String { val c=URL(url).openConnection() as HttpURLConnection;c.connectTimeout=10000;c.readTimeout=10000
        try { if(c.responseCode!=200) throw Exception("HTTP "+c.responseCode);return c.inputStream.bufferedReader().use { it.readText() } } finally {c.disconnect()} }
    fun fetch(code:String):Quote {
        require(code.matches(Regex("(sh|sz|bj|hk|us)[A-Za-z0-9.^-]+")))
        val end=if(code.startsWith("us"))"usMinute" else "minute"
        val node=JSONObject(get("https://web.ifzq.gtimg.cn/appstock/app/$end/query?code=$code")).getJSONObject("data").getJSONObject(code)
        val q=node.getJSONObject("qt").getJSONArray(code)
        val price=q.getString(3).toDouble();val previous=q.getString(4).toDouble();val high=q.getString(33).toDouble();val low=q.getString(34).toDouble()
        require(previous>0 && low>0 && price in low..high)
        val data=node.getJSONObject("data")
        val points=data.optJSONArray("data")?.let { a -> (0 until a.length()).mapNotNull { i->a.getString(i).trim().split(Regex("\\s+")).getOrNull(1)?.toDoubleOrNull() } } ?: emptyList()
        return Quote(price,previous,low,high,q.getString(30),System.currentTimeMillis(),points)
    }
    fun search(query:String):List<Place> {
        val encoded=java.net.URLEncoder.encode(query,"UTF-8")
        val raw=get("https://smartbox.gtimg.cn/s3/?v=2&q=$encoded&t=all")
        val text=JSONObject("{\"s\":"+raw.substringAfter('=').trim().removeSuffix(";")+"}").getString("s")
        return text.split("^").mapNotNull { row ->
            val x=row.split("~"); if(x.size<5 || x[0] !in listOf("sh","sz","bj","hk","us")) return@mapNotNull null
            if(!x[4].startsWith("GP") && !x[4].startsWith("ZS")) return@mapNotNull null
            val ticker=if(x[0]=="us")x[1].substringBefore('.') else x[1]
            Place(UUID.randomUUID().toString(),x[0]+ticker,x[2],x[2])
        }.distinctBy {it.code}
    }
}
