package com.salescrm.sales_crm

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import androidx.core.content.IntentCompat
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.util.zip.ZipInputStream
import kotlin.concurrent.thread

/**
 * Reads a chat that WhatsApp exported, on its own or in a zip with its media, and opens the app
 * on it. What was shared can only be read as long as this screen is there.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val shared = intent
        thread {
            val chats = try {
                streams(shared).mapNotNull(::read)
            } catch (e: Exception) {
                Log.w("ShareActivity", e)
                emptyList()
            }
            runOnUiThread { hand(chats) }
        }
    }

    private fun hand(chats: List<Map<String, String>>) {
        // Nothing readable is told of as well.
        AppEngine.shared.addAll(chats.ifEmpty { listOf(mapOf("name" to "", "text" to "")) })
        AppEngine.channel?.invokeMethod("shared", null)
        packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
        finish()
    }

    private fun streams(from: Intent): List<Uri> = (
        if (from.action == Intent.ACTION_SEND_MULTIPLE) {
            IntentCompat.getParcelableArrayListExtra(from, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
        } else {
            listOfNotNull(IntentCompat.getParcelableExtra(from, Intent.EXTRA_STREAM, Uri::class.java))
        }
        ).filter { it.scheme == "content" && it.authority?.startsWith(packageName) != true }

    private fun read(uri: Uri): Map<String, String>? {
        val name = nameOf(uri)
        val mime = contentResolver.getType(uri).orEmpty()
        val zip = name.endsWith(".zip", true) || mime.contains("zip")
        if (!zip && !name.endsWith(".txt", true) && !mime.startsWith("text/")) return null
        val input = contentResolver.openInputStream(uri) ?: return null
        return input.use {
            if (!zip) return@use mapOf("name" to name, "text" to text(it))
            val files = ZipInputStream(it)
            generateSequence { files.nextEntry }
                .firstOrNull { entry -> entry.name.endsWith(".txt", true) }
                ?.let { entry ->
                    // On an iPhone the text in it has no name of its own.
                    val own = entry.name.substringAfterLast('/')
                    mapOf("name" to if (own.startsWith("_")) name else own, "text" to text(files))
                }
        }
    }

    private fun nameOf(uri: Uri): String =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: uri.lastPathSegment.orEmpty()

    private fun text(input: InputStream): String {
        val out = ByteArrayOutputStream()
        val part = ByteArray(64 * 1024)
        while (true) {
            val n = input.read(part)
            if (n < 0) break
            out.write(part, 0, n)
            check(out.size() < 30_000_000) { "too large" }
        }
        return out.toString("UTF-8")
    }
}
