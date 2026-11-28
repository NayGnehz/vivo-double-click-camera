[CmdletBinding()]
param([string]$InstanceId='layout-20261115')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/PortablePaths.ps1')
$layout=Get-VivoPortableContext -InstanceId $InstanceId
Import-Module (Join-Path $layout.environmentRoot 'bin/PortableCache.psm1') -Force
$publishLocalProduct=${function:Publish-VivoLocalProduct}.GetNewClosure()
Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId $InstanceId -Mode Prepare -Body ({
 param($context)
 $fixture=Join-Path $context.instanceRoot ('temp/local-publication-test-'+[Guid]::NewGuid().ToString('N'))
 [void][IO.Directory]::CreateDirectory($fixture)
 $fake=$context.PSObject.Copy();$fake.releaseRoot=Join-Path $fixture 'releases'
 $first=Join-Path $fixture 'input.apk';[IO.File]::WriteAllText($first,'SYNTHETIC FIRST PAYLOAD')
 $destination= & $publishLocalProduct -Context $fake -ArtifactPath $first -Product controller -Status test
 if((Test-Path -LiteralPath $first) -or [IO.File]::ReadAllText($destination) -cne 'SYNTHETIC FIRST PAYLOAD'){throw 'Successful artifact was not moved exactly.'}
 $second=Join-Path $fixture 'replacement.apk';[IO.File]::WriteAllText($second,'SYNTHETIC LATEST PAYLOAD')
 $again= & $publishLocalProduct -Context $fake -ArtifactPath $second -Product controller -Status development
 if($again -cne $destination -or [IO.File]::ReadAllText($destination) -cne 'SYNTHETIC LATEST PAYLOAD'){throw 'Latest package did not replace the previous package.'}
 $failed=$false;try{$null= & $publishLocalProduct -Context $fake -ArtifactPath (Join-Path $fixture 'missing.apk') -Product controller}catch{$failed=$true}
 if(-not $failed -or [IO.File]::ReadAllText($destination) -cne 'SYNTHETIC LATEST PAYLOAD'){throw 'A failure damaged the current package.'}
 $core=Join-Path $fixture 'core.jar';[IO.File]::WriteAllText($core,'SYNTHETIC CORE PAYLOAD')
 $coreDestination= & $publishLocalProduct -Context $fake -ArtifactPath $core -Product core -Status test
 foreach($relative in @('dist/vivo-camera.jar','Start-VivoCamera.ps1','Stop-VivoCamera.ps1','scripts/device-control.sh')){if(-not(Test-Path -LiteralPath (Join-Path $fake.releaseRoot ('core-v1.0/'+$relative)))){throw 'Core companion file missing.'}}
 # Exercise the existing remote-workflow LocalFinish callback with synthetic
 # upload assets; no remote action or real release root is used.
 $tokens=$null;$errors=$null
 $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $fake.projectRoot 'maintainer/release/publish-v2.ps1'),[ref]$tokens,[ref]$errors)
 $blocks=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.ScriptBlockAst] -and $node.ParamBlock -and @($node.ParamBlock.Parameters).Count -eq 1 -and $node.ParamBlock.Parameters[0].Name.VariablePath.UserPath -eq 'context' -and $node.Extent.Text.Contains('Remote upload ZIP')},$true))
 if($errors.Count -or $blocks.Count -ne 1){throw 'Expected one valid LocalFinish callback.'}
 $assets=Join-Path $fixture 'upload-assets';[void][IO.Directory]::CreateDirectory($assets)
 foreach($name in @('VivoCamera-Controller-2.0.apk','VivoCamera-Controller-source-public.zip','VivoCamera-Core-1.0.zip','SHA256SUMS.txt')){[IO.File]::WriteAllText((Join-Path $assets $name),'SYNTHETIC EXPORTED PAYLOAD')}
 $source=$fake.projectRoot
 $text=$blocks[0].Extent.Text
 $finishCallback=[scriptblock]::Create($text.Substring(1,$text.Length-2)).GetNewClosure()
 $null=Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId local-publication -Mode Prepare -Body ({param($publicationContext) & $finishCallback $fake}.GetNewClosure())
 if(@(Get-ChildItem -LiteralPath $assets -Force).Count -or [IO.File]::ReadAllText($destination) -cne 'SYNTHETIC EXPORTED PAYLOAD'){throw 'LocalFinish retained duplicate upload staging or failed latest replacement.'}
 $manifest=Get-Content -LiteralPath (Join-Path (Split-Path $destination) 'package.json') -Raw|ConvertFrom-Json
 if($manifest.sha256 -cne (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()){throw 'LocalFinish package identity is stale.'}
 $fixture=Assert-PortablePlainPath $fixture
 if(-not $fixture.StartsWith(($layout.instanceRoot+'\temp\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Fixture cleanup leaves own temp.'}
 Remove-Item -LiteralPath $fixture -Recurse -Force
 [pscustomobject]@{passed=5;scope='synthetic bookkeeping payloads in own cache; real publication lease';realReleaseWrites=0;builds=0;deviceCommands=0}
}.GetNewClosure())
