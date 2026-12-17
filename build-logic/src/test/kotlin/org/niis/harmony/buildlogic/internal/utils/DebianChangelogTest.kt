package org.niis.harmony.buildlogic.internal.utils

import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class DebianChangelogTest {

  private val noonUtcOfJanuary1st2000 = 946_728_000L

  private val exampleControl = """
    Source: example-source
    Section: web
    Maintainer: Example Maintainers <maintainers@example.org>

    Package: example-package
    Architecture: all
  """.trimIndent() + "\n"

  @Test
  fun `version of a release version appends the revision`() {
    assertEquals("1.2.3-0", DebianChangelog.version("1.2.3", 0))
  }

  @Test
  fun `version of a snapshot version drops the snapshot suffix`() {
    assertEquals("1.2.3-0", DebianChangelog.version("1.2.3-SNAPSHOT", 0))
  }

  @Test
  fun `version carries a revision other than zero`() {
    assertEquals("1.2.3-4", DebianChangelog.version("1.2.3", 4))
  }

  @Test
  fun `singleEntry writes the whole entry and dates it in the zone it is given`() {
    val threeHoursBehindUtc = ZoneOffset.ofHours(-3)
    val fourteenHoursAheadOfUtc = ZoneOffset.ofHours(14)

    val entryBehind =
      DebianChangelog.singleEntry(exampleControl, "1.2.3-4", noonUtcOfJanuary1st2000, threeHoursBehindUtc)
    val entryAhead =
      DebianChangelog.singleEntry(exampleControl, "1.2.3-4", noonUtcOfJanuary1st2000, fourteenHoursAheadOfUtc)

    assertEquals(wholeEntry(trailerDate = "Sat, 01 Jan 2000 09:00:00 -0300"), entryBehind)
    assertEquals(wholeEntry(trailerDate = "Sun, 02 Jan 2000 02:00:00 +1400"), entryAhead)
  }

  @Test
  fun `singleEntry takes the source the maintainer and the package from the control text`() {
    val control = """
      Source: other-source
      Maintainer: Other Maintainers <others@example.org>

      Package: other-package
      Maintainer: Another Paragraph <another@example.org>
    """.trimIndent() + "\n"

    val entry = DebianChangelog.singleEntry(control, "1.2.3-4", noonUtcOfJanuary1st2000, ZoneOffset.UTC)

    val lines = entry.lines()
    assertEquals("other-source (1.2.3-4) stable; urgency=medium", lines.first())
    assertEquals("  * The changes of this version are in /usr/share/doc/other-package/CHANGELOG.md.gz.", lines[2])
    assertEquals(" -- Other Maintainers <others@example.org>  Sat, 01 Jan 2000 12:00:00 +0000", lines[4])
  }

  @Test
  fun `singleEntry fails naming the field a control text does not state`() {
    listOf("Source", "Maintainer", "Package").forEach { field ->
      val controlWithoutField = exampleControl.lines()
        .filterNot { it.startsWith("$field:") }
        .joinToString("\n")

      val failure = assertFailsWith<IllegalArgumentException>("a control text with no $field") {
        DebianChangelog.singleEntry(controlWithoutField, "1.2.3-4", noonUtcOfJanuary1st2000, ZoneOffset.UTC)
      }

      assertTrue("'$field'" in failure.message.orEmpty())
    }
  }

  private fun wholeEntry(trailerDate: String): String =
    """
    |example-source (1.2.3-4) stable; urgency=medium
    |
    |  * The changes of this version are in /usr/share/doc/example-package/CHANGELOG.md.gz.
    |
    | -- Example Maintainers <maintainers@example.org>  $trailerDate
    |""".trimMargin()
}
