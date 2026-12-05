package org.niis.harmony.buildlogic.wiring.workflows

import org.gradle.api.GradleException
import org.gradle.api.Project
import org.gradle.api.artifacts.ExternalModuleDependency
import org.gradle.api.artifacts.MinimalExternalModuleDependency
import org.gradle.api.artifacts.VersionCatalogsExtension
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.file.RegularFile
import org.gradle.api.provider.Provider
import org.niis.harmony.buildlogic.internal.utils.BuildOutputPaths
import org.niis.harmony.buildlogic.tasks.TestShellTask
import org.niis.harmony.buildlogic.wiring.PluginWiring

private val BATS_LIBRARY_ALIASES = listOf("bats-core", "bats-support", "bats-assert", "bats-file")

internal fun Project.registerVerificationWorkflows(tools: PluginWiring.ToolProviders) {
  tasks.register("check") {
    group = "verification"
    description = "Runs the build-logic plugin's unit tests and the Bats tests under tests/."
    dependsOn(gradle.includedBuild("build-logic").task(":test"))
    dependsOn("testShell")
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
}

private fun Project.resolveBatsArchives(): Map<String, Provider<RegularFile>> {
  val catalog = extensions.getByType(VersionCatalogsExtension::class.java).named("libs")
  val libraries = BATS_LIBRARY_ALIASES.associateWith { alias ->
    catalog.findLibrary(alias).orElseThrow {
      GradleException("Library '$alias' is missing from the version catalog build-logic/gradle/libs.versions.toml.")
    }
  }

  val gitHubTagArchives = repositories.ivy {
    name = "BatsGitHubTagArchives"
    url = uri("https://github.com")
    patternLayout { artifact("[organisation]/[module]/archive/refs/tags/v[revision].[ext]") }
    metadataSources { artifact() }
  }
  repositories.exclusiveContent {
    forRepositories(gitHubTagArchives)
    filter {
      libraries.values.forEach { library ->
        val module = library.get().module
        includeModule(module.group, module.name)
      }
    }
  }

  val bats = configurations.create("bats") {
    isCanBeConsumed = false
    isCanBeResolved = true
    isTransitive = false
  }
  libraries.values.forEach { library ->
    dependencies.addProvider<MinimalExternalModuleDependency, ExternalModuleDependency>(bats.name, library) {
      artifact {
        type = "tar.gz"
        extension = "tar.gz"
      }
    }
  }

  val resolvedArtifacts = bats.incoming.artifacts.resolvedArtifacts
  return libraries.mapValues { (_, library) ->
    val moduleName = library.get().module.name
    layout.file(
      resolvedArtifacts.map { artifacts ->
        artifacts.single { (it.id.componentIdentifier as ModuleComponentIdentifier).module == moduleName }.file
      }
    )
  }
}
