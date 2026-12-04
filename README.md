# Maven — one parent, three modules, three packages and a release

[![Build, run and test](https://github.com/DmitryDerkach/Maven/actions/workflows/ci.yml/badge.svg)](https://github.com/DmitryDerkach/Maven/actions/workflows/ci.yml)
[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/DmitryDerkach/Maven?quickstart=1)

[![Maven under the hood — the interactive page](docs/images/page-hero.png)](https://dmitryderkach.github.io/Maven/)

My Maven lesson from the **dmdev** Java course, written on **20 December 2021** in five commits within one hour —
right after the servlet lessons
([Http_Servlets](https://github.com/DmitryDerkach/Http_Servlets) →
[MVC_first_test_application](https://github.com/DmitryDerkach/MVC_first_test_application) →
[FinalProjectRepository](https://github.com/DmitryDerkach/FinalProjectRepository)).
Up to that point every project was a single Eclipse project with jars copied by hand into `WEB-INF/lib`.
Here the same kind of application is split into **Maven modules**, and Maven builds, tests, packages and releases them.

The Java code is deliberately tiny (`UserDao` is a stub that finds nobody) — the lesson is the build.

## Three ways to see it work

| | How | What you get |
|---|---|---|
| 🌐 **In the browser, nothing to install** | [**dmitryderkach.github.io/Maven**](https://dmitryderkach.github.io/Maven/) | Replay of the real build log module by module, the real contents of the jars and the war, Tomcat's answers byte by byte, the 17 phases of `release:prepare` and the story of the 2021 commits. Recorded by CI from the current code |
| ☁️ **GitHub Codespaces** | the **Open in GitHub Codespaces** button above | A cloud machine with JDK 17 and Docker runs `./run.sh build` and `./run.sh web` by itself and opens Tomcat in a new tab. In its terminal: `./run.sh release-demo`, `./run.sh test` |
| 💻 **On your computer** | `./run.sh` (Linux, macOS, Git Bash) or `.\run.ps1` (Windows PowerShell) | See [How to run](#how-to-run) |

## What the lesson covers

The table is reconstructed from the code and the commits (the repository had no description in 2021).

| Topic | Where |
|---|---|
| A **parent** project (`packaging pom`) that lists **modules** | [`Root/pom.xml`](Root/pom.xml) → `<modules>` |
| The **reactor**: Maven sorts the modules by their dependencies and builds them in that order | `database` → `service` → `web` |
| A dependency on **another module of the same project** | [`service/pom.xml`](Root/service/pom.xml) depends on `database`, [`web/pom.xml`](Root/web/pom.xml) on `service` |
| **Inheritance**: version, encoding, Java version, test dependencies and plugin versions (`pluginManagement`) come from the parent | every module's `<parent>` |
| The **lifecycle**: phases and the plugin goals bound to them | `mvn clean package` |
| A **"thin" jar**: `Class-Path` in the manifest + `lib/` folder | `maven-jar-plugin` + `maven-dependency-plugin` in `service` |
| A **"fat" jar**: everything in one file | `maven-assembly-plugin` (`jar-with-dependencies`) in `service` |
| A **war** module from the `maven-archetype-webapp` archetype | `web` |
| **Releasing** a version: `mvn release:prepare` → commit, tag `Root-0.0.1`, next `-SNAPSHOT` | `maven-release-plugin` in `Root/pom.xml`, the last commits of this repository |

## Project structure

```
Root/                          the Maven project (folder name as in 2021)
├── pom.xml                    the parent: packaging pom, <modules>, shared settings
├── mvnw, mvnw.cmd, .mvn/      Maven Wrapper (2026): downloads Maven 3.9.16 on the first run
├── database/                  module 1: entity.User, database.UserDao          → database-<v>.jar
├── service/                   module 2: dto.UserDto, service.UserService,
│                              runner.ApplicationRunner (main)                  → service-<v>.jar + lib/
│                                                                               → service-<v>-jar-with-dependencies.jar
└── web/                       module 3: index.jsp, test.UserServlet on /user  → web.war
run.sh, run.ps1                one command for everything (2026)
docker-compose.yml             Tomcat 9 for web.war (2026)
site/                          the GitHub Pages page and the script that records its data (2026)
.devcontainer/                 GitHub Codespaces (2026)
```

## Under the hood

### 1. Modules and what each one becomes

```mermaid
flowchart TB
    root["Root/pom.xml<br/>packaging pom"]:::root
    db["database<br/>entity.User, database.UserDao"]:::db
    svc["service<br/>UserService, UserDto,<br/>runner.ApplicationRunner"]:::svc
    web["web<br/>index.jsp, UserServlet"]:::web
    root -. "module" .-> db
    root -. "module" .-> svc
    root -. "module" .-> web
    svc -- "depends on" --> db
    web -- "depends on" --> svc

    dbjar[["database-0.0.2-SNAPSHOT.jar"]]:::db
    thin[["service-0.0.2-SNAPSHOT.jar<br/>+ lib/database-….jar"]]:::svc
    fat[["service-…-jar-with-dependencies.jar<br/>service + database classes"]]:::svc
    war[["web.war<br/>WEB-INF/lib: service.jar, database.jar"]]:::web
    db --> dbjar
    svc --> thin
    svc --> fat
    web --> war

    classDef root fill:#ECE9FB,stroke:#6B5BD2,color:#1F2430
    classDef db fill:#DFF3EC,stroke:#1E8C6E,color:#1F2430
    classDef svc fill:#E2ECFA,stroke:#2F6FD0,color:#1F2430
    classDef web fill:#FBE8DF,stroke:#D2582E,color:#1F2430
```

`mvn package` in `Root/` builds all four projects in one go. Maven calls this list the *reactor*. The order is not
the order of `<modules>` but the order of dependencies: `service` needs `database-<v>.jar`, so `database` is built
first. That is also why `mvn package` inside `Root/service/` alone fails on a clean machine: `database` is neither
built nor installed in `~/.m2` yet. Build from `Root/` (or run `mvn install` there once).

### 2. The lifecycle: phases and plugin goals

`package` is a **phase**. Maven runs every phase up to it, and each phase runs the **plugin goals** bound to it.
Most bindings come from the packaging (`jar`, `war`, `pom`); two come from `service/pom.xml`. This is the real
order from the build log, for the `service` module:

```mermaid
flowchart TB
    c["clean<br/>clean:clean"]:::d --> r["process-resources<br/>resources:resources"]:::d
    r --> k["compile<br/>compiler:compile"]:::d
    k --> tr["process-test-resources<br/>resources:testResources"]:::d
    tr --> tk["test-compile<br/>compiler:testCompile"]:::d
    tk --> t["test<br/>surefire:test"]:::d
    t --> pp["prepare-package<br/>dependency:copy-dependencies"]:::own
    pp --> p["package<br/>jar:jar + assembly:single"]:::own

    classDef d fill:#EEEFF2,stroke:#8A8F9C,color:#1F2430
    classDef own fill:#FBE8DF,stroke:#D2582E,color:#1F2430
```

On the [page](https://dmitryderkach.github.io/Maven/#reactor) **Replay the build** plays the real log of the current
commit: the module being built and the current phase light up.

![The reactor replay on the page](docs/images/page-reactor.png)

Grey: bound by the `jar` packaging. Orange: added in `service/pom.xml` (`<execution>` with `<phase>`):
`copy-dependencies` in `prepare-package` and `assembly:single` in `package`, next to the default `jar:jar`.
`Root` (`packaging pom`) only runs `clean`. `web` (`packaging war`) runs `war:war` instead of `jar:jar`.

### 3. Thin jar or fat jar

Both are started with `java -jar`, because both manifests have `Main-Class: runner.ApplicationRunner`.

```mermaid
flowchart LR
    subgraph thinjar ["Thin jar (maven-jar-plugin)"]
        direction TB
        t1["service-0.0.2-SNAPSHOT.jar<br/>dto/, runner/, service/<br/>MANIFEST: Class-Path: lib/database-0.0.2-SNAPSHOT.jar"]:::svc
        t2["lib/database-0.0.2-SNAPSHOT.jar<br/>copied by maven-dependency-plugin"]:::db
        t1 -- "the JVM opens it by Class-Path" --> t2
    end
    subgraph fatjar ["Fat jar (maven-assembly-plugin)"]
        direction TB
        f1["service-0.0.2-SNAPSHOT-jar-with-dependencies.jar<br/>dto/, runner/, service/ + database/, entity/<br/>MANIFEST: no Class-Path"]:::svc
    end
    thinjar ~~~ fatjar

    classDef db fill:#DFF3EC,stroke:#1E8C6E,color:#1F2430
    classDef svc fill:#E2ECFA,stroke:#2F6FD0,color:#1F2430
```

Real output of `./run.sh build`. The thin jar without `lib/` next to it fails, because the JVM finds `UserService`
but not `UserDao`:

```text
== java -jar Root/service/target/service-0.0.2-SNAPSHOT.jar ==
Hello world
userService.getUser(1) = Optional.empty

== The same thin jar without lib/ next to it: the database module is missing ==
Exception in thread "main" java.lang.NoClassDefFoundError: database/UserDao
	at service.UserService.<init>(UserService.java:13)
(exit code 1 - expected: java finds UserService in the jar, but UserDao is in database-0.0.2-SNAPSHOT.jar)
```

The [page](https://dmitryderkach.github.io/Maven/#packages) lists every file inside the three packages, coloured by the
module it came from (the switch under the thin jar removes `lib/`):

![The three packages on the page](docs/images/page-packages.png)

### 4. The war in Tomcat

`web.war` holds `WEB-INF/classes/test/UserServlet.class`, the jars of `service` and `database` in `WEB-INF/lib`,
`index.jsp` and `WEB-INF/web.xml`. The servlet API is not inside: the pom marks `javax.servlet-api` as
`provided`, because Tomcat has it. A request to `/user?id=1` crosses all three modules:

```mermaid
sequenceDiagram
    participant B as Browser / curl
    participant T as Tomcat 9
    participant S as UserServlet<br/>(web, WEB-INF/classes)
    participant U as UserService<br/>(service, WEB-INF/lib)
    participant D as UserDao<br/>(database, WEB-INF/lib)
    B->>T: GET /user?id=1
    T->>S: web.xml - /user is UserServlet - doGet
    S->>U: getUser(1)
    U->>D: findById(1)
    D-->>U: Optional.empty (a stub)
    U-->>S: Optional.empty
    S-->>B: 200 text/plain - userService.getUser(1) = Optional.empty
```

### 5. `mvn release:prepare`

The release plugin turns `0.0.2-SNAPSHOT` into a released `0.0.2` and moves on to `0.0.3-SNAPSHOT`.
`./run.sh release-demo` shows it live in a throw-away clone, with `-DpushChanges=false`, so GitHub is not touched:

```mermaid
sequenceDiagram
    participant P as maven-release-plugin
    participant M as the poms
    participant B as mvn clean verify
    participant G as git
    P->>G: scm-check-modifications - no local changes allowed
    P->>M: 0.0.2-SNAPSHOT is now 0.0.2, scm tag is now Root-0.0.2
    P->>B: run-preparation-goals - build and test the release version
    B-->>P: BUILD SUCCESS
    P->>G: commit "[maven-release-plugin] prepare release Root-0.0.2"
    P->>G: tag Root-0.0.2
    P->>M: 0.0.2 is now 0.0.3-SNAPSHOT
    P->>G: commit "[maven-release-plugin] prepare for next development iteration"
    Note over P,G: pushChanges=true (the default) would push both commits and the tag here
```

On the [page](https://dmitryderkach.github.io/Maven/#release) every one of the 17 phases opens with an explanation and
its lines from the real log:

![release:prepare on the page](docs/images/page-release.png)

The plugin keeps its progress in `release.properties` (`completedPhase=...`) and backs up every pom as
`pom.xml.releaseBackup`. These are working files: `release:perform` or `release:clean` removes them, and they are in
`.gitignore` now.

### 6. What the 2021 history shows

The last commits of this repository are the trace of my first real release. The plugin's own
"prepare release" commit is missing — three `///` commits stand there instead:

```mermaid
gitGraph
    commit id: "6d8a87e Initial commit"
    commit id: "d9a1643 /// scm section"
    commit id: "afa93fd /// 0.0.1 by hand"
    commit id: "89ba047 ///" tag: "Root-0.0.1"
    commit id: "90749f4 next iteration"
```

| Time | Commit | What it is |
|---|---|---|
| 15:48 | `6d8a87e` Initial commit | The whole lesson — and the `target/` folders with `.class`, jar and war files, which should never be in git (removed in 2026) |
| 15:51 | `d9a1643` `///` | Adds `<scm>` with the git address, which the release plugin requires |
| 16:08 | `afa93fd` `///` | The result of `release:prepare`, **committed by hand**: version `0.0.1` in all poms, the four `pom.xml.releaseBackup`, and `release.properties` written at 16:01 with `completedPhase=run-preparation-goals`, so the build had passed but the plugin had not made its own commit |
| 16:32 | `89ba047` `///` | `release.properties` again, written at 16:08 with `completedPhase=scm-commit-release`. The plugin tagged this commit **`Root-0.0.1`** (tag message `[maven-release-plugin] copy for tag Root-0.0.1`) |
| 16:32 | `90749f4` `[maven-release-plugin] prepare for next development iteration` | The plugin's own commit: `0.0.2-SNAPSHOT`. With `pushChanges=true` it pushed this commit and the tag to GitHub |

The tag `Root-0.0.1` is kept as it is: it is part of the lesson. After the "next iteration" commit the plugin puts
the old value back into `<scm><tag>`, which is why `Root/pom.xml` still says `Root-0.0.1`.

### 7. From here to Spring Boot

The course continues with Hibernate and Spring. A Spring Boot project is a Maven project too; every piece of this
lesson is still there, only prepared for you:

| Here (2021) | In a Spring Boot project |
|---|---|
| `Root/pom.xml` as `<parent>` with `pluginManagement` | `spring-boot-starter-parent` as `<parent>`: versions of hundreds of libraries (`dependencyManagement`) and plugins |
| `<modules>` database → service → web | Big Spring applications are split the same way: persistence, service and web modules |
| `jar-with-dependencies` (classes of all jars unpacked into one) | `spring-boot-maven-plugin` `repackage`: jars kept whole in `BOOT-INF/lib`, loaded by Boot's own launcher |
| `web.war` copied into an external Tomcat | `spring-boot-starter-web` puts Tomcat **inside** the jar: `java -jar app.jar` starts the web server |
| `javax.servlet-api` as `provided` | `spring-boot-starter-tomcat` as `provided` when a Boot app is built as a war for an external Tomcat |
| `mvn release:prepare` | Still used; many teams now version from CI (a tag pushed by GitHub Actions) |

### What I wrote in 2021 and what was added in 2026

- **2021 (mine):** the four `pom.xml` (archetype + module dependencies + jar/assembly/dependency/release plugins),
  `UserDao`, `User`, `UserDto`, `UserService`, `ApplicationRunner`, `UserServlet`, `index.jsp`, `web.xml`
  and `service/src/main/resources/META-INF/MANIFEST.MF`.
- **2026 (clean-up):** everything marked `fix 2026` / `2026` in those files (see below), the tests in
  `src/test/java` of every module, the Maven Wrapper, `run.sh`/`run.ps1`, `docker-compose.yml`, CI, `site/`,
  `.devcontainer/` and this README. The Russian `Описание (2026)` comments explain each class and pom.

## How to run

### Requirements

- **JDK 11 or newer** (checked in CI on 11, 17 and 21). Maven is not needed: `mvnw` downloads Maven 3.9.16 on the first run.
- **Docker** — only for `web` (Tomcat 9).
- **git** — only for `release-demo` (it works on a git clone).

### One command

```bash
./run.sh            # Linux, macOS, Git Bash on Windows
```

```powershell
.\run.ps1           # Windows PowerShell
```

| Command | What it does | Docker |
|---|---|---|
| `./run.sh` or `./run.sh build` | `mvnw clean package` of all modules (the build order, plugin goals and tests are printed), then the contents and manifests of both jars, `lib/`, `java -jar` of both jars, the thin jar **without** `lib/` (fails on purpose) and the contents of `web.war` | no |
| `./run.sh web` | builds `web.war`, (re)starts Tomcat 9 and calls `/`, `/user?id=1`, `/user?id=abc` with curl. Tomcat keeps running: open <http://localhost:8082/> | yes |
| `./run.sh release-demo` | `mvn release:prepare -DpushChanges=false` in a clone at `Root/target/release-demo`: the 17 phases, the two commits and their diffs, the tag, the working files, then `release:clean` | no |
| `./run.sh test` | JUnit 5 tests of all modules (8 tests; the servlet runs on an embedded Tomcat, no Docker) | no |
| `./run.sh stop` | stops and removes the Tomcat container | yes |

In PowerShell it is the same with `.\run.ps1 <command>`. `TOMCAT_PORT=8090 ./run.sh web`
(`$env:TOMCAT_PORT = "8090"` in PowerShell) uses another port if 8082 is taken.

Example — the start of `./run.sh build`:

```text
== cd Root && ./mvnw clean package   (the reactor builds every module of Root/pom.xml in dependency order) ==
Reactor Build Order:
Root                                                               [pom]
database                                                           [jar]
service                                                            [jar]
web Maven Webapp                                                   [war]
Building Root 0.0.2-SNAPSHOT
--- clean:3.1.0:clean (default-clean) @ Root ---
Building database 0.0.2-SNAPSHOT
--- clean:3.1.0:clean (default-clean) @ database ---
--- resources:3.0.2:resources (default-resources) @ database ---
--- compiler:3.8.0:compile (default-compile) @ database ---
...
```

### Without the scripts

```bash
cd Root
./mvnw clean package                                                   # mvnw.cmd on Windows
java -jar service/target/service-0.0.2-SNAPSHOT.jar                    # the thin jar (needs service/target/lib/)
java -jar service/target/service-0.0.2-SNAPSHOT-jar-with-dependencies.jar
./mvnw test
```

`web/target/web.war` can be copied into the `webapps` folder of any Tomcat 9 (not 10+: Tomcat 10 switched from
`javax.servlet` to `jakarta.servlet`).

### In an IDE

Open `Root/pom.xml` as a project (IntelliJ IDEA: *Open*. Eclipse: *Import → Existing Maven Projects*). The IDE shows the
parent and three modules. Run `runner.ApplicationRunner` or the tests from there.

### Troubleshooting

- **`release-demo` says "Cannot prepare the release because you have local modifications"**: the clone contains only
  committed changes, so this should not happen. If you see it on Windows, `core.autocrlf=true` has changed line endings.
  The script clones with `-c core.autocrlf=false` for this reason.
- **Never run `mvn release:prepare` in your own clone without `-DpushChanges=false`**: it pushes a commit and a tag to
  the `<scm>` address in `Root/pom.xml` (this repository, over SSH).
- **`./run.sh web`: port 8082 is already in use** — `TOMCAT_PORT=8090 ./run.sh web`.
- **`mvn package` in `Root/service` alone fails with "Could not resolve dependencies ... database"** — build from
  `Root/` (see *Under the hood*, 1).

## 2026 clean-up

Bugs fixed (each place is marked `fix 2026` in the code):

- `UserServlet` did not open at any address: `web.xml` (version 2.3 from the archetype) had no `<servlet-mapping>`.
  Now `web.xml` 4.0 maps it to `/user`.
- `UserServlet.doGet` answered an empty page. Now it prints `userService.getUser(<id>)` and the chain of modules.
  `id` defaults to `1` as in 2021, and a non-numeric `id` gives `400` instead of a `NumberFormatException` (500).
- `javax.servlet:servlet-api:2.5` with scope `compile` was packed into `WEB-INF/lib` of `web.war`. Now
  `javax.servlet-api:4.0.1` is `provided`.
- `maven-dependency-plugin` also copied the test jars (`junit-4.11.jar`, `hamcrest-core-1.3.jar`) into `service/target/lib`.
  Now it uses `includeScope runtime`.
- Java 1.8 in `Root`, `database`, `service` but 11 in `web` — now `maven.compiler.release 11` for all modules.
- `ApplicationRunner` created a `UserService` but never used it. Now it prints the result of `getUser(1)`.
- `groupId com.epam` → `io.github.dmitryderkach`: the project has nothing to do with the company EPAM.
- `<url>http://www.example.com</url>` with `FIXME` from the archetype → the GitHub address.

Tests and infrastructure:

- JUnit 4.11 without a single test → JUnit 5 and 8 tests: `UserDaoTest` (database), `ApplicationRunnerTest`
  (service, including the output of `main`) and `UserServletTest` (web, on an embedded Tomcat 9 with the real
  `web.xml` and `index.jsp`).
- `maven-surefire-plugin` 2.22.1 → 3.6.1: with JUnit 5.14 the old version silently reported `Tests run: 0`.
- Maven Wrapper (Maven 3.9.16), `run.sh`/`run.ps1`, `docker-compose.yml` (Tomcat 9.0.123), `release-demo`.
- CI on Java 11, 17 and 21 runs the same scripts and checks the results: test counts, build order, `lib/`, both manifests,
  the contents of the fat jar and the war, Tomcat's answers, and that the release demo leaves the real repository untouched.
  Every fix was undone once in a copy (9 mutations), and each time a test or a CI check failed.
- GitHub Pages page `site/` (data recorded by `site/capture.py` in CI) and GitHub Codespaces (`.devcontainer/`).

Housekeeping:

- Removed from git: the three `target/` folders (classes, jars, `web.war`, Maven's status files), a compiled
  `ApplicationRunner.class` inside `src/main/java`, the release plugin's working files (`release.properties`,
  four `pom.xml.releaseBackup`) and the per-module Eclipse `.gitignore` files. A single `Root/.gitignore` covers
  everything now. They all remain in the history.
- `Описание (2026)` comments in every class and pom.

## Known issues

These are not bugs and were left as written in 2021:

- `UserDao` is a stub (`findById` always returns `Optional.empty()`), and `User`/`UserDto` are empty: the lesson is about
  the build, not the database.
- The servlet's package is called `test`.
- `service/src/main/resources/META-INF/MANIFEST.MF` (`Main-Class: runner.ApplicationRunner`) is not used:
  `maven-jar-plugin` and `maven-assembly-plugin` write their own manifests from the `<archive>` settings in the pom.
- The plugin versions from the 2021 archetype (`maven-compiler-plugin` 3.8.0, `maven-jar-plugin` 3.0.2/3.2.0,
  `maven-dependency-plugin` 2.8, `maven-release-plugin` 3.0.0-M1 …) are kept. They work on Java 11–21. Only Surefire was
  updated, because the old one did not run the tests.
- The `<scm>` section points at `git@github.com:DmitryDerkach/Maven.git` (SSH), as it did for the 2021 release.
