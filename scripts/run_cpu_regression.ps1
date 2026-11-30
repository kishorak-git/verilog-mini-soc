$ErrorActionPreference = "Continue"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$IverilogCommand = Get-Command "iverilog.exe" -ErrorAction SilentlyContinue
$VvpCommand = Get-Command "vvp.exe" -ErrorAction SilentlyContinue
$PythonCommand = Get-Command "python.exe" -ErrorAction SilentlyContinue
$PowerShellCommand = Get-Command "powershell.exe" -ErrorAction SilentlyContinue
if (-not $IverilogCommand) { throw "Icarus Verilog executable 'iverilog.exe' was not found on PATH" }
if (-not $VvpCommand) { throw "VVP executable 'vvp.exe' was not found on PATH" }
if (-not $PythonCommand) { throw "Python executable 'python.exe' was not found on PATH" }
if (-not $PowerShellCommand) { throw "PowerShell executable 'powershell.exe' was not found on PATH" }

$Iverilog = $IverilogCommand.Source
$Vvp = $VvpCommand.Source
$Python = $PythonCommand.Source
$PowerShell = $PowerShellCommand.Source
$OutputDir = Join-Path $ProjectRoot "simulation\rv32i_regression"
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$ReportPath = Join-Path $OutputDir "summary.txt"
$Report = New-Object System.Collections.Generic.List[string]
$TotalChecks = 0
$TotalErrors = 0
$TotalSuites = 0
$PassedSuites = 0

function Save-Log {
    param([string]$Path, [string[]]$Lines)
    [System.IO.File]::WriteAllLines(
        $Path, $Lines, (New-Object System.Text.UTF8Encoding($false))
    )
}

function Find-LastCount {
    param([string]$Text, [string]$Label)
    $Matches = [regex]::Matches($Text, "(?im)\b" + $Label + ":\s*(\d+)")
    if ($Matches.Count -eq 0) { return $null }
    return [int]$Matches[$Matches.Count - 1].Groups[1].Value
}

function Invoke-IcarusSuite {
    param(
        [string]$Name,
        [string]$Top,
        [string[]]$RtlFiles,
        [string]$Testbench
    )

    $script:TotalSuites++
    $SafeName = $Top
    $VvpFile = Join-Path $OutputDir ($SafeName + ".vvp")
    $CompileLog = Join-Path $OutputDir ($SafeName + ".compile.log")
    $RunLog = Join-Path $OutputDir ($SafeName + ".log")
    $Arguments = @("-g2005", "-Wall", "-s", $Top, "-o", $VvpFile)
    foreach ($RtlFile in $RtlFiles) {
        $Arguments += (Join-Path $ProjectRoot $RtlFile)
    }
    $Arguments += (Join-Path $ProjectRoot $Testbench)

    $CompileOutput = @(& $Iverilog $Arguments 2>&1)
    $CompileStatus = $LASTEXITCODE
    Save-Log -Path $CompileLog -Lines @($CompileOutput | ForEach-Object { [string]$_ })
    if ($CompileStatus -ne 0) {
        $script:TotalErrors++
        $script:Report.Add("FAIL: $Name compilation (exit $CompileStatus)")
        Write-Host "FAIL $Name (compile)"
        return
    }

    $RunOutput = @(& $Vvp $VvpFile 2>&1)
    $RunStatus = $LASTEXITCODE
    $RunText = ($RunOutput | ForEach-Object { [string]$_ }) -join "`r`n"
    Save-Log -Path $RunLog -Lines @($RunOutput | ForEach-Object { [string]$_ })
    $Checks = Find-LastCount -Text $RunText -Label "CHECKS?"
    $Errors = Find-LastCount -Text $RunText -Label "ERRORS?"
    $FailedMarker = $RunText -match "(?i)(FAIL:|TEST:\s+FAILED|TESTS FAILED|ERRORS?:\s*[1-9]\d*)"

    if ($null -eq $Checks -or $null -eq $Errors) {
        $RunStatus = 1
        $Errors = 1
    }
    if ($null -ne $Checks) { $script:TotalChecks += $Checks }
    if ($RunStatus -ne 0 -or $FailedMarker -or $Errors -ne 0) {
        if ($Errors -gt 0) { $script:TotalErrors += $Errors }
        else { $script:TotalErrors++ }
        $script:Report.Add("FAIL: $Name checks=$Checks errors=$Errors exit=$RunStatus")
        Write-Host "FAIL $Name (checks=$Checks errors=$Errors)"
        $RunOutput | ForEach-Object { Write-Host $_ }
        return
    }

    $script:PassedSuites++
    $script:Report.Add("PASS: $Name checks=$Checks errors=0")
    Write-Host "PASS $Name ($Checks checks)"
}

