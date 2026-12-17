package com.example.apigw;

import java.io.IOException;
import java.util.Collections;
import java.util.Map;
import java.util.TreeMap;
import javax.servlet.annotation.WebServlet;
import javax.servlet.http.HttpServlet;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;

/**
 * Minimal backend behind AWS API Gateway, running as the ROOT webapp in standalone Tomcat.
 *
 * <p>No tracing code on purpose: dd-java-agent instruments Tomcat (component=tomcat-server), and
 * with DD_TRACE_INFERRED_PROXY_SERVICES_ENABLED=true it reads the x-dd-proxy-* headers that API
 * Gateway injects and creates an inferred aws.apigateway / aws.httpapi span as the trace root.
 *
 * <p>/hello echoes the proxy headers back (same JSON shape as the Spring Boot version on master),
 * plus the JVM vendor/version so test.sh shows which runtime served the request.
 */
@WebServlet(urlPatterns = {"/hello", "/health"})
public class HelloServlet extends HttpServlet {

  @Override
  protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws IOException {
    // Tomcat defaults the writer to ISO-8859-1; JSON must be UTF-8. Set before getWriter().
    resp.setCharacterEncoding("UTF-8");
    if ("/health".equals(req.getServletPath())) {
      resp.setContentType("text/plain");
      resp.getWriter().write("ok");
      return;
    }

    Map<String, String> headers = new TreeMap<>();
    for (String name : Collections.list(req.getHeaderNames())) {
      String lower = name.toLowerCase();
      if (lower.startsWith("x-dd-") || lower.startsWith("x-datadog-")
          || lower.equals("traceparent") || lower.equals("x-amzn-trace-id")) {
        headers.put(lower, String.join(",", Collections.list(req.getHeaders(name))));
      }
    }

    StringBuilder json = new StringBuilder("{\"message\":\"hello from java\",\"jvm\":{");
    field(json, "java.vendor", System.getProperty("java.vendor")).append(',');
    field(json, "java.version", System.getProperty("java.version")).append(',');
    field(json, "java.vm.name", System.getProperty("java.vm.name")).append(',');
    field(json, "java.vm.version", System.getProperty("java.vm.version")).append(',');
    field(json, "server", getServletContext().getServerInfo());
    json.append("},\"receivedTracingHeaders\":{");
    boolean first = true;
    for (Map.Entry<String, String> e : headers.entrySet()) {
      if (!first) json.append(',');
      field(json, e.getKey(), e.getValue());
      first = false;
    }
    json.append("}}");

    resp.setContentType("application/json");
    resp.getWriter().write(json.toString());
  }

  private static StringBuilder field(StringBuilder sb, String k, String v) {
    return sb.append(quote(k)).append(':').append(quote(v));
  }

  /** JSON string literal: escapes quotes, backslashes and all control characters (RFC 8259). */
  private static String quote(String s) {
    if (s == null) return "null";
    StringBuilder out = new StringBuilder(s.length() + 2).append('"');
    for (int i = 0; i < s.length(); i++) {
      char c = s.charAt(i);
      switch (c) {
        case '"': out.append("\\\""); break;
        case '\\': out.append("\\\\"); break;
        case '\n': out.append("\\n"); break;
        case '\r': out.append("\\r"); break;
        case '\t': out.append("\\t"); break;
        case '\b': out.append("\\b"); break;
        case '\f': out.append("\\f"); break;
        default:
          if (c < 0x20) out.append(String.format("\\u%04x", (int) c));
          else out.append(c);
      }
    }
    return out.append('"').toString();
  }
}
