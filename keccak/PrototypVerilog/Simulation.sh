#!/bin/bash

set -e

# Default names
SNAPSHOT_NAME="Sim"
PRJ_FILE="sources.prj"
SYNTH_TCL="run_synth.tcl"

LANGUAGE=""
GUI_MODE=false
SYNTH_MODE=false

TESTBENCH=""
SIM_TOP="testbench"  # Default top module name for simulation
DUT_TOP=""           # Top module name for synthesis
MODULES=()

# Help / Usage function
usage() {
    echo "Usage: $0 [Options]"
    echo "Options:"
    echo "  -vhdl | -verilog | -sv  Language of the design modules (required)"
    echo "  -m <files...>           List of module files to test/synthesize"
    echo "  -tb <file>              Testbench file (only needed for simulation)"
    echo "  -sim-top <name>         Name of the top module in simulation (default: 'testbench')"
    echo "  -dut-top <name>         Name of the top module for synthesis (required with --synth)"
    echo "  --gui                   Run simulation in Vivado GUI (requires -tb)"
    echo "  --synth                 Run synthesis and generate reports (does NOT require -tb)"
    echo ""
    echo "Examples:"
    echo "  # Synthesis only (no testbench needed):"
    echo "  $0 -sv -m src/Dec.sv src/Enc.sv -dut-top Dec --synth"
    echo ""
    echo "  # Simulation only:"
    echo "  $0 -sv -m src/Dec.sv src/Enc.sv -tb sim/tb_Dec.sv -sim-top tb_Dec --gui"
    echo ""
    echo "  # Both synthesis and simulation:"
    echo "  $0 -sv -m src/Dec.sv src/Enc.sv -tb sim/tb_Dec.sv -sim-top tb_Dec -dut-top Dec --synth --gui"
    exit 1
}

# Determine if simulation is requested
# (simulation runs when GUI mode is on, or when no --synth-only scenario)
SIMULATE=false

# Argument parsing
while [[ $# -gt 0 ]]; do
    case "$1" in
        -vhdl)               LANGUAGE="vhdl";    shift ;;
        -verilog)            LANGUAGE="verilog"; shift ;;
        -sv|-systemverilog)  LANGUAGE="sv";      shift ;;
        --gui)               GUI_MODE=true;      shift ;;
        --synth)             SYNTH_MODE=true;    shift ;;
        -tb)                 TESTBENCH="$2";     shift 2 ;;
        -sim-top)            SIM_TOP="$2";       shift 2 ;;
        -dut-top)            DUT_TOP="$2";       shift 2 ;;
        -m)
            shift
            while [[ $# -gt 0 && ! "$1" =~ ^- ]]; do
                MODULES+=("$1")
                shift
            done
            ;;
        -h|--help) usage ;;
        *) echo "Unknown parameter: $1"; usage ;;
    esac
done

# Figure out if we need to run simulation
# Simulation is needed when: a testbench is provided, or GUI mode is on,
# or synth mode is NOT on (default behavior = simulate)
if [[ -n "$TESTBENCH" || "$GUI_MODE" == true || "$SYNTH_MODE" == false ]]; then
    SIMULATE=true
fi

# ── Validation ──────────────────────────────────────────────

if [[ -z "$LANGUAGE" ]]; then
    echo "ERROR: Please provide the language: '-verilog', '-vhdl', or '-sv'"
    exit 1
fi

