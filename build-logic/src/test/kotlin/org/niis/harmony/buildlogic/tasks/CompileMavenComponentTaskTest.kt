package org.niis.harmony.buildlogic.tasks

import org.gradle.testfixtures.ProjectBuilder
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class CompileMavenComponentTaskTest {

  @Test
  fun `selects Unix wrapper for macOS names`() {
    listOf("Mac OS X", "macOS", "darwin", "Darwin").forEach { osName ->
      assertMissingWrapper(osName, "mvnw")
    }
  }

  @Test
  fun `selects Windows wrapper for Windows names`() {
    listOf("Windows 10", "Windows 11", "win", "MSYS_NT-10.0", "MINGW64_NT-10.0", "CYGWIN_NT-10.0").forEach { osName ->
      assertMissingWrapper(osName, "mvnw.cmd")
    }
  }

  @Test
  fun `selects Unix wrapper for Linux names`() {
    listOf("Linux", "linux", "GNU/Linux").forEach { osName ->
      assertMissingWrapper(osName, "mvnw")
    }
  }

  @Test
  fun `selects Unix wrapper for unrecognized OS names`() {
    listOf("FreeBSD", "SunOS", "", "some-weird-os").forEach { osName ->
      assertMissingWrapper(osName, "mvnw")
    }
  }

  @Test
  fun `wrapper selection is case insensitive`() {
    assertMissingWrapper("DARWIN", "mvnw")
    assertMissingWrapper("WINDOWS", "mvnw.cmd")
    assertMissingWrapper("LINUX", "mvnw")
  }

  private fun assertMissingWrapper(osName: String, wrapperName: String) {
    val projectDir = Files.createTempDirectory("maven-wrapper-").toFile()
    val project = ProjectBuilder.builder().withProjectDir(projectDir).build()
    project.pluginManager.apply("java")
    val task = project.tasks.register("compileFixture", CompileMavenComponentTask::class.java).get()
    task.cacheRestoreOnly.set(false)
    task.repoDir.set(projectDir)
    task.javaVersion.set(21)
    task.mavenGoals.set(listOf("verify"))

    val originalOsName = System.getProperty("os.name")
    val failure = try {
      System.setProperty("os.name", osName)
      assertFailsWith<IllegalArgumentException> { task.execute() }
    } finally {
      if (originalOsName == null) System.clearProperty("os.name") else System.setProperty("os.name", originalOsName)
    }

    assertEquals(
      "Maven wrapper not found at: ${projectDir.resolve(wrapperName).absolutePath}",
      failure.message,
      "Wrapper selection for '$osName'"
    )
  }
}
