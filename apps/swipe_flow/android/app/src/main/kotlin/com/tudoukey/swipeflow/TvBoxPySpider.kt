package com.tudoukey.swipeflow

import android.content.Context
import com.chaquo.python.PyException
import com.chaquo.python.PyObject
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import org.json.JSONObject
import java.io.File
import java.net.URL
import java.security.MessageDigest

/**
 * TVBox type-3 PY spider host: runs Python scripts from the user's
 * own subscription config in embedded CPython (Chaquopy 17.2.0,
 * MIT; Python 3.11 so armeabi-v7a keeps working), the same engine
 * FongMi/TV uses for PY spiders. The approach is reimplemented
 * here: the app ships a `base.spider.Spider` compatibility module
 * plus a small host bridge (src/main/python), the site script is
 * downloaded and cached, its Spider subclass is instantiated with
 * the site ext, and home/category/detail/search/play are bridged
 * to the same JSON shape JAR/JS spiders return.
 *
 * All calls run on the plugin's single spider thread with the same
 * timeout/crash-guard hardening as JAR/JS spiders.
 */
class TvBoxPySpider(
    private val context: Context,
    private val siteKey: String,
    private val api: String,
    private val ext: String,
    private val log: (String, Throwable) -> Unit,
) {
    private var instance: PyObject? = null

    fun call(action: String, params: Map<String, String>): String {
        val spider = instance ?: create().also { instance = it }
        val args = JSONObject()
        params.forEach { (k, v) -> args.put(k, v) }
        return try {
            hostModule().callAttr("dispatch", spider, action, args.toString())
                ?.toString() ?: ""
        } catch (e: PyException) {
            throw IllegalStateException(readable(e), e)
        }
    }

    fun destroy() {
        runCatching { instance?.callAttr("destroy") }
        instance = null
    }

    private fun create(): PyObject {
        val source = fetchScript(api)
        return try {
            hostModule().callAttr(
                "create_spider", source, ext, siteKey, context.filesDir.absolutePath,
            ) ?: throw IllegalStateException("PY 脚本加载失败：没有返回 Spider 实例")
        } catch (e: PyException) {
            throw IllegalStateException("PY 脚本加载失败：${readable(e)}", e)
        }
    }

    private fun hostModule(): PyObject {
        synchronized(Python::class.java) {
            if (!Python.isStarted()) {
                Python.start(AndroidPlatform(context))
            }
        }
        return Python.getInstance().getModule("tvbox_py_host")
    }

    private fun readable(e: PyException): String {
        val raw = (e.message ?: e.javaClass.simpleName).trim()
        val lastLine = raw.lineSequence().lastOrNull { it.isNotBlank() } ?: raw
        return when {
            lastLine.contains("ModuleNotFoundError") || lastLine.contains("ImportError") ->
                "脚本用到了本机没有的 Python 库（${lastLine.take(200)}），可能与本机不兼容，请换一个站点或配置"
            lastLine.contains("SyntaxError") ->
                "脚本语法与本机 Python 不兼容（${lastLine.take(200)}），请换一个站点或配置"
            else -> lastLine.take(300)
        }
    }

    /**
     * Downloads (and caches) the spider script. A fresh copy is
     * preferred; the cache is the fallback when the host is down.
     */
    private fun fetchScript(url: String): String {
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            throw IllegalStateException("PY 脚本地址不是网络地址：$url")
        }
        val dir = File(context.filesDir, "tvbox_py").apply { mkdirs() }
        val file = File(dir, md5(url) + ".py")
        try {
            val bytes = download(url)
            if (bytes.isNotEmpty()) {
                runCatching { file.writeBytes(bytes) }
                return bytes.toString(Charsets.UTF_8)
            }
        } catch (e: Throwable) {
            if (!file.isFile || file.length() == 0L) {
                throw IllegalStateException(
                    "PY 脚本下载失败，请检查配置地址后重试（${e.message ?: e.javaClass.simpleName}）", e,
                )
            }
            log("PY 脚本下载失败，使用缓存", e)
        }
        return file.readText()
    }

    private fun download(startUrl: String): ByteArray {
        var url = startUrl
        repeat(6) {
            val connection = URL(url).openConnection() as java.net.HttpURLConnection
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            connection.setRequestProperty("User-Agent", UA)
            connection.instanceFollowRedirects = false
            val code = connection.responseCode
            if (code in 300..399) {
                val location = connection.getHeaderField("Location")
                    ?: throw IllegalStateException("PY 脚本下载跳转失败（HTTP $code）")
                url = URL(URL(url), location).toString()
                connection.disconnect()
                return@repeat
            }
            if (code !in 200..299) {
                throw IllegalStateException("PY 脚本下载失败（HTTP $code）")
            }
            return connection.inputStream.use { it.readBytes() }
        }
        throw IllegalStateException("PY 脚本下载跳转次数过多")
    }

    private fun md5(text: String): String =
        MessageDigest.getInstance("MD5").digest(text.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    companion object {
        private const val UA =
            "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"
    }
}
