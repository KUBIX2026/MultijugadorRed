`timescale 1ns/1ps

// sio_count_TB.v - Testbench de sio_count.v
// Responsable: Isaías Gallardo
//
// Revisa: reset, que cuente con INC_CNT, que no cuente sin INC_CNT,
// que LAST salga solo en 31, que de la vuelta a 0 y que CLR_CNT gane.
//
//   make sim TARGET=sio_count

module sio_count_TB;

    reg clk = 0;
    always #20 clk = ~clk;

    reg rst = 1, clr_cnt = 0, inc_cnt = 0;
    wire [4:0] count;
    wire last;

    sio_count dut (
        .clk(clk), .rst(rst), .clr_cnt(clr_cnt), .inc_cnt(inc_cnt),
        .count(count), .last(last)
    );

    integer fallas = 0;
    task revisar(input cond, input [8*60-1:0] msg);
        begin
            if (cond) $display("  ok    %0s", msg);
            else begin $display("  FALLA %0s", msg); fallas = fallas + 1; end
        end
    endtask

    // n pulsos de INC_CNT separados
    task contar(input integer n);
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) begin
                @(negedge clk) inc_cnt = 1;
                @(negedge clk) inc_cnt = 0;
                @(negedge clk);
            end
        end
    endtask

    integer veces_last;
    always @(posedge clk) if (last && inc_cnt) veces_last = veces_last + 1;

    initial begin
        $dumpfile("sio_count_TB.vcd");
        $dumpvars(0, sio_count_TB);
        veces_last = 0;

        repeat (2) @(negedge clk);
        rst = 0;

        $display("\n1. Reset");
        revisar(count == 0 && !last, "count = 0 y LAST = 0");

        $display("\n2. Sin INC_CNT no cuenta");
        repeat (10) @(negedge clk);
        revisar(count == 0, "count sigue en 0");

        $display("\n3. Cuenta hasta 30");
        contar(30);
        revisar(count == 30 && !last, "count = 30 y LAST = 0");

        $display("\n4. LAST en 31");
        contar(1);
        revisar(count == 31 && last, "count = 31 y LAST = 1");

        $display("\n5. Con el bit 32 vuelve a 0");
        contar(1);
        revisar(count == 0 && !last, "count = 0 y LAST = 0");
        revisar(veces_last == 1, "LAST coincidio con un solo INC_CNT (el bit 32)");

        $display("\n6. CLR_CNT");
        contar(12);
        @(negedge clk) clr_cnt = 1;
        @(negedge clk) clr_cnt = 0;
        revisar(count == 0, "CLR_CNT vuelve a 0");

        $display("\n7. CLR_CNT gana si llega con INC_CNT");
        contar(5);
        @(negedge clk) begin clr_cnt = 1; inc_cnt = 1; end
        @(negedge clk) begin clr_cnt = 0; inc_cnt = 0; end
        revisar(count == 0, "count = 0");

        $display("\n8. Reset en medio de la cuenta");
        contar(7);
        @(negedge clk) rst = 1;
        @(negedge clk) rst = 0;
        revisar(count == 0, "reset vuelve a 0");

        $display("\n=============================================");
        $display(" RESULTADO: %0d fallas", fallas);
        $display("=============================================\n");
        $finish;
    end

endmodule
