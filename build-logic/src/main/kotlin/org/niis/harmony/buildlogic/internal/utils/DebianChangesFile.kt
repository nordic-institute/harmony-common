package org.niis.harmony.buildlogic.internal.utils

import java.io.File

object DebianChangesFile {

  /**
   * The file names the `Files` field of a `.changes` file indexes, the last word of each entry. The
   * field is read as a deb822 field: its value lines begin with a space or a tab and the field ends
   * at the first line that does not, so the OpenPGP armor that follows the field in a clearsigned
   * file is never read as a file name. A missing Files field or one without entries is rejected.
   */
  fun indexedFileNames(changesFile: File): List<String> {
    val fileNames = changesFile.readLines()
      .dropWhile { !it.trimEnd().equals("Files:", ignoreCase = true) }
      .drop(1)
      .takeWhile { it.startsWith(" ") || it.startsWith("\t") }
      .map { line -> line.trim().split(Regex("\\s+")).last() }

    require(fileNames.isNotEmpty()) {
      "${changesFile.absolutePath} has no file entries in its Files field."
    }

    return fileNames
  }
}
