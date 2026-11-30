package com.example.apigw;

import java.util.Map;
import java.util.TreeMap;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.http.HttpHeaders;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

/**
 * Minimal backend behind AWS API Gateway.
 *
 * <p>There is no tracing code here on purpose: dd-java-agent auto-instruments Spring MVC / Tomcat,
 * and with DD_TRACE_INFERRED_PROXY_SERVICES_ENABLED=true it reads the x-dd-proxy-* headers that
 * API Gateway injects and creates an inferred aws.apigateway / aws.httpapi span as the trace root.
 *
 * <p>/hello echoes the proxy headers back so you can see from a plain curl whether API Gateway is
 * sending them, independently of whether Datadog shows the span.
 */
@SpringBootApplication
@RestController
public class DemoApplication {

  public static void main(String[] args) {
    SpringApplication.run(DemoApplication.class, args);
  }

  @GetMapping("/hello")
  public Map<String, Object> hello(@RequestHeader HttpHeaders headers) {
    Map<String, String> proxyHeaders = new TreeMap<>();
    headers.forEach(
        (name, values) -> {
          String lower = name.toLowerCase();
          if (lower.startsWith("x-dd-") || lower.startsWith("x-datadog-")
              || lower.equals("traceparent") || lower.equals("x-amzn-trace-id")) {
            proxyHeaders.put(lower, String.join(",", values));
          }
        });
    return Map.of("message", "hello from java", "receivedTracingHeaders", proxyHeaders);
  }

  @GetMapping("/health")
  public String health() {
    return "ok";
  }
}
