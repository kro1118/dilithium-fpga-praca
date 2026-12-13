# Testbench cocotb + Verilator dla Keccak1600
#
#   make                              wszystkie testy
#   make COCOTB_TEST_FILTER=test_simple  jeden test
#   make WAVES=1                         przebiegi do dump.fst (np. gtkwave dump.fst)
#   make COCOTB_RANDOM_SEED=1234         powtórzenie konkretnego przebiegu losowego
#   make N_RANDOM=500                    więcej losowych wiadomości
#
# Wymaga: cocotb 2.0.x (pip install -r requirements.txt) i Verilator >= 5.036.

SIM                 ?= verilator
TOPLEVEL_LANG        = verilog
VERILOG_SOURCES      = $(abspath ../Modul/Keccak1600.sv)
COCOTB_TOPLEVEL      = Keccak1600
COCOTB_TEST_MODULES  = test_keccak1600

# Ostrzeżenia lintera nie przerywają kompilacji (WIDTH zgłaszane są w Keccak1600.sv)
EXTRA_ARGS += -Wno-fatal -Wno-WIDTH -Wno-EOFNEWLINE

ifeq ($(WAVES),1)
  EXTRA_ARGS += --trace-fst --trace-structs
endif

N_RANDOM ?= 1000
export N_RANDOM

include $(shell cocotb-config --makefiles)/Makefile.sim

