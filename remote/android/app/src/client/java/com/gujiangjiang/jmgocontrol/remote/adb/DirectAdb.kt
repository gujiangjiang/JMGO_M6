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

/** 单线程顺序读取；UI 可从另一线程 close 中断授权等待或读取。 */
internal class DirectAdb(private val ip: String) : Closeable {
    private val socket = Socket()
    private lateinit var input: DataInputStream
    private var stream = 0
    private var deadline = 0L
    class Authorization : Exception()
    class Identity : Exception()

    override fun close() { runCatching { socket.close() } }

    fun screenshot() = request(CAPTURE, timeout = 60).also {
        check(it.size >= 8 && it.copyOf(8).contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10)))
    }    fun statistics() = request(STATUS).toString(Charsets.UTF_8)

    private fun connect() {
        socket.tcpNoDelay = true
        socket.connect(InetSocketAddress(ip, 5555), 5000)
        input = DataInputStream(socket.getInputStream().buffered())
        deadline = System.nanoTime() + 5_000_000_000L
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
                deadline = System.nanoTime() + 45_000_000_000L
                reply = try { receive() } catch (_: Exception) { throw Authorization() }
            }
        }
        if (reply.name != "CNXN") throw Authorization()
    }

    fun video(hd: Boolean, consume: (ByteArray) -> Unit) {
        request(if (hd) VIDEO_HD else VIDEO, consume)
    }

    internal fun tool(operation: AdbTool, data: ByteArray? = null, output: ((ByteArray) -> Unit)? = null) =
        request(operation.service, output, data, operation.timeout)

    private fun request(service: String, consume: ((ByteArray) -> Unit)? = null,
                        data: ByteArray? = null, timeout: Long = 10): ByteArray {
        require(service.toByteArray().size < 4096)
        if (!socket.isConnected) connect()
        fun reset() { deadline = System.nanoTime() + timeout * 1_000_000_000L }
        reset()
        stream++
        send("OPEN", stream, 0, (service + "\u0000").toByteArray())
        var open = receive()
        while (open.name == "CLSE" && open.b in 1 until stream) open = receive()
        check(open.name == "OKAY" && open.a != 0 && open.b == stream)
        if (data != null) {
            var offset = 0
            while (offset < data.size) {
                reset()
                val end = minOf(offset + 4096, data.size)
                send("WRTE", stream, open.a, data.copyOfRange(offset, end))
                val ack = receive()
                check(ack.name == "OKAY" && ack.b == stream && ack.a == open.a)
                offset = end
            }
        }
        val output = ByteArrayOutputStream()
        val limit = if (service == CAPTURE) 16777216 else if (timeout != 10L) 4194304 else 65536
        while (true) {
            val packet = receive()
            check(packet.a == open.a && packet.b == stream)
            if (packet.name == "CLSE") {
                send("CLSE", stream, open.a)
                check(consume != null || output.size() > 0)
                return output.toByteArray()
            }
            check(packet.name == "WRTE" && output.size() + packet.body.size <= limit)
            send("OKAY", stream, open.a)
            if (consume != null) {
                reset()
                consume(packet.body)
            } else output.write(packet.body)
        }
    }

    private data class Packet(val name: String, val a: Int, val b: Int, val body: ByteArray)
    private fun ByteArray.checksum() = sumOf { it.toInt() and 255 }
    private fun send(name: String, a: Int, b: Int, body: ByteArray = byteArrayOf()) {
        val buffer = ByteBuffer.allocate(24 + body.size).order(ByteOrder.LITTLE_ENDIAN)
        buffer.put(name.toByteArray()).putInt(a).putInt(b).putInt(body.size).putInt(body.checksum())
        buffer.putInt(buffer.getInt(0).inv()).put(body)
        socket.getOutputStream().write(buffer.array())
    }

    private fun receive(): Packet {
        val ms = (deadline - System.nanoTime()) / 1_000_000L
        check(ms > 0)
        socket.soTimeout = ms.toInt()
        val bytes = ByteArray(24).also { input.readFully(it) }
        val header = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        val length = header.getInt(12)
        check(header.getInt(0).inv() == header.getInt(20) && length in 0..4096)
        val body = ByteArray(length).also { input.readFully(it) }
        check(body.checksum() == header.getInt(16))
        return Packet(String(bytes, 0, 4, Charsets.US_ASCII), header.getInt(4), header.getInt(8), body)
    }

    companion object {
        private const val CAPTURE = "exec:screencap -p"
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
