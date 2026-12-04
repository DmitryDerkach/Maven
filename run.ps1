# 2026: one-command run of the Maven multi-module lesson (Windows PowerShell). Needs JDK 11+.
#   .\run.ps1                the same as .\run.ps1 build
#   .\run.ps1 build          mvn clean package of all modules (database -> service -> web), then look inside
#                            what Maven built: the "thin" jar + lib\, the "fat" jar-with-dependencies and web.war
#   .\run.ps1 web            build web.war, (re)start Tomcat 9 in Docker, call the pages with curl and leave
#                            Tomcat running: open http://localhost:8082/ in a browser
#   .\run.ps1 release-demo   mvn release:prepare in a throw-away clone (target\release-demo): the commits, the tag
#                            and the files the release plugin makes. GitHub is not touched (pushChanges=false)
#   .\run.ps1 test           JUnit tests of all modules (the servlet runs on an embedded Tomcat, no Docker)
#   .\run.ps1 stop           stop and remove the Tomcat container
# Only "web" needs Docker. $env:TOMCAT_PORT = "8090" before .\run.ps1 web uses another port if 8082 is taken.
param(
    [string]$Command = "build"
)
# No $ErrorActionPreference = "Stop": Windows PowerShell 5.1 would treat docker's and git's progress output
# on stderr as an error. Each step's exit code is checked instead.
$script:code = 0

function Invoke-Step([scriptblock]$Block) {
    if ($script:code -ne 0) { return }
    & $Block
    $script:code = $LASTEXITCODE
}

function Write-Title([string]$Text) {
    Write-Host ""
    Write-Host "== $Text ==" -ForegroundColor Cyan
}

function Write-Note([string]$Text) {
    Write-Host $Text -ForegroundColor Yellow
}

$port = if ($env:TOMCAT_PORT) { $env:TOMCAT_PORT } else { "8082" }
$java = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME "bin\java.exe" } else { "java" }
$jar = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME "bin\jar.exe" } else { "jar" }

# the project version from Root\pom.xml (<version> of the Root project itself)
function Get-Version {
    [xml]$pom = Get-Content (Join-Path (Get-Location) "Root\pom.xml") -Raw -Encoding UTF8
    return $pom.project.version
}

# the files inside a jar/war, without the folder entries
function Show-Entries([string]$File) {
    & $jar tf $File | Where-Object { -not $_.EndsWith("/") }
}

# META-INF/MANIFEST.MF of a jar, read with .NET (no unzip needed)
function Show-Manifest([string]$File) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $File).Path)
    try {
        $reader = New-Object IO.StreamReader($zip.GetEntry("META-INF/MANIFEST.MF").Open())
        $reader.ReadToEnd().TrimEnd()
        $reader.Close()
    } finally {
        $zip.Dispose()
    }
}

# the lines of a Maven log that show the order: modules, plugin goals, tests, summary
$buildPattern = 'Reactor Build Order|^\[INFO\] (Root|database|service|web Maven Webapp) *(\[|$)|--- .* @ |Building (Root|database|service|web)|Tests run: [0-9]+, F.* -- in|Reactor Summary|SUCCESS \[|BUILD'

function Show-Log([string]$Log, [string]$Pattern) {
    Get-Content $Log | Select-String -CaseSensitive -Pattern $Pattern | ForEach-Object {
        ($_.Line -replace '^\[INFO\] ', '') -replace ' *\[[0-9]/4\]$', ''
    }
}

# the changed lines of "git diff A B", each file introduced by "# <file>". --ignore-cr-at-eol: on Windows
# the release plugin writes the poms back with CRLF, and every line would look changed
function Show-Changes([string]$From, [string]$To) {
    git diff --ignore-cr-at-eol -U0 $From $To | Select-String -Pattern '^(\+\+\+ b/|[-+] )' | ForEach-Object {
        $_.Line -replace '^\+\+\+ b/', '  # '
    }
}

