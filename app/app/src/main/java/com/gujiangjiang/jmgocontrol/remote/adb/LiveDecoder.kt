package com.gujiangjiang.jmgocontrol.remote.adb

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.view.Surface
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.nio.ByteBuffer

/** 将跨 ADB 包的 Annex B 拆成完整图像，直接解码到 TextureView。 */
internal class LiveDecoder(private val surface: Surface, private val hd: Boolean,
                          private val ready: () -> Unit) : Closeable {
    private val nal = ByteArrayOutputStream()
    private val picture = ByteArrayOutputStream()
    private val prefix = byteArrayOf(0, 0, 0, 1)
    private var started = false
    private var zeros = 0
    private var type = 0
    private var sps: ByteArray? = null
    private var pps: ByteArray? = null
    private var codec: MediaCodec? = null
    private val info = MediaCodec.BufferInfo()
    private var lastFrame = System.nanoTime()
    private var frames = 0

    fun append(bytes: ByteArray) {
        check(System.nanoTime() - lastFrame < 8_000_000_000L)
        for (byte in bytes) {
            val value = byte.toInt() and 255
            if (value == 0) { zeros++; continue }
            check(zeros < 2097152)
            if (value == 1 && zeros >= 2) {
                if (nal.size() > 0) accept()
                started = true
            } else if (started) {
                check(nal.size() + zeros < 2097152)
                repeat(zeros) { nal.write(0) }
                if (nal.size() == 0) type = value and 31
                // first_mb_in_slice 为 0 时，上一帧的所有 slice 已齐。
                if (nal.size() == 1 && (type == 1 || type == 5) && (value and 128) != 0) flush()
                nal.write(value)
            }
            zeros = 0
        }
    }

    private fun accept() {
        when (type) {
            7, 8 -> {
                flush()
                val unit = prefix + nal.toByteArray()
                val old = if (type == 7) sps else pps
                if (old != null && !old.contentEquals(unit)) close()
                if (type == 7) sps = unit else pps = unit
            }
            9 -> flush()
            1, 5 -> {
                check(picture.size() + nal.size() < 4194304)
                picture.write(prefix)
                nal.writeTo(picture)
            }
        }
        nal.reset()
    }

    private fun prepare(): MediaCodec {
        val format = MediaFormat.createVideoFormat("video/avc", if (hd) 1280 else 960, if (hd) 720 else 540)
        format.setByteBuffer("csd-0", ByteBuffer.wrap(checkNotNull(sps)))
        format.setByteBuffer("csd-1", ByteBuffer.wrap(checkNotNull(pps)))
        val decoder = MediaCodec.createDecoderByType("video/avc")
        codec = decoder
        if (Build.VERSION.SDK_INT >= 30 && decoder.codecInfo.getCapabilitiesForType("video/avc")
                .isFeatureSupported(android.media.MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency)) {
            format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
        }
        decoder.configure(format, surface, null, 0)
        decoder.start()
        return decoder
    }

    private fun flush() {
        if (picture.size() == 0) return
        val decoder = codec ?: prepare()
        drain(decoder, 0)
        val index = decoder.dequeueInputBuffer(100_000)
        check(index >= 0)
        val buffer = checkNotNull(decoder.getInputBuffer(index))
        buffer.clear()
        buffer.put(picture.toByteArray())
        decoder.queueInputBuffer(index, 0, picture.size(), System.nanoTime() / 1000, 0)
        picture.reset()
        drain(decoder, 5000)
    }

    private fun drain(decoder: MediaCodec, timeout: Long) {
        var pending = -1
        while (true) {
            val index = decoder.dequeueOutputBuffer(info, if (pending < 0) timeout else 0L)
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) continue
            if (index < 0) break
            if (pending >= 0) decoder.releaseOutputBuffer(pending, false)
            pending = index
        }
        if (pending >= 0) {
            decoder.releaseOutputBuffer(pending, true)
            lastFrame = System.nanoTime()
            if (frames++ == 0) ready()
        }
    }

    fun finish() {
        if (nal.size() > 0) accept()
        flush()
        check(frames >= 2)
    }

    override fun close() { codec?.release(); codec = null }
}
