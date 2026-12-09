---
profile: csharp
kind: language
origin: preset
checked: 2026-11-26
devbox: [dotnet-sdk_10@10.0.401]
---
# C# profile

Covers C# test tools on .NET (Core) and the `dotnet` CLI under devbox, in
both of `dotnet test`'s modes: VSTest and Microsoft.Testing.Platform (MTP).
F# and VB projects build the same way but have no preset. .NET Framework
projects can't run tests here, and Detection says how to spot them. Browser
E2E, schema-driven API tests, databases and network chaos live in the
cross-language profiles.

Every record below ran on 2026-11-26 in `profiles/samples/csharp/` on a
NixOS host with devbox 0.17.2 and Docker 29.8.1, unless it says `copy`. The
sample is a solution (`Tally.slnx`) with an ASP.NET Core app and three test
projects in VSTest mode. There's one each for xUnit v3, NUnit and MSTest.
`check.sh` beside the sample re-runs every record. It makes the MTP-mode
copy and the other copies itself.

## Detection

| Signal | Means |
|---|---|
| `*.sln`, `*.slnx` | solution. `dotnet test` in its folder runs every test project in it. |
| `*.csproj` with `Sdk="Microsoft.NET.Sdk"`, `Sdk="Microsoft.NET.Sdk.Web"` or `Sdk="MSTest.Sdk/..."` | SDK-style project. See Environment, dotnet. |
| `*.csproj` without `Sdk=`, `<TargetFrameworkVersion>`, `packages.config` | old-style .NET Framework project. Windows only, see Pitfalls. |
| `<TargetFramework>`, `<TargetFrameworks>` in `*.csproj` or `Directory.Build.props` | target frameworks. `netN.0` needs the .NET N runtime. `net4x` is .NET Framework. |
| `-windows` in a target framework, `<UseWPF>`, `<UseWindowsForms>` | Windows desktop project. It builds with a flag and doesn't run. See Pitfalls. |
| `global.json` with `"sdk"` | the SDK version the SUT pins, with its `rollForward`. See Pitfalls. |
| `global.json` with `"runner": "Microsoft.Testing.Platform"` | MTP mode. See Environment, MTP mode. |
| `Directory.Packages.props` | central package management. `dotnet add package` writes the version there. |
| `.config/dotnet-tools.json`, `dotnet-tools.json` | local .NET tools. `dotnet tool restore` installs them. |
| `xunit.v3` or `xunit.v3.mtp-v2` in `*.csproj` | existing: xUnit v3 (Unit, Component). Needs MTP mode on SDK 10. |
| `xunit.v3.mtp-off`, or `xunit` with `xunit.runner.visualstudio` | existing: xUnit v3 (Unit, Component), in VSTest mode |
| `NUnit` in `*.csproj` | existing: NUnit (Unit, Component) |
| `MSTest`, `MSTest.TestFramework` or `MSTest.Sdk` in `*.csproj` | existing: MSTest (Unit, Component) |
| `Microsoft.AspNetCore.Mvc.Testing`, `WebApplicationFactory` in tests | existing: WebApplicationFactory (API) |
| `WireMock.Net` in `*.csproj` | existing: WireMock.Net (Component, Chaos) |
| `Testcontainers` in `*.csproj` | existing: Testcontainers (Component) |
| `coverlet.collector`, `coverlet.msbuild`, `coverlet.MTP` in `*.csproj` | existing: coverlet (Coverage) |
| `Microsoft.Testing.Extensions.CodeCoverage` in `*.csproj` | existing: Microsoft code coverage (Coverage) |
| `FsCheck`, `CsCheck` in `*.csproj` | existing: that property tool (Property). CsCheck has no preset. |
| `stryker-config.json`, `dotnet-stryker` in a tool manifest | existing: Stryker.NET (Mutation) |
| `Microsoft.Playwright`, `Selenium.WebDriver` in `*.csproj` | existing: that browser tool (E2E). See `browser.md`. |
| `dotnet test` in `.github/workflows/*.yml`, `build.cake`, `build.ps1`, `build/_build.csproj` | commands: the SUT's own test entry point |

## Environment

Add the SDK whose major matches the SUT's newest target framework. If
`global.json` pins an SDK, match its feature band too (see Pitfalls). The
host has no `dotnet`, so `devbox run` and `devbox run --pure` behaved the
same here.

| Package | Add when | Version checked |
|---|---|---|
| `dotnet-sdk_10@<full version>` | SUT targets net10.0, or pins a 10.0 SDK | 10.0.401, runtime 10.0.12. Bands 10.0.1xx to 10.0.4xx are listed. |
| `dotnet-sdk@8.0.<patch>` | SUT pins an 8.0.4xx SDK | 8.0.425. `dotnet-sdk_8` stops at 8.0.403. |
| `dotnet-sdk_11@11.0.100-rc.1.26425.128` | SUT targets net11.0 | the only .NET 11 devbox lists. .NET 11 went GA on 2026-11-10. |
| `path:./dotnet-combined` | SUT needs two runtimes, such as `net8.0;net10.0` | SDKs 8.0.425 and 10.0.401 in one `dotnet` |

`devbox search dotnet-sdk_10 --show-all` lists the full versions. Put this
in the working repo's `devbox.json`. `DOTNET_ROOT` lets tool launchers find
the runtime (see Pitfalls). The other two turn off telemetry and first-run
text.

```json
"env": {
  "DOTNET_ROOT": "$PWD/.devbox/nix/profile/default/share/dotnet",
  "DOTNET_CLI_TELEMETRY_OPTOUT": "1",
  "DOTNET_NOLOGO": "1"
}
```

