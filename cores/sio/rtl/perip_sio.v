`timescale 1ns/1ps

// perip_sio.v
// Periferico multijugador SIO para el SoC FemtoRV (diseno B: una FPGA por pantalla).
// Cada FPGA tiene un perip_sio. En una se sintetiza con IS_MASTER = 1 (maestro)
// y en la otra con IS_MASTER = 0 (esclavo). Se unen con los cables SC, SO, SI y GND.
//
// Base 0x004A0000 (cs[11])
//   0x00 CTRL    (W)  [0] START  [1] ACK_RX  [2] CLR_ERR   (pulsos, se leen en 0)
//   0x04 STATUS  (R)  [0] BUSY  [1] RX_PENDING  [2] OVERRUN
//                     [3] FRAME_ERR  [4] TIMEOUT  [5] MASTER
//   0x08 TX_DATA (RW) [23:16] CMD  [15:8] DATO1  [7:0] DATO2
//   0x0C RX_DATA (R)  [31:24] 0xAA  [23:16] CMD  [15:8] DATO1  [7:0] DATO2
// Solo se decodifican addr[3:0], asi que 0x10-0x1C son alias de 0x00-0x0C.
//
// La lectura es registrada igual que en perip_ps2.v: d_out se actualiza en el
// flanco de clk cuando cs = 1 y el CPU lo toma en el siguiente ciclo.

module perip_sio #(
    parameter IS_MASTER = 1,            // 1 = maestro, 0 = esclavo
    parameter CLK_HZ    = 25_000_000    // reloj de la FPGA
)(
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] d_in,
    input  wire        cs,
    input  wire [4:0]  addr,
    input  wire        rd,
    input  wire        wr,
    output reg  [31:0] d_out,

    // pines hacia la otra FPGA
    output wire        sc_o,    // reloj, solo lo saca el maestro
    input  wire        sc_i,    // reloj, solo lo lee el esclavo
    output wire        so,
    input  wire        si
);

    localparam ADDR_CTRL    = 4'h0;
    localparam ADDR_STATUS  = 4'h4;
    localparam ADDR_TX_DATA = 4'h8;
    localparam ADDR_RX_DATA = 4'hC;

    reg  [23:0] tx_data;
    reg         start_req;
    reg         frame_err;
    reg         timeout_f;

    wire        core_busy;
    wire        core_frame_error;
    wire        core_timeout;
    wire        rx_pending;
    wire        overrun;
    wire [31:0] rx_frame;

    wire busy = start_req | core_busy;

    // ACK_RX es un pulso de un ciclo cuando el CPU escribe el bit 1 de CTRL
    wire ack_rx = cs && wr && (addr[3:0] == ADDR_CTRL) && d_in[1];

    // ---------------- escritura de registros ----------------
    always @(posedge clk) begin
        if (reset) begin
            tx_data   <= 24'd0;
            start_req <= 1'b0;
            frame_err <= 1'b0;
            timeout_f <= 1'b0;
        end else begin
            if (cs && wr) begin
                case (addr[3:0])
                    ADDR_CTRL: begin
                        // START solo vale en el maestro y si no hay trama en curso
                        if (d_in[0] && IS_MASTER && !busy)
                            start_req <= 1'b1;
                        if (d_in[2]) begin
                            frame_err <= 1'b0;
                            timeout_f <= 1'b0;
                        end
                    end
                    ADDR_TX_DATA: tx_data <= d_in[23:0];
                    default: ;
                endcase
            end

            // la peticion se queda hasta que la FSM sale de IDLE
            // (IDLE tambien espera GAP_OK)
            if (core_busy)
                start_req <= 1'b0;

            // banderas que se quedan en 1 hasta CLR_ERR
            if (core_frame_error)
                frame_err <= 1'b1;
            if (core_timeout)
                timeout_f <= 1'b1;
        end
    end

    // ---------------- lectura registrada ----------------
    always @(posedge clk) begin
        if (reset)
            d_out <= 32'd0;
        else if (cs) begin
            case (addr[3:0])
                ADDR_STATUS:  d_out <= {26'd0, (IS_MASTER != 0), timeout_f, frame_err,
                                        overrun, rx_pending, busy};
                ADDR_TX_DATA: d_out <= {8'd0, tx_data};
                ADDR_RX_DATA: d_out <= rx_frame;
                default:      d_out <= 32'd0;   // CTRL se lee en 0
            endcase
        end
    end

    // nucleo SIO: sio_ctrl + sio_tx + sio_rx + sio_count + sio_timing
    sio_top #(
        .IS_MASTER (IS_MASTER),
        .CLK_HZ    (CLK_HZ)
    ) u_sio (
        .clk         (clk),
        .rst         (reset),
        .start       (start_req),
        .tx_data     (tx_data),
        .ack_rx      (ack_rx),
        .busy        (core_busy),
        .frame_error (core_frame_error),
        .timeout     (core_timeout),
        .rx_frame    (rx_frame),
        .rx_pending  (rx_pending),
        .overrun     (overrun),
        .sc_o        (sc_o),
        .sc_i        (sc_i),
        .so          (so),
        .si          (si)
    );

endmodule
