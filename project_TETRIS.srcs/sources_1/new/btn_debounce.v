`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 13.12.2026 11:36:32
// Design Name: 
// Module Name: btn_debounce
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

// ----------------------------------------------------------------------
// Вспомогательный модуль: антидребезг + опциональный auto-repeat
// ----------------------------------------------------------------------
module btn_debounce #(
    parameter [24:0] DEBOUNCE_TICKS = 25'd1_500_000,
    parameter [24:0] REPEAT_DELAY   = 25'd20_000_000,
    parameter [24:0] REPEAT_RATE    = 25'd5_000_000,
    parameter        AUTOREPEAT     = 1
)(
    input  wire clk,
    input  wire btn,
    output reg  press
);

    reg [2:0]  sync    = 3'b000;
    reg        stable  = 1'b0;
    reg [24:0] db_cnt  = 0;      // счётчик антидребезга
    reg [24:0] rep_cnt = 0;      // счётчик до первого повтора и между повторами
    reg        rep_en  = 1'b0;
    reg        primed  = 1'b0;   // 1 = задержка REPEAT_DELAY прошла

    always @(posedge clk) begin
        sync  <= {sync[1:0], btn};
        press <= 1'b0;

        // -------- антидребезг --------
        if (sync[2] != stable) begin
            if (db_cnt >= DEBOUNCE_TICKS) begin
                stable <= sync[2];
                db_cnt <= 0;
                if (sync[2]) begin
                    press   <= 1'b1;
                    rep_cnt <= 0;
                    rep_en  <= AUTOREPEAT;
                    primed  <= 1'b0;
                end else begin
                    rep_en  <= 1'b0;
                    primed  <= 1'b0;
                end
            end else begin
                db_cnt <= db_cnt + 1;
            end
        end else begin
            db_cnt <= 0;
        end

        // -------- auto-repeat без % --------
        if (rep_en) begin
            if (!primed) begin
                // ждём REPEAT_DELAY до первого повтора
                if (rep_cnt >= REPEAT_DELAY - 1) begin
                    rep_cnt <= 0;
                    primed  <= 1'b1;
                    press   <= 1'b1;    // первый повтор
                end else begin
                    rep_cnt <= rep_cnt + 1;
                end
            end else begin
                // дальше повторяем каждые REPEAT_RATE тактов
                if (rep_cnt >= REPEAT_RATE - 1) begin
                    rep_cnt <= 0;
                    press   <= 1'b1;
                end else begin
                    rep_cnt <= rep_cnt + 1;
                end
            end
        end
    end
endmodule