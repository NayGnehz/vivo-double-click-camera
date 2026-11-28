function Get-VivoPortableContext {
    param([string]$InstanceId='main')
    $directory = [IO.DirectoryInfo]$PSScriptRoot
    while ($directory) {
        $entry = Join-Path $directory.FullName '_env\bin\Invoke-Portable.ps1'
        if (Test-Path -LiteralPath $entry -PathType Leaf) {
            return & $entry -Action Resolve -ProjectId vivodoubleclick -InstanceId $InstanceId
        }
        $directory = $directory.Parent
    }
    throw 'Restore the shared _env beside the project workspace first.'
}

function Invoke-VivoPortableBuild {
    param([Parameter(Mandatory)][scriptblock]$Body,[string]$InstanceId='main')
    $layout = Get-VivoPortableContext -InstanceId $InstanceId
    $buildBody = $Body
    $resolveToolchain = ${function:Resolve-VivoAndroidToolchain}.GetNewClosure()
    Import-Module (Join-Path $layout.environmentRoot 'bin\PortableCache.psm1') -Force
    $callback = {
        param($context)
        $entry = Join-Path $context.environmentRoot 'bin\Invoke-Portable.ps1'
        $values = & $entry -Action Environment -ProjectId vivodoubleclick -InstanceId $InstanceId
        $saved = @{}
        try {
            foreach ($property in $values.PSObject.Properties) {
                $name = $property.Name
                $saved[$name] = @{ present=(Test-Path -LiteralPath ('Env:'+$name)); value=[Environment]::GetEnvironmentVariable($name, 'Process') }
                [Environment]::SetEnvironmentVariable($name, [string]$property.Value, 'Process')
            }
            $temporary = Join-Path $context.instanceRoot 'temp'
            [void][IO.Directory]::CreateDirectory($temporary)
            foreach ($name in @('TEMP', 'TMP', 'TMPDIR')) {
                if (-not $saved.ContainsKey($name)) { $saved[$name] = @{ present=(Test-Path -LiteralPath ('Env:'+$name)); value=[Environment]::GetEnvironmentVariable($name, 'Process') } }
                [Environment]::SetEnvironmentVariable($name, $temporary, 'Process')
            }
            # Close the inherited PATH after applying shared defaults. The shared
            # descriptor intentionally is not changed by a project consumer.
            $pinnedToolchain = & $resolveToolchain -Context $context
            $closedPath = @(
                (Join-Path $pinnedToolchain.Jdk 'bin'),
                (Join-Path $pinnedToolchain.AndroidSdk ('build-tools\'+$pinnedToolchain.BuildTools)),
                (Join-Path $pinnedToolchain.AndroidSdk 'platform-tools'),
                [Environment]::GetFolderPath('System'),
                [Environment]::GetFolderPath('Windows')
            ) -join [IO.Path]::PathSeparator
            foreach ($name in @('PATH','NUGET_SCRATCH')) {
                if (-not $saved.ContainsKey($name)) { $saved[$name]=@{ present=(Test-Path -LiteralPath ('Env:'+$name)); value=[Environment]::GetEnvironmentVariable($name,'Process') } }
            }
            [Environment]::SetEnvironmentVariable('PATH',$closedPath,'Process')
            $nugetScratch = Join-Path $temporary 'nuget-scratch'
            [void][IO.Directory]::CreateDirectory($nugetScratch)
            [Environment]::SetEnvironmentVariable('NUGET_SCRATCH',$nugetScratch,'Process')
            $javaHome=Join-Path $context.instanceRoot 'temp\java-home'
            [void][IO.Directory]::CreateDirectory($javaHome)
            foreach ($name in @('JDK_JAVA_OPTIONS','_JAVA_OPTIONS','JAVA_TOOL_OPTIONS','CLASSPATH')) {
                if (-not $saved.ContainsKey($name)) { $saved[$name]=@{ present=(Test-Path -LiteralPath ('Env:'+$name)); value=[Environment]::GetEnvironmentVariable($name,'Process') } }
                Remove-Item -LiteralPath ('Env:'+$name) -ErrorAction SilentlyContinue
            }
            [Environment]::SetEnvironmentVariable('JAVA_TOOL_OPTIONS',('-Duser.home="{0}" -Djava.io.tmpdir="{1}"' -f $javaHome,$temporary),'Process')
            & $buildBody $context
        } finally {
            foreach ($name in $saved.Keys) {
                if ($saved[$name].present) { [Environment]::SetEnvironmentVariable($name, $saved[$name].value, 'Process') }
                else { Remove-Item -LiteralPath ('Env:'+$name) -ErrorAction SilentlyContinue }
            }
        }
    }.GetNewClosure()
    Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId $InstanceId -Mode Prepare -Body $callback
}

function Assert-VivoAndroidToolchain {
    param([string]$Jdk, [string]$AndroidSdk)
    if (-not $Jdk -or -not $AndroidSdk) {
        throw 'The shared JDK 17 / Android SDK 37 offline closure is not installed yet. Supply explicit -Jdk/-AndroidSdk (or the experiment -JdkPath/-SdkPath) to use your own tools; no global-tool fallback is used.'
    }
}

function Get-VivoFixedInputRoot {
    param([Parameter(Mandatory)]$Context)
    $lock = Get-Content -LiteralPath (Join-Path (Split-Path $PSScriptRoot) 'dependencies.lock.json') -Raw | ConvertFrom-Json
    $manifestPath = [IO.Path]::GetFullPath((Join-Path $Context.environmentRoot $lock.manifest))
    $fixedRoot = [IO.Path]::GetFullPath((Join-Path $Context.environmentRoot $lock.fixedRoot))
    $prefix = [IO.Path]::GetFullPath($Context.environmentRoot).TrimEnd('\') + '\'
    if (-not $manifestPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -or
        -not $fixedRoot.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Fixed dependency path is outside the shared environment.'
    }
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $fixedRoot -PathType Container)) {
        throw 'Restore the pinned Vivo fixed-input package in _env first.'
    }
    if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $lock.manifestSha256) {
        throw 'Vivo fixed-input manifest identity does not match dependencies.lock.json.'
    }
    return $fixedRoot
}
function Resolve-VivoAndroidToolchain {
    param([Parameter(Mandatory)]$Context,[string]$Jdk,[string]$AndroidSdk)
    $path = Join-Path $Context.environmentRoot 'manifests\android-toolchain-v1.json'
    $manifest = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $lock=Get-Content -LiteralPath (Join-Path (Split-Path $PSScriptRoot) 'dependencies.lock.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1 -or $manifest.id -ne $lock.toolchain.id) { throw 'Unsupported Android toolchain manifest.' }
    if ($manifest.jdk.version -ne $lock.toolchain.jdk -or $manifest.androidSdk.platform -ne $lock.toolchain.platform -or $manifest.androidSdk.buildTools -ne $lock.toolchain.buildTools) { throw 'Android tool versions do not match dependencies.lock.json.' }
    foreach ($pin in $lock.toolchain.packages) {
        $package=@($manifest.packages | Where-Object { $_.name -eq $pin.name })
        if ($package.Count -ne 1 -or $package[0].version -ne $pin.version -or $package[0].sha256 -cne $pin.sha256) { throw ('Pinned Android tool package mismatch: '+$pin.name) }
    }
    if (-not $Jdk) { $Jdk = Join-Path $Context.environmentRoot $manifest.jdk.root }
    if (-not $AndroidSdk) { $AndroidSdk = Join-Path $Context.environmentRoot $manifest.androidSdk.root }
    $nativeModule = Join-Path $Context.environmentRoot 'bin\AndroidPortableProcess.psm1'
    foreach ($required in @((Join-Path $Jdk 'bin\java.exe'),(Join-Path $Jdk 'bin\javac.exe'),$nativeModule)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw 'Restore the complete pinned Android shared toolchain.' }
    }
    return [pscustomobject]@{ Jdk=$Jdk; AndroidSdk=$AndroidSdk; Platform=$manifest.androidSdk.platform; BuildTools=$manifest.androidSdk.buildTools; NativeModule=$nativeModule; Descriptor=$path }
}
function Get-VivoControllerVersion {
    param([Parameter(Mandatory)][string]$ManifestPath)
    [xml]$manifest=Get-Content -LiteralPath $ManifestPath -Raw
    $androidNamespace='http://schemas.android.com/apk/res/android'
    $version=$manifest.DocumentElement.GetAttribute('versionName',$androidNamespace)
    $code=$manifest.DocumentElement.GetAttribute('versionCode',$androidNamespace)
    if($version -notmatch '^\d+\.\d+(?:\.\d+)?$' -or $code -notmatch '^[1-9]\d*$'){throw 'Invalid controller version in AndroidManifest.xml.'}
    [pscustomobject]@{Name=$version;Code=[int]$code;Directory="controller-$version";Apk="VivoCamera-Controller-$version.apk";Candidate="vivo-camera-standalone-$version.apk"}
}
function Publish-VivoLocalProduct {
    param([Parameter(Mandatory)]$Context,[Parameter(Mandatory)][string]$ArtifactPath,
          [Parameter(Mandatory)][ValidateSet('core','controller')][string]$Product,
          [ValidateSet('development','test','daily','accepted')][string]$Status='development',
          [ValidatePattern('^\d+\.\d+(?:\.\d+)?$')][string]$ControllerVersion)
    if($Product -eq 'controller' -and !$ControllerVersion){throw 'Controller version is required for local publication.'}
    Import-Module (Join-Path $Context.environmentRoot 'bin/PortableCache.psm1')
    $assertPlain=${function:Assert-PortablePlainPath}.GetNewClosure()
    $artifact= & $assertPlain ([IO.Path]::GetFullPath($ArtifactPath))
    if(-not $artifact.StartsWith(($Context.instanceRoot.TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Only a successful artifact from this build instance can be published.'}
    $sourceContext=$Context
    $publish={
        param($publicationContext)
        $target= & $assertPlain (Join-Path $sourceContext.releaseRoot $(if($Product -eq 'core'){'core-v1.0'}else{"controller-$ControllerVersion"}))
        $relative=if($Product -eq 'core'){'dist/vivo-camera.jar'}else{"VivoCamera-Controller-$ControllerVersion.apk"}
        $destination= & $assertPlain (Join-Path $target $relative)
        $hash=(Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
        [void][IO.Directory]::CreateDirectory((Split-Path $destination))
        # Same-volume replace happens only after the successful artifact is hashed.
        # The existing complete file survives a failed move. No old version is kept.
        [IO.File]::Move($artifact,$destination,$true)
        if($Product -eq 'core'){
            foreach($relativeSource in @('README.md','Start-VivoCamera.ps1','Stop-VivoCamera.ps1','scripts/device-control.sh')){
                $output= & $assertPlain (Join-Path $target $relativeSource)
                [void][IO.Directory]::CreateDirectory((Split-Path $output))
                [IO.File]::Copy((Join-Path $sourceContext.projectRoot $relativeSource),$output,$true)
            }
        }
        $receipt=[ordered]@{projectId='vivodoubleclick';productLine=$Product;status=$Status;artifact=$relative;bytes=(Get-Item -LiteralPath $destination).Length;sha256=$hash;sourceInstance=$sourceContext.instanceId;completedAt=[DateTimeOffset]::Now.ToString('o');installed=$false;deviceTested=$false;sourceCompanionStatus='Existing adopted source reference; this local finish does not export new public source.'}
        [IO.File]::WriteAllText((Join-Path $target 'package.json'),($receipt|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
        if($Product -eq 'controller'){
            $inventory=@()
            foreach($name in @($relative,'VivoCamera-Controller-source-public.zip')){
                $path=Join-Path $target $name
                if(Test-Path -LiteralPath $path -PathType Leaf){$inventory+=((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()+'  '+$name)}
            }
            [IO.File]::WriteAllText((Join-Path $target 'SHA256SUMS.txt'),(($inventory -join "`n")+"`n"),[Text.UTF8Encoding]::new($false))
        }
        return $destination
    }.GetNewClosure()
    # Use the existing cache coordinator, not a second publication registry.
    Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId local-publication -Mode Prepare -Body $publish
}

function Complete-VivoOwnedBuild {
    param([Parameter(Mandatory)]$Context,[Parameter(Mandatory)][string]$NativeRoot,[bool]$Succeeded)
    # Called only after the entire build/sign/validation body has returned.
    # This entry generates no image set. Unrelated owners' preview trees are not ours.
    # Any future owned image stage must finish under the outer workflow's image policy.
    Import-Module (Join-Path $Context.environmentRoot 'bin/PortableCache.psm1')
    $parent=Assert-PortablePlainPath (Join-Path $Context.instanceRoot 'temp/native')
    $current=Assert-PortablePlainPath ([IO.Path]::GetFullPath($NativeRoot))
    if([IO.Path]::GetDirectoryName($current) -ine $parent -or [IO.Path]::GetFileName($current) -notmatch '^(core|standalone|validation)-[0-9a-f]{32}$'){throw 'Build finish refuses an unowned native log root.'}
    function Test-OwnedNativeRootClosed($Entries,[string]$Path){
        if($Entries.Count-eq0){return $true}
        $proofs=@($Entries|Where-Object {!$_.PSIsContainer -and $_.Name-eq'proof.json'})
        if(!$proofs.Count){return $false}
        foreach($proof in $proofs){
            try{$record=Get-Content -LiteralPath $proof.FullName -Raw|ConvertFrom-Json}catch{return $false}
            $properties=@($record.PSObject.Properties.Name)
            foreach($name in @('jobActive','stdoutDrained','stderrDrained','outputsFlushed')){if($name-notin$properties){return $false}}
            if($record.jobActive-ne0 -or !$record.stdoutDrained -or !$record.stderrDrained -or !$record.outputsFlushed){return $false}
        }
        foreach($step in @($Entries|Where-Object PSIsContainer)){
            if($step.Parent.FullName-ieq$Path -and !(Test-Path -LiteralPath (Join-Path $step.FullName 'proof.json'))){return $false}
        }
        return $true
    }
    $currentEntries=@(Get-ChildItem -LiteralPath $current -Force -Recurse)
    if(@($currentEntries|Where-Object {($_.Attributes-band[IO.FileAttributes]::ReparsePoint) -or $_.Name-eq'.git'}).Count){throw 'Build finish refuses a link or source history.'}
    if(!(Test-OwnedNativeRootClosed $currentEntries $current)){
        # No cleanup at all, including older staging, until this build is terminal.
        return [pscustomobject]@{nativeSettled=$false;nativeLogTreesRemoved=0;retainedDiagnosticTrees=1;incrementalAndDependencyCachesRemoved=$false;previewDirectoriesSelected=$false}
    }
    $settled=$true;$removed=0;$retained=0
    foreach($directory in @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction Stop)){
        if($directory.Name -notmatch '^(core|standalone|validation)-[0-9a-f]{32}$'){continue}
        $path=Assert-PortablePlainPath $directory.FullName
        $entries=@(Get-ChildItem -LiteralPath $path -Force -Recurse)
        if(@($entries|Where-Object {($_.Attributes-band[IO.FileAttributes]::ReparsePoint) -or $_.Name-eq'.git'}).Count){throw 'Build finish refuses a link or source history.'}
        $closed=Test-OwnedNativeRootClosed $entries $path
        if(!$closed){if($path-ieq$current){$settled=$false};$retained++;continue}
        if($path-ieq$current -and !$Succeeded){
            # Keep only this failure's bounded log tails; no owned image stage exists here.
            foreach($log in @($entries|Where-Object {!$_.PSIsContainer -and $_.Name-in@('stdout.log','stderr.log') -and $_.Length-gt65536})){
                $stream=[IO.File]::Open($log.FullName,'Open','ReadWrite','None')
                try{$tail=[byte[]]::new(65536);[void]$stream.Seek(-65536,'End');$stream.ReadExactly($tail);$stream.Position=0;$stream.Write($tail);$stream.SetLength($tail.Length);$stream.Flush($true)}finally{$stream.Dispose()}
            }
            $retained++;continue
        }
        # Exact generated native-log tree, under the still-held original instance lease.
        Remove-Item -LiteralPath $path -Recurse -Force
        $removed++
    }
    return [pscustomobject]@{nativeSettled=$settled;nativeLogTreesRemoved=$removed;retainedDiagnosticTrees=$retained;incrementalAndDependencyCachesRemoved=$false;previewDirectoriesSelected=$false}
}