Two SDK packages don't share one `dotnet` (see Pitfalls). A local flake
does. The sample keeps it in `dotnet-combined/flake.nix` beside its
`devbox.json`, pinned to the nixpkgs commit devbox resolved for the SDKs.

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/55ba7f49ef2962b42cbd126522b7df5f95037679";
  outputs = { nixpkgs, ... }:
    let pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in {
      packages.x86_64-linux.default =
        pkgs.dotnetCorePackages.combinePackages [ pkgs.dotnet-sdk_10 pkgs.dotnet-sdk ];
    };
}
```

NuGet downloads land in `~/.nuget/packages`, outside the working repo.
`dnx <package>` runs a .NET tool without installing it anywhere, which
keeps tool manifests out of the SUT.

### devbox

- `devbox add dotnet-sdk_10@<full version>`
  - does: adds the SDK, run at the working repo root
  - result: exit 0, 6.3 s on first download
  - checked: 2026-11-26, sample, devbox 0.17.2
- `dotnet --version && dotnet --list-sdks`
  - does: shows the SDK in use
  - result: exit 0, `10.0.401 [/nix/store/...-dotnet-sdk-10.0.401/share/dotnet/sdk]`
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet --list-runtimes`
  - does: shows the runtimes tests can run on
  - result: exit 0, `Microsoft.AspNetCore.App 10.0.12` and `Microsoft.NETCore.App 10.0.12`
  - checked: 2026-11-26, sample, SDK 10.0.401
- `devbox run --pure -- "cd sut && dotnet --version"`
  - does: runs with no host PATH, run at the working repo root
  - result: exit 0, `10.0.401`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `echo "[a    b]"`
  - does: shows devbox squeezing spaces inside a command (see Pitfalls)
  - result: exit 0, `[a b]`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox rm dotnet-sdk_10@10.0.401 && devbox add dotnet-sdk_10@10.0.103`
  - does: switches to the SDK band a `global.json` pins, run at the working repo root
  - result: exit 0, 10.1 s, then `dotnet --version` printed `10.0.103` under a `10.0.100` pin
  - checked: 2026-11-26, copy, devbox 0.17.2
- `devbox add dotnet-sdk@8.0.425`
  - does: shows that a second SDK package stays hidden, run at the working repo root
  - result: exit 0, 6.3 s. `dotnet --list-sdks` still printed only `10.0.401`.
  - checked: 2026-11-26, copy, devbox 0.17.2
- `devbox rm dotnet-sdk_10@10.0.401 && devbox add path:./dotnet-combined`
  - does: swaps in the combined flake, run at the working repo root
  - result: exit 0, 3.4 s. `dotnet --list-sdks` printed `8.0.425` and `10.0.401`, and both runtimes.
  - checked: 2026-11-26, copy, devbox 0.17.2
- `devbox rm dotnet-sdk_10@10.0.401 && devbox add dotnet-sdk_11@11.0.100-rc.1.26425.128`
  - does: adds the .NET 11 release candidate, run at the working repo root
  - result: exit 0, 16.6 s
  - checked: 2026-11-26, copy, devbox 0.17.2
- `dotnet new web -n App -o . >/dev/null && dotnet add package Microsoft.AspNetCore.Mvc.Testing --version 11.0.0 >/dev/null && dotnet build`
  - does: builds a net11.0 app that uses an 11.0.0 package on the RC SDK
  - result: exit 0, `Build succeeded.` The app then started with `Now listening on: http://127.0.0.1:5099`.
  - checked: 2026-11-26, copy, SDK 11.0.100-rc.1

### dotnet

These run in VSTest mode, the default. `dotnet test` with no argument finds
the one solution or project in the folder. Swap the folder for a project
path to run one test project.

