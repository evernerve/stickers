package de.loicezt.stickers

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Finds the subject of images on the device, with a model that Google Play services download on first use. */
object BackgroundRemoval {
    /** The model is still being downloaded, so it should work later. */
    class ModelUnavailableException(cause: Throwable) : Exception(cause)

    class NoSubjectException : Exception("No subject found")

    /** Writes the subject of [source] to [target] as PNG of the same size, with a transparent background. */
    suspend fun removeBackground(source: File, target: File) {
        val bitmap = withContext(Dispatchers.IO) { BitmapFactory.decodeFile(source.path) }
            ?: throw IOException("Couldn't decode the image")
        val foreground = findForeground(bitmap)
        withContext(Dispatchers.IO) {
            target.outputStream().use { foreground.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }

    private suspend fun findForeground(bitmap: Bitmap): Bitmap {
        val options = SubjectSegmenterOptions.Builder().enableForegroundBitmap().build()
        val segmenter = SubjectSegmentation.getClient(options)
        try {
            return suspendCancellableCoroutine { continuation ->
                segmenter.process(InputImage.fromBitmap(bitmap, 0))
                    .addOnSuccessListener { result ->
                        val foreground = result.foregroundBitmap
                        if (foreground != null) continuation.resume(foreground)
                        else continuation.resumeWithException(NoSubjectException())
                    }
                    .addOnFailureListener { error ->
                        val isUnavailable = error is MlKitException && error.errorCode == MlKitException.UNAVAILABLE
                        continuation.resumeWithException(
                            if (isUnavailable) ModelUnavailableException(error) else error
                        )
                    }
            }
        } finally {
            segmenter.close()
        }
    }
}
