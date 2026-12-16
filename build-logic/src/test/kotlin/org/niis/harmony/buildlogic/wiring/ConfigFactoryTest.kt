package org.niis.harmony.buildlogic.wiring

import org.gradle.api.GradleException
import org.gradle.api.Project
import org.gradle.testfixtures.ProjectBuilder
import org.niis.harmony.buildlogic.models.ComponentConfig
import org.niis.harmony.buildlogic.models.VendorPin
import org.niis.harmony.buildlogic.models.VendorSource
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs

class ConfigFactoryTest {

  private val sha256OfA = "a".repeat(64)
  private val sha256OfB = "b".repeat(64)

  @Test
  fun `the component version is the one the root pom states even when a version property is set`() {
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.first.version=9.9.9
      harmony.version=8.8.8
      """.trimIndent()
    )
    writeRootPom(project, "repos/first", version = "1.2.3-SNAPSHOT")

    val config = componentConfig(project, "first")

    assertEquals("1.2.3-SNAPSHOT", config.version.get())
  }

  @Test
  fun `an artifact path takes the pom version at its version token`() {
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.first.compile.artifact.war=target/app-${'$'}{version}.war
      """.trimIndent()
    )
    writeRootPom(project, "repos/first", version = "1.2.3-SNAPSHOT")

    val config = componentConfig(project, "first")

    val war = config.compile.artifacts.get().getValue("war").get().asFile
    assertEquals(
      "repos/first/target/app-1.2.3-SNAPSHOT.war",
      war.relativeTo(project.projectDir).invariantSeparatorsPath
    )
  }

  @Test
  fun `two components each take a vendor version and its checksum from their own pom and prefix`() {
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.second.compile.repo=repos/second
      harmony.first.vendor.library.pomPropertyPrefix=first-library
      harmony.second.vendor.library.pomPropertyPrefix=second.library
      """.trimIndent()
    )
    writeRootPom(
      project, "repos/first", version = "1.2.3",
      properties = mapOf("first-library.version" to "4.5.6", "first-library.sha256" to sha256OfA)
    )
    writeRootPom(
      project, "repos/second", version = "1.2.3",
      properties = mapOf("second.library.version" to "7.8.9", "second.library.sha256" to sha256OfB)
    )

    assertEquals(VendorPin("4.5.6", sha256OfA), pomPin(componentConfig(project, "first"), "library"))
    assertEquals(VendorPin("7.8.9", sha256OfB), pomPin(componentConfig(project, "second"), "library"))
  }

  @Test
  fun `a vendor dependency with both a pom property prefix and a version property is refused`() {
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.first.vendor.library.pomPropertyPrefix=first-library
      harmony.vendor.library.version=9.9.9
      """.trimIndent()
    )
    writeRootPom(
      project, "repos/first", version = "1.2.3",
      properties = mapOf("first-library.version" to "4.5.6", "first-library.sha256" to sha256OfA)
    )
    val config = componentConfig(project, "first")

    val failure = assertFailsWith<GradleException> { config.vendor.resolveSource("library") }

    assertEquals(
      "Vendor dependency 'library' (required by component 'first') has both 'pomPropertyPrefix' and " +
        "'version'. A vendor version has one source.",
      failure.message
    )
  }

  @Test
  fun `a pom property prefix whose checksum the pom does not state is refused`() {
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.first.vendor.library.pomPropertyPrefix=first-library
      """.trimIndent()
    )
    writeRootPom(project, "repos/first", version = "1.2.3", properties = mapOf("first-library.version" to "4.5.6"))
    val config = componentConfig(project, "first")

    val failure = assertFailsWith<GradleException> { pomPin(config, "library") }

    assertEquals(
      "${rootPomPath(project, "repos/first")} does not state the property 'first-library.sha256'.",
      failure.message
    )
  }

  @Test
  fun `a checksum that is not 64 lowercase hexadecimal digits is refused`() {
    val uppercaseSha256 = "A".repeat(64)
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.first.vendor.library.pomPropertyPrefix=first-library
      """.trimIndent()
    )
    writeRootPom(
      project, "repos/first", version = "1.2.3",
      properties = mapOf("first-library.version" to "4.5.6", "first-library.sha256" to uppercaseSha256)
    )
    val config = componentConfig(project, "first")

    val failure = assertFailsWith<GradleException> { pomPin(config, "library") }

    assertEquals(
      "${rootPomPath(project, "repos/first")} states the property 'first-library.sha256' as " +
        "'$uppercaseSha256', which is not a SHA-256 of 64 lowercase hexadecimal digits.",
      failure.message
    )
  }

  @Test
  fun `a vendor dependency with a version property alone gives that version and no checksum`() {
    val project = project(
      """
      harmony.first.compile.repo=repos/first
      harmony.vendor.plain.version=4.5.6
      """.trimIndent()
    )
    writeRootPom(project, "repos/first", version = "1.2.3")

    val source = componentConfig(project, "first").vendor.resolveSource("plain")

    assertEquals(VendorSource.Property("4.5.6"), source)
  }

  private fun pomPin(config: ComponentConfig, dependency: String): VendorPin =
    assertIs<VendorSource.Pom>(config.vendor.resolveSource(dependency)).pin.get()

  private fun rootPomPath(project: Project, repo: String): String =
    project.layout.projectDirectory.dir(repo).file("pom.xml").asFile.absolutePath

  private fun project(gradleProperties: String): Project {
    val projectDir = Files.createTempDirectory("config-factory-test-").toFile()
    projectDir.deleteOnExit()
    projectDir.resolve("gradle.properties").writeText(gradleProperties + "\n")
    return ProjectBuilder.builder().withProjectDir(projectDir).build()
  }

  private fun writeRootPom(
    project: Project,
    repo: String,
    version: String,
    properties: Map<String, String> = emptyMap()
  ) {
    val propertyLines = properties.entries.joinToString("\n") { (name, value) -> "    <$name>$value</$name>" }
    val repoDir = project.projectDir.resolve(repo).apply { mkdirs() }
    repoDir.resolve("pom.xml").writeText(
      """
      |<?xml version="1.0" encoding="UTF-8"?>
      |<project xmlns="http://maven.apache.org/POM/4.0.0">
      |  <modelVersion>4.0.0</modelVersion>
      |  <version>$version</version>
      |  <properties>
      |$propertyLines
      |  </properties>
      |</project>
      |""".trimMargin()
    )
  }

  private fun componentConfig(project: Project, component: String): ComponentConfig =
    ConfigFactory.createComponentConfig(
      project,
      component,
      PluginWiring.ToolProviders(
        docker = project.provider { "docker" },
        git = project.provider { "git" },
        bash = project.provider { "bash" },
        execTimeoutSeconds = project.provider { 120L }
      )
    )
}