- `dotnet sln list`
  - does: lists the solution's projects, to find the test projects
  - result: exit 0, 4 projects, `tests/Tally.Tests/Tally.Tests.csproj` among them
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet restore`
  - does: fetches packages for every project
  - result: exit 0, `All projects are up-to-date for restore.` warm. Cold, 8.1 s and 734 MB (see Pre-warm).
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet build`
  - does: builds the solution
  - result: exit 0, `Build succeeded.`, 9.6 s after a restore
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet test`
  - does: builds and runs every test project in the solution. Prints one summary line per project.
  - result: exit 0, `Passed!  - Failed:     0, Passed:    25, Skipped:     0, Total:    25` for `Tally.Tests.dll`, plus 4 each for NUnit and MSTest, 13.7 s
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet test --no-build <test project dir>`
  - does: runs one test project without building
  - result: exit 0, `Passed:    25`, about 10 s with the container test
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet test --no-build --list-tests <test project dir> | grep -c "^ *Tally[.]"`
  - does: counts tests without running them
  - result: exit 0, `25`
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet test --no-build --logger trx --results-directory TestResults/trx && grep -ho "<Counters total=\"[0-9]*\" executed=\"[0-9]*\" passed=\"[0-9]*\" failed=\"[0-9]*\"" TestResults/trx/*.trx`
  - does: writes one TRX file per test project and prints their counts, for the recon report
  - result: exit 0, `<Counters total="25" executed="25" passed="25" failed="0"`, plus two lines of 4
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet msbuild <project> -getProperty:TargetFramework -getProperty:OutputType -getProperty:IsTestProject`
  - does: reads properties after imports, so `Directory.Build.props` counts
  - result: exit 0, `{"Properties":{"TargetFramework":"net10.0","OutputType":"Exe","IsTestProject":"true"}}`
  - checked: 2026-11-26, sample, SDK 10.0.401
- `grep -rhoE "<TargetFrameworks?>[^<]*|<TargetFrameworkVersion>[^<]*" --include=*.csproj --include=*.props . | sort | uniq -c`
  - does: lists every target framework in the tree, to pick the SDK and spot Windows-only projects
  - result: exit 0, `<TargetFramework>net10.0-windows`, `<TargetFrameworkVersion>v4.7.2`, `<TargetFrameworks>net48;net10.0`
  - checked: 2026-11-26, copy with Windows-only projects
- `grep -rL "Sdk=" --include=*.csproj .`
  - does: lists old-style projects
  - result: exit 0, `./legacy/Legacy.csproj`
  - checked: 2026-11-26, copy with Windows-only projects
- `dotnet add <project> package <id> --version <version>`
  - does: adds a test dependency and restores
  - result: exit 0, `PackageReference for package 'Microsoft.AspNetCore.Mvc.Testing' version '10.0.15' added`
  - checked: 2026-11-26, copy, SDK 10.0.401
- `dotnet add <project> package Microsoft.AspNetCore.Mvc.Testing`
  - does: shows what an unpinned add picks
  - result: exit 1, `NU1202: Package Microsoft.AspNetCore.Mvc.Testing 11.0.0 is not compatible with net10.0`
  - checked: 2026-11-26, copy, SDK 10.0.401
- `dotnet add package Humanizer.Core --version 2.14.1`
  - does: adds a package under central package management
  - result: exit 0. The csproj got `<PackageReference Include="Humanizer.Core" />` and `Directory.Packages.props` got the version.
  - checked: 2026-11-26, copy, SDK 10.0.401
- `dotnet new sln -n <name>`
  - does: makes a solution file
  - result: exit 0, wrote `Tally.slnx`, not `.sln`
  - checked: 2026-11-26, copy, SDK 10.0.401
- `DOTNET_ROLL_FORWARD=Major dotnet test`
  - does: runs net8.0 tests on the .NET 10 runtime
  - result: exit 0, `Passed!  - Failed:     0, Passed:     1`. Without it, exit 1 with `You must install or update .NET to run this application`.
  - checked: 2026-11-26, copy with a net8.0 NUnit project, SDK 10.0.401
- `dotnet test -f net10.0`
  - does: runs one target of a multi-targeted project
  - result: exit 0, `Passed:     1` for `net48;net10.0`. Without `-f`, exit 1 on the net48 half.
  - checked: 2026-11-26, copy, SDK 10.0.401
- `dotnet build -p:EnableWindowsTargeting=true`
  - does: builds a `net10.0-windows` WinForms project on Linux
  - result: exit 0, `Build succeeded.` Without it, exit 1 with `NETSDK1100`.
  - checked: 2026-11-26, copy, SDK 10.0.401
- `dotnet build-server shutdown`
  - does: stops the MSBuild nodes and the compiler server
  - result: exit 0, `MSBuild server shut down successfully.` They held about 850 MB (see Pitfalls).
  - checked: 2026-11-26, sample, SDK 10.0.401

### MTP mode

A `global.json` at the SUT root with `"test": {"runner":
"Microsoft.Testing.Platform"}` switches `dotnet test` to MTP. Every test
project must then run on MTP. The copy changed the xUnit package to
`xunit.v3` and added `<OutputType>Exe</OutputType>` plus
`<EnableNUnitRunner>true</EnableNUnitRunner>` or
`<EnableMSTestRunner>true</EnableMSTestRunner>` to the other two. Paths take
`--project` or `--solution`, and filter options belong to each framework.

- `dotnet test`
  - does: runs every test project on MTP
  - result: exit 0, `total: 33`, `succeeded: 33`, 15.5 s with a build
  - checked: 2026-11-26, MTP copy, SDK 10.0.401
- `dotnet test`, with only `global.json` changed
  - does: shows MTP mode with VSTest projects left in the solution
  - result: exit 1, `global.json defines test runner to be Microsoft.Testing.Platform. All projects must use that test runner.`
  - checked: 2026-11-26, MTP copy, SDK 10.0.401
- `dotnet test --project <test project> --no-build --filter-namespace <namespace>`
  - does: runs one layer by namespace with xUnit's own filter
  - result: exit 0, `total: 14`
  - checked: 2026-11-26, MTP copy, xUnit v3 4.0.3
- `dotnet test --project <test project> --no-build --filter "FullyQualifiedName~<namespace>"`
  - does: the same with the VSTest filter syntax, which xUnit 4 accepts
  - result: exit 0, `total: 14`
  - checked: 2026-11-26, MTP copy, xUnit v3 4.0.3
- `dotnet test --no-build --filter-namespace Tally.Tests.Unit`
  - does: shows an xUnit-only option sent to the whole solution
  - result: exit 5, `Unknown option '--filter-namespace'` from the NUnit and MSTest projects
  - checked: 2026-11-26, MTP copy, SDK 10.0.401
- `dotnet test --project <test project> --no-build --filter-namespace Tally.Tests.Unitt`
  - does: shows a filter that matches nothing
  - result: exit 8, `total: 0`
  - checked: 2026-11-26, MTP copy, SDK 10.0.401

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | xUnit v3 | CLI SUT, or a service started as its own process. Run the built app with `Process` and check stdout and exit code. | 2 tests, 0.24 s. No new packages. |
| E2E | `browser.md` | the SUT has a web UI | see that profile |
| API | WebApplicationFactory | ASP.NET Core SUT. Requests run in process with no port. | 2 tests, 0.56 s. One package whose major must match the target framework. |
| API | `api.md` | the SUT publishes an OpenAPI schema, or is already stood up | see that profile |
| Component | xUnit v3 | a class with collaborators passed in | 2 tests in the component layer |
| Component | WireMock.Net | an HTTP dependency to stub | 4 tests. One package, which pulls in GraphQL and Humanizer with its locale packages. |
| Component | Testcontainers | a real database or broker in Docker | 1 test, about 3 s with the image present. Needs Docker. |
| Unit | xUnit v3 | any .NET SUT | 14 tests, 0.37 s |
| Unit | NUnit | any .NET SUT | 4 tests, 46 ms |
| Unit | MSTest | any .NET SUT | 4 tests, 0.18 s |
| Coverage | coverlet | VSTest mode with `coverlet.collector`, or MTP with `coverlet.MTP` | 11.5 s against 10.2 s without it. One cobertura file per test project. |
| Coverage | dotnet-coverage | no project edit, either mode, and child processes count | 16.6 s for the solution. A 30 MB cobertura file. |
| Coverage | Microsoft code coverage | MTP mode, one package in the test project | 5.7 s with a build |
| Property | FsCheck | pure functions with invariants | 3 properties, 1000 tries each, in the 0.37 s unit run |
| Mutation | Stryker.NET | unit and component tests over in-process code | NUnit on VSTest: 18 mutants tested in 24 s. xUnit on MTP: 57 in 46 s. |
| Chaos | WireMock.Net | an HTTP dependency that's slow or drops the connection | 2 of the 4 component tests |
| Chaos | `chaos.md` | network or process faults between services | see that profile |

## Tools

### xUnit v3

- jobs: Unit, Component, E2E
- package: `xunit.v3.mtp-off` for VSTest mode, `xunit.v3` for MTP mode
- version: 4.0.3
- docs: https://xunit.net/docs/getting-started/v3/microsoft-testing-platform

xUnit 4.0 made MTP v2 the default and dropped Mono. In VSTest mode the
project also needs `xunit.runner.visualstudio` (4.0.1 here) and
`Microsoft.NET.Test.Sdk` (18.12.0 here). A v3 test project is an
executable, so `dotnet run` gives xUnit's own fast runner. The sample keeps
one namespace per layer.

- `dotnet test <test project dir> --no-build --filter "FullyQualifiedName~<namespace>"`
  - does: runs one layer by namespace
  - result: exit 0. Unit `Passed:    14`, Component `Passed:     7`, Api `Passed:     2`, E2E `Passed:     2`
  - checked: 2026-11-26, sample, xUnit v3 4.0.3
- `dotnet test --no-build --filter "FullyQualifiedName~Tally.Tests.Unit"`
  - does: the same filter across the solution
  - result: exit 0, `Passed:    14`, and `No test matches the given testcase filter` for the NUnit and MSTest projects
  - checked: 2026-11-26, sample, xUnit v3 4.0.3
- `dotnet test --no-build --filter "FullyQualifiedName~Tally.Tests.Unitt"`
  - does: shows a filter that matches nothing
  - result: exit 0, `No test matches the given testcase filter` three times and no summary line
  - checked: 2026-11-26, sample, SDK 10.0.401
- `dotnet run --project <test project dir> --no-build -- -namespace <namespace> -noColor`
  - does: runs xUnit's native runner, skipping VSTest
  - result: exit 0, `Tally.Tests  Total: 14, Errors: 0, Failed: 0, Skipped: 0`, 2.2 s
  - checked: 2026-11-26, sample, xUnit v3 4.0.3
- `dotnet test <test project dir>`, with `xunit.v3` in place of `xunit.v3.mtp-off`
  - does: shows the plain package in VSTest mode
  - result: exit 1, `Testing with VSTest target is no longer supported by Microsoft.Testing.Platform on .NET 10 SDK and later`
  - checked: 2026-11-26, copy, xUnit v3 4.0.3
- `dotnet new xunit -n <name>`
  - does: shows what the SDK's template gives
  - result: exit 0, `Include="xunit" Version="2.9.3"`, which is xUnit v2
  - checked: 2026-11-26, copy, SDK 10.0.401

### NUnit

- jobs: Unit, Component
- package: `NUnit` with `NUnit3TestAdapter` and `Microsoft.NET.Test.Sdk`
- version: 5.0.0, adapter 6.3.1
- docs: https://docs.nunit.org/articles/vs-test-adapter/NUnit-And-Microsoft-Test-Platform.html

NUnit 5 makes `Assert.ThrowsAsync` return a task that must be awaited. The
`nunit` template still gives NUnit 4.3.2 and adapter 5.0.0. For MTP mode, add
`<EnableNUnitRunner>true</EnableNUnitRunner>` and `<OutputType>Exe</OutputType>`.

- `dotnet test tests/Tally.NUnitTests --no-build`
  - does: runs the NUnit project
  - result: exit 0, `Passed!  - Failed:     0, Passed:     4`, 46 ms in tests
  - checked: 2026-11-26, sample, NUnit 5.0.0, NUnit3TestAdapter 6.3.1

### MSTest

- jobs: Unit, Component
- package: `MSTest`
- version: 4.5.3
- docs: https://learn.microsoft.com/en-us/dotnet/core/testing/unit-testing-mstest-running-tests

The `MSTest` metapackage runs on VSTest unless the project sets
`<EnableMSTestRunner>true</EnableMSTestRunner>` and
`<OutputType>Exe</OutputType>`. A project on `Sdk="MSTest.Sdk"` runs on MTP
by default, according to its docs.

- `dotnet test tests/Tally.MSTests --no-build`
  - does: runs the MSTest project
  - result: exit 0, `Passed!  - Failed:     0, Passed:     4`, 0.18 s in tests
  - checked: 2026-11-26, sample, MSTest 4.5.3

### WebApplicationFactory

- jobs: API
- package: `Microsoft.AspNetCore.Mvc.Testing`, major matching the target framework
- version: 10.0.15
- docs: https://learn.microsoft.com/en-us/aspnet/core/test/integration-tests

`WebApplicationFactory<Program>` starts the app's own `Program` in the test
process and hands out an `HttpClient`. The sample's `Program` starts the web
API unless its first argument is `split`, since the factory starts it with
no app arguments.

- `dotnet test <test project dir> --no-build --filter "FullyQualifiedName~Tally.Tests.Api"`
  - does: runs the in-process API tests
  - result: exit 0, `Passed:     2`, 0.56 s in tests
  - checked: 2026-11-26, sample, Microsoft.AspNetCore.Mvc.Testing 10.0.15

### WireMock.Net

- jobs: Component, Chaos
- package: `WireMock.Net`
- version: 2.34.0
- docs: https://wiremock.org/dotnet/faults/

`WireMockServer.Start()` listens on a free port. The sample points its
`HttpClient` at `server.Url` with a 500 ms timeout. It stubs a good reply, a
503, `WithDelay(TimeSpan.FromSeconds(2))` and
`WithFault(FaultType.EMPTY_RESPONSE)`. The only other fault type is
`MALFORMED_RESPONSE_CHUNK`.

- `dotnet test <test project dir> --no-build --filter "FullyQualifiedName~RateClientTests"`
  - does: runs the stubbed-dependency tests, two of them faults
  - result: exit 0, `Passed:     4`
  - checked: 2026-11-26, sample, WireMock.Net 2.34.0

### Testcontainers

- jobs: Component
- package: `Testcontainers.<Module>`, such as `Testcontainers.PostgreSql`
- version: 4.17.0
- docs: https://dotnet.testcontainers.org/modules/postgres/

`new PostgreSqlBuilder("postgres:15-alpine").Build()` takes the image in
its constructor since 4.10. The parameterless one is deprecated. With xUnit
v3, `IAsyncLifetime` returns `ValueTask`. A `testcontainers/ryuk` container
removes the others when the test process exits.

- `dotnet test <test project dir> --no-build --filter "FullyQualifiedName~LedgerContainerTests"`
  - does: runs a test against PostgreSQL in Docker
  - result: exit 0, `Passed:     1`. 0 postgres containers left after.
  - checked: 2026-11-26, sample, Testcontainers 4.17.0, Docker 29.8.1, `postgres:15-alpine`

### coverlet

- jobs: Coverage
- package: `coverlet.collector` for VSTest mode, `coverlet.MTP` for MTP mode
- version: 10.1.1
- docs: https://github.com/coverlet-coverage/coverlet/blob/master/Documentation/VSTestIntegration.md

The test templates already reference `coverlet.collector`. `coverlet.msbuild`
(`-p:CollectCoverage=true`) is a third form, [claude] unverified here.

- `dotnet test --no-build --collect:"XPlat Code Coverage" --results-directory TestResults/cov`
  - does: writes `TestResults/cov/<guid>/coverage.cobertura.xml` for each test project with the collector
  - result: exit 0, 2 files, 11.5 s
  - checked: 2026-11-26, sample, coverlet.collector 10.1.1
- `grep -o "<coverage line-rate=\"[^\"]*\"" TestResults/cov/*/coverage.cobertura.xml`
  - does: prints each file's line rate
  - result: exit 0, `0.8969` from the xUnit project and `0.4978` from the NUnit one
  - checked: 2026-11-26, sample, coverlet.collector 10.1.1
- `dotnet test <test project dir> --no-build --filter "FullyQualifiedName~Tally.Tests.E2E" --collect:"XPlat Code Coverage"`
  - does: shows E2E coverage of code run in a child process
  - result: exit 0, `<class name="Cli" filename="Program.cs" line-rate="0"`
  - checked: 2026-11-26, sample, coverlet.collector 10.1.1
- `dotnet test --project <test project> --no-build --coverlet --coverlet-output-format cobertura`
  - does: coverage in MTP mode. Writes `TestResults/coverage.cobertura.<timestamp>.xml`.
  - result: exit 0, `<package name="Tally" line-rate="0.9213"`, while the file's root said `0.0951`
  - checked: 2026-11-26, MTP copy, coverlet.MTP 10.1.1
- `dotnet test --no-build --collect "XPlat Code Coverage"`
  - does: shows the collector in MTP mode
  - result: exit 5, `Test run completed with non-success exit code: 5`
  - checked: 2026-11-26, MTP copy, SDK 10.0.401

Explore's connector for `coverage.cobertura.xml` is `../.claude/skills/framer-run/tree/cobertura.py`.
coverlet names each package for its assembly, so groups are projects.

- `python3 ../.claude/skills/framer-run/tree/cobertura.py TestResults/all.cobertura.xml --base . --out cobertura.tree.json && python3 ../.claude/skills/framer-run/tree/check.py cobertura.tree.json`
  - does: turns the Cobertura report into an Explore coverage tree and validates it
  - result: exit 0, `cobertura.tree.json: ok, coverage (cobertura): 24 groups, 1906 files`
  - checked: 2026-12-04, sample, coverlet.collector 10.1.1

### dotnet-coverage

- jobs: Coverage
- package: `dotnet-coverage`, a .NET tool run with `dnx`
- version: 18.12.0
- docs: https://learn.microsoft.com/en-us/dotnet/core/additional-tools/dotnet-coverage

It wraps any command and counts the processes that command starts, so it
needs no project edit and counts E2E tests that start the app. Its report
also covers every dependency that has symbols, so read the SUT's own
`<package>` line.

- `dnx dotnet-coverage --version 18.12.0 --yes -- collect -f cobertura -o TestResults/all.cobertura.xml "dotnet test --no-build"`
  - does: coverage for the whole solution in one file, in VSTest or MTP mode
  - result: exit 0, `Code coverage results: TestResults/all.cobertura.xml.`, 16.6 s
  - checked: 2026-11-26, sample, dotnet-coverage 18.12.0
- `grep -o "<package line-rate=\"[^\"]*\"[^>]*name=\"Tally\"" TestResults/all.cobertura.xml`
  - does: prints the SUT's line rate, for the recon report
  - result: exit 0, `<package line-rate="0.9106382978723404" ... name="Tally"`. The root said `0.1427`.
  - checked: 2026-11-26, sample, dotnet-coverage 18.12.0
- `dnx dotnet-coverage --version 18.12.0 --yes -- collect -f cobertura -o TestResults/e2e.cobertura.xml "dotnet test <test project dir> --no-build --filter FullyQualifiedName~Tally.Tests.E2E"`
  - does: E2E coverage including the child process
  - result: exit 0, `<class line-rate="0.7857142857142857" ... name="Cli"`. coverlet showed 0.
  - checked: 2026-11-26, sample, dotnet-coverage 18.12.0
- `dnx dotnet-coverage --version 18.12.0 --yes -- collect -f cobertura -o TestResults/mtp.cobertura.xml "dotnet test --no-build"`, in MTP mode
  - does: shows the same wrapper works with MTP test apps
  - result: exit 0, `total: 33`, then `<package line-rate="0.9106382978723404" ... name="Tally"`, 7.3 s
  - checked: 2026-11-26, MTP copy, dotnet-coverage 18.12.0
- `dotnet tool install dotnet-coverage --version 18.12.0 --tool-path ../tools && ../tools/dotnet-coverage --version`
  - does: installs the tool outside `sut/` and runs its launcher
  - result: exit 0, `18.12.0+e67518936`. Without `DOTNET_ROOT`, exit 131 with `You must install .NET to run this application`.
  - checked: 2026-11-26, sample, dotnet-coverage 18.12.0

### Microsoft code coverage

- jobs: Coverage
- package: `Microsoft.Testing.Extensions.CodeCoverage`
- version: 18.12.0
- docs: https://learn.microsoft.com/en-us/dotnet/core/testing/microsoft-testing-platform-code-coverage

MTP mode only. The report covers the SUT's assemblies.

- `dotnet test --project <test project> --coverage --coverage-output-format cobertura`
  - does: writes `TestResults/<guid>.cobertura.xml`
  - result: exit 0, `<package line-rate="0.9191489361702128" ... name="Tally"`, 5.7 s with a build. Two runs that followed other coverage runs, with build servers still up, said 0.983 (see Pitfalls).
  - checked: 2026-11-26, MTP copy, Microsoft.Testing.Extensions.CodeCoverage 18.12.0

### FsCheck

- jobs: Property
- package: `FsCheck.Xunit.v3`, or `FsCheck.NUnit`
- version: 3.6.0
- docs: https://fscheck.github.io/FsCheck/RunningTests.html

`[Property(MaxTest = 1000)]` on a method whose arguments FsCheck generates,
such as `NonNegativeInt` and `PositiveInt`. A failure prints the seed and a
`Replay` value. Paste that into `[Property(Replay = "...")]` to rerun the
same case.

- `dotnet test <test project dir> --filter "FullyQualifiedName~CoreProperties"`
  - does: runs the properties against a copy with a planted bug
  - result: exit 1, `Falsifiable, after 190 tests (2 shrinks)` (168 on another run, since the seed is random), then `Replay directly at failing step with (18091118184871478936,14986455810375185565,20).` and `Shrunk: (NonNegativeInt 6, PositiveInt 7)`
  - checked: 2026-11-26, copy with a bug, FsCheck 3.6.0
- `dotnet test <test project dir> --filter "FullyQualifiedName~SharesAddUpToTheTotal"`, with `Replay = "(18091118184871478936,14986455810375185565,20)"` set
  - does: reruns the failing case first
  - result: exit 1, `Falsifiable, after 1 test (2 shrinks)`, same shrunk case
  - checked: 2026-11-26, copy with a bug, FsCheck 3.6.0

### Stryker.NET

- jobs: Mutation
- package: `dotnet-stryker`, a .NET tool run with `dnx` or from a tool manifest
- version: 5.1.0
- docs: https://stryker-mutator.io/docs/stryker-net/getting-started/

Run it from the test project's folder. `--project` names the project to
mutate. `--test-runner mtp` uses MTP. Reports land in
`StrykerOutput/<date>/reports/` under that folder. `--concurrency` defaulted
to 8 on 16 cores, and the sample used 4.

- `dnx dotnet-stryker --version 5.1.0 --yes -- --project Tally.csproj --concurrency 4 --skip-version-check`
  - does: mutates the app and runs the NUnit project against each mutant, on VSTest
  - result: exit 0, `Killed: 15`, `Survived: 3`, 46 NoCoverage, `The final mutation score is 23.44 %`, 24 s
  - checked: 2026-11-26, sample, Stryker.NET 5.1.0, NUnit 5.0.0
- `dnx dotnet-stryker --version 5.1.0 --yes -- --project Tally.csproj --concurrency 4 --skip-version-check`, from the xUnit project's folder
  - does: shows the VSTest runner on an `xunit.v3.mtp-off` project
  - result: varied. Once exit 1 with `No test detected for project` in 11 s. Three times exit 0 after 2 to 3 minutes with `It looks like the test coverage capture failed`, `Killed: 0`, `Survived: 64` and `The final mutation score is 0.00 %`.
  - checked: 2026-11-26, sample, Stryker.NET 5.1.0, xUnit v3 4.0.3
- `dnx dotnet-stryker --version 5.1.0 --yes -- --project Tally.csproj --test-runner mtp --concurrency 4 --skip-version-check`
  - does: the same on MTP with the `xunit.v3` package
  - result: exit 0, `Killed: 50`, `Survived: 7`, `The final mutation score is 78.12 %`, 45.6 s. Two later runs scored 79.69 % in 24 to 28 s.
  - checked: 2026-11-26, MTP copy, Stryker.NET 5.1.0, xUnit v3 4.0.3
- `dotnet new tool-manifest && dotnet tool install dotnet-stryker --version 5.1.0`
  - does: pins Stryker in a tool manifest. Writes `dotnet-tools.json` into the SUT's current folder.
  - result: exit 0, `dotnet tool list` shows `dotnet-stryker` `5.1.0` and the manifest path. SDK 10 put it at the folder root, not in `.config/`.
  - checked: 2026-11-26, copy, SDK 10.0.401

## Pitfalls

**The plain `xunit.v3` package fails `dotnet test` on SDK 10.** In VSTest
mode, the build stopped with `Testing with VSTest target is no longer
supported by Microsoft.Testing.Platform on .NET 10 SDK and later` and exit
1. The other projects still printed `Passed!`, so read the exit code. Use
`xunit.v3.mtp-off` for VSTest, or switch the solution to MTP mode. Either
edits the SUT, so it's Frank's call. Checked 2026-11-26.

**MTP mode is all or nothing.** With the `global.json` runner set, `dotnet
test` exited 1 and named the projects still on VSTest. Each one needs its
framework's runner property and `<OutputType>Exe</OutputType>`. Checked
2026-11-26.

**A VSTest filter that matches nothing passes.** A typo in `--filter`
printed `No test matches the given testcase filter` and exited 0. Check for
a `Passed!` line with a nonzero count. MTP exits 8 instead. Checked
2026-11-26.

**MTP filters belong to each framework.** `--filter-namespace` across a
solution with NUnit and MSTest projects exited 5 with `Unknown option`. Run
one project with `--project`, or use `--filter` with VSTest syntax, which
xUnit 4, NUnit and MSTest all accept. Checked 2026-11-26.

**`coverlet.collector` doesn't work in MTP mode.** `--collect "XPlat Code
Coverage"` exited 5. Use `coverlet.MTP`, Microsoft's extension or
`dotnet-coverage`. Checked 2026-11-26.

**coverlet misses code run in a child process.** The E2E tests start the
app with `dotnet Tally.dll`, and coverlet showed the CLI at 0 while they
passed. `dotnet-coverage collect` follows child processes and showed 79%.
Checked 2026-11-26.

**A report's root line rate can include dependencies.** `dotnet-coverage`
put 0.1427 at the root and 0.9106 on the `Tally` package. `coverlet.MTP`
put 0.0951 at the root and 0.9213 on `Tally`. Read the SUT's own package
lines. Checked 2026-11-26.

**coverlet writes one report per test project.** The solution run gave two
cobertura files at 0.8969 and 0.4978, each under a random GUID folder. One
`dotnet-coverage collect` around `dotnet test` gives one file. Checked
2026-11-26.

**A `global.json` pin rejects a newer feature band.** A pin of `10.0.100`
with no `rollForward` means patch roll forward, which stays inside 10.0.1xx.
SDK 10.0.401 then failed every command with exit 155 and `A compatible .NET
SDK was not found`. Add the devbox SDK from the pinned band
(`dotnet-sdk_10@10.0.103` worked), or change `rollForward` in the SUT,
which is Frank's call. Checked 2026-11-26.

**Two SDK packages don't share one `dotnet`.** With `dotnet-sdk@8.0.425`
beside `dotnet-sdk_10@10.0.401`, `dotnet --list-sdks` showed only 10.0.401.
Use the combined flake in Environment. Checked 2026-11-26.

**Tests for an older target need that runtime.** A net8.0 test project
built on SDK 10 and then failed with `You must install or update .NET to run
this application` and `Framework: 'Microsoft.NETCore.App', version '8.0.0'`.
`DOTNET_ROLL_FORWARD=Major` ran it on .NET 10, and the combined flake ran it
on .NET 8. .NET 8 left support on 2026-11-10, and SDK 10's templates reject
`-f net8.0`. Checked 2026-11-26.

**A tool launcher can't find the runtime without `DOTNET_ROOT`.** A tool
installed with `--tool-path` exited 131 with `You must install .NET to run
this application`, because Nix's SDK lives outside the standard paths. Set
`DOTNET_ROOT` as in Environment, or run tools with `dnx`, which needs
nothing. Checked 2026-11-26.

**An unpinned add picks the newest major.** `dotnet add package
Microsoft.AspNetCore.Mvc.Testing` chose 11.0.0 and failed with `NU1202` on
net10.0. Pin ASP.NET Core and EF Core packages to the target framework's
major. Checked 2026-11-26.

**The SDK's templates lag the frameworks.** `dotnet new xunit` gave xUnit
2.9.3 (v2), `nunit` gave NUnit 4.3.2 with adapter 5.0.0, and `mstest` gave
MSTest 4.0.2. Checked 2026-11-26.

**Stryker's VSTest runner can report 0% on xUnit v3 and exit 0.** On the
`xunit.v3.mtp-off` project, one run stopped with `No test detected` and exit
1. Three later runs found 25 tests, then logged `It looks like the test
coverage capture failed`, marked all 64 mutants Survived, and exited 0. The
NUnit project worked on VSTest, and the xUnit project worked on the MTP
runner. Check that `Killed` is above 0 before trusting a score. Checked
2026-11-26.

**Stryker leaves a VSTest copy in `/tmp`.** Each run left a 32 MB folder
holding `.vstest`. Six runs left six. `check.sh` removes them on exit.
Checked 2026-11-26.

**.NET Framework tests don't run here.** An SDK-style net48 project built,
then `dotnet test` exited 1 with `Could not find 'mono' host`. With devbox's
mono 6.14.1 it failed on a missing `testhost.net48.exe`, which the Linux SDK
doesn't ship. An old-style csproj failed to build with `MSB3644`. Recon
should report these projects as Windows only. A multi-targeted project runs
its modern half with `-f`. Checked 2026-11-26.

**Windows desktop projects build but don't run.** A `net10.0-windows`
WinForms project failed with `NETSDK1100`. `-p:EnableWindowsTargeting=true`
built it, and there's no Windows Desktop runtime to run it. Checked
2026-11-26.

**Build servers left up can skew a later coverage run.** In two full
`check.sh` runs, the MTP section ran after other coverage and Stryker runs
with MSBuild nodes still up. Microsoft's extension then reported 0.983 in
place of 0.919, and `dotnet-coverage` wrote no file at all. With `dotnet
build-server shutdown` first, both matched their solo runs. I suspect the
reused nodes carried state from the earlier wrapped runs, [claude]
unverified. Stop build servers between coverage tools. Checked 2026-11-26.

**Build servers stay up after the build.** Three MSBuild nodes held about
500 MB and the compiler server held 346 MB. `dotnet build-server shutdown`
stopped all four. Checked 2026-11-26.

**Devbox has only release candidates of .NET 11.** .NET 11 went GA on
2026-11-10, and devbox lists `11.0.100-rc.1.26425.128` as the newest. That
SDK built and ran a net11.0 app with an 11.0.0 package. A `global.json` that
pins `11.0.100` won't accept it, [claude] unverified. Checked 2026-11-26.

**Devbox squeezes runs of spaces inside the command.** `echo "[a    b]"`
printed `[a b]`, so a grep pattern with several spaces matched nothing. The
`--list-tests` lines start with four spaces. Write ` *` in patterns instead
of literal runs. Checked 2026-11-26.

**Tool output dirties the tree.** `bin/`, `obj/`, `TestResults/` and
`StrykerOutput/` land in `sut/`. A tool manifest adds `dotnet-tools.json`. Most SUTs
ignore the first three. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store with the SDKs this
profile names. It fills `~/.nuget/packages` with the sample's packages and
the `dnx` tools, and pulls `postgres:15-alpine` and
`testcontainers/ryuk:0.14.0`.
For a known SUT, run its own `dotnet restore` once with the network on.

- `profiles/samples/csharp/check.sh`
  - does: re-runs every record in this profile, from the testFramer root. Needs Docker and network.
  - result: exit 0, `== 0 unexpected`, 5 min 47 s. An earlier run had 1 unexpected, which led to the build-server pitfall.
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 31 ms warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `dotnet restore --source ~/.nuget/packages && dotnet test --no-restore`
  - does: restores from the package cache alone, in a fresh copy, then tests
  - result: exit 0, `Passed:    25` plus 4 and 4, 7.6 s
  - checked: 2026-11-26, copy, SDK 10.0.401
- `p=$(mktemp -d); rc=0; NUGET_PACKAGES=$p dotnet restore --force >/dev/null || rc=$?; du -sh $p; rm -rf $p; exit $rc`
  - does: measures a cold restore into an empty cache
  - result: exit 0, `734M`, 8.1 s
  - checked: 2026-11-26, copy, SDK 10.0.401

## Sources

- dotnet test: https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-test (read 2026-11-26)
- Testing with dotnet test, VSTest and MTP modes: https://learn.microsoft.com/en-us/dotnet/core/testing/unit-testing-with-dotnet-test (read 2026-11-26)
- dotnet test in MTP mode: https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-test-mtp (read 2026-11-26)
- dotnet new sln makes slnx: https://learn.microsoft.com/en-us/dotnet/core/compatibility/sdk/10.0/dotnet-new-sln-slnx-default (read 2026-11-26)
- xUnit v3 and MTP: https://xunit.net/docs/getting-started/v3/microsoft-testing-platform (read 2026-11-26)
- xUnit v3 4.0.0 release notes: https://xunit.net/releases/v3/4.0.0 (read 2026-11-26)
- NUnit and MTP: https://docs.nunit.org/articles/vs-test-adapter/NUnit-And-Microsoft-Test-Platform.html (read 2026-11-26)
- NUnit framework release notes: https://docs.nunit.org/articles/nunit/release-notes/framework.html (read 2026-11-26)
- MSTest running tests: https://learn.microsoft.com/en-us/dotnet/core/testing/unit-testing-mstest-running-tests (read 2026-11-26)
- MSTest.Sdk: https://learn.microsoft.com/en-us/dotnet/core/testing/unit-testing-mstest-sdk (read 2026-11-26)
- ASP.NET Core integration tests: https://learn.microsoft.com/en-us/aspnet/core/test/integration-tests (read 2026-11-26)
- WireMock.Net faults: https://wiremock.org/dotnet/faults/ (read 2026-11-26)
- WireMock.Net stubbing: https://wiremock.org/dotnet/stubbing (read 2026-11-26)
- Testcontainers for .NET, PostgreSQL: https://dotnet.testcontainers.org/modules/postgres/ (read 2026-11-26)
- Testcontainers for .NET releases: https://github.com/testcontainers/testcontainers-dotnet/releases (read 2026-11-26)
- coverlet VSTest integration: https://github.com/coverlet-coverage/coverlet/blob/master/Documentation/VSTestIntegration.md (read 2026-11-26)
- coverlet MTP integration: https://github.com/coverlet-coverage/coverlet/blob/master/Documentation/Coverlet.MTP.Integration.md (read 2026-11-26)
- dotnet-coverage: https://learn.microsoft.com/en-us/dotnet/core/additional-tools/dotnet-coverage (read 2026-11-26)
- MTP code coverage: https://learn.microsoft.com/en-us/dotnet/core/testing/microsoft-testing-platform-code-coverage (read 2026-11-26)
- FsCheck, running tests: https://fscheck.github.io/FsCheck/RunningTests.html (read 2026-11-26)
- FsCheck PropertyAttribute: https://fscheck.github.io/FsCheck/reference/fscheck-xunit-propertyattribute.html (read 2026-11-26)
- Stryker.NET getting started: https://stryker-mutator.io/docs/stryker-net/getting-started/ (read 2026-11-26)
- Stryker.NET configuration: https://stryker-mutator.io/docs/stryker-net/configuration/ (read 2026-11-26)
- Stryker.NET releases: https://github.com/stryker-mutator/stryker-net/releases (read 2026-11-26)
- global.json: https://learn.microsoft.com/en-us/dotnet/core/tools/global-json (read 2026-11-26)
- .NET version selection and roll forward: https://learn.microsoft.com/en-us/dotnet/core/versions/selection (read 2026-11-26)
- .NET support policy: https://dotnet.microsoft.com/en-us/platform/support/policy/dotnet-core (read 2026-11-26)
- NETSDK1100: https://learn.microsoft.com/en-us/dotnet/core/tools/sdk-errors/netsdk1100 (read 2026-11-26)
- .NET Framework reference assemblies: https://learn.microsoft.com/en-us/dotnet/framework/migration-guide/reference-assemblies (read 2026-11-26)
- Check a project's format: https://learn.microsoft.com/en-us/nuget/resources/check-project-format (read 2026-11-26)
- dotnet build-server: https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-build-server (read 2026-11-26)
- .NET environment variables: https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-environment-variables (read 2026-11-26)
- NuGet global packages folder: https://learn.microsoft.com/en-us/nuget/consume-packages/managing-the-global-packages-and-cache-folders (read 2026-11-26)
- dotnet restore: https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-restore (read 2026-11-26)
- nixpkgs dotnet: https://nixos.org/manual/nixpkgs/stable/#dotnet (link checked 2026-11-26)
