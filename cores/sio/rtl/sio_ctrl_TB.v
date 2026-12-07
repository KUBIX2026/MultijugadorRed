`timescale 1ns/1ps

// sio_ctrl_TB.v - Testbench de sio_ctrl.v
// Responsable: Dania Pérez
//
// Prueba la maquina de estados sola. El testbench hace de sio_timing
// (pulsos F_DOWN / F_UP, GAP_OK, TIMEOUT), de sio_count (cuenta INC_CNT y
// saca LAST) y de sio_rx (FRAME_OK). Se revisa el maestro y el esclavo:
//   que el maestro no arranque sin GAP_OK, LOAD, los 32 bits, ACCEPT y ERROR,
//   que el esclavo espere GAP_OK, deje la respuesta cargada en READY,
//   arranque con la primera bajada de SC y vuelva a SYNC con TIMEOUT.
//
//   make sim TARGET=sio_ctrl

module sio_ctrl_TB;

    reg clk = 0;
    always #20 clk = ~clk;          // 25 MHz

    reg rst = 1;

    // ---------------- maestro ----------------
    reg  m_start = 0, m_gap = 0, m_fd = 0, m_fu = 0, m_ok = 0;
    wire m_last;
    wire m_sc_run, m_in_frame, m_ld, m_txs, m_clr_rx, m_rxs, m_commit;
    wire m_clr_cnt, m_inc, m_busy, m_ferr;

    sio_ctrl #(.IS_MASTER(1)) maestro (
        .clk(clk), .rst(rst),
        .start(m_start), .gap_ok(m_gap), .f_down(m_fd), .f_up(m_fu),
        .last(m_last), .frame_ok(m_ok), .timeout(1'b0),
        .sc_run(m_sc_run), .in_frame(m_in_frame), .ld_tx(m_ld), .tx_step(m_txs),
        .clr_rx(m_clr_rx), .rx_step(m_rxs), .commit(m_commit),
        .clr_cnt(m_clr_cnt), .inc_cnt(m_inc), .busy(m_busy), .frame_error(m_ferr)
    );

    // ---------------- esclavo ----------------
    reg  e_start = 0, e_gap = 0, e_fd = 0, e_fu = 0, e_ok = 0, e_to = 0;
    wire e_last;
    wire e_sc_run, e_in_frame, e_ld, e_txs, e_clr_rx, e_rxs, e_commit;
    wire e_clr_cnt, e_inc, e_busy, e_ferr;

    sio_ctrl #(.IS_MASTER(0)) esclavo (
        .clk(clk), .rst(rst),
        .start(e_start), .gap_ok(e_gap), .f_down(e_fd), .f_up(e_fu),
        .last(e_last), .frame_ok(e_ok), .timeout(e_to),
        .sc_run(e_sc_run), .in_frame(e_in_frame), .ld_tx(e_ld), .tx_step(e_txs),
        .clr_rx(e_clr_rx), .rx_step(e_rxs), .commit(e_commit),
        .clr_cnt(e_clr_cnt), .inc_cnt(e_inc), .busy(e_busy), .frame_error(e_ferr)
    );

    // ---------------- contadores (hacen de sio_count) ----------------
    reg [4:0] m_cnt = 0, e_cnt = 0;
    always @(posedge clk) begin
        if (m_clr_cnt) m_cnt <= 0; else if (m_inc) m_cnt <= m_cnt + 1'b1;
        if (e_clr_cnt) e_cnt <= 0; else if (e_inc) e_cnt <= e_cnt + 1'b1;
    end
    assign m_last = (m_cnt == 5'd31);
    assign e_last = (e_cnt == 5'd31);

    // ---------------- conteo de pulsos de salida ----------------
    integer m_nld, m_ntx, m_nrx, m_ninc, m_nclr, m_ncom, m_nerr;
    integer e_nld, e_ntx, e_nrx, e_ninc, e_nclr, e_ncom, e_nerr;
    always @(posedge clk) begin
        if (m_ld)     m_nld  = m_nld  + 1;
        if (m_txs)    m_ntx  = m_ntx  + 1;
        if (m_rxs)    m_nrx  = m_nrx  + 1;
        if (m_inc)    m_ninc = m_ninc + 1;
        if (m_clr_rx) m_nclr = m_nclr + 1;
        if (m_commit) m_ncom = m_ncom + 1;
        if (m_ferr)   m_nerr = m_nerr + 1;
        if (e_txs)    e_ntx  = e_ntx  + 1;
        if (e_rxs)    e_nrx  = e_nrx  + 1;
        if (e_inc)    e_ninc = e_ninc + 1;
        if (e_clr_rx) e_nclr = e_nclr + 1;
        if (e_commit) e_ncom = e_ncom + 1;
        if (e_ferr)   e_nerr = e_nerr + 1;
    end

    task limpiar;
        begin
            m_nld = 0; m_ntx = 0; m_nrx = 0; m_ninc = 0; m_nclr = 0; m_ncom = 0; m_nerr = 0;
            e_nld = 0; e_ntx = 0; e_nrx = 0; e_ninc = 0; e_nclr = 0; e_ncom = 0; e_nerr = 0;
        end
    endtask

    integer fallas = 0;
    task revisar(input cond, input [8*60-1:0] msg);
        begin
            if (cond) $display("  ok    %0s", msg);
            else begin $display("  FALLA %0s", msg); fallas = fallas + 1; end
        end
    endtask

    // pulsos de un ciclo, como los saca sio_timing
    task pulso_m(input bajada);
        begin
            @(negedge clk); if (bajada) m_fd = 1; else m_fu = 1;
            @(negedge clk); m_fd = 0; m_fu = 0;
            repeat (3) @(negedge clk);
        end
    endtask

    task pulso_e(input bajada);
        begin
            @(negedge clk); if (bajada) e_fd = 1; else e_fu = 1;
            @(negedge clk); e_fd = 0; e_fu = 0;
            repeat (3) @(negedge clk);
        end
    endtask

    // n bits: bajada y subida de SC
    task bits_m(input integer n);
        integer i;
        begin for (i = 0; i < n; i = i + 1) begin pulso_m(1); pulso_m(0); end end
    endtask

    task bits_e(input integer n);
        integer i;
        begin for (i = 0; i < n; i = i + 1) begin pulso_e(1); pulso_e(0); end end
    endtask

    initial begin
        $dumpfile("sio_ctrl_TB.vcd");
        $dumpvars(0, sio_ctrl_TB);
        limpiar;

        repeat (3) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);

        // ================= MAESTRO =================
        $display("\n1. Maestro en reposo");
        revisar(!m_busy && !m_sc_run, "despues de reset no esta ocupado ni genera SC");
        revisar(!m_in_frame,          "el maestro nunca activa IN_FRAME");

        $display("\n2. START sin GAP_OK");
        m_start = 1;
        repeat (5) @(negedge clk);
        revisar(!m_busy && m_nld == 0, "no arranca si la linea no lleva tiempo quieta");

        $display("\n3. START con GAP_OK: estado LOAD");
        m_gap = 1;
        @(negedge clk);
        revisar(m_ld && m_clr_rx && m_clr_cnt, "LOAD: LD_TX, CLR_RX y CLR_CNT");
        m_start = 0; m_gap = 0;
        @(negedge clk);
        revisar(m_sc_run && m_busy, "SHIFT: SC_RUN = 1 y BUSY = 1");
        revisar(m_nld == 1,         "LD_TX dura un solo ciclo");

        $display("\n4. Trama de 32 bits buena");
        m_ok = 1;
        bits_m(32);
        revisar(m_ntx == 32,  "32 pulsos de TX_STEP");
        revisar(m_nrx == 32,  "32 pulsos de RX_STEP");
        revisar(m_ninc == 32, "32 pulsos de INC_CNT");
        revisar(m_ncom == 1 && m_nerr == 0, "ACCEPT: un COMMIT y sin FRAME_ERROR");
        revisar(!m_busy && !m_sc_run, "vuelve a IDLE y para SC");

        $display("\n5. Pulsos de SC con el maestro en IDLE");
        limpiar;
        bits_m(3);
        revisar(m_ntx == 0 && m_nrx == 0 && m_ninc == 0, "en IDLE no se mueve nada");

        $display("\n6. Trama de 32 bits mala");
        limpiar;
        m_ok = 0;
        @(negedge clk); m_start = 1; m_gap = 1;
        @(negedge clk); m_start = 0; m_gap = 0;
        bits_m(32);
        revisar(m_ncom == 0 && m_nerr == 1, "ERROR: FRAME_ERROR y sin COMMIT");
        revisar(!m_busy, "vuelve a IDLE");

        $display("\n7. Un bit menos no termina la trama");
        limpiar;
        m_ok = 1;
        @(negedge clk); m_start = 1; m_gap = 1;
        @(negedge clk); m_start = 0; m_gap = 0;
        bits_m(31);
        revisar(m_busy && m_ncom == 0, "con 31 bits sigue en SHIFT");
        bits_m(1);
        revisar(!m_busy && m_ncom == 1, "con el bit 32 se acepta");

        // ================= ESCLAVO =================
        $display("\n8. Esclavo despues de reset (SYNC)");
        revisar(!e_ld && !e_busy, "en SYNC no carga TX");
        revisar(!e_sc_run,        "el esclavo nunca activa SC_RUN");
        limpiar;
        bits_e(2);
        revisar(e_ntx == 0 && e_nrx == 0, "en SYNC ignora SC (podria ser mitad de trama)");

        $display("\n9. GAP_OK: estado READY");
        @(negedge clk); e_gap = 1;
        @(negedge clk); e_gap = 0;
        revisar(e_ld && !e_busy, "READY: LD_TX = 1, respuesta cargada");
        e_start = 1;
        repeat (3) @(negedge clk);
        revisar(!e_busy, "START no hace nada en el esclavo");
        e_start = 0;

        $display("\n10. Primera bajada de SC");
        limpiar;
        @(negedge clk); e_fd = 1;
        #1;
        revisar(e_txs && e_clr_rx && e_clr_cnt, "saca el primer bit y limpia RX y contador");
        @(negedge clk); e_fd = 0;
        revisar(e_in_frame && e_busy && !e_ld, "SHIFT: IN_FRAME = 1 y deja de cargar TX");
        repeat (3) @(negedge clk);

        $display("\n11. Resto de la trama, buena");
        e_ok = 1;
        pulso_e(0);         // subida del bit 1
        bits_e(31);         // bits 2 a 32
        revisar(e_ntx == 32 && e_nrx == 32 && e_ninc == 32, "32 TX_STEP, 32 RX_STEP y 32 INC_CNT");
        revisar(e_ncom == 1 && e_nerr == 0, "ACCEPT: un COMMIT");
        revisar(e_ld && !e_busy, "vuelve a READY con la respuesta cargada");

        $display("\n12. TIMEOUT a mitad de trama");
        limpiar;
        bits_e(10);
        revisar(e_busy, "va en SHIFT despues de 10 bits");
        @(negedge clk); e_to = 1;
        @(negedge clk); e_to = 0;
        @(negedge clk);
        revisar(e_nerr == 1 && e_ncom == 0, "TIMEOUT: FRAME_ERROR y sin COMMIT");
        revisar(!e_ld && !e_busy, "vuelve a SYNC");
        @(negedge clk); e_gap = 1;
        @(negedge clk); e_gap = 0;
        revisar(e_ld, "con GAP_OK vuelve a READY");

        $display("\n13. Trama mala en el esclavo");
        limpiar;
        e_ok = 0;
        bits_e(32);
        revisar(e_nerr == 1 && e_ncom == 0, "ERROR: FRAME_ERROR y sin COMMIT");
        revisar(!e_ld, "vuelve a SYNC");

        $display("\n=============================================");
        $display(" RESULTADO: %0d fallas", fallas);
        $display("=============================================\n");
        $finish;
    end

endmodule
