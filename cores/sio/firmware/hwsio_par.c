#include <femtorv32.h>
#include "include/peripheral_registers.h"

/* Driver del multijugador SIO, diseno A: una sola FPGA (opcion 2).
 * El enlace es fijo entre la pantalla 1 (maestro, banco SIO_P1) y la
 * pantalla 2 (esclavo, banco SIO_P2). Los dos bancos estan en SIO_BASE. */

/* banco: SIO_P1 o SIO_P2. offset: SIO_CTRL, SIO_STATUS, SIO_TX_DATA o SIO_RX_DATA.
 * Los dos van en bytes y se dividen entre 4 porque el puntero es de 32 bits. */
uint32_t hw_sio_par_read(uint32_t banco, uint32_t offset)
{
    volatile uint32_t *sio = (volatile uint32_t *)SIO_BASE;

    return sio[(banco + offset) / 4];
}

void hw_sio_par_write(uint32_t banco, uint32_t offset, uint32_t value)
{
    volatile uint32_t *sio = (volatile uint32_t *)SIO_BASE;

    sio[(banco + offset) / 4] = value;
}

/* Deja lista la trama que manda esa pantalla en el proximo intercambio. */
void hw_sio_par_cargar(uint32_t banco, uint8_t cmd, uint8_t d1, uint8_t d2)
{
    hw_sio_par_write(banco, SIO_TX_DATA,
                     ((uint32_t)cmd << 16) | ((uint32_t)d1 << 8) | d2);
}

/* Un intercambio completo: la pantalla 1 manda su trama a la 2 y al mismo
 * tiempo recibe la de la 2. Solo el maestro (pantalla 1) puede dar START.
 * Despues se espera tambien al esclavo, que termina unos ciclos mas tarde
 * porque filtra y sincroniza SC. Devuelve 1 si las dos tramas llegaron bien. */
int hw_sio_par_intercambio(void)
{
    while (hw_sio_par_read(SIO_P1, SIO_STATUS) & SIO_ST_BUSY)
        ;
    hw_sio_par_write(SIO_P1, SIO_CTRL, SIO_CTRL_START);
    while (hw_sio_par_read(SIO_P1, SIO_STATUS) & SIO_ST_BUSY)
        ;
    while (hw_sio_par_read(SIO_P2, SIO_STATUS) & SIO_ST_BUSY)
        ;

    if (hw_sio_par_read(SIO_P1, SIO_STATUS) & SIO_ST_FRAME_ERR)
        return 0;
    if (hw_sio_par_read(SIO_P2, SIO_STATUS) & SIO_ST_FRAME_ERR)
        return 0;
    return 1;
}

/* Devuelve 1 y llena t si ese banco tiene una trama valida sin leer,
 * y manda ACK_RX. Devuelve 0 si no hay nada nuevo. */
int hw_sio_par_recibir(uint32_t banco, sio_trama_t *t)
{
    uint32_t rx;

    if (!(hw_sio_par_read(banco, SIO_STATUS) & SIO_ST_RX_PENDING))
        return 0;

    rx = hw_sio_par_read(banco, SIO_RX_DATA);
    t->cmd = (uint8_t)(rx >> 16);
    t->d1  = (uint8_t)(rx >> 8);
    t->d2  = (uint8_t)rx;

    hw_sio_par_write(banco, SIO_CTRL, SIO_CTRL_ACK_RX);
    return 1;
}

void hw_sio_par_borrar_errores(uint32_t banco)
{
    hw_sio_par_write(banco, SIO_CTRL, SIO_CTRL_CLR_ERR);
}
