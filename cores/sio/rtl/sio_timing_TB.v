`timescale 1ns/1ps

// sio_timing_TB.v - Testbench de sio_timing.v
// Responsable: Cristian Rojas
//
// Conecta un sio_timing maestro (Colorlight, 25 MHz) con un esclavo
// (Tang Nano, 27 MHz), cada una con su propio reloj, y revisa:
//   SC a 100 kHz, pulsos F_DOWN/F_UP, que el esclavo ve los mismos flancos
//   que genero el maestro (tambien con ruido en el cable), GAP_OK, TIMEOUT
//   y el sincronizador de SI.
//
//   make sim TARGET=sio_timing

module sio_timing_TB;

    reg clk25 = 0, clk27 = 0;
    always #20    clk25 = ~clk25;   // 25 MHz
    always #18.52 clk27 = ~clk27;   // 27 MHz

    reg rst = 1;
    reg sc_run = 0, in_frame = 0, si = 1;

    // ruido en el cable de SC: rebote de 20 ns despues de cada bajada
    reg ruido = 0, pico = 0, cable = 1;
    wire sc_m;
    always @(negedge sc_m) if (ruido) begin #300 pico = 1; #20 pico = 0; end
    wire sc_cable = cable ? (sc_m ^ pico) : 1'b1;

    wire m_fd, m_fu, m_gap, m_to, m_si;
    wire e_fd, e_fu, e_gap, e_to, e_si, e_sco;

    sio_timing #(.IS_MASTER(1), .HALF(125), .GAP(1000)) maestro (
        .clk(clk25), .rst(rst), .sc_run(sc_run), .in_frame(1'b0),
        .sc_o(sc_m), .sc_i(1'b1), .si(1'b1),
        .f_down(m_fd), .f_up(m_fu), .gap_ok(m_gap), .timeout(m_to), .si_sync(m_si)
    );

    sio_timing #(.IS_MASTER(0), .FILTRO(8), .GAP(1000), .TIMEOUT_CYC(2700)) esclavo (
        .clk(clk27), .rst(rst), .sc_run(1'b0), .in_frame(in_frame),
        .sc_o(e_sco), .sc_i(sc_cable), .si(si),
        .f_down(e_fd), .f_up(e_fu), .gap_ok(e_gap), .timeout(e_to), .si_sync(e_si)
    );

    // contadores de pulsos
    integer m_nd = 0, m_nu = 0, e_nd = 0, e_nu = 0, e_nto = 0;
    always @(posedge clk25) begin if (m_fd) m_nd = m_nd + 1; if (m_fu) m_nu = m_nu + 1; end
    always @(posedge clk27) begin if (e_fd) e_nd = e_nd + 1; if (e_fu) e_nu = e_nu + 1; if (e_to) e_nto = e_nto + 1; end

    // como sio_ctrl: al llegar TIMEOUT el esclavo sale de la trama
    always @(posedge clk27) if (e_to) in_frame <= 1'b0;

    // ancho de los pulsos del maestro (deben durar 1 ciclo)
    reg m_fd_ant = 0; integer pulsos_largos = 0;
    always @(posedge clk25) begin
        if (m_fd && m_fd_ant) pulsos_largos = pulsos_largos + 1;
        m_fd_ant <= m_fd;
    end

    // medicion del periodo de SC
    realtime t_baja = 0, periodo = 0;
    always @(negedge sc_m) begin
        if (t_baja > 0) periodo = $realtime - t_baja;
        t_baja = $realtime;
    end

    integer fallas = 0;
    task revisar(input cond, input [8*60-1:0] msg);
        begin
            if (cond) $display("  ok    %0s", msg);
            else begin $display("  FALLA %0s", msg); fallas = fallas + 1; end
        end
    endtask

    task limpiar;
        begin m_nd = 0; m_nu = 0; e_nd = 0; e_nu = 0; e_nto = 0; end
    endtask

    // genera exactamente n pulsos de SC (n bajadas y n subidas)
    task pulsos(input integer n);
        begin
            @(posedge clk25); sc_run = 1;
            repeat (n) @(posedge m_fu);
            @(posedge clk25); #1 sc_run = 0;
            #20000;                         // esperar al esclavo
        end
    endtask

    initial begin
        $dumpfile("sio_timing_TB.vcd");
        $dumpvars(0, sio_timing_TB);

        #200 rst = 0;

        $display("\n1. Reposo despues de reset");
        #1000;
        revisar(sc_m == 1'b1, "SC del maestro en reposo alto");
        revisar(e_sco == 1'b1, "el esclavo no maneja SC");
        #60000;
        revisar(m_gap && e_gap, "GAP_OK en las dos con SC quieto");

        $display("\n2. Trama de 32 pulsos a 100 kHz");
        limpiar;
        pulsos(32);
        revisar(periodo > 9990 && periodo < 10010, "periodo de SC = 10 us (100 kHz)");
        revisar(m_nd == 32 && m_nu == 32, "maestro: 32 F_DOWN y 32 F_UP");
        revisar(pulsos_largos == 0, "F_DOWN dura un solo ciclo");
        revisar(e_nd == 32 && e_nu == 32, "esclavo: ve los mismos 32 + 32 flancos");
        revisar(sc_m == 1'b1, "SC vuelve a reposo alto al terminar");

        $display("\n3. GAP_OK");
        @(posedge clk25); sc_run = 1; #3000;
        revisar(!m_gap && !e_gap, "GAP_OK baja mientras SC se mueve");
        @(posedge clk25); sc_run = 0; #60000;
        revisar(m_gap && e_gap, "GAP_OK sube con SC quieto en alto");

        $display("\n4. Ruido en el cable (rebotes de 20 ns)");
        limpiar; ruido = 1;
        pulsos(32);
        ruido = 0;
        revisar(e_nd == 32 && e_nu == 32, "el filtro elimina los rebotes: 32 + 32 flancos");

        $display("\n5. TIMEOUT");
        limpiar; in_frame = 1;
        pulsos(10);
        #200000;                            // SC quieto 200 us
        revisar(e_nto == 1, "TIMEOUT: un pulso cuando SC se detiene a mitad de trama");
        limpiar;
        pulsos(32);
        revisar(e_nto == 0, "sin TIMEOUT mientras SC se mueve");
        in_frame = 0; limpiar; #200000;
        revisar(e_nto == 0, "sin TIMEOUT fuera de trama");

        $display("\n6. Cable SC suelto");
        limpiar; cable = 0;
        pulsos(32);
        revisar(e_nd == 0 && e_nu == 0, "sin cable el esclavo no ve flancos (pull-up)");
        cable = 1;

        $display("\n7. Sincronizador de SI");
        @(posedge clk27); #1 si = 0;
        @(posedge clk27); #1;
        revisar(e_si == 1'b1, "un ciclo despues SI_SYNC todavia no cambia");
        @(posedge clk27); #1;
        revisar(e_si == 1'b0, "dos ciclos despues SI_SYNC = SI");
        si = 1;

        $display("\n=============================================");
        $display(" RESULTADO: %0d fallas", fallas);
        $display("=============================================\n");
        $finish;
    end

endmodule