function Invoke-Build {
    $version = Get-Version
    Write-Title "cd Root; .\mvnw.cmd clean package   (the reactor builds every module of Root\pom.xml in dependency order)"
    $log = Join-Path ([IO.Path]::GetTempPath()) "maven-modules-build.log"
    Set-Location Root
    & .\mvnw.cmd -B clean package *> $log
    $mvnCode = $LASTEXITCODE
    Set-Location ..
    if ($mvnCode -ne 0) {
        Get-Content $log
        Remove-Item $log
        $script:code = $mvnCode
        return
    }
    Show-Log $log $buildPattern
    New-Item -ItemType Directory -Force Root\target | Out-Null
    Move-Item -Force $log Root\target\build.log

    $thin = "Root\service\target\service-$version.jar"
    $fat = "Root\service\target\service-$version-jar-with-dependencies.jar"

    Write-Title "Thin jar: $thin - only the classes of the service module"
    Show-Entries $thin
    Write-Title "Its META-INF/MANIFEST.MF: Main-Class for java -jar, Class-Path for the jars of other modules"
    Show-Manifest $thin
    Write-Title "dir Root\service\target\lib   (maven-dependency-plugin copied the runtime dependencies here)"
    Get-ChildItem Root\service\target\lib -Name
    Write-Title "java -jar $thin"
    Invoke-Step { & $java -jar $thin }

    Write-Title "The same thin jar without lib\ next to it: the database module is missing"
    $alone = "Root\service\target\thin-jar-alone"
    if (Test-Path $alone) { Remove-Item -Recurse -Force $alone }
    New-Item -ItemType Directory $alone | Out-Null
    Copy-Item $thin $alone
    # java's stderr goes through cmd: in Windows PowerShell 5.1 a redirected native stderr would become an error record
    $aloneJar = Join-Path $alone "service-$version.jar"
    $aloneOutput = cmd /c "`"$java`" -jar `"$aloneJar`" 2>&1"
    $aloneCode = $LASTEXITCODE
    $aloneOutput | Select-Object -First 2
    Write-Note "(exit code $aloneCode - expected: java finds UserService in the jar, but UserDao is in database-$version.jar)"

    Write-Title "Fat jar: $fat - the classes of service AND database in one file"
    Show-Entries $fat
    Write-Title "Its META-INF/MANIFEST.MF: no Class-Path - nothing is needed next to it"
    Show-Manifest $fat
    Write-Title "java -jar $fat"
    Invoke-Step { & $java -jar $fat }

    Write-Title "Root\web\target\web.war - the web application: the jars of service and database are in WEB-INF/lib"
    Show-Entries Root\web\target\web.war
    Write-Title "Done. .\run.ps1 web runs web.war in Tomcat 9, .\run.ps1 release-demo shows maven-release-plugin"
}

function Invoke-Web {
    Set-Location Root
    Invoke-Step { .\mvnw.cmd -B -q package -DskipTests }
    Set-Location ..
    Invoke-Step { docker compose up -d --force-recreate --wait }
    if ($script:code -ne 0) { return }
    $url = "http://localhost:$port"
    Write-Title "curl $url/   (index.jsp)"
    Invoke-Step { curl.exe -sS "$url/" }
    Write-Title "curl $url/user?id=1   (UserServlet, web.xml maps it to /user)"
    Invoke-Step { curl.exe -sS "$url/user?id=1" }
    Write-Title "curl -s -o NUL -w '%{http_code}' $url/user?id=abc   (not a number)"
    Invoke-Step { curl.exe -sS -o NUL -w "%{http_code}`n" "$url/user?id=abc" }
    Write-Title "Tomcat log: the application was deployed"
    docker compose logs --no-log-prefix tomcat | Select-String -Pattern 'Deployment of web application directory' | ForEach-Object { $_.Line }
    Write-Title "Tomcat is running: open $url/ in a browser (.\run.ps1 stop stops it)"
}

