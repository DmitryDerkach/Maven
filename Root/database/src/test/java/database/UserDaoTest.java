package database;

import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

/* Описание (2026): тест модуля database. В reactor-сборке (mvn package из папки Root) он запускается
 * первым: database ни от кого не зависит, а service и web ждут его jar. */
class UserDaoTest {

	@Test
	void stubFindsNobody() {
		assertTrue(new UserDao().findById(1L).isEmpty());
	}
}
