//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12.12.2026 15:22:42
// Design Name: 
// Module Name: tetris_audio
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

module tetris_audio (
    input  wire clk,        // 100 МГц
    input  wire rst,
    input  wire enable,     // SW0 - вкл/выкл звука
    input  wire ev_line,
    input  wire ev_move,
    input  wire ev_rotate,
    input  wire ev_lock,
    input  wire ev_spawn,
    input  wire ev_gameover,
    input  wire game_over,
    output reg  audio_out = 0
);

    // ------------------------------------------------------------------
    // Тайминги мелодии
    // ------------------------------------------------------------------
    localparam [23:0] EIGHTH_TICKS = 24'd14_500_000; // ~145 мс - восьмая
    localparam [23:0] GAP_TICKS    = 24'd2_000_000;  // ~20 мс - артикуляция

    // ------------------------------------------------------------------
    // Ноты (половины периодов при 100 МГц)
    // ------------------------------------------------------------------
    localparam [17:0] N_A3   = 18'd227272,
                      N_B3   = 18'd202478,
                      N_C4   = 18'd191112,
                      N_D4   = 18'd170262,
                      N_E4   = 18'd151686,
                      N_F4   = 18'd143172,
                      N_G4   = 18'd127552,
                      N_GS4  = 18'd120394,
                      N_A4   = 18'd113636,
                      N_A5   = 18'd56818,
                      N_REST = 18'd0;

    // ------------------------------------------------------------------
    // Мелодия «Коробейники» - нота по индексу восьмой доли
    // ------------------------------------------------------------------
    function [17:0] note_at;
        input [5:0] idx;
        begin
            case (idx)
                6'd0,  6'd1:  note_at = N_E4;
                6'd2:         note_at = N_B3;
                6'd3:         note_at = N_C4;
                6'd4,  6'd5:  note_at = N_D4;
                6'd6:         note_at = N_C4;
                6'd7:         note_at = N_B3;

                6'd8,  6'd9:  note_at = N_A3;
                6'd10:        note_at = N_A3;
                6'd11:        note_at = N_C4;
                6'd12, 6'd13: note_at = N_E4;
                6'd14:        note_at = N_D4;
                6'd15:        note_at = N_C4;

                6'd16, 6'd17, 6'd18: note_at = N_B3;
                6'd19:        note_at = N_C4;
                6'd20, 6'd21: note_at = N_D4;
                6'd22, 6'd23: note_at = N_E4;

                6'd24, 6'd25: note_at = N_C4;
                6'd26, 6'd27: note_at = N_A3;
                6'd28, 6'd29, 6'd30, 6'd31: note_at = N_A3;

                6'd32:        note_at = N_REST;
                6'd33, 6'd34: note_at = N_D4;
                6'd35:        note_at = N_F4;
                6'd36, 6'd37: note_at = N_A4;
                6'd38:        note_at = N_G4;
                6'd39:        note_at = N_F4;

                6'd40, 6'd41, 6'd42: note_at = N_E4;
                6'd43:        note_at = N_C4;
                6'd44, 6'd45: note_at = N_E4;
                6'd46:        note_at = N_D4;
                6'd47:        note_at = N_C4;

                6'd48, 6'd49: note_at = N_GS4;
                6'd50:        note_at = N_GS4;
                6'd51:        note_at = N_C4;
                6'd52, 6'd53: note_at = N_D4;
                6'd54, 6'd55: note_at = N_E4;

                6'd56, 6'd57: note_at = N_C4;
                6'd58, 6'd59: note_at = N_A3;
                6'd60, 6'd61: note_at = N_A3;
                6'd62, 6'd63: note_at = N_REST;
                default:      note_at = N_REST;
            endcase
        end
    endfunction

    // ------------------------------------------------------------------
    // Состояние мелодии
    // ------------------------------------------------------------------
    reg [23:0] dur_cnt  = 0;
    reg [5:0]  step_idx = 0;
    reg [17:0] tone_cnt = 0;

    wire [17:0] note_div      = note_at(step_idx);
    wire [17:0] next_note_div = note_at(step_idx + 6'd1);

    reg [17:0] note_div_d = N_REST;
    always @(posedge clk) note_div_d <= rst ? N_REST : note_div;
    wire note_changed = (note_div != note_div_d);

    wire is_articulation_gap = (dur_cnt > (EIGHTH_TICKS - GAP_TICKS)) &&
                               (note_div != N_REST) &&
                               (next_note_div != note_div);

    // ------------------------------------------------------------------
    // Таймеры эффектов и приоритетный арбитр
    // ------------------------------------------------------------------
    localparam [25:0] LEN_LINE   = 26'd20_000_000,
                      LEN_MOVE   = 26'd1_000_000,
                      LEN_ROTATE = 26'd2_500_000,
                      LEN_LOCK   = 26'd4_000_000,
                      LEN_SPAWN  = 26'd3_000_000,
                      LEN_OVER   = 26'd40_000_000;

    reg [25:0] t_line = 0, t_move = 0, t_rot = 0, t_lock = 0, t_spawn = 0, t_over = 0;
    reg [2:0]  sfx_id = 0;

    always @(posedge clk) begin
        if (rst) begin
            t_line <= 0; t_move <= 0; t_rot <= 0;
            t_lock <= 0; t_spawn <= 0; t_over <= 0;
            sfx_id <= 0;
        end else begin
            if (ev_gameover) begin t_over <= LEN_OVER; sfx_id <= 3'd6; end
            else if (ev_line) begin t_line <= LEN_LINE; sfx_id <= 3'd1; end
            else if (ev_lock) begin t_lock <= LEN_LOCK; sfx_id <= 3'd4; end
            else if (ev_rotate) begin t_rot <= LEN_ROTATE; sfx_id <= 3'd3; end
            else if (ev_move) begin t_move <= LEN_MOVE; sfx_id <= 3'd2; end
            else if (ev_spawn) begin t_spawn <= LEN_SPAWN; sfx_id <= 3'd5; end

            if (t_line  > 0) t_line  <= t_line  - 1;
            if (t_move  > 0) t_move  <= t_move  - 1;
            if (t_rot   > 0) t_rot   <= t_rot   - 1;
            if (t_lock  > 0) t_lock  <= t_lock  - 1;
            if (t_spawn > 0) t_spawn <= t_spawn - 1;
            if (t_over  > 0) t_over  <= t_over  - 1;

            if (t_line == 0 && t_move == 0 && t_rot == 0 &&
                t_lock == 0 && t_spawn == 0 && t_over == 0)
                sfx_id <= 3'd0;
        end
    end

    // Тон эффекта
    reg [17:0] sfx_div;
    always @(*) begin
        case (sfx_id)
            3'd1: sfx_div = N_A5;
            3'd2: sfx_div = N_E4;
            3'd3: sfx_div = N_G4;
            3'd4: sfx_div = N_C4;
            3'd5: sfx_div = N_A4;
            3'd6: sfx_div = N_A3;
            default: sfx_div = 18'd0;
        endcase
    end

    // ------------------------------------------------------------------
    // Генерация
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            dur_cnt   <= 0;
            step_idx  <= 0;
            tone_cnt  <= 0;
            audio_out <= 1'b0;
        end else if (!enable) begin
            tone_cnt  <= 0;
            audio_out <= 1'b0;
        end else begin
            if (dur_cnt >= EIGHTH_TICKS - 1) begin
                dur_cnt  <= 0;
                step_idx <= step_idx + 6'd1;
            end else begin
                dur_cnt <= dur_cnt + 1;
            end

            if (sfx_id != 3'd0) begin
                if (tone_cnt >= sfx_div - 1) begin
                    tone_cnt  <= 0;
                    audio_out <= ~audio_out;
                end else begin
                    tone_cnt <= tone_cnt + 1;
                end
            end else if (game_over) begin
                tone_cnt  <= 0;
                audio_out <= 1'b0;
            end else if (note_div == N_REST) begin
                tone_cnt  <= 0;
                audio_out <= 1'b0;
            end else if (is_articulation_gap) begin
                tone_cnt  <= 0;
                audio_out <= 1'b0;
            end else if (note_changed) begin
                tone_cnt  <= 0;
                audio_out <= 1'b0;
            end else if (tone_cnt >= note_div - 1) begin
                tone_cnt  <= 0;
                audio_out <= ~audio_out;
            end else begin
                tone_cnt <= tone_cnt + 1;
            end
        end
    end

endmodule