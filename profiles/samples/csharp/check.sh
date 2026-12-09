#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/csharp.md and print one result line
# for each, to refresh the profile's command records. The sample's tests run
# in VSTest mode. Checks that break the build, switch the SDK or switch to
# Microsoft.Testing.Platform run on copies in a temp directory that is
# removed on exit. Needs Docker for the Testcontainers test and network for
# NuGet. Takes about 8 minutes warm.
# usage: profiles/samples/csharp/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
unexpected=0

# Stop the MSBuild and compiler servers, remove the copies, and remove the
# VSTest copies Stryker unpacks into /tmp and leaves behind.
cleanup() {
  (cd "$here" && devbox run -- 'dotnet build-server shutdown' >/dev/null 2>&1)
  rm -rf "$scratch"
  local d
  while IFS= read -r d; do
    [[ $(ls -A "$(dirname "$d")") == .vstest ]] && rm -rf "$(dirname "$d")"
  done < <(find /tmp -maxdepth 2 -name .vstest -user "$(id -u)" 2>/dev/null)
}
trap cleanup EXIT

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter is skipped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | grep -v -e '^Info:' -e '^[[:space:]]*$' \
    -e '^Error: error running script' | grep -E -- "$pattern" | tail -n 1 | cut -c 1-160)
  if [[ $rc != "$want" ]]; then
    flag="  UNEXPECTED, wanted exit $want"
    unexpected=$((unexpected + 1))
  fi
  printf '%s\n  exit %s, %s ms: %s%s\n' "$cmd" "$rc" "$ms" "${line:-(no output)}" "$flag"
}

# in_sut <dir> <wanted exit> <command> [pattern]
# Runs a command from <dir>/sut inside <dir>'s devbox, as the profile says to.
in_sut() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && devbox run -- "cd sut && $cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# at_root <dir> <wanted exit> <command> [pattern]
# Runs a command in <dir> outside devbox. Used for devbox's own commands.
at_root() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && bash -c "$cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# copy_sample <name>: print the path of a fresh copy with no build output.
copy_sample() {
  local dest=$scratch/$1
  mkdir -p "$dest"
  cp -r "$here/devbox.json" "$here/devbox.lock" "$here/dotnet-combined" "$dest/"
  tar -C "$here" -cf - --exclude=bin --exclude=obj --exclude=TestResults \
    --exclude=StrykerOutput sut | tar -C "$dest" -xf -
  printf '%s\n' "$dest"
}

# empty_sut <name>: print the path of a copy whose sut/ is empty.
empty_sut() {
  local dest=$scratch/$1
  mkdir -p "$dest/sut"
  cp -r "$here/devbox.json" "$here/devbox.lock" "$here/dotnet-combined" "$dest/"
  printf '%s\n' "$dest"
}

# VSTest's summary line, one per test project.
vs_ok='(Passed|Failed)! +- Failed: +[0-9]+, Passed: +[0-9]+'
# The SUT's own package in a cobertura file from dotnet-coverage or Microsoft's extension.
tally_rate='grep -o "<package line-rate=\"[^\"]*\"[^>]*name=\"Tally\""'
running_containers() { docker ps -q --filter ancestor=postgres:15-alpine | wc -l; }
T=tests/Tally.Tests
stryker='dnx dotnet-stryker --version 5.1.0 --yes --'

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'pwd'
in_sut "$here" 0 'dotnet --version && dotnet --list-sdks'
in_sut "$here" 0 'dotnet --list-runtimes' 'NETCore'
at_root "$here" 0 'devbox run --pure -- "cd sut && dotnet --version"'
in_sut "$here" 0 'echo "[a    b]"'
in_sut "$here" 0 'rm -rf ../tools && dotnet tool install dotnet-coverage --version 18.12.0 --tool-path ../tools' 'installed'
in_sut "$here" 0 '../tools/dotnet-coverage --version'
r=$(empty_sut noroot)
# Drop DOTNET_ROOT from the copy's env. This uses jq because the VM has no
# python3.
jq 'del(.env.DOTNET_ROOT)' "$r/devbox.json" >"$r/devbox.json.new" && mv "$r/devbox.json.new" "$r/devbox.json"
in_sut "$r" 0 'dotnet tool install dotnet-coverage --version 18.12.0 --tool-path ../tools' 'installed'
in_sut "$r" 131 '../tools/dotnet-coverage --version' 'You must install|Download the'

