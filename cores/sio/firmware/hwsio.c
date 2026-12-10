#include <femtorv32.h>
#include "include/peripheral_registers.h"

/* Driver del multijugador SIO, diseno B: una FPGA por pantalla.
 * Cada FPGA tiene un solo canal en SIO_BASE. Si la FPGA es el maestro o el
 * esclavo lo decide el hardware (parametro IS_MASTER) y se lee en STATUS.MASTER. */

/* offset: SIO_CTRL, SIO_STATUS, SIO_TX_DATA o SIO_RX_DATA, en bytes.
 * Se divide entre 4 porque el puntero avanza de a palabras de 32 bits. */
uint32_t hw_sio_read(uint32_t offset)
{
    volatile uint32_t *sio = (volatile uint32_t *)SIO_BASE;

    return sio[offset / 4];
}

void hw_sio_write(uint32_t offset, uint32_t value)
{
    volatile uint32_t *sio = (volatile uint32_t *)SIO_BASE;

    sio[offset / 4] = value;
}

int hw_sio_es_maestro(void)
{
    return (hw_sio_read(SIO_STATUS) & SIO_ST_MASTER) != 0;
}

/* Deja lista la trama que se manda en el proximo intercambio.
 * En el esclavo esto es la respuesta: sale cuando el maestro mande reloj. */
void hw_sio_cargar(uint8_t cmd, uint8_t d1, uint8_t d2)
{
    hw_sio_write(SIO_TX_DATA, ((uint32_t)cmd << 16) | ((uint32_t)d1 << 8) | d2);
}

/* Solo el maestro: manda START y espera a que termine la trama
 * (40 us de GAP + 32 bits a 100 kHz, unos 0,36 ms).
 * En el esclavo no hace nada y devuelve 0. */
int hw_sio_intercambio(void)
{
    if (!hw_sio_es_maestro())
        return 0;

    while (hw_sio_read(SIO_STATUS) & SIO_ST_BUSY)
        ;
    hw_sio_write(SIO_CTRL, SIO_CTRL_START);
    while (hw_sio_read(SIO_STATUS) & SIO_ST_BUSY)
        ;
    return 1;
}

/* Devuelve 1 y llena t si hay una trama valida sin leer. Despues de leerla
 * manda ACK_RX para bajar RX_PENDING. Devuelve 0 si no hay nada nuevo. */
int hw_sio_recibir(sio_trama_t *t)
{
    uint32_t rx;

    if (!(hw_sio_read(SIO_STATUS) & SIO_ST_RX_PENDING))
        return 0;

    rx = hw_sio_read(SIO_RX_DATA);
    t->cmd = (uint8_t)(rx >> 16);
    t->d1  = (uint8_t)(rx >> 8);
    t->d2  = (uint8_t)rx;

    hw_sio_write(SIO_CTRL, SIO_CTRL_ACK_RX);
    return 1;
}

/* Solo el maestro: manda 0xF1 0xFF 0xEE hasta que el esclavo responda lo mismo.
 * Devuelve 1 si hubo respuesta y 0 si se acabaron los intentos (cable suelto
 * o esclavo apagado). Al final borra los FRAME_ERR de los intentos fallidos,
 * que son normales si el esclavo arranco despues. */
int hw_sio_handshake(uint32_t intentos)
{
    sio_trama_t t;
    uint32_t i;

    hw_sio_cargar(SIO_CMD_HANDSHAKE, 0xFF, 0xEE);

    for (i = 0; i < intentos; i++) {
        hw_sio_intercambio();
        if (hw_sio_recibir(&t) && t.cmd == SIO_CMD_HANDSHAKE &&
            t.d1 == 0xFF && t.d2 == 0xEE) {
            hw_sio_borrar_errores();
            return 1;
        }
    }
    return 0;
}

void hw_sio_borrar_errores(void)
{
    hw_sio_write(SIO_CTRL, SIO_CTRL_CLR_ERR);
}
