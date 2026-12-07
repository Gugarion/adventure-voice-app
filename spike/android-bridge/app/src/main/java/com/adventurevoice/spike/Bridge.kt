package com.adventurevoice.spike

/** The door into the shared Swift rules: an intent goes in as JSON, the new state comes back as JSON. */
object Bridge {
    init { System.loadLibrary("AdventureBridge") }

    @JvmStatic external fun send(intent: String): String
}
