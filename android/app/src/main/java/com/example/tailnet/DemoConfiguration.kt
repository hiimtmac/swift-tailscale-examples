package com.example.tailnet

import android.content.Context
import org.json.JSONObject

/** Read from private storage; auth keys and node state never enter Android backup. */
data class DemoConfiguration(val authKey: String, val servers: List<String>) {
    companion object {
        fun load(context: Context): DemoConfiguration {
            val file = context.noBackupFilesDir.resolve("demo-config.json")
            if (!file.isFile) return DemoConfiguration("", emptyList())
            val json = JSONObject(file.readText())
            val urls = json.getJSONArray("serverURLs")
            val servers = (0 until urls.length()).map { urls.getString(it) }
            return DemoConfiguration(json.optString("clientAuthKey"), servers)
        }
    }
}
