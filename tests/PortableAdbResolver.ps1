param([Parameter(Mandatory)][string]$FixtureRoot,[string]$InstanceId='main')
$ErrorActionPreference = 'Stop'
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$entry = Join-Path $workspace '_env/bin/Invoke-Portable.ps1'
Import-Module (Join-Path $workspace '_env/bin/PortableCache.psm1') -Force
$fixture = Assert-PortablePlainPath ([IO.Path]::GetFullPath($FixtureRoot))
$context = & $entry -Action Resolve -ProjectId vivodoubleclick -InstanceId $InstanceId
$allowed = Join-Path $context.instanceRoot 'temp'
if (!$fixture.StartsWith($allowed+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Test fixtures must remain in this Vivo cache instance temp directory.' }
$testBody = {
param($context)
[void][IO.Directory]::CreateDirectory($fixture)
$expected = & $entry -Action Tool -ProjectId vivodoubleclick -Tool adb
$explicit = & $entry -Action Tool -Tool node
$passed = 0
foreach ($file in @('Start-VivoCamera.ps1','Stop-VivoCamera.ps1')) {
    $tokens=$null; $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot ('../'+$file)),[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw 'Device script syntax error.' }
    $definition=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object Name -eq 'Resolve-AdbExecutable')
    if ($definition.Count -ne 1) { throw 'Expected exactly one ADB resolver.' }
    . ([scriptblock]::Create($definition[0].Extent.Text))
    $portableEntry=$entry
    if ((Resolve-AdbExecutable) -cne $expected) { throw 'Default resolver did not return shared pinned ADB.' }
    $passed++
    if ((Resolve-AdbExecutable $explicit) -cne $explicit) { throw 'Explicit executable path behavior changed.' }
    $passed++
    $rejected=$false
    try { $null=Resolve-AdbExecutable (Join-Path $fixture 'missing-adb.exe') } catch { $rejected=$true }
    if (!$rejected) { throw 'Missing explicit executable was accepted.' }
    $passed++
    $portableEntry={param($Action,$ProjectId,$Tool) throw 'CANARY_PINNED_ADB_MISSING'}
    $rejected=$false
    try { $null=Resolve-AdbExecutable } catch { $rejected=$_.Exception.Message -eq 'CANARY_PINNED_ADB_MISSING' }
    if (!$rejected) { throw 'Missing shared ADB did not fail closed.' }
    $passed++
}
$result=[ordered]@{passed=$passed; scripts=2; scope='AST-extracted resolver functions'; adbProcesses=0; deviceCommands=0; builds=0}
[IO.File]::WriteAllText((Join-Path $fixture 'result.json'),($result|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
$result|ConvertTo-Json

}.GetNewClosure()
Invoke-PortableInstance -ProjectId vivodoubleclick -InstanceId $InstanceId -Mode Prepare -Body $testBody