echo "== SDK pins in global.json, each on an empty copy"
g=$(empty_sut gj8)
echo '{ "sdk": { "version": "8.0.100" } }' >"$g/sut/global.json"
in_sut "$g" 155 'dotnet --version' 'compatible .NET SDK'
echo '{ "sdk": { "version": "10.0.100" } }' >"$g/sut/global.json"
in_sut "$g" 155 'dotnet --version' 'compatible .NET SDK'
echo '{ "sdk": { "version": "10.0.100", "rollForward": "latestFeature" } }' >"$g/sut/global.json"
in_sut "$g" 0 'dotnet --version'
echo '{ "sdk": { "version": "10.0.100" } }' >"$g/sut/global.json"
at_root "$g" 0 'devbox rm dotnet-sdk_10@10.0.401 && devbox add dotnet-sdk_10@10.0.103'
in_sut "$g" 0 'dotnet --version'

echo "== two SDKs: two packages, then the combined flake"
two=$(empty_sut twosdk)
at_root "$two" 0 'devbox add dotnet-sdk@8.0.425'
in_sut "$two" 0 'dotnet --list-sdks'
both=$(empty_sut combined)
at_root "$both" 0 'devbox rm dotnet-sdk_10@10.0.401 && devbox add path:./dotnet-combined'
in_sut "$both" 0 'dotnet --list-sdks | tr "\n" " "'

echo "== a net8.0 test project with only the .NET 10 runtime"
n8=$(empty_sut net8)
in_sut "$n8" 0 'dotnet new nunit -n Old -o . >/dev/null && sed -i "s|net10.0|net8.0|" Old.csproj && dotnet msbuild Old.csproj -getProperty:TargetFramework'
in_sut "$n8" 1 'dotnet test' 'must install|Framework:'
in_sut "$n8" 0 'DOTNET_ROLL_FORWARD=Major dotnet test' "$vs_ok"
cp "$n8/sut/Old.csproj" "$n8/sut/UnitTest1.cs" "$both/sut/"
in_sut "$both" 0 'dotnet test' "$vs_ok"

echo "== Windows-only projects, on an empty copy"
w=$(empty_sut windows)
mkdir -p "$w/sut/fw48" "$w/sut/winforms" "$w/sut/legacy"
in_sut "$w" 0 'cd fw48 && dotnet new nunit -n Fw -o . >/dev/null && sed -i -e "s|<TargetFramework>net10.0</TargetFramework>|<TargetFramework>net48</TargetFramework>|" -e "s|<ImplicitUsings>enable|<ImplicitUsings>disable|" Fw.csproj && sed -i "1i using NUnit.Framework;" UnitTest1.cs && dotnet build' 'Build succeeded|error'
in_sut "$w" 1 'cd fw48 && dotnet test' "mono"
sed -i 's|<TargetFramework>net48</TargetFramework>|<TargetFrameworks>net48;net10.0</TargetFrameworks>|' "$w/sut/fw48/Fw.csproj"
in_sut "$w" 1 'cd fw48 && dotnet test' "mono|$vs_ok"
in_sut "$w" 0 'cd fw48 && dotnet test -f net10.0' "$vs_ok"
cat >"$w/sut/winforms/Win.csproj" <<'XML'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net10.0-windows</TargetFramework>
    <UseWindowsForms>true</UseWindowsForms>
  </PropertyGroup>
</Project>
XML
printf 'class P { static void Main() {} }\n' >"$w/sut/winforms/P.cs"
in_sut "$w" 1 'cd winforms && dotnet build' 'NETSDK1100'
in_sut "$w" 0 'cd winforms && dotnet build -p:EnableWindowsTargeting=true' 'Build succeeded'
cat >"$w/sut/legacy/Legacy.csproj" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="15.0" DefaultTargets="Build" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <OutputType>Library</OutputType>
    <AssemblyName>Legacy</AssemblyName>
    <TargetFrameworkVersion>v4.7.2</TargetFrameworkVersion>
  </PropertyGroup>
  <ItemGroup>
    <Reference Include="System" />
    <Compile Include="Class1.cs" />
  </ItemGroup>
  <Import Project="$(MSBuildToolsPath)\Microsoft.CSharp.targets" />
