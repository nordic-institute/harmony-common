package org.niis.harmony.buildlogic.wiring.workflows

import org.gradle.api.Project
import org.gradle.api.provider.Provider
import org.gradle.api.tasks.TaskProvider
import org.niis.harmony.buildlogic.internal.utils.BuildOutputPaths
import org.niis.harmony.buildlogic.internal.utils.toTaskName
import org.niis.harmony.buildlogic.models.ComponentConfig
import org.niis.harmony.buildlogic.tasks.CompileMavenComponentTask

internal val MAVEN_EXCLUDED_DIRECTORIES: List<String> = listOf(
  "**/target/**",
  "**/node/**",
  "**/node_modules/**",
  "**/dist/**",
  "**/src/main/resources/META-INF/resources/**",
  "**/Domibus-MSH-soapui-tests/**"
)

private val EXCLUDED_METADATA = listOf(
  ".git/**",
  ".idea/**",
  "**/*.iml",
  "**/*.md",
  "**/.gitignore"
)

private val SUBBUILD_DESCRIPTOR_PATTERNS = listOf(
  "**/package.json",
  "**/package-lock.json",
  "**/angular.json",
  "**/tsconfig*.json",
  "**/.npmrc",
  "**/.nvmrc"
)

internal fun Project.registerCompileWorkflow(
  component: ComponentConfig,
  cacheRestoreOnly: Provider<Boolean>
): TaskProvider<CompileMavenComponentTask> {
  val taskName = "compileJava${component.name.toTaskName()}"
  return tasks.register(taskName, CompileMavenComponentTask::class.java) {
    group = "build"
    description = "Compiles the Maven repository for component '${component.name}'."

    this.component.set(component.name)
    this.version.set(component.version)
    this.repoDir.set(component.compile.repoDir)
    this.mavenProfiles.set(component.compile.mavenProfiles)
    this.mavenGoals.set(component.compile.mavenGoals)
    this.mavenLocalRepo.set(component.compile.mavenLocalRepo)
    this.skipTests.set(component.compile.skipTests)
    this.javaVersion.set(component.compile.javaVersion)
    this.sourceDateEpoch.set(component.buildInfo.epoch)
    this.buildNumber.set(component.buildInfo.buildNumber)

    this.sources.from(
      providers.provider {
        fileTree(component.compile.repoDir.get().asFile) {
          include("**/src/**")
          include(SUBBUILD_DESCRIPTOR_PATTERNS)
          exclude(MAVEN_EXCLUDED_DIRECTORIES + EXCLUDED_METADATA)
        }.files
      }
    )
    this.poms.from(
      providers.provider {
        fileTree(component.compile.repoDir.get().asFile) {
          include("**/pom.xml")
          exclude(MAVEN_EXCLUDED_DIRECTORIES)
        }.files
      }
    )
    this.wrapper.from(
      component.compile.repoDir.map { it.dir(".mvn") },
      component.compile.repoDir.map { it.file("mvnw") },
      component.compile.repoDir.map { it.file("mvnw.cmd") }
    )

    this.markerFile.set(BuildOutputPaths.compileMarker(project, component.name, component.version))

    component.compile.artifacts.get().values.forEach { artifactProvider ->
      this.artifacts.from(artifactProvider)
    }

    this.cacheRestoreOnly.set(cacheRestoreOnly)
  }
}
