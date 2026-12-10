# Integración del multijugador SIO al SoC FemtoRV

Tenemos dos diseños porque todavía no se sabe con cuántas FPGAs queda la consola. Los módulos del protocolo (`sio_timing`, `sio_ctrl`, `sio_tx`, `sio_count`, `sio_rx` y `sio_top`) son los mismos en los dos. Lo que cambia es el wrapper, el `SOC.v` y el programa de prueba.

| | Diseño A: una FPGA (opción 2) | Diseño B: varias FPGAs |
|---|---|---|
| Cuándo se usa | Toda la consola en una FPGA con un solo procesador | Cada pantalla en su propia FPGA |
| Wrapper | `cores/sio/rtl/perip_sio_par.v` | `cores/sio/rtl/perip_sio.v` |
| Qué tiene adentro | Dos `sio_top`: maestro (pantalla 1) y esclavo (pantalla 2) | Un `sio_top`, maestro o esclavo según `IS_MASTER` |
| Cables físicos | Ninguno, los hilos van por dentro del chip | 4: SC, SO→SI, SI←SO y GND |
| Pines extra | `sio_dbg_sc`, `sio_dbg_m2e`, `sio_dbg_e2m`, solo para medir | `sio_sc_o`, `sio_sc_i`, `sio_so`, `sio_si` |
| `SOC.v` | `integracion/una_fpga/SOC.v` | `integracion/varias_fpga/SOC.v` |
| Driver | `cores/sio/firmware/hwsio_par.c` | `cores/sio/firmware/hwsio.c` |
| Prueba | `cores/sio/firmware/test_sio_par.c` | `cores/sio/firmware/test_sio.c` (el mismo en las dos FPGAs) |

Las pantallas 3 y 4 no usan el multijugador en ninguno de los dos casos.

## Dirección y chip select

El multijugador está en `0x004A_0000` con `cs[11]`. La ventana `0x0049_0000` (`cs[10]`) ya la tienen los grupos de NES y mouse PS/2, por eso el vector `cs` pasa de 10 a 12 bits. En nuestro `SOC.v` el `cs[10]` queda sin usar, pero no se borra, para que coincida con el SoC final.

Cambios en `SOC.v` respecto al del profesor:

1. `reg [11:0] cs;` en lugar de `reg [9:0] cs;`, y todos los valores del decodificador pasan a 12 bits.
2. `16'h004A: cs = 12'b100000000000;` en el decodificador.
3. `12'b100000000000: mem_rdata = sio_dout;` en el multiplexor de lectura.
4. La instancia del wrapper con `.cs(cs[11])` y `.addr(mem_addr[4:0])`.
5. Los puertos del enlace en el módulo `SOC`.
6. En el diseño B, el parámetro `SIO_MAESTRO`: 1 en la FPGA de la pantalla 1 y 0 en la de la pantalla 2.

El reloj del SIO es el mismo del SoC (`UART_CLK_FREQ`), así que sirve con 25, 27 o 50 MHz sin tocar nada.

## Registros

Diseño B, un canal:

| Dirección | Registro | R/W | Bits |
|---|---|---|---|
| `0x004A_0000` | CTRL | W | `[0]` START, `[1]` ACK_RX, `[2]` CLR_ERR (pulsos, se lee 0) |
| `0x004A_0004` | STATUS | R | `[0]` BUSY, `[1]` RX_PENDING, `[2]` OVERRUN, `[3]` FRAME_ERR, `[4]` TIMEOUT, `[5]` MASTER |
| `0x004A_0008` | TX_DATA | R/W | `[23:16]` CMD, `[15:8]` DATO1, `[7:0]` DATO2 |
| `0x004A_000C` | RX_DATA | R | `[31:24]` 0xAA, `[23:16]` CMD, `[15:8]` DATO1, `[7:0]` DATO2 |

Diseño A, dos bancos con los mismos registros: `0x004A_0000 – 0x004A_000C` para la pantalla 1 (maestro) y `0x004A_0010 – 0x004A_001C` para la pantalla 2 (esclavo). `addr[4]` escoge el banco. START solo funciona en la pantalla 1.

La lectura es registrada, igual que en `perip_ps2.v`.

## Firmware

`sio_registros.h` y `sio_prototipos.h` son los bloques que se pegan en `peripheral_registers.h` y `femtorv32.h` de la librería del profesor. `Makefile_sio.mk` tiene los objetivos `sio_firmware` y `sio_par_firmware` para agregar al `Makefile` de `firmware/c`.

Uso típico en el juego, diseño A:

```c
hw_sio_par_cargar(SIO_P1, SIO_CMD_JUGADOR_MAESTRO, y_paleta1, 0);
hw_sio_par_cargar(SIO_P2, SIO_CMD_JUGADOR_ESCLAVO, y_paleta2, 0);
hw_sio_par_intercambio();
hw_sio_par_recibir(SIO_P1, &t1);   // lo que mandó la pantalla 2
hw_sio_par_recibir(SIO_P2, &t2);   // lo que mandó la pantalla 1
```

## Simulación

Se simuló el SoC completo (CPU FemtoRV, BRAM, UART y el periférico) con el firmware compilado con `riscv64-unknown-elf-gcc`:

- Diseño A (`make sim_sio_par`): 4 intercambios en los dos sentidos, cabecera 0xAA, OVERRUN, ACK_RX y START ignorado en el esclavo. Resultado: 0 fallas. Ver `una_fpga/resultado_sim.txt`.
- Diseño B (`make sim_sio`): dos SoC completos, el maestro a 25 MHz y el esclavo a 27 MHz, cada uno con su UART. Handshake con `hw_sio_handshake()` y 6 intercambios con la respuesta del esclavo un frame después. Resultado: 0 fallas. Ver `varias_fpga/resultado_sim.txt`.

Los dos wrappers sintetizan con `synth_gowin`. El diseño A ocupa unas 560 LUT y el diseño B unas 270.