</Project>
XML
printf 'namespace Legacy { public class Class1 {} }\n' >"$w/sut/legacy/Class1.cs"
in_sut "$w" 1 'cd legacy && dotnet build' 'MSB3644'
in_sut "$w" 0 'grep -rhoE "<TargetFrameworks?>[^<]*|<TargetFrameworkVersion>[^<]*" --include=*.csproj --include=*.props . | sort | uniq -c' 'TargetFramework'
in_sut "$w" 0 'grep -rL "Sdk=" --include=*.csproj .' 'csproj'

echo "== .NET 11: devbox has release candidates only"
e=$(empty_sut net11)
at_root "$e" 0 'devbox rm dotnet-sdk_10@10.0.401 && devbox add dotnet-sdk_11@11.0.100-rc.1.26425.128'
in_sut "$e" 0 'dotnet new web -n App -o . >/dev/null && dotnet add package Microsoft.AspNetCore.Mvc.Testing --version 11.0.0 >/dev/null && dotnet build' 'Build succeeded|error'
in_sut "$e" 0 'timeout 4 dotnet bin/Debug/net11.0/App.dll --urls http://127.0.0.1:5099 || true' 'listening|must install'

echo "== dotnet CLI on the sample"
s=$(empty_sut newsln)
in_sut "$s" 0 'dotnet new sln -n Tally >/dev/null && ls' 'Tally'
in_sut "$s" 0 'dotnet new xunit -n X -o x >/dev/null && grep -o "Include=\"xunit[^\"]*\" Version=\"[^\"]*\"" x/X.csproj | head -1'
in_sut "$here" 0 'dotnet sln list' 'csproj'
in_sut "$here" 0 'dotnet restore' 'Restored|up-to-date'
in_sut "$here" 0 'dotnet build' 'Build succeeded|error'
in_sut "$here" 0 'dotnet test' "$vs_ok"
in_sut "$here" 0 "dotnet test --no-build $T" "$vs_ok"
in_sut "$here" 0 "dotnet test --no-build --list-tests $T | grep -c \"^ *Tally[.]\""
in_sut "$here" 0 'rm -rf TestResults/trx && dotnet test --no-build --logger trx --results-directory TestResults/trx && grep -ho "<Counters total=\"[0-9]*\" executed=\"[0-9]*\" passed=\"[0-9]*\" failed=\"[0-9]*\"" TestResults/trx/*.trx' 'Counters'
in_sut "$here" 0 "dotnet msbuild $T/Tally.Tests.csproj -getProperty:TargetFramework -getProperty:OutputType -getProperty:IsTestProject | tr -d \" \n\"" 'Properties'
a=$(copy_sample mvctesting)
in_sut "$a" 1 "dotnet add $T/Tally.Tests.csproj package Microsoft.AspNetCore.Mvc.Testing" 'NU1202'
in_sut "$a" 0 "dotnet add $T/Tally.Tests.csproj package Microsoft.AspNetCore.Mvc.Testing --version 10.0.15" 'updated|added'
c=$(empty_sut cpm)
in_sut "$c" 0 'dotnet new classlib -n Lib -o . >/dev/null && dotnet new packagesprops >/dev/null && dotnet add package Humanizer.Core --version 2.14.1 >/dev/null && grep -h Humanizer Lib.csproj Directory.Packages.props | tr -s " " | tr "\n" " "'

echo "== xUnit, NUnit and MSTest on the sample"
for layer in Unit Component Api E2E; do
  in_sut "$here" 0 "dotnet test $T --no-build --filter \"FullyQualifiedName~Tally.Tests.$layer\"" "$vs_ok"
