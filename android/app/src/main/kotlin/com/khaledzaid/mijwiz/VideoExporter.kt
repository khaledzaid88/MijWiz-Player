package com.khaledzaid.mijwiz

import android.content.ContentValues
import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.MediaStore
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Makes MP4 videos for social media: frames drawn by Flutter are uploaded as
 * GL textures to the encoder's input surface (H.264 or H.265), the song's
 * segment is decoded, resampled to 48 kHz stereo and encoded as AAC, and the
 * file is rewritten with the index ("moov") first, as platforms prefer.
 * Everything runs on one worker thread (the GL context lives there).
 */
class VideoExporter(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "mijwiz/video")
    private val thread = HandlerThread("mijwiz-video").apply { start() }
    private val worker = Handler(thread.looper)
    private val main = Handler(Looper.getMainLooper())

    private var job: Job? = null
    private var audio: EncodedAudio? = null

    init {
        channel.setMethodCallHandler { call, result ->
            fun run(block: () -> Any?) {
                worker.post {
                    try {
                        val v = block()
                        main.post { result.success(v) }
                    } catch (e: Throwable) {
                        main.post { result.error("video", e.message ?: e.toString(), null) }
                    }
                }
            }
            when (call.method) {
                "caps" -> run { mapOf("hevc" to hasEncoder(MediaFormat.MIMETYPE_VIDEO_HEVC)) }
                "prepareAudio" -> {
                    val path = call.argument<String>("path")!!
                    val startMs = call.argument<Number>("startMs")!!.toLong()
                    val durMs = call.argument<Number>("durMs")!!.toLong()
                    val fps = call.argument<Int>("fps")!!
                    val encode = call.argument<Boolean>("encode") == true
                    val fadeInMs = call.argument<Number>("fadeInMs")?.toLong() ?: 0L
                    val fadeOutMs = call.argument<Number>("fadeOutMs")?.toLong() ?: 0L
                    run { prepareAudio(path, startMs, durMs, fps, encode, fadeInMs, fadeOutMs) }
                }
                "prepareAudioParts" -> {
                    @Suppress("UNCHECKED_CAST")
                    val parts = call.argument<List<Map<String, Any?>>>("parts")!!
                    val fps = call.argument<Int>("fps")!!
                    val encode = call.argument<Boolean>("encode") == true
                    run { prepareAudioParts(parts, fps, encode) }
                }
                "begin" -> {
                    val w = call.argument<Int>("width")!!
                    val h = call.argument<Int>("height")!!
                    val fps = call.argument<Int>("fps")!!
                    val bitrate = call.argument<Int>("bitrate")!!
                    val hevc = call.argument<Boolean>("hevc") == true
                    run {
                        job?.release()
                        val j = Job(w, h, fps, bitrate, hevc, audio)
                        job = j
                        mapOf("width" to j.width, "height" to j.height)
                    }
                }
                "frame" -> {
                    val rgba = call.argument<ByteArray>("rgba")!!
                    val index = call.argument<Int>("index")!!
                    run {
                        job!!.frame(rgba, index)
                        null
                    }
                }
                "finish" -> {
                    val name = call.argument<String>("name") ?: "MijWiz"
                    run { finish(name) }
                }
                // The studio: the whole song's loudness for picking the part.
                "waveform" -> {
                    val path = call.argument<String>("path")!!
                    val buckets = call.argument<Int>("buckets") ?: 200
                    run { waveform(path, buckets) }
                }
                // A frame of a background video, as JPEG, and its length.
                "videoFrame" -> {
                    val path = call.argument<String>("path")!!
                    val ms = call.argument<Number>("ms")!!.toLong()
                    val maxW = call.argument<Int>("maxW") ?: 720
                    run { videoFrame(path, ms, maxW) }
                }
                "videoInfo" -> {
                    val path = call.argument<String>("path")!!
                    run { videoInfo(path) }
                }
                "cancel" -> run {
                    job?.release()
                    job = null
                    audio = null
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    // ------------------------------------------------------------ studio

    /** Peak loudness (0–1) in [buckets] equal parts of the whole song. */
    private fun waveform(path: String, buckets: Int): DoubleArray {
        val ex = MediaExtractor()
        if (path.startsWith("content://")) ex.setDataSource(context, android.net.Uri.parse(path), null) else ex.setDataSource(path)
        try {
            var track = -1
            for (i in 0 until ex.trackCount) {
                if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    track = i
                    break
                }
            }
            require(track >= 0) { "no audio track" }
            ex.selectTrack(track)
            val fmt = ex.getTrackFormat(track)
            val durUs = if (fmt.containsKey(MediaFormat.KEY_DURATION)) fmt.getLong(MediaFormat.KEY_DURATION) else 0L
            require(durUs > 0) { "no duration" }
            val dec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
            dec.configure(fmt, null, null, 0)
            dec.start()
            val peaks = DoubleArray(buckets)
            var floatPcm = false
            var channels = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            try {
                while (true) {
                    if (!inputDone) {
                        val inIdx = dec.dequeueInputBuffer(10_000)
                        if (inIdx >= 0) {
                            val buf = dec.getInputBuffer(inIdx)!!
                            val size = ex.readSampleData(buf, 0)
                            if (size < 0) {
                                dec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            } else {
                                dec.queueInputBuffer(inIdx, 0, size, ex.sampleTime, 0)
                                ex.advance()
                            }
                        }
                    }
                    val outIdx = dec.dequeueOutputBuffer(info, 10_000)
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val f = dec.outputFormat
                        rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        floatPcm = f.containsKey(MediaFormat.KEY_PCM_ENCODING) && f.getInteger(MediaFormat.KEY_PCM_ENCODING) == 4
                    } else if (outIdx >= 0) {
                        val buf = dec.getOutputBuffer(outIdx)!!
                        buf.order(ByteOrder.nativeOrder())
                        val bytesPer = if (floatPcm) 4 else 2
                        val frames = info.size / (bytesPer * channels)
                        // Every 8th sample is plenty for a picture of the song.
                        var f = 0
                        while (f < frames) {
                            val base = info.offset + f * bytesPer * channels
                            val v = if (floatPcm) kotlin.math.abs(buf.getFloat(base).toDouble())
                            else kotlin.math.abs(buf.getShort(base).toDouble()) / 32768.0
                            val t = info.presentationTimeUs + f * 1_000_000L / rate
                            val b = ((t.toDouble() / durUs) * buckets).toInt().coerceIn(0, buckets - 1)
                            if (v > peaks[b]) peaks[b] = v
                            f += 8
                        }
                        dec.releaseOutputBuffer(outIdx, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
            } finally {
                try {
                    dec.stop()
                } catch (_: Exception) {
                }
                dec.release()
            }
            val max = peaks.maxOrNull()?.takeIf { it > 0 } ?: 1.0
            return DoubleArray(buckets) { (peaks[it] / max).coerceIn(0.0, 1.0) }
        } finally {
            ex.release()
        }
    }

    private var frameSource: String? = null
    private var retriever: android.media.MediaMetadataRetriever? = null

    private fun retrieverFor(path: String): android.media.MediaMetadataRetriever {
        retriever?.let { if (frameSource == path) return it }
        try {
            retriever?.release()
        } catch (_: Exception) {
        }
        val r = android.media.MediaMetadataRetriever()
        if (path.startsWith("content://")) r.setDataSource(context, android.net.Uri.parse(path)) else r.setDataSource(path)
        retriever = r
        frameSource = path
        return r
    }

    /** The video frame nearest [ms], at most [maxW] wide, as JPEG. */
    private fun videoFrame(path: String, ms: Long, maxW: Int): ByteArray? {
        val r = retrieverFor(path)
        val us = ms * 1000
        val bmp = if (android.os.Build.VERSION.SDK_INT >= 27) {
            val w = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: maxW
            val h = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: maxW
            val rot = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val (vw, vh) = if (rot == 90 || rot == 270) h to w else w to h
            val scale = minOf(1.0, maxW.toDouble() / vw)
            r.getScaledFrameAtTime(us, android.media.MediaMetadataRetriever.OPTION_CLOSEST, (vw * scale).toInt().coerceAtLeast(2), (vh * scale).toInt().coerceAtLeast(2))
        } else {
            r.getFrameAtTime(us, android.media.MediaMetadataRetriever.OPTION_CLOSEST)
        } ?: return null
        val out = java.io.ByteArrayOutputStream()
        bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, out)
        bmp.recycle()
        return out.toByteArray()
    }

    private fun videoInfo(path: String): Map<String, Any?> {
        val r = retrieverFor(path)
        return mapOf(
            "durationMs" to (r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L),
        )
    }

    private fun hasEncoder(mime: String): Boolean =
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
            info.isEncoder && info.supportedTypes.any { it.equals(mime, ignoreCase = true) }
        }

    // ------------------------------------------------------------------ audio

    private class Sample(val data: ByteArray, val pts: Long, val flags: Int)
    private class EncodedAudio(val format: MediaFormat, val samples: List<Sample>)

    /** Decodes the segment; returns one loudness level (0–1) per video frame. */
    private fun prepareAudio(path: String, startMs: Long, durMs: Long, fps: Int, encode: Boolean, fadeInMs: Long = 0, fadeOutMs: Long = 0): DoubleArray {
        audio = null
        val ex = MediaExtractor()
        if (path.startsWith("content://")) ex.setDataSource(context, android.net.Uri.parse(path), null) else ex.setDataSource(path)
        var track = -1
        for (i in 0 until ex.trackCount) {
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                track = i
                break
            }
        }
        require(track >= 0) { "no audio track" }
        ex.selectTrack(track)
        val inFmt = ex.getTrackFormat(track)
        val dec = MediaCodec.createDecoderByType(inFmt.getString(MediaFormat.KEY_MIME)!!)
        dec.configure(inFmt, null, null, 0)
        dec.start()
        val startUs = startMs * 1000
        val endUs = startUs + durMs * 1000
        ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

        var rate = inFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = inFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var floatPcm = false
        var pcm = ShortArray(1 shl 20)
        var n = 0 // shorts written (stereo interleaved)
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        while (true) {
            if (!inputDone) {
                val inIdx = dec.dequeueInputBuffer(10_000)
                if (inIdx >= 0) {
                    val buf = dec.getInputBuffer(inIdx)!!
                    val size = ex.readSampleData(buf, 0)
                    if (size < 0 || ex.sampleTime > endUs + 300_000) {
                        dec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        dec.queueInputBuffer(inIdx, 0, size, ex.sampleTime, 0)
                        ex.advance()
                    }
                }
            }
            val outIdx = dec.dequeueOutputBuffer(info, 10_000)
            if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val f = dec.outputFormat
                rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                floatPcm = f.containsKey(MediaFormat.KEY_PCM_ENCODING) && f.getInteger(MediaFormat.KEY_PCM_ENCODING) == 4
            } else if (outIdx >= 0) {
                val buf = dec.getOutputBuffer(outIdx)!!
                buf.order(ByteOrder.nativeOrder())
                val bytesPer = if (floatPcm) 4 else 2
                val frames = info.size / (bytesPer * channels)
                for (f in 0 until frames) {
                    val t = info.presentationTimeUs + f * 1_000_000L / rate
                    if (t < startUs || t >= endUs) continue
                    val base = info.offset + f * bytesPer * channels
                    val l: Short
                    val r: Short
                    if (floatPcm) {
                        val lf = buf.getFloat(base)
                        val rf = if (channels > 1) buf.getFloat(base + 4) else lf
                        l = (lf.coerceIn(-1f, 1f) * 32767).toInt().toShort()
                        r = (rf.coerceIn(-1f, 1f) * 32767).toInt().toShort()
                    } else {
                        l = buf.getShort(base)
                        r = if (channels > 1) buf.getShort(base + 2) else l
                    }
                    if (n + 2 > pcm.size) pcm = pcm.copyOf(pcm.size * 2)
                    pcm[n++] = l
                    pcm[n++] = r
                }
                dec.releaseOutputBuffer(outIdx, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        }
        dec.stop()
        dec.release()
        ex.release()

        val frames = n / 2
        require(frames > rate / 2) { "the chosen part is outside the song" }
        // Fades: the ones asked for, and at least a short one at each end so
        // the clip doesn't start or end with a click. Squared, so they sound even.
        val fadeIn = min(frames / 2, max(rate / 10, (fadeInMs * rate / 1000).toInt()))
        val fadeOut = min(frames / 2, max(rate * 3 / 10, (fadeOutMs * rate / 1000).toInt()))
        for (i in 0 until fadeIn) {
            val g = (i.toFloat() / fadeIn).let { it * it }
            pcm[2 * i] = (pcm[2 * i] * g).toInt().toShort()
            pcm[2 * i + 1] = (pcm[2 * i + 1] * g).toInt().toShort()
        }
        for (i in 0 until fadeOut) {
            val k = frames - 1 - i
            val g = (i.toFloat() / fadeOut).let { it * it }
            pcm[2 * k] = (pcm[2 * k] * g).toInt().toShort()
            pcm[2 * k + 1] = (pcm[2 * k + 1] * g).toInt().toShort()
        }

        // Loudness per video frame, scaled so loud parts reach about 1.
        val count = max(1, (durMs * fps / 1000).toInt())
        val levels = DoubleArray(count)
        for (k in 0 until count) {
            val a = (k.toLong() * rate / fps).toInt()
            val b = min(frames, ((k + 1).toLong() * rate / fps).toInt())
            var sum = 0.0
            var m = 0
            var i = a
            while (i < b) {
                val v = (pcm[2 * i] + pcm[2 * i + 1]) / 65536.0
                sum += v * v
                m++
                i += 4
            }
            levels[k] = if (m == 0) 0.0 else sqrt(sum / m)
        }
        val sorted = levels.sorted()
        val top = max(1e-4, sorted[(sorted.size * 0.95).toInt().coerceAtMost(sorted.size - 1)])
        var smooth = 0.0
        for (k in levels.indices) {
            val v = (levels[k] / top).coerceIn(0.0, 1.0)
            smooth = if (v > smooth) v else smooth * 0.82 + v * 0.18
            levels[k] = smooth
        }

        if (encode && frames > 0) audio = encodeAac(pcm, frames, rate)
        return levels
    }

    /**
     * Several parts one after the other (a challenge video): each song's part
     * decoded, faded, resampled to 48 kHz stereo and cut or padded to its exact
     * length; a part without a path is silence. Returns loudness per frame.
     */
    private fun prepareAudioParts(parts: List<Map<String, Any?>>, fps: Int, encode: Boolean): DoubleArray {
        audio = null
        val outRate = 48_000
        var totalMs = 0L
        for (p in parts) totalMs += (p["durMs"] as Number).toLong()
        val all = ShortArray((totalMs * outRate / 1000).toInt() * 2)
        var at = 0 // frames written
        for (p in parts) {
            val durMs = (p["durMs"] as Number).toLong()
            val want = (durMs * outRate / 1000).toInt()
            val path = p["path"] as String?
            if (path != null) {
                try {
                    val (pcm, frames, rate) = decodePart(path, (p["startMs"] as Number).toLong(), durMs,
                        (p["fadeInMs"] as Number?)?.toLong() ?: 300L, (p["fadeOutMs"] as Number?)?.toLong() ?: 600L)
                    val ratio = rate.toDouble() / outRate
                    for (j in 0 until want) {
                        val s = j * ratio
                        val i0 = floor(s).toInt()
                        if (i0 >= frames) break
                        val f = s - i0
                        val i1 = min(i0 + 1, frames - 1)
                        for (ch in 0..1) {
                            val v = pcm[2 * i0 + ch] * (1 - f) + pcm[2 * i1 + ch] * f
                            all[2 * (at + j) + ch] = v.roundToInt().coerceIn(-32768, 32767).toShort()
                        }
                    }
                } catch (_: Throwable) {
                    // A song that won't decode: that part stays silent.
                }
            }
            at += want
        }
        val frames = at
        val count = max(1, (totalMs * fps / 1000).toInt())
        val levels = DoubleArray(count)
        for (k in 0 until count) {
            val a = (k.toLong() * outRate / fps).toInt()
            val b = min(frames, ((k + 1).toLong() * outRate / fps).toInt())
            var sum = 0.0
            var m = 0
            var i = a
            while (i < b) {
                val v = (all[2 * i] + all[2 * i + 1]) / 65536.0
                sum += v * v
                m++
                i += 4
            }
            levels[k] = if (m == 0) 0.0 else sqrt(sum / m)
        }
        val sorted = levels.sorted()
        val top = max(1e-4, sorted[(sorted.size * 0.95).toInt().coerceAtMost(sorted.size - 1)])
        var smooth = 0.0
        for (k in levels.indices) {
            val v = (levels[k] / top).coerceIn(0.0, 1.0)
            smooth = if (v > smooth) v else smooth * 0.82 + v * 0.18
            levels[k] = smooth
        }
        if (encode && frames > 0) audio = encodeAac(all, frames, outRate)
        return levels
    }

    /** One song's part as stereo PCM at the song's own rate, with fades. */
    private fun decodePart(path: String, startMs: Long, durMs: Long, fadeInMs: Long, fadeOutMs: Long): Triple<ShortArray, Int, Int> {
        val ex = MediaExtractor()
        if (path.startsWith("content://")) ex.setDataSource(context, android.net.Uri.parse(path), null) else ex.setDataSource(path)
        var track = -1
        for (i in 0 until ex.trackCount) {
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                track = i
                break
            }
        }
        require(track >= 0) { "no audio track" }
        ex.selectTrack(track)
        val inFmt = ex.getTrackFormat(track)
        val dec = MediaCodec.createDecoderByType(inFmt.getString(MediaFormat.KEY_MIME)!!)
        dec.configure(inFmt, null, null, 0)
        dec.start()
        val startUs = startMs * 1000
        val endUs = startUs + durMs * 1000
        ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        var rate = inFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = inFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var floatPcm = false
        var pcm = ShortArray(1 shl 20)
        var n = 0
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        try {
            while (true) {
                if (!inputDone) {
                    val inIdx = dec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val buf = dec.getInputBuffer(inIdx)!!
                        val size = ex.readSampleData(buf, 0)
                        if (size < 0 || ex.sampleTime > endUs + 300_000) {
                            dec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            dec.queueInputBuffer(inIdx, 0, size, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val outIdx = dec.dequeueOutputBuffer(info, 10_000)
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = dec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    floatPcm = f.containsKey(MediaFormat.KEY_PCM_ENCODING) && f.getInteger(MediaFormat.KEY_PCM_ENCODING) == 4
                } else if (outIdx >= 0) {
                    val buf = dec.getOutputBuffer(outIdx)!!
                    buf.order(ByteOrder.nativeOrder())
                    val bytesPer = if (floatPcm) 4 else 2
                    val frames = info.size / (bytesPer * channels)
                    for (f in 0 until frames) {
                        val t = info.presentationTimeUs + f * 1_000_000L / rate
                        if (t < startUs || t >= endUs) continue
                        val base = info.offset + f * bytesPer * channels
                        val l: Short
                        val r: Short
                        if (floatPcm) {
                            val lf = buf.getFloat(base)
                            val rf = if (channels > 1) buf.getFloat(base + 4) else lf
                            l = (lf.coerceIn(-1f, 1f) * 32767).toInt().toShort()
                            r = (rf.coerceIn(-1f, 1f) * 32767).toInt().toShort()
                        } else {
                            l = buf.getShort(base)
                            r = if (channels > 1) buf.getShort(base + 2) else l
                        }
                        if (n + 2 > pcm.size) pcm = pcm.copyOf(pcm.size * 2)
                        pcm[n++] = l
                        pcm[n++] = r
                    }
                    dec.releaseOutputBuffer(outIdx, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        } finally {
            dec.stop()
            dec.release()
            ex.release()
        }
        val frames = n / 2
        require(frames > 0) { "the chosen part is outside the song" }
        val fadeIn = min(frames / 2, max(rate / 10, (fadeInMs * rate / 1000).toInt()))
        val fadeOut = min(frames / 2, max(rate * 3 / 10, (fadeOutMs * rate / 1000).toInt()))
        for (i in 0 until fadeIn) {
            val g = (i.toFloat() / fadeIn).let { it * it }
            pcm[2 * i] = (pcm[2 * i] * g).toInt().toShort()
            pcm[2 * i + 1] = (pcm[2 * i + 1] * g).toInt().toShort()
        }
        for (i in 0 until fadeOut) {
            val k = frames - 1 - i
            val g = (i.toFloat() / fadeOut).let { it * it }
            pcm[2 * k] = (pcm[2 * k] * g).toInt().toShort()
            pcm[2 * k + 1] = (pcm[2 * k + 1] * g).toInt().toShort()
        }
        return Triple(pcm, frames, rate)
    }

    /** Resamples to 48 kHz stereo on the fly and encodes AAC-LC. */
    private fun encodeAac(pcm: ShortArray, frames: Int, rate: Int): EncodedAudio {
        val outRate = 48_000
        val fmt = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, outRate, 2)
        fmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        fmt.setInteger(MediaFormat.KEY_BIT_RATE, 192_000)
        fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16_384)
        val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        enc.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        enc.start()
        val total = (frames.toLong() * outRate / rate).toInt()
        val ratio = rate.toDouble() / outRate
        var pos = 0
        var inputDone = false
        var outFormat: MediaFormat? = null
        val samples = ArrayList<Sample>()
        val info = MediaCodec.BufferInfo()
        fun src(i: Int, ch: Int): Int = pcm[2 * i.coerceIn(0, frames - 1) + ch].toInt()
        while (true) {
            if (!inputDone) {
                val inIdx = enc.dequeueInputBuffer(10_000)
                if (inIdx >= 0) {
                    val buf = enc.getInputBuffer(inIdx)!!
                    buf.clear()
                    buf.order(ByteOrder.nativeOrder())
                    val count = min(min(buf.capacity() / 4, 1024), total - pos)
                    val pts = pos * 1_000_000L / outRate
                    if (count <= 0) {
                        enc.queueInputBuffer(inIdx, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        for (j in 0 until count) {
                            val s = (pos + j) * ratio
                            val i0 = floor(s).toInt()
                            val f = s - i0
                            for (ch in 0..1) {
                                val v = src(i0, ch) * (1 - f) + src(i0 + 1, ch) * f
                                buf.putShort(v.roundToInt().coerceIn(-32768, 32767).toShort())
                            }
                        }
                        enc.queueInputBuffer(inIdx, 0, count * 4, pts, 0)
                        pos += count
                    }
                }
            }
            val outIdx = enc.dequeueOutputBuffer(info, 10_000)
            if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                outFormat = enc.outputFormat
            } else if (outIdx >= 0) {
                val buf = enc.getOutputBuffer(outIdx)!!
                if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0 && info.size > 0) {
                    val data = ByteArray(info.size)
                    buf.position(info.offset)
                    buf.get(data)
                    samples.add(Sample(data, info.presentationTimeUs, info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM.inv()))
                }
                enc.releaseOutputBuffer(outIdx, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        }
        enc.stop()
        enc.release()
        return EncodedAudio(outFormat ?: error("no AAC format"), samples)
    }

    // ------------------------------------------------------------------ video

    private inner class Job(w: Int, h: Int, private val fps: Int, bitrate: Int, hevc: Boolean, private val sound: EncodedAudio?) {
        val width: Int
        val height: Int
        private val encoder: MediaCodec
        private val egl: Egl
        private val renderer: TexRenderer
        val tmp: File = File(context.cacheDir, "export-raw.mp4")
        private val muxer: MediaMuxer
        private var videoTrack = -1
        private var started = false
        private val info = MediaCodec.BufferInfo()

        init {
            val mime = if (hevc) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC
            encoder = MediaCodec.createEncoderByType(mime)
            val caps = encoder.codecInfo.getCapabilitiesForType(mime)
            var ww = w
            var hh = h
            val vc = caps.videoCapabilities
            if (!vc.isSizeSupported(ww, hh)) {
                ww = ww / 16 * 16
                hh = hh / 16 * 16
            }
            width = ww
            height = hh
            fun format(profile: Boolean): MediaFormat = MediaFormat.createVideoFormat(mime, ww, hh).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                if (profile && !hevc && caps.profileLevels.any { it.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh }) {
                    // Instagram recommends High profile.
                    setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileHigh)
                    setInteger(MediaFormat.KEY_LEVEL, MediaCodecInfo.CodecProfileLevel.AVCLevel41)
                }
            }
            try {
                encoder.configure(format(true), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            } catch (e: Exception) {
                encoder.reset()
                encoder.configure(format(false), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            }
            val surface = encoder.createInputSurface()
            encoder.start()
            egl = Egl(surface)
            renderer = TexRenderer(width, height)
            tmp.delete()
            muxer = MediaMuxer(tmp.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        }

        fun frame(rgba: ByteArray, index: Int) {
            renderer.draw(rgba)
            egl.present(index * 1_000_000_000L / fps)
            drain(false)
        }

        fun finish() {
            encoder.signalEndOfInputStream()
            drain(true)
            muxer.stop()
            release(keepFile = true)
        }

        private fun drain(end: Boolean) {
            while (true) {
                val idx = encoder.dequeueOutputBuffer(info, if (end) 10_000 else 0)
                when {
                    idx == MediaCodec.INFO_TRY_AGAIN_LATER -> if (!end) return
                    idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        videoTrack = muxer.addTrack(encoder.outputFormat)
                        val audioTrack = sound?.let { muxer.addTrack(it.format) }
                        muxer.start()
                        started = true
                        if (sound != null && audioTrack != null) {
                            val ai = MediaCodec.BufferInfo()
                            for (s in sound.samples) {
                                ai.set(0, s.data.size, s.pts, s.flags)
                                muxer.writeSampleData(audioTrack, ByteBuffer.wrap(s.data), ai)
                            }
                        }
                    }
                    idx >= 0 -> {
                        val buf = encoder.getOutputBuffer(idx)!!
                        if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                        if (info.size > 0 && started) {
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            muxer.writeSampleData(videoTrack, buf, info)
                        }
                        encoder.releaseOutputBuffer(idx, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                    }
                }
            }
        }

        private var released = false
        fun release(keepFile: Boolean = false) {
            if (released) return
            released = true
            try { encoder.stop() } catch (_: Exception) {}
            encoder.release()
            renderer.release()
            egl.release()
            if (!keepFile) {
                try { muxer.release() } catch (_: Exception) {}
                tmp.delete()
            } else {
                muxer.release()
            }
        }
    }

    private fun finish(name: String): Map<String, Any?> {
        val j = job ?: error("not started")
        j.finish()
        job = null
        audio = null
        val out = File(context.cacheDir, "$name.mp4")
        out.delete()
        if (!faststart(j.tmp, out)) j.tmp.copyTo(out, overwrite = true)
        j.tmp.delete()
        var gallery: String? = null
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, "$name.mp4")
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/MijWiz")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
            if (uri != null) {
                resolver.openOutputStream(uri)?.use { o -> out.inputStream().use { it.copyTo(o) } }
                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                gallery = uri.toString()
            }
        }
        return mapOf("path" to out.path, "gallery" to gallery, "bytes" to out.length())
    }

    // ------------------------------------------------------------------ moov first

    private fun faststart(src: File, dst: File): Boolean {
        RandomAccessFile(src, "r").use { f ->
            data class Box(val type: String, val start: Long, val size: Long)
            val boxes = ArrayList<Box>()
            val len = f.length()
            var pos = 0L
            while (pos + 8 <= len) {
                f.seek(pos)
                var size = f.readInt().toLong() and 0xffffffffL
                val t = ByteArray(4)
                f.readFully(t)
                if (size == 1L) size = f.readLong() else if (size == 0L) size = len - pos
                if (size < 8) return false
                boxes.add(Box(String(t, Charsets.US_ASCII), pos, size))
                pos += size
            }
            val moov = boxes.firstOrNull { it.type == "moov" } ?: return false
            val mdat = boxes.firstOrNull { it.type == "mdat" } ?: return false
            if (moov.start < mdat.start || moov.size > Int.MAX_VALUE) return false
            val moovBytes = ByteArray(moov.size.toInt())
            f.seek(moov.start)
            f.readFully(moovBytes)
            if (!patchOffsets(ByteBuffer.wrap(moovBytes), 8, moovBytes.size, moov.size)) return false
            dst.outputStream().buffered(1 shl 16).use { o ->
                val buf = ByteArray(1 shl 16)
                fun copy(b: Box) {
                    f.seek(b.start)
                    var left = b.size
                    while (left > 0) {
                        val r = f.read(buf, 0, min(buf.size.toLong(), left).toInt())
                        if (r < 0) break
                        o.write(buf, 0, r)
                        left -= r
                    }
                }
                val at = boxes.indexOf(mdat)
                boxes.subList(0, at).filter { it.type != "moov" }.forEach(::copy)
                o.write(moovBytes)
                boxes.subList(at, boxes.size).filter { it.type != "moov" }.forEach(::copy)
            }
        }
        return true
    }

    /** Adds [delta] to every chunk offset (stco / co64) inside a box range. */
    private fun patchOffsets(b: ByteBuffer, from: Int, to: Int, delta: Long): Boolean {
        var p = from
        while (p + 8 <= to) {
            val size = b.getInt(p).toLong() and 0xffffffffL
            val type = String(ByteArray(4) { b.get(p + 4 + it) }, Charsets.US_ASCII)
            if (size < 8 || p + size > to) return false
            when (type) {
                "trak", "mdia", "minf", "stbl" -> if (!patchOffsets(b, p + 8, (p + size).toInt(), delta)) return false
                "stco" -> {
                    val n = b.getInt(p + 12)
                    for (i in 0 until n) {
                        val at = p + 16 + i * 4
                        val v = (b.getInt(at).toLong() and 0xffffffffL) + delta
                        if (v > 0xffffffffL) return false
                        b.putInt(at, v.toInt())
                    }
                }
                "co64" -> {
                    val n = b.getInt(p + 12)
                    for (i in 0 until n) {
                        val at = p + 16 + i * 8
                        b.putLong(at, b.getLong(at) + delta)
                    }
                }
            }
            p += size.toInt()
        }
        return true
    }

    // ------------------------------------------------------------------ GL

    private class Egl(surface: Surface) {
        private val display: EGLDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        private val context: EGLContext
        private val eglSurface: EGLSurface

        init {
            val v = IntArray(2)
            EGL14.eglInitialize(display, v, 0, v, 1)
            val attrs = intArrayOf(
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                0x3142, 1, // EGL_RECORDABLE_ANDROID
                EGL14.EGL_NONE,
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val num = IntArray(1)
            EGL14.eglChooseConfig(display, attrs, 0, configs, 0, 1, num, 0)
            val config = configs[0] ?: error("no EGL config")
            context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0)
            eglSurface = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
            EGL14.eglMakeCurrent(display, eglSurface, eglSurface, context)
        }

        fun present(ns: Long) {
            EGLExt.eglPresentationTimeANDROID(display, eglSurface, ns)
            EGL14.eglSwapBuffers(display, eglSurface)
        }

        fun release() {
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroySurface(display, eglSurface)
            EGL14.eglDestroyContext(display, context)
            EGL14.eglReleaseThread()
            EGL14.eglTerminate(display)
        }
    }

    private class TexRenderer(private val w: Int, private val h: Int) {
        private val program: Int
        private val tex: Int
        private val quad: FloatBuffer
        private val aPos: Int
        private val aTex: Int

        init {
            fun shader(type: Int, src: String): Int {
                val s = GLES20.glCreateShader(type)
                GLES20.glShaderSource(s, src)
                GLES20.glCompileShader(s)
                return s
            }
            val vs = shader(GLES20.GL_VERTEX_SHADER, "attribute vec4 aPos; attribute vec2 aTex; varying vec2 vTex; void main(){ gl_Position = aPos; vTex = aTex; }")
            val fs = shader(GLES20.GL_FRAGMENT_SHADER, "precision mediump float; varying vec2 vTex; uniform sampler2D uTex; void main(){ gl_FragColor = texture2D(uTex, vTex); }")
            program = GLES20.glCreateProgram()
            GLES20.glAttachShader(program, vs)
            GLES20.glAttachShader(program, fs)
            GLES20.glLinkProgram(program)
            aPos = GLES20.glGetAttribLocation(program, "aPos")
            aTex = GLES20.glGetAttribLocation(program, "aTex")
            val t = IntArray(1)
            GLES20.glGenTextures(1, t, 0)
            tex = t[0]
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            // x, y, u, v — image rows run top to bottom, GL's run bottom to top.
            val v = floatArrayOf(-1f, -1f, 0f, 1f, 1f, -1f, 1f, 1f, -1f, 1f, 0f, 0f, 1f, 1f, 1f, 0f)
            quad = ByteBuffer.allocateDirect(v.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().put(v)
        }

        fun draw(rgba: ByteArray) {
            GLES20.glViewport(0, 0, w, h)
            GLES20.glUseProgram(program)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex)
            GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, h, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, ByteBuffer.wrap(rgba))
            quad.position(0)
            GLES20.glVertexAttribPointer(aPos, 2, GLES20.GL_FLOAT, false, 16, quad)
            GLES20.glEnableVertexAttribArray(aPos)
            quad.position(2)
            GLES20.glVertexAttribPointer(aTex, 2, GLES20.GL_FLOAT, false, 16, quad)
            GLES20.glEnableVertexAttribArray(aTex)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        }

        fun release() {
            GLES20.glDeleteTextures(1, intArrayOf(tex), 0)
            GLES20.glDeleteProgram(program)
        }
    }
}
