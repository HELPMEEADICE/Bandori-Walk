param(
    [string]$Godot = $(if ($env:GODOT_EXE) { $env:GODOT_EXE } else { 'godot' }),
    [int]$Jobs = 16,
    [switch]$Offline,
    [switch]$TemplatesOnly,
    [switch]$AssetsOnly
)
$ErrorActionPreference='Stop'
Set-Location (Resolve-Path "$PSScriptRoot/../..")
$w="$PWD\.work\web012"
$ref='f14aeaade8be75c72fde6cce49abb9dc51e9ed5f'
$sdkRef='edd18ad591c79d6dd4ab74a718caca49d21d8fa2'
New-Item -ItemType Directory -Force $w,"$PWD\.work\tmp","$w\local","$w\appdata","$PWD\dist\web" | Out-Null
foreach ($dir in '.work','dist') {
    if (!(Test-Path "$dir/.gdignore")) {New-Item -Type File "$dir/.gdignore" | Out-Null}
}
$env:HOME=$w
$env:TEMP=$env:TMP="$PWD\.work\tmp"
$env:PYTHONDONTWRITEBYTECODE=1
$env:PYTHONPATH="$w\py"
$env:PYTHONUTF8=1
$env:PIP_CACHE_DIR="$w\pip"
$env:APPDATA="$w\appdata"
$env:LOCALAPPDATA="$w\local"
$env:EM_CONFIG="$w\emsdk\.emscripten"
$env:EM_CACHE="$w\emsdk\upstream\emscripten\cache"
$env:EMSDK_PYTHON=(Get-Command python).Source
function Assert-WebStep([string]$step) {
    if ($LASTEXITCODE -ne 0) {throw "$step failed with $LASTEXITCODE"}
}
if (!$Offline) {
    if (!(Test-Path "$w/hogdot/.git")) {
        git clone --depth 1 --branch cg-v4.7.2-r21 https://github.com/hogdanish/hogdot.git "$w/hogdot"
        Assert-WebStep 'Hogdot clone'
    }
    if (!$AssetsOnly -and !(Test-Path "$w/emsdk/.git")) {
        git clone --no-checkout --depth 1 https://github.com/emscripten-core/emsdk.git "$w/emsdk"
        Assert-WebStep 'emsdk clone'
        git -C "$w/emsdk" fetch --depth 1 origin $sdkRef
        Assert-WebStep 'emsdk revision'
        git -C "$w/emsdk" checkout --detach $sdkRef
        Assert-WebStep 'emsdk checkout'
    }
    python -m pip install --disable-pip-version-check -t "$w/py" scons==4.11.1 playwright==1.66.1 psutil pillow fonttools numpy
    Assert-WebStep 'Python dependencies'
}
if (!$AssetsOnly -and (git -C "$w/emsdk" rev-parse HEAD) -ne $sdkRef) {throw 'emsdk revision mismatch'}
if (!$Offline -and !$AssetsOnly) {
    Push-Location "$w/emsdk"
    try {
        python emsdk.py install 6.0.8
        Assert-WebStep 'emsdk install'
        python emsdk.py activate 6.0.8
        Assert-WebStep 'emsdk activate'
    } finally {Pop-Location}
}
if ((git -C "$w/hogdot" rev-parse HEAD) -ne $ref) {throw 'Hogdot revision mismatch'}
if (!$AssetsOnly) {
    $env:PATH="$w\emsdk\upstream\emscripten;$w\emsdk\node\24.19.0_64bit;$env:PATH"
    Push-Location "$w/hogdot"
    try {
        git apply --reverse --check --quiet "$PSScriptRoot/hogdot.patch"
        if ($LASTEXITCODE -ne 0) {
            git apply "$PSScriptRoot/hogdot.patch"
            Assert-WebStep 'Hogdot patch'
        }
        $flags=@('platform=web','target=template_release','arch=wasm32','webgpu=yes','vulkan=no','opengl3=no',
            'initial_memory=192','optimize=size','lto=none','use_closure_compiler=no','module_openxr_enabled=no',
            'module_webxr_enabled=no','module_fbx_enabled=no','module_theora_enabled=no','module_multiplayer_enabled=no',
            'module_upnp_enabled=no','module_enet_enabled=no','module_webrtc_enabled=no','module_lightmapper_rd_enabled=no',
            'disable_xr=yes',"-j$Jobs")
        python -m SCons @flags threads=no
        Assert-WebStep 'WebGPU'
        python -m SCons @flags threads=yes proxy_to_pthread=no
        Assert-WebStep 'WebGPU threads'
    } finally {Pop-Location}
    New-Item -ItemType Directory -Force builds/web012 | Out-Null
    Get-ChildItem "$w/hogdot/bin" -Filter "godot.web.template_release.wasm32*.zip" | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination builds/web012
        "$((Get-FileHash $_.FullName).Hash.ToLower())  $($_.Name)"
    } | Set-Content builds/web012/SHA256SUMS.txt -Encoding ascii
}
if ($TemplatesOnly) {return}
& $Godot --headless --path . --script tools/web/pages.gd
Assert-WebStep 'School cells'
python tools/web/pack.py
Assert-WebStep 'Web build'
