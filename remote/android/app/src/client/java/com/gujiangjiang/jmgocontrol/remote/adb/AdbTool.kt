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

        fun createFolder(adb: DirectAdb, path: String) {
            check(adb.text(AdbCommands.createFolder.replace("@path@", quote(path))) == "OK")
        }

        /** 删除文件或目录（路径须在 /sdcard 下，经 quote() 校验）。 */
        fun delete(adb: DirectAdb, path: String) {
            check(adb.text(AdbCommands.delete.replace("@path@", quote(path))) == "OK")
        }

        /** 重命名 / 移动（目标不存在时才执行，避免覆盖）。 */
        fun rename(adb: DirectAdb, source: String, target: String) {
            val src = quote(source); val dst = quote(target)
            check(src != dst && adb.text(AdbCommands.rename.replace("@src@", src).replace("@dst@", dst)) == "OK")
        }

        /** 复制文件或目录。 */
        fun copy(adb: DirectAdb, source: String, target: String) {
            val src = quote(source); val dst = quote(target)
            require(!target.startsWith("$source/"))
            check(src != dst && adb.text(AdbCommands.copy.replace("@src@", src).replace("@dst@", dst)) == "OK")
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

        fun settings(adb: DirectAdb, keys: Set<String> = AdbCommands.queries.keys): Map<String, Int> {
            val command = keys.joinToString("\n", AdbCommands.readPrefix + "\n", "\necho END") { key ->
                val query = AdbCommands.queries.getValue(key)
                "echo \"$key=\$($query)\""
            }
            val lines = adb.text(command).lines()
            check(lines.last() == "END")
            return lines.mapNotNull { line ->
                val key = line.substringBefore('=')
                val value = line.substringAfter('=').toIntOrNull(16) ?: return@mapNotNull null
                if (key in keys) key to value else null
            }.toMap()
        }

        fun adjust(adb: DirectAdb, key: String, value: Int) {
            val (command, allowed) = AdbCommands.controls.getValue(key)
            require(value in allowed)
            check(settings(adb, setOf(key))[key] in allowed)
            check(adb.text(command.replace("@value@", value.toString())) == "OK")
            check(settings(adb, setOf(key))[key] == value)
        }

        fun openPage(adb: DirectAdb, key: String) {
            val result = adb.text(AdbCommands.pages.getValue(key))
            check(result.lines().any { it.trim() == "Status: ok" })
        }

        private val receiver = Regex("[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+")
        fun startup(adb: DirectAdb): Map<String, Boolean> {
            val lines = adb.text(AdbCommands.bootList).lines()
            check(lines.last() == "END")
            return lines.dropLast(1).associate { line ->
                val id = line.substringAfter('=')
                check(receiver.matches(id) && line.take(2) in listOf("0=", "1="))
                id to line.startsWith("1=")
            }.filterKeys { !it.startsWith("com.gujiangjiang.jmgocontrol") }
        }

        fun setStartup(adb: DirectAdb, id: String, enable: Boolean): Map<String, Boolean> {
            require(receiver.matches(id) && startup(adb)[id] == !enable)
            val cmd = AdbCommands.bootChange.replace("@pkg@", id.substringBefore('/'))
                .replace("@component@", id).replace("@action@", if (enable) "enable" else "disable")
            check(adb.text(cmd).endsWith(if (enable) "new state: enabled" else "new state: disabled"))
            return startup(adb).also { check(it[id] == enable) }
        }
    }
}
