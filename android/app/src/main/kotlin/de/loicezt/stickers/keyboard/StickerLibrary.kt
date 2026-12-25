package de.loicezt.stickers.keyboard

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.pow

/** A sticker as shown by the keyboard. */
class KeyboardSticker(
    /** Path relative to the directory of the packs. */
    val path: String,
    val file: File,
    val emojis: List<String>,
)

class KeyboardPack(val title: String, val icon: File?, val isAnimated: Boolean, val stickers: List<KeyboardSticker>)

/** Reads the packs that the Flutter side of the app stores, see `StickerPack.toJson`. */
class StickerLibrary(context: Context) {
    // What getApplicationDocumentsDirectory returns in Flutter.
    private val packsDir = File(context.getDir("flutter", Context.MODE_PRIVATE), "packs")
    private val packsFile = File(packsDir, "packs.json")

    /** Changes whenever the packs do. */
    val version: Long get() = packsFile.lastModified()

    fun readPacks(): List<KeyboardPack> {
        if (!packsFile.exists()) return emptyList()
        return JSONArray(packsFile.readText()).objects().map { pack ->
            val stickers = pack.getJSONArray("stickers").objects().map { sticker ->
                val path = sticker.getString("source")
                val emojis = sticker.optJSONArray("emojis")
                KeyboardSticker(path, resolve(path), List(emojis?.length() ?: 0) { emojis!!.getString(it) })
            }
            val icon = if (pack.isNull("trayIcon")) null else resolve(pack.getString("trayIcon"))
            KeyboardPack(
                pack.getString("title"),
                icon ?: stickers.firstOrNull()?.file,
                pack.optBoolean("animated"),
                stickers,
            )
        }.filter { it.stickers.isNotEmpty() }
    }

    // Older versions stored absolute paths.
    private fun resolve(path: String) = if (path.startsWith("/")) File(path) else File(packsDir, path)

    private fun JSONArray.objects(): List<JSONObject> = List(length()) { getJSONObject(it) }
}

/** Remembers how often stickers are sent from the keyboard, with older uses counting less and less. */
class StickerUsage(context: Context) {
    private val preferences = context.getSharedPreferences("keyboard_usage", Context.MODE_PRIVATE)

    fun add(sticker: KeyboardSticker) {
        val now = System.currentTimeMillis()
        preferences.edit().putString(sticker.path, "${score(sticker.path, now) + 1} $now").apply()
    }

    /** The [count] most used of [stickers], starting with the most used one. */
    fun mostUsed(stickers: List<KeyboardSticker>, count: Int): List<KeyboardSticker> {
        val now = System.currentTimeMillis()
        return stickers.map { it to score(it.path, now) }
            .filter { it.second > 0 }
            .sortedByDescending { it.second }
            .take(count)
            .map { it.first }
    }

    private fun score(path: String, now: Long): Double {
        val (score, time) = preferences.getString(path, null)?.split(" ") ?: return 0.0
        return score.toDouble() * 0.5.pow((now - time.toLong()).coerceAtLeast(0) / HALF_LIFE_MS)
    }

    private companion object {
        const val HALF_LIFE_MS = 14 * 24 * 60 * 60 * 1000.0
    }
}

/** [emoji] without skin tone and variation selectors, so that all its variants are treated as the same one. */
fun normalizeEmoji(emoji: String): String = buildString {
    emoji.codePoints().forEach { if (it != 0xFE0F && it != 0xFE0E && it !in 0x1F3FB..0x1F3FF) appendCodePoint(it) }
}
