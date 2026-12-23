package com.gujiangjiang.jmgocontrol.remote.adb

import java.io.InputStream
import java.io.OutputStream
import java.util.UUID

internal class AdbTool private constructor(val service: String, val timeout: Long = 120) {
    data class App(val id: String, val system: Boolean, val disabled: Boolean) {
        val protected get() = system || id.startsWith("com.gujiangjiang.jmgocontrol")
    }
    data class Item(val name: String, val dir: Boolean, val size: Long, val mtime: Long)
    enum class Action(val command: String, val expected: String = "Success") {
        CLEAR("clear"), UNINSTALL("uninstall"), ENABLE("enable", "new state: enabled"),
        DISABLE("disable-user --user 0", "new state: disabled-user")
    }

    companion object {
        const val LIMIT = 128 * 1024 * 1024
        val buffers = listOf("main", "system", "crash", "events", "all")
        val levels = listOf("V", "D", "I", "W", "E", "F")
        private val packageId = Regex("[a-zA-Z0-9_.]+")

        fun logs(buffer: String, level: String): AdbTool {
            require(buffer in buffers && level in levels)
            return AdbTool(AdbCommands.logs.replace("@buffer@", buffer).replace("@level@", level), 3600)
        }

        private fun DirectAdb.text(service: String, input: ByteArray? = null) =
            tool(AdbTool(service), input).toString(Charsets.UTF_8).trim()

        fun packages(adb: DirectAdb): List<App> {
            val lines = adb.text(AdbCommands.packages).lines()
            val system = lines.indexOf(":system")
            val disabled = lines.indexOf(":disabled")
            check(system >= 0 && disabled > system && lines.last() == ":end")
            val off = lines.drop(disabled + 1).toSet()
            return lines.take(disabled).mapIndexedNotNull { i, line ->
                val id = line.removePrefix("package:")
                if (line.startsWith("package:") && packageId.matches(id)) App(id, i > system, line in off) else null
            }.sortedBy { it.id }
        }

        fun details(adb: DirectAdb, app: App): String {
            require(packageId.matches(app.id))
            return adb.text(AdbCommands.details.replace("@package@", app.id))
        }

        fun change(adb: DirectAdb, app: App, action: Action) {
            require(!app.protected && packageId.matches(app.id))
            val result = adb.text(AdbCommands.change.replace("@package@", app.id).replace("@action@", action.command))
            check(result.endsWith(action.expected))
        }

        private fun quote(path: String): String {
            require((path == "/sdcard" || path.startsWith("/sdcard/")) && '\u0000' !in path)
            require(path.split('/').none { it == "." || it == ".." })
            return "'" + path.replace("'", "'\\''") + "'"
        }

        fun files(adb: DirectAdb, path: String): List<Item> {
            val records = adb.text(AdbCommands.listFiles.replace("@path@", quote(path))).split('\u0000')
            check(records.last() == "OK")
            return records.dropLast(1).map {
                val fields = it.substringBefore('\n').split(' ')
                val entry = it.substringAfter('\n')
                val name = entry.drop(1)
                require(entry.first() in "df" && name !in listOf("", ".", "..") && '/' !in name)
                Item(name, entry.first() == 'd', fields[0].toLong(), fields[1].toLong() * 1000)
            }
        }

        fun download(adb: DirectAdb, path: String, size: Long, out: OutputStream) {
            require(size >= 0)
            var remaining = size
            val suffix = java.io.ByteArrayOutputStream()
            adb.tool(AdbTool(AdbCommands.download.replace("@path@", quote(path)), 30)) { bytes ->
                val count = minOf(remaining, bytes.size.toLong()).toInt()
                out.write(bytes, 0, count)
                remaining -= count
                check(suffix.size() + bytes.size - count <= 2)
                suffix.write(bytes, count, bytes.size - count)
            }
            check(remaining == 0L && suffix.toString("UTF-8") == "OK")
        }

        fun readFile(input: InputStream): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) return out.toByteArray()
                require(out.size() + count <= LIMIT)
                out.write(buffer, 0, count)
            }
        }

        fun upload(adb: DirectAdb, path: String, name: String, data: ByteArray) {
            require('/' !in name && name.isNotEmpty() && data.size <= LIMIT)
            val command = AdbCommands.upload.replace("@size@", data.size.toString())
                .replace("@temp@", "'/sdcard/.jmgo-${UUID.randomUUID()}'").replace("@path@", quote("$path/$name"))
            check(adb.text(command, data) == "OK")
        }

        fun install(adb: DirectAdb, data: ByteArray) {
            require(data.isNotEmpty() && data.size <= LIMIT)
            val command = AdbCommands.install.replace("@size@", data.size.toString())
                .replace("@temp@", "'/data/local/tmp/jmgo-${UUID.randomUUID()}.apk'")
            check(adb.text(command, data).endsWith("Success"))
        }

        fun resetInstaller(adb: DirectAdb) {
            check(adb.text(AdbCommands.resetInstaller) == "Success")
        }
    }
}
