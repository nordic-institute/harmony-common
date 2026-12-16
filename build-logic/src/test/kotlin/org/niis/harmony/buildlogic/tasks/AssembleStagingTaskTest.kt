package org.niis.harmony.buildlogic.tasks

import org.gradle.api.GradleException
import org.gradle.testfixtures.ProjectBuilder
import org.niis.harmony.buildlogic.models.Scope
import org.niis.harmony.buildlogic.tasks.inputs.AliasedFileInput
import org.niis.harmony.buildlogic.tasks.inputs.AliasedPathInput
import java.io.File
import java.nio.file.Files
import java.security.MessageDigest
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AssembleStagingTaskTest {

  private val sha256Origin = "the property 'fixture.sha256' of /repos/component/pom.xml"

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

  @Test
  fun `a vendor file pinned by a pom that matches its checksum is staged`() {
    val projectDir = createTempDir()
    val zip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    val task = configuredTask(
      projectDir,
      manifestYaml(zip, include = listOf("present/**")),
      vendorPin = PomPin(expectedSha256 = sha256Of(zip), sha256Origin = sha256Origin)
    )

    task.execute()

    assertTrue(task.stagingDir.get().asFile.resolve("payload/present/real.txt").isFile)
  }

  @Test
  fun `a vendor file pinned by a pom with one byte changed fails naming what to correct`() {
    val projectDir = createTempDir()
    val zip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    val expectedSha256 = sha256Of(zip)
    val bytes = zip.readBytes()
    bytes[bytes.lastIndex] = (bytes.last() + 1).toByte()
    zip.writeBytes(bytes)
    val task = configuredTask(
      projectDir,
      manifestYaml(zip, include = listOf("present/**")),
      vendorPin = PomPin(expectedSha256 = expectedSha256, sha256Origin = sha256Origin)
    )

    val failure = assertFailsWith<GradleException> { task.execute() }

    assertEquals(
      "Vendor input 'fixture' does not match the checksum $sha256Origin states: " +
        "file fixture.zip, expected $expectedSha256, found ${sha256Of(zip)}.",
      failure.message
    )
    assertFalse(task.stagingDir.get().asFile.resolve("payload").exists())
  }

  @Test
  fun `a vendor file pinned by a pom that carries no checksum fails`() {
    val projectDir = createTempDir()
    val zip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    val task = configuredTask(
      projectDir,
      manifestYaml(zip, include = listOf("present/**")),
      vendorPin = PomPin(expectedSha256 = null, sha256Origin = null)
    )

    val failure = assertFailsWith<GradleException> { task.execute() }

    assertEquals(
      "Vendor input 'fixture' takes its version from a pom and reached the staging with no checksum.",
      failure.message
    )
    assertFalse(task.stagingDir.get().asFile.resolve("payload").exists())
  }

  @Test
  fun `a file of the component repository is staged and not its namesake in the project`() {
    val projectDir = createTempDir()
    projectDir.resolve("CHANGELOG.md").writeText("project text")
    val componentRepoDir = projectDir.resolve("component-repo").apply { mkdirs() }
    componentRepoDir.resolve("CHANGELOG.md").writeText("component text")
    val task = configuredTask(
      projectDir,
      """
      inputs:
        - do: copy
          from: "component:CHANGELOG.md"
          into: "doc/CHANGELOG.md"
      """.trimIndent(),
      vendorZip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    )
    task.componentRepoDir.set(componentRepoDir)
    task.componentPaths.set(
      listOf(
        task.project.objects.newInstance(AliasedPathInput::class.java).apply {
          alias.set("CHANGELOG.md")
          relBasePath.set("CHANGELOG.md")
        }
      )
    )

    task.execute()

    assertEquals("component text", task.stagingDir.get().asFile.resolve("doc/CHANGELOG.md").readText())
  }

  private data class PomPin(val expectedSha256: String?, val sha256Origin: String?)

  private fun sha256Of(file: File): String =
    MessageDigest.getInstance("SHA-256").digest(file.readBytes()).joinToString("") { "%02x".format(it) }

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
    projectPath: String? = null,
    vendorPin: PomPin? = null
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
          versionFromPom.set(vendorPin != null)
          expectedSha256.set(vendorPin?.expectedSha256)
          sha256Origin.set(vendorPin?.sha256Origin)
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
