package com.khaledzaid.mijwiz

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Appears as "MijWiz" in other apps' share menus. It hands the shared text
 * (usually a playlist link) to MijWiz, which opens the import screen.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = listOfNotNull(
            intent?.getStringExtra(Intent.EXTRA_SUBJECT),
            intent?.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(),
        ).joinToString("\n").trim()
        if (text.isNotEmpty()) {
            SharedText.pending = text
            val open = Intent(this, MainActivity::class.java).apply {
                action = SharedText.ACTION
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
            }
            startActivity(open)
        }
        finish()
    }
}

object SharedText {
    const val ACTION = "com.khaledzaid.mijwiz.IMPORT"

    @Volatile
    var pending: String? = null
}
