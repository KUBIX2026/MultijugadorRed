// ============================================================================
// sio_rx_TB.v  -  Testbench autoverificable de sio_rx.v
// Responsable: Julián Gómez
// ----------------------------------------------------------------------------
// Simula el enlace de forma realista: un "transmisor remoto" pone un bit en la
// línea SI en cada flanco de BAJADA de SC (MSB primero) y el receptor recibe un
// pulso rx_step de 1 ciclo de clk en cada flanco de SUBIDA de SC, como lo haría
// la FSM con F_UP. Al terminar los 32 bits se imita el estado CHECK/ACCEPT.
//
// Trama: {0xAA, cmd, d1, d2}
//
// Ejecutar (desde esta carpeta):
//   make sim            -> simula, muestra el resultado y abre GTKWave
//   make sim_post_syn   -> lo mismo, pero con el circuito ya sintetizado para ECP5
// ============================================================================
`timescale 1ns/1ps

module sio_rx_TB;

    // clk_sys de 25 MHz (40 ns). En la placa SC = 100 kHz -> 250 ciclos por
    // periodo. Aquí se acelera SC (16 ciclos por periodo) para que la
    // simulación sea corta; la lógica es idéntica.
    localparam CLK_HALF = 20;
    localparam SC_HALF  = 8;     // ciclos de clk por medio periodo de SC
    localparam NBITS    = 32;

    reg clk = 0;
    always #(CLK_HALF) clk = ~clk;

    reg  rst = 1, clr_rx = 0, rx_step = 0, commit = 0, ack_rx = 0;
    reg  si_bit = 1;             // línea en reposo alto (pull-up)
    reg  sc = 1;                 // solo para ver en GTKWave

    wire        cab_ok, cmd_ok, frame_ok, rx_pending, overrun;
    wire [31:0] rx_frame;
    wire [31:0] rx_shift;
    wire [7:0]  rx_cmd, rx_d1, rx_d2;

    sio_rx dut (
        .clk(clk), .rst(rst),
        .clr_rx(clr_rx), .rx_step(rx_step), .commit(commit),
        .si_bit(si_bit), .ack_rx(ack_rx),
        .cab_ok(cab_ok), .cmd_ok(cmd_ok), .frame_ok(frame_ok),
        .rx_frame(rx_frame), .rx_pending(rx_pending), .overrun(overrun),
        .rx_cmd(rx_cmd), .rx_d1(rx_d1), .rx_d2(rx_d2),
        .rx_shift(rx_shift)
    );

    integer errors = 0, checks = 0;

    // Arma la trama {0xAA, cmd, d1, d2}
    function [31:0] mk(input [7:0] cmd, input [7:0] d1, input [7:0] d2);
        mk = {8'hAA, cmd, d1, d2};
    endfunction

    // ---------------- Utilidades ----------------
    task wait_clk(input integer n);
        integer k;
        begin for (k = 0; k < n; k = k + 1) @(posedge clk); #1; end
    endtask

    task check(input cond, input [8*64-1:0] msg);
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  [FALLA] t=%0t  %0s", $time, msg);
            end else
                $display("  [ OK  ] %0s", msg);
        end
    endtask

    // Recibe nbits de 'frame' (MSB primero) con la temporización de SC.
    task shift_bits(input [31:0] frame, input integer nbits);
        integer i;
        begin
            for (i = NBITS-1; i > NBITS-1-nbits; i = i - 1) begin
                // Flanco de bajada: el remoto pone su bit en SI
                sc = 0; si_bit = frame[i];
                wait_clk(SC_HALF);
                // Flanco de subida: la FSM genera F_UP -> rx_step 1 ciclo
                sc = 1; rx_step = 1;
                wait_clk(1);
                rx_step = 0;
                wait_clk(SC_HALF - 1);
            end
            si_bit = 1;  // línea vuelve a reposo
        end
    endtask

    // Trama completa: LOAD (clr) -> SHIFT (32 bits) -> CHECK -> ACCEPT/ERROR
    task recv_frame(input [31:0] frame, output ok);
        begin
            clr_rx = 1; wait_clk(1); clr_rx = 0;   // estado LOAD/READY
            shift_bits(frame, NBITS);               // estado SHIFT
            wait_clk(1);                            // estado CHECK
            ok = frame_ok;
            if (ok) begin                           // estado ACCEPT
                commit = 1; wait_clk(1); commit = 0;
            end
            wait_clk(4);                            // GAP entre tramas
        end
    endtask

    task cpu_ack;
        begin ack_rx = 1; wait_clk(1); ack_rx = 0; wait_clk(1); end
    endtask

    reg ok;
    reg [31:0] saved;
    reg [31:0] f;

    // ---------------- Pruebas ----------------
    initial begin
        $dumpfile("sio_rx_TB.vcd");
        $dumpvars(0, sio_rx_TB);

        wait_clk(3); rst = 0; wait_clk(2);

        $display("\n== 1. Estado despues de reset ==");
        check(rx_frame == 0 && !rx_pending && !overrun, "rx_frame=0, sin pending ni overrun");

        $display("\n== 2. Trama valida (0xAA 01 2F 78) ==");
        recv_frame(mk(8'h01, 8'h2F, 8'h78), ok);
        check(cab_ok && cmd_ok,           "cab_ok y cmd_ok en CHECK");
        check(rx_frame == 32'hAA012F78,   "rx_frame guardada");
        check(rx_cmd == 8'h01 && rx_d1 == 8'h2F && rx_d2 == 8'h78, "campos cmd/d1/d2 correctos");
        check(rx_pending,                 "rx_pending = 1");
        check(!overrun,                   "sin overrun");

        $display("\n== 3. ACK del CPU ==");
        cpu_ack;
        check(!rx_pending,              "rx_pending = 0 tras ack_rx");
        check(rx_frame == 32'hAA012F78, "rx_frame se mantiene tras el ack");

        $display("\n== 4. Cabecera invalida ==");
        saved = rx_frame;
        f = mk(8'h01, 8'h11, 8'h11); f[31:24] = 8'hAB;
        recv_frame(f, ok);
        check(!cab_ok && cmd_ok, "cab_ok = 0, cmd_ok = 1");
        check(!ok && rx_frame == saved && !rx_pending, "rechazada, se conserva la anterior");

        $display("\n== 5. Comando invalido (0x7E) ==");
        recv_frame(mk(8'h7E, 8'h22, 8'h22), ok);
        check(cab_ok && !cmd_ok, "cab_ok = 1, cmd_ok = 0");
        check(!ok && rx_frame == saved && !rx_pending, "rechazada, se conserva la anterior");

        $display("\n== 6. Dato que vale 0xAA (coordenada 170) ==");
        recv_frame(mk(8'h03, 8'hAA, 8'hAA), ok);
        check(ok && rx_d1 == 8'hAA && rx_d2 == 8'hAA,
              "0xAA como dato se acepta: la cabecera va por posicion");
        cpu_ack;

        $display("\n== 7. Desalineacion: se pierde 1 bit (trama corrida) ==");
        saved = rx_frame;
        clr_rx = 1; wait_clk(1); clr_rx = 0;
        shift_bits(mk(8'h01, 8'h05, 8'h06) << 1, NBITS);   // llega corrida 1 bit
        wait_clk(1);
        check(!frame_ok, "trama corrida detectada como invalida");
        wait_clk(4);
        check(rx_frame == saved && !rx_pending, "no se guarda nada");

        $display("\n== 8. Todos los comandos validos ==");
        recv_frame(mk(8'h02, 8'h10, 8'h05), ok); check(ok && rx_cmd == 8'h02, "0x02 polling esclavo"); cpu_ack;
        recv_frame(mk(8'h03, 8'h20, 8'h20), ok); check(ok && rx_cmd == 8'h03, "0x03 pelota");          cpu_ack;
        recv_frame(mk(8'hF0, 8'h01, 8'h02), ok); check(ok && rx_cmd == 8'hF0, "0xF0 eventos");         cpu_ack;
        recv_frame(mk(8'hF1, 8'hFF, 8'hEE), ok); check(ok && rx_cmd == 8'hF1, "0xF1 handshake");       cpu_ack;

        $display("\n== 9. Trama nueva con una pendiente sin leer -> OVERRUN ==");
        recv_frame(mk(8'h01, 8'h0A, 8'h0B), ok);
        check(rx_pending && !overrun, "primera trama pendiente");
        recv_frame(mk(8'h01, 8'h0C, 8'h0D), ok);
        check(overrun,                  "overrun = 1");
        check(rx_frame == 32'hAA010C0D, "se guarda la trama mas reciente");
        check(rx_pending,               "rx_pending sigue en 1");
        cpu_ack;
        check(!overrun && !rx_pending,  "ack_rx limpia overrun y pending");

        $display("\n== 10. Trama invalida con una pendiente: ni overrun ni cambio ==");
        recv_frame(mk(8'h03, 8'h33, 8'h44), ok);      // queda pendiente
        f = mk(8'h03, 8'h99, 8'h99); f[31:24] = 8'h55;
        recv_frame(f, ok);                              // invalida
        check(!overrun && rx_frame == 32'hAA033344, "sin overrun, trama intacta");
        cpu_ack;

        $display("\n== 11. commit y ack en el mismo ciclo ==");
        recv_frame(mk(8'h01, 8'h01, 8'h01), ok);      // pendiente
        clr_rx = 1; wait_clk(1); clr_rx = 0;
        shift_bits(mk(8'h01, 8'h02, 8'h02), NBITS); wait_clk(1);
        commit = 1; ack_rx = 1; wait_clk(1); commit = 0; ack_rx = 0; wait_clk(1);
        check(rx_pending && !overrun && rx_frame == 32'hAA010202,
              "el CPU leyo a tiempo: pending=1, sin overrun");
        cpu_ack;

        $display("\n== 12. commit con trama invalida (proteccion interna) ==");
        saved = rx_frame;
        clr_rx = 1; wait_clk(1); clr_rx = 0;
        shift_bits(32'd0, NBITS); wait_clk(1);
        commit = 1; wait_clk(1); commit = 0; wait_clk(1);
        check(rx_frame == saved && !rx_pending, "commit ignorado si la trama no es valida");

        $display("\n== 13. Reset en medio de una transferencia ==");
        clr_rx = 1; wait_clk(1); clr_rx = 0;
        shift_bits(mk(8'h01, 8'h55, 8'h55), 13);       // solo 13 bits
        rst = 1; wait_clk(2); rst = 0; wait_clk(2);
        check(rx_shift == 0 && rx_frame == 0 && !rx_pending && !overrun,
              "reset limpia todo");
        recv_frame(mk(8'h01, 8'h66, 8'h77), ok);
        check(ok && rx_frame == 32'hAA016677, "recupera el enlace tras el reset");
        cpu_ack;

        $display("\n== 14. clr_rx (TIMEOUT/recuperar sincronia) a mitad de trama ==");
        clr_rx = 1; wait_clk(1); clr_rx = 0;
        shift_bits({32{1'b1}}, 20);                     // basura parcial
        recv_frame(mk(8'hF0, 8'h02, 8'h01), ok);        // LOAD limpia y llega trama buena
        check(ok && rx_frame == 32'hAAF00201, "la basura previa no contamina la trama");
        cpu_ack;

        $display("\n== 15. rx_step sin commit no cambia rx_frame ==");
        saved = rx_frame;
        clr_rx = 1; wait_clk(1); clr_rx = 0;
        shift_bits(mk(8'h02, 8'hAB, 8'hCD), NBITS); wait_clk(3);
        check(rx_shift == mk(8'h02, 8'hAB, 8'hCD), "rx_shift contiene la trama");
        check(rx_frame == saved && !rx_pending,    "rx_frame no cambia sin commit");

        $display("\n=============================================");
        $display(" RESULTADO: %0d verificaciones, %0d fallas", checks, errors);
        if (errors == 0) $display(" >>> TODAS LAS PRUEBAS PASARON <<<");
        $display("=============================================\n");
        $finish;
    end

endmodule
