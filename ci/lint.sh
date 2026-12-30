#!/bin/sh
# The `lint` check: ShellCheck over the Bash scripts (dotnet-tools, setup/install.sh and ci/'s own) and PSScriptAnalyzer
# over the PowerShell ones (commands/, setup/, tests/run.ps1, ci/), with the rules PSScriptAnalyzerSettings.psd1 sets
# (ci/psscriptanalyzer.ps1 runs it). dotnet-tools.cmd is not checked: no linter for batch files runs on Linux; nor
# are the templates, which are data the init commands copy.
#
# Both tools are pinned: each release file is fetched from GitHub, checked against its pinned sha256 and used from
# a temporary directory, so nothing is installed into the image. Renovate follows the versions (the comments above
# them), not the checksums: when it moves one, copy the new file's sha256 from its release page into this file.
#
# yggdrasil.yml runs it in the pinned .NET SDK image (Ubuntu, with curl and PowerShell 7) from the repository's
# root; by hand, from that root:
#   docker run --rm -v "$PWD:/src" -w /src <image> sh ci/lint.sh
set -eu

# The repository's root, wherever this is run from.
cd "$(dirname "$0")/.."

# renovate: datasource=github-releases depName=koalaman/shellcheck
SHELLCHECK_VERSION=v0.12.0
SHELLCHECK_SHA256_X86_64=11b3672390576d2dc9d7172d52d51a90f917100b07e0f840a1a96bcc6bc9294e
SHELLCHECK_SHA256_AARCH64=67c620344c90f87fe229844d537bc45499c9e6bb93efeb136d0ccf05b6f51aed
# renovate: datasource=github-releases depName=PowerShell/PSScriptAnalyzer
PSSCRIPTANALYZER_VERSION=1.25.0
PSSCRIPTANALYZER_SHA256=14e634c828eb98efb9f40b2918ba90f139ed5eccdf663a2a747736d996995d60

tools=$(mktemp -d)
trap 'rm -rf "$tools"' EXIT

# fetch <url> <sha256> <file>: downloads the url to the file and checks it, or fails naming it.
fetch() {
  curl --fail --silent --show-error --location --retry 3 -o "$3" "$1"
  if ! echo "$2  $3" | sha256sum --check --strict --status; then
    echo "ci/lint.sh: $1 does not match its pinned checksum" >&2
    exit 1
  fi
}

case $(uname -m) in
  x86_64) arch=x86_64 sha256=$SHELLCHECK_SHA256_X86_64 ;;
  aarch64 | arm64) arch=aarch64 sha256=$SHELLCHECK_SHA256_AARCH64 ;;
  *) echo "ci/lint.sh: no pinned ShellCheck for $(uname -m)" >&2; exit 1 ;;
esac
fetch "https://github.com/koalaman/shellcheck/releases/download/$SHELLCHECK_VERSION/shellcheck-$SHELLCHECK_VERSION.linux.$arch.tar.gz" \
  "$sha256" "$tools/shellcheck.tar.gz"
tar -xzf "$tools/shellcheck.tar.gz" -C "$tools" --no-same-owner
shellcheck="$tools/shellcheck-$SHELLCHECK_VERSION/shellcheck"
"$shellcheck" --version
# Both tools run, whatever the first finds; the check fails if either does.
status=0
"$shellcheck" dotnet-tools setup/install.sh ci/*.sh || status=1

fetch "https://github.com/PowerShell/PSScriptAnalyzer/releases/download/$PSSCRIPTANALYZER_VERSION/PSScriptAnalyzer.$PSSCRIPTANALYZER_VERSION.nupkg" \
  "$PSSCRIPTANALYZER_SHA256" "$tools/PSScriptAnalyzer.nupkg"
pwsh -NoProfile -NonInteractive -File ci/psscriptanalyzer.ps1 -Package "$tools/PSScriptAnalyzer.nupkg" \
  commands setup tests/run.ps1 ci || status=1
exit $status
