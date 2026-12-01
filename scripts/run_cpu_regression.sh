#!/usr/bin/env bash

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="$ROOT_DIR/simulation"
CPU_OUTPUT_DIR="$OUTPUT_DIR/rv32i_regression"
mkdir -p "$CPU_OUTPUT_DIR"
cd "$ROOT_DIR"

if ! command -v iverilog >/dev/null 2>&1 || ! command -v vvp >/dev/null 2>&1; then
    echo "ERROR: iverilog and vvp must be available on PATH" >&2
    exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
    echo "ERROR: python3 must be available on PATH" >&2
    exit 1
fi

EXPECTED_SUITES=17
EXPECTED_CHECKS=710
TOTAL_SUITES=0
PASSED_SUITES=0
TOTAL_CHECKS=0
TOTAL_ERRORS=0
SUITE_ERRORS=0
REPORT="$CPU_OUTPUT_DIR/summary.txt"
SUMMARY_TMP="$CPU_OUTPUT_DIR/summary.tmp"
RUN_ID="$(date '+%s%N')-$$"
{
    echo "RV32I CPU AND SOC REGRESSION"
    echo "Run timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
} > "$SUMMARY_TMP"

if ! python3 scripts/assemble_rv32i.py --check \
    > "$CPU_OUTPUT_DIR/assembler.log" 2>&1; then
    cat "$CPU_OUTPUT_DIR/assembler.log"
    {
        echo "FAIL: assembly verification"
        echo "Suites passed: 0/$TOTAL_SUITES"
        echo "Total checks: 0"
        echo "Total errors: 1"
        echo "RV32I CPU AND SOC REGRESSION: FAILED"
    } >> "$SUMMARY_TMP"
    mv "$SUMMARY_TMP" "$REPORT"
    exit 1
fi
cat "$CPU_OUTPUT_DIR/assembler.log"
echo "PASS: assembly verification" >> "$SUMMARY_TMP"

record_suite_failure() {
    local name="$1"
    local reason="$2"
    local errors="${3:-}"
    echo "FAIL: $name: $reason" >> "$SUMMARY_TMP"
    echo "FAIL $name: $reason"
    if [[ -n "$errors" && "$errors" =~ ^[0-9]+$ && "$errors" -gt 0 ]]; then
        TOTAL_ERRORS=$((TOTAL_ERRORS + errors))
    else
        TOTAL_ERRORS=$((TOTAL_ERRORS + 1))
    fi
    SUITE_ERRORS=$((SUITE_ERRORS + 1))
}

