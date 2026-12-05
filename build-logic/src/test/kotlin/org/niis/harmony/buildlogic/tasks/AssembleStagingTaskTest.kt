package org.niis.harmony.buildlogic.tasks

import org.gradle.api.GradleException
import org.gradle.testfixtures.ProjectBuilder
import org.niis.harmony.buildlogic.models.Scope
import org.niis.harmony.buildlogic.tasks.inputs.AliasedFileInput
import org.niis.harmony.buildlogic.tasks.inputs.AliasedPathInput
import java.io.File
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AssembleStagingTaskTest {

  @Test
  fun `an include pattern matching zero files fails naming the pattern and the manifest`() {
    val projectDir = createTempDir()
    val zip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    val task = configuredTask(
      projectDir,
      manifestYaml(zip, include = listOf("missing/**"))
    )

    val failure = assertFailsWith<GradleException> { task.execute() }

    assertTrue("matched 0 files" in failure.message.orEmpty())
    assertTrue("'missing/**'" in failure.message.orEmpty())
    assertTrue("manifest.yml" in failure.message.orEmpty())
  }

  @Test
  fun `excludes apply before include-match counting`() {
    val projectDir = createTempDir()
    val zip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    val task = configuredTask(
      projectDir,
      manifestYaml(zip, include = listOf("present/**"), exclude = listOf("present/**"))
    )

    val failure = assertFailsWith<GradleException> { task.execute() }

    assertTrue("matched 0 files" in failure.message.orEmpty())
    assertTrue("'present/**'" in failure.message.orEmpty())
  }

  @Test
  fun `desktop junk never reaches the staging tree`() {
    val projectDir = createTempDir()
    val zip = zipFile(
      projectDir,
      mapOf(
        "present/real.txt" to "content",
        "present/.DS_Store" to "junk",
        "present/._real.txt" to "junk",
        "present/Thumbs.db" to "junk"
      )
    )
    val overlay = projectDir.resolve("overlay-src").apply { mkdirs() }
    overlay.resolve("etc.conf").writeText("overlay content")
    overlay.resolve(".DS_Store").writeText("junk")

    val task = configuredTask(
      projectDir,
      """
      inputs:
        - do: unpack
          from: "vendor:fixture"
          into: "payload/"
          include:
            - "present/**"
        - do: copy
          from: "project:overlay-src"
          into: "conf/"
      """.trimIndent(),
      vendorZip = zip,
      projectPath = "overlay-src"
    )

    task.execute()

    val staging = task.stagingDir.get().asFile
    assertTrue(staging.resolve("payload/present/real.txt").isFile)
    assertTrue(staging.resolve("conf/etc.conf").isFile)
    val staged = staging.walkTopDown().filter { it.isFile }.map { it.name }.toSet()
    assertFalse(".DS_Store" in staged)
    assertFalse("._real.txt" in staged)
    assertFalse("Thumbs.db" in staged)
  }

  @Test
  fun `a matching include stages the files and writes the fingerprint`() {
    val projectDir = createTempDir()
    val zip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    val task = configuredTask(
      projectDir,
      manifestYaml(zip, include = listOf("present/**"))
    )

    task.execute()

    assertTrue(task.stagingDir.get().asFile.resolve("payload/present/real.txt").isFile)
    val fingerprint = task.stagingFingerprint.get().asFile.readText().trim()
    assertEquals(64, fingerprint.length)
  }

  private fun manifestYaml(zip: File, include: List<String>, exclude: List<String> = emptyList()): String =
    buildString {
      appendLine("inputs:")
      appendLine("  - do: unpack")
      appendLine("    from: \"vendor:fixture\"")
      appendLine("    into: \"payload/\"")
      appendLine("    include:")
      include.forEach { appendLine("      - \"$it\"") }
      if (exclude.isNotEmpty()) {
        appendLine("    exclude:")
        exclude.forEach { appendLine("      - \"$it\"") }
      }
    }

  private fun configuredTask(
    projectDir: File,
    manifestYaml: String,
    vendorZip: File? = null,
    projectPath: String? = null
  ): AssembleStagingTask {
    val project = ProjectBuilder.builder().withProjectDir(projectDir).build()
    val manifestFile = projectDir.resolve("manifest.yml").apply { writeText(manifestYaml) }
    val zip = vendorZip ?: projectDir.resolve("fixture.zip")

    val task = project.tasks.register("assembleFixture", AssembleStagingTask::class.java).get()
    task.manifestFile.set(manifestFile)
    task.component.set("ap")
    task.cacheRestoreOnly.set(false)
    task.buildNumber.set(0)
    task.scope.set(Scope.DOCKER)
    task.sourceDateEpoch.set(1_600_000_000L)
    task.manifestFingerprint.set("fixture-fingerprint")
    task.vars.set(emptyMap<String, String>())
    task.vendorFiles.set(
      listOf(
        project.objects.newInstance(AliasedFileInput::class.java).apply {
          alias.set("fixture")
          file.set(zip)
        }
      )
    )
    projectPath?.let { path ->
      task.projectPaths.set(
        listOf(
          project.objects.newInstance(AliasedPathInput::class.java).apply {
            alias.set(path)
            relBasePath.set(path)
          }
        )
      )
    }
    task.stagingDir.set(projectDir.resolve("build/staging-fixture"))
    task.stagingFingerprint.set(projectDir.resolve("build/staging-fixture.sha256"))
    return task
  }

  private fun zipFile(projectDir: File, entries: Map<String, String>): File {
    val zip = projectDir.resolve("fixture.zip")
    ZipOutputStream(zip.outputStream()).use { out ->
      entries.forEach { (name, content) ->
        out.putNextEntry(ZipEntry(name))
        out.write(content.toByteArray())
        out.closeEntry()
      }
    }
    return zip
  }

  private fun createTempDir(): File {
    val dir = Files.createTempDirectory("assemble-staging-test-").toFile()
    dir.deleteOnExit()
    return dir
  }
}
