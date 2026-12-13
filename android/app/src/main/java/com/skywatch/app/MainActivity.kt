package com.skywatch.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val blue=Color(0xFF265C91)
class MainActivity:ComponentActivity() {
    override fun onCreate(savedInstanceState:Bundle?) {super.onCreate(savedInstanceState);setContent { MaterialTheme(colorScheme=darkColorScheme()) { Screen(Store(this)) } } }
}
@Composable fun Screen(store:Store) {
    val scope=rememberCoroutineScope()
    var items by remember { mutableStateOf(store.read()) }
    var selected by remember { mutableIntStateOf(0) }
    var page by remember { mutableStateOf("detail") }
    var edit by remember { mutableStateOf<Place?>(null) }
    var style by remember { mutableStateOf(store.style()) }
    var delete by remember { mutableStateOf<Place?>(null) }
    fun load() { items=store.read();if(selected>=items.size)selected=(items.size-1).coerceAtLeast(0) }
    fun refresh(ids:List<String>) { scope.launch { ids.forEach { id -> val p=store.read().find{it.id==id} ?: return@forEach;val q=withContext(Dispatchers.IO){runCatching{Feed.fetch(p.code)}.getOrNull()};store.merge(id,q);load() } } }
    LaunchedEffect(page,selected) { if(page=="detail")items.getOrNull(selected)?.let{refresh(listOf(it.id))} else if(page=="list")refresh(items.map{it.id}) }
    Column(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF3379BA),Color(0xFF102C55)))).statusBarsPadding().navigationBarsPadding().verticalScroll(rememberScrollState()).padding(18.dp)) {
        when(page) {
            "detail" -> {
                val p=items.getOrNull(selected)
                if(p==null) { Text("还没有天气",fontSize=28.sp);Button(onClick={page="add"}){Text("添加")} }
                else {
                    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End) { TextButton(onClick={edit=p;page="edit"}){Text("更多 · 编辑")} }
                    Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally) {
                        Text(p.alias,fontSize=30.sp);Text(p.quote?.price?.number()?.plus("°") ?: "—°",fontSize=48.sp)
                        TextButton(onClick={refresh(listOf(p.id))}){Text((p.quote?.let { stamp(it.fetched) } ?: "点按更新")+(if(p.failed)" · 未更新" else ""))}
                    }
                    val q=p.quote
                    CardBlock("今日温变") {
                        Text(q?.let{it.change.signed()+"°   "+it.percent.signed()+"%"} ?: "—°   —%",fontSize=25.sp)
                        Text(q?.let{if(it.change>0)"阳光渐暖，气温回升。" else if(it.change<0)"细雨微凉，气温下降。" else "云层平稳。"} ?: "暂无温变记录。")
                        if(q!=null && style!="隐藏" && q.points.size>1) Chart(q)
                    }
                    CardBlock("今日温度范围") {
                        Text(q?.let{it.low.number()+"°                          "+it.high.number()+"°"} ?: "—°",fontSize=19.sp)
                        if(q!=null) LinearProgressIndicator(progress={if(q.high==q.low) .5f else ((q.price-q.low)/(q.high-q.low)).toFloat()},modifier=Modifier.fillMaxWidth().padding(vertical=8.dp))
                        Text(q?.let{"距今日最高还差 "+(it.high-it.price).number()+"°。"} ?: "暂无温度记录。")
                    }
                    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                        if(p.cost.isNotBlank()) Box(Modifier.weight(1f)){CardBlock("体感温度"){Text(p.cost+"°",fontSize=25.sp)}}
                        if(p.quantity.isNotBlank()) Box(Modifier.weight(1f)){CardBlock("花粉计数"){Text(p.quantity,fontSize=25.sp)}}
                    }
                    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween) {
                        TextButton(onClick={selected=(selected-1).coerceAtLeast(0)}){Text("‹")}
                        TextButton(onClick={page="list"}){Text("天气列表")}
                        TextButton(onClick={selected=(selected+1).coerceAtMost(items.lastIndex)}){Text("›")}
                    }
                }
            }
            "list" -> {
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween) {
                    TextButton(onClick={page="detail"}){Text("关闭")}
                    TextButton(onClick={page="add"}){Text("＋ 添加")}
                    TextButton(onClick={page="settings"}){Text("设置")}
                }
                Text("天气",fontSize=32.sp)
                TextButton(onClick={refresh(items.map{it.id})}){Text("刷新全部")}
                items.forEachIndexed { index,p ->
                    val q=p.quote
                    Card(Modifier.fillMaxWidth().padding(vertical=5.dp).clickable { selected=index;page="detail" },colors=CardDefaults.cardColors(containerColor=blue.copy(alpha=.7f))) {
                        Row(Modifier.fillMaxWidth().padding(15.dp),horizontalArrangement=Arrangement.SpaceBetween) {
                            Column { Text(p.alias,fontSize=20.sp);Text(q?.let{stamp(it.fetched)} ?: "暂无数据");Text(q?.sky ?: "—") }
                            Column(horizontalAlignment=Alignment.End) {Text(q?.price?.number()?.plus("°") ?: "—°",fontSize=25.sp);Text(q?.let{it.change.signed()+"°  "+it.percent.signed()+"%"} ?: "—");Text(q?.let{it.low.number()+"°  "+it.high.number()+"°"} ?: "")}
                        }
                    }
                }
                TextButton(onClick={page="manage"}){Text("列表管理")}
            }
            "add" -> AddPage(onCancel={page=if(items.isEmpty())"detail" else "list"},onSelect={edit=it;page="edit"})
            "edit" -> edit?.let { p -> EditPage(p, onCancel={page=if(items.isEmpty())"detail" else "list"},onSave={value -> store.save(value);load();page="list";refresh(listOf(value.id))},onDelete={delete=p}) }
            "settings" -> {
                Text("设置",fontSize=28.sp)
                Text("走势样式")
                listOf("折线","圆滑","隐藏").forEach { v-> Row(verticalAlignment=Alignment.CenterVertically) { RadioButton(selected=style==v,onClick={style=v;store.style(v)});Text(v) } }
                Text("组件当前跟随列表首项",color=Color.White.copy(alpha=.75f))
                Button(onClick={page="list"}){Text("完成")}
            }
            "manage" -> {
                Text("列表管理",fontSize=28.sp)
                items.forEachIndexed { i,p ->
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
                        Text(p.alias,Modifier.weight(1f).clickable{edit=p;page="edit"})
                        TextButton(onClick={if(i>0){val a=items.toMutableList();java.util.Collections.swap(a,i,i-1);store.write(a);load()}}){Text("上移")}
                        TextButton(onClick={delete=p}){Text("删除")}
                    }
                }
                Button(onClick={page="list"}){Text("完成")}
            }
        }
    }
    delete?.let { p -> AlertDialog(onDismissRequest={delete=null},title={Text("删除「"+p.alias+"」？")},confirmButton={TextButton(onClick={store.write(store.read().filterNot{it.id==p.id});load();delete=null;page=if(items.isEmpty())"detail" else "list"}){Text("删除")}},dismissButton={TextButton(onClick={delete=null}){Text("取消")}}) }
}
@Composable fun CardBlock(title:String,content:@Composable ColumnScope.()->Unit) {
    Card(Modifier.fillMaxWidth().padding(vertical=5.dp),colors=CardDefaults.cardColors(containerColor=Color.White.copy(alpha=.13f)),shape=RoundedCornerShape(18.dp)) {
        Column(Modifier.padding(16.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {Text(title,color=Color.White.copy(alpha=.8f));content()}
    }
}
@Composable fun Chart(q:Quote) {
    val pts=q.points
    Canvas(Modifier.fillMaxWidth().height(66.dp)) {
        val lo=(pts+q.previous).min();val hi=(pts+q.previous).max();val span=(hi-lo).takeIf{it>0}?:1.0
        fun y(v:Double)=size.height-((v-lo)/span*size.height).toFloat()
        drawLine(Color.White.copy(alpha=.4f),Offset(0f,y(q.previous)),Offset(size.width,y(q.previous)),1f)
        pts.zipWithNext().forEachIndexed { i,(a,b)->drawLine(Color.White,Offset(i*size.width/(pts.size-1),y(a)),Offset((i+1)*size.width/(pts.size-1),y(b)),2f) }
    }
}
@Composable fun AddPage(onCancel:()->Unit,onSelect:(Place)->Unit) {
    var q by remember { mutableStateOf("") };var results by remember { mutableStateOf(emptyList<Place>()) };var status by remember { mutableStateOf("") };val scope=rememberCoroutineScope()
    Text("添加",fontSize=28.sp)
    OutlinedTextField(q,{q=it},label={Text("名称或代码")})
    Row {TextButton(onClick=onCancel){Text("取消")};Button(onClick={scope.launch {status="搜索中…";val r=withContext(Dispatchers.IO){runCatching{Feed.search(q)}};results=r.getOrDefault(emptyList());status=if(r.isFailure)"搜索失败，请重试" else if(results.isEmpty())"没有结果" else "" }}){Text("搜索")}}
    Text("搜索词将发送给腾讯行情。",fontSize=12.sp);Text(status)
    results.forEach{p->Text(p.name+" · "+p.code,Modifier.fillMaxWidth().clickable{onSelect(p)}.padding(14.dp))}
}
@Composable fun EditPage(p:Place,onCancel:()->Unit,onSave:(Place)->Unit,onDelete:()->Unit) {
    var alias by remember(p.id){mutableStateOf(if(p.alias==p.name)"" else p.alias)}
    var cost by remember(p.id){mutableStateOf(p.cost)}
    var quantity by remember(p.id){mutableStateOf(p.quantity)}
    Text("编辑",fontSize=28.sp);Text(p.name+" · "+p.code)
    OutlinedTextField(alias,{alias=it},label={Text("自定义简称")})
    OutlinedTextField(cost,{cost=it},label={Text("成本价（可选）")},keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Decimal))
    OutlinedTextField(quantity,{quantity=it},label={Text("持股数量（可选）")},keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Decimal))
    fun valid(v:String)=v.isBlank() || (v.toDoubleOrNull()?.let{it.isFinite()&&it>=0}==true)
    Row {TextButton(onClick=onCancel){Text("取消")};Button(enabled=alias.isNotBlank()&&valid(cost)&&valid(quantity),onClick={onSave(p.copy(alias=alias.trim(),cost=cost,quantity=quantity))}){Text("保存")};TextButton(onClick=onDelete){Text("删除")}}
}
