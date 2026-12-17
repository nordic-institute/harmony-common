package org.niis.harmony.buildlogic.wiring.workflows

import org.gradle.api.Project
import org.gradle.api.file.Directory
import org.gradle.api.file.RegularFile
import org.gradle.api.provider.Provider
import org.gradle.api.tasks.TaskProvider
import org.niis.harmony.buildlogic.internal.Mappers
import org.niis.harmony.buildlogic.internal.utils.BuildOutputPaths
import org.niis.harmony.buildlogic.internal.utils.toTaskName
import org.niis.harmony.buildlogic.models.DockerOutputMode
import org.niis.harmony.buildlogic.models.DockerTargetConfig
import org.niis.harmony.buildlogic.tasks.BuildDockerTask
import org.niis.harmony.buildlogic.wiring.PluginWiring

internal fun Project.registerDockerWorkflowForTarget(
  nameForTask: String,
  target: DockerTargetConfig,
  tools: PluginWiring.ToolProviders,
  version: Provider<String>,
  epoch: Provider<Long>,
  revision: Provider<String>,
  buildNumber: Provider<Int>,
  dependsOnTask: TaskProvider<*>,
  contextDirProvider: Provider<Directory>,
  dockerfileProvider: Provider<RegularFile>,
  stagingFingerprintProvider: Provider<RegularFile>,
  baseImageDigestsProvider: Provider<Map<String, String?>>,
  cacheRestoreOnly: Provider<Boolean>
): TaskProvider<BuildDockerTask> {
  val taskName = "buildDocker${nameForTask.toTaskName()}"
  return tasks.register(taskName, BuildDockerTask::class.java) {
    group = "packaging"
    description = "Builds the Docker image for '$nameForTask'."

    dependsOn(dependsOnTask)

    this.component.set(nameForTask)
    this.imageName.set(target.imageName)
    this.tags.set(target.tags)
    this.platforms.set(target.platforms)
    this.dockerExecutable.set(tools.docker)

    this.outputMode.set(target.outputMode)
    this.pullPolicy.set(target.pullPolicy)
    this.provenanceEnabled.set(target.provenanceEnabled)
    this.cacheEnabled.set(target.cacheEnabled)

    val cacheEnabled = this.cacheEnabled
    val outputMode = this.outputMode
    outputs.upToDateWhen { cacheEnabled.get() && outputMode.get() != DockerOutputMode.LOAD }
    outputs.doNotCacheIf("harmony.docker.cache=false or harmony.docker.outputMode=load") {
      !cacheEnabled.get() || outputMode.get() == DockerOutputMode.LOAD
    }

    this.sourceDateEpoch.set(epoch)
    this.version.set(version)
    this.vcsRevision.set(revision)
    this.dockerfile.set(dockerfileProvider)
    this.dockerContext.set(contextDirProvider)
    this.stagingFingerprint.set(stagingFingerprintProvider)
    this.buildNumber.set(buildNumber)
    this.cacheRestoreOnly.set(cacheRestoreOnly)

    val rawBaseImageDigests = target.baseImageDigests.orElse(
      target.trackBase.flatMap { tracked ->
        if (tracked) baseImageDigestsProvider else providers.provider { emptyMap<String, String?>() }
      }
    )

    this.baseImageDigestsForMarker = rawBaseImageDigests

    this.baseImageDigests.set(
      rawBaseImageDigests.map { original ->
        original.filterValues { it != null }.mapValues { (_, v) -> v!! }
      }
    )

    this.markerFile.set(BuildOutputPaths.dockerMarker(project, nameForTask, version))

    target.outputMode.map { mode ->
      when (mode) {
        DockerOutputMode.TAR -> this.tarOutput.set(BuildOutputPaths.dockerOutputTar(project, nameForTask, version))
        DockerOutputMode.OCI_DIR -> this.ociDirOutput.set(BuildOutputPaths.dockerOutputOciDir(project, nameForTask, version))
        DockerOutputMode.OCI_TAR -> this.ociTarOutput.set(BuildOutputPaths.dockerOutputOciTar(project, nameForTask, version))
        DockerOutputMode.LOAD -> { /* the image is loaded into the daemon, no file output */ }
      }
    }.get()
  }
}

internal fun Project.registerPrintDockerBaseDigestsTask(
  nameForTask: String,
  baseImageDigestsProvider: Provider<Map<String, String?>>
) {
  val taskName = "printDockerBaseDigests${nameForTask.toTaskName()}"
  tasks.register(taskName) {
    group = "help"
    description = "Prints Docker base image digests for '$nameForTask' (for security monitoring) as JSON."

    doLast {
      println(Mappers.json.writeValueAsString(baseImageDigestsProvider.get()))
    }
  }
}
