package com.targetmathematics.target_note_app

import android.content.Context
import android.graphics.BitmapFactory
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File

internal object OfflineText {
    @Synchronized fun read(context: Context, png: ByteArray): String {
        val root = File(context.noBackupFilesDir, "text-v1")
        val dir = File(root, "tessdata").also { it.mkdirs() }
        for (name in listOf("eng.traineddata", "mya.traineddata")) {
            val model = File(dir, name)
            if (!model.isFile) {
                val part = File(dir, "$name.part")
                context.assets.open("tessdata/$name").use { input ->
                    part.outputStream().use { input.copyTo(it) }
                }
                check(part.renameTo(model))
            }
        }
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true; inSampleSize = 1 }
        BitmapFactory.decodeByteArray(png, 0, png.size, opts)
        require(opts.outWidth > 0 && opts.outHeight > 0)
        opts.inJustDecodeBounds = false
        while (maxOf(opts.outWidth, opts.outHeight) / opts.inSampleSize > 3072) opts.inSampleSize *= 2
        val image = requireNotNull(BitmapFactory.decodeByteArray(png, 0, png.size, opts))
        val ocr = TessBaseAPI()
        try {
            check(ocr.init(root.path, "eng+mya")) { "Offline language data missing." }
            ocr.pageSegMode = TessBaseAPI.PageSegMode.PSM_SINGLE_BLOCK
            ocr.setImage(image)
            return ocr.getUTF8Text()?.trim().orEmpty()
        } finally {
            image.recycle()
            ocr.recycle()
        }
    }
}
