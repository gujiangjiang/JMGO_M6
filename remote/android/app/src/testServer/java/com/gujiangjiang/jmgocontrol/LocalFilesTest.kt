package com.gujiangjiang.jmgocontrol

import com.gujiangjiang.jmgocontrol.settings.system.LocalFiles
import java.io.File
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class LocalFilesTest {
    @get:Rule val temp = TemporaryFolder()

    @Test fun createCopyMoveAndRemove() {
        val fs = LocalFiles(temp.root)
        val root = fs.root
        fs.create(root, "相册", true)
        val folder = fs.list(root).single()
        fs.create(folder, "a", false)
        val file = fs.list(folder).single()
        file.writeText("data")
        fs.transfer(folder, root, "copy", false)
        val copy = File(root, "copy/a")
        assertEquals("data", copy.readText())
        assertTrue(runCatching { fs.transfer(file, copy.parentFile!!, "a", true) }.isFailure)
        assertTrue(file.exists())
        fs.transfer(file, root, "renamed", true)
        assertFalse(file.exists())
        fs.remove(File(root, "copy"))
        assertEquals("data", File(root, "renamed").readText())
        assertFalse(copy.exists())
    }

    @Test fun rejectsTraversalAndSelfCopy() {
        val fs = LocalFiles(temp.root)
        for (name in listOf("../out", "Android", "..", "a/b", "")) {
            assertTrue(runCatching { fs.target(fs.root, name) }.isFailure)
        }
        assertTrue(runCatching { fs.remove(fs.root) }.isFailure)
        fs.create(fs.root, "a", true)
        val folder = fs.list(fs.root).single()
        assertTrue(runCatching { fs.transfer(folder, folder, "nested", false) }.isFailure)
    }
}
