package com.phosphor.hud

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKeys
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

object SnapshotStore {
    private const val PREFS = "phosphor"

    fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun paired(context: Context): Boolean = token(context) != null && !demo(context)

    fun demo(context: Context) = prefs(context).getBoolean("demo", false)

    /** Pairing token. Encrypted at rest. A leftover plaintext copy is moved once, then deleted. */
    fun token(context: Context): String? {
        val secure = secrets(context).getString("token", null)?.takeIf { it.isNotEmpty() }
        if (secure != null) return secure
        val legacy = prefs(context).getString("token", null)?.takeIf { it.isNotEmpty() } ?: return null
        secrets(context).edit().putString("token", legacy).apply()
        prefs(context).edit().remove("token").apply()
        return legacy
    }

    private fun secrets(context: Context): SharedPreferences {
        val alias = MasterKeys.getOrCreate(MasterKeys.AES256_GCM_SPEC)
        return EncryptedSharedPreferences.create(
            "phosphor-secret",
            alias,
            context,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )
    }

    fun host(context: Context) = prefs(context).getString("host", "") ?: ""

    fun port(context: Context) = prefs(context).getInt("port", 47321)

    fun language(context: Context) = prefs(context).getString("language", "system") ?: "system"

    fun theme(context: Context) = prefs(context).getString("theme", "clean") ?: "clean"

    fun load(context: Context): PhoneSnapshot? {
        val raw = prefs(context).getString("snapshot", null) ?: return null
        return runCatching { SnapshotJson.parse(raw) }.getOrNull()
    }

    fun setLanguage(context: Context, value: String) {
        prefs(context).edit().putString("language", value).apply()
    }

    fun setTheme(context: Context, value: String) {
        prefs(context).edit().putString("theme", value).apply()
    }

    fun setDemo(context: Context, on: Boolean) {
        val edit = prefs(context).edit().putBoolean("demo", on)
        if (on) {
            val raw = context.assets.open("demo-snapshot.json").bufferedReader().readText()
            edit.putString("snapshot", raw)
        }
        edit.apply()
    }

    fun forget(context: Context) {
        prefs(context).edit().remove("token").remove("host").remove("snapshot").putBoolean("demo", false).apply()
        secrets(context).edit().remove("token").apply()
    }

    fun pair(context: Context, host: String, port: Int, code: String) {
        val body = JSONObject().put("code", code).toString()
        val text = http("http://$host:$port/v1/pair", "POST", body, null)
        val token = JSONObject(text).getString("token")
        prefs(context).edit()
            .putString("host", host.trim())
            .putInt("port", port)
            .remove("token")
            .putBoolean("demo", false)
            .apply()
        secrets(context).edit().putString("token", token).apply()
        refresh(context)
    }

    fun rankLine(korea: Boolean): String {
        return try {
            val conn = (URL("https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/rank-data/rank.json").openConnection() as HttpURLConnection)
            conn.instanceFollowRedirects = true
            conn.setRequestProperty("User-Agent", "Phosphor")
            conn.connectTimeout = 8000
            conn.readTimeout = 8000
            val text = conn.inputStream.bufferedReader().readText()
            val root = JSONObject(text)
            val built = root.optString("builtAt")
            val asOf = built.split("-").let { p ->
                if (p.size == 3) "${p[1].trimStart('0')}/${p[2].trimStart('0')}" else built
            }
            val slice = root.optJSONObject("korea")
            val ready = slice?.optBoolean("ready") == true
            if (korea && !ready) {
                "한국 순위 준비 중 · 순위 기준일 $asOf · 조회 ${slice?.optInt("lookedUp") ?: 0}/${root.optInt("worldAuthors")}"
            } else {
                "개인 수치 확인 불가 · 순위 기준일 $asOf"
            }
        } catch (_: Exception) {
            "순위 확인 불가"
        }
    }

    fun updateStatus(context: Context): String {
        return try {
            val conn = (URL("https://api.github.com/repos/nirvanasangsara-AI/phosphor-hud/releases/latest").openConnection() as HttpURLConnection)
            conn.setRequestProperty("User-Agent", "Phosphor")
            conn.setRequestProperty("Accept", "application/vnd.github+json")
            conn.connectTimeout = 8000
            conn.readTimeout = 8000
            val text = conn.inputStream.bufferedReader().readText()
            val tag = JSONObject(text).optString("tag_name").removePrefix("v")
            if (newer(tag, BuildConfig.VERSION_NAME)) context.getString(R.string.update_available, tag)
            else context.getString(R.string.update_current)
        } catch (_: Exception) {
            context.getString(R.string.update_failed)
        }
    }

    private fun newer(latest: String, current: String): Boolean {
        val a = latest.split(".").map { it.toIntOrNull() ?: 0 }
        val b = current.split(".").map { it.toIntOrNull() ?: 0 }
        val n = maxOf(a.size, b.size)
        for (i in 0 until n) {
            val x = a.getOrElse(i) { 0 }
            val y = b.getOrElse(i) { 0 }
            if (x != y) return x > y
        }
        return false
    }

    fun refresh(context: Context) {
        if (demo(context)) {
            setDemo(context, true)
            return
        }
        val token = token(context) ?: return
        val host = host(context)
        if (host.isEmpty()) return
        val text = http("http://$host:${port(context)}/v1/snapshot", "GET", null, token)
        prefs(context).edit().putString("snapshot", text).apply()
    }

    private fun http(url: String, method: String, body: String?, token: String?): String {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            instanceFollowRedirects = false
            connectTimeout = 4000
            readTimeout = 8000
            requestMethod = method
            setRequestProperty("Accept", "application/json")
            if (token != null) setRequestProperty("Authorization", "Bearer $token")
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
        }
        if (body != null) conn.outputStream.use { it.write(body.toByteArray()) }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val text = stream?.bufferedReader()?.readText().orEmpty()
        if (code !in 200..299) error("HTTP $code")
        return text
    }
}
