`timescale 1ns/1ps

// sio_ctrl.v - Unidad de control del enlace SIO
// Responsable: Dania Pérez
//
// Maquina de estados que maneja el datapath (sio_tx, sio_rx y sio_count).
// Los flancos de SC llegan de sio_timing como pulsos de un ciclo:
//   F_DOWN: se saca un bit por SO   (TX_STEP)
//   F_UP:   se lee un bit de SI     (RX_STEP) y se cuenta (INC_CNT)
//
// Maestro (IS_MASTER = 1):
//   IDLE -> LOAD -> SHIFT -> CHECK -> ACCEPT o ERROR -> IDLE
//   Arranca con START, pero solo si GAP_OK = 1 (la linea lleva un rato quieta).
//
// Esclavo (IS_MASTER = 0):
//   SYNC -> READY -> SHIFT -> CHECK -> ACCEPT -> READY
//                                   -> ERROR  -> SYNC
//   En SYNC espera GAP_OK para no entrar a mitad de una trama.
//   En READY deja cargada la respuesta y espera la primera bajada de SC.
//   Si en SHIFT llega TIMEOUT (SC se quedo quieto) se va a ERROR.
//
// En CHECK la trama ya esta completa en sio_rx, porque RX_STEP del ultimo
// bit se dio en el mismo ciclo en que se paso a CHECK.

module sio_ctrl #(
    parameter IS_MASTER = 1
)(
    input  wire clk,
    input  wire rst,

    input  wire start,        // desde el CPU (solo maestro)
    input  wire gap_ok,       // desde sio_timing
    input  wire f_down,       // desde sio_timing
    input  wire f_up,         // desde sio_timing
    input  wire last,         // desde sio_count (count == 31)
    input  wire frame_ok,     // desde sio_rx
    input  wire timeout,      // desde sio_timing (solo esclavo)

    output wire sc_run,       // hacia sio_timing: generar SC (maestro)
    output wire in_frame,     // hacia sio_timing: hay trama en curso (esclavo)
    output wire ld_tx,        // hacia sio_tx
    output wire tx_step,      // hacia sio_tx
    output wire clr_rx,       // hacia sio_rx
    output wire rx_step,      // hacia sio_rx
    output wire commit,       // hacia sio_rx
    output wire clr_cnt,      // hacia sio_count
    output wire inc_cnt,      // hacia sio_count
    output wire busy,         // hacia el CPU
    output wire frame_error   // pulso: la trama llego mala o hubo TIMEOUT
);

    localparam IDLE   = 3'd0;   // maestro: esperando START
    localparam SYNC   = 3'd1;   // esclavo: esperando GAP_OK
    localparam READY  = 3'd2;   // esclavo: esperando la primera bajada de SC
    localparam LOAD   = 3'd3;   // maestro: carga TX y limpia RX y contador
    localparam SHIFT  = 3'd4;   // 32 bits
    localparam CHECK  = 3'd5;   // revisar cabecera y comando
    localparam ACCEPT = 3'd6;   // guardar la trama
    localparam ERROR  = 3'd7;   // descartar la trama

    reg [2:0] estado;

    // estado inicial y a donde se vuelve despues de una trama
    wire [2:0] inicio = IS_MASTER ? IDLE : SYNC;

    always @(posedge clk) begin
        if (rst)
            estado <= inicio;
        else begin
            case (estado)
                IDLE:   if (start && gap_ok) estado <= LOAD;
                SYNC:   if (gap_ok)          estado <= READY;
                READY:  if (f_down)          estado <= SHIFT;
                LOAD:                        estado <= SHIFT;
                SHIFT:  if (!IS_MASTER && timeout) estado <= ERROR;
                        else if (f_up && last)     estado <= CHECK;
                CHECK:  if (frame_ok) estado <= ACCEPT;
                        else          estado <= ERROR;
                ACCEPT: estado <= IS_MASTER ? IDLE : READY;
                ERROR:  estado <= inicio;
                default: estado <= inicio;
            endcase
        end
    end

    // ---------------- salidas ----------------
    wire en_shift = (estado == SHIFT);
    wire inicio_esclavo = (estado == READY) && f_down;   // empieza la trama

    assign sc_run   = IS_MASTER  && en_shift;
    assign in_frame = !IS_MASTER && en_shift;

    // TX: el maestro carga en LOAD, el esclavo deja la respuesta cargada en READY
    assign ld_tx   = (estado == LOAD) || (estado == READY);
    assign tx_step = f_down && (en_shift || inicio_esclavo);

    // RX y contador
    assign clr_rx  = (estado == LOAD) || inicio_esclavo;
    assign clr_cnt = (estado == LOAD) || inicio_esclavo;
    assign rx_step = f_up && en_shift;
    assign inc_cnt = f_up && en_shift;
    assign commit  = (estado == ACCEPT);

    // ocupado desde que arranca la trama hasta que se guarda o se descarta
    assign busy        = (estado != IDLE) && (estado != SYNC) && (estado != READY);
    assign frame_error = (estado == ERROR);

endmodule
