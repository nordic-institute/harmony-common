package org.niis.harmony.buildlogic.internal.utils

import org.gradle.api.Project
import org.gradle.api.file.Directory
import org.gradle.api.file.RegularFile
import org.gradle.api.provider.Provider
import org.niis.harmony.buildlogic.models.Scope

object BuildOutputPaths {
  fun compileMarker(project: Project, component: String, version: Provider<String>): Provider<RegularFile> =
    version.flatMap { project.layout.buildDirectory.file("metadata/compile/$component/$it.json") }

  fun componentOutputRoots(project: Project, component: String): List<Provider<Directory>> =
    listOf(
      "staging/$component",
      "metadata/compile/$component",
      "metadata/staging/$component",
      "metadata/docker/$component",
      "metadata/deb/$component",
      "docker/$component",
      "deb/$component"
    ).map { project.layout.buildDirectory.dir(it) }

  fun stagingFingerprint(project: Project, component: String, scope: Scope, distro: String? = null): Provider<RegularFile> {
    val scopeSegment = scope.name.lowercase()
    val path = if (scope == Scope.DEB && distro != null) {
      "metadata/staging/$component/deb/$distro/fingerprint.sha256"
    } else {
      "metadata/staging/$component/$scopeSegment/fingerprint.sha256"
    }
    return project.layout.buildDirectory.file(path)
  }

  fun debStagingDir(project: Project, component: String): Provider<Directory> =
    project.layout.buildDirectory.dir("staging/$component/deb")

  fun debStagingDir(project: Project, component: String, distro: String): Provider<Directory> =
    debStagingDir(project, component).map { it.dir(distro) }

  fun debMarker(project: Project, component: String, version: Provider<String>, distro: String): Provider<RegularFile> =
    version.flatMap { project.layout.buildDirectory.file("metadata/deb/$component/$distro/$it.json") }

  fun debOutputDir(project: Project, component: String, version: Provider<String>, distro: String): Provider<Directory> =
    version.flatMap { project.layout.buildDirectory.dir("deb/$component/$it/$distro") }

  fun dockerStagingDir(project: Project, component: String): Provider<Directory> =
    project.layout.buildDirectory.dir("staging/$component/docker")

  fun dockerMarker(project: Project, component: String, version: Provider<String>): Provider<RegularFile> =
    version.flatMap { project.layout.buildDirectory.file("metadata/docker/$component/$it.json") }

  fun dockerOutputTar(project: Project, component: String, version: Provider<String>): Provider<RegularFile> =
    version.flatMap { project.layout.buildDirectory.file("docker/$component/$it/image.tar") }

  fun dockerOutputOciDir(project: Project, component: String, version: Provider<String>): Provider<Directory> =
    version.flatMap { project.layout.buildDirectory.dir("docker/$component/$it/image-oci") }

  fun dockerOutputOciTar(project: Project, component: String, version: Provider<String>): Provider<RegularFile> =
    version.flatMap { project.layout.buildDirectory.file("docker/$component/$it/image-oci.tar") }

  fun batsToolsDir(project: Project): Provider<Directory> =
    project.layout.buildDirectory.dir("tools/bats")

  fun batsReportsDir(project: Project): Provider<Directory> =
    project.layout.buildDirectory.dir("reports/bats")

  fun shellcheckToolsDir(project: Project): Provider<Directory> =
    project.layout.buildDirectory.dir("tools/shellcheck")

  fun shellcheckReport(project: Project): Provider<RegularFile> =
    project.layout.buildDirectory.file("reports/shellcheck/report.txt")
}
