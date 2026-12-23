package com.khaledzaid.mijwiz

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

/**
 * «أغانيي»: songs picked from the phone stay where they are (no copy, the
 * app keeps permission to read them), and pictures picked from the gallery
 * are copied small into the app.
 */
object MijPick {
    const val REQ_AUDIO = 4803
    const val REQ_IMAGE = 4804
    const val REQ_VIDEO = 4805

    fun videoIntent() = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = "video/*"
    }

    /** A picked video stays where it is; returns its content link. */
    fun readVideo(a: Activity, data: Intent?): String? {
        val uri = data?.data ?: return null
        try {
            a.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: Exception) {
        }
        return uri.toString()
    }

    fun audioIntent() = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = "audio/*"
        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
    }

    fun imageIntent() = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = "image/*"
    }

    /** The picked songs: uri, title, artist, album, duration and a picture if the file has one. */
    fun readAudio(a: Activity, data: Intent?): List<Map<String, Any?>> {
        val uris = mutableListOf<Uri>()
        data?.clipData?.let { c -> for (i in 0 until c.itemCount) uris.add(c.getItemAt(i).uri) }
        if (uris.isEmpty()) data?.data?.let { uris.add(it) }
        val out = mutableListOf<Map<String, Any?>>()
        for (uri in uris) {
            try {
                a.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: Exception) {
            }
            var name: String? = null
            try {
                a.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                    if (c.moveToFirst()) name = c.getString(0)
                }
            } catch (_: Exception) {
            }
            var title: String? = null
            var artist: String? = null
            var album: String? = null
            var dur: Long? = null
            var art: String? = null
            val mmr = MediaMetadataRetriever()
            try {
                mmr.setDataSource(a, uri)
                title = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
                artist = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                album = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                dur = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                mmr.embeddedPicture?.let { bytes ->
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.let { art = saveSmall(a, it) }
                }
            } catch (_: Exception) {
            } finally {
                try {
                    mmr.release()
                } catch (_: Exception) {
                }
            }
            out.add(
                mapOf(
                    "uri" to uri.toString(),
                    "title" to (title?.takeIf { it.isNotBlank() } ?: name?.substringBeforeLast('.') ?: "أغنية"),
                    "artist" to artist,
                    "album" to album,
                    "durationMs" to dur,
                    "art" to art,
                ),
            )
        }
        return out
    }

    /** A picked picture, copied small into the app; returns its path. */
    fun readImage(a: Activity, data: Intent?): String? {
        val uri = data?.data ?: return null
        return try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            a.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
            var sample = 1
            while (opts.outWidth / sample > 2048 || opts.outHeight / sample > 2048) sample *= 2
            val bmp = a.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            } ?: return null
            saveSmall(a, bmp)
        } catch (_: Exception) {
            null
        }
    }

    /** Saves a PNG in the gallery (Pictures/MijWiz); true if it worked. */
    fun saveImage(c: Context, bytes: ByteArray, name: String): Boolean {
        return try {
            if (android.os.Build.VERSION.SDK_INT >= 29) {
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, "$name.png")
                    put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(android.provider.MediaStore.Images.Media.RELATIVE_PATH, android.os.Environment.DIRECTORY_PICTURES + "/MijWiz")
                    put(android.provider.MediaStore.Images.Media.IS_PENDING, 1)
                }
                val r = c.contentResolver
                val uri = r.insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return false
                r.openOutputStream(uri)?.use { it.write(bytes) }
                values.clear()
                values.put(android.provider.MediaStore.Images.Media.IS_PENDING, 0)
                r.update(uri, values, null, null)
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    /** Square-cropped, at most 1024 px, saved as JPEG in the app's files. */
    private fun saveSmall(c: Context, src: Bitmap): String {
        val side = minOf(src.width, src.height)
        val sq = Bitmap.createBitmap(src, (src.width - side) / 2, (src.height - side) / 2, side, side)
        val size = minOf(side, 1024)
        val out = if (size == side) sq else Bitmap.createScaledBitmap(sq, size, size, true)
        val dir = File(c.filesDir, "my_images").apply { mkdirs() }
        val f = File(dir, "${UUID.randomUUID()}.jpg")
        FileOutputStream(f).use { out.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        return f.absolutePath
    }
}
