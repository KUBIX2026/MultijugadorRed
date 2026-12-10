`timescale 1ns/1ps

// sio_top.v - Enlace SIO completo (control + datapath)
// Responsable: Cristian Rojas
//
// Une los cinco modulos del enlace, igual que en el datapath:
//   CONTROL:  sio_timing (SC, sincronizadores, filtro, GAP, TIMEOUT)
//             sio_ctrl   (FSM maestro / esclavo)
//   DATAPATH: sio_tx     (registro de 32 bits que sale por SO)
//             sio_rx     (registro de 32 bits que entra por SI y se valida)
//             sio_count  (cuenta los 32 bits, LAST)
//
// Se pone un sio_top por FPGA. IS_MASTER dice si la placa es maestro o
// esclavo. perip_sio.v lo conecta al bus del procesador.
//
// Como todavia no sabemos que FPGA va a tener la consola, todos los tiempos
// se calculan a partir de CLK_HZ (frecuencia del reloj de la placa). Solo
// hay que cambiar ese numero, por ejemplo:
//   Colorlight  -> sio_top #(.IS_MASTER(1), .CLK_HZ(25_000_000))
//   Tang Nano   -> sio_top #(.IS_MASTER(0), .CLK_HZ(27_000_000))
//
//   HALF        = CLK_HZ / 200 000   SC de 100 kHz
//   FILTRO      = CLK_HZ / 3 000 000 unos 330 ns de filtro en SC
//   GAP         = 40 us en el maestro, 20 us en el esclavo (el esclavo
//                 necesita menos para estar listo antes que el maestro)
//   TIMEOUT_CYC = CLK_HZ / 10 000    100 us sin flancos (20 medios periodos)

module sio_top #(
    parameter IS_MASTER = 1,
    parameter CLK_HZ    = 25_000_000
)(
    input  wire        clk,
    input  wire        rst,

    // hacia / desde el procesador (registros CSR)
    input  wire        start,        // solo maestro
    input  wire [23:0] tx_data,      // comando, dato 1, dato 2
    input  wire        ack_rx,       // el CPU ya leyo la trama
    output wire        busy,
    output wire        frame_error,  // pulso
    output wire        timeout,      // pulso
    output wire [31:0] rx_frame,
    output wire        rx_pending,
    output wire        overrun,

    // pines hacia la otra FPGA
    output wire        sc_o,         // maestro: SC sale
    input  wire        sc_i,         // esclavo: SC entra
    output wire        so,
    input  wire        si
);

    // tiempos en ciclos de reloj
    localparam HALF        = CLK_HZ / 200_000;
    localparam FILTRO      = (CLK_HZ / 3_000_000 > 0) ? CLK_HZ / 3_000_000 : 1;
    localparam GAP         = IS_MASTER ? CLK_HZ / 25_000 : CLK_HZ / 50_000;
    localparam TIMEOUT_CYC = CLK_HZ / 10_000;

    // senales entre bloques (mismos nombres del datapath)
    wire f_down, f_up, gap_ok, si_sync;
    wire sc_run, in_frame;
    wire ld_tx, tx_step;
    wire clr_rx, rx_step, commit, frame_ok;
    wire clr_cnt, inc_cnt, last;

    // ---------------- CONTROL ----------------
    sio_timing #(
        .IS_MASTER(IS_MASTER), .HALF(HALF), .FILTRO(FILTRO),
        .GAP(GAP), .TIMEOUT_CYC(TIMEOUT_CYC)
    ) u_timing (
        .clk(clk), .rst(rst),
        .sc_run(sc_run), .in_frame(in_frame),
        .sc_o(sc_o), .sc_i(sc_i), .si(si),
        .f_down(f_down), .f_up(f_up), .gap_ok(gap_ok),
        .timeout(timeout), .si_sync(si_sync)
    );

    sio_ctrl #(.IS_MASTER(IS_MASTER)) u_ctrl (
        .clk(clk), .rst(rst),
        .start(start), .gap_ok(gap_ok), .f_down(f_down), .f_up(f_up),
        .last(last), .frame_ok(frame_ok), .timeout(timeout),
        .sc_run(sc_run), .in_frame(in_frame),
        .ld_tx(ld_tx), .tx_step(tx_step),
        .clr_rx(clr_rx), .rx_step(rx_step), .commit(commit),
        .clr_cnt(clr_cnt), .inc_cnt(inc_cnt),
        .busy(busy), .frame_error(frame_error)
    );

    // ---------------- DATAPATH ----------------
    sio_tx u_tx (
        .clk(clk), .rst(rst),
        .ld_tx(ld_tx), .tx_step(tx_step), .tx_data(tx_data),
        .so(so)
    );

    sio_rx u_rx (
        .clk(clk), .rst(rst),
        .clr_rx(clr_rx), .rx_step(rx_step), .commit(commit),
        .si_bit(si_sync), .ack_rx(ack_rx),
        .cab_ok(), .cmd_ok(), .frame_ok(frame_ok),
        .rx_frame(rx_frame), .rx_pending(rx_pending), .overrun(overrun),
        .rx_cmd(), .rx_d1(), .rx_d2(), .rx_shift()
    );

    sio_count u_count (
        .clk(clk), .rst(rst),
        .clr_cnt(clr_cnt), .inc_cnt(inc_cnt),
        .count(), .last(last)
    );

endmodule
