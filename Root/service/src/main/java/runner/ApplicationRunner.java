package runner;

import service.UserService;

/* Описание (2026): точка входа (main) модуля service. Её имя записано в манифест обоих jar
 * (Main-Class: runner.ApplicationRunner), поэтому они запускаются командой java -jar <файл>.jar. */
public class ApplicationRunner {

	public ApplicationRunner() {

	}

	public static void main(String[] args) {
		UserService userService = new UserService();
		System.out.println("Hello world");
		// fix 2026: userService создавался, но не использовался. Теперь вызов идёт через оба модуля
		// (service -> database) и печатает результат: Optional.empty, потому что UserDao - заглушка
		System.out.println("userService.getUser(1) = " + userService.getUser(1L));
	}
}
