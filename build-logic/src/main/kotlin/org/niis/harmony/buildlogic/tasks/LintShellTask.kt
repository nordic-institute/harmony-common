package org.niis.harmony.buildlogic.tasks

import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.ArchiveOperations
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.FileSystemOperations
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.file.RelativePath
import org.gradle.api.provider.Property
import org.gradle.api.tasks.InputFile
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.Internal
import org.gradle.api.tasks.LocalState
import org.gradle.api.tasks.OutputFile
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.process.ExecOperations
import org.gradle.workers.WorkAction
import org.gradle.workers.WorkParameters
import org.gradle.workers.WorkerExecutor
import java.io.ByteArrayOutputStream
import java.io.File
import javax.inject.Inject

private val SHELL_EXTENSIONS = setOf("sh", "bash", "bats")
private val SHELL_SHEBANG = Regex("""#!.*[/\s](ba)?sh(\s.*)?""")

abstract class LintShellTask @Inject constructor(
  private val archiveOperations: ArchiveOperations,
  private val fileSystemOperations: FileSystemOperations,
  private val workerExecutor: WorkerExecutor
) : DefaultTask() {

  @get:InputFiles
  @get:PathSensitive(PathSensitivity.RELATIVE)
  abstract val sourceFiles: ConfigurableFileCollection

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val configurationFile: RegularFileProperty

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val shellcheckArchive: RegularFileProperty

  @get:Internal
  abstract val workingDirectory: DirectoryProperty

  @get:LocalState
  abstract val toolsDirectory: DirectoryProperty

  @get:OutputFile
  abstract val reportFile: RegularFileProperty

  @TaskAction
  fun runShellcheck() {
    val tools = toolsDirectory.get().asFile
    fileSystemOperations.sync {
      from(archiveOperations.tarTree(shellcheckArchive.get().asFile))
      into(tools)
      include("*/shellcheck")
      includeEmptyDirs = false
      eachFile { relativePath = RelativePath(true, name) }
    }

    val workingDir = workingDirectory.get().asFile
    val paths = sourceFiles.asFileTree.files
      .filter(::isShell)
      .map { it.relativeTo(workingDir).path }
      .sorted()

    val findings = temporaryDir.resolve("findings")
    fileSystemOperations.delete { delete(findings) }
    findings.mkdirs()

    val queue = workerExecutor.noIsolation()
    val findingsByPath = paths.mapIndexed { index, path ->
      findings.resolve("$index.txt").also { output ->
        queue.submit(LintShellFile::class.java) {
          shellcheck.set(tools.resolve("shellcheck"))
          workingDirectory.set(workingDir)
          shellFile.set(path)
          findingsFile.set(output)
        }
      }
    }
    queue.await()

    val rejected = findingsByPath.filter { it.exists() }
    val report = rejected.joinToString("") { it.readText() }
    reportFile.get().asFile.writeText(report)

    if (rejected.isNotEmpty()) {
      throw GradleException("shellcheck rejects ${rejected.size} of ${paths.size} shell files:\n$report")
    }
    logger.lifecycle("shellcheck accepts the ${paths.size} shell files")
  }

  private fun isShell(file: File): Boolean =
    file.extension in SHELL_EXTENSIONS ||
      SHELL_SHEBANG.matches(file.bufferedReader(Charsets.ISO_8859_1).use { it.readLine().orEmpty() })
}

internal interface LintShellFileParameters : WorkParameters {
  val shellcheck: RegularFileProperty
  val workingDirectory: DirectoryProperty
  val shellFile: Property<String>
  val findingsFile: RegularFileProperty
}

internal abstract class LintShellFile @Inject constructor(
  private val execOperations: ExecOperations
) : WorkAction<LintShellFileParameters> {

  override fun execute() {
    val path = parameters.shellFile.get()
    val output = ByteArrayOutputStream()

    val result = execOperations.exec {
      workingDir(parameters.workingDirectory.get().asFile)
      commandLine(parameters.shellcheck.get().asFile.absolutePath, "--format=gcc", path)
      environment.remove("SHELLCHECK_OPTS")
      standardOutput = output
      errorOutput = output
      isIgnoreExitValue = true
    }

    if (result.exitValue != 0) {
      parameters.findingsFile.get().asFile
        .writeText(output.toString(Charsets.UTF_8).ifBlank { "$path: shellcheck exits with ${result.exitValue}\n" })
    }
  }
}
