# Objetivos para agregar al final de rtl/Makefile del SoC.
# Antes de simular, copiar integracion/una_fpga/SOC.v como rtl/SOC_una_fpga.v
# e integracion/varias_fpga/SOC.v como rtl/SOC_varias_fpga.v, junto con los bench.
# ---------------- multijugador SIO ----------------
#   make sim_sio_par   diseno A: una FPGA, perip_sio_par.v, SOC_una_fpga.v
#   make sim_sio       diseno B: dos FPGAs, perip_sio.v, SOC_varias_fpga.v
SIO_DIR  = cores/sio
SIO_OBJS = sio_timing.v sio_ctrl.v sio_tx.v sio_count.v sio_rx.v sio_top.v perip_sio.v perip_sio_par.v
SIO_SRC  = $(addprefix $(SIO_DIR)/,$(SIO_OBJS))
SIO_COMUNES = $(filter-out SOC.v,$(COMM_OBJS)) $(SIO_SRC)
SIM_SIO_DIR ?= $(BUILD_DIR)/sim_sio

.PHONY: sim_sio_par sim_sio

sim_sio_par:
	$(MAKE) -C ../firmware/c sio_par_firmware
	mkdir -p "$(SIM_SIO_DIR)"
	iverilog -g2012 -s bench_sio_par -o "$(SIM_SIO_DIR)/sim_sio_par" bench_sio_par.v SOC_una_fpga.v $(SIO_COMUNES)
	vvp "$(SIM_SIO_DIR)/sim_sio_par" +VCD=$(SIM_SIO_DIR)/bench_sio_par.vcd

sim_sio:
	$(MAKE) -C ../firmware/c sio_firmware
	mkdir -p "$(SIM_SIO_DIR)"
	iverilog -g2012 -s bench_sio -o "$(SIM_SIO_DIR)/sim_sio" bench_sio.v SOC_varias_fpga.v $(SIO_COMUNES)
	vvp "$(SIM_SIO_DIR)/sim_sio" +VCD=$(SIM_SIO_DIR)/bench_sio.vcd