function Invoke-ReleaseDemo {
    git rev-parse --git-dir *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "release-demo needs a git clone of the repository (git clone https://github.com/DmitryDerkach/Maven.git)"
        $script:code = 1
        return
    }
    $demo = "Root\target\release-demo"
    if (Test-Path $demo) { Remove-Item -Recurse -Force $demo }
    New-Item -ItemType Directory -Force Root\target | Out-Null
    Write-Title "git clone . $demo   (a throw-away copy: the release plugin commits and tags only there)"
    # autocrlf=false already at checkout: with core.autocrlf=true (the Git for Windows default) the files would
    # get CRLF and look modified - and release:prepare refuses to release a working copy with local modifications
    Invoke-Step { git clone -q -c core.autocrlf=false . $demo }
    if ($script:code -ne 0) { return }
    Write-Note "(only committed changes are in the copy)"
    Set-Location $demo
    git config user.name "Release Demo"
    git config user.email "release-demo@example.com"
    $version = Get-Version
    Write-Title "Before: version $version, the last commits and tags"
    git log --oneline --decorate -3

    Write-Title "cd Root; .\mvnw.cmd -B release:prepare -DpushChanges=false"
    $log = Join-Path (Get-Location) "release-prepare.log"
    Set-Location Root
    & .\mvnw.cmd -B release:prepare "-DpushChanges=false" *> $log
    $mvnCode = $LASTEXITCODE
    Set-Location ..
    if ($mvnCode -ne 0) {
        Get-Content $log
        $script:code = $mvnCode
        return
    }
    # the plugin's own steps; the nested "[INFO] [INFO]" lines are the build it runs (clean verify) - shown briefly
    Show-Log $log 'starting prepare goal|\[prepare\]|Transforming|Executing goals|\[INFO\] \[INFO\] (Building (Root|database|service|web)|Tests run: [0-9]+, F.* -- in|BUILD)|Tagging|BUILD'

    Write-Title "After: two new commits and a new tag"
    git log --oneline --decorate -4
    Write-Title "Commit 1 - the release: versions without -SNAPSHOT (git diff HEAD~2 HEAD~1)"
    git diff --ignore-cr-at-eol --stat HEAD~2 HEAD~1
    Show-Changes "HEAD~2" "HEAD~1"
    Write-Title "Commit 2 - the next development version (git diff HEAD~1 HEAD)"
    Show-Changes "HEAD~1" "HEAD"
    $tag = git describe --tags --abbrev=0 HEAD~1
    Write-Title "The tag points at the release commit: git show --no-patch $tag"
    git show --no-patch --format="commit %h %s" $tag
    Write-Title "Working files of the plugin (not committed: Root\.gitignore lists them)"
    Set-Location Root
    Get-ChildItem -Recurse -Name -Include release.properties, *.releaseBackup | Where-Object { $_ -notmatch '^target' }
    Get-Content release.properties | Select-String -Pattern '^(completedPhase|scm.tag)=' | ForEach-Object { $_.Line }
    Write-Title ".\mvnw.cmd release:clean removes them (release:perform would build, deploy and remove them too)"
    Invoke-Step { .\mvnw.cmd -B -q release:clean }
    if (Test-Path release.properties) { "release.properties: still there" } else { "release.properties: removed" }
    Write-Title "Done. In 2021 the same plugin made tag Root-0.0.1 and the commit '[maven-release-plugin] prepare for next development iteration'"
}

# run from the repository folder, and return the caller to their folder at the end
Push-Location $PSScriptRoot
try {
    switch ($Command) {
        "build" { Invoke-Build }
        "web" { Invoke-Web }
        "release-demo" { Invoke-ReleaseDemo }
        "test" {
            Set-Location Root
            Invoke-Step { .\mvnw.cmd -B test }
        }
        "stop" {
            Invoke-Step { docker compose down }
        }
        default {
            Write-Host "Unknown command: $Command (expected: build, web, release-demo, test, stop)"
            $script:code = 1
        }
    }
} finally {
    Pop-Location
}
exit $script:code
