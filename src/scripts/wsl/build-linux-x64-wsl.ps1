$ErrorActionPreference = 'Stop'
$WSL_DISTRO = "Ubuntu-22.04"
$BuildFolderFromLinux = "/build-net"

# --------------------------------

# Check if the required WSL distro is available.
wsl -d $WSL_DISTRO echo "ok" 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "`n$([char]0x1b)[91mError: $WSL_DISTRO is not installed.$([char]0x1b)[0m`n" -ForegroundColor Red
	Write-Host "Please install it first by running the setup script (build-linux-x64-wsl-setup.cmd).`n"
	exit 1
}

$scriptDir = $PSScriptRoot
$sourcePath = (Resolve-Path "$scriptDir\..\..").Path
$ProjectName = Split-Path -Leaf $sourcePath

# Stage each build separately so old sources, SDK settings, or outputs cannot leak in.
$buildDir = wsl -d $WSL_DISTRO -- mktemp -d "$BuildFolderFromLinux/xObsBeam.XXXXXXXX"
if ($LASTEXITCODE -ne 0) {
	throw "Could not create the WSL build directory. Run build-linux-x64-wsl-setup.cmd first."
}
$windowsBuildDir = "\\wsl.localhost\$WSL_DISTRO" + $buildDir.Replace('/', '\')

try {
	Copy-Item -Path "$sourcePath\*.cs", "$sourcePath\xObsBeam.csproj", "$sourcePath\global.json" -Destination $windowsBuildDir
	Copy-Item -LiteralPath "$sourcePath\ClangSharpAttributes" -Destination $windowsBuildDir -Recurse
	# Stage the temporary package feed at the same relative path as on Windows.
	$localFeed = Join-Path $sourcePath "artifacts\nuget"
	if (-not (Test-Path -LiteralPath $localFeed -PathType Container)) {
		throw "The local NetObsBindings feed is missing. Follow the Building instructions in the repository README."
	}
	Copy-Item -LiteralPath "$sourcePath\NuGet.Config" -Destination $windowsBuildDir
	$stagedArtifacts = Join-Path $windowsBuildDir "artifacts"
	New-Item -ItemType Directory -Path $stagedArtifacts | Out-Null
	Copy-Item -LiteralPath $localFeed -Destination $stagedArtifacts -Recurse

	# dotnet resolves global.json from its working directory, not the project argument.
	wsl -d $WSL_DISTRO --cd $buildDir -- dotnet publish -c Release -o publish -r linux-x64 /p:NativeLib=Shared /p:SelfContained=true /p:CopyNativeCodecs=false
	if ($LASTEXITCODE -ne 0) {
		throw "WSL publish failed with exit code $LASTEXITCODE."
	}

	$publishDir = Join-Path $sourcePath "publish\linux-x64"
	New-Item -ItemType Directory -Force -Path $publishDir | Out-Null
	Copy-Item -Path "$windowsBuildDir\publish\*" -Destination $publishDir -Force
} finally {
	wsl -d $WSL_DISTRO -- rm -rf -- $buildDir
}

# The relocated WSL build has no lib/ tree. Copy the shared inventory on Windows.
& "$scriptDir\..\native-codecs.ps1" -RuntimeIdentifier linux-x64 -DestinationPath $publishDir

# Create release structure.
$releaseBase = Join-Path $scriptDir "..\..\release\linux-x64-glibc-2.35\.config\obs-studio\plugins\$ProjectName"
$releaseBinDir = Join-Path $releaseBase "bin\64bit"
$releaseLocaleDir = Join-Path $releaseBase "data\locale"
New-Item -ItemType Directory -Force -Path $releaseBinDir | Out-Null
New-Item -ItemType Directory -Force -Path $releaseLocaleDir | Out-Null

Remove-Item -Path "$releaseBinDir\*" -Force -Recurse -ErrorAction SilentlyContinue
Remove-Item -Path "$releaseLocaleDir\*" -Force -Recurse -ErrorAction SilentlyContinue

Copy-Item -Path "$publishDir\*" -Destination $releaseBinDir -Force
$localeSource = Join-Path $scriptDir "..\..\locale"
Copy-Item -Path "$localeSource\*" -Destination $releaseLocaleDir -Force
