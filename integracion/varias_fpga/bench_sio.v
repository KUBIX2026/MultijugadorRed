`timescale 1ns/1ps

// bench_sio.v
// Simulacion del multijugador SIO, diseno B (una FPGA por pantalla).
// Hay dos SoC completos, cada uno con su CPU, su reloj y su UART:
//   FPGA 1: maestro a 25 MHz
//   FPGA 2: esclavo a 27 MHz
// Los dos corren el mismo test_sio.c (firmware.hex). Se unen con SC, SO y SI
// como los cables entre placas. La salida de cada UART se decodifica aparte
// y se muestra con [M] o [E] al principio, como si fueran dos terminales.
//   make sim_sio

module bench_sio;

    localparam CLK_M = 25_000_000;
    localparam CLK_E = 27_000_000;
    localparam BAUD  = 57600;          // el de perip_uart en SOC.v
    localparam real BIT_NS = 1.0e9 / BAUD;

    reg clk_m = 1'b0;
    reg clk_e = 1'b0;
    reg resetn = 1'b0;

    always #20     clk_m = ~clk_m;     // 25 MHz
    always #18.518 clk_e = ~clk_e;     // 27 MHz

    wire txd_m, txd_e;

    // cables entre las dos placas
    wire sc;          // maestro -> esclavo
    wire m2e;         // SO maestro -> SI esclavo
    wire e2m;         // SO esclavo -> SI maestro

    SOC #(
        .UART_CLK_FREQ(CLK_M),
        .SIO_MAESTRO(1)
    ) fpga_m (
        .clk(clk_m), .resetn(resetn), .LEDS(),
        .RXD(1'b1), .TXD(txd_m), .interrupt_request(1'b0),
        .LP_CLK(), .LATCH(), .NOE(), .ROW(), .RGB0(), .RGB1(),
        .data_ps2(1'b1), .clk_ps2(1'b1),
        .sio_sc_o(sc), .sio_sc_i(1'b1), .sio_so(m2e), .sio_si(e2m)
    );

    SOC #(
        .UART_CLK_FREQ(CLK_E),
        .SIO_MAESTRO(0)
    ) fpga_e (
        .clk(clk_e), .resetn(resetn), .LEDS(),
        .RXD(1'b1), .TXD(txd_e), .interrupt_request(1'b0),
        .LP_CLK(), .LATCH(), .NOE(), .ROW(), .RGB0(), .RGB1(),
        .data_ps2(1'b1), .clk_ps2(1'b1),
        .sio_sc_o(), .sio_sc_i(sc), .sio_so(e2m), .sio_si(m2e)
    );

    // ---------------- lector de UART, uno por FPGA ----------------
    reg fin_m = 1'b0;

    task automatic leer_uart;
        input        es_maestro;
        reg   [7:0]  c;
        reg   [8*120-1:0] linea;
        integer      n, i;
        begin
            linea = 0;
            n = 0;
            forever begin
                if (es_maestro) @(negedge txd_m); else @(negedge txd_e);
                #(BIT_NS * 1.5);
                for (i = 0; i < 8; i = i + 1) begin
                    c[i] = es_maestro ? txd_m : txd_e;
                    #(BIT_NS);
                end
                if (c == 8'h0A) begin
                    if (n > 0) begin
                        if (es_maestro) $display("[M] %0s", linea);
                        else            $display("[E] %0s", linea);
                    end
                    if (es_maestro && linea[23:0] == "FIN")
                        fin_m = 1'b1;
                    linea = 0;
                    n = 0;
                end else if (c != 8'h0D) begin
                    linea = {linea[8*119-1:0], c};
                    n = n + 1;
                end
            end
        end
    endtask

    initial leer_uart(1);
    initial leer_uart(0);

    reg [1023:0] vcd_path;
    initial begin
        if (!$value$plusargs("VCD=%s", vcd_path))
            vcd_path = "bench_sio.vcd";
        $dumpfile(vcd_path);
        $dumpvars(0, bench_sio.sc, bench_sio.m2e, bench_sio.e2m);
        $dumpvars(1, bench_sio.fpga_m.sio0);
        $dumpvars(1, bench_sio.fpga_e.sio0);

        #400 resetn = 1'b1;
    end

    initial begin
        wait (fin_m);
        #1000;
        $display("[bench] el maestro termino en %0.1f ms", $realtime / 1.0e6);
        $finish;
    end

    initial begin
        #600_000_000;
        $display("[bench] TIEMPO AGOTADO: el maestro no llego a FIN");
        $finish;
    end

endmodule
