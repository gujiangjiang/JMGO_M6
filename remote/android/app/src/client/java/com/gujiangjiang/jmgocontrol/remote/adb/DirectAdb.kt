package com.gujiangjiang.jmgocontrol.remote.adb

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.DataInputStream
import java.math.BigInteger
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.interfaces.RSAPublicKey
import java.io.IOException
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/** 页面只持有可取消的逻辑请求。同一投影仪共用 Wire，取消不会关闭其他页面的流。 */
internal class DirectAdb(private val ip: String) : Closeable {
    class Authorization : Exception()
    class Identity : Exception()
    @Volatile private var closed = false
    @Volatile private var current: Inbox? = null
    private var bound: Wire? = null

    override fun close() { closed = true; current?.stop() }

    fun screenshot() = request(CAPTURE, timeout = 60).also {
        check(it.size >= 24 && it.copyOf(8).contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10)))
        check(it.copyOfRange(it.size - 12, it.size).contentEquals(byteArrayOf(0,0,0,0,73,69,78,68,-82,66,96,-126)))
    }
    fun statistics() = request(STATUS).toString(Charsets.UTF_8)

    private data class Packet(val name: String, val a: Int, val b: Int, val body: ByteArray)

    private class Inbox(val capturing: Boolean) {
        // 旧版 ADB 每个 WRTE 等待单独确认，不在读线程执行解码或文件 IO。
        val packets = ArrayBlockingQueue<Packet>(4)
        fun stop() { packets.clear(); packets.offer(Packet("STOP", 0, 0, byteArrayOf())) }
        fun next(timeout: Long): Packet {
            val packet = packets.poll(timeout, TimeUnit.SECONDS) ?: throw IOException("ADB stream timeout")
            if (packet.name == "STOP") throw IOException("ADB stream closed")
            return packet
        }
    }

    internal class Wire(val ip: String) : Closeable {
        val probing = java.util.concurrent.atomic.AtomicBoolean()
        @Volatile var authorized = false
            private set
        private val socket = Socket()
        private lateinit var input: DataInputStream
        private val sequence = AtomicInteger()
        private val streams = ConcurrentHashMap<Int, Inbox>()
        val capturing get() = streams.values.any { it.capturing }
        private val ready = CountDownLatch(1)
        @Volatile private var failure: Exception? = null
        @Volatile var lastPacket = System.nanoTime()
            private set

        fun start() = Thread({
            try {
                connect()
                socket.soTimeout = 0
                authorized = true
                AdbLink.connected(this)
                ready.countDown()
                while (!socket.isClosed) {
                    val packet = receive()
                    lastPacket = System.nanoTime()
                    val inbox = streams[packet.b]
                    if (inbox != null) check(inbox.packets.offer(packet))
                    else if (packet.name == "OKAY" && packet.a != 0) send("CLSE", packet.b, packet.a)
                }
            } catch (error: Exception) {
                failure = error
                AdbLink.lost(this, error)
            } finally { close() }
        }, "ADB reader").start()

        override fun close() {
            runCatching { socket.close() }
            ready.countDown()
            streams.values.forEach { it.stop() }
        }

        fun ping() {
            val owner = DirectAdb(ip)
            check(exchange(owner, "exec:echo OK", null, null, 5).toString(Charsets.UTF_8).trim() == "OK")
        }

    private fun connect() {
        socket.tcpNoDelay = true
        socket.connect(InetSocketAddress(ip, 5555), 5000)
        input = DataInputStream(socket.getInputStream().buffered())
        socket.soTimeout = 5000
        send("CNXN", 0x01000000, 4096, "host::\u0000".toByteArray())
        var reply = receive()
        if (reply.name == "AUTH" && reply.a == 1) {
            check(reply.body.size == 20)
            val key = try { identity() } catch (_: Exception) { throw Identity() }
            val signature = try {
                // adbd 提供的 token 已是摘要，按 PKCS#1 SHA-1 DigestInfo 签名，不能再散列一次。
                Signature.getInstance("NONEwithRSA").run {
                    initSign(key.privateKey)
                    update(byteArrayOf(0x30,0x21,0x30,9,6,5,0x2b,0x0e,3,2,0x1a,5,0,4,20))
                    update(reply.body)
                    sign()
                }
            } catch (_: Exception) { throw Identity() }
            send("AUTH", 2, 0, signature)
            reply = receive()
            if (reply.name == "AUTH" && reply.a == 1) {
                send("AUTH", 3, 0, publicMessage(key.certificate.publicKey as RSAPublicKey))
                socket.soTimeout = 45000
                reply = try { receive() } catch (_: Exception) { throw Authorization() }
            }
        }
        if (reply.name != "CNXN") throw Authorization()
    }

    fun exchange(owner: DirectAdb, service: String, consume: ((ByteArray) -> Unit)?,
                 data: ByteArray?, timeout: Long): ByteArray {
        while (!ready.await(100, TimeUnit.MILLISECONDS)) check(!owner.closed)
        failure?.let { throw it }
        val stream = sequence.incrementAndGet()
        val inbox = Inbox(service == CAPTURE)
        streams[stream] = inbox
        owner.current = inbox
        var remote = 0
        try {
            check(!owner.closed && !socket.isClosed)
            send("OPEN", stream, 0, (service + "\u0000").toByteArray())
            val open = inbox.next(minOf(timeout, 10))
            check(open.name == "OKAY" && open.a != 0 && open.b == stream)
            remote = open.a
            return transfer(stream, remote, inbox, service, consume, data, timeout)
        } finally {
            streams.remove(stream)
            owner.current = null
            if (remote != 0) send("CLSE", stream, remote)
        }
    }

    private fun transfer(stream: Int, remote: Int, inbox: Inbox, service: String,
                         consume: ((ByteArray) -> Unit)?, data: ByteArray?, timeout: Long): ByteArray {
        if (data != null) {
            var offset = 0
            while (offset < data.size) {
                val end = minOf(offset + 4096, data.size)
                send("WRTE", stream, remote, data.copyOfRange(offset, end))
                val ack = inbox.next(timeout)
                check(ack.name == "OKAY" && ack.b == stream && ack.a == remote)
                offset = end
            }
        }
        val output = ByteArrayOutputStream()
        val limit = if (service == CAPTURE) 16777216 else if (timeout != 10L) 4194304 else 65536
        while (true) {
            val packet = inbox.next(timeout)
            check(packet.a == remote && packet.b == stream)
            if (packet.name == "CLSE") {
                check(consume != null || output.size() > 0)
                return output.toByteArray()
            }
            check(packet.name == "WRTE" && output.size() + packet.body.size <= limit)
            send("OKAY", stream, remote)
            if (consume != null) {
                consume(packet.body)
            } else output.write(packet.body)
        }
    }

    private fun ByteArray.checksum() = sumOf { it.toInt() and 255 }
    @Synchronized private fun send(name: String, a: Int, b: Int, body: ByteArray = byteArrayOf()) {
        val buffer = ByteBuffer.allocate(24 + body.size).order(ByteOrder.LITTLE_ENDIAN)
        buffer.put(name.toByteArray()).putInt(a).putInt(b).putInt(body.size).putInt(body.checksum())
        buffer.putInt(buffer.getInt(0).inv()).put(body)
        try { socket.getOutputStream().write(buffer.array()) }
        catch (error: IOException) { AdbLink.lost(this, error); close(); throw error }
    }

    private fun receive(): Packet {
        val bytes = ByteArray(24).also { input.readFully(it) }
        val header = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        val length = header.getInt(12)
        val name = String(bytes, 0, 4, Charsets.US_ASCII)
        // 保持旧版发送分块；部分 adbd 的 WRTE 可达到 256 KiB。
        val limit = if (authorized && name == "WRTE") 256 * 1024 else 4096
        check(header.getInt(0).inv() == header.getInt(20) && length in 0..limit)
        val body = ByteArray(length).also { input.readFully(it) }
        check(body.checksum() == header.getInt(16))
        return Packet(name, header.getInt(4), header.getInt(8), body)
    }
    }

    fun video(hd: Boolean, consume: (ByteArray) -> Unit) {
        request(if (hd) VIDEO_HD else VIDEO, consume)
    }

    internal fun tool(operation: AdbTool, data: ByteArray? = null, output: ((ByteArray) -> Unit)? = null) =
        request(operation.service, output, data, operation.timeout)

    @Synchronized private fun request(service: String, consume: ((ByteArray) -> Unit)? = null,
                                      data: ByteArray? = null, timeout: Long = 10): ByteArray {
        require(service.toByteArray().size < 4096 && !closed)
        // 同一操作的检查、写入与回读不能跨越重连。
        val connection = bound ?: AdbLink.acquire(ip).also { bound = it }
        return connection.exchange(this, service, consume, data, timeout)
    }

    companion object {
        private const val CAPTURE = "exec:screencap -p 2>/dev/null"
        private const val VIDEO = "exec:screenrecord --output-format=h264 --size 960x540 --bit-rate 2000000 --time-limit 120 -"
        private const val VIDEO_HD = "exec:screenrecord --output-format=h264 --size 1280x720 --bit-rate 4000000 --time-limit 120 -"
        private const val STATUS = "exec:getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.display.id; getprop ro.serialno; head -1 /proc/stat; cat /proc/meminfo; df -k /data"
        private const val ALIAS = "jmgo.adb.v1"

        @Synchronized private fun identity(): KeyStore.PrivateKeyEntry {
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            if (!store.containsAlias(ALIAS)) {
                KeyPairGenerator.getInstance("RSA", "AndroidKeyStore").apply {
                    initialize(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                        .setKeySize(2048).setDigests(KeyProperties.DIGEST_NONE)
                        .setSignaturePaddings(KeyProperties.SIGNATURE_PADDING_RSA_PKCS1).build())
                    generateKeyPair()
                }
            }
            return store.getEntry(ALIAS, null) as KeyStore.PrivateKeyEntry
        }

        private fun publicMessage(key: RSAPublicKey): ByteArray {
            val n = key.modulus
            val buffer = ByteBuffer.allocate(524).order(ByteOrder.LITTLE_ENDIAN)
            buffer.putInt(64).putInt(-n.modInverse(BigInteger.ONE.shiftLeft(32)).toInt())
            for (value in listOf(n, BigInteger.ONE.shiftLeft(4096).mod(n))) {
                buffer.put(value.toByteArray().reversedArray().copyOf(256))
            }
            buffer.putInt(key.publicExponent.toInt())
            return (Base64.encodeToString(buffer.array(), Base64.NO_WRAP) + " jmgo@phone\u0000").toByteArray()
        }
    }
}
