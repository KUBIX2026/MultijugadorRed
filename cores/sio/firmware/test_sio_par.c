#include <femtostdlib.h>
#include "libfemtorv/include/peripheral_registers.h"

/* Prueba del multijugador SIO, diseno A (una FPGA, opcion 2).
 * La pantalla 1 (maestro) y la pantalla 2 (esclavo) estan en la misma FPGA.
 * En cada intercambio las dos cargan una trama distinta y se revisa que
 * cada una reciba exactamente la de la otra. Todo sale por la UART. */

static int fallas = 0;

static void imprimir_trama(const sio_trama_t *t)
{
    print_hex_digits(t->cmd, 2);
    print_string(" ");
    print_hex_digits(t->d1, 2);
    print_string(" ");
    print_hex_digits(t->d2, 2);
}

static void revisar(int ok, const char *texto)
{
    print_string(texto);
    if (ok) {
        print_string(": OK\r\n");
    } else {
        print_string(": FALLA\r\n");
        fallas++;
    }
}

int main(void)
{
    sio_trama_t t1, t2;
    uint32_t st1, st2;
    int i, llego1, llego2;

    print_string("\r\nSIO una FPGA: pantalla 1 (maestro) <-> pantalla 2 (esclavo)\r\n");

    hw_sio_par_write(SIO_P1, SIO_CTRL, SIO_CTRL_ACK_RX | SIO_CTRL_CLR_ERR);
    hw_sio_par_write(SIO_P2, SIO_CTRL, SIO_CTRL_ACK_RX | SIO_CTRL_CLR_ERR);

    st1 = hw_sio_par_read(SIO_P1, SIO_STATUS);
    st2 = hw_sio_par_read(SIO_P2, SIO_STATUS);
    revisar((st1 & SIO_ST_MASTER) && !(st2 & SIO_ST_MASTER), "roles (P1 maestro, P2 esclavo)");

    /* 1. intercambios normales */
    for (i = 0; i < 4; i++) {
        hw_sio_par_cargar(SIO_P1, SIO_CMD_JUGADOR_MAESTRO, (uint8_t)i, (uint8_t)(0x10 + i));
        hw_sio_par_cargar(SIO_P2, SIO_CMD_JUGADOR_ESCLAVO, (uint8_t)(0x80 + i), (uint8_t)(0x20 + i));

        revisar(hw_sio_par_intercambio(), "intercambio sin error de trama");

        llego1 = hw_sio_par_recibir(SIO_P1, &t1);
        llego2 = hw_sio_par_recibir(SIO_P2, &t2);

        print_string("  P1 recibio ");
        imprimir_trama(&t1);
        print_string(" | P2 recibio ");
        imprimir_trama(&t2);
        print_string("\r\n");

        revisar(llego1 && t1.cmd == SIO_CMD_JUGADOR_ESCLAVO &&
                t1.d1 == 0x80 + i && t1.d2 == 0x20 + i, "  P1 tiene la trama de P2");
        revisar(llego2 && t2.cmd == SIO_CMD_JUGADOR_MAESTRO &&
                t2.d1 == i && t2.d2 == 0x10 + i, "  P2 tiene la trama de P1");
    }

    /* 2. RX_DATA trae la cabecera 0xAA que pone el hardware */
    hw_sio_par_intercambio();
    revisar((hw_sio_par_read(SIO_P2, SIO_RX_DATA) >> 24) == SIO_HEADER, "cabecera 0xAA en RX_DATA");
    hw_sio_par_write(SIO_P1, SIO_CTRL, SIO_CTRL_ACK_RX);
    hw_sio_par_write(SIO_P2, SIO_CTRL, SIO_CTRL_ACK_RX);

    /* 3. OVERRUN: dos tramas sin leer en P2 */
    hw_sio_par_cargar(SIO_P1, SIO_CMD_PELOTA, 0x11, 0x11);
    hw_sio_par_intercambio();
    hw_sio_par_cargar(SIO_P1, SIO_CMD_PELOTA, 0x22, 0x22);
    hw_sio_par_intercambio();
    st2 = hw_sio_par_read(SIO_P2, SIO_STATUS);
    revisar((st2 & SIO_ST_OVERRUN) && (st2 & SIO_ST_RX_PENDING), "OVERRUN si no se lee a tiempo");
    hw_sio_par_recibir(SIO_P2, &t2);
    revisar(t2.d1 == 0x22, "se guarda la trama mas nueva");
    st2 = hw_sio_par_read(SIO_P2, SIO_STATUS);
    revisar(!(st2 & (SIO_ST_OVERRUN | SIO_ST_RX_PENDING)), "ACK_RX baja OVERRUN y RX_PENDING");
    hw_sio_par_write(SIO_P1, SIO_CTRL, SIO_CTRL_ACK_RX);

    /* 4. START en el esclavo no hace nada */
    hw_sio_par_write(SIO_P2, SIO_CTRL, SIO_CTRL_START);
    st1 = hw_sio_par_read(SIO_P1, SIO_STATUS);
    st2 = hw_sio_par_read(SIO_P2, SIO_STATUS);
    revisar(!(st1 & SIO_ST_BUSY) && !(st2 & SIO_ST_BUSY), "START en P2 se ignora");

    print_string("fallas: ");
    print_hex_digits(fallas, 2);
    print_string("\r\nFIN\r\n");

    for (;;)
        ;
}
