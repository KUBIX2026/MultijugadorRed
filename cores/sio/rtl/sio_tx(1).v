`timescale 1ns/1ps

// sio_tx.v - Transmisor de tramas SIO
// Responsable: Isaías Gallardo
//
// Registro de desplazamiento de 32 bits (PISO), MSB primero.
//   LD_TX:   carga la trama {0xAA, TX_DATA[23:0]} y deja SO en reposo (1).
//   TX_STEP: saca el bit mas significativo por SO y corre el registro.
//            Llega en cada bajada de SC (lo da sio_ctrl).
// Si llegan LD_TX y TX_STEP en el mismo ciclo gana TX_STEP, porque el
// esclavo tiene LD_TX activo en READY y la primera bajada de SC ya tiene
// que sacar el primer bit.
// SO queda con el ultimo bit hasta la siguiente carga.

module sio_tx #(
    parameter [7:0] HEADER = 8'hAA
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        ld_tx,       // desde sio_ctrl
    input  wire        tx_step,     // desde sio_ctrl (bajada de SC)
    input  wire [23:0] tx_data,     // comando, dato 1, dato 2 (desde el CPU)
    output reg         so           // hacia la otra FPGA
);

    reg [31:0] tx_shift;

    always @(posedge clk) begin
        if (rst) begin
            tx_shift <= 32'd0;
            so       <= 1'b1;
        end else if (tx_step) begin
            so       <= tx_shift[31];
            tx_shift <= {tx_shift[30:0], 1'b0};
        end else if (ld_tx) begin
            tx_shift <= {HEADER, tx_data};
            so       <= 1'b1;
        end
    end

endmodule
