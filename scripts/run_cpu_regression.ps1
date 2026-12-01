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
$RunId = [guid]::NewGuid().ToString("N")
$OutputDir = Join-Path $ProjectRoot "simulation\rv32i_regression"
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$ReportPath = Join-Path $OutputDir "summary.txt"
$Report = New-Object System.Collections.Generic.List[string]
$ExpectedSuites = 17
$ExpectedChecks = 710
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

function Test-SuiteOutput {
    param(
        [string]$Name,
        [string]$Text,
        [int]$ExitCode,
        [string]$Marker,
        [int]$ExpectedChecks
    )

    if ($null -eq $Text) { $Text = "" }
    $Reasons = New-Object System.Collections.Generic.List[string]
    if ($ExitCode -ne 0) { [void]$Reasons.Add("exit code $ExitCode") }
    if ([string]::IsNullOrWhiteSpace($Text)) { [void]$Reasons.Add("missing output") }
    if ($Text.IndexOf($Marker, [StringComparison]::Ordinal) -lt 0) {
        [void]$Reasons.Add("missing success marker '$Marker'")
    }

    $Checks = Find-LastCount -Text $Text -Label "CHECKS?"
    $Errors = Find-LastCount -Text $Text -Label "ERRORS?"
    if ($null -eq $Checks) {
        [void]$Reasons.Add("missing check count")
    } elseif ($Checks -ne $ExpectedChecks) {
        [void]$Reasons.Add("expected $ExpectedChecks checks, got $Checks")
    }
    if ($null -eq $Errors) {
        [void]$Reasons.Add("missing error count")
    } elseif ($Errors -ne 0) {
        [void]$Reasons.Add("reported $Errors errors")
    }
    if ($Text -match "(?i)(FAIL:|TEST:\s+FAILED|TESTS FAILED|ERRORS?:\s*[1-9]\d*)") {
        [void]$Reasons.Add("failure/error marker in output")
    }

    return [pscustomobject]@{
        Checks = $Checks
        Errors = $Errors
        Passed = ($Reasons.Count -eq 0)
        Reasons = @($Reasons)
    }
}

