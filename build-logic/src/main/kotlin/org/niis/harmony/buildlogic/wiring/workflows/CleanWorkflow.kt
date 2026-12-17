package org.niis.harmony.buildlogic.wiring.workflows

import org.gradle.api.Project
import org.gradle.api.Task
import org.gradle.api.tasks.Delete
import org.gradle.api.tasks.TaskProvider
import org.niis.harmony.buildlogic.internal.utils.BuildOutputPaths
import org.niis.harmony.buildlogic.internal.utils.toTaskName
import org.niis.harmony.buildlogic.models.ComponentConfig

internal fun Project.registerCleanWorkflows(
  components: Collection<ComponentConfig>
): TaskProvider<Task> {
  val cleanRootBuild = tasks.register("clean", Delete::class.java) {
    group = "build"
    description = "Deletes the root build/ directory."
    delete(layout.buildDirectory)
  }

  val componentCleanTasks = components.map { registerComponentCleanTask(it) }

  return tasks.register("cleanAll") {
    group = "cleanup"
    description = "Deletes the root build/ directory and every component's Maven target directories."
    dependsOn(cleanRootBuild, componentCleanTasks)
  }
}

private fun Project.registerComponentCleanTask(component: ComponentConfig): TaskProvider<Delete> {
  val taskSuffix = component.name.toTaskName()

  return tasks.register("clean$taskSuffix", Delete::class.java) {
    group = "cleanup"
    description = "Deletes every build output of '${component.name}' under build/ for all versions " +
      "and distros, its tasks' temporary directories and its Maven target directories."

    delete(BuildOutputPaths.componentOutputRoots(project, component.name))

    val taskTemporaryDirectories = listOf("compileJava$taskSuffix", "buildDocker$taskSuffix") +
      component.deb.distros.get().map { distro -> "buildDeb$taskSuffix${distro.toTaskName()}" }
    delete(taskTemporaryDirectories.map { layout.buildDirectory.dir("tmp/$it") })

    delete(
      providers.provider {
        fileTree(component.compile.repoDir) {
          include("**/pom.xml")
          exclude(MAVEN_EXCLUDED_DIRECTORIES)
        }.files.map { it.parentFile.resolve("target") }
      }
    )
  }
}
