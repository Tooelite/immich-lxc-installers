#!/usr/bin/env bash
# Rebuild with the official Linux .NET SDK 10.0.100. Only the DLL runs in the LXC.
set -euo pipefail
cd "$(dirname "$0")"
root=$(dirname "$(readlink -f "$(command -v dotnet)")")
refs=("$root"/packs/{Microsoft.NETCore.App,Microsoft.AspNetCore.App}.Ref/10.0.0/ref/net10.0/*.dll)
dotnet "$root/sdk/10.0.100/Roslyn/bincore/csc.dll" -nologo -warnaserror -nullable:enable \
  -deterministic -optimize+ -target:exe -out:ReverseGeoAuth.dll "${refs[@]/#/-r:}" ReverseGeoAuth.cs
sha256sum ReverseGeoAuth.dll
