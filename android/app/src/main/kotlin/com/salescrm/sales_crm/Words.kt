package com.salescrm.sales_crm

import android.content.Context
import org.json.JSONObject
import java.io.File

/** The word in the language picked in the app, which keeps the choice in this file (lib/words.dart). */
fun Context.tr(ar: String, en: String): String = try {
    val kept = File(noBackupFilesDir, "language.json").readText()
    if (JSONObject(kept).optString("language") == "en") en else ar
} catch (e: Exception) {
    ar
}