if [[ ${#MODULES[@]} -eq 0 ]]; then
    echo "ERROR: No modules provided. Use the '-m' flag."
    exit 1
fi

# Testbench is required ONLY for simulation, NOT for synthesis
if [[ "$SIMULATE" == true && -z "$TESTBENCH" ]]; then
    echo "ERROR: Simulation requires a testbench. Use the '-tb' flag."
    echo "       (If you only want synthesis, use '--synth' without '--gui' and without '-tb')"
    exit 1
fi

if [[ "$SYNTH_MODE" == true && -z "$DUT_TOP" ]]; then
    echo "ERROR: Synthesis mode (--synth) requires a top module name. Use the '-dut-top' flag."
    exit 1
fi

# ── Clean up old files ──────────────────────────────────────

echo "  Removing old files..."
rm -rf xsim.dir *.log *.jou *.pb $PRJ_FILE $SYNTH_TCL synth_utilization.rpt synth_timing.rpt

# ── SYNTHESIS (if enabled) ──────────────────────────────────
# Synthesis uses ONLY the design modules — NO testbench.

if [[ "$SYNTH_MODE" == true ]]; then
    echo "======================================================"
    echo "  Starting synthesis for module: $DUT_TOP"
    echo "  Design files: ${MODULES[*]}"
    echo "======================================================"

    # Create TCL script for Vivado
    cat <<EOF > $SYNTH_TCL
set_param general.maxThreads 8
EOF

    if [[ "$LANGUAGE" == "vhdl" ]]; then
        echo "read_vhdl { ${MODULES[*]} }" >> $SYNTH_TCL
    elif [[ "$LANGUAGE" == "sv" ]]; then
        echo "read_verilog -sv { ${MODULES[*]} }" >> $SYNTH_TCL
    else
        echo "read_verilog { ${MODULES[*]} }" >> $SYNTH_TCL
    fi

    cat <<EOF >> $SYNTH_TCL
synth_design -top $DUT_TOP -mode out_of_context
report_utilization -file synth_utilization.rpt
report_timing_summary -file synth_timing.rpt
EOF

    echo "  Running Vivado in batch mode for synthesis..."
    vivado -mode batch -source $SYNTH_TCL -notrace

    echo "======================================================"
    echo "  Synthesis completed!"
    echo "  Utilization report: synth_utilization.rpt"
    echo "  Timing report:      synth_timing.rpt"
    echo "======================================================"
fi

# ── SIMULATION (if needed) ──────────────────────────────────
# Simulation requires the testbench — but only runs when appropriate.

if [[ "$SIMULATE" == true ]]; then
    echo "======================================================"
    echo "  Preparing simulation..."
    echo "  Testbench: $TESTBENCH"
    echo "  Sim top:   $SIM_TOP"
    echo "======================================================"

    # Generate project file (.prj) for simulation
    echo "  Generating $PRJ_FILE..."
    for mod in "${MODULES[@]}"; do
        if [[ "$LANGUAGE" == "vhdl" ]]; then
            echo "vhdl work $mod" >> $PRJ_FILE
        elif [[ "$LANGUAGE" == "sv" ]]; then
            echo "sv work $mod" >> $PRJ_FILE
        else
            echo "verilog work $mod" >> $PRJ_FILE
        fi
    done

    # Add testbench to .prj (recognize language by extension)
    tb_ext="${TESTBENCH##*.}"
    if [[ "$tb_ext" == "vhd" || "$tb_ext" == "vhdl" ]]; then
        echo "vhdl work $TESTBENCH" >> $PRJ_FILE
    elif [[ "$tb_ext" == "v" ]]; then
        echo "verilog work $TESTBENCH" >> $PRJ_FILE
    else
        echo "sv work $TESTBENCH" >> $PRJ_FILE  # SystemVerilog by default (.sv)
    fi

    # Compilation and Elaboration
    echo "  Compiling and elaborating (xelab)..."
    xelab -prj $PRJ_FILE -debug typical -top $SIM_TOP -snapshot $SNAPSHOT_NAME

    # Run simulation
    if [[ "$GUI_MODE" == true ]]; then
        echo "  Starting Vivado GUI for simulation..."
        xsim $SNAPSHOT_NAME -gui
    else
        echo "  Running simulation in console..."
        xsim $SNAPSHOT_NAME -R
    fi
fi

# ── Done ────────────────────────────────────────────────────

if [[ "$SYNTH_MODE" == false && "$SIMULATE" == false ]]; then
    echo "Nothing to do. Use '--synth' and/or '--gui' / '-tb'."
    exit 1
fi

echo "  All done."