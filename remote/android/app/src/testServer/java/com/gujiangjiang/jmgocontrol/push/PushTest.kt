package com.gujiangjiang.jmgocontrol.push

import com.gujiangjiang.jmgocontrol.R
import java.io.ByteArrayOutputStream
import java.net.Inet4Address
import java.net.InetAddress
import java.net.Socket
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.concurrent.thread
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PushTest {
    @get:Rule val folder = TemporaryFolder()

    private fun archive(entry: String = "AndroidManifest.xml"): ByteArray {
        val bytes = ByteArrayOutputStream()
        ZipOutputStream(bytes).use {
            it.putNextEntry(ZipEntry(entry))
            it.write(42)
        }
        return bytes.toByteArray()
    }

    @Test fun rejectsTruncationMissingManifestAndCorruptCrc() {
        val file = folder.newFile()
        fun rejected(bytes: ByteArray, length: Int = bytes.size) {
            assertThrows(Exception::class.java) {
                ApkTransfer.receive(bytes.inputStream(), length, file) {}
            }
        }
        val apk = archive()
        rejected(apk, apk.size + 1)
        rejected(apk, ApkTransfer.LIMIT + 1)
        rejected(archive("other"))
        // One central directory entry followed by a 22-byte end record, no comment.
        val crc = apk.size - 22 - 46 - "AndroidManifest.xml".length + 16
        apk[crc] = (apk[crc].toInt() xor 1).toByte()
        rejected(apk)
    }

    @Test(timeout = 10000) fun onlyVerifiedUploadEndsSession() {
        val address = InetAddress.getByName("127.0.0.1") as Inet4Address
        val ready = CompletableFuture<String>()
        val received = CompletableFuture<ByteArray>()
        val valid = java.util.concurrent.atomic.AtomicBoolean(false)
        val server = PushServer(folder.root, "page", { id, text ->
            if (id == R.string.push_address) ready.complete(text)
        }, { valid.get() }, { received.complete(it.readBytes()) })
        server.use {
            val worker = thread(isDaemon = true) { server.serve(address) }
            val (origin, code) = ready.get(3, TimeUnit.SECONDS).split('\n')
            val host = origin.removePrefix("http://")
            val port = host.substringAfter(':').toInt()
            fun request(route: String, pin: String = code, payload: ByteArray = byteArrayOf()): String {
                return Socket(address, port).use { socket ->
                    socket.soTimeout = 3000
                    val head = "$route HTTP/1.1\r\nHost: $host\r\nOrigin: $origin\r\n" +
                        "X-Code: $pin\r\nContent-Length: ${payload.size}\r\n\r\n"
                    socket.getOutputStream().apply { write(head.toByteArray()); write(payload); flush() }
                    socket.getInputStream().bufferedReader().readText()
                }
            }
            assertTrue(request("GET /").endsWith("\r\n\r\npage"))
            assertTrue(request("POST /check", "wrong").startsWith("HTTP/1.1 403"))
            val apk = archive()
            assertTrue(request("POST /apk", code, apk).startsWith("HTTP/1.1 422"))
            assertFalse(received.isDone)
            assertTrue(folder.root.listFiles()!!.isEmpty())
            valid.set(true)
            assertTrue(request("POST /apk", code, apk).startsWith("HTTP/1.1 200"))
            assertArrayEquals(apk, received.get(3, TimeUnit.SECONDS))
            worker.join(1000)
            assertFalse(worker.isAlive)
            assertThrows(java.io.IOException::class.java) { Socket(address, port).close() }
        }
    }
}
