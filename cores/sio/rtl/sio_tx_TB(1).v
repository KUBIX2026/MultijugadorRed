`timescale 1ns/1ps

// sio_tx_TB.v - Testbench de sio_tx.v
// Responsable: Isaías Gallardo
//
// Revisa: SO en reposo despues de reset y de LD_TX, que la trama salga
// completa por SO con el MSB primero (0xAA, comando, dato 1, dato 2),
// que TX_STEP gane sobre LD_TX (caso del esclavo) y que una carga nueva
// reemplace la anterior.
//
//   make sim TARGET=sio_tx

module sio_tx_TB;

    reg clk = 0;
    always #20 clk = ~clk;

    reg rst = 1, ld_tx = 0, tx_step = 0;
    reg [23:0] tx_data = 0;
    wire so;

    sio_tx dut (
        .clk(clk), .rst(rst), .ld_tx(ld_tx), .tx_step(tx_step),
        .tx_data(tx_data), .so(so)
    );

    integer fallas = 0;
    task revisar(input cond, input [8*60-1:0] msg);
        begin
            if (cond) $display("  ok    %0s", msg);
            else begin $display("  FALLA %0s", msg); fallas = fallas + 1; end
        end
    endtask

    task cargar(input [23:0] d);
        begin
            @(negedge clk) begin tx_data = d; ld_tx = 1; end
            @(negedge clk) ld_tx = 0;
        end
    endtask

    // da n pulsos de TX_STEP y arma lo que salio por SO
    reg [31:0] salida;
    task sacar(input integer n);
        integer i;
        begin
            salida = 0;
            for (i = 0; i < n; i = i + 1) begin
                @(negedge clk) tx_step = 1;
                @(negedge clk) tx_step = 0;
                salida = {salida[30:0], so};
                repeat (2) @(negedge clk);
            end
        end
    endtask

    initial begin
        $dumpfile("sio_tx_TB.vcd");
        $dumpvars(0, sio_tx_TB);

        repeat (2) @(negedge clk);
        rst = 0;

        $display("\n1. Reposo");
        revisar(so == 1'b1, "despues de reset SO = 1");

        $display("\n2. Carga");
        cargar(24'h01_12_34);
        revisar(so == 1'b1, "despues de LD_TX SO sigue en 1");
        revisar(dut.tx_shift == 32'hAA011234, "el registro tiene {0xAA, TX_DATA}");

        $display("\n3. Trama completa por SO");
        sacar(32);
        revisar(salida == 32'hAA011234, "salio AA 01 12 34 con el MSB primero");
        revisar(salida[31:24] == 8'hAA, "los primeros 8 bits son la cabecera");

        $display("\n4. Otra trama");
        cargar(24'hF1_00_FF);
        sacar(32);
        revisar(salida == 32'hAAF100FF, "salio AA F1 00 FF");

        $display("\n5. TX_STEP gana sobre LD_TX (esclavo en READY)");
        cargar(24'h02_00_01);
        @(negedge clk) begin ld_tx = 1; tx_step = 1; end
        @(negedge clk) begin ld_tx = 1; tx_step = 0; end
        revisar(so == 1'b1, "el primer bit (1 de 0xAA) salio");
        ld_tx = 0;
        sacar(31);
        revisar({1'b1, salida[30:0]} == 32'hAA020001, "salio AA 02 00 01 completa");

        $display("\n6. Una carga nueva reemplaza la anterior");
        cargar(24'h03_55_55);
        cargar(24'h03_0A_0B);
        sacar(32);
        revisar(salida == 32'hAA030A0B, "salio la ultima carga");

        $display("\n7. Dato con 0xAA no cambia la cabecera");
        cargar(24'h01_AA_AA);
        sacar(32);
        revisar(salida == 32'hAA01AAAA, "salio AA 01 AA AA");

        $display("\n=============================================");
        $display(" RESULTADO: %0d fallas", fallas);
        $display("=============================================\n");
        $finish;
    end

endmodule
