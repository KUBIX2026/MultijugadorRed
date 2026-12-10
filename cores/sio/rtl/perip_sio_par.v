`timescale 1ns/1ps

// perip_sio_par.v
// Periferico multijugador SIO para el SoC FemtoRV (diseno A: una sola FPGA, opcion 2).
// El enlace en red es fijo entre la pantalla 1 y la pantalla 2. Adentro hay dos
// perip_sio: el de la pantalla 1 es el maestro y el de la pantalla 2 es el esclavo.
// Los dos se unen por dentro de la FPGA con los mismos tres hilos del protocolo
// (SC, maestro->esclavo y esclavo->maestro). Las pantallas 3 y 4 no usan este periferico.
//
// Base 0x004A0000 (cs[11]). addr[4] elige la pantalla:
//   Pantalla 1 (maestro)          Pantalla 2 (esclavo)
//   0x00 CTRL_P1    (W)           0x10 CTRL_P2    (W)
//   0x04 STATUS_P1  (R)           0x14 STATUS_P2  (R)
//   0x08 TX_DATA_P1 (RW)          0x18 TX_DATA_P2 (RW)
//   0x0C RX_DATA_P1 (R)           0x1C RX_DATA_P2 (R)
// Los bits de cada registro son los mismos de perip_sio.v.
// START solo funciona en CTRL_P1, porque el reloj lo genera el maestro.
//
// Los tres hilos tambien salen a pines (dbg_*) para verlos con el analizador
// logico o el osciloscopio. No hace falta conectarles nada.

module perip_sio_par #(
    parameter CLK_HZ = 50_000_000
)(
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] d_in,
    input  wire        cs,
    input  wire [4:0]  addr,
    input  wire        rd,
    input  wire        wr,
    output wire [31:0] d_out,

    // copias de los hilos del enlace, solo para medir
    output wire        dbg_sc,
    output wire        dbg_m2e,     // maestro -> esclavo
    output wire        dbg_e2m      // esclavo -> maestro
);

    wire cs_p1 = cs & ~addr[4];
    wire cs_p2 = cs &  addr[4];

    wire [31:0] d_out_p1;
    wire [31:0] d_out_p2;

    // hilos del enlace dentro de la FPGA
    wire sc;
    wire m2e;
    wire e2m;

    // la lectura de cada perip_sio es registrada, asi que la seleccion
    // tambien se registra para que coincida con el dato
    reg sel_p2;
    always @(posedge clk) begin
        if (reset)
            sel_p2 <= 1'b0;
        else if (cs)
            sel_p2 <= addr[4];
    end

    assign d_out = sel_p2 ? d_out_p2 : d_out_p1;

    // pantalla 1: maestro
    perip_sio #(
        .IS_MASTER (1),
        .CLK_HZ    (CLK_HZ)
    ) sio_p1 (
        .clk   (clk),
        .reset (reset),
        .d_in  (d_in),
        .cs    (cs_p1),
        .addr  ({1'b0, addr[3:0]}),
        .rd    (rd),
        .wr    (wr),
        .d_out (d_out_p1),
        .sc_o  (sc),
        .sc_i  (1'b1),      // el maestro no lee SC
        .so    (m2e),
        .si    (e2m)
    );

    // pantalla 2: esclavo
    perip_sio #(
        .IS_MASTER (0),
        .CLK_HZ    (CLK_HZ)
    ) sio_p2 (
        .clk   (clk),
        .reset (reset),
        .d_in  (d_in),
        .cs    (cs_p2),
        .addr  ({1'b0, addr[3:0]}),
        .rd    (rd),
        .wr    (wr),
        .d_out (d_out_p2),
        .sc_o  (),          // el esclavo no saca SC
        .sc_i  (sc),
        .so    (e2m),
        .si    (m2e)
    );

    assign dbg_sc  = sc;
    assign dbg_m2e = m2e;
    assign dbg_e2m = e2m;

endmodule
