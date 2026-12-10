#include <femtostdlib.h>
#include "libfemtorv/include/peripheral_registers.h"

/* Prueba del multijugador SIO, diseno B (una FPGA por pantalla).
 * El mismo programa va en las dos FPGAs. Cada una lee STATUS.MASTER para
 * saber que le toca hacer:
 *  - esclavo: espera tramas y responde con DATO1 + 1. Al handshake responde
 *    con otro handshake.
 *  - maestro: hace el handshake y despues manda 6 tramas. Como el esclavo
 *    responde con lo que tenia cargado, la respuesta a la trama i llega en
 *    el intercambio i + 1 (un frame de retraso). */

#define INTENTOS_HANDSHAKE 50

static void imprimir_trama(const sio_trama_t *t)
{
    print_hex_digits(t->cmd, 2);
    print_string(" ");
    print_hex_digits(t->d1, 2);
    print_string(" ");
    print_hex_digits(t->d2, 2);
}

static void esclavo(void)
{
    sio_trama_t t;

    /* primero se carga la respuesta y despues se imprime: la UART es lenta
     * y el maestro puede empezar a mandar reloj mientras tanto */
    hw_sio_cargar(SIO_CMD_HANDSHAKE, 0xFF, 0xEE);
    print_string("\r\nSIO esclavo listo\r\n");

    for (;;) {
        if (!hw_sio_recibir(&t))
            continue;

        if (t.cmd == SIO_CMD_HANDSHAKE)
            hw_sio_cargar(SIO_CMD_HANDSHAKE, 0xFF, 0xEE);
        else
            hw_sio_cargar(SIO_CMD_JUGADOR_ESCLAVO, (uint8_t)(t.d1 + 1), t.d2);
    }
}

static void maestro(void)
{
    sio_trama_t t;
    int i, conectado, fallas = 0;

    conectado = hw_sio_handshake(INTENTOS_HANDSHAKE);

    print_string("\r\nSIO maestro\r\n");
    if (!conectado) {
        print_string("handshake: sin respuesta, revisar cables\r\n");
        for (;;)
            ;
    }
    print_string("handshake: OK\r\n");

    for (i = 0; i < 6; i++) {
        hw_sio_cargar(SIO_CMD_JUGADOR_MAESTRO, (uint8_t)(0x10 + i), 0x55);
        hw_sio_intercambio();

        print_string("envio 01 ");
        print_hex_digits(0x10 + i, 2);
        print_string(" 55 | recibo ");
        if (!hw_sio_recibir(&t)) {
            print_string("nada: FALLA\r\n");
            fallas++;
            continue;
        }
        imprimir_trama(&t);

        /* en el intercambio 0 todavia llega el ultimo handshake */
        if (i == 0) {
            if (t.cmd == SIO_CMD_HANDSHAKE) {
                print_string(" (handshake anterior): OK\r\n");
            } else {
                print_string(": FALLA\r\n");
                fallas++;
            }
        } else if (t.cmd == SIO_CMD_JUGADOR_ESCLAVO && t.d1 == 0x10 + i && t.d2 == 0x55) {
            print_string(": OK\r\n");
        } else {
            print_string(": FALLA\r\n");
            fallas++;
        }
    }

    if (hw_sio_read(SIO_STATUS) & SIO_ST_FRAME_ERR) {
        print_string("FRAME_ERR encendido: FALLA\r\n");
        fallas++;
    }

    print_string("fallas: ");
    print_hex_digits(fallas, 2);
    print_string("\r\nFIN\r\n");

    for (;;)
        ;
}

int main(void)
{
    hw_sio_write(SIO_CTRL, SIO_CTRL_ACK_RX | SIO_CTRL_CLR_ERR);

    if (hw_sio_es_maestro())
        maestro();
    else
        esclavo();

    return 0;
}
