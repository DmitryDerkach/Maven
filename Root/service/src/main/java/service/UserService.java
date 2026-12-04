package service;

import java.util.Optional;

import database.UserDao;
import dto.UserDto;

/* Описание (2026): сервис модуля service. Использует класс UserDao из другого модуля (database) -
 * это и показывает урок: импорт работает, потому что в service/pom.xml есть зависимость на database.
 * Превращает найденную сущность User в UserDto (map). */
public class UserService {

	private final UserDao userDao = new UserDao();
	
	public Optional<UserDto> getUser (long id) {
		return userDao.findById(id)
				.map(it -> new UserDto());
	}
}
