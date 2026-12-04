package test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.File;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

import org.apache.catalina.Context;
import org.apache.catalina.WebResourceRoot;
import org.apache.catalina.startup.Tomcat;
import org.apache.catalina.webresources.DirResourceSet;
import org.apache.catalina.webresources.StandardRoot;
import org.apache.tomcat.util.scan.StandardJarScanner;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;

/* Описание (2026): тест модуля web на настоящем Tomcat 9 - встроенном (embedded), без Docker.
 * Приложение собирается как в web.war: src/main/webapp - корень сайта (index.jsp, WEB-INF/web.xml),
 * target/classes - WEB-INF/classes. Классы модулей service и database Maven кладёт в classpath теста
 * (в war они лежат в WEB-INF/lib). */
@Timeout(value = 30, threadMode = Timeout.ThreadMode.SEPARATE_THREAD)
class UserServletTest {

	private static Tomcat tomcat;
	private static String baseUrl;
	private static final HttpClient client = HttpClient.newHttpClient();

	@BeforeAll
	static void startTomcat() throws Exception {
		tomcat = new Tomcat();
		tomcat.setBaseDir(Files.createDirectories(Path.of("target", "tomcat")).toString());
		tomcat.setPort(0); // any free port
		tomcat.getConnector();
		Context context = tomcat.addWebapp("", new File("src/main/webapp").getAbsolutePath());
		WebResourceRoot resources = new StandardRoot(context);
		resources.addPreResources(new DirResourceSet(resources, "/WEB-INF/classes",
				new File("target/classes").getAbsolutePath(), "/"));
		context.setResources(resources);
		// the test classpath has many jars (JUnit, Tomcat itself): don't scan them for TLDs and annotations
		((StandardJarScanner) context.getJarScanner()).setScanClassPath(false);
		tomcat.start();
		baseUrl = "http://localhost:" + tomcat.getConnector().getLocalPort();
	}

	@AfterAll
	static void stopTomcat() throws Exception {
		tomcat.stop();
		tomcat.destroy();
	}

	private static HttpResponse<String> get(String path) throws Exception {
		return client.send(HttpRequest.newBuilder(URI.create(baseUrl + path)).build(),
				HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
	}

	@Test
	void startPageIsTheJsp() throws Exception {
		HttpResponse<String> response = get("/");
		assertEquals(200, response.statusCode());
		assertTrue(response.body().contains("<h2>Hello World!</h2>"), response.body());
		assertTrue(response.body().contains("href=\"user?id=1\""), response.body());
	}

	@Test
	void userServletIsMappedAndAnswers() throws Exception {
		HttpResponse<String> response = get("/user?id=1");
		assertEquals(200, response.statusCode());
		assertEquals("text/plain;charset=UTF-8", response.headers().firstValue("Content-Type").orElse(""));
		assertTrue(response.body().startsWith("userService.getUser(1) = Optional.empty"), response.body());
		assertTrue(response.body().contains("-> UserDao (module database)"), response.body());
	}

	@Test
	void withoutIdTheServletUsesOneAsIn2021() throws Exception {
		HttpResponse<String> response = get("/user");
		assertEquals(200, response.statusCode());
		assertTrue(response.body().startsWith("userService.getUser(1) = Optional.empty"), response.body());
	}

	@Test
	void anyNumericIdGoesToTheService() throws Exception {
		HttpResponse<String> response = get("/user?id=42");
		assertTrue(response.body().startsWith("userService.getUser(42) = Optional.empty"), response.body());
	}

	@Test
	void idThatIsNotANumberIsBadRequest() throws Exception {
		assertEquals(400, get("/user?id=abc").statusCode());
	}
}
