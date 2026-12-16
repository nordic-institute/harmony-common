package org.niis.harmony.buildlogic.wiring.workflows

import org.gradle.api.Project
import org.gradle.testfixtures.ProjectBuilder
import org.niis.harmony.buildlogic.tasks.inputs.AliasedFileInput
import org.niis.harmony.buildlogic.wiring.ConfigFactory
import org.niis.harmony.buildlogic.wiring.PluginWiring
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class StagingWorkflowTest {

  private val pinnedSha256 = "c".repeat(64)

  @Test
  fun `a vendor input a pom pins reaches the staging task flagged with its checksum and one a property states does not`() {
    val project = project(
      """
      harmony.example.compile.repo=repos/example
      harmony.example.deb.distros=anydistro
      harmony.example.vendor.pinned.pomPropertyPrefix=pinned-library
      harmony.vendor.plain.version=1.2.3
      """.trimIndent()
    )

    val pomFile = project.projectDir.resolve("repos/example/pom.xml").apply { parentFile.mkdirs() }
    pomFile.writeText(
      """
      <project>
        <version>0.0.1</version>
        <properties>
          <pinned-library.version>4.5.6</pinned-library.version>
          <pinned-library.sha256>$pinnedSha256</pinned-library.sha256>
        </properties>
      </project>
      """.trimIndent()
    )

    project.projectDir.resolve("components/example/manifest.yml").apply { parentFile.mkdirs() }.writeText(
      """
      inputs:
        - do: copy
          from: "vendor:pinned"
          into: "lib/"
        - do: copy
          from: "vendor:plain"
          into: "lib/"
      """.trimIndent()
    )

    val vendorInputs = stagingVendorInputs(project, "example").associateBy { it.alias.get() }

    val pinned = vendorInputs.getValue("pinned")
    assertTrue(pinned.versionFromPom.get())
    assertEquals(pinnedSha256, pinned.expectedSha256.get())
    assertEquals(
      "the property 'pinned-library.sha256' of ${pomFile.absolutePath}",
      pinned.sha256Origin.get()
    )

    val plain = vendorInputs.getValue("plain")
    assertFalse(plain.versionFromPom.get())
    assertFalse(plain.expectedSha256.isPresent)
  }

  private fun stagingVendorInputs(project: Project, component: String): List<AliasedFileInput> {
    val tools = PluginWiring.ToolProviders(
      docker = project.provider { "docker" },
      git = project.provider { "git" },
      bash = project.provider { "bash" },
      execTimeoutSeconds = project.provider { 120L }
    )
    val config = ConfigFactory.createComponentConfig(project, component, tools)
    val vendorFile = project.layout.file(project.provider { project.projectDir.resolve("vendor.bin") })
    val context = PluginWiring.BuildContext(
      root = project,
      build = ConfigFactory.createBuildConfig(project),
      components = mapOf(component to config),
      tools = tools,
      vendorResolver = { _, dependency, _ ->
        PluginWiring.VendorFile(file = vendorFile, source = config.vendor.resolveSource(dependency))
      }
    )
    val compileStandIn = project.tasks.register("compileStandIn")

    val stagingTasks = project.registerStagingWorkflows(config, context, dependsOn = compileStandIn)

    return stagingTasks.docker.get().vendorFiles.get()
  }

  private fun project(gradleProperties: String): Project {
    val projectDir = Files.createTempDirectory("staging-workflow-test-").toFile()
    projectDir.deleteOnExit()
    projectDir.resolve("gradle.properties").writeText(gradleProperties + "\n")
    return ProjectBuilder.builder().withProjectDir(projectDir).build()
  }
}
