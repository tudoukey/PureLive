package com.tudoukey.swipeflow

import android.content.Context
import android.util.Base64
import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * TVBox type-3 JS spider host: runs drpy/catvod scripts from the
 * user's own subscription config in QuickJS (dokar3/quickjs-kt,
 * Apache-2.0; QuickJS itself MIT), the same engine family FongMi/TV
 * uses for JS spiders. The approach is reimplemented here: a small
 * host shim provides the globals drpy scripts expect (`req`, `local`,
 * `console`, crypto helpers, `fetch`, `URL`, timers), then the
 * script's init/home/homeVod/category/detail/search/play entry
 * points are bridged to the same JSON shape JAR spiders return.
 *
 * Three script shapes are accepted: drpy2 engine scripts defining
 * global functions (ext is the rule URL/JSON), catvod scripts
 * exposing `__jsEvalReturn`, and ES-module scripts with a default
 * export object (imports are stripped; scripts that truly need
 * bundled libraries such as cheerio fail with a readable error).
 *
 * All calls run on the plugin's single spider thread with the same
 * timeout/crash-guard hardening as JAR spiders.
 */
class TvBoxJsSpider(
    private val context: Context,
    private val siteKey: String,
    private val api: String,
    private val ext: String,
    private val log: (String, Throwable) -> Unit,
) {
    private var quickJs: QuickJs? = null
    private var initialized = false

    fun call(action: String, params: Map<String, String>): String {
        val js = quickJs ?: create().also { quickJs = it }
        if (!initialized) {
            initialized = true
            eval(js, "__initSpider(${JSONObject.quote(ext)})")
        }
        val args = JSONObject()
        params.forEach { (k, v) -> args.put(k, v) }
        val code = "__dispatch(${JSONObject.quote(action)}, ${JSONObject.quote(args.toString())})"
        return eval(js, code)
    }

    fun destroy() {
        runCatching { quickJs?.close() }
        quickJs = null
        initialized = false
    }

    private fun eval(js: QuickJs, code: String): String = runBlocking {
        val result = js.evaluate<String>(code)
        result ?: ""
    }

    private fun create(): QuickJs {
        val script = fetchScript(api)
        val js = QuickJs.create(Dispatchers.Default)
        js.evaluationTimeoutMillis = 110_000
        js.memoryLimit = 256L * 1024 * 1024
        js.function("__hostCall") { args ->
            hostCall(args.getOrNull(0)?.toString() ?: "", args.getOrNull(1)?.toString() ?: "{}")
        }
        try {
            eval(js, SHIM)
            eval(js, transformModule(script))
            eval(js, SETUP)
        } catch (e: Throwable) {
            runCatching { js.close() }
            throw IllegalStateException("JS 脚本加载失败：${readable(e)}", e)
        }
        return js
    }

    private fun readable(e: Throwable): String {
        val cause = generateSequence(e) { it.cause }.last()
        val raw = cause.message ?: cause.javaClass.simpleName
        return when {
            raw.contains("not defined") || raw.contains("is not a function") ->
                "脚本用到了本机没有的运行库（$raw），可能与本机不兼容，请换一个站点或配置"
            else -> raw.take(300)
        }
    }

    /** Strips ESM syntax QuickJS global eval cannot take. */
    private fun transformModule(script: String): String {
        if (!script.contains("export") && !script.contains("import")) return script
        var out = script
        out = out.replace(Regex("""(?m)^\s*import\s+[\s\S]*?from\s*['"][^'"]*['"];?\s*$"""), "")
        out = out.replace(Regex("""(?m)^\s*import\s*['"][^'"]*['"];?\s*$"""), "")
        out = out.replace(Regex("""export\s+default\s+"""), "globalThis.__spiderObj = ")
        out = out.replace(Regex("""(?m)^\s*export\s+(?=(const|let|var|function|class|async)\b)"""), "")
        out = out.replace(Regex("""(?m)^\s*export\s*\{[^}]*\};?\s*$"""), "")
        return out
    }

    /**
     * Downloads (and caches) the spider script. A fresh copy is
     * preferred; the cache is the fallback when the host is down.
     */
    private fun fetchScript(url: String): String {
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            throw IllegalStateException("JS 脚本地址不是网络地址：$url")
        }
        val dir = File(context.filesDir, "tvbox_js").apply { mkdirs() }
        val file = File(dir, md5(url) + ".js")
        try {
            val bytes = download(url)
            if (bytes.isNotEmpty()) {
                runCatching { file.writeBytes(bytes) }
                return bytes.toString(Charsets.UTF_8)
            }
        } catch (e: Throwable) {
            if (!file.isFile || file.length() == 0L) {
                throw IllegalStateException("JS 脚本下载失败，请检查配置地址后重试（${readable(e)}）", e)
            }
            log("JS 脚本下载失败，使用缓存", e)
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
                    ?: throw IllegalStateException("JS 脚本下载跳转失败（HTTP $code）")
                url = URL(URL(url), location).toString()
                connection.disconnect()
                return@repeat
            }
            if (code !in 200..299) {
                throw IllegalStateException("JS 脚本下载失败（HTTP $code）")
            }
            return connection.inputStream.use { it.readBytes() }
        }
        throw IllegalStateException("JS 脚本下载跳转次数过多")
    }

    // ------------------------------------------------------------ host

    private fun hostCall(name: String, json: String): String {
        val args = runCatching { JSONObject(json) }.getOrDefault(JSONObject())
        return try {
            when (name) {
                "req" -> hostReq(args)
                "localGet" -> JSONObject()
                    .put("value", prefs().getString(siteKey + "|" + args.optString("key"), null) ?: JSONObject.NULL)
                    .toString()
                "localSet" -> {
                    prefs().edit()
                        .putString(siteKey + "|" + args.optString("key"), args.optString("value"))
                        .apply()
                    "{}"
                }
                "localDelete" -> {
                    prefs().edit().remove(siteKey + "|" + args.optString("key")).apply()
                    "{}"
                }
                "log" -> {
                    log("JS 脚本日志：${args.optString("msg").take(500)}", RuntimeException("js log"))
                    "{}"
                }
                "sleep" -> {
                    Thread.sleep(args.optLong("ms", 0).coerceIn(0, 10_000))
                    "{}"
                }
                "md5" -> JSONObject().put("value", md5(args.optString("text"))).toString()
                "base64Encode" -> JSONObject().put(
                    "value",
                    Base64.encodeToString(args.optString("text").toByteArray(Charsets.UTF_8), Base64.NO_WRAP),
                ).toString()
                "base64Decode" -> JSONObject().put(
                    "value",
                    runCatching {
                        String(Base64.decode(args.optString("text"), Base64.DEFAULT), Charsets.UTF_8)
                    }.getOrDefault(""),
                ).toString()
                "aes" -> JSONObject().put("value", hostAes(args)).toString()
                else -> JSONObject().put("error", "unknown host call $name").toString()
            }
        } catch (e: Throwable) {
            JSONObject().put("error", readable(e)).toString()
        }
    }

    private fun prefs() = context.getSharedPreferences("tvbox_js_local", Context.MODE_PRIVATE)

    private fun hostReq(args: JSONObject): String {
        val url = args.optString("url")
        val opt = args.optJSONObject("opt") ?: JSONObject()
        val method = opt.optString("method", "GET").uppercase()
        val timeoutMs = opt.optLong("timeout", 15_000).coerceIn(1_000, 60_000)
        val client = OkHttpClient.Builder()
            .connectTimeout(timeoutMs, TimeUnit.MILLISECONDS)
            .readTimeout(timeoutMs, TimeUnit.MILLISECONDS)
            .followRedirects(opt.optBoolean("redirect", true))
            .followSslRedirects(opt.optBoolean("redirect", true))
            .build()
        val builder = Request.Builder().url(url)
        var hasUa = false
        val headers = opt.optJSONObject("headers")
        headers?.keys()?.forEach { key ->
            val value = headers.optString(key)
            if (value.isNotEmpty()) {
                builder.header(key, value)
                if (key.equals("User-Agent", ignoreCase = true)) hasUa = true
            }
        }
        if (!hasUa) builder.header("User-Agent", UA)
        val data = when {
            opt.has("data") && !opt.isNull("data") -> opt.opt("data")
            opt.has("body") && !opt.isNull("body") -> opt.opt("body")
            else -> null
        }
        if (method != "GET" && method != "HEAD") {
            val (bodyText, contentType) = when (data) {
                is JSONObject, is JSONArray -> data.toString() to "application/json; charset=utf-8"
                null -> "" to "application/x-www-form-urlencoded"
                else -> data.toString() to
                    (headers?.optString("Content-Type")?.takeIf { it.isNotEmpty() }
                        ?: "application/x-www-form-urlencoded")
            }
            builder.method(method, bodyText.toRequestBody(contentType.toMediaTypeOrNull()))
        } else {
            builder.method(method, null)
        }
        client.newCall(builder.build()).execute().use { response ->
            val bytes = response.body?.bytes() ?: ByteArray(0)
            val charset = opt.optString("charset").takeIf { it.isNotEmpty() }
                ?: response.body?.contentType()?.charset()?.name()
                ?: "UTF-8"
            val content = runCatching { String(bytes, charset(charset)) }
                .getOrDefault(String(bytes, Charsets.UTF_8))
            val headerObj = JSONObject()
            response.headers.names().forEach { name ->
                val value = response.headers.values(name).joinToString("; ")
                headerObj.put(name, value)
                headerObj.put(name.lowercase(), value)
            }
            return JSONObject()
                .put("content", content)
                .put("headers", headerObj)
                .put("code", response.code)
                .put("statusCode", response.code)
                .put("url", response.request.url.toString())
                .toString()
        }
    }

    /**
     * catvod `aesX(mode, encrypt, input, key, iv, outBase64)`:
     * mode like `AES/CBC/PKCS5Padding`; encrypted input is base64.
     */
    private fun hostAes(args: JSONObject): String {
        val mode = args.optString("mode", "AES/CBC/PKCS5Padding")
        val encrypt = args.optBoolean("encrypt", false)
        val input = args.optString("input")
        val key = args.optString("key")
        val iv = args.optString("iv")
        val outBase64 = args.optBoolean("outBase64", true)
        val algorithm = mode.substringBefore('/').uppercase()
            .let { if (it == "DESEDE" || it == "3DES") "DESede" else it }
        val cipher = Cipher.getInstance(mode)
        val keySpec = SecretKeySpec(key.toByteArray(Charsets.UTF_8), algorithm)
        val ivSpec = if (iv.isNotEmpty() && !mode.contains("/ECB/", ignoreCase = true)) {
            IvParameterSpec(iv.toByteArray(Charsets.UTF_8))
        } else {
            null
        }
        cipher.init(if (encrypt) Cipher.ENCRYPT_MODE else Cipher.DECRYPT_MODE, keySpec, ivSpec)
        val inputBytes = if (encrypt) {
            input.toByteArray(Charsets.UTF_8)
        } else {
            runCatching { Base64.decode(input, Base64.DEFAULT) }
                .getOrDefault(input.toByteArray(Charsets.UTF_8))
        }
        val out = cipher.doFinal(inputBytes)
        return if (encrypt && outBase64) {
            Base64.encodeToString(out, Base64.NO_WRAP)
        } else {
            String(out, Charsets.UTF_8)
        }
    }

    private fun md5(text: String): String =
        MessageDigest.getInstance("MD5").digest(text.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    companion object {
        private const val UA =
            "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"

        /** Host globals drpy/catvod scripts expect, over __hostCall. */
        private val SHIM = """
            globalThis.__host = function (name, args) {
              var raw = __hostCall(name, JSON.stringify(args || {}));
              var out = JSON.parse(raw || '{}');
              if (out && out.error) throw new Error(out.error);
              return out;
            };
            globalThis.console = {
              log: function () { __host('log', {msg: Array.prototype.join.call(arguments, ' ')}); },
              info: function () { __host('log', {msg: Array.prototype.join.call(arguments, ' ')}); },
              warn: function () { __host('log', {msg: Array.prototype.join.call(arguments, ' ')}); },
              error: function () { __host('log', {msg: Array.prototype.join.call(arguments, ' ')}); },
              debug: function () {}
            };
            globalThis.print = globalThis.console.log;
            globalThis.local = {
              get: function (key, def) {
                var v = __host('localGet', {key: String(key)}).value;
                return (v === null || v === undefined) ? (def === undefined ? '' : def) : v;
              },
              set: function (key, value) { __host('localSet', {key: String(key), value: String(value)}); },
              delete: function (key) { __host('localDelete', {key: String(key)}); },
              getItem: function (key) { var v = this.get(key, null); return v; },
              setItem: function (key, value) { this.set(key, value); },
              removeItem: function (key) { this.delete(key); }
            };
            globalThis.localStorage = globalThis.local;
            globalThis.req = function (url, opt) {
              opt = opt || {};
              var res = __host('req', {url: String(url), opt: opt});
              if (opt.withHeaders || opt.withStatusCode) return res;
              return res.content;
            };
            globalThis.fetch = async function (url, opt) {
              opt = opt || {};
              var res = __host('req', {url: String(url), opt: opt});
              return {
                status: res.code,
                ok: res.code >= 200 && res.code < 300,
                url: res.url,
                headers: { get: function (n) { return res.headers[String(n).toLowerCase()] || null; } },
                text: async function () { return res.content; },
                json: async function () { return JSON.parse(res.content); }
              };
            };
            globalThis.setTimeout = function (fn, ms) {
              var args = Array.prototype.slice.call(arguments, 2);
              __host('sleep', {ms: Math.min(Number(ms) || 0, 3000)});
              if (typeof fn === 'function') fn.apply(null, args);
              return 0;
            };
            globalThis.clearTimeout = function () {};
            globalThis.setInterval = function () { return 0; };
            globalThis.clearInterval = function () {};
            globalThis.md5X = function (text) { return __host('md5', {text: String(text)}).value; };
            globalThis.base64Encode = function (text) { return __host('base64Encode', {text: String(text)}).value; };
            globalThis.base64Decode = function (text) { return __host('base64Decode', {text: String(text)}).value; };
            globalThis.btoa = globalThis.base64Encode;
            globalThis.atob = globalThis.base64Decode;
            globalThis.aesX = function (mode, encrypt, input, key, iv, outBase64) {
              return __host('aes', {mode: String(mode), encrypt: !!encrypt, input: String(input),
                key: String(key), iv: iv ? String(iv) : '', outBase64: outBase64 !== false}).value;
            };
            if (typeof globalThis.URL === 'undefined') {
              globalThis.URL = function (url, base) {
                var full = String(url);
                if (base && !/^[a-z][a-z0-9+.-]*:/i.test(full)) {
                  var b = String(base);
                  if (full.indexOf('//') === 0) full = b.split(':')[0] + ':' + full;
                  else if (full.charAt(0) === '/') full = b.replace(/^([a-z][a-z0-9+.-]*:\/\/[^\/]+).*/i, '$1') + full;
                  else full = b.replace(/[^\/]*$/, '') + full;
                }
                var m = full.match(/^([a-z][a-z0-9+.-]*:)\/\/([^\/:?#]+)(?::(\d+))?([^?#]*)(\?[^#]*)?(#.*)?$/i);
                if (!m) throw new Error('Invalid URL: ' + full);
                this.href = full;
                this.protocol = m[1];
                this.hostname = m[2];
                this.port = m[3] || '';
                this.host = this.hostname + (this.port ? ':' + this.port : '');
                this.pathname = m[4] || '/';
                this.search = m[5] || '';
                this.hash = m[6] || '';
                this.origin = this.protocol + '//' + this.host;
                var params = {};
                this.search.replace(/^\?/, '').split('&').forEach(function (pair) {
                  if (!pair) return;
                  var i = pair.indexOf('=');
                  params[decodeURIComponent(i < 0 ? pair : pair.slice(0, i))] =
                    i < 0 ? '' : decodeURIComponent(pair.slice(i + 1).replace(/\+/g, ' '));
                });
                this.searchParams = {
                  get: function (k) { return k in params ? params[k] : null; },
                  has: function (k) { return k in params; },
                  set: function (k, v) { params[k] = String(v); },
                  toString: function () {
                    return Object.keys(params).map(function (k) {
                      return encodeURIComponent(k) + '=' + encodeURIComponent(params[k]);
                    }).join('&');
                  }
                };
              };
              globalThis.URL.prototype.toString = function () { return this.href; };
            }
            if (typeof globalThis.URLSearchParams === 'undefined') {
              globalThis.URLSearchParams = function (init) {
                this._p = {};
                var self = this;
                if (typeof init === 'string') {
                  init.replace(/^\?/, '').split('&').forEach(function (pair) {
                    if (!pair) return;
                    var i = pair.indexOf('=');
                    self._p[decodeURIComponent(i < 0 ? pair : pair.slice(0, i))] =
                      i < 0 ? '' : decodeURIComponent(pair.slice(i + 1).replace(/\+/g, ' '));
                  });
                } else if (init && typeof init === 'object') {
                  Object.keys(init).forEach(function (k) { self._p[k] = String(init[k]); });
                }
              };
              globalThis.URLSearchParams.prototype.get = function (k) { return k in this._p ? this._p[k] : null; };
              globalThis.URLSearchParams.prototype.has = function (k) { return k in this._p; };
              globalThis.URLSearchParams.prototype.set = function (k, v) { this._p[k] = String(v); };
              globalThis.URLSearchParams.prototype.append = function (k, v) { this._p[k] = String(v); };
              globalThis.URLSearchParams.prototype.toString = function () {
                var p = this._p;
                return Object.keys(p).map(function (k) {
                  return encodeURIComponent(k) + '=' + encodeURIComponent(p[k]);
                }).join('&');
              };
            }
        """.trimIndent()

        /** Normalizes the three script shapes and bridges actions. */
        private val SETUP = """
            if (typeof globalThis.__spiderObj === 'undefined' &&
                typeof globalThis.__jsEvalReturn === 'function') {
              globalThis.__spiderObj = globalThis.__jsEvalReturn();
            }
            globalThis.__spiderFn = function (name) {
              var sp = globalThis.__spiderObj;
              if (sp && typeof sp[name] === 'function') return sp[name].bind(sp);
              if (typeof globalThis[name] === 'function') return globalThis[name];
              return null;
            };
            globalThis.__initSpider = async function (ext) {
              var fn = __spiderFn('init');
              if (!fn) return '';
              var arg = ext;
              if (typeof ext === 'string' && ext.trim().charAt(0) === '{') {
                try { arg = JSON.parse(ext); } catch (e) {}
              }
              await fn(arg);
              return '';
            };
            globalThis.__dispatch = async function (action, argsJson) {
              var args = JSON.parse(argsJson || '{}');
              var result;
              if (action === 'home') {
                var fn = __spiderFn('home');
                if (!fn) throw new Error('JS 脚本没有 home 入口');
                result = await fn(true);
                var vodFn = __spiderFn('homeVod');
                if (vodFn) {
                  try {
                    var vod = await vodFn();
                    var homeObj = typeof result === 'string' ? JSON.parse(result || '{}') : (result || {});
                    var vodObj = typeof vod === 'string' ? JSON.parse(vod || '{}') : (vod || {});
                    if ((!homeObj.list || !homeObj.list.length) && vodObj.list) homeObj.list = vodObj.list;
                    result = homeObj;
                  } catch (e) {}
                }
              } else if (action === 'homeVideo') {
                var fn2 = __spiderFn('homeVod');
                result = fn2 ? await fn2() : '';
              } else if (action === 'category') {
                var extend = {};
                if (args.ext) { try { extend = JSON.parse(args.ext); } catch (e) {} }
                result = await __spiderFn('category')(args.tid || '', args.pg || '1', true, extend);
              } else if (action === 'detail') {
                var detailFn = __spiderFn('detail');
                if (detailFn) {
                  result = await detailFn(args.ids || '');
                } else {
                  var detailContentFn = __spiderFn('detailContent');
                  if (!detailContentFn) throw new Error('JS 脚本没有 detail 入口');
                  result = await detailContentFn([args.ids || '']);
                }
              } else if (action === 'search') {
                result = await __spiderFn('search')(args.wd || '', false, args.pg || '1');
              } else if (action === 'play') {
                result = await __spiderFn('play')(args.flag || '', args.id || '', []);
              } else {
                throw new Error('unknown spider action ' + action);
              }
              if (result === null || result === undefined) return '';
              return typeof result === 'string' ? result : JSON.stringify(result);
            };
        """.trimIndent()
    }
}
