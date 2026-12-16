package org.niis.harmony.buildlogic.tasks

import org.apache.commons.codec.digest.DigestUtils
import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.FileSystemOperations
import org.gradle.api.file.ProjectLayout
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.CacheableTask
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputDirectory
import org.gradle.api.tasks.InputFile
import org.gradle.api.tasks.Internal
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.OutputFile
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.process.ExecOperations
import org.niis.harmony.buildlogic.internal.Constants
import org.niis.harmony.buildlogic.internal.Mappers
import org.niis.harmony.buildlogic.internal.utils.DebianChangelog
import org.niis.harmony.buildlogic.internal.utils.DebianChangesFile
import org.niis.harmony.buildlogic.internal.utils.ProcessRunner
import org.niis.harmony.buildlogic.models.DebBuildMarker
import org.niis.harmony.buildlogic.models.PullPolicy
import java.io.ByteArrayInputStream
import java.io.File
import java.io.SequenceInputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import javax.inject.Inject

@CacheableTask
abstract class BuildDebTask @Inject constructor(
  private val execOps: ExecOperations,
  private val fileSystemOperations: FileSystemOperations,
  private val layout: ProjectLayout
) : DefaultTask() {

  @get:Internal
  abstract val component: Property<String>

  @get:Internal
  abstract val cacheRestoreOnly: Property<Boolean>

  @get:Internal
  abstract val buildNumber: Property<Int>

  @get:Internal
  abstract val dockerExecutable: Property<String>

  @get:Input
  abstract val version: Property<String>

  @get:Input
  abstract val debSign: Property<Boolean>

  @get:Input
  abstract val sourceDateEpoch: Property<Long>

  @get:Input
  abstract val packageName: Property<String>

  @get:Input
  abstract val debRevision: Property<Int>

  @get:Input
  abstract val distro: Property<String>

  @get:InputDirectory
  @get:PathSensitive(PathSensitivity.RELATIVE)
  abstract val stagingDeb: DirectoryProperty

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val stagingFingerprint: RegularFileProperty

  @get:Internal
  abstract val debKeyId: Property<String>

  @get:Internal
  abstract val gpgHome: Property<String>

  @get:Input
  abstract val builderImage: Property<String>

  @get:Input
  abstract val builderImageTag: Property<String>

  @get:Input
  abstract val builderPullPolicy: Property<PullPolicy>

  @get:OutputDirectory
  abstract val debOutDir: DirectoryProperty

  @get:OutputFile
  abstract val markerFile: RegularFileProperty

  private data class Workspace(
    val rootDir: File,
    val sourceDir: File,
    val debianDir: File
  )

  @TaskAction
  fun execute() {
    check(!(cacheRestoreOnly.get())) {
      """
      Build cache miss: This task requires cached artifacts but none were found.

      Build number: #${buildNumber.orNull ?: "unknown"}
      Component:    ${component.get()}
      Version:      ${version.get()}
      Distro:       ${distro.get()}
      """.trimIndent()
    }

    val workspace = setupWorkspace()
    prepareDebianDirectoryFromStaging(workspace)
    val signingHome = validatedSigningHome()

    logger.lifecycle(
      "Building Debian package for component='{}', distro='{}', sign={}, dockerImage='{}:{}'",
      component.get(),
      distro.get(),
      debSign.get(),
      builderImage.get(),
      builderImageTag.get()
    )

    val image = builderImage.get().takeIf { it.isNotBlank() }
      ?: throw GradleException("Debian builder image repository is required (set harmony.deb.builder.image).")
    val tag = builderImageTag.get().takeIf { it.isNotBlank() }
      ?: throw GradleException("Debian builder image tag is required (set harmony.deb.builder.tag).")
    val builderImageRef = "$image:$tag"

    pullBuilderImage(builderImageRef)
    executeInDocker(
      workspace,
      builderImageRef,
      listOf(
        "dpkg-buildpackage",
        Constants.DebianPackaging.FLAG_BINARY_ONLY,
        Constants.DebianPackaging.FLAG_FAKEROOT
      ) + Constants.DebianPackaging.UNSIGNED_FLAGS
    )

    val changesFile = findChangesFile(workspace.rootDir)
    var artifactsToPublish = parseArtifactsFromChangesFile(changesFile, workspace.rootDir)

    if (signingHome != null) {
      val keyId = debKeyId.get()
      val buildInfoFile = changesFile.resolveSibling("${changesFile.nameWithoutExtension}.buildinfo")
      signFile(buildInfoFile, signingHome, keyId)
      executeInDocker(
        workspace,
        builderImageRef,
        listOf("dpkg-genchanges", "-b", "-O/build/${changesFile.name}")
      )
      signFile(changesFile, signingHome, keyId)
      artifactsToPublish = parseArtifactsFromChangesFile(changesFile, workspace.rootDir)
    }

    val publishedArtifacts = publishArtifacts(artifactsToPublish, debOutDir.get().asFile)
    writeDeterministicMarker(publishedArtifacts)
  }

  private fun setupWorkspace(): Workspace {
    val rootDir = temporaryDir.resolve("deb-build-root").apply {
      deleteRecursively()
      mkdirs()
    }
    val sourceDir = rootDir.resolve("source-package").apply { mkdirs() }
    val debianDir = sourceDir.resolve("debian").apply { mkdirs() }

    return Workspace(rootDir, sourceDir, debianDir)
  }

  private fun prepareDebianDirectoryFromStaging(workspace: Workspace) {
    val stagingRoot = stagingDeb.get().asFile
    val debSource = stagingRoot.resolve("deb")

    require(debSource.isDirectory) {
      "Debian control directory is missing at '${debSource.absolutePath}' for component='${component.get()}', distro='${distro.get()}'. " +
      "Ensure the manifest copies control files into '/deb' for scope=deb and the current distro."
    }

    fileSystemOperations.copy {
      from(debSource)
      into(workspace.debianDir)
    }

    workspace.debianDir.resolve("changelog").writeText(
      DebianChangelog.singleEntry(
        controlText = workspace.debianDir.resolve("control").readText(),
        debianVersion = DebianChangelog.version(version.get(), debRevision.get()),
        epochSeconds = sourceDateEpoch.get(),
        zone = Constants.DebianPackaging.CHANGELOG_ZONE
      )
    )

    validateInstallFile(workspace, stagingRoot)
    validateConffilesInStaging(workspace, stagingRoot)
  }

  private fun validateInstallFile(workspace: Workspace, stagingRoot: File) {
    val installFile = workspace.debianDir.resolve("install")

    check(installFile.exists()) {
      """
      debian/install file is missing for component='${component.get()}', distro='${distro.get()}'.
      This file is required to specify which directories from staging should be packaged.
      Create it at: components/${component.get()}/packaging/deb/generic/install
      """.trimIndent()
    }

    val declaredPaths = installFile.readLines()
      .filter { it.isNotBlank() && !it.startsWith("#") }
      .map { line ->
        line.trim().split(Regex("\\s+")).first().removePrefix("/")
      }
      .filter { it.isNotBlank() }

    val missingPaths = declaredPaths.filter { path ->
      !stagingRoot.resolve(path).exists()
    }

    check(missingPaths.isEmpty()) {
      """
      debian/install references paths that don't exist in staging for component='${component.get()}':
      ${missingPaths.joinToString("\n") { "  - /$it" }}
      Ensure manifest.yml generates these paths or update debian/install
      """.trimIndent()
    }

    val stagingDirectories = stagingRoot.listFiles()
      ?.filter { it.isDirectory && it.name != "deb" }
      ?.map { it.name }
      ?.toSet()
      ?: emptySet()

    val undeclaredPaths = stagingDirectories - declaredPaths.toSet()

    if (undeclaredPaths.isNotEmpty()) {
      logger.warn(
        """
        Staging directories not declared in debian/install for component='${component.get()}':
        ${undeclaredPaths.sorted().joinToString("\n") { "  - /$it" }}
        These directories will NOT be included in the .deb package.
        """.trimIndent()
      )
    }

    logger.info(
      "Validated debian/install for component='${component.get()}': ${declaredPaths.size} paths declared, ${missingPaths.size} missing, ${undeclaredPaths.size} undeclared"
    )
  }

  private fun validateConffilesInStaging(workspace: Workspace, stagingRoot: File) {
    val conffilesFile = workspace.debianDir.resolve("conffiles")
    if (!conffilesFile.isFile) {
      return
    }

    val declaredConffiles = conffilesFile.readLines()
      .map { it.trim() }
      .filter { it.isNotBlank() && !it.startsWith("#") }
      .map { line -> line.split(Regex("\\s+")).first().removePrefix("/") }
      .filter { it.isNotBlank() }

    val missingConffiles = declaredConffiles.filter { relPath ->
      !stagingRoot.resolve(relPath).exists()
    }

    check(missingConffiles.isEmpty()) {
      """
      debian/conffiles references paths missing from staging for component='${component.get()}', distro='${distro.get()}':
      ${missingConffiles.joinToString("\n") { "  - /$it" }}
      Ensure manifest.yml materializes every declared conffile into staging.
      """.trimIndent()
    }

    logger.info(
      "Validated debian/conffiles for component='${component.get()}': ${declaredConffiles.size} entries."
    )
  }

  private fun validatedSigningHome(): File? {
    if (!debSign.get()) {
      return null
    }

    val keyId = requireSigningKeyId()
    val configuredHome = gpgHome.orNull?.takeIf { it.isNotBlank() }
      ?: throw GradleException(
        "Signing is enabled for component='${component.get()}' but no GnuPG home was configured. " +
          "Set 'harmony.${component.get()}.deb.gpgHome' or 'harmony.deb.gpgHome'."
      )

    val hostHome = File(configuredHome)
    require(hostHome.isDirectory) {
      "Configured GnuPG home '${hostHome.absolutePath}' does not exist or is not a directory."
    }

    logger.info(
      "Using GnuPG home '{}' to sign component='{}' with key '{}'",
      hostHome.absolutePath,
      component.get(),
      keyId
    )

    return hostHome
  }

  private fun signFile(file: File, home: File, keyId: String) {
    val signedFile = file.resolveSibling("${file.name}.asc")
    logger.lifecycle("Signing Debian metadata: {}", file.name)

    SequenceInputStream(file.inputStream(), ByteArrayInputStream(byteArrayOf(10))).use { input ->
      execOps.exec {
        commandLine(
          "gpg", "--homedir", home.absolutePath, "--batch", "--no-tty",
          "--weak-digest", "SHA1", "--weak-digest", "RIPEMD160",
          "--utf8-strings", "--textmode", "--armor", "--openpgp",
          "--personal-digest-preferences", "SHA512 SHA384 SHA256 SHA224",
          "--local-user", keyId, "--output", signedFile.absolutePath, "--clearsign"
        )
        standardInput = input
        isIgnoreExitValue = false
      }
    }

    Files.move(signedFile.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
  }

  private fun executeInDocker(workspace: Workspace, builderImageRef: String, containerCommand: List<String>) {
    val command = buildList {
      add(dockerExecutable.get())
      addAll(listOf("run", "--rm"))
      add("--network"); add("none")
      add("--user"); add(resolveUidGid())
      add("--env"); add("TZ=UTC")
      add("--env"); add("SOURCE_DATE_EPOCH=${sourceDateEpoch.get()}")
      add("--env"); add("STAGING_DIR=/staging")
      add("--volume"); add("${workspace.rootDir.absolutePath}:/build")
      add("--volume"); add("${stagingDeb.get().asFile.absolutePath}:/staging:ro")
      add("--workdir"); add("/build/source-package")
      add(builderImageRef)
      addAll(containerCommand)
    }

    execOps.exec {
      commandLine(command)
      isIgnoreExitValue = false
    }
  }

  private fun pullBuilderImage(builderImageRef: String) {
    val policy = builderPullPolicy.get()

    when (policy) {
      PullPolicy.ALWAYS -> {
        executeDockerPull(
          builderImageRef,
          "Failed to pull builder image '$builderImageRef' (pullPolicy=always)."
        )
      }

      PullPolicy.IF_NOT_PRESENT -> {
        val inspectResult = ProcessRunner.execute(
          listOf(dockerExecutable.get(), "image", "inspect", builderImageRef)
        )

        if (inspectResult.isSuccess) {
          logger.lifecycle("Using existing local builder image '{}'", builderImageRef)
          return
        }

        executeDockerPull(
          builderImageRef,
          "Builder image '$builderImageRef' not found locally and pull failed (pullPolicy=${PullPolicy.IF_NOT_PRESENT.rawValue})."
        )
      }

      PullPolicy.NEVER -> {
        val inspectResult = ProcessRunner.execute(
          listOf(dockerExecutable.get(), "image", "inspect", builderImageRef)
        )

        if (!inspectResult.isSuccess) {
          throw GradleException(
            "Builder image '$builderImageRef' not found locally (pullPolicy=never). " +
            "The image must be available locally when using pullPolicy=never."
          )
        }
        logger.lifecycle("Using local builder image '{}' (pullPolicy=never)", builderImageRef)
      }
    }
  }

  private fun executeDockerPull(builderImageRef: String, failureSummary: String) {
    val result = ProcessRunner.execute(
      command = listOf(dockerExecutable.get(), "pull", builderImageRef),
      timeoutSeconds = Constants.ProcessExecution.IMAGE_PULL_TIMEOUT_SECONDS
    )

    if (!result.isSuccess) {
      throw GradleException(
        "$failureSummary Exit code=${result.exitCode}, stderr=${result.stderr}\n" +
        "Pull output:\n${result.stdout}"
      )
    }

    val verdict = result.stdout.lineSequence()
      .filter { it.startsWith("Digest: ") || it.startsWith("Status: ") }
      .joinToString(", ")
      .ifEmpty { "no digest or status line in the captured output" }

    logger.lifecycle("Pulled builder image '{}'. {}", builderImageRef, verdict)
  }

  private fun findChangesFile(buildRootDir: File): File {
    val changesFile = buildRootDir.walk()
      .filter { it.isFile && it.name.endsWith(".changes") }
      .maxByOrNull { it.lastModified() }
      ?: throw GradleException("No .changes file found in ${buildRootDir.absolutePath} after dpkg-buildpackage.")

    logger.info("Found .changes file, parsing artifacts from: ${changesFile.name}")
    return changesFile
  }

  private fun publishArtifacts(artifactsToPublish: List<File>, outputDir: File): List<File> {
    outputDir.mkdirs()

    val publishedFiles = mutableListOf<File>()
    artifactsToPublish.forEach { sourceFile ->
      val destinationFile = outputDir.resolve(sourceFile.name)
      Files.move(sourceFile.toPath(), destinationFile.toPath(), StandardCopyOption.REPLACE_EXISTING)
      publishedFiles.add(destinationFile)
    }

    logger.lifecycle(
      "Published {} Debian artifacts to {}:\n{}",
      publishedFiles.size,
      outputDir.absolutePath,
      publishedFiles.joinToString("\n") { " - ${it.name}" }
    )

    return publishedFiles
  }

  private fun parseArtifactsFromChangesFile(changesFile: File, baseDir: File): List<File> {
    val indexedFiles = DebianChangesFile.indexedFileNames(changesFile).map { baseDir.resolve(it) }

    val missingFiles = indexedFiles.filterNot { it.exists() }
    if (missingFiles.isNotEmpty()) {
      throw GradleException(
        "${changesFile.name} indexes files that dpkg-buildpackage did not leave in ${baseDir.absolutePath}: " +
          missingFiles.joinToString { it.name }
      )
    }

    return (indexedFiles + changesFile).distinct()
  }

  private fun requireSigningKeyId(): String {
    return debKeyId.orNull?.takeIf { it.isNotBlank() }
      ?: throw GradleException(
        "Signing is enabled for component='${component.get()}' but 'harmony.${component.get()}.deb.keyId' was not provided."
      )
  }

  private fun resolveUidGid(): String {
    return try {
      val uidResult = ProcessRunner.execute(listOf("id", "-u"))
      val gidResult = ProcessRunner.execute(listOf("id", "-g"))

      val uid = uidResult.stdout.trim()
      val gid = gidResult.stdout.trim()

      require(uid.isNotBlank() && gid.isNotBlank()) {
        "Could not determine local UID/GID: 'id' returned blank values (uid='$uid', gid='$gid'). " +
        "Make sure the 'id' command is available and working."
      }

      require(uid.all { it.isDigit() } && gid.all { it.isDigit() }) {
        "Could not determine local UID/GID: 'id' returned invalid values (uid='$uid', gid='$gid'). " +
        "Make sure the 'id' command is available and working."
      }

      "$uid:$gid"
    } catch (e: Exception) {
      throw GradleException(
        "Failed to resolve local UID/GID to run the Debian builder container. " +
        "Ensure the 'id' command is available in PATH and functional.",
        e
      )
    }
  }

  private fun writeDeterministicMarker(publishedArtifacts: List<File>) {
    val projectRoot = layout.projectDirectory.asFile.toPath()

    val artifacts = publishedArtifacts
      .sortedBy { it.absolutePath }
      .associate { file ->
        val relPath = runCatching { projectRoot.relativize(file.toPath()).toString() }
          .getOrElse { file.absolutePath }
        val sha = file.inputStream().use { DigestUtils.sha256Hex(it) }
        relPath to "sha256:${sha}"
      }

    val marker = DebBuildMarker(
      component = component.get(),
      version = version.get(),
      distro = distro.get(),
      packageName = packageName.get(),
      signed = debSign.get(),
      keyId = if (debSign.get()) debKeyId.orNull else null,
      builderImage = builderImage.get(),
      builderImageTag = builderImageTag.get(),
      builderPullPolicy = builderPullPolicy.get().rawValue,
      sourceDateEpoch = sourceDateEpoch.get(),
      artifacts = artifacts
    )

    val out = markerFile.get().asFile
    out.parentFile.mkdirs()
    out.writeText(Mappers.json.writerWithDefaultPrettyPrinter().writeValueAsString(marker))
    logger.lifecycle("Successfully wrote Debian marker to: {}", out.absolutePath)
  }
}
