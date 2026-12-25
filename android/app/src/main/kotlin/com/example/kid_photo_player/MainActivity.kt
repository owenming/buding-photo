package com.example.kid_photo_player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.view.WindowManager
import android.widget.RemoteViews
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val pool = Executors.newSingleThreadExecutor()
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "buding/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "privacy" -> {
                    if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                "poster" -> pool.execute {
                    val retriever = MediaMetadataRetriever()
                    try {
                        retriever.setDataSource(call.argument<String>("path")!!)
                        val frame = retriever.getFrameAtTime(0) ?: error("no frame")
                        val ratio = minOf(1.0, 720.0 / maxOf(frame.width,frame.height))
                        val small = Bitmap.createScaledBitmap(frame,(frame.width*ratio).toInt(),(frame.height*ratio).toInt(),true)
                        File(call.argument<String>("out")!!).outputStream().use {
                            small.compress(Bitmap.CompressFormat.JPEG, 86, it)
                        }
                        runOnUiThread { result.success(null) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("frame","无法读取视频封面",null) }
                    } finally { retriever.release() }
                }
                "widget" -> {
                    val prefs = getSharedPreferences("journal-widget", MODE_PRIVATE).edit().clear()
                    val dir = File(filesDir, "journal-widget")
                    dir.mkdirs()
                    dir.listFiles()?.forEach { it.delete() }
                    val rows = call.arguments as List<*>
                    for (item in rows) {
                        val row = item as Map<*,*>
                        val key = row["day"].toString()
                        prefs.putString(key,row["label"] as String)
                        (row["bytes"] as? ByteArray)?.let { File(dir,key).writeBytes(it) }
                    }
                    prefs.apply()
                    val manager = AppWidgetManager.getInstance(this)
                    JournalWidget().onUpdate(this,manager,manager.getAppWidgetIds(ComponentName(this, JournalWidget::class.java)))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
    override fun onDestroy() { pool.shutdown(); super.onDestroy() }
}

class JournalWidget: AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val key = SimpleDateFormat("yyyy.MM.dd",Locale.ROOT).format(Date())
        val caption = context.getSharedPreferences("journal-widget",Context.MODE_PRIVATE).getString(key,null)
        val bitmap = if(caption != null) BitmapFactory.decodeFile(File(context.filesDir,"journal-widget/$key").path) else null
        val launch = PendingIntent.getActivity(context,0,Intent(context,MainActivity::class.java),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        for(id in ids) {
            val views=RemoteViews(context.packageName,R.layout.journal_widget)
            if(bitmap!=null) views.setImageViewBitmap(R.id.photo,bitmap)
            else { views.setImageViewResource(R.id.photo,0); views.setInt(R.id.photo,"setBackgroundColor",0xFFFFE6AC.toInt()) }
            views.setTextViewText(R.id.caption,caption ?: "布丁今日 · 打开手账")
            views.setOnClickPendingIntent(R.id.book,launch)
            manager.updateAppWidget(id,views)
        }
    }
}
