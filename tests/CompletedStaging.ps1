[CmdletBinding()]
param([string]$InstanceId='layout-20261115')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/PortablePaths.ps1')
$layout=Get-VivoPortableContext -InstanceId $InstanceId
Import-Module (Join-Path $layout.environmentRoot 'bin/PortableCache.psm1')
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $layout.projectRoot 'experiments/standalone-controller/Build-Standalone.ps1'),[ref]$tokens,[ref]$errors)
$assignment=@($ast.FindAll({param($node)$node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -ceq '$trimCompletedStaging'},$true))
if($errors.Count -or $assignment.Count -ne 1){throw 'Expected one completed-staging finish.'}
$block=$assignment[0].Right.Find({param($node)$node -is [Management.Automation.Language.ScriptBlockAst]},$true)
$text=$block.Extent.Text;$production=$text.Substring(1,$text.Length-2)
Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId $InstanceId -Mode Prepare -Body ({
 param($context)
 $fixture=Assert-PortablePlainPath (Join-Path $context.instanceRoot ('temp/completed-staging-test-'+[Guid]::NewGuid().ToString('N')))
 [void][IO.Directory]::CreateDirectory($fixture)
 $context=$context.PSObject.Copy();$context.instanceRoot=$fixture
 $parent=Join-Path $fixture 'build/standalone-controller';$buildRoot=Join-Path $parent ('a'*32);$old=Join-Path $parent ('b'*32)
 foreach($path in @((Join-Path $buildRoot 'classes'),(Join-Path $buildRoot 'input'),$old,(Join-Path $parent 'unrelated-source'))){[void][IO.Directory]::CreateDirectory($path)}
 [IO.File]::WriteAllText((Join-Path $buildRoot 'classes/Test.class'),'SYNTHETIC CLASS')
 [IO.File]::WriteAllText((Join-Path $buildRoot 'libadb-filtered.jar'),'SYNTHETIC FIXED TRANSFORM')
 [IO.File]::WriteAllText((Join-Path $buildRoot 'input/android.jar'),'SYNTHETIC PACKAGING COPY')
 [IO.File]::WriteAllText((Join-Path $old 'old.apk'),'SYNTHETIC OLD STAGING')
 $candidate=Join-Path $fixture 'build/candidates/standalone-controller/unsigned.apk';[void][IO.Directory]::CreateDirectory((Split-Path $candidate));[IO.File]::WriteAllText($candidate,'SYNTHETIC UNSIGNED')
 & ([scriptblock]::Create($production).GetNewClosure())
 if(Test-Path -LiteralPath $old){throw 'Old completed GUID staging remains.'}
 if(Test-Path -LiteralPath (Join-Path $buildRoot 'input')){throw 'Current packaging copy remains.'}
 foreach($path in @((Join-Path $buildRoot 'classes/Test.class'),(Join-Path $buildRoot 'libadb-filtered.jar'),(Join-Path $parent 'unrelated-source'),$candidate)){if(-not(Test-Path -LiteralPath $path)){throw 'Required cache or unrelated source was removed.'}}
 $validation=[IO.File]::ReadAllText((Join-Path $layout.projectRoot 'maintainer/release/validate-v2.ps1'))
 $start=$validation.IndexOf('    $unsignedInput=Assert-PortablePlainPath $apk')
 $end=$validation.IndexOf('    $current=Get-Item -LiteralPath $signed',$start)
 if($start -lt 0 -or $end -le $start){throw 'Unsigned post-signature finish missing.'}
 $finish=$validation.Substring($start,$end-$start)
 $apk=$candidate; & ([scriptblock]::Create($finish).GetNewClosure())
 if(Test-Path -LiteralPath $candidate){throw 'Successful signing finish retained unsigned staging.'}
 $apk=Join-Path $fixture 'outside-candidate.apk';[IO.File]::WriteAllText($apk,'SYNTHETIC UNRELATED')
 $rejected=$false;try{& ([scriptblock]::Create($finish).GetNewClosure())}catch{$rejected=$true}
 if(-not $rejected -or -not(Test-Path -LiteralPath $apk)){throw 'Unsigned finish crossed the candidate boundary.'}
 if(-not $fixture.StartsWith(($layout.instanceRoot+'\temp\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Test cleanup leaves own temp.'}
 Remove-Item -LiteralPath $fixture -Force -Recurse
 [pscustomobject]@{passed=6;scope='AST-extracted completed-build staging finish; synthetic own-cache fixtures';builds=0;realReleaseWrites=0}
}.GetNewClosure())