done
in_sut "$here" 0 'dotnet test --no-build --filter "FullyQualifiedName~Tally.Tests.Unit"' "No test matches|$vs_ok"
in_sut "$here" 0 'dotnet test --no-build --filter "FullyQualifiedName~Tally.Tests.Unitt"' 'No test matches'
in_sut "$here" 0 "dotnet run --project $T --no-build -- -namespace Tally.Tests.Unit -noColor" 'Total:'
in_sut "$here" 0 'dotnet test tests/Tally.NUnitTests --no-build' "$vs_ok"
in_sut "$here" 0 'dotnet test tests/Tally.MSTests --no-build' "$vs_ok"
in_sut "$here" 0 "dotnet test $T --no-build --filter \"FullyQualifiedName~LedgerContainerTests\"" "$vs_ok"
echo "postgres containers left running: $(running_containers)"
in_sut "$here" 0 "dotnet test $T --no-build --filter \"FullyQualifiedName~RateClientTests\"" "$vs_ok"
x=$(copy_sample xunitplain)
in_sut "$x" 1 "dotnet remove $T/Tally.Tests.csproj package xunit.v3.mtp-off >/dev/null && dotnet add $T/Tally.Tests.csproj package xunit.v3 --version 4.0.3 >/dev/null && dotnet test $T" 'no longer supported'

echo "== FsCheck: a failing property and its replay, on a copy with a bug"
f=$(copy_sample fscheck)
sed -i 's|i < extra ? baseShare + 1|i < extra \&\& i < 5 ? baseShare + 1|' "$f/sut/src/Tally/Core.cs"
in_sut "$f" 1 "dotnet test $T --filter \"FullyQualifiedName~CoreProperties\"" 'Falsifiable'
in_sut "$f" 1 "dotnet test $T --no-build --filter \"FullyQualifiedName~CoreProperties\"" 'Replay directly'
sed -i '0,/\[Property(MaxTest = 1000)\]/s//[Property(Replay = "(18091118184871478936,14986455810375185565,20)")]/' \
  "$f/sut/tests/Tally.Tests/Unit/CoreProperties.cs"
in_sut "$f" 1 "dotnet test $T --filter \"FullyQualifiedName~SharesAddUpToTheTotal\"" 'Falsifiable'

echo "== coverage on the sample"
in_sut "$here" 0 'rm -rf TestResults/cov && dotnet test --no-build --collect:"XPlat Code Coverage" --results-directory TestResults/cov' 'cobertura|Attachments'
in_sut "$here" 0 'grep -oh "<coverage line-rate=\"[^\"]*\"" TestResults/cov/*/coverage.cobertura.xml | tr "\n" " "'
in_sut "$here" 0 "rm -rf TestResults/e2e && dotnet test $T --no-build --filter \"FullyQualifiedName~Tally.Tests.E2E\" --collect:\"XPlat Code Coverage\" --results-directory TestResults/e2e && grep -o \"<class name=.Cli.[^>]*line-rate=.[^ ]*\" TestResults/e2e/*/coverage.cobertura.xml" 'class'
in_sut "$here" 0 "dnx dotnet-coverage --version 18.12.0 --yes -- collect -f cobertura -o TestResults/all.cobertura.xml \"dotnet test --no-build\" && $tally_rate TestResults/all.cobertura.xml" 'package'
in_sut "$here" 0 "dnx dotnet-coverage --version 18.12.0 --yes -- collect -f cobertura -o TestResults/e2e.cobertura.xml \"dotnet test $T --no-build --filter FullyQualifiedName~Tally.Tests.E2E\" && grep -o \"<class line-rate=.[^ ]*[^>]*name=.Cli.\" TestResults/e2e.cobertura.xml" 'class'
in_sut "$here" 0 'grep -o "<coverage line-rate=\"[^\"]*\"" TestResults/all.cobertura.xml'

echo "== Stryker.NET on the sample, VSTest runner"
in_sut "$here" 0 "cd tests/Tally.NUnitTests && $stryker --project Tally.csproj --concurrency 4 --skip-version-check" 'final mutation score'
# This run varied: "No test detected" with exit 1, or a 0% score with exit 0.
# "|| true" keeps either from counting as unexpected. Read the printed line.
in_sut "$here" 0 "cd $T && $stryker --project Tally.csproj --concurrency 4 --skip-version-check || true" 'No test detected|coverage capture failed|final mutation score'
l=$(copy_sample toolmanifest)
in_sut "$l" 0 'dotnet new tool-manifest >/dev/null && dotnet tool install dotnet-stryker --version 5.1.0 >/dev/null && ls dotnet-tools.json && dotnet tool list' 'dotnet-stryker'

