package com.gujiangjiang.jmgocontrol.settings.system

import java.io.File
import java.io.IOException

/** Only operate below the primary shared storage root. Never follow links during traversal. */
internal class LocalFiles(storage: File) {
    val root = storage.canonicalFile

    private fun checked(file: File): File {
        require(file.path.startsWith(root.path + File.separator) && file.canonicalFile == file)
        require(file != File(root, "Android") && !file.path.startsWith("$root/Android/"))
        return file
    }

    fun list(dir: File): List<File> {
        if (dir != root) checked(dir)
        return (dir.listFiles() ?: throw IOException()).filter {
            runCatching { checked(it); it.isDirectory || it.isFile }.getOrDefault(false)
        }.sortedWith(compareBy<File> { !it.isDirectory }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.name })
    }

    fun target(dir: File, name: String): File {
        require(name.isNotBlank() && name != "." && name != ".." && name.none { it == '/' || it == '\\' || it.isISOControl() })
        val dest = checked(File(dir, name))
        require(!dest.exists())
        return dest
    }

    fun create(dir: File, name: String, folder: Boolean) {
        val file = target(dir, name)
        check(if (folder) file.mkdir() else file.createNewFile())
    }

    fun transfer(source: File, dir: File, name: String, move: Boolean) {
        checked(source)
        val dest = target(dir, name)
        require(!dest.path.startsWith(source.path + "/", ignoreCase = true))
        if (move) {
            check(source.renameTo(dest))
            return
        }
        if (source.isDirectory) {
            check(dest.mkdir())
            for (child in source.listFiles() ?: throw IOException()) transfer(child, dest, child.name, false)
        } else {
            check(source.isFile && dest.createNewFile())
            try {
                source.inputStream().use { input -> dest.outputStream().use { output -> input.copyTo(output) } }
            } catch (e: IOException) {
                dest.delete()
                throw e
            }
        }
    }

    fun remove(file: File) {
        checked(file)
        if (file.isDirectory) for (child in file.listFiles() ?: throw IOException()) remove(child)
        check(file.delete())
    }
}
