package org.niis.harmony.buildlogic.internal.utils

object OciDigest {

  private val DIGEST_PATTERN = Regex("""^[a-z0-9]+([+._-][a-z0-9]+)*:[a-zA-Z0-9=_-]+$""")

  fun isValid(digest: String): Boolean {
    return DIGEST_PATTERN.matches(digest)
  }

  fun requireValid(digest: String, context: String? = null) {
    require(isValid(digest)) {
      val prefix = context?.let { "Invalid digest for '$it': " } ?: "Invalid OCI digest format: "
      "$prefix'$digest'. Expected format: algorithm:encoded (e.g., sha256:abc123...)"
    }
  }
}
