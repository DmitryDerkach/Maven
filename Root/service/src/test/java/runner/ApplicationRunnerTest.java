package runner;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;

import org.junit.jupiter.api.Test;

import service.UserService;

/* Описание (2026): тесты модуля service. Класс UserDao приходит из модуля database - тест компилируется
 * и проходит только потому, что Maven подставил database в classpath по зависимости из service/pom.xml. */
class ApplicationRunnerTest {

	@Test
	void serviceCallsTheDaoOfTheDatabaseModule() {
		// UserDao.findById is a stub that never finds anyone, so the service has nothing to map to a UserDto
		assertEquals("Optional.empty", new UserService().getUser(1L).toString());
	}

	@Test
	void mainPrintsHelloWorldAndTheServiceResult() {
		ByteArrayOutputStream output = new ByteArrayOutputStream();
		PrintStream originalOut = System.out;
		System.setOut(new PrintStream(output, true, StandardCharsets.UTF_8));
		try {
			ApplicationRunner.main(new String[0]);
		} finally {
			System.setOut(originalOut);
		}
		String expected = "Hello world" + System.lineSeparator()
				+ "userService.getUser(1) = Optional.empty" + System.lineSeparator();
		assertEquals(expected, output.toString(StandardCharsets.UTF_8));
	}
}