validate_suite_output() {
    local name="$1"
    local run_log="$2"
    local marker="$3"
    local expected_checks="$4"
    local status="$5"
    local checks errors reason
    local -a reasons=()

    TOTAL_SUITES=$((TOTAL_SUITES + 1))
    checks="$(grep -Eio 'CHECKS?:[[:space:]]*[0-9]+' "$run_log" 2>/dev/null | tail -n 1 | grep -Eo '[0-9]+$' || true)"
    errors="$(grep -Eio 'ERRORS?:[[:space:]]*[0-9]+' "$run_log" 2>/dev/null | tail -n 1 | grep -Eo '[0-9]+$' || true)"

    if [[ $status -ne 0 ]]; then reasons+=("exit code $status"); fi
    if [[ ! -s "$run_log" ]]; then reasons+=("missing or empty simulation output"); fi
    if [[ -z "$checks" ]]; then
        reasons+=("missing check count")
    elif [[ "$checks" != "$expected_checks" ]]; then
        reasons+=("expected $expected_checks checks, got $checks")
    fi
    if [[ -z "$errors" ]]; then
        reasons+=("missing error count")
    elif [[ "$errors" != "0" ]]; then
        reasons+=("reported $errors errors")
    fi
    if grep -Eiq 'FAIL:|TEST: FAILED|TESTS FAILED' "$run_log" 2>/dev/null; then
        reasons+=("failure marker in output")
    fi
    if ! grep -Fq "$marker" "$run_log" 2>/dev/null; then
        reasons+=("missing success marker '$marker'")
    fi

    if [[ -n "$checks" ]]; then
        TOTAL_CHECKS=$((TOTAL_CHECKS + checks))
    fi
    if [[ ${#reasons[@]} -ne 0 ]]; then
        reason="$(IFS='; '; echo "${reasons[*]}")"
        record_suite_failure "$name" "$reason" "$errors"
        if [[ -f "$run_log" ]]; then cat "$run_log"; fi
        return 1
    fi

    PASSED_SUITES=$((PASSED_SUITES + 1))
    echo "PASS: $name checks=$checks errors=0" >> "$SUMMARY_TMP"
    echo "PASS $name ($checks checks)"
    return 0
}

run_suite() {
    local name="$1"
    local top="$2"
    local testbench="$3"
    local marker="$4"
    local expected_checks="$5"
    shift 5
    local vvp_file="$CPU_OUTPUT_DIR/$top.$RUN_ID.vvp"
    local compile_log="$CPU_OUTPUT_DIR/$top.compile.log"
    local run_log="$CPU_OUTPUT_DIR/$top.log"
    local status

    echo "Running $name..."
    if ! iverilog -g2005 -Wall -s "$top" -o "$vvp_file" "$@" "$testbench" \
        > "$compile_log" 2>&1; then
        TOTAL_SUITES=$((TOTAL_SUITES + 1))
        cat "$compile_log"
        record_suite_failure "$name" "compilation failed"
        return
    fi
    if [[ ! -s "$vvp_file" ]]; then
        TOTAL_SUITES=$((TOTAL_SUITES + 1))
        record_suite_failure "$name" "compilation produced no simulation executable"
        return
    fi

    status=0
    vvp "$vvp_file" > "$run_log" 2>&1 || status=$?
    validate_suite_output "$name" "$run_log" "$marker" "$expected_checks" "$status"
}

run_suite "Register file" rv32i_regfile_tb testbench/rv32i_regfile_tb.v \
    "REGFILE TEST: ALL PASSED" 12 rtl/rv32i_regfile.v
run_suite "ALU" rv32i_alu_tb testbench/rv32i_alu_tb.v \
    "ALU TEST: ALL PASSED" 17 rtl/rv32i_alu.v
run_suite "Immediate generator" rv32i_imm_gen_tb testbench/rv32i_imm_gen_tb.v \
    "IMM GEN TEST: ALL PASSED" 15 rtl/rv32i_imm_gen.v
run_suite "Instruction decoder" rv32i_decoder_tb testbench/rv32i_decoder_tb.v \
    "DECODER TEST: ALL PASSED" 58 rtl/rv32i_decoder.v
run_suite "Machine CSRs" rv32i_csr_tb testbench/rv32i_csr_tb.v \
    "CSR TEST: ALL PASSED" 60 rtl/rv32i_csr.v
run_suite "Instruction memory" rv32i_imem_tb testbench/rv32i_imem_tb.v \
    "IMEM TEST: ALL PASSED" 9 rtl/rv32i_imem.v
run_suite "RV32I core" rv32i_core_tb testbench/rv32i_core_tb.v \
    "CORE TEST: ALL PASSED" 58 \
    rtl/rv32i_regfile.v rtl/rv32i_alu.v rtl/rv32i_imm_gen.v \
    rtl/rv32i_decoder.v rtl/rv32i_csr.v rtl/rv32i_imem.v rtl/rv32i_core.v

SOC_RTL=(
    rtl/rv32i_regfile.v rtl/rv32i_alu.v rtl/rv32i_imm_gen.v
    rtl/rv32i_decoder.v rtl/rv32i_csr.v rtl/rv32i_imem.v rtl/rv32i_core.v
    rtl/cpu_soc_adapter.v rtl/mini_soc_cpu.v rtl/mini_soc_bus.v
    rtl/ram.v rtl/gpio.v rtl/timer.v rtl/uart.v rtl/spi.v rtl/irq_controller.v
)
run_suite "CPU SoC integration" cpu_soc_tb testbench/cpu_soc_tb.v \
    "CPU SOC TESTS PASSED" 33 "${SOC_RTL[@]}"
run_suite "Software programs on CPU SoC" rv32i_programs_soc_tb \
    testbench/rv32i_programs_soc_tb.v \
    "RV32I PROGRAMS SOC TESTS PASSED" 43 "${SOC_RTL[@]}"

echo "Running Stage 1-3 legacy regression..."
legacy_status=0
bash scripts/run_all.sh > "$CPU_OUTPUT_DIR/stage1_3_console.log" 2>&1 || legacy_status=$?
legacy_report="$OUTPUT_DIR/results.txt"
if [[ -f "$legacy_report" ]]; then
    cp "$legacy_report" "$CPU_OUTPUT_DIR/stage1_3_regression.log"
else
    : > "$CPU_OUTPUT_DIR/stage1_3_regression.log"
fi

validate_suite_output "GPIO" "$OUTPUT_DIR/gpio_linux_results.txt" \
    "GPIO TEST: ALL PASSED" 3 0
validate_suite_output "RAM" "$OUTPUT_DIR/ram_linux_results.txt" \
    "RAM TEST: ALL PASSED" 4 0
validate_suite_output "Timer" "$OUTPUT_DIR/timer_linux_results.txt" \
    "TIMER TEST: ALL PASSED" 3 0
validate_suite_output "Interrupt Controller" "$OUTPUT_DIR/interrupt_controller_linux_results.txt" \
    "IRQ TEST: ALL PASSED" 40 0
validate_suite_output "Byte Enable" "$OUTPUT_DIR/byte_enable_linux_results.txt" \
    "BYTE ENABLE TEST: ALL PASSED" 42 0
validate_suite_output "UART" "$OUTPUT_DIR/uart_linux_results.txt" \
    "UART TEST: ALL PASSED" 38 0
validate_suite_output "SPI" "$OUTPUT_DIR/spi_linux_results.txt" \
    "SPI TEST: ALL PASSED" 140 0
validate_suite_output "Full Mini SoC" "$OUTPUT_DIR/full_mini_soc_linux_results.txt" \
    "MINI SOC: ALL TESTS PASSED" 135 0

legacy_checks="$(sed -n 's/^Total checks: //p' "$legacy_report" 2>/dev/null | tail -n 1)"
legacy_errors="$(sed -n 's/^Total errors: //p' "$legacy_report" 2>/dev/null | tail -n 1)"
legacy_failed="$(sed -n 's/^Suites failed: //p' "$legacy_report" 2>/dev/null | tail -n 1)"
if [[ $legacy_status -ne 0 ]]; then
    echo "FAIL Stage 1-3 runner: exit code $legacy_status"
    cat "$CPU_OUTPUT_DIR/stage1_3_console.log"
    TOTAL_ERRORS=$((TOTAL_ERRORS + 1))
    SUITE_ERRORS=$((SUITE_ERRORS + 1))
fi
if [[ "$legacy_checks" != "405" || "$legacy_errors" != "0" ||
      "$legacy_failed" != "0" ||
      ! -f "$legacy_report" ]] ||
   ! grep -Fq "LINUX REGRESSION: ALL PASSED" "$legacy_report" 2>/dev/null; then
    echo "FAIL Stage 1-3 summary: expected 405 checks, 0 errors, 0 failed suites"
    echo "FAIL: Stage 1-3 summary checks=${legacy_checks:-missing} errors=${legacy_errors:-missing} failed=${legacy_failed:-missing}" >> "$SUMMARY_TMP"
    TOTAL_ERRORS=$((TOTAL_ERRORS + 1))
    SUITE_ERRORS=$((SUITE_ERRORS + 1))
else
    echo "PASS: Stage 1-3 summary checks=$legacy_checks errors=0" >> "$SUMMARY_TMP"
fi

if [[ $TOTAL_SUITES -ne $EXPECTED_SUITES ]]; then
    echo "FAIL: expected $EXPECTED_SUITES suites, got $TOTAL_SUITES"
    echo "FAIL: expected $EXPECTED_SUITES suites, got $TOTAL_SUITES" >> "$SUMMARY_TMP"
    TOTAL_ERRORS=$((TOTAL_ERRORS + 1))
fi
if [[ $PASSED_SUITES -ne $EXPECTED_SUITES ]]; then
    echo "FAIL: expected $EXPECTED_SUITES passing suites, got $PASSED_SUITES"
    echo "FAIL: expected $EXPECTED_SUITES passing suites, got $PASSED_SUITES" >> "$SUMMARY_TMP"
    TOTAL_ERRORS=$((TOTAL_ERRORS + 1))
fi
if [[ $TOTAL_CHECKS -ne $EXPECTED_CHECKS ]]; then
    echo "FAIL: expected $EXPECTED_CHECKS total checks, got $TOTAL_CHECKS"
    echo "FAIL: expected $EXPECTED_CHECKS total checks, got $TOTAL_CHECKS" >> "$SUMMARY_TMP"
    TOTAL_ERRORS=$((TOTAL_ERRORS + 1))
fi
{
    echo
    echo "Suites passed: $PASSED_SUITES/$TOTAL_SUITES"
    echo "Total checks: $TOTAL_CHECKS"
    echo "Total errors: $TOTAL_ERRORS"
    if [[ $SUITE_ERRORS -eq 0 && $TOTAL_SUITES -eq $EXPECTED_SUITES &&
          $PASSED_SUITES -eq $EXPECTED_SUITES &&
          $TOTAL_CHECKS -eq $EXPECTED_CHECKS && $TOTAL_ERRORS -eq 0 ]]; then
        echo "RV32I CPU AND SOC REGRESSION: ALL PASSED"
    else
        echo "RV32I CPU AND SOC REGRESSION: FAILED"
    fi
} >> "$SUMMARY_TMP"
mv "$SUMMARY_TMP" "$REPORT"
echo "SUMMARY: $PASSED_SUITES/$TOTAL_SUITES suites passed; $TOTAL_CHECKS/$EXPECTED_CHECKS checks; $TOTAL_ERRORS errors"

if [[ $SUITE_ERRORS -ne 0 || $TOTAL_SUITES -ne $EXPECTED_SUITES ||
      $PASSED_SUITES -ne $EXPECTED_SUITES ||
      $TOTAL_CHECKS -ne $EXPECTED_CHECKS ||
      $TOTAL_ERRORS -ne 0 ]]; then
    exit 1
fi