echo "== Microsoft.Testing.Platform mode, on a copy"
# Coverage numbers below shifted with build-server state left by the runs
# above, so start this section with none running.
(cd "$here" && devbox run -- 'dotnet build-server shutdown' >/dev/null 2>&1)
m=$(copy_sample mtp)
printf '{\n  "test": {\n    "runner": "Microsoft.Testing.Platform"\n  }\n}\n' >"$m/sut/global.json"
in_sut "$m" 1 'dotnet test' 'must use that test runner|VSTest test runner'
sed -i 's|"xunit.v3.mtp-off"|"xunit.v3"|' "$m/sut/$T/Tally.Tests.csproj"
sed -i 's|<IsPackable>false</IsPackable>|<IsPackable>false</IsPackable>\n    <OutputType>Exe</OutputType>\n    <EnableNUnitRunner>true</EnableNUnitRunner>|' \
  "$m/sut/tests/Tally.NUnitTests/Tally.NUnitTests.csproj"
sed -i 's|<Nullable>enable</Nullable>|<Nullable>enable</Nullable>\n    <OutputType>Exe</OutputType>\n    <EnableMSTestRunner>true</EnableMSTestRunner>|' \
  "$m/sut/tests/Tally.MSTests/Tally.MSTests.csproj"
in_sut "$m" 0 'dotnet test' 'total:'
in_sut "$m" 0 "dotnet test --project $T/Tally.Tests.csproj --no-build --filter-namespace Tally.Tests.Unit" 'total:'
in_sut "$m" 0 "dotnet test --project $T/Tally.Tests.csproj --no-build --filter \"FullyQualifiedName~Tally.Tests.Unit\"" 'total:'
in_sut "$m" 5 'dotnet test --no-build --filter-namespace Tally.Tests.Unit' 'Unknown option|exit code'
in_sut "$m" 8 "dotnet test --project $T/Tally.Tests.csproj --no-build --filter-namespace Tally.Tests.Unitt" 'exit code'
in_sut "$m" 5 'dotnet test --no-build --collect "XPlat Code Coverage"' 'exit code'
in_sut "$m" 0 "dotnet add $T/Tally.Tests.csproj package Microsoft.Testing.Extensions.CodeCoverage --version 18.12.0 >/dev/null && dotnet add $T/Tally.Tests.csproj package coverlet.MTP --version 10.1.1" 'added|updated'
in_sut "$m" 0 "rm -rf TestResults && dotnet test --project $T/Tally.Tests.csproj --coverage --coverage-output-format cobertura && $tally_rate TestResults/*-*.cobertura.xml" 'package'
in_sut "$m" 0 "dotnet test --project $T/Tally.Tests.csproj --no-build --coverlet --coverlet-output-format cobertura && grep -ho \"<package name=.Tally. line-rate=.[^ ]*\" TestResults/coverage.cobertura.*.xml" 'package'
in_sut "$m" 0 "dnx dotnet-coverage --version 18.12.0 --yes -- collect -f cobertura -o TestResults/mtp.cobertura.xml \"dotnet test --no-build\" && $tally_rate TestResults/mtp.cobertura.xml" 'package'
in_sut "$m" 0 "cd $T && $stryker --project Tally.csproj --test-runner mtp --concurrency 4 --skip-version-check" 'final mutation score'
echo "postgres containers left running: $(running_containers)"

echo "== offline restore and cold restore, on a fresh copy"
o=$(copy_sample offline)
in_sut "$o" 0 'dotnet restore --source ~/.nuget/packages && dotnet test --no-restore' "$vs_ok"
in_sut "$o" 0 'p=$(mktemp -d); rc=0; NUGET_PACKAGES=$p dotnet restore --force >/dev/null || rc=$?; du -sh $p; rm -rf $p; exit $rc'

echo "== $unexpected unexpected"
((unexpected == 0))
