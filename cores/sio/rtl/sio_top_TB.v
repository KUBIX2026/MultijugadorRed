`timescale 1ns/1ps

// sio_top_TB.v - Testbench del enlace SIO completo
// Responsable: Cristian Rojas
//
// Conecta dos sio_top como en la prueba en placa: maestro en la Colorlight
// (25 MHz) y esclavo en la Tang Nano (27 MHz), cada uno con su reloj.
// Revisa que las tramas lleguen bien en los dos sentidos, RX_PENDING y
// ACK_RX, OVERRUN, una trama con comando malo (FRAME_ERROR), ruido en SC
// y un cable que se suelta (TIMEOUT).
//
//   make sim TARGET=sio_top OBJS="sio_top.v sio_timing.v sio_ctrl.v sio_tx.v sio_rx.v sio_count.v"

module sio_top_TB;

    reg clk25 = 0, clk27 = 0;
    always #20    clk25 = ~clk25;   // Colorlight
    always #18.52 clk27 = ~clk27;   // Tang Nano

    reg rst = 1;

    // ---------------- maestro ----------------
    reg         m_start = 0, m_ack = 0;
    reg  [23:0] m_tx = 0;
    wire        m_busy, m_ferr, m_to, m_pend, m_ovr, sc, m_so;
    wire [31:0] m_rx;

    // ---------------- esclavo ----------------
    reg         e_ack = 0;
    reg  [23:0] e_tx = 0;
    wire        e_busy, e_ferr, e_to, e_pend, e_ovr, e_sco, e_so;
    wire [31:0] e_rx;

    // ---------------- cable ----------------
    reg ruido = 0, pico = 0, suelto = 0;
    always @(negedge sc) if (ruido) begin #300 pico = 1; #20 pico = 0; end
    wire sc_cable = suelto ? 1'b1 : (sc ^ pico);

    sio_top #(.IS_MASTER(1), .CLK_HZ(25_000_000)) maestro (
        .clk(clk25), .rst(rst),
        .start(m_start), .tx_data(m_tx), .ack_rx(m_ack),
        .busy(m_busy), .frame_error(m_ferr), .timeout(m_to),
        .rx_frame(m_rx), .rx_pending(m_pend), .overrun(m_ovr),
        .sc_o(sc), .sc_i(1'b1), .so(m_so), .si(e_so)
    );

    sio_top #(.IS_MASTER(0), .CLK_HZ(27_000_000)) esclavo (
        .clk(clk27), .rst(rst),
        .start(1'b0), .tx_data(e_tx), .ack_rx(e_ack),
        .busy(e_busy), .frame_error(e_ferr), .timeout(e_to),
        .rx_frame(e_rx), .rx_pending(e_pend), .overrun(e_ovr),
        .sc_o(e_sco), .sc_i(sc_cable), .so(e_so), .si(m_so)
    );

    // contadores de errores
    integer m_nerr = 0, e_nerr = 0, e_nto = 0;
    always @(posedge clk25) if (m_ferr) m_nerr = m_nerr + 1;
    always @(posedge clk27) begin
        if (e_ferr) e_nerr = e_nerr + 1;
        if (e_to)   e_nto  = e_nto + 1;
    end

    integer fallas = 0;
    task revisar(input cond, input [8*60-1:0] msg);
        begin
            if (cond) $display("  ok    %0s", msg);
            else begin $display("  FALLA %0s", msg); fallas = fallas + 1; end
        end
    endtask

    // el maestro manda una trama y espera a que termine
    task trama(input [23:0] dm, input [23:0] de);
        begin
            m_tx = dm; e_tx = de;
            #50000;                                  // linea quieta (GAP)
            @(negedge clk25) m_start = 1;
            wait (m_busy);
            @(negedge clk25) m_start = 0;
            wait (!m_busy);
            #20000;                                  // que el esclavo termine
        end
    endtask

    task leer_m; begin @(negedge clk25) m_ack = 1; @(negedge clk25) m_ack = 0; end endtask
    task leer_e; begin @(negedge clk27) e_ack = 1; @(negedge clk27) e_ack = 0; end endtask

    initial begin
        $dumpfile("sio_top_TB.vcd");
        $dumpvars(1, sio_top_TB);

        #500 rst = 0;

        $display("\n1. Reposo");
        #1000;
        revisar(sc == 1'b1 && m_so == 1'b1 && e_so == 1'b1, "SC, SO y SI en alto");
        revisar(!m_busy && !m_pend && !e_pend, "sin tramas pendientes");

        $display("\n2. Primera trama");
        trama(24'h01_12_34, 24'h02_00_01);
        revisar(e_pend && e_rx == 32'hAA011234, "el esclavo recibe AA 01 12 34");
        revisar(m_pend && m_rx == 32'hAA020001, "el maestro recibe AA 02 00 01");
        revisar(m_nerr == 0 && e_nerr == 0, "sin errores");

        $display("\n3. ACK_RX");
        leer_m; leer_e;
        revisar(!m_pend && !e_pend, "ACK_RX baja RX_PENDING en los dos");

        $display("\n4. Varias tramas seguidas");
        trama(24'h01_00_10, 24'h02_00_00); leer_m; leer_e;
        trama(24'h03_50_60, 24'h02_00_01); leer_m; leer_e;
        trama(24'hF1_00_FF, 24'hF1_00_FF);
        revisar(e_rx == 32'hAAF100FF && m_rx == 32'hAAF100FF, "handshake F1 en los dos sentidos");
        revisar(m_nerr == 0 && e_nerr == 0, "sin errores en 4 tramas");
        leer_m; leer_e;

        $display("\n5. OVERRUN (el CPU no lee)");
        trama(24'h01_00_01, 24'h02_00_00);
        trama(24'h01_00_02, 24'h02_00_00);
        revisar(m_ovr && e_ovr, "OVERRUN en los dos");
        revisar(e_rx == 32'hAA010002, "se queda la trama mas nueva");
        leer_m; leer_e;
        revisar(!m_ovr && !e_ovr, "ACK_RX borra OVERRUN");

        $display("\n6. Comando que no existe");
        trama(24'h77_00_00, 24'h02_00_00);
        revisar(e_nerr == 1 && !e_pend, "el esclavo da FRAME_ERROR y no la guarda");
        revisar(e_rx == 32'hAA010002, "RX_FRAME del esclavo no cambia");
        revisar(m_pend && m_nerr == 0, "el maestro si recibe la respuesta");
        leer_m;

        $display("\n7. Ruido en SC");
        ruido = 1;
        trama(24'h01_AB_CD, 24'h02_00_01);
        ruido = 0;
        revisar(e_rx == 32'hAA01ABCD && e_nerr == 1, "el filtro ignora el rebote");
        leer_m; leer_e;

        $display("\n8. Cable suelto a mitad de trama");
        m_tx = 24'h01_00_33;
        #50000;
        @(negedge clk25) m_start = 1;
        @(negedge clk25) m_start = 0;
        #150000;                                    // unos 15 bits
        suelto = 1;
        wait (!m_busy);
        #200000;
        revisar(e_nto == 1, "el esclavo da TIMEOUT");
        revisar(e_nerr == 2 && !e_pend, "la trama cortada se descarta");
        suelto = 0;
        leer_m;

        $display("\n9. Se recupera despues del TIMEOUT");
        trama(24'h01_00_44, 24'h02_00_00);
        revisar(e_pend && e_rx == 32'hAA010044, "la siguiente trama llega bien");

        $display("\n=============================================");
        $display(" RESULTADO: %0d fallas", fallas);
        $display("=============================================\n");
        $finish;
    end

endmodule
