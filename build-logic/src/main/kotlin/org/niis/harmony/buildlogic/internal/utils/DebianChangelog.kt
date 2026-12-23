package org.niis.harmony.buildlogic.internal.utils

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

object DebianChangelog {

  private const val SNAPSHOT_SUFFIX = "-SNAPSHOT"

  private val TRAILER_DATE: DateTimeFormatter =
    DateTimeFormatter.ofPattern("EEE, dd MMM yyyy HH:mm:ss xx", Locale.ENGLISH)

  fun version(componentVersion: String, revision: Int): String =
    "${componentVersion.removeSuffix(SNAPSHOT_SUFFIX)}-$revision"

  fun singleEntry(controlText: String, debianVersion: String, epochSeconds: Long, zone: ZoneId): String {
    val controlLines = controlText.lines()
    val sourceParagraph = controlLines.dropWhile { it.isBlank() }.takeWhile { it.isNotBlank() }
    val source = requireNotNull(fieldValue(sourceParagraph, "Source")) {
      "The first paragraph of debian/control does not state 'Source'."
    }
    val maintainer = requireNotNull(fieldValue(sourceParagraph, "Maintainer")) {
      "The first paragraph of debian/control does not state 'Maintainer'."
    }
    val binaryPackage = requireNotNull(fieldValue(controlLines, "Package")) {
      "debian/control does not state 'Package'."
    }
    val date = TRAILER_DATE.format(Instant.ofEpochSecond(epochSeconds).atZone(zone))

    return buildString {
      appendLine("$source ($debianVersion) stable; urgency=medium")
      appendLine()
      appendLine("  * The changes of this version are in /usr/share/doc/$binaryPackage/CHANGELOG.md.gz.")
      appendLine()
      appendLine(" -- $maintainer  $date")
    }
  }

  private fun fieldValue(controlLines: List<String>, field: String): String? =
    controlLines
      .firstOrNull { it.startsWith("$field:", ignoreCase = true) }
      ?.substringAfter(':')
      ?.trim()
      ?.takeIf { it.isNotEmpty() }
}
