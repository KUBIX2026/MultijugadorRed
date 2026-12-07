`timescale 1ns/1ps

// sio_timing.v - Temporizacion y sincronizacion del enlace SIO
// Responsable: Cristian Rojas
//
// Todo trabaja con clk_sys. Los eventos de SC se entregan como pulsos de
// un ciclo (F_DOWN y F_UP) que el resto del datapath usa como habilitaciones.
//
// Maestro (IS_MASTER = 1):
//   - Genera SC. Con SC_RUN = 1, SC cambia cada HALF ciclos de clk.
//     SC = f_clk / (2*HALF)  ->  25 MHz / 250 = 100 kHz (Colorlight)
//                              27 MHz / 270 = 100 kHz (Tang Nano, HALF = 135)
//   - Con SC_RUN = 0, SC queda en reposo en alto.
//   - F_DOWN / F_UP salen en el ciclo siguiente a cada cambio de SC.
//
// Esclavo (IS_MASTER = 0):
//   - SC y SI vienen de otra placa (otro reloj): doble flip-flop.
//   - Filtro: un cambio de SC solo se acepta si dura FILTRO ciclos seguidos.
//     Con cables largos, SC tiene rebotes de unos ns que se contarian como
//     flancos extra (se vio en la prueba en placa).
//   - F_DOWN / F_UP salen cuando cambia el SC filtrado.
//   - TIMEOUT: pulso si IN_FRAME = 1 y no hay flancos en TIMEOUT_CYC ciclos.
//
// Las dos:
//   - GAP_OK = 1 cuando SC lleva GAP ciclos quieto en alto (entre tramas).

module sio_timing #(
    parameter IS_MASTER   = 1,
    parameter HALF        = 125,    // medio periodo de SC (maestro)
    parameter FILTRO      = 8,      // ciclos estables para aceptar un cambio (esclavo)
    parameter GAP         = 1000,   // ciclos de SC en alto para GAP_OK
    parameter TIMEOUT_CYC = 2700    // ciclos sin flancos para TIMEOUT (esclavo)
)(
    input  wire clk,
    input  wire rst,

    // desde sio_ctrl
    input  wire sc_run,      // maestro: generar SC
    input  wire in_frame,    // esclavo: hay una trama en curso

    // pines
    output wire sc_o,        // SC hacia la otra placa (maestro)
    input  wire sc_i,        // SC desde la otra placa (esclavo)
    input  wire si,          // SI desde la otra placa

    // hacia sio_ctrl / sio_rx
    output reg  f_down,
    output reg  f_up,
    output wire gap_ok,
    output reg  timeout,
    output wire si_sync
);

    // ------------------------------------------------------------------
    // SI: doble flip-flop (en las dos placas viene de afuera)
    // ------------------------------------------------------------------
    reg [1:0] si_s = 2'b11;
    always @(posedge clk) si_s <= {si_s[0], si};
    assign si_sync = si_s[1];

    // contador de tiempo con SC en alto (para GAP_OK)
    reg [15:0] alto;
    assign gap_ok = (alto >= GAP);

    generate
    if (IS_MASTER) begin : maestro
        // --------------------------------------------------------------
        // Divisor: genera SC
        // --------------------------------------------------------------
        reg        sc = 1'b1;
        reg [15:0] div;
        assign sc_o = sc;

        always @(posedge clk) begin
            f_down  <= 1'b0;
            f_up    <= 1'b0;
            timeout <= 1'b0;
            if (rst) begin
                sc  <= 1'b1;
                div <= 0;
            end else if (sc_run) begin
                if (div == HALF - 1) begin
                    div    <= 0;
                    sc     <= ~sc;
                    f_down <=  sc;      // estaba en 1: es una bajada
                    f_up   <= ~sc;      // estaba en 0: es una subida
                end else
                    div <= div + 1'b1;
            end else begin
                sc  <= 1'b1;            // reposo
                div <= 0;
            end
        end

        always @(posedge clk) begin
            if (rst || !sc || sc_run) alto <= 0;
            else if (!gap_ok)         alto <= alto + 1'b1;
        end

    end else begin : esclavo
        // --------------------------------------------------------------
        // Sincronizador + filtro + deteccion de flancos
        // --------------------------------------------------------------
        reg [1:0] sc_s = 2'b11;
        reg       sc_f = 1'b1;          // SC filtrado
        reg [7:0] estable;               // FILTRO puede llegar a 255
        reg [15:0] quieto;
        assign sc_o = 1'b1;             // el esclavo no maneja SC

        always @(posedge clk) begin
            sc_s    <= {sc_s[0], sc_i};
            f_down  <= 1'b0;
            f_up    <= 1'b0;
            if (rst) begin
                sc_f    <= 1'b1;
                estable <= 0;
            end else if (sc_s[1] == sc_f) begin
                estable <= 0;
            end else if (estable == FILTRO - 1) begin
                estable <= 0;
                sc_f    <= sc_s[1];
                f_down  <=  sc_f;       // pasa de 1 a 0
                f_up    <= ~sc_f;       // pasa de 0 a 1
            end else
                estable <= estable + 1'b1;
        end

        // TIMEOUT: trama empezada y SC quieto demasiado tiempo
        always @(posedge clk) begin
            timeout <= 1'b0;
            if (rst || !in_frame || f_down || f_up)
                quieto <= 0;
            else if (quieto == TIMEOUT_CYC - 1) begin
                quieto  <= 0;
                timeout <= 1'b1;
            end else
                quieto <= quieto + 1'b1;
        end

        always @(posedge clk) begin
            if (rst || !sc_f) alto <= 0;
            else if (!gap_ok) alto <= alto + 1'b1;
        end
    end
    endgenerate

endmodule
