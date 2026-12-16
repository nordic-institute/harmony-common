package org.niis.harmony.buildlogic.internal.utils

import org.gradle.api.GradleException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class RootPomTest {

  private val pomPath = "/repos/component/pom.xml"

  @Test
  fun `version returns a literal project version`() {
    val pomText = pom("<version>1.2.3-SNAPSHOT</version>")

    assertEquals("1.2.3-SNAPSHOT", RootPom.version(pomText, pomPath))
  }

  @Test
  fun `property returns a literal property`() {
    val pomText = pom("<properties><library.version>4.5.6</library.version></properties>")

    assertEquals("4.5.6", RootPom.property(pomText, pomPath, "library.version"))
  }

  @Test
  fun `version is the direct child of project when other elements hold a version before it`() {
    val pomText = pom(
      """
      <parent>
        <groupId>org.example</groupId>
        <artifactId>parent</artifactId>
        <version>9.9.1</version>
      </parent>
      <dependencies>
        <dependency>
          <groupId>org.example</groupId>
          <artifactId>library</artifactId>
          <version>9.9.2</version>
        </dependency>
      </dependencies>
      <build>
        <plugins>
          <plugin>
            <artifactId>example-plugin</artifactId>
            <version>9.9.3</version>
          </plugin>
        </plugins>
      </build>
      <version>1.2.3-SNAPSHOT</version>
      """.trimIndent()
    )

    assertEquals("1.2.3-SNAPSHOT", RootPom.version(pomText, pomPath))
  }

  @Test
  fun `property fails for a property the pom does not state`() {
    val pomText = pom("<properties><library.version>4.5.6</library.version></properties>")

    val failure = assertFailsWith<GradleException> {
      RootPom.property(pomText, pomPath, "library.sha256")
    }

    assertEquals("$pomPath does not state the property 'library.sha256'.", failure.message)
  }

  @Test
  fun `version fails for a pom that states no project version`() {
    val pomText = pom("<parent><version>9.9.1</version></parent>")

    val failure = assertFailsWith<GradleException> { RootPom.version(pomText, pomPath) }

    assertEquals("$pomPath does not state its project version.", failure.message)
  }

  @Test
  fun `a value holding a placeholder is refused`() {
    val pomText = pom("<properties><library.version>\${other.version}</library.version></properties>")

    val failure = assertFailsWith<GradleException> {
      RootPom.property(pomText, pomPath, "library.version")
    }

    assertEquals(
      "$pomPath states the property 'library.version' as '\${other.version}', " +
        "and only a literal value is read.",
      failure.message
    )
  }

  @Test
  fun `a pom with a DOCTYPE is refused`() {
    val pomText = "<!DOCTYPE project [<!ENTITY injected \"9.9.9\">]>" +
      "<project><version>&injected;</version></project>"

    val failure = assertFailsWith<GradleException> { RootPom.version(pomText, pomPath) }

    assertTrue(failure.message.orEmpty().startsWith("$pomPath cannot be read as a pom: "))
  }

  @Test
  fun `an empty text fails as a pom not found or empty`() {
    val failure = assertFailsWith<GradleException> { RootPom.version("", pomPath) }

    assertEquals("Root pom not found or empty: $pomPath", failure.message)
  }

  private fun pom(body: String): String =
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <project xmlns="http://maven.apache.org/POM/4.0.0">
      <modelVersion>4.0.0</modelVersion>
    """.trimIndent() + "\n" + body + "\n</project>\n"
}
