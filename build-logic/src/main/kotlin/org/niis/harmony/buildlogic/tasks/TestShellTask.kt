package org.niis.harmony.buildlogic.tasks

import org.gradle.api.DefaultTask
import org.gradle.api.file.ArchiveOperations
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.FileSystemOperations
import org.gradle.api.file.FileTree
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.file.RelativePath
import org.gradle.api.provider.Property
import org.gradle.api.tasks.InputFile
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.Internal
import org.gradle.api.tasks.LocalState
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.process.ExecOperations
import java.io.File
import javax.inject.Inject

abstract class TestShellTask @Inject constructor(
  private val archiveOperations: ArchiveOperations,
  private val fileSystemOperations: FileSystemOperations,
  private val execOperations: ExecOperations
) : DefaultTask() {

  @get:Internal
  abstract val testsDirectory: DirectoryProperty

  @get:InputFiles
  @get:PathSensitive(PathSensitivity.RELATIVE)
  val testFiles: FileTree
    get() = testsDirectory.asFileTree

  @get:InputFiles
  @get:PathSensitive(PathSensitivity.RELATIVE)
  abstract val componentFiles: ConfigurableFileCollection

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val batsCoreArchive: RegularFileProperty

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val batsSupportArchive: RegularFileProperty

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val batsAssertArchive: RegularFileProperty

  @get:InputFile
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val batsFileArchive: RegularFileProperty

  @get:Internal
  abstract val bashExecutable: Property<String>

  @get:Internal
  abstract val workingDirectory: DirectoryProperty

  @get:LocalState
  abstract val toolsDirectory: DirectoryProperty

  @get:OutputDirectory
  abstract val reportsDirectory: DirectoryProperty

  @TaskAction
  fun runBats() {
    val tools = toolsDirectory.get().asFile
    val libraries = tools.resolve("libs")
    extractWithoutRoot(batsCoreArchive.get().asFile, tools.resolve("core"))
    extractWithoutRoot(batsSupportArchive.get().asFile, libraries.resolve("bats-support"))
    extractWithoutRoot(batsAssertArchive.get().asFile, libraries.resolve("bats-assert"))
    extractWithoutRoot(batsFileArchive.get().asFile, libraries.resolve("bats-file"))

    val reports = reportsDirectory.get().asFile
    fileSystemOperations.delete { delete(reports) }
    reports.mkdirs()

    val workingDir = workingDirectory.get().asFile
    val bash = bashExecutable.get()
    val bashDirectory = File(bash).parentFile?.absolutePath

    execOperations.exec {
      workingDir(workingDir)
      environment("BATS_LIB_PATH", libraries.absolutePath)
      if (bashDirectory != null) {
        environment("PATH", listOfNotNull(bashDirectory, environment["PATH"]?.toString()).joinToString(File.pathSeparator))
      }
      commandLine(
        bash,
        tools.resolve("core/bin/bats").relativeTo(workingDir).path,
        "--recursive",
        "--errexit",
        "--formatter", "tap",
        "--report-formatter", "junit",
        "--output", reports.relativeTo(workingDir).path,
        testsDirectory.get().asFile.relativeTo(workingDir).path
      )
    }
  }

  private fun extractWithoutRoot(archive: File, destination: File) {
    fileSystemOperations.sync {
      from(archiveOperations.tarTree(archive))
      into(destination)
      includeEmptyDirs = false
      eachFile {
        val segments = relativePath.segments
        if (segments.size < 2) {
          exclude()
        } else {
          relativePath = RelativePath(true, *segments.copyOfRange(1, segments.size))
        }
      }
    }
  }
}
