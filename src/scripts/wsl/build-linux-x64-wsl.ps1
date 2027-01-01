$ErrorActionPreference = 'Stop'
$WSL_DISTRO = "Ubuntu-22.04"
$BuildFolderFromLinux = "/build-net"

# Check if the required WSL distro is available.
wsl -d $WSL_DISTRO echo "ok" 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: $WSL_DISTRO is not installed." -ForegroundColor Red
	Write-Host "Please install it first by running the setup script (build-linux-x64-wsl-setup.cmd).`n"
	exit 1
}

Write-Host "Building with $WSL_DISTRO..." -ForegroundColor Cyan
$scriptDir = $PSScriptRoot
$sourcePath = (Resolve-Path "$scriptDir\..\..").Path
# OBS expects the plugin folder to match the module, not the "src" or checkout folder.
$projects = @(Get-ChildItem -LiteralPath $sourcePath -Filter '*.csproj' -File)
if ($projects.Count -ne 1) { throw "Expected one plugin project in $sourcePath." }
$projectFile = $projects[0]
$projectName = $projectFile.BaseName

if (-not (Test-Path -LiteralPath "$sourcePath\locale\en-US.ini" -PathType Leaf)) {
	throw "Missing default locale in $sourcePath\locale."
}

# Stage each build separately so old sources, SDK settings, or outputs cannot leak in.
$buildDir = wsl -d $WSL_DISTRO -- mktemp -d "$BuildFolderFromLinux/$projectName.XXXXXXXX"
$expectedPrefix = [regex]::Escape("$BuildFolderFromLinux/$projectName.")
if ($LASTEXITCODE -ne 0 -or $buildDir -notmatch "^${expectedPrefix}[A-Za-z0-9]{8}$") {
	throw "Could not create the WSL build directory. Run build-linux-x64-wsl-setup.cmd first."
}
$windowsBuildDir = "\\wsl.localhost\$WSL_DISTRO" + $buildDir.Replace('/', '\')

try {
	Copy-Item -Path "$sourcePath\*.cs", $projectFile.FullName, "$sourcePath\global.json" -Destination $windowsBuildDir
	Copy-Item -LiteralPath "$sourcePath\ClangSharpAttributes" -Destination $windowsBuildDir -Recurse

	# dotnet resolves global.json from its working directory, not the project argument.
	wsl -d $WSL_DISTRO --cd $buildDir -- dotnet publish -c Release -o publish -r linux-x64 /p:NativeLib=Shared /p:SelfContained=true /p:CopyNativeCodecs=false
	if ($LASTEXITCODE -ne 0) {
		throw "WSL publish failed with exit code $LASTEXITCODE."
	}

	# Check the fresh output, not a possibly stale module from a previous SDK.
	if (-not (Test-Path -LiteralPath "$windowsBuildDir\publish\$projectName.so" -PathType Leaf)) {
		throw "WSL publish did not produce $projectName.so. Check UseNativeLibPrefix in $($projectFile.Name)."
	}
	& "$scriptDir\..\native-codecs.ps1" -RuntimeIdentifier linux-x64 -Action Validate

	$publishDir = Join-Path $sourcePath "publish\linux-x64"
	New-Item -ItemType Directory -Force -Path $publishDir | Out-Null
	Get-ChildItem -LiteralPath $publishDir -Force | Remove-Item -Force -Recurse
	Copy-Item -Path "$windowsBuildDir\publish\*" -Destination $publishDir -Force
} finally {
	wsl -d $WSL_DISTRO -- rm -rf -- $buildDir
}

# The relocated WSL build has no lib/ tree. Copy the shared inventory on Windows.
& "$scriptDir\..\native-codecs.ps1" -RuntimeIdentifier linux-x64 -DestinationPath $publishDir

# Create release structure.
$pluginsDir = Join-Path $sourcePath "release\linux-x64-glibc-2.35\.config\obs-studio\plugins"
$releaseBase = Join-Path $pluginsDir $projectName
$releaseBinDir = Join-Path $releaseBase "bin\64bit"
$releaseLocaleDir = Join-Path $releaseBase "data\locale"
# Rebuild the entire plugin staging tree, including any obsolete root-level .so files.
# Never clear the parent directory: it may also contain other plugins.
if (Test-Path -LiteralPath $releaseBase) {
	Get-ChildItem -LiteralPath $releaseBase -Force | Remove-Item -Force -Recurse
}
New-Item -ItemType Directory -Force -Path $releaseBinDir | Out-Null
New-Item -ItemType Directory -Force -Path $releaseLocaleDir | Out-Null

Copy-Item -Path "$publishDir\*" -Destination $releaseBinDir -Force
$localeSource = Join-Path $sourcePath "locale"
Copy-Item -Path "$localeSource\*.ini" -Destination $releaseLocaleDir -Force

# Earlier builds staged Beam under plugins\src. Don't ship a second copy on rebuild.
$misnamedPlugin = Join-Path $pluginsDir 'src'
if (Test-Path -LiteralPath "$misnamedPlugin\bin\64bit\$projectName.so" -PathType Leaf) {
	Remove-Item -LiteralPath $misnamedPlugin -Recurse -Force
}

Write-Host "Linux release ready: $releaseBase" -ForegroundColor Green
