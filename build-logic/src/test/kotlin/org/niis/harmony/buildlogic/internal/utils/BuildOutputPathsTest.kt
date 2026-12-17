package org.niis.harmony.buildlogic.internal.utils

import org.gradle.testfixtures.ProjectBuilder
import org.niis.harmony.buildlogic.models.Scope
import java.nio.file.Files
import java.nio.file.Path
import kotlin.io.path.relativeTo
import kotlin.test.Test
import kotlin.test.assertEquals

class BuildOutputPathsTest {

  private val project = ProjectBuilder.builder()
    .withProjectDir(Files.createTempDirectory("build-output-paths").toFile())
    .build()

  private val buildDir: Path
    get() = project.layout.buildDirectory.get().asFile.toPath()

  @Test
  fun `provides compile marker path`() {
    val marker = BuildOutputPaths.compileMarker(project, "ap", project.provider { "1.0.0" }).get().asFile.toPath()
    val relative = marker.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("metadata/compile/ap/1.0.0.json", relative)
  }

  @Test
  fun `provides docker marker path`() {
    val marker = BuildOutputPaths.dockerMarker(project, "ap", project.provider { "1.0.0" }).get().asFile.toPath()
    val relative = marker.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("metadata/docker/ap/1.0.0.json", relative)
  }

  @Test
  fun `provides deb marker path`() {
    val marker = BuildOutputPaths.debMarker(project, "ap", project.provider { "1.0.0" }, "jammy").get().asFile.toPath()
    val relative = marker.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("metadata/deb/ap/jammy/1.0.0.json", relative)
  }

  @Test
  fun `provides docker staging dir`() {
    val dir = BuildOutputPaths.dockerStagingDir(project, "ap").get().asFile.toPath()
    val relative = dir.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("staging/ap/docker", relative)
  }

  @Test
  fun `provides deb distro specific path`() {
    val dir = BuildOutputPaths.debStagingDir(project, "ap", "jammy").get().asFile.toPath()
    val relative = dir.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("staging/ap/deb/jammy", relative)
  }

  @Test
  fun `provides docker tar output path`() {
    val tar = BuildOutputPaths.dockerOutputTar(project, "ap", project.provider { "1.0.0" }).get().asFile.toPath()
    val relative = tar.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("docker/ap/1.0.0/image.tar", relative)
  }

  @Test
  fun `provides docker oci dir output path`() {
    val ociDir = BuildOutputPaths.dockerOutputOciDir(project, "ap", project.provider { "1.0.0" }).get().asFile.toPath()
    val relative = ociDir.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("docker/ap/1.0.0/image-oci", relative)
  }

  @Test
  fun `provides docker oci tar output path`() {
    val ociTar = BuildOutputPaths.dockerOutputOciTar(project, "ap", project.provider { "1.0.0" }).get().asFile.toPath()
    val relative = ociTar.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("docker/ap/1.0.0/image-oci.tar", relative)
  }

  @Test
  fun `provides docker staging fingerprint paths`() {
    val dockerFingerprint = BuildOutputPaths.stagingFingerprint(project, "ap", Scope.DOCKER).get().asFile.toPath()
    val dockerFingerprintRel = dockerFingerprint.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("metadata/staging/ap/docker/fingerprint.sha256", dockerFingerprintRel)
  }

  @Test
  fun `provides deb staging fingerprint paths`() {
    val debFingerprint = BuildOutputPaths.stagingFingerprint(project, "ap", Scope.DEB, "jammy").get().asFile.toPath()
    val debFingerprintRel = debFingerprint.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("metadata/staging/ap/deb/jammy/fingerprint.sha256", debFingerprintRel)
  }

  @Test
  fun `provides every component output root`() {
    val roots = BuildOutputPaths.componentOutputRoots(project, "ap").map {
      it.get().asFile.toPath().relativeTo(buildDir).toString().replace('\\', '/')
    }
    assertEquals(
      listOf(
        "staging/ap",
        "metadata/compile/ap",
        "metadata/staging/ap",
        "metadata/docker/ap",
        "metadata/deb/ap",
        "docker/ap",
        "deb/ap"
      ),
      roots
    )
  }

  @Test
  fun `provides bats tools dir`() {
    val dir = BuildOutputPaths.batsToolsDir(project).get().asFile.toPath()
    val relative = dir.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("tools/bats", relative)
  }

  @Test
  fun `provides bats reports dir`() {
    val dir = BuildOutputPaths.batsReportsDir(project).get().asFile.toPath()
    val relative = dir.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("reports/bats", relative)
  }

  @Test
  fun `provides shellcheck tools dir`() {
    val dir = BuildOutputPaths.shellcheckToolsDir(project).get().asFile.toPath()
    val relative = dir.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("tools/shellcheck", relative)
  }

  @Test
  fun `provides shellcheck report`() {
    val file = BuildOutputPaths.shellcheckReport(project).get().asFile.toPath()
    val relative = file.relativeTo(buildDir).toString().replace('\\', '/')
    assertEquals("reports/shellcheck/report.txt", relative)
  }
}
