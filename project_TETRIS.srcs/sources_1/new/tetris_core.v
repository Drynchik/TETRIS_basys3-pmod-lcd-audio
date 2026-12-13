`timescale 1ns / 1ps

module tetris_core (
    input  wire        clk,
    input  wire        rst,
    input  wire        move_left,
    input  wire        move_right,
    input  wire        rotate,
    input  wire        soft_drop,
    output reg  [15:0] lines_cnt  = 0,

    // ---- События для аудиомодуля (импульсы длиной 1 такт) ----
    output reg         ev_line    = 0,  // сгорела линия (1 импульс на событие)
    output reg         ev_move    = 0,  // успешный сдвиг влево/вправо
    output reg         ev_rotate  = 0,  // успешный поворот
    output reg         ev_lock    = 0,  // фигура зафиксирована
    output reg         ev_spawn   = 0,  // появилась новая фигура
    output reg         ev_gameover= 0,  // переход в game over (1 импульс)

    output wire        game_over,
    output reg         draw_req   = 0,
    input  wire        draw_ack,
    output reg  [3:0]  draw_col   = 0,
    output reg  [4:0]  draw_row   = 0,
    output reg  [2:0]  draw_color = 0
);

    // Одномерный массив памяти стакана 200 клеток (20 строк x 10 столбцов)
    reg [2:0] grid [0:199];

    reg [15:0] lfsr = 16'hACE1;
    always @(posedge clk) begin
        if (rst) lfsr <= 16'hACE1;                 // FIX: детерминированный старт
        else     lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    end

    function [15:0] get_piece_mask;
        input [2:0] p_type;
        input [1:0] p_rot;
        begin
            case ({p_type, p_rot})
                5'b000_00, 5'b000_10: get_piece_mask = 16'b0000_1111_0000_0000;
                5'b000_01, 5'b000_11: get_piece_mask = 16'b0010_0010_0010_0010;
                5'b001_00, 5'b001_01,
                5'b001_10, 5'b001_11: get_piece_mask = 16'b0000_0110_0110_0000;
                5'b010_00: get_piece_mask = 16'b0000_1110_0100_0000;
                5'b010_01: get_piece_mask = 16'b0100_1100_0100_0000;
                5'b010_10: get_piece_mask = 16'b0100_1110_0000_0000;
                5'b010_11: get_piece_mask = 16'b0100_0110_0100_0000;
                5'b011_00, 5'b011_10: get_piece_mask = 16'b0000_0110_1100_0000;
                5'b011_01, 5'b011_11: get_piece_mask = 16'b0100_0110_0010_0000;
                5'b100_00, 5'b100_10: get_piece_mask = 16'b0000_1100_0110_0000;
                5'b100_01, 5'b100_11: get_piece_mask = 16'b0010_0110_0100_0000;
                5'b101_00: get_piece_mask = 16'b0000_1110_0010_0000;
                5'b101_01: get_piece_mask = 16'b0100_0100_1100_0000;
                5'b101_10: get_piece_mask = 16'b1000_1110_0000_0000;
                5'b101_11: get_piece_mask = 16'b0110_0100_0100_0000;
                5'b110_00: get_piece_mask = 16'b0000_1110_1000_0000;
                5'b110_01: get_piece_mask = 16'b1100_0100_0100_0000;
                5'b110_10: get_piece_mask = 16'b0010_1110_0000_0000;
                5'b110_11: get_piece_mask = 16'b0100_0100_0110_0000;
                default:   get_piece_mask = 16'b0000_0110_0110_0000;
            endcase
        end
    endfunction

    reg [2:0] cur_type = 0;
    reg [1:0] cur_rot  = 0;
    reg signed [4:0] cur_x = 3;
    reg signed [5:0] cur_y = 0;

    reg [1:0] cand_rot = 0;
    reg signed [4:0] cand_x = 3;
    reg signed [5:0] cand_y = 0;
    reg [1:0] move_kind = 0;

    localparam G_RESET      = 4'd0,
               G_SPAWN      = 4'd1,
               G_PLAY       = 4'd2,
               G_CHECK      = 4'd3,
               G_LOCK       = 4'd4,
               G_LINE_SCAN  = 4'd5,
               G_LINE_SHIFT = 4'd6,
               G_RENDER_REQ = 4'd7,
               G_GAMEOVER   = 4'd8;

    reg [3:0]  g_state   = G_RESET;
    reg [25:0] grav_cnt  = 0;
    reg [3:0]  chk_idx   = 0;
    reg        collision = 0;

    reg [4:0] scan_r = 19;
    reg [4:0] shf_r  = 0;
    reg [3:0] shf_c  = 0;
    reg [3:0] rnd_c  = 0;
    reg [4:0] rnd_r  = 0;
    reg       go_drawn = 0;                    // FIX: флаг завершённого game-over рендера

    assign game_over = (g_state == G_GAMEOVER);

    // ---------------- Проверка кандидата (для движения/поворота/гравитации) ----------------
    wire [1:0] bx = chk_idx[1:0];
    wire [1:0] by = chk_idx[3:2];
    wire [15:0] cand_mask = get_piece_mask(cur_type, cand_rot);
    wire bit_set = cand_mask[15 - {by, bx}];
    wire signed [5:0] tx = cand_x + $signed({3'b0, bx});
    wire signed [6:0] ty = cand_y + $signed({4'b0, by});
    wire in_bounds = (tx >= 0 && tx <= 9 && ty >= 0 && ty <= 19);
    wire [7:0] chk_addr = in_bounds ? (ty[4:0] * 8'd10 + tx[3:0]) : 8'd0; // FIX: защита адреса

    // ---------------- Фиксация (использует cur_*, а не cand_*) ----------------
    // FIX: раньше G_LOCK использовал cand_*, что приводило к «провалу» фигуры на 1 клетку
    wire [15:0] lock_mask = get_piece_mask(cur_type, cur_rot);
    wire lock_bit = lock_mask[15 - {by, bx}];
    wire signed [5:0] ltx = cur_x + $signed({3'b0, bx});
    wire signed [6:0] lty = cur_y + $signed({4'b0, by});
    wire lock_in_bounds = (ltx >= 0 && ltx <= 9 && lty >= 0 && lty <= 19);
    wire [7:0] lock_addr = lock_in_bounds ? (lty[4:0] * 8'd10 + ltx[3:0]) : 8'd0;

    // ---------------- Сканирование строк ----------------
    wire [7:0] scan_base = scan_r * 8'd10;
    wire row_full = (grid[scan_base + 8'd0] != 3'd0) && (grid[scan_base + 8'd1] != 3'd0) &&
                    (grid[scan_base + 8'd2] != 3'd0) && (grid[scan_base + 8'd3] != 3'd0) &&
                    (grid[scan_base + 8'd4] != 3'd0) && (grid[scan_base + 8'd5] != 3'd0) &&
                    (grid[scan_base + 8'd6] != 3'd0) && (grid[scan_base + 8'd7] != 3'd0) &&
                    (grid[scan_base + 8'd8] != 3'd0) && (grid[scan_base + 8'd9] != 3'd0);

    // ---------------- Рендер ----------------
    wire [15:0] cur_mask = get_piece_mask(cur_type, cur_rot);
    wire signed [5:0] rel_x = $signed({1'b0, rnd_c}) - cur_x;
    wire signed [6:0] rel_y = $signed({2'b0, rnd_r}) - cur_y;
    wire in_piece_box = (rel_x >= 0 && rel_x < 4 && rel_y >= 0 && rel_y < 4);
    wire piece_pixel  = in_piece_box && cur_mask[15 - {rel_y[1:0], rel_x[1:0]}] && !game_over;
    wire [7:0] rnd_addr = (rnd_r * 8'd10) + {4'd0, rnd_c};

    integer idx_i;

    always @(posedge clk) begin
        if (rst) begin
            g_state    <= G_RESET;
            lines_cnt  <= 0;
            ev_line    <= 1'b0;
            ev_move    <= 1'b0;
            ev_rotate  <= 1'b0;
            ev_lock    <= 1'b0;
            ev_spawn   <= 1'b0;
            ev_gameover<= 1'b0;
            draw_req   <= 1'b0;
            go_drawn   <= 1'b0;
            grav_cnt   <= 0;
        end else begin
            // Импульсы событий - по умолчанию 0, выставляются в конкретных состояниях
            ev_line     <= 1'b0;
            ev_move     <= 1'b0;
            ev_rotate   <= 1'b0;
            ev_lock     <= 1'b0;
            ev_spawn    <= 1'b0;
            ev_gameover <= 1'b0;

            case (g_state)
                G_RESET: begin
                    for (idx_i = 0; idx_i < 200; idx_i = idx_i + 1)
                        grid[idx_i] <= 3'd0;
                    lines_cnt <= 0;
                    go_drawn  <= 0;
                    g_state   <= G_SPAWN;
                end

                G_SPAWN: begin
                    cur_type  <= (lfsr[2:0] == 3'd7) ? 3'd2 : lfsr[2:0];
                    cur_rot   <= 2'd0;
                    cur_x     <= 5'sd3;
                    cur_y     <= 6'sd0;
                    cand_rot  <= 2'd0;
                    cand_x    <= 5'sd3;
                    cand_y    <= 6'sd0;
                    move_kind <= 2'd3;
                    chk_idx   <= 0;
                    collision <= 0;
                    ev_spawn  <= 1'b1;              // событие «новая фигура»
                    g_state   <= G_CHECK;
                end

                G_PLAY: begin
                    grav_cnt <= grav_cnt + 1;
                    if (grav_cnt >= (soft_drop ? 26'd6_000_000 : 26'd50_000_000)) begin
                        grav_cnt  <= 0;
                        cand_x    <= cur_x;
                        cand_y    <= cur_y + 6'sd1;
                        cand_rot  <= cur_rot;
                        move_kind <= 2'd0;
                        chk_idx   <= 0;
                        collision <= 0;
                        g_state   <= G_CHECK;
                    end else if (move_left) begin
                        cand_x    <= cur_x - 5'sd1;
                        cand_y    <= cur_y;
                        cand_rot  <= cur_rot;
                        move_kind <= 2'd1;
                        chk_idx   <= 0;
                        collision <= 0;
                        g_state   <= G_CHECK;
                    end else if (move_right) begin
                        cand_x    <= cur_x + 5'sd1;
                        cand_y    <= cur_y;
                        cand_rot  <= cur_rot;
                        move_kind <= 2'd2;
                        chk_idx   <= 0;
                        collision <= 0;
                        g_state   <= G_CHECK;
                    end else if (rotate) begin
                        cand_x    <= cur_x;
                        cand_y    <= cur_y;
                        cand_rot  <= cur_rot + 2'd1;
                        move_kind <= 2'd3;
                        chk_idx   <= 0;
                        collision <= 0;
                        g_state   <= G_CHECK;
                    end
                end

                G_CHECK: begin
                    if (bit_set && !in_bounds)
                        collision <= 1'b1;
                    else if (bit_set && in_bounds && grid[chk_addr] != 3'd0)
                        collision <= 1'b1;

                    if (chk_idx < 4'd15) begin
                        chk_idx <= chk_idx + 1;
                    end else begin
                        if (!collision) begin
                            cur_x   <= cand_x;
                            cur_y   <= cand_y;
                            cur_rot <= cand_rot;
                            // событие движения/поворота - только при успехе
                            if (move_kind == 2'd1 || move_kind == 2'd2) ev_move   <= 1'b1;
                            if (move_kind == 2'd3)                       ev_rotate <= 1'b1;
                            rnd_c   <= 0;
                            rnd_r   <= 0;
                            g_state <= G_RENDER_REQ;
                        end else if (move_kind == 2'd0) begin
                            // гравитация упёрлась - фиксируем ТЕКУЩУЮ позицию
                            chk_idx <= 0;
                            g_state <= G_LOCK;
                        end else if (cur_y == 6'sd0 && move_kind == 2'd3) begin
                            rnd_c      <= 0;
                            rnd_r      <= 0;
                            go_drawn   <= 0;
                            ev_gameover<= 1'b1;           // событие «game over»
                            g_state    <= G_GAMEOVER;
                        end else begin
                            // неудачное движение/поворот - возврат в игру
                            g_state <= G_PLAY;
                        end
                    end
                end

                G_LOCK: begin
                    // FIX: используем cur_* и lock_*, а не cand_*
                    if (lock_bit && lock_in_bounds)
                        grid[lock_addr] <= cur_type + 3'd1;
                    if (chk_idx < 4'd15) begin
                        chk_idx <= chk_idx + 1;
                    end else begin
                        ev_lock <= 1'b1;                  // событие «фигура зафиксирована»
                        scan_r  <= 5'd19;
                        g_state <= G_LINE_SCAN;
                    end
                end

                G_LINE_SCAN: begin
                    if (row_full) begin
                        lines_cnt <= lines_cnt + 1;
                        ev_line   <= 1'b1;                // 1 импульс на каждую сгоревшую линию
                        shf_r     <= scan_r;
                        shf_c     <= 0;
                        g_state   <= G_LINE_SHIFT;
                    end else if (scan_r > 0) begin
                        scan_r <= scan_r - 1;
                    end else begin
                        g_state <= G_SPAWN;
                    end
                end

                G_LINE_SHIFT: begin
                    if (shf_r > 0)
                        grid[(shf_r * 8'd10) + {4'd0, shf_c}] <= grid[((shf_r - 5'd1) * 8'd10) + {4'd0, shf_c}];
                    else
                        grid[{4'd0, shf_c}] <= 3'd0;

                    if (shf_c < 4'd9) begin
                        shf_c <= shf_c + 1;
                    end else begin
                        shf_c <= 0;
                        if (shf_r > 0) shf_r <= shf_r - 1;
                        else g_state <= G_LINE_SCAN;
                    end
                end

                G_RENDER_REQ: begin
                    if (!draw_req) begin
                        // выставляем запрос только если он ещё не выставлен
                        draw_col   <= rnd_c;
                        draw_row   <= rnd_r;
                        draw_color <= piece_pixel ? (cur_type + 3'd1) : grid[rnd_addr];
                        draw_req   <= 1'b1;
                    end else if (draw_ack) begin
                        // FIX: сбрасываем только по подтверждению, без гонки с выставлением
                        draw_req <= 1'b0;
                        if (rnd_c < 4'd9) begin
                            rnd_c <= rnd_c + 1;
                        end else begin
                            rnd_c <= 0;
                            if (rnd_r < 5'd19) rnd_r <= rnd_r + 1;
                            else               g_state <= G_PLAY;
                        end
                    end
                end

                G_GAMEOVER: begin
                    if (!go_drawn) begin
                        if (!draw_req) begin
                            draw_col   <= rnd_c;
                            draw_row   <= rnd_r;
                            draw_color <= 3'd5;
                            draw_req   <= 1'b1;
                        end else if (draw_ack) begin
                            draw_req <= 1'b0;
                            if (rnd_c < 4'd9) begin
                                rnd_c <= rnd_c + 1;
                            end else begin
                                rnd_c <= 0;
                                if (rnd_r < 5'd19) rnd_r <= rnd_r + 1;
                                else               go_drawn <= 1'b1; // FIX: конечный рендер
                            end
                        end
                    end
                    // дальше состояние висит, пока не придёт rst
                end
            endcase
        end
    end
endmodule