package org.niis.harmony.buildlogic.wiring.workflows

import org.gradle.api.GradleException
import org.gradle.api.Project
import org.gradle.api.artifacts.Configuration
import org.gradle.api.artifacts.ExternalModuleDependency
import org.gradle.api.artifacts.MinimalExternalModuleDependency
import org.gradle.api.artifacts.VersionCatalogsExtension
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.artifacts.repositories.InclusiveRepositoryContentDescriptor
import org.gradle.api.file.RegularFile
import org.gradle.api.provider.Provider
import org.niis.harmony.buildlogic.internal.utils.BuildOutputPaths
import org.niis.harmony.buildlogic.tasks.LintShellTask
import org.niis.harmony.buildlogic.tasks.TestShellTask
import org.niis.harmony.buildlogic.wiring.PluginWiring

private val BATS_LIBRARY_ALIASES = listOf("bats-core", "bats-support", "bats-assert", "bats-file")

internal fun Project.registerVerificationWorkflows(tools: PluginWiring.ToolProviders) {
  tasks.register("check") {
    group = "verification"
    description = "Runs the build-logic plugin's unit tests, the Bats tests under tests/ and shellcheck."
    dependsOn(gradle.includedBuild("build-logic").task(":test"))
    dependsOn("testShell")
    dependsOn("lintShell")
  }

  val batsArchives = resolveBatsArchives()

  tasks.register("testShell", TestShellTask::class.java) {
    group = "verification"
    description = "Runs the Bats cases under tests/ with the pinned bats-core, bats-support, bats-assert and bats-file."

    testsDirectory.set(layout.projectDirectory.dir("tests"))
    componentFiles.from(layout.projectDirectory.dir("components"))
    batsCoreArchive.set(batsArchives.getValue("bats-core"))
    batsSupportArchive.set(batsArchives.getValue("bats-support"))
    batsAssertArchive.set(batsArchives.getValue("bats-assert"))
    batsFileArchive.set(batsArchives.getValue("bats-file"))
    bashExecutable.set(tools.bash)
    workingDirectory.set(layout.projectDirectory)
    toolsDirectory.set(BuildOutputPaths.batsToolsDir(project))
    reportsDirectory.set(BuildOutputPaths.batsReportsDir(project))
  }

  val shellcheckRelease = resolveShellcheckArchive()

  tasks.register("lintShell", LintShellTask::class.java) {
    group = "verification"
    description = "Runs the pinned shellcheck over the shell files under components/, tests/ and doc/examples/."

    sourceFiles.from(
      layout.projectDirectory.dir("components"),
      layout.projectDirectory.dir("tests"),
      layout.projectDirectory.dir("doc/examples")
    )
    configurationFile.set(layout.projectDirectory.file(".shellcheckrc"))
    shellcheckArchive.set(shellcheckRelease)
    workingDirectory.set(layout.projectDirectory)
    toolsDirectory.set(BuildOutputPaths.shellcheckToolsDir(project))
    reportFile.set(BuildOutputPaths.shellcheckReport(project))
  }
}

private fun Project.resolveBatsArchives(): Map<String, Provider<RegularFile>> {
  val libraries = BATS_LIBRARY_ALIASES.associateWith { catalogLibrary(it) }
  repositories.exclusiveContent {
    forRepository {
      repositories.ivy {
        name = "BatsGitHubTagArchives"
        url = uri("https://github.com")
        patternLayout { artifact("[organisation]/[module]/archive/refs/tags/v[revision].[ext]") }
        metadataSources { artifact() }
      }
    }
    filter { libraries.values.forEach { includeLibrary(it) } }
  }

  val bats = createArchiveConfiguration("bats")
  libraries.values.forEach { addArchive(bats, it) }

  return libraries.mapValues { (_, library) -> archiveFile(bats, library) }
}

private fun Project.resolveShellcheckArchive(): Provider<RegularFile> {
  val library = catalogLibrary("shellcheck")
  repositories.exclusiveContent {
    forRepository {
      repositories.ivy {
        name = "ShellcheckGitHubReleases"
        url = uri("https://github.com")
        patternLayout {
          artifact("[organisation]/[module]/releases/download/v[revision]/[module]-v[revision].[classifier].[ext]")
        }
        metadataSources { artifact() }
      }
    }
    filter { includeLibrary(library) }
  }

  val shellcheck = createArchiveConfiguration("shellcheck")
  addArchive(shellcheck, library, shellcheckPlatform())

  return archiveFile(shellcheck, library)
}

private fun shellcheckPlatform(): String {
  val os = if (System.getProperty("os.name").startsWith("Mac")) "darwin" else "linux"
  val arch = System.getProperty("os.arch").let { if (it == "amd64") "x86_64" else it }
  return "$os.$arch"
}

private fun Project.catalogLibrary(alias: String): Provider<MinimalExternalModuleDependency> =
  extensions.getByType(VersionCatalogsExtension::class.java).named("libs").findLibrary(alias).orElseThrow {
    GradleException("Library '$alias' is missing from the version catalog build-logic/gradle/libs.versions.toml.")
  }

private fun InclusiveRepositoryContentDescriptor.includeLibrary(library: Provider<MinimalExternalModuleDependency>) {
  val module = library.get().module
  includeModule(module.group, module.name)
}

private fun Project.createArchiveConfiguration(configurationName: String): Configuration =
  configurations.create(configurationName) {
    isCanBeConsumed = false
    isCanBeResolved = true
    isTransitive = false
  }

private fun Project.addArchive(
  configuration: Configuration,
  library: Provider<MinimalExternalModuleDependency>,
  archiveClassifier: String? = null
) {
  dependencies.addProvider<MinimalExternalModuleDependency, ExternalModuleDependency>(configuration.name, library) {
    artifact {
      type = "tar.gz"
      extension = "tar.gz"
      classifier = archiveClassifier
    }
  }
}

private fun Project.archiveFile(
  configuration: Configuration,
  library: Provider<MinimalExternalModuleDependency>
): Provider<RegularFile> {
  val moduleName = library.get().module.name
  return layout.file(
    configuration.incoming.artifacts.resolvedArtifacts.map { artifacts ->
      artifacts.single { (it.id.componentIdentifier as ModuleComponentIdentifier).module == moduleName }.file
    }
  )
}
