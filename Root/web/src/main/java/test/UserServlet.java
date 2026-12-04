package test;

import java.io.IOException;
import javax.servlet.ServletException;
import javax.servlet.http.HttpServlet;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import service.UserService;

/* Описание (2026): сервлет модуля web. Вызывает UserService из модуля service (а тот - UserDao из database):
 * так видно, что все три модуля оказались в одном веб-приложении - в WEB-INF/lib внутри web.war.
 * Адрес /user задан в WEB-INF/web.xml. */
public class UserServlet extends HttpServlet {

	private final UserService userService = new UserService();

	@Override
	protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws ServletException, IOException {
		// fix 2026: сервлет вызывал сервис, но ничего не отвечал (пустая страница), а в web.xml
		// не было адреса для него (404 на любом URL). Теперь /user?id=<число> (без id - 1, как было
		// в 2021) печатает результат; id не числом - ошибка 400 вместо NumberFormatException (500)
		long id = 1L;
		String idParameter = req.getParameter("id");
		if (idParameter != null) {
			try {
				id = Long.parseLong(idParameter);
			} catch (NumberFormatException e) {
				resp.sendError(HttpServletResponse.SC_BAD_REQUEST, "id must be a number");
				return;
			}
		}
		resp.setContentType("text/plain;charset=UTF-8");
		resp.getWriter().println("userService.getUser(" + id + ") = " + userService.getUser(id));
		resp.getWriter().println("UserServlet (module web) -> UserService (module service) -> UserDao (module database)");
	}
}
