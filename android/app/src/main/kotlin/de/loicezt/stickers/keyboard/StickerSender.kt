package de.loicezt.stickers.keyboard

import android.content.ClipDescription
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import androidx.core.content.FileProvider
import androidx.core.view.inputmethod.EditorInfoCompat
import androidx.core.view.inputmethod.InputConnectionCompat
import androidx.core.view.inputmethod.InputContentInfoCompat
import java.io.File
import java.util.UUID

private const val WHATSAPP_STICKER = "image/webp.wasticker"
private const val WEBP = "image/webp"
private const val PNG = "image/png"

/** Gives the apps that stickers are sent to access to them. */
class StickerFileProvider : FileProvider() {
    // FileProvider only knows usual file extensions.
    override fun getType(uri: Uri): String? =
        if (uri.lastPathSegment?.endsWith(WASTICKER_EXTENSION) == true) WHATSAPP_STICKER else super.getType(uri)

    companion object {
        const val WASTICKER_EXTENSION = ".wasticker"
    }
}

object StickerSender {
    /** The type to send a sticker as to an app that accepts [accepted], or null if it doesn't take any. */
    fun chooseType(accepted: Array<String>): String? = when {
        // WhatsApp shows these as stickers, and other images as pictures.
        WHATSAPP_STICKER in accepted -> WHATSAPP_STICKER
        WEBP in accepted -> WEBP
        "image/*" in accepted || "*/*" in accepted -> WEBP
        PNG in accepted -> PNG
        else -> null
    }

    /** Creates the file to send [source] as [type], outside of the main thread. */
    fun prepare(context: Context, source: File, type: String): File {
        val directory = File(context.cacheDir, "keyboard")
        directory.mkdirs()
        // Apps have read the previous ones by now.
        val outdated = System.currentTimeMillis() - 10 * 60 * 1000
        directory.listFiles()?.filter { it.lastModified() < outdated }?.forEach { it.delete() }

        val name = UUID.randomUUID().toString()
        if (type == PNG) {
            val file = File(directory, "$name.png")
            val bitmap = checkNotNull(BitmapFactory.decodeFile(source.path)) { "Couldn't decode the sticker" }
            file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
            return file
        }
        val extension = if (type == WHATSAPP_STICKER) StickerFileProvider.WASTICKER_EXTENSION else ".webp"
        return source.copyTo(File(directory, name + extension))
    }

    /** Returns whether the app accepted the [file] made by [prepare]. */
    fun send(
        context: Context,
        file: File,
        type: String,
        connection: InputConnection,
        editorInfo: EditorInfo,
    ): Boolean {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.keyboard", file)
        return InputConnectionCompat.commitContent(
            connection,
            editorInfo,
            InputContentInfoCompat(uri, ClipDescription("Sticker", arrayOf(type)), null),
            InputConnectionCompat.INPUT_CONTENT_GRANT_READ_URI_PERMISSION,
            null,
        )
    }

    fun acceptedTypes(editorInfo: EditorInfo): Array<String> = EditorInfoCompat.getContentMimeTypes(editorInfo)
}
