package org.niis.harmony.buildlogic.internal.utils

import java.io.File

/**
 * Translates the Docker build inputs into the arguments buildx receives, and inventories the
 * local sources a Dockerfile consumes from its build context.
 *
 * These images have exactly one base, so a tracked build supplies exactly one digest and the
 * Dockerfile consumes it in its only FROM instruction.
 */
object DockerBuildContract {

  // Unprefixed like every other build argument of these Dockerfiles: the HARMONY_ namespace
  // belongs to the operator environment, and this value never leaves the build.
  const val BASE_IMAGE_BUILD_ARGUMENT: String = "BASE_IMAGE"

  private const val TARGET_ARCHITECTURE_VARIABLE: String = "TARGETARCH"

  private val LOCAL_SOURCE_INSTRUCTIONS = listOf("COPY", "ADD")

  private val WHITESPACE = Regex("""\s+""")

  /**
   * The local sources a Dockerfile declares, resolved against the staging root.
   *
   * [paths] are the concrete context-relative paths that exist, one per architecture where a
   * source selects it and one per match where a source is a glob. [topLevelDirectories] are the
   * first segment of each, which is what the undeclared-directory check compares the staging
   * tree against.
   */
  data class DockerfileSourceInventory(
    val paths: List<String>,
    val topLevelDirectories: Set<String>
  )

  /**
   * The build argument carrying the recorded base image, or no argument at all when the build
   * tracks no digest and the Dockerfile falls back to its own readable default.
   */
  fun baseImageBuildArguments(baseImageDigests: Map<String, String>): Map<String, String> {
    if (baseImageDigests.isEmpty()) {
      return emptyMap()
    }

    require(baseImageDigests.size == 1) {
      "Expected exactly one base image to make operative, received ${baseImageDigests.size}: " +
        baseImageDigests.keys.sorted().joinToString(", ")
    }

    val (image, digest) = baseImageDigests.entries.single()
    return mapOf(BASE_IMAGE_BUILD_ARGUMENT to "$image@$digest")
  }

  fun buildkitCacheArguments(cacheEnabled: Boolean): List<String> =
    if (cacheEnabled) emptyList() else listOf("--no-cache")

  /**
   * Inventories every local source of [dockerfileLines] against [stagingRoot]. Sources of another
   * build stage are not local and are left out. A source selecting the target architecture is
   * resolved once per architecture of [platformsCsv], and matched as a glob when the build names
   * no platform and therefore builds for the host.
   *
   * A source that names an unsupported build argument, or that resolves to nothing under the
   * staging root, fails here rather than reaching a build that would silently omit it.
   */
  fun localDockerfileSources(
    dockerfileLines: List<String>,
    platformsCsv: String,
    stagingRoot: File
  ): DockerfileSourceInventory {
    val architectures = platformsCsv.split(",")
      .map { it.trim().substringAfterLast('/') }
      .filter { it.isNotEmpty() }

    val resolved = mutableListOf<String>()
    val unresolved = mutableListOf<String>()

    dockerfileLines.flatMap { declaredSources(it) }.forEach { source ->
      check(!source.hasUnsupportedVariable()) {
        """
        Dockerfile source references a build argument this build cannot resolve: $source
        Only $TARGET_ARCHITECTURE_VARIABLE is supported, because it is the only source the
        staging tree provides once per architecture.
        """.trimIndent()
      }

      when {
        source.selectsTargetArchitecture() && architectures.isNotEmpty() ->
          architectures.forEach { architecture ->
            val path = source.withTargetArchitecture(architecture)
            if (stagingRoot.resolve(path).exists()) resolved.add(path) else unresolved.add(path)
          }

        source.selectsTargetArchitecture() ->
          collectGlob(stagingRoot, source.withTargetArchitecture("*"), resolved, unresolved)

        source.contains('*') -> collectGlob(stagingRoot, source, resolved, unresolved)

        else ->
          if (stagingRoot.resolve(source).exists()) resolved.add(source) else unresolved.add(source)
      }
    }

    check(unresolved.isEmpty()) {
      """
      Dockerfile COPY and ADD statements reference paths that don't exist in staging:
      ${unresolved.joinToString("\n") { "  - $it" }}
      Ensure manifest.yml generates these paths or update Dockerfile
      """.trimIndent()
    }

    return DockerfileSourceInventory(
      paths = resolved,
      topLevelDirectories = resolved.map { it.substringBefore('/') }.toSet()
    )
  }

  private fun declaredSources(line: String): List<String> {
    val trimmed = line.trim()
    val instruction = LOCAL_SOURCE_INSTRUCTIONS
      .firstOrNull { trimmed.startsWith("$it ", ignoreCase = true) }
      ?: return emptyList()

    if (trimmed.contains("--from=", ignoreCase = true)) {
      return emptyList()
    }

    val operands = trimmed.substring(instruction.length)
      .split(WHITESPACE)
      .map { it.trim() }
      .filter { it.isNotEmpty() && !it.startsWith("--") }

    if (operands.size < 2) {
      return emptyList()
    }

    return operands.dropLast(1)
      .map { it.removeSuffix("/") }
      .filter { it.isNotEmpty() && !it.startsWith("/") }
  }

  private fun collectGlob(
    stagingRoot: File,
    pattern: String,
    resolved: MutableList<String>,
    unresolved: MutableList<String>
  ) {
    val matches = globMatches(stagingRoot, pattern)
    if (matches.isEmpty()) unresolved.add(pattern) else resolved.addAll(matches)
  }

  private fun globMatches(stagingRoot: File, pattern: String): List<String> {
    val directoryPath = pattern.substringBeforeLast('/', "")
    val namePattern = pattern.substringAfterLast('/')
    val directory = if (directoryPath.isEmpty()) stagingRoot else stagingRoot.resolve(directoryPath)
    val nameMatcher = Regex(namePattern.split("*").joinToString(".*") { Regex.escape(it) })

    return (directory.listFiles() ?: emptyArray())
      .map { it.name }
      .filter { nameMatcher.matches(it) }
      .sorted()
      .map { if (directoryPath.isEmpty()) it else "$directoryPath/$it" }
  }

  private fun String.selectsTargetArchitecture(): Boolean =
    contains("\${$TARGET_ARCHITECTURE_VARIABLE}") || contains("\$$TARGET_ARCHITECTURE_VARIABLE")

  private fun String.withTargetArchitecture(value: String): String =
    replace("\${$TARGET_ARCHITECTURE_VARIABLE}", value)
      .replace("\$$TARGET_ARCHITECTURE_VARIABLE", value)

  private fun String.hasUnsupportedVariable(): Boolean =
    withTargetArchitecture("").contains('$')
}
