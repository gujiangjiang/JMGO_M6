package com.gujiangjiang.jmgocontrol.push

import com.gujiangjiang.jmgocontrol.R
import java.io.Closeable
import java.io.File
import java.io.InputStream
import java.net.Inet4Address
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom

/** One foreground session accepts one verified file. Never expose the assistant API here. */
internal class PushServer(
    private val directory: File,
    private val page: String,
    private val status: (Int, String) -> Unit,
    private val verify: (File) -> Boolean,
    private val install: (File) -> Unit
) : Closeable {
    private val listener = ServerSocket()
    @Volatile private var client: Socket? = null
    private var failures = 0
    private val pin = SecureRandom().nextInt(1000000).toString().padStart(6, '0')

    override fun close() {
        runCatching { listener.close() }
        runCatching { client?.close() }
    }

    fun serve(address: Inet4Address) {
        listener.use {
            listener.bind(java.net.InetSocketAddress(address, 0), 4)
            val host = "${address.hostAddress}:${listener.localPort}"
            status(R.string.push_address, "http://$host\n$pin")
            while (!listener.isClosed && failures < 5) {
                val socket = listener.accept()
                socket.use {
                    client = socket
                    if (listener.isClosed) return
                    socket.soTimeout = 5000
                    val apk = try { request(socket, host) } catch (_: Exception) { null }
                    if (apk != null) {
                        install(apk)
                        return
                    }
                }
                client = null
            }
            if (failures >= 5) status(R.string.push_locked, "")
        }
    }

    private fun request(socket: Socket, host: String): File? {
        fun reply(code: Int, body: String = ""): File? {
            val bytes = body.toByteArray()
            val head = "HTTP/1.1 $code ${if (code == 200) "OK" else "Error"}\r\n" +
                "Content-Type: text/html; charset=utf-8\r\nContent-Length: ${bytes.size}\r\n" +
                "X-Frame-Options: DENY\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            socket.getOutputStream().apply { write(head.toByteArray()); write(bytes); flush() }
            return null
        }
        val input = socket.getInputStream().buffered()
        val route = line(input).substringBeforeLast(" HTTP/")
        val headers = mutableMapOf<String, String>()
        while (true) {
            val raw = line(input)
            if (raw.isEmpty()) break
            val key = raw.substringBefore(':').trim().lowercase()
            require(':' in raw && headers.size < 48 && key !in headers)
            headers[key] = raw.substringAfter(':').trim()
        }
        if (headers["host"] != host || "transfer-encoding" in headers) return reply(400)
        if (route == "GET /") return reply(200, page)
        if (route != "POST /check" && route != "POST /apk") return reply(404)
        if (headers["origin"] != "http://$host") return reply(403)
        if (headers["x-code"] != pin) {
            failures++
            return reply(if (failures >= 5) 429 else 403)
        }
        if (route == "POST /check") return reply(200)
        val length = headers["content-length"]?.toIntOrNull() ?: return reply(400)
        if (length !in 1..ApkTransfer.LIMIT) return reply(413)
        directory.mkdirs()
        if (directory.usableSpace < length + 8388608L) {
            status(R.string.push_space, "")
            return reply(507)
        }
        val apk = File.createTempFile("upload-", ".apk", directory)
        try {
            socket.soTimeout = 30000
            ApkTransfer.receive(input, length, apk) {
                status(if (it == 100) R.string.push_verify else R.string.push_receiving, "$it%")
            }
            require(verify(apk))
            reply(200)
            return apk
        } catch (_: Exception) {
            apk.delete()
            status(R.string.push_invalid, "")
            return reply(422)
        }
    }

    private fun line(input: InputStream): String {
        val result = StringBuilder()
        while (result.length < 4096) {
            val b = input.read()
            require(b >= 0)
            if (b == 10) return result.toString().removeSuffix("\r")
            result.append(b.toChar())
        }
        error("Header too long")
    }
}
