`timescale 1ns/1ps

// sio_count.v - Contador de bits de la trama SIO
// Responsable: Isaías Gallardo
//
// Cuenta los bits recibidos de la trama (0 a 31).
//   CLR_CNT: vuelve a 0 (al empezar la trama).
//   INC_CNT: suma 1 (en cada subida de SC).
//   LAST = 1 cuando count = 31, es decir, el bit que esta llegando es el
//   ultimo de los 32. sio_ctrl lo usa para pasar a CHECK.

module sio_count (
    input  wire       clk,
    input  wire       rst,
    input  wire       clr_cnt,     // desde sio_ctrl
    input  wire       inc_cnt,     // desde sio_ctrl
    output reg  [4:0] count,
    output wire       last         // hacia sio_ctrl
);

    always @(posedge clk) begin
        if (rst || clr_cnt)
            count <= 5'd0;
        else if (inc_cnt)
            count <= count + 1'b1;
    end

    assign last = (count == 5'd31);

endmodule
