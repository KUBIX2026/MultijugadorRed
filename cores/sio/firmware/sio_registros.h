/* Bloque para pegar en libfemtorv/include/peripheral_registers.h,
 * despues de las definiciones del PS/2. */
/* Multijugador SIO: enlace maestro-esclavo de 32 bits a 100 kHz.
 * Trama: 0xAA | CMD | DATO1 | DATO2. La cabecera 0xAA la pone el hardware.
 * Los offsets son en bytes; usar sio[OFFSET/4].
 *
 * Diseno B (una FPGA por pantalla, perip_sio.v): un solo canal en SIO_BASE.
 * Diseno A (una FPGA, perip_sio_par.v): dos bancos en la misma base,
 *   SIO_P1 = pantalla 1 (maestro) y SIO_P2 = pantalla 2 (esclavo).
 *   La direccion de un registro es SIO_BASE + banco + offset.
 */
#define SIO_BASE        0x004A0000u
#define SIO_CTRL        0x00u   /* W: pulsos, se lee en 0. */
#define SIO_STATUS      0x04u   /* R */
#define SIO_TX_DATA     0x08u   /* RW: [23:16] CMD, [15:8] DATO1, [7:0] DATO2. */
#define SIO_RX_DATA     0x0Cu   /* R: [31:24] 0xAA, [23:16] CMD, [15:8] DATO1, [7:0] DATO2. */

#define SIO_P1          0x00u   /* diseno A: banco de la pantalla 1 (maestro) */
#define SIO_P2          0x10u   /* diseno A: banco de la pantalla 2 (esclavo) */

/* bits de CTRL */
#define SIO_CTRL_START      (1u << 0)   /* solo en el maestro, se ignora si BUSY = 1 */
#define SIO_CTRL_ACK_RX     (1u << 1)   /* baja RX_PENDING y OVERRUN */
#define SIO_CTRL_CLR_ERR    (1u << 2)   /* baja FRAME_ERR y TIMEOUT */

/* bits de STATUS */
#define SIO_ST_BUSY         (1u << 0)
#define SIO_ST_RX_PENDING   (1u << 1)
#define SIO_ST_OVERRUN      (1u << 2)
#define SIO_ST_FRAME_ERR    (1u << 3)
#define SIO_ST_TIMEOUT      (1u << 4)   /* solo el esclavo */
#define SIO_ST_MASTER       (1u << 5)

#define SIO_HEADER          0xAAu

/* comandos del juego (byte CMD) */
#define SIO_CMD_JUGADOR_MAESTRO  0x01u
#define SIO_CMD_JUGADOR_ESCLAVO  0x02u
#define SIO_CMD_PELOTA           0x03u
#define SIO_CMD_EVENTO           0xF0u
#define SIO_CMD_HANDSHAKE        0xF1u
