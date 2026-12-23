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

  @Test
  fun `a vars value that is not one plain name fails before staging anything`() {
    val projectDir = createTempDir()
    val values = listOf(
      "", " ", " harmony-ap", ".", "..", "a..b", "/", "\\", "a/b", "a\\b", "/etc/x", "../../../../escaped"
    )

    val notRefused = values.filterNot { value ->
      val task = overlayTask(projectDir, into = "/")
      task.vars.set(mapOf("component" to value))
      val message = refusalOf(task)
      message != null && "'component'" in message && "'$value'" in message && "manifest.yml" in message &&
        !task.stagingDir.get().asFile.exists()
    }

    assertEquals(emptyList(), notRefused)
    assertFalse(projectDir.resolve("escaped").exists())
  }

  @Test
  fun `a plain vars value replaces the path segment it names`() {
    val projectDir = createTempDir()

    listOf("harmony-ap", "harmony-smp", "Name_1.0").forEach { value ->
      val task = overlayTask(projectDir, into = "/")
      task.vars.set(mapOf("component" to value))

      task.execute()

      assertEquals(listOf("usr/lib/$value/lib/settings.conf"), stagedFiles(task))
    }
  }

  @Test
  fun `an into that is not the root or a path of plain names is refused in an entry and in a route`() {
    val projectDir = createTempDir()
    val outside = projectDir.resolve("outside")
    val absolute = "/${outside.absolutePath}"
    val destinations = listOf(
      absolute, absolute.replace('/', '\\'), "", " ", " /x", "a//b", "a\\b", "./x", "a/./b",
      "..", "../x", "/../x", "a/../b", "a..b"
    )

    val notRefusedInEntry = destinations.filterNot { into ->
      namesIntoAndManifest(refusalOf(overlayTask(projectDir, into)), into)
    }
    val notRefusedInRoute = destinations.filterNot { into ->
      namesIntoAndManifest(refusalOf(routeTask(projectDir, into)), into)
    }

    assertEquals(emptyList<String>() to emptyList(), notRefusedInEntry to notRefusedInRoute)
    assertFalse(outside.exists())
  }

  @Test
  fun `the root and a path of plain names are staged from an entry and from a route`() {
    val projectDir = createTempDir()
    val prefixByInto = mapOf(
      "/" to "", "." to "", "./" to "", "usr/lib" to "usr/lib/", "/usr/lib/" to "usr/lib/", "/conf.d" to "conf.d/"
    )

    prefixByInto.forEach { (into, prefix) ->
      val fromEntry = overlayTask(projectDir, into).apply { execute() }
      assertEquals(listOf("${prefix}usr/lib/component/lib/settings.conf"), stagedFiles(fromEntry))

      val fromRoute = routeTask(projectDir, into).apply { execute() }
      assertEquals(listOf("${prefix}real.txt"), stagedFiles(fromRoute))
    }
  }

  @Test
  fun `a single file copied into a directory keeps its name`() {
    val projectDir = createTempDir()
    projectDir.resolve("notes.txt").writeText("notes")
    val stagedByInto = mapOf(
      "/" to "notes.txt", "." to "notes.txt", "./" to "notes.txt", "doc/" to "doc/notes.txt"
    )

    stagedByInto.forEach { (into, staged) ->
      val task = configuredTask(
        projectDir,
        """
        inputs:
          - do: copy
            from: "project:notes.txt"
            into: '$into'
        """.trimIndent(),
        vendorZip = zipFile(projectDir, mapOf("present/real.txt" to "content")),
        projectPath = "notes.txt"
      )

      task.execute()

      assertEquals(listOf(staged), stagedFiles(task))
    }
  }

  private fun overlayTask(projectDir: File, into: String): AssembleStagingTask {
    projectDir.resolve("overlay-src/usr/lib/component/lib").apply { mkdirs() }
      .resolve("settings.conf").writeText("overlay content")
    return configuredTask(
      projectDir,
      """
      inputs:
        - do: copy
          from: "project:overlay-src"
          into: '$into'
      """.trimIndent(),
      vendorZip = zipFile(projectDir, mapOf("present/real.txt" to "content")),
      projectPath = "overlay-src"
    )
  }

  private fun routeTask(projectDir: File, into: String): AssembleStagingTask =
    configuredTask(
      projectDir,
      """
      inputs:
        - do: unpack
          from: "vendor:fixture"
          into: .
          routes:
            - include: ["present/**"]
              into: '$into'
      """.trimIndent(),
      vendorZip = zipFile(projectDir, mapOf("present/real.txt" to "content"))
    )

  private fun refusalOf(task: AssembleStagingTask): String? =
    (runCatching { task.execute() }.exceptionOrNull() as? IllegalArgumentException)?.message

  private fun namesIntoAndManifest(refusal: String?, into: String): Boolean =
    refusal != null && "'$into'" in refusal && "manifest.yml" in refusal

  private fun stagedFiles(task: AssembleStagingTask): List<String> {
    val staging = task.stagingDir.get().asFile
    return staging.walkTopDown().filter { it.isFile }.map { it.relativeTo(staging).invariantSeparatorsPath }.toList()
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
