[CmdletBinding()]
param([string]$InstanceId='layout-20261115')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/PortablePaths.ps1')
$layout=Get-VivoPortableContext -InstanceId $InstanceId
Import-Module (Join-Path $layout.environmentRoot 'bin/PortableCache.psm1')
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $layout.projectRoot 'maintainer/release/validate-v2.ps1'),[ref]$tokens,[ref]$errors)
$assignments=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -in @('$identityInput','$identityHit')},$true))
if($errors.Count -or $assignments.Count -ne 2){throw 'Expected cache identity assignments in production validation.'}
$code=($assignments|ForEach-Object {$_.Extent.Text}) -join "`n"
Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId $InstanceId -Mode Prepare -Body ({
 param($context)
 $fixture=Assert-PortablePlainPath (Join-Path $context.instanceRoot ('temp/identity-cache-test-'+[Guid]::NewGuid().ToString('N')))
 [void][IO.Directory]::CreateDirectory($fixture)
 $identityArchive=Join-Path $fixture 'source.zip';$identityBaseline=Join-Path $fixture 'identity.jar';$identityStamp=$identityBaseline+'.source-identity';$source=$fixture
 [IO.File]::WriteAllText($identityArchive,'SYNTHETIC SOURCE')
 [IO.File]::WriteAllText((Join-Path $source 'dependencies.lock.json'),'SYNTHETIC LOCK')
 [IO.File]::WriteAllText($identityBaseline,'SYNTHETIC JAR')
 $evaluate=[scriptblock]::Create($code+"`n`$identityHit").GetNewClosure()
 if(& $evaluate){throw 'Missing marker was accepted.'}
 $fixtureIdentity=(Get-FileHash -LiteralPath $identityArchive -Algorithm SHA256).Hash.ToLowerInvariant()+'|'+(Get-FileHash -LiteralPath (Join-Path $source 'dependencies.lock.json') -Algorithm SHA256).Hash.ToLowerInvariant()
 [IO.File]::WriteAllText($identityStamp,($fixtureIdentity+'|'+(Get-FileHash -LiteralPath $identityBaseline -Algorithm SHA256).Hash.ToLowerInvariant()))
 if(-not(& $evaluate)){throw 'Matching cache was not reused.'}
 [IO.File]::WriteAllText($identityBaseline,'CORRUPT SYNTHETIC JAR')
 if(& $evaluate){throw 'Changed cached output was accepted.'}
 [IO.File]::WriteAllText($identityBaseline,'SYNTHETIC JAR');[IO.File]::WriteAllText($identityArchive,'CHANGED SOURCE')
 if(& $evaluate){throw 'Changed source identity was accepted.'}
 [IO.File]::WriteAllText($identityArchive,'SYNTHETIC SOURCE');[IO.File]::WriteAllText((Join-Path $source 'dependencies.lock.json'),'CHANGED LOCK')
 if(& $evaluate){throw 'Changed dependency identity was accepted.'}
 if(-not $fixture.StartsWith(($context.instanceRoot+'\temp\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Test cleanup leaves own temp.'}
 Remove-Item -LiteralPath $fixture -Recurse -Force
 [pscustomobject]@{passed=5;scope='AST-extracted cache identity predicate; synthetic files and real lease';compilersStarted=0;realKeysOrData=0}
}.GetNewClosure())
