package org.niis.harmony.buildlogic.wiring

import org.gradle.api.Project
import org.gradle.api.attributes.Usage
import org.gradle.api.file.RegularFile
import org.gradle.api.provider.Provider
import org.niis.harmony.buildlogic.internal.utils.toTaskName
import org.niis.harmony.buildlogic.models.BuildConfig
import org.niis.harmony.buildlogic.models.ComponentConfig
import org.niis.harmony.buildlogic.models.VendorSource
import org.niis.harmony.buildlogic.providers.BaseImageDigestsValueSource
import org.niis.harmony.buildlogic.wiring.workflows.registerCleanWorkflows
import org.niis.harmony.buildlogic.wiring.workflows.registerCompileWorkflow
import org.niis.harmony.buildlogic.wiring.workflows.registerDebWorkflows
import org.niis.harmony.buildlogic.wiring.workflows.registerDockerWorkflowForTarget
import org.niis.harmony.buildlogic.wiring.workflows.registerPrintDockerBaseDigestsTask
import org.niis.harmony.buildlogic.wiring.workflows.registerStagingWorkflows
import org.niis.harmony.buildlogic.wiring.workflows.registerVerificationWorkflows

object PluginWiring {

  internal data class BuildContext(
    val root: Project,
    val build: BuildConfig,
    val components: Map<String, ComponentConfig>,
    val tools: ToolProviders,
    val vendorResolver: (component: String, dependency: String, classifier: String?) -> VendorFile
  )

  internal data class VendorFile(
    val file: Provider<RegularFile>,
    val source: VendorSource
  )

  data class ToolProviders(
    val docker: Provider<String>,
    val git: Provider<String>,
    val bash: Provider<String>,
    val execTimeoutSeconds: Provider<Long>
  )

  fun applyTo(root: Project) {
    configureVendorRepositories(root)

    val context = createBuildContext(root)

    root.registerCleanWorkflows(context.components.values)
    root.registerVerificationWorkflows(context.tools)

    context.components.values.forEach { componentConfig ->
      registerComponentWorkflows(componentConfig, context)
    }
  }

  private fun createBuildContext(root: Project): BuildContext {
    val buildConfig = ConfigFactory.createBuildConfig(root)

    val tools = createToolProviders(root)
    val components = buildConfig.components.get()
      .associateWith { name -> ConfigFactory.createComponentConfig(root, name, tools) }

    val vendorFiles = mutableMapOf<Triple<String, String, String?>, VendorFile>()
    val vendorResolver = { componentName: String, dependency: String, classifier: String? ->
      vendorFiles.getOrPut(Triple(componentName, dependency, classifier)) {
        resolveVendorFile(root, components.getValue(componentName), dependency, classifier)
      }
    }

    return BuildContext(root, buildConfig, components, tools, vendorResolver)
  }

  private fun createToolProviders(root: Project): ToolProviders = ToolProviders(
    docker = root.providers.gradleProperty("harmony.exec.docker").orElse("docker"),
    git = root.providers.gradleProperty("harmony.exec.git").orElse("git"),
    bash = root.providers.gradleProperty("harmony.exec.bash").orElse("bash"),
    execTimeoutSeconds = root.providers.gradleProperty("harmony.exec.timeoutSec")
      .map { it.toLong() }
      .orElse(120L)
  )

  private fun registerComponentWorkflows(component: ComponentConfig, context: BuildContext) {
    val compileTask = context.root.registerCompileWorkflow(component, context.build.cache.restoreOnly)
    val stagingTasks = context.root.registerStagingWorkflows(component, context, dependsOn = compileTask)

    val dockerfileProvider = stagingTasks.docker.flatMap { it.stagingDir.file("Dockerfile") }

    val sourceDockerfile = context.root.layout.projectDirectory
      .file("components/${component.name}/packaging/docker/Dockerfile")
    val baseImageDigestsProvider = context.root.providers.of(BaseImageDigestsValueSource::class.java) {
      parameters.dockerExecutable.set(context.tools.docker)
      parameters.dockerfile.set(sourceDockerfile)
      parameters.execTimeoutSeconds.set(context.tools.execTimeoutSeconds)
    }

    context.root.registerDockerWorkflowForTarget(
      nameForTask = component.name,
      target = component.docker,
      tools = context.tools,
      version = component.version,
      epoch = component.buildInfo.epoch,
      revision = component.buildInfo.revision,
      buildNumber = component.buildInfo.buildNumber,
      dependsOnTask = stagingTasks.docker,
      contextDirProvider = stagingTasks.docker.flatMap { it.stagingDir },
      dockerfileProvider = dockerfileProvider,
      stagingFingerprintProvider = stagingTasks.docker.flatMap { it.stagingFingerprint },
      baseImageDigestsProvider = baseImageDigestsProvider,
      cacheRestoreOnly = context.build.cache.restoreOnly
    )

    context.root.registerPrintDockerBaseDigestsTask(
      nameForTask = component.name,
      baseImageDigestsProvider = baseImageDigestsProvider
    )

    val debTasksByDistro = context.root.registerDebWorkflows(component, context, stagingTasks.debByDistro)

    context.root.tasks.register("buildDeb${component.name.toTaskName()}") {
      group = "packaging"
      description = "Builds Debian packages for '${component.name}' for all configured distros."
      dependsOn(debTasksByDistro.values)
    }
  }

  private fun resolveVendorFile(
    project: Project,
    componentConfig: ComponentConfig,
    dependency: String,
    classifier: String?
  ): VendorFile {
    val source = componentConfig.vendor.resolveSource(dependency)
    val version: Provider<String> = when (source) {
      is VendorSource.Pom -> source.pin.map { it.version }
      is VendorSource.Property -> project.provider { source.version }
    }

    val config = project.configurations.detachedConfiguration().apply {
      isTransitive = false
      attributes.attribute(
        Usage.USAGE_ATTRIBUTE,
        project.objects.named(Usage::class.java, Usage.JAVA_RUNTIME)
      )
      dependencies.addLater(
        version.map {
          project.dependencies.create(componentConfig.vendor.resolveNotation(dependency, it, classifier))
        }
      )

      if (source is VendorSource.Pom) {
        resolutionStrategy.disableDependencyVerification()
      }
    }

    return VendorFile(
      file = project.layout.file(project.provider { config.singleFile }),
      source = source
    )
  }

  private fun configureVendorRepositories(root: Project) {
    root.repositories.apply {
      exclusiveContent {
        forRepository {
          ivy {
            name = "S6OverlayReleases"
            url = root.uri("https://github.com/just-containers/s6-overlay/releases/download")
            patternLayout { artifact("v[revision]/[artifact]-[classifier].[ext]") }
            metadataSources { artifact() }
          }
        }
        filter { includeModule("s6-overlay", "s6-overlay") }
      }
      exclusiveContent {
        forRepository {
          ivy {
            name = "LiquibaseReleases"
            url = root.uri("https://github.com/liquibase/liquibase/releases/download")
            patternLayout { artifact("v[revision]/liquibase-[revision].[ext]") }
            metadataSources { artifact() }
          }
        }
        filter { includeModule("liquibase", "liquibase") }
      }
      exclusiveContent {
        forRepository {
          ivy {
            name = "ApacheTomcatArchives10"
            url = root.uri("https://archive.apache.org/dist/tomcat/tomcat-10")
            patternLayout { artifact("v[revision]/bin/apache-tomcat-[revision].[ext]") }
            metadataSources { artifact() }
          }
        }
        filter { includeModule("apache", "tomcat") }
      }
      mavenCentral()
    }
  }
}
