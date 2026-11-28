[CmdletBinding()]
param([string]$InstanceId='main')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/PortablePaths.ps1')
$layout=Get-VivoPortableContext -InstanceId $InstanceId
$entry=Join-Path $layout.environmentRoot 'bin/Invoke-Portable.ps1'
$values=& $entry -Action Environment -ProjectId vivodoubleclick -InstanceId $InstanceId
$names=@(@($values.PSObject.Properties.Name)+@('TEMP','TMP','TMPDIR','JDK_JAVA_OPTIONS','_JAVA_OPTIONS','JAVA_TOOL_OPTIONS','CLASSPATH') | Select-Object -Unique)
$original=@{}
foreach($name in $names){$original[$name]=@{present=(Test-Path -LiteralPath ('Env:'+$name));value=[Environment]::GetEnvironmentVariable($name,'Process')}}
$passed=0
try {
    foreach($state in @('absent','empty','value')) {
        foreach($throws in @($false,$true)) {
            foreach($name in $names) {
                if($state -eq 'absent'){Remove-Item -LiteralPath ('Env:'+$name) -ErrorAction SilentlyContinue}
                else{[Environment]::SetEnvironmentVariable($name,$(if($state -eq 'empty'){''}else{'SYNTHETIC_ENV_CANARY'}),'Process')}
            }
            $caught=$false
            try {
                Invoke-VivoPortableBuild -InstanceId $InstanceId -Body ({
                    param($context)
                    foreach($name in @('TEMP','TMP','TMPDIR')) {
                        if([Environment]::GetEnvironmentVariable($name,'Process') -cne (Join-Path $context.instanceRoot 'temp')){throw 'Temporary path was not isolated.'}
                    }
                    foreach($name in @('JDK_JAVA_OPTIONS','_JAVA_OPTIONS','CLASSPATH')) {
                        if(Test-Path -LiteralPath ('Env:'+$name)){throw 'Inherited Java options were not cleared.'}
                    }
                    if($env:JAVA_TOOL_OPTIONS -notlike '*java.io.tmpdir*'){throw 'Java temp was not isolated.'}
                    if($env:NUGET_SCRATCH -cne (Join-Path $context.instanceRoot 'temp/nuget-scratch')){throw 'NuGet scratch was not instance-local.'}
                    $systemPaths=@([Environment]::GetFolderPath('System'),[Environment]::GetFolderPath('Windows'))
                    foreach($directory in $env:PATH.Split([IO.Path]::PathSeparator)) {
                        if(-not $directory.StartsWith(($context.environmentRoot+'\'),[StringComparison]::OrdinalIgnoreCase) -and $directory -notin $systemPaths){throw 'Inherited global/private PATH entry survived.'}
                    }
                    if($throws){throw 'SYNTHETIC_BODY_FAILURE'}
                }.GetNewClosure())
            } catch {
                if(-not $throws -or $_.Exception.Message -cne 'SYNTHETIC_BODY_FAILURE'){throw}
                $caught=$true
            }
            if($caught -ne $throws){throw 'Callback failure behavior changed.'}
            foreach($name in $names) {
                $present=Test-Path -LiteralPath ('Env:'+$name)
                $value=[Environment]::GetEnvironmentVariable($name,'Process')
                if($present -ne ($state -ne 'absent')){throw ('Environment existence was not restored: '+$name)}
                if($state -eq 'empty' -and $value -cne ''){throw ('Empty environment value was not restored: '+$name)}
                if($state -eq 'value' -and $value -cne 'SYNTHETIC_ENV_CANARY'){throw ('Environment value was not restored: '+$name)}
            }
            $passed++
        }
    }
} finally {
    foreach($name in $original.Keys){
        if($original[$name].present){[Environment]::SetEnvironmentVariable($name,$original[$name].value,'Process')}
        else{Remove-Item -LiteralPath ('Env:'+$name) -ErrorAction SilentlyContinue}
    }
}
[pscustomobject]@{passed=$passed;variables=$names.Count;scope='real portable wrapper; synthetic callback success and failure';nativeToolsStarted=0;devicesAccessed=0}
