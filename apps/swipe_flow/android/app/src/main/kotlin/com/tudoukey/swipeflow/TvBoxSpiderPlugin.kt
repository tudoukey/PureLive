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
                val raw = e.cause?.message ?: e.message ?: e.javaClass.simpleName
                val message = when {
                    raw.contains("Writable dex file") ->
                        "spider JAR 加载失败（文件权限问题），请重试"
                    e is ClassNotFoundException || e.cause is ClassNotFoundException ->
                        "spider JAR 里没有这个站点类，可能与配置不匹配，请换一个站点或配置"
                    else -> raw
                }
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
        // Android 14+ refuses to load a writable dex file; the JAR
        // must be read-only before DexClassLoader sees it.
        makeReadOnly(jarFile)
        // Optimized-dex dir: app-private code cache (writable dir is
        // fine; the runtime writes oat files there itself).
        val optimized = File(ctx.codeCacheDir, "tvbox_spider").apply { mkdirs() }
        val loader = DexClassLoader(
            jarFile.absolutePath, optimized.absolutePath,
            jarFile.parentFile?.absolutePath, ctx.classLoader,
        )
        // Many spider JARs expect their Init entry point called once
        // with the app context before any spider runs (FongMi/TV
        // JarLoader does the same); absent Init is fine.
        try {
            val init = loader.loadClass("com.github.catvod.spider.Init")
            init.getMethod("init", Context::class.java).invoke(null, ctx)
        } catch (e: ClassNotFoundException) {
            // No Init class in this JAR.
        } catch (e: NoSuchMethodException) {
            // Init without the standard entry point.
        }
        val className = "com.github.catvod.spider." + api.removePrefix("csp_")
        val clazz = loader.loadClass(className)
        val spider = clazz.getDeclaredConstructor().newInstance() as Spider
        spider.siteKey = siteKey
        spider.init(ctx, ext)
        return spider
    }

    /**
     * Downloads (and caches) the spider JAR. Config refs are
     * `url;md5;<hash>` (the TVBox/FongMi form); a bare `url;<hash>`
     * is also accepted. A checksum mismatch clears the cache and
     * re-downloads once; if the fresh bytes are a real JAR (zip
     * magic) they are used anyway, since the config is the user's
     * own choice and hosts often update the JAR without updating
     * the hash in the config.
     */
    private fun fetchJar(ctx: Context, jarRef: String): File {
        val parts = jarRef.split(";").map { it.trim() }
        val url = parts[0]
        val expectedMd5 = when {
            parts.size >= 3 && parts[1].equals("md5", ignoreCase = true) ->
                parts[2].lowercase()
            parts.size >= 2 && parts[1].matches(Regex("[0-9a-fA-F]{32}")) ->
                parts[1].lowercase()
            else -> ""
        }
        val dir = File(ctx.filesDir, "tvbox_jars").apply { mkdirs() }
        val name = md5(url) + ".jar"
        val file = File(dir, name)
        if (file.isFile && file.length() > 0) {
            val cached = file.readBytes()
            if (expectedMd5.isEmpty() || md5(cached) == expectedMd5) {
                // Cached by an older build: may still be writable.
                makeReadOnly(file)
                return file
            }
            deleteWritable(file)
        }
        var bytes = downloadJar(url)
        if (expectedMd5.isNotEmpty() && md5(bytes) != expectedMd5) {
            // Stale cache/CDN copy: fetch once more before judging.
            bytes = downloadJar(url)
        }
        if (bytes.isEmpty()) throw IllegalStateException("spider JAR 下载为空，请检查配置地址后重试")
        if (!isJar(bytes)) {
            throw IllegalStateException("spider JAR 下载到的不是 JAR 文件（可能是跳转页或地址失效），请换一个配置或稍后重试")
        }
        val tmp = File(dir, "$name.tmp")
        deleteWritable(tmp)
        tmp.writeBytes(bytes)
        deleteWritable(file)
        if (!tmp.renameTo(file)) {
            file.writeBytes(bytes)
            deleteWritable(tmp)
        }
        makeReadOnly(file)
        return file
    }

    /** Dex files must be read-only on Android 14+ to be loadable. */
    private fun makeReadOnly(file: File) {
        if (file.canWrite() && !file.setReadOnly()) {
            throw IllegalStateException("spider JAR 加载失败（文件权限问题），请重试")
        }
    }

    /** A read-only cached JAR must be made writable before replacing. */
    private fun deleteWritable(file: File) {
        if (file.exists()) {
            file.setWritable(true)
            file.delete()
        }
    }

    private fun isJar(bytes: ByteArray): Boolean =
        bytes.size > 4 && bytes[0] == 'P'.code.toByte() && bytes[1] == 'K'.code.toByte()

    /** GET following redirects manually, including http->https. */
    private fun downloadJar(startUrl: String): ByteArray {
        var url = startUrl
        repeat(6) {
            val connection = URL(url).openConnection() as HttpURLConnection
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            connection.setRequestProperty("User-Agent", "okhttp/3.15")
            connection.instanceFollowRedirects = false
            val code = connection.responseCode
            if (code in 300..399) {
                val location = connection.getHeaderField("Location")
                    ?: throw IllegalStateException("spider JAR 下载跳转失败（HTTP $code）")
                url = URL(URL(url), location).toString()
                connection.disconnect()
                return@repeat
            }
            if (code !in 200..299) {
                throw IllegalStateException("spider JAR 下载失败（HTTP $code），请检查配置地址后重试")
            }
            return connection.inputStream.use { it.readBytes() }
        }
        throw IllegalStateException("spider JAR 下载跳转次数过多，请换一个配置后重试")
    }

    private fun md5(bytes: ByteArray): String =
        MessageDigest.getInstance("MD5").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun md5(text: String): String = md5(text.toByteArray(Charsets.UTF_8))

    companion object {
        private const val CHANNEL = "swipe_flow/tvbox_spider"
    }
}
