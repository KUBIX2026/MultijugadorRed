# Objetivos para agregar al final de firmware/c/Makefile
# ---------------- multijugador SIO ----------------
#   make sio_firmware        diseno B: una FPGA por pantalla (perip_sio.v)
#   make sio_par_firmware    diseno A: una FPGA con las dos pantallas (perip_sio_par.v)
SIO_BUILD_DIR ?= build/sio
SIO_CFLAGS = $(PS2_CFLAGS)

.PHONY: sio_firmware sio_par_firmware

sio_firmware: test_sio.c sio_start.S sio_linker.ld libfemtorv/hwsio.c libfemtorv/print.c libfemtorv/uart.S libfemtorv/include/peripheral_registers.h libfemtorv/include/femtorv32.h
	mkdir -p "$(SIO_BUILD_DIR)"
	$(CC) $(SIO_CFLAGS) -c test_sio.c -o "$(SIO_BUILD_DIR)/test_sio.o"
	$(CC) $(SIO_CFLAGS) -c libfemtorv/hwsio.c -o "$(SIO_BUILD_DIR)/hwsio.o"
	$(CC) $(SIO_CFLAGS) -c libfemtorv/print.c -o "$(SIO_BUILD_DIR)/print.o"
	$(AS) -march=rv32i -mabi=ilp32 -o "$(SIO_BUILD_DIR)/sio_start.o" sio_start.S
	$(AS) -march=rv32i -mabi=ilp32 -Ilibfemtorv -o "$(SIO_BUILD_DIR)/uart.o" libfemtorv/uart.S
	$(LD) -m elf32lriscv --no-relax --gc-sections --print-memory-usage -T sio_linker.ld -Map "$(SIO_BUILD_DIR)/sio.map" -o "$(SIO_BUILD_DIR)/sio.elf" "$(SIO_BUILD_DIR)/sio_start.o" "$(SIO_BUILD_DIR)/test_sio.o" "$(SIO_BUILD_DIR)/hwsio.o" "$(SIO_BUILD_DIR)/print.o" "$(SIO_BUILD_DIR)/uart.o"
	$(OBJDUMP) -d "$(SIO_BUILD_DIR)/sio.elf" > "$(SIO_BUILD_DIR)/sio.lst"
	../firmware_words_src/firmware_words "$(SIO_BUILD_DIR)/sio.elf" -ram 4096 -max_addr 4096 -out "$(SIO_BUILD_DIR)/firmware.hex"
	cp "$(SIO_BUILD_DIR)/firmware.hex" ../../rtl/firmware.hex

sio_par_firmware: test_sio_par.c sio_start.S sio_linker.ld libfemtorv/hwsio_par.c libfemtorv/print.c libfemtorv/uart.S libfemtorv/include/peripheral_registers.h libfemtorv/include/femtorv32.h
	mkdir -p "$(SIO_BUILD_DIR)_par"
	$(CC) $(SIO_CFLAGS) -c test_sio_par.c -o "$(SIO_BUILD_DIR)_par/test_sio_par.o"
	$(CC) $(SIO_CFLAGS) -c libfemtorv/hwsio_par.c -o "$(SIO_BUILD_DIR)_par/hwsio_par.o"
	$(CC) $(SIO_CFLAGS) -c libfemtorv/print.c -o "$(SIO_BUILD_DIR)_par/print.o"
	$(AS) -march=rv32i -mabi=ilp32 -o "$(SIO_BUILD_DIR)_par/sio_start.o" sio_start.S
	$(AS) -march=rv32i -mabi=ilp32 -Ilibfemtorv -o "$(SIO_BUILD_DIR)_par/uart.o" libfemtorv/uart.S
	$(LD) -m elf32lriscv --no-relax --gc-sections --print-memory-usage -T sio_linker.ld -Map "$(SIO_BUILD_DIR)_par/sio_par.map" -o "$(SIO_BUILD_DIR)_par/sio_par.elf" "$(SIO_BUILD_DIR)_par/sio_start.o" "$(SIO_BUILD_DIR)_par/test_sio_par.o" "$(SIO_BUILD_DIR)_par/hwsio_par.o" "$(SIO_BUILD_DIR)_par/print.o" "$(SIO_BUILD_DIR)_par/uart.o"
	$(OBJDUMP) -d "$(SIO_BUILD_DIR)_par/sio_par.elf" > "$(SIO_BUILD_DIR)_par/sio_par.lst"
	../firmware_words_src/firmware_words "$(SIO_BUILD_DIR)_par/sio_par.elf" -ram 4096 -max_addr 4096 -out "$(SIO_BUILD_DIR)_par/firmware.hex"
	cp "$(SIO_BUILD_DIR)_par/firmware.hex" ../../rtl/firmware.hex
