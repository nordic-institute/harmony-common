package org.niis.harmony.buildlogic.internal.utils

import org.gradle.api.GradleException
import org.w3c.dom.Element
import org.xml.sax.ErrorHandler
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import java.io.StringReader
import javax.xml.XMLConstants
import javax.xml.parsers.DocumentBuilder
import javax.xml.parsers.DocumentBuilderFactory

object RootPom {

  private const val DISALLOW_DOCTYPE_FEATURE = "http://apache.org/xml/features/disallow-doctype-decl"

  fun version(pomText: String, pomPath: String): String {
    val version = childElement(projectElement(pomText, pomPath), "version")
    return literalValue(version, pomPath, "its project version")
  }

  fun property(pomText: String, pomPath: String, name: String): String {
    val properties = childElement(projectElement(pomText, pomPath), "properties")
    return literalValue(properties?.let { childElement(it, name) }, pomPath, "the property '$name'")
  }

  private fun projectElement(pomText: String, pomPath: String): Element {
    if (pomText.isBlank()) {
      throw GradleException("Root pom not found or empty: $pomPath")
    }
    return try {
      doctypeRefusingBuilder().parse(InputSource(StringReader(pomText))).documentElement
    } catch (e: SAXException) {
      throw GradleException("$pomPath cannot be read as a pom: ${e.message}", e)
    }
  }

  private fun childElement(parent: Element, name: String): Element? {
    val children = parent.childNodes
    return (0 until children.length)
      .map { children.item(it) }
      .filterIsInstance<Element>()
      .firstOrNull { it.tagName == name }
  }

  private fun literalValue(element: Element?, pomPath: String, what: String): String {
    val value = element?.textContent?.trim().orEmpty()
    if (value.isEmpty()) {
      throw GradleException("$pomPath does not state $what.")
    }
    if ("\${" in value) {
      throw GradleException("$pomPath states $what as '$value', and only a literal value is read.")
    }
    return value
  }

  private fun doctypeRefusingBuilder(): DocumentBuilder {
    val factory = DocumentBuilderFactory.newDefaultInstance().apply {
      setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true)
      setFeature(DISALLOW_DOCTYPE_FEATURE, true)
      isXIncludeAware = false
      isExpandEntityReferences = false
    }
    return factory.newDocumentBuilder().apply { setErrorHandler(ThrowingErrorHandler) }
  }

  private object ThrowingErrorHandler : ErrorHandler {
    override fun warning(exception: SAXParseException) = Unit
    override fun error(exception: SAXParseException): Unit = throw exception
    override fun fatalError(exception: SAXParseException): Unit = throw exception
  }
}
