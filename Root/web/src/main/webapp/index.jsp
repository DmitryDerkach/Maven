<html>
<body>
<h2>Hello World!</h2>
<%-- 2026: ссылки на сервлет модуля web (раньше на этой странице из архетипа был только заголовок) --%>
<p><a href="user?id=1">/user?id=1</a> - UserServlet (module web) calls UserService (module service), which calls UserDao (module database)</p>
<p><a href="user?id=abc">/user?id=abc</a> - not a number: 400 Bad Request</p>
</body>
</html>