Push-Location $ProjectRoot
try {
    $Report.Add("RV32I CPU AND SOC REGRESSION")
    $Report.Add(("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss")))

    $AssemblyOutput = @(& $Python (Join-Path $PSScriptRoot "assemble_rv32i.py") "--regenerate" 2>&1)
    $AssemblyStatus = $LASTEXITCODE
    $AssemblyLog = Join-Path $OutputDir "assembler.log"
    Save-Log -Path $AssemblyLog -Lines @($AssemblyOutput | ForEach-Object { [string]$_ })
    if ($AssemblyStatus -ne 0) {
        $AssemblyOutput | ForEach-Object { Write-Host $_ }
        $Report.Add("FAIL: assembly generation (exit $AssemblyStatus)")
        Save-Log -Path $ReportPath -Lines $Report.ToArray()
        exit 1
    }
    $AssemblyOutput | ForEach-Object { Write-Host $_ }
    $Report.Add("PASS: assembly generation")

    Invoke-IcarusSuite "Register file" "rv32i_regfile_tb" `
        @("rtl\rv32i_regfile.v") "testbench\rv32i_regfile_tb.v"
    Invoke-IcarusSuite "ALU" "rv32i_alu_tb" `
        @("rtl\rv32i_alu.v") "testbench\rv32i_alu_tb.v"
    Invoke-IcarusSuite "Immediate generator" "rv32i_imm_gen_tb" `
        @("rtl\rv32i_imm_gen.v") "testbench\rv32i_imm_gen_tb.v"
    Invoke-IcarusSuite "Instruction decoder" "rv32i_decoder_tb" `
        @("rtl\rv32i_decoder.v") "testbench\rv32i_decoder_tb.v"
    Invoke-IcarusSuite "Machine CSRs" "rv32i_csr_tb" `
        @("rtl\rv32i_csr.v") "testbench\rv32i_csr_tb.v"
    Invoke-IcarusSuite "Instruction memory" "rv32i_imem_tb" `
        @("rtl\rv32i_imem.v") "testbench\rv32i_imem_tb.v"

    $CoreRtl = @(
        "rtl\rv32i_regfile.v", "rtl\rv32i_alu.v", "rtl\rv32i_imm_gen.v",
        "rtl\rv32i_decoder.v", "rtl\rv32i_csr.v", "rtl\rv32i_imem.v",
        "rtl\rv32i_core.v"
    )
    Invoke-IcarusSuite "RV32I core" "rv32i_core_tb" `
        $CoreRtl "testbench\rv32i_core_tb.v"

    $SocRtl = $CoreRtl + @(
        "rtl\cpu_soc_adapter.v", "rtl\mini_soc_cpu.v", "rtl\mini_soc_bus.v",
        "rtl\ram.v", "rtl\gpio.v", "rtl\timer.v", "rtl\uart.v",
        "rtl\spi.v", "rtl\irq_controller.v"
    )
    Invoke-IcarusSuite "CPU SoC integration" "cpu_soc_tb" `
        $SocRtl "testbench\cpu_soc_tb.v"
    Invoke-IcarusSuite "Software programs on CPU SoC" "rv32i_programs_soc_tb" `
        $SocRtl "testbench\rv32i_programs_soc_tb.v"

    $TotalSuites += 8
    $LegacyOutput = @(& $PowerShell -NoProfile -ExecutionPolicy Bypass `
        -File (Join-Path $PSScriptRoot "run_all_tests.ps1") 2>&1)
    $LegacyStatus = $LASTEXITCODE
    $LegacyReportPath = Join-Path $ProjectRoot "simulation\results.txt"
    if (Test-Path $LegacyReportPath) {
        $LegacyText = [System.IO.File]::ReadAllText($LegacyReportPath)
    } else {
        $LegacyText = ""
    }
    Save-Log -Path (Join-Path $OutputDir "stage1_3_regression.log") `
        -Lines @($LegacyText -split "`r?`n")
    $LegacyChecks = Find-LastCount -Text $LegacyText -Label "Total checks"
    $LegacyErrors = Find-LastCount -Text $LegacyText -Label "Total errors"
    $LegacyFailed = Find-LastCount -Text $LegacyText -Label "Suites failed"
    if ($null -ne $LegacyChecks) { $TotalChecks += $LegacyChecks }
    if ($LegacyStatus -ne 0 -or $null -eq $LegacyChecks -or
        $null -eq $LegacyErrors -or $null -eq $LegacyFailed -or
        $LegacyErrors -ne 0 -or $LegacyFailed -ne 0) {
        if ($null -ne $LegacyFailed -and $LegacyFailed -lt 8) {
            $PassedSuites += (8 - $LegacyFailed)
        }
        if ($null -ne $LegacyErrors -and $LegacyErrors -gt 0) {
            $TotalErrors += $LegacyErrors
        } else {
            $TotalErrors++
        }
        $Report.Add("FAIL: Stage 1-3 regression checks=$LegacyChecks errors=$LegacyErrors exit=$LegacyStatus")
        Write-Host "FAIL Stage 1-3 regression"
        $LegacyOutput | ForEach-Object { Write-Host $_ }
    } else {
        $PassedSuites += 8
        $Report.Add("PASS: Stage 1-3 regression suites=8 checks=$LegacyChecks errors=0")
        Write-Host "PASS Stage 1-3 regression (8 suites, $LegacyChecks checks)"
    }

    $Report.Add("")
    $Report.Add(("Suites passed: " + $PassedSuites + "/" + $TotalSuites))
    $Report.Add(("Total checks: " + $TotalChecks))
    $Report.Add(("Total errors: " + $TotalErrors))
    $OverallStatus = if ($PassedSuites -eq $TotalSuites -and $TotalErrors -eq 0) { 0 } else { 1 }
    if ($OverallStatus -eq 0) {
        $Report.Add("RV32I CPU AND SOC REGRESSION: ALL PASSED")
        Write-Host "SUMMARY: $PassedSuites/$TotalSuites suites passed; $TotalChecks checks; $TotalErrors errors"
    } else {
        $Report.Add("RV32I CPU AND SOC REGRESSION: FAILED")
        Write-Host "SUMMARY: $PassedSuites/$TotalSuites suites passed; $TotalChecks checks; $TotalErrors errors"
    }
    Save-Log -Path $ReportPath -Lines $Report.ToArray()
    exit $OverallStatus
}
finally {
    Pop-Location
}
