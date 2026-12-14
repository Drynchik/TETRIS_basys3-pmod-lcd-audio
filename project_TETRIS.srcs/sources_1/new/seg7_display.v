`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 14.12.2026 19:58:22
// Design Name: 
// Module Name: seg7_display
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

`timescale 1ns / 1ps

module seg7_display (
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] value,       // lines_cnt
    output reg  [3:0]  an,          // аноды (active low)
    output reg  [6:0]  seg          // сегменты a..g (active low)
);

    // Разбиение на 4 BCD-цифры
    wire [3:0] d0 = value % 10;
    wire [3:0] d1 = (value / 10) % 10;
    wire [3:0] d2 = (value / 100) % 10;
    wire [3:0] d3 = (value / 1000) % 10;

    // Делитель для динамической индикации (~1 кГц)
    reg [16:0] div = 0;
    always @(posedge clk) begin
        if (rst) div <= 0;
        else     div <= div + 1;
    end

    wire [1:0] sel = div[16:15];   // 2 бита -> 4 разряда

    reg [3:0] digit;
    always @(*) begin
        case (sel)
            2'd0: begin an = 4'b1110; digit = d0; end
            2'd1: begin an = 4'b1101; digit = d1; end
            2'd2: begin an = 4'b1011; digit = d2; end
            2'd3: begin an = 4'b0111; digit = d3; end
        endcase
    end

    // Дешифратор 7 сегментов (active low: 0 = горит)
    always @(*) begin
        case (digit)
            4'd0: seg = 7'b100_0000;
            4'd1: seg = 7'b111_1001;
            4'd2: seg = 7'b010_0100;
            4'd3: seg = 7'b011_0000;
            4'd4: seg = 7'b001_1001;
            4'd5: seg = 7'b001_0010;
            4'd6: seg = 7'b000_0010;
            4'd7: seg = 7'b111_1000;
            4'd8: seg = 7'b000_0000;
            4'd9: seg = 7'b001_0000;
            default: seg = 7'b111_1111;
        endcase
    end
endmodule