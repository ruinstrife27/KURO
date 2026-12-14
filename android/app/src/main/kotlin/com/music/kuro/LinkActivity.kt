package com.music.kuro

import android.app.Activity
import android.content.Intent
import android.os.Bundle

// Takes a tapped YouTube Music link, or text shared to KURO, and hands it to
// the app's own screen in KURO's task. Another app may start this one inside
// its own task; starting the main screen from here keeps a single KURO, so the
// player that shares its engine with the playback service is never doubled.
class LinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = MainActivity.linkFrom(intent)
        if (text != null) {
            startActivity(
                Intent(this, MainActivity::class.java).apply {
                    action = MainActivity.ACTION_OPEN_LINK
                    putExtra(MainActivity.EXTRA_LINK, text)
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP,
                    )
                },
            )
        }
        finish()
    }
}
