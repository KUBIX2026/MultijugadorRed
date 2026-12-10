/* Bloque para pegar en libfemtorv/include/femtorv32.h,
 * despues de los prototipos del PS/2. */
/* Multijugador SIO, diseno B (una FPGA por pantalla).
 * Offsets en bytes definidos en peripheral_registers.h. */
typedef struct {
    uint8_t cmd;
    uint8_t d1;
    uint8_t d2;
} sio_trama_t;

extern uint32_t hw_sio_read(uint32_t offset);
extern void     hw_sio_write(uint32_t offset, uint32_t value);
extern int      hw_sio_es_maestro(void);
extern void     hw_sio_cargar(uint8_t cmd, uint8_t d1, uint8_t d2);
extern int      hw_sio_intercambio(void);
extern int      hw_sio_recibir(sio_trama_t *t);
extern int      hw_sio_handshake(uint32_t intentos);
extern void     hw_sio_borrar_errores(void);

/* Multijugador SIO, diseno A (una FPGA, enlace fijo pantalla 1 - pantalla 2).
 * banco = SIO_P1 o SIO_P2. */
extern uint32_t hw_sio_par_read(uint32_t banco, uint32_t offset);
extern void     hw_sio_par_write(uint32_t banco, uint32_t offset, uint32_t value);
extern void     hw_sio_par_cargar(uint32_t banco, uint8_t cmd, uint8_t d1, uint8_t d2);
extern int      hw_sio_par_intercambio(void);
extern int      hw_sio_par_recibir(uint32_t banco, sio_trama_t *t);
extern void     hw_sio_par_borrar_errores(uint32_t banco);
