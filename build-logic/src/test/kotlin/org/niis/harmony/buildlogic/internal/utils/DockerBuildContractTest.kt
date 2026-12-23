package org.niis.harmony.buildlogic.internal.utils

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class DockerBuildContractTest {

  @Test
  fun `an untracked build supplies no base image argument`() {
    assertEquals(emptyMap(), DockerBuildContract.baseImageBuildArguments(emptyMap()))
  }

  @Test
  fun `the sole tracked digest becomes the operative base image`() {
    val digest = "sha256:" + "a".repeat(64)

    val arguments = DockerBuildContract.baseImageBuildArguments(mapOf("ubuntu:24.04" to digest))

    assertEquals(mapOf("BASE_IMAGE" to "ubuntu:24.04@$digest"), arguments)
  }

  @Test
  fun `more than one tracked base image is rejected with the received keys`() {
    val digests = mapOf(
      "ubuntu:24.04" to "sha256:" + "a".repeat(64),
      "alpine:3.22" to "sha256:" + "b".repeat(64)
    )

    val exception = assertFailsWith<IllegalArgumentException> {
      DockerBuildContract.baseImageBuildArguments(digests)
    }

    assertTrue(
      exception.message?.contains("alpine:3.22, ubuntu:24.04") ?: false,
      "Expected the received keys in the message, got: ${exception.message}"
    )
  }

  @Test
  fun `an enabled cache adds no buildx argument`() {
    assertEquals(emptyList(), DockerBuildContract.buildkitCacheArguments(true))
  }

  @Test
  fun `a disabled cache adds exactly the buildx no-cache flag`() {
    assertEquals(listOf("--no-cache"), DockerBuildContract.buildkitCacheArguments(false))
  }

  @Test
  fun `static COPY and ADD sources are both inventoried`() {
    val stagingRoot = stagingTree("etc/harmony-ap/logback.xml", "usr/lib/harmony-ap/bin/run")

    val inventory = DockerBuildContract.localDockerfileSources(
      listOf(
        "COPY etc/harmony-ap/ /etc/harmony-ap/",
        "ADD usr/ /usr/"
      ),
      "",
      stagingRoot
    )

    assertEquals(listOf("etc/harmony-ap", "usr"), inventory.paths)
    assertEquals(setOf("etc", "usr"), inventory.topLevelDirectories)
  }

  @Test
  fun `a source of another build stage is not a local source`() {
    val stagingRoot = stagingTree("usr/lib/harmony-ap/bin/run")

    val inventory = DockerBuildContract.localDockerfileSources(
      listOf(
        "COPY --from=builder /output/ /",
        "COPY usr/ /usr/"
      ),
      "",
      stagingRoot
    )

    assertEquals(listOf("usr"), inventory.paths)
  }

  @Test
  fun `a target-architecture source resolves once per requested architecture`() {
    val stagingRoot = stagingTree(
      "vendor-archives/s6-overlay-noarch.tar.xz",
      "vendor-archives/s6-overlay-amd64.tar.xz",
      "vendor-archives/s6-overlay-arm64.tar.xz"
    )

    val inventory = DockerBuildContract.localDockerfileSources(
      listOf(
        "ADD vendor-archives/s6-overlay-noarch.tar.xz /",
        "ADD vendor-archives/s6-overlay-\${TARGETARCH}.tar.xz /"
      ),
      "linux/amd64,linux/arm64",
      stagingRoot
    )

    assertEquals(
      listOf(
        "vendor-archives/s6-overlay-noarch.tar.xz",
        "vendor-archives/s6-overlay-amd64.tar.xz",
        "vendor-archives/s6-overlay-arm64.tar.xz"
      ),
      inventory.paths
    )
    assertEquals(setOf("vendor-archives"), inventory.topLevelDirectories)
  }

  @Test
  fun `a requested architecture the staging tree does not carry fails`() {
    val stagingRoot = stagingTree("vendor-archives/s6-overlay-amd64.tar.xz")

    val exception = assertFailsWith<IllegalStateException> {
      DockerBuildContract.localDockerfileSources(
        listOf("ADD vendor-archives/s6-overlay-\${TARGETARCH}.tar.xz /"),
        "linux/amd64,linux/arm64",
        stagingRoot
      )
    }

    assertTrue(
      exception.message?.contains("vendor-archives/s6-overlay-arm64.tar.xz") ?: false,
      "Expected the missing architecture path in the message, got: ${exception.message}"
    )
  }

  @Test
  fun `a host build matches the target-architecture source as a glob`() {
    val stagingRoot = stagingTree(
      "vendor-archives/s6-overlay-amd64.tar.xz",
      "vendor-archives/s6-overlay-arm64.tar.xz"
    )

    val inventory = DockerBuildContract.localDockerfileSources(
      listOf("ADD vendor-archives/s6-overlay-\${TARGETARCH}.tar.xz /"),
      "",
      stagingRoot
    )

    assertEquals(
      listOf("vendor-archives/s6-overlay-amd64.tar.xz", "vendor-archives/s6-overlay-arm64.tar.xz"),
      inventory.paths
    )
  }

  @Test
  fun `a source matching nothing under the staging root fails`() {
    val stagingRoot = stagingTree("usr/lib/harmony-ap/bin/run")

    assertFailsWith<IllegalStateException> {
      DockerBuildContract.localDockerfileSources(
        listOf("COPY vendor-archives/*.tar.xz /tmp/"),
        "",
        stagingRoot
      )
    }
  }

  @Test
  fun `a source naming an unsupported build argument fails`() {
    val stagingRoot = stagingTree("usr/lib/harmony-ap/bin/run")

    val exception = assertFailsWith<IllegalStateException> {
      DockerBuildContract.localDockerfileSources(
        listOf("COPY usr/\${COMPONENT}/ /usr/"),
        "linux/amd64",
        stagingRoot
      )
    }

    assertTrue(
      exception.message?.contains("TARGETARCH") ?: false,
      "Expected the supported variable named in the message, got: ${exception.message}"
    )
  }

  private fun stagingTree(vararg relativePaths: String): File {
    val root = Files.createTempDirectory("docker-staging-").toFile()
    root.deleteOnExit()

    relativePaths.forEach { relativePath ->
      val file = root.resolve(relativePath)
      file.parentFile.mkdirs()
      file.writeText("staged\n")
      file.deleteOnExit()
    }

    return root
  }
}
