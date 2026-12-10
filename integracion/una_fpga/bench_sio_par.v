`timescale 1ns/1ps

// bench_sio_par.v
// Simulacion del SoC con el multijugador SIO, diseno A (una FPGA, opcion 2).
// Corre test_sio_par.c (firmware.hex) y muestra lo que el CPU escribe en la UART.
// Para cuando el programa imprime "FIN".
//   make sim_sio_par

module bench_sio_par;

    localparam CLK_HZ = 25_000_000;
    localparam TCK    = 40;            // 25 MHz

    reg  clk = 1'b0;
    reg  resetn = 1'b0;
    wire txd;
    wire dbg_sc, dbg_m2e, dbg_e2m;

    always #(TCK/2) clk = ~clk;

    SOC #(
        .UART_CLK_FREQ(CLK_HZ)
    ) uut (
        .clk(clk),
        .resetn(resetn),
        .LEDS(),
        .RXD(1'b1),
        .TXD(txd),
        .interrupt_request(1'b0),
        .LP_CLK(), .LATCH(), .NOE(), .ROW(), .RGB0(), .RGB1(),
        .data_ps2(1'b1),
        .clk_ps2(1'b1),
        .sio_dbg_sc(dbg_sc),
        .sio_dbg_m2e(dbg_m2e),
        .sio_dbg_e2m(dbg_e2m)
    );

    // lo que el CPU escribe en el registro de datos de la UART (0x00400008)
    // se muestra en pantalla. Los ultimos tres caracteres sirven para ver "FIN".
    reg [23:0] ultimos = 24'd0;
    always @(posedge clk) begin
        if (uut.cs[5] && uut.wr && uut.mem_addr[4:0] == 5'h08) begin
            if (uut.mem_wdata[7:0] != 8'h0D)
                $write("%c", uut.mem_wdata[7:0]);
            ultimos <= {ultimos[15:0], uut.mem_wdata[7:0]};
        end
    end

    reg [1023:0] vcd_path;
    initial begin
        if (!$value$plusargs("VCD=%s", vcd_path))
            vcd_path = "bench_sio_par.vcd";
        $dumpfile(vcd_path);
        // solo lo del enlace, para que el VCD no quede gigante
        $dumpvars(0, bench_sio_par.dbg_sc, bench_sio_par.dbg_m2e, bench_sio_par.dbg_e2m);
        $dumpvars(1, bench_sio_par.uut.sio0);
        $dumpvars(1, bench_sio_par.uut.sio0.sio_p1);
        $dumpvars(1, bench_sio_par.uut.sio0.sio_p2);

        #(TCK*10) resetn = 1'b1;
    end

    initial begin
        wait (ultimos == "FIN");
        #(TCK*100);
        $display("\n[bench] el programa termino en %0.1f ms", $realtime / 1.0e6);
        $finish;
    end

    initial begin
        #400_000_000;
        $display("\n[bench] TIEMPO AGOTADO: el programa no llego a FIN");
        $finish;
    end

endmodule
