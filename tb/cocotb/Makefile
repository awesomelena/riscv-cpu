# cocotb cache verification
#
#   make                  -> test the harness against the pass-through contract reference 
#   make CACHE=real       -> test rtl/cache.sv (the actual cache)
#   make CACHE=real WAVES=1 -> also dump waves_cache.vcd

SIM            = icarus
TOPLEVEL_LANG  = verilog
TOPLEVEL       = tb_cache_top
MODULE         = test_cache

REPO := $(abspath $(CURDIR)/../..)

ifeq ($(CACHE),real)
  CACHE_SRC = $(wildcard $(REPO)/rtl/policy_*.sv) $(REPO)/rtl/cache.sv
else
  CACHE_SRC = $(CURDIR)/cache_passthrough.sv
endif

VERILOG_SOURCES = $(CACHE_SRC) \
                  $(REPO)/rtl/backing_mem.sv \
                  $(CURDIR)/tb_cache_top.sv

ifeq ($(WAVES),1)
  PLUSARGS += +waves
endif

# cache geometry knobs (iso-capacity 2-way: make CACHE=real WAYS=2 SETS=64)
SETS ?= 128
WAYS ?= 1
WB   ?= 0
COMPILE_ARGS += -P tb_cache_top.SETS=$(SETS) -P tb_cache_top.WAYS=$(WAYS) -P tb_cache_top.WRITE_BACK=$(WB)

SIM_BUILD = sim_build_$(if $(filter real,$(CACHE)),real,pass)_$(WAYS)w_$(SETS)s_wb$(WB)

include $(shell cocotb-config --makefiles)/Makefile.sim
