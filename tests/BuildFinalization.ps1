[CmdletBinding()]
param([string]$InstanceId='finish-20261117')
$ErrorActionPreference='Stop'
$sourceRoot=Split-Path $PSScriptRoot
$ancestor=[IO.DirectoryInfo]$sourceRoot
while($ancestor -and !(Test-Path -LiteralPath (Join-Path $ancestor.FullName '_env/bin/Invoke-Portable.ps1'))){$ancestor=$ancestor.Parent}
$entry=Join-Path $ancestor.FullName '_env/bin/Invoke-Portable.ps1'
$layout=& $entry -Action Resolve -ProjectId vivodoubleclick -InstanceId $InstanceId
Import-Module (Join-Path $layout.environmentRoot 'bin/PortableCache.psm1') -Force
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $sourceRoot 'scripts/PortablePaths.ps1'),[ref]$tokens,[ref]$errors)
$function=@($ast.FindAll({param($node)$node-is[Management.Automation.Language.FunctionDefinitionAst] -and $node.Name-eq'Complete-VivoOwnedBuild'},$true))
if($errors.Count -or $function.Count-ne1){throw 'Expected one valid project build finish.'}
$text=$function[0].Body.Extent.Text
$finish=[scriptblock]::Create($text.Substring(1,$text.Length-2))
Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId $InstanceId -Mode Prepare -Body ({
 param($context)
 $fixture=Assert-PortablePlainPath (Join-Path $context.instanceRoot ('temp/build-finish-test-'+[Guid]::NewGuid().ToString('N')))
 [void][IO.Directory]::CreateDirectory($fixture)
 try {
  $fake=$context.PSObject.Copy();$fake.instanceRoot=$fixture
  $native=Join-Path $fixture 'temp/native';[void][IO.Directory]::CreateDirectory($native)
  # Non-image sentinel belongs to a different owner; this native-log-only finish
  # cannot select it. The outer test finally still removes its whole own fixture.
  $keep=@('gradle-home/caches/dependency.jar','build/incremental/keep.class','temp/foreign-owner/keep.bin')
  foreach($rel in $keep){$path=Join-Path $fixture $rel;[void][IO.Directory]::CreateDirectory((Split-Path $path));[IO.File]::WriteAllText($path,'SYNTHETIC REUSE/FOREIGN OWNER')}
  function New-ProofRoot([char]$Suffix,[int]$Active){
   $path=Join-Path $native ('core-'+([string]$Suffix*32));[void][IO.Directory]::CreateDirectory($path)
   [IO.File]::WriteAllText((Join-Path $path 'proof.json'),(@{jobActive=$Active;stdoutDrained=$true;stderrDrained=$true;outputsFlushed=$true}|ConvertTo-Json))
   [IO.File]::WriteAllBytes((Join-Path $path 'stdout.log'),[byte[]]::new(100000))
   return $path
  }
  $old=New-ProofRoot 'a' 0;$current=New-ProofRoot 'b' 1
  $result=& $finish -Context $fake -NativeRoot $current -Succeeded $true
  if($result.nativeSettled -or !(Test-Path -LiteralPath $current) -or !(Test-Path -LiteralPath $old)){throw 'Any cleanup occurred before the current native run became terminal.'}
  # Terminal proof is the boundary; no cleanup is called from a tool step.
  [IO.File]::WriteAllText((Join-Path $current 'proof.json'),(@{jobActive=0;stdoutDrained=$true;stderrDrained=$true;outputsFlushed=$true}|ConvertTo-Json))
  $result=& $finish -Context $fake -NativeRoot $current -Succeeded $true
  if(!$result.nativeSettled -or (Test-Path -LiteralPath $current) -or (Test-Path -LiteralPath $old)){throw 'Settled successful logs were not removed.'}
  $failed=New-ProofRoot 'c' 0
  $result=& $finish -Context $fake -NativeRoot $failed -Succeeded $false
  if(!(Test-Path -LiteralPath $failed) -or (Get-Item -LiteralPath (Join-Path $failed 'stdout.log')).Length-ne65536){throw 'Latest failed diagnostics were not bounded.'}
  foreach($rel in $keep){if([IO.File]::ReadAllText((Join-Path $fixture $rel))-cne'SYNTHETIC REUSE/FOREIGN OWNER'){throw 'Incremental/dependency/foreign output changed.'}}
  $outside=Join-Path $fixture 'temp/unrelated'
  $rejected=$false;try{$null=& $finish -Context $fake -NativeRoot $outside -Succeeded $true}catch{$rejected=$true}
  if(!$rejected){throw 'Finish accepted a non-owned path.'}
  $validation=Join-Path $native ('validation-'+('d'*32));[void][IO.Directory]::CreateDirectory($validation)
  [IO.File]::WriteAllText((Join-Path $validation 'proof.json'),(@{jobActive=0;stdoutDrained=$true;stderrDrained=$true;outputsFlushed=$true}|ConvertTo-Json))
  $result=& $finish -Context $fake -NativeRoot $validation -Succeeded $true
  if(!$result.nativeSettled -or (Test-Path -LiteralPath $validation)){throw 'Settled signing/validation logs were not completed.'}
  $validationAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $sourceRoot 'maintainer/release/validate-v2.ps1'),[ref]$tokens,[ref]$errors)
  $selector=@($validationAst.FindAll({param($n)$n-is[Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($finish.nativeSettled)') -and $n.Extent.Text.Contains('$temporaryWork=')},$true))
  if($errors.Count -or $selector.Count-ne1){throw 'Expected one terminal signing/validation staging selector.'}
  $validationFinish=[scriptblock]::Create('param($context,$work,$finish)'+[Environment]::NewLine+$selector[0].Extent.Text)
  $work=Join-Path $fixture ('build/shrink-validation/'+('e'*32));[void][IO.Directory]::CreateDirectory($work)
  [IO.File]::WriteAllText((Join-Path $work 'shrunk-classes.jar'),'SYNTHETIC VALIDATION COPY')
  $identity=Join-Path $fixture 'fixtures/controller-adopted/identity-baseline.jar';[void][IO.Directory]::CreateDirectory((Split-Path $identity));[IO.File]::WriteAllText($identity,'SYNTHETIC MATCHED FIXTURE')
  & $validationFinish $fake $work ([pscustomobject]@{nativeSettled=$false})
  if(!(Test-Path -LiteralPath $work)){throw 'Validation work removed before consumers ended.'}
  & $validationFinish $fake $work ([pscustomobject]@{nativeSettled=$true})
  if((Test-Path -LiteralPath $work) -or [IO.File]::ReadAllText($identity)-cne'SYNTHETIC MATCHED FIXTURE'){throw 'Terminal validation cleanup left copies or lost the reusable fixture.'}
  [pscustomobject]@{passed=8;scope='AST-extracted terminal native-log finish, synthetic cache only';builds=0;deviceCommands=0;realReleaseWrites=0;realDataReads=0;matchingCachesAndForeignOutputsRetained=$true}
 } finally {
  $null=Assert-PortablePlainPath $fixture
  if(!$fixture.StartsWith(($layout.instanceRoot+'\temp\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Fixture cleanup escaped its exact instance.'}
  Remove-Item -LiteralPath $fixture -Recurse -Force
  $temporary=Assert-PortablePlainPath (Split-Path $fixture)
  if(@(Get-ChildItem -LiteralPath $temporary -Force).Count-eq0){[IO.Directory]::Delete($temporary,$false)}
 }
}.GetNewClosure())
