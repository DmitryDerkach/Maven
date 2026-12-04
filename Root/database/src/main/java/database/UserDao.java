package database;

import java.util.Optional;

import entity.User;

/* Описание (2026): DAO (Data Access Object) модуля database - здесь должен быть доступ к базе данных.
 * В уроке это заглушка: findById всегда возвращает пустой Optional (пользователь не найден).
 * Задача урока - не база, а связь модулей: этот класс используют service (UserService) и,
 * через него, web (UserServlet). */
public class UserDao {
	
	public Optional<User> findById(Long id) {
		return Optional.empty();
	}
}
