// ============================================================================
// sio_rx.v  -  Recepción y validación de tramas SIO (KUBIX - MultijugadorRed)
// Responsable: Julián Gómez
// ----------------------------------------------------------------------------
// Trama de 32 bits (4 bytes), MSB primero:
//   [31:24] Cabecera (0xAA)
//   [23:16] Comando
//   [15:8]  Dato 1
//   [7:0]   Dato 2
//
// Alineación de trama: el receptor NO busca 0xAA en el flujo de bits. La trama
// empieza siempre después del GAP (SC en reposo alto durante T_GAP) y el
// contador recibe exactamente 32 bits. Por eso un dato que valga 0xAA (p. ej.
// coordenada 170) nunca se confunde con la cabecera: la cabecera se reconoce
// por su POSICIÓN, no por su valor. La cabecera y el comando sirven para
// detectar tramas desalineadas o con basura.
//
// Funcionamiento:
//   - Registro SIPO (rx_shift): en cada pulso de rx_step (F_UP de SC, dado por
//     la FSM) se desplaza a la izquierda y entra si_bit por el bit 0.
//   - cab_ok / cmd_ok son combinacionales sobre rx_shift; la FSM los
//     evalúa en el estado CHECK, después del último bit.
//   - commit (estado ACCEPT) copia la trama en rx_frame SOLO si es válida.
//     Si es inválida, rx_frame conserva el resultado anterior.
//   - rx_pending = 1: hay una trama aceptada que el CPU no ha leído. El CPU la
//     libera con ack_rx.
//   - overrun = 1: llegó una trama válida nueva con rx_pending = 1 (el CPU no
//     alcanzó a leer la anterior). Es "pegajoso": se borra con ack_rx. Se
//     guarda la trama MÁS NUEVA (en un juego interesa el estado más reciente).
//
// Todo es síncrono a clk (clk_sys local). si_bit debe venir YA sincronizado
// (doble flip-flop en sio_timing.v).
// ============================================================================
`timescale 1ns/1ps
module sio_rx #(
    parameter [7:0] HEADER = 8'hAA
)(
    input  wire        clk,
    input  wire        rst,        // reset síncrono, activo en alto

    // Desde la unidad de control (sio_ctrl)
    input  wire        clr_rx,     // limpia el registro de desplazamiento
    input  wire        rx_step,    // habilitación de 1 ciclo en cada F_UP
    input  wire        commit,     // guardar trama (estado ACCEPT)

    // Desde sio_timing (línea SI sincronizada)
    input  wire        si_bit,

    // Desde el CPU / bus
    input  wire        ack_rx,     // el CPU leyó la trama -> baja rx_pending

    // Hacia la unidad de control
    output wire        cab_ok,     // cabecera == HEADER
    output wire        cmd_ok,     // comando reconocido
    output wire        frame_ok,   // cab_ok & cmd_ok

    // Hacia el CPU / bus
    output reg  [31:0] rx_frame,   // {0xAA, cmd, d1, d2} de la última trama aceptada
    output reg         rx_pending, // hay trama nueva sin leer
    output reg         overrun,    // se perdió una trama sin leer

    // Campos de la trama aceptada
    output wire [7:0]  rx_cmd,
    output wire [7:0]  rx_d1,
    output wire [7:0]  rx_d2,

    // Registro crudo (depuración / testbench)
    output reg  [31:0] rx_shift
);

    // ---------------- Campos del registro de entrada ----------------
    wire [7:0] cab_in = rx_shift[31:24];
    wire [7:0] cmd_in = rx_shift[23:16];

    // ---------------- Comparadores ----------------
    assign cab_ok = (cab_in == HEADER);

    // Comandos definidos en el protocolo (Protocolo.md / tabla de Pong)
    assign cmd_ok = (cmd_in == 8'h01) |   // Jugador maestro
                    (cmd_in == 8'h02) |   // Polling jugador esclavo
                    (cmd_in == 8'h03) |   // Pelota / objetos compartidos
                    (cmd_in == 8'hF0) |   // Eventos / control de pantallas
                    (cmd_in == 8'hF1);    // Handshake

    assign frame_ok = cab_ok & cmd_ok;

    wire do_commit = commit & frame_ok;   // protección: nunca guardar basura

    // ---------------- Registro SIPO ----------------
    always @(posedge clk) begin
        if (rst || clr_rx)
            rx_shift <= 32'd0;
        else if (rx_step)
            rx_shift <= {rx_shift[30:0], si_bit};
    end

    // ---------------- Trama aceptada y banderas ----------------
    always @(posedge clk) begin
        if (rst) begin
            rx_frame   <= 32'd0;
            rx_pending <= 1'b0;
            overrun    <= 1'b0;
        end else begin
            if (do_commit)
                rx_frame <= rx_shift;

            // rx_pending: commit tiene prioridad sobre ack en el mismo ciclo
            if (do_commit)
                rx_pending <= 1'b1;
            else if (ack_rx)
                rx_pending <= 1'b0;

            // overrun: llega trama válida y la anterior no se leyó
            if (do_commit && rx_pending && !ack_rx)
                overrun <= 1'b1;
            else if (ack_rx)
                overrun <= 1'b0;
        end
    end

    assign rx_cmd = rx_frame[23:16];
    assign rx_d1  = rx_frame[15:8];
    assign rx_d2  = rx_frame[7:0];

endmodule
