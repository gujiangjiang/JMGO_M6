package com.gujiangjiang.jmgocontrol.push

import java.io.File
import java.io.InputStream
import java.util.zip.CRC32
import java.util.zip.ZipFile

internal object ApkTransfer {
    const val LIMIT = 256 * 1024 * 1024

    fun receive(input: InputStream, length: Int, file: File, progress: (Int) -> Unit) {
        require(length in 1..LIMIT)
        val buffer = ByteArray(65536)
        file.outputStream().use { out ->
            var remaining = length
            var last = -1
            while (remaining > 0) {
                val n = input.read(buffer, 0, minOf(buffer.size, remaining))
                require(n > 0)
                out.write(buffer, 0, n)
                remaining -= n
                val percent = 100 - remaining * 100L / length
                if (percent.toInt() != last) {
                    last = percent.toInt()
                    progress(last)
                }
            }
        }
        require(file.length() == length.toLong())
        ZipFile(file).use { zip ->
            require((zip.getEntry("AndroidManifest.xml")?.size ?: 0L) > 0)
            val names = HashSet<String>()
            var total = 0L
            for (entry in zip.entries()) {
                require(names.size < 50000 && names.add(entry.name))
                val crc = CRC32()
                var count = 0L
                zip.getInputStream(entry).use { stream ->
                    while (true) {
                        check(!Thread.currentThread().isInterrupted)
                        val n = stream.read(buffer)
                        if (n < 0) break
                        count += n
                        total += n
                        require(total <= 4L * LIMIT)
                        crc.update(buffer, 0, n)
                    }
                }
                require(count == entry.size && crc.value == entry.crc)
            }
        }
    }
}
