package com.tudoukey.swipeflow

import android.content.Context
import com.github.catvod.crawler.Spider
import com.github.catvod.utils.Prefers
import dalvik.system.DexClassLoader
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * TVBox type-3 JAR spider host, the TVBoxOSC/FongMi approach
 * reimplemented: download the config's spider JAR, load it with
 * DexClassLoader against the catvod API stubs the app ships, and call
 * the spider's home/category/detail/search/player methods, which
 * return the same JSON shape CMS/T4 sites return.
 *
 * Only JARs from the user's own subscription config are loaded, on
 * their explicit site selection.
 */
class TvBoxSpiderPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private var channel: MethodChannel? = null
    private var context: Context? = null
    private val executor = Executors.newCachedThreadPool()
    private val spiders = mutableMapOf<String, Spider>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        Prefers.init(binding.applicationContext)
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        synchronized(spiders) {
            spiders.values.forEach { runCatching { it.destroy() } }
            spiders.clear()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "call") {
            result.notImplemented()
            return
        }
        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
        executor.execute {
            try {
                val json = runSpider(args)
                android.os.Handler(android.os.Looper.getMainLooper()).post { result.success(json) }
            } catch (e: Throwable) {
                val message = e.cause?.message ?: e.message ?: e.javaClass.simpleName
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    result.error("spider", "JAR 爬虫运行失败：$message", null)
                }
            }
        }
    }

    private fun runSpider(args: Map<*, *>): String {
        val ctx = context ?: throw IllegalStateException("no context")
        val api = args["api"] as? String ?: ""
        val jarRef = args["jar"] as? String ?: ""
        val ext = args["ext"] as? String ?: ""
        val siteKey = args["siteKey"] as? String ?: api
        val action = args["action"] as? String ?: ""
        val params = (args["args"] as? Map<*, *>)?.entries
            ?.associate { it.key.toString() to it.value.toString() } ?: emptyMap()
        val spider = synchronized(spiders) {
            spiders.getOrPut("$siteKey|$jarRef|$api") { loadSpider(ctx, api, jarRef, ext, siteKey) }
        }
        return when (action) {
            "home" -> spider.homeContent(true) ?: ""
            "homeVideo" -> spider.homeVideoContent() ?: ""
            "category" -> {
                val extend = HashMap<String, String>()
                params["ext"]?.let { raw ->
                    runCatching {
                        val obj = JSONObject(raw)
                        obj.keys().forEach { key -> extend[key] = obj.optString(key) }
                    }
                }
                spider.categoryContent(params["tid"] ?: "", params["pg"] ?: "1", true, extend) ?: ""
            }
            "detail" -> spider.detailContent(listOf(params["ids"] ?: "")) ?: ""
            "search" -> spider.searchContent(params["wd"] ?: "", false, params["pg"] ?: "1") ?: ""
            "play" -> spider.playerContent(params["flag"] ?: "", params["id"] ?: "", emptyList()) ?: ""
            else -> throw IllegalArgumentException("unknown spider action $action")
        }
    }

    private fun loadSpider(ctx: Context, api: String, jarRef: String, ext: String, siteKey: String): Spider {
        if (!api.startsWith("csp_")) throw IllegalArgumentException("不是 JAR 爬虫站点：$api")
        if (jarRef.isBlank()) throw IllegalArgumentException("配置里没有 spider JAR 地址")
        val jarFile = fetchJar(ctx, jarRef)
        val optimized = File(ctx.codeCacheDir, "tvbox_spider").apply { mkdirs() }
        val loader = DexClassLoader(jarFile.absolutePath, optimized.absolutePath, null, ctx.classLoader)
        val className = "com.github.catvod.spider." + api.removePrefix("csp_")
        val clazz = loader.loadClass(className)
        val spider = clazz.getDeclaredConstructor().newInstance() as Spider
        spider.siteKey = siteKey
        spider.init(ctx, ext)
        return spider
    }

    /** Downloads (and caches) the spider JAR; `url;md5` refs verify. */
    private fun fetchJar(ctx: Context, jarRef: String): File {
        val parts = jarRef.split(";", limit = 2)
        val url = parts[0].trim()
        val expectedMd5 = parts.getOrNull(1)?.trim()?.lowercase().orEmpty()
        val dir = File(ctx.filesDir, "tvbox_jars").apply { mkdirs() }
        val name = md5(url) + ".jar"
        val file = File(dir, name)
        if (file.isFile && file.length() > 0) {
            if (expectedMd5.isEmpty() || md5(file.readBytes()) == expectedMd5) return file
            file.delete()
        }
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 15000
        connection.readTimeout = 30000
        connection.setRequestProperty("User-Agent", "okhttp/3.15")
        connection.instanceFollowRedirects = true
        val bytes = connection.inputStream.use { it.readBytes() }
        if (bytes.isEmpty()) throw IllegalStateException("spider JAR 下载为空")
        if (expectedMd5.isNotEmpty() && md5(bytes) != expectedMd5) {
            throw IllegalStateException("spider JAR 校验不通过（md5 不一致）")
        }
        val tmp = File(dir, "$name.tmp")
        tmp.writeBytes(bytes)
        tmp.renameTo(file)
        return file
    }

    private fun md5(bytes: ByteArray): String =
        MessageDigest.getInstance("MD5").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun md5(text: String): String = md5(text.toByteArray(Charsets.UTF_8))

    companion object {
        private const val CHANNEL = "swipe_flow/tvbox_spider"
    }
}
