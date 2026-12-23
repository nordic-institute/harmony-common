package org.niis.harmony.buildlogic.internal.utils

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class DebianChangesFileTest {

  private val builtFiles = listOf("harmony-smp_1.0.0-0_all.deb", "harmony-smp_1.0.0-0_arm64.buildinfo")

  @Test
  fun `indexedFileNames reads the Files field of an unsigned changes file`() {
    val changesFile = fixture("unsigned.changes")

    val names = DebianChangesFile.indexedFileNames(changesFile)

    assertEquals(builtFiles, names)
  }

  @Test
  fun `indexedFileNames ends the Files field before the OpenPGP armor of a clearsigned changes file`() {
    val changesFile = fixture("clearsigned.changes")

    val names = DebianChangesFile.indexedFileNames(changesFile)

    assertEquals(builtFiles, names)
  }

  @Test
  fun `indexedFileNames rejects a changes file without a Files field`() {
    val changesFile = createTempFile("Format: 1.8\n")

    val exception = assertFailsWith<IllegalArgumentException> {
      DebianChangesFile.indexedFileNames(changesFile)
    }

    assertTrue(exception.message.orEmpty().contains(changesFile.name))
  }

  @Test
  fun `indexedFileNames rejects a Files field without entries`() {
    val changesFile = createTempFile("Format: 1.8\nFiles:\n")

    val exception = assertFailsWith<IllegalArgumentException> {
      DebianChangesFile.indexedFileNames(changesFile)
    }

    assertTrue(exception.message.orEmpty().contains(changesFile.name))
  }

  @Test
  fun `indexedFileNames ignores an indented Files label inside the changelog`() {
    val changesFile = createTempFile(
      """
      Format: 1.8
      Changes:
       Files:
       ${builtFiles.first()}
      Files:
       00000000000000000000000000000000 1 misc optional ${builtFiles[0]}
       00000000000000000000000000000000 1 misc optional ${builtFiles[1]}
      """.trimIndent() + "\n"
    )

    val names = DebianChangesFile.indexedFileNames(changesFile)

    assertEquals(builtFiles, names)
  }

  private fun createTempFile(content: String): File {
    val tempFile = Files.createTempFile("debian-changes-", ".changes").toFile()
    tempFile.deleteOnExit()
    tempFile.writeText(content)
    return tempFile
  }

  private fun fixture(name: String): File {
    val resource = requireNotNull(javaClass.getResource("/debian-changes/$name")) { "Missing fixture $name" }
    return File(resource.toURI())
  }
}