function Invoke-IcarusSuite {
    param(
        [string]$Name,
        [string]$Top,
        [string[]]$RtlFiles,
        [string]$Testbench,
        [string]$Marker,
        [int]$ExpectedChecks
    )

    $script:TotalSuites++
    $SafeName = $Top
    $VvpFile = Join-Path $OutputDir ($SafeName + "." + $RunId + ".vvp")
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
    if ($CompileStatus -ne 0 -or -not (Test-Path $VvpFile)) {
        $script:TotalErrors++
        $Reason = if ($CompileStatus -ne 0) {
            "compilation failed (exit $CompileStatus)"
        } else {
            "compilation produced no simulation executable"
        }
        $script:Report.Add("FAIL: ${Name}: $Reason")
        Write-Host "FAIL ${Name}: $Reason"
        $CompileOutput | ForEach-Object { Write-Host $_ }
        return
    }

    $RunOutput = @(& $Vvp $VvpFile 2>&1)
    $RunStatus = $LASTEXITCODE
    $RunText = ($RunOutput | ForEach-Object { [string]$_ }) -join "`r`n"
    Save-Log -Path $RunLog -Lines @($RunOutput | ForEach-Object { [string]$_ })
    $Result = Test-SuiteOutput -Name $Name -Text $RunText `
        -ExitCode $RunStatus -Marker $Marker -ExpectedChecks $ExpectedChecks
    if ($null -ne $Result.Checks) { $script:TotalChecks += $Result.Checks }
    if (-not $Result.Passed) {
        if ($null -ne $Result.Errors -and $Result.Errors -gt 0) {
            $script:TotalErrors += $Result.Errors
        } else {
            $script:TotalErrors++
        }
        $ReasonText = $Result.Reasons -join "; "
        $script:Report.Add("FAIL: ${Name}: $ReasonText")
        Write-Host "FAIL ${Name}: $ReasonText"
        $RunOutput | ForEach-Object { Write-Host $_ }
        return
    }

    $script:PassedSuites++
    $script:Report.Add("PASS: $Name checks=$($Result.Checks) errors=0")
    Write-Host "PASS $Name ($($Result.Checks) checks)"
}

Push-Location $ProjectRoot
try {
    $Report.Add("RV32I CPU AND SOC REGRESSION")
    $Report.Add(("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss")))

    $AssemblyOutput = @(& $Python (Join-Path $PSScriptRoot "assemble_rv32i.py") "--check" 2>&1)
    $AssemblyStatus = $LASTEXITCODE
    $AssemblyLog = Join-Path $OutputDir "assembler.log"
    Save-Log -Path $AssemblyLog -Lines @($AssemblyOutput | ForEach-Object { [string]$_ })
    if ($AssemblyStatus -ne 0) {
        $AssemblyOutput | ForEach-Object { Write-Host $_ }
        $Report.Add("FAIL: assembly verification (exit $AssemblyStatus)")
        Save-Log -Path $ReportPath -Lines $Report.ToArray()
        exit 1
    }
    $AssemblyOutput | ForEach-Object { Write-Host $_ }
    $Report.Add("PASS: assembly verification")

    Invoke-IcarusSuite "Register file" "rv32i_regfile_tb" `
        @("rtl\rv32i_regfile.v") "testbench\rv32i_regfile_tb.v" `
        "REGFILE TEST: ALL PASSED" 12
    Invoke-IcarusSuite "ALU" "rv32i_alu_tb" `
        @("rtl\rv32i_alu.v") "testbench\rv32i_alu_tb.v" `
        "ALU TEST: ALL PASSED" 17
    Invoke-IcarusSuite "Immediate generator" "rv32i_imm_gen_tb" `
        @("rtl\rv32i_imm_gen.v") "testbench\rv32i_imm_gen_tb.v" `
        "IMM GEN TEST: ALL PASSED" 15
    Invoke-IcarusSuite "Instruction decoder" "rv32i_decoder_tb" `
        @("rtl\rv32i_decoder.v") "testbench\rv32i_decoder_tb.v" `
        "DECODER TEST: ALL PASSED" 58
    Invoke-IcarusSuite "Machine CSRs" "rv32i_csr_tb" `
        @("rtl\rv32i_csr.v") "testbench\rv32i_csr_tb.v" `
        "CSR TEST: ALL PASSED" 60
    Invoke-IcarusSuite "Instruction memory" "rv32i_imem_tb" `
        @("rtl\rv32i_imem.v") "testbench\rv32i_imem_tb.v" `
        "IMEM TEST: ALL PASSED" 9

    $CoreRtl = @(
        "rtl\rv32i_regfile.v", "rtl\rv32i_alu.v", "rtl\rv32i_imm_gen.v",
        "rtl\rv32i_decoder.v", "rtl\rv32i_csr.v", "rtl\rv32i_imem.v",
        "rtl\rv32i_core.v"
    )
    Invoke-IcarusSuite "RV32I core" "rv32i_core_tb" `
        $CoreRtl "testbench\rv32i_core_tb.v" `
        "CORE TEST: ALL PASSED" 58

    $SocRtl = $CoreRtl + @(
        "rtl\cpu_soc_adapter.v", "rtl\mini_soc_cpu.v", "rtl\mini_soc_bus.v",
        "rtl\ram.v", "rtl\gpio.v", "rtl\timer.v", "rtl\uart.v",
        "rtl\spi.v", "rtl\irq_controller.v"
    )
    Invoke-IcarusSuite "CPU SoC integration" "cpu_soc_tb" `
        $SocRtl "testbench\cpu_soc_tb.v" `
        "CPU SOC TESTS PASSED" 33
    Invoke-IcarusSuite "Software programs on CPU SoC" "rv32i_programs_soc_tb" `
        $SocRtl "testbench\rv32i_programs_soc_tb.v" `
        "RV32I PROGRAMS SOC TESTS PASSED" 43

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

    $LegacySuites = @(
        [pscustomobject]@{ Name = "GPIO"; File = "gpio_results.txt"; Marker = "GPIO TEST: ALL PASSED"; Checks = 3 },
        [pscustomobject]@{ Name = "RAM"; File = "ram_results.txt"; Marker = "RAM TEST: ALL PASSED"; Checks = 4 },
        [pscustomobject]@{ Name = "Timer"; File = "timer_results.txt"; Marker = "TIMER TEST: ALL PASSED"; Checks = 3 },
        [pscustomobject]@{ Name = "Interrupt Controller"; File = "interrupt_controller_results.txt"; Marker = "IRQ TEST: ALL PASSED"; Checks = 40 },
        [pscustomobject]@{ Name = "Byte Enable"; File = "byte_enable_results.txt"; Marker = "BYTE ENABLE TEST: ALL PASSED"; Checks = 42 },
        [pscustomobject]@{ Name = "UART"; File = "uart_results.txt"; Marker = "UART TEST: ALL PASSED"; Checks = 38 },
        [pscustomobject]@{ Name = "SPI"; File = "spi_results.txt"; Marker = "SPI TEST: ALL PASSED"; Checks = 140 },
        [pscustomobject]@{ Name = "Full Mini SoC"; File = "full_mini_soc_results.txt"; Marker = "MINI SOC: ALL TESTS PASSED"; Checks = 135 }
    )
    foreach ($Suite in $LegacySuites) {
        $TotalSuites++
        $SuiteLog = Join-Path $ProjectRoot ("simulation\" + $Suite.File)
        if (Test-Path $SuiteLog) {
            $SuiteText = [System.IO.File]::ReadAllText($SuiteLog)
        } else {
            $SuiteText = ""
        }
        $Result = Test-SuiteOutput -Name $Suite.Name -Text $SuiteText `
            -ExitCode 0 -Marker $Suite.Marker -ExpectedChecks $Suite.Checks
        if ($null -ne $Result.Checks) { $TotalChecks += $Result.Checks }
        if ($Result.Passed) {
            $PassedSuites++
            $Report.Add("PASS: $($Suite.Name) checks=$($Result.Checks) errors=0")
            Write-Host "PASS $($Suite.Name) ($($Result.Checks) checks)"
        } else {
            if ($null -ne $Result.Errors -and $Result.Errors -gt 0) {
                $TotalErrors += $Result.Errors
            } else {
                $TotalErrors++
            }
            $ReasonText = $Result.Reasons -join "; "
            $Report.Add("FAIL: $($Suite.Name): $ReasonText")
            Write-Host "FAIL $($Suite.Name): $ReasonText"
            $LegacyOutput | ForEach-Object { Write-Host $_ }
            if ($SuiteText) { Write-Host $SuiteText }
        }
    }

    if ($LegacyStatus -ne 0 -or $null -eq $LegacyChecks -or
        $null -eq $LegacyErrors -or $null -eq $LegacyFailed -or
        $LegacyChecks -ne 405 -or $LegacyErrors -ne 0 -or $LegacyFailed -ne 0) {
        $TotalErrors++
        $Report.Add("FAIL: Stage 1-3 summary checks=$LegacyChecks errors=$LegacyErrors failed=$LegacyFailed exit=$LegacyStatus; expected 405 checks, 0 errors, 0 failed suites")
        Write-Host "FAIL Stage 1-3 summary: expected 405 checks, 0 errors, 0 failed suites; got checks=$LegacyChecks errors=$LegacyErrors failed=$LegacyFailed exit=$LegacyStatus"
        $LegacyOutput | ForEach-Object { Write-Host $_ }
    } else {
        $Report.Add("PASS: Stage 1-3 summary checks=$LegacyChecks errors=0")
    }

    if ($TotalSuites -ne $ExpectedSuites) {
        $TotalErrors++
        $Report.Add("FAIL: expected $ExpectedSuites suites, got $TotalSuites")
    }
    if ($PassedSuites -ne $ExpectedSuites) {
        $TotalErrors++
        $Report.Add("FAIL: expected $ExpectedSuites passing suites, got $PassedSuites")
    }
    if ($TotalChecks -ne $ExpectedChecks) {
        $TotalErrors++
        $Report.Add("FAIL: expected $ExpectedChecks total checks, got $TotalChecks")
    }
    $Report.Add("")
    $Report.Add(("Suites passed: " + $PassedSuites + "/" + $TotalSuites))
    $Report.Add(("Total checks: " + $TotalChecks))
    $Report.Add(("Total errors: " + $TotalErrors))
    $OverallStatus = if ($TotalSuites -eq $ExpectedSuites -and
        $PassedSuites -eq $ExpectedSuites -and
        $TotalChecks -eq $ExpectedChecks -and $TotalErrors -eq 0) { 0 } else { 1 }
    if ($OverallStatus -eq 0) {
        $Report.Add("RV32I CPU AND SOC REGRESSION: ALL PASSED")
        Write-Host "SUMMARY: $PassedSuites/$TotalSuites suites passed; $TotalChecks/$ExpectedChecks checks; $TotalErrors errors"
    } else {
        $Report.Add("RV32I CPU AND SOC REGRESSION: FAILED")
        Write-Host "SUMMARY: $PassedSuites/$TotalSuites suites passed; $TotalChecks/$ExpectedChecks checks; $TotalErrors errors"
    }
    Save-Log -Path $ReportPath -Lines $Report.ToArray()
    exit $OverallStatus
}
finally {
    Pop-Location
}
