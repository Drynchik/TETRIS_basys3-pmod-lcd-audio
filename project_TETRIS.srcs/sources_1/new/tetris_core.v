`timescale 1ns / 1ps

module tetris_core (
    input  wire        clk,
    input  wire        rst,
    input  wire        move_left,
    input  wire        move_right,
    input  wire        rotate,
    input  wire        soft_drop,
    output reg  [15:0] lines_cnt  = 0,

    output reg         ev_line    = 0,
    output reg         ev_move    = 0,
    output reg         ev_rotate  = 0,
    output reg         ev_lock    = 0,
    output reg         ev_spawn   = 0,
    output reg         ev_gameover= 0,

    output wire        game_over,
    output reg         draw_req   = 0,
    input  wire        draw_ack,
    output reg  [3:0]  draw_col   = 0,
    output reg  [4:0]  draw_row   = 0,
    output reg  [2:0]  draw_color = 0
);

    // ==================================================================
    // 1. ПОЛЕ 20x10
    // ==================================================================
    reg [2:0] grid [0:19][0:9];

    // ==================================================================
    // 2. LFSR
    // ==================================================================
    reg [15:0] lfsr = 16'hACE1;
    always @(posedge clk) begin
        if (rst) lfsr <= 16'hACE1;
        else     lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    end

    // ==================================================================
    // 3. МАСКИ ФИГУР (4x4, бит 15 = верхний левый)
    //    Типы: 0=I, 1=O, 2=T, 3=S, 4=Z, 5=J, 6=L
    // ==================================================================
    function [15:0] get_piece_mask;
        input [2:0] p_type;
        input [1:0] p_rot;
        begin
            case ({p_type, p_rot})
                // I
                5'b000_00, 5'b000_10: get_piece_mask = 16'b0000_1111_0000_0000;
                5'b000_01, 5'b000_11: get_piece_mask = 16'b0010_0010_0010_0010;
                // O (2x2, всегда одинаковый)
                5'b001_00, 5'b001_01,
                5'b001_10, 5'b001_11: get_piece_mask = 16'b0000_0110_0110_0000;
                // T
                5'b010_00: get_piece_mask = 16'b0000_1110_0100_0000;
                5'b010_01: get_piece_mask = 16'b0100_1100_0100_0000;
                5'b010_10: get_piece_mask = 16'b0100_1110_0000_0000;
                5'b010_11: get_piece_mask = 16'b0100_0110_0100_0000;
                // S
                5'b011_00, 5'b011_10: get_piece_mask = 16'b0000_0110_1100_0000;
                5'b011_01, 5'b011_11: get_piece_mask = 16'b0100_0110_0010_0000;
                // Z
                5'b100_00, 5'b100_10: get_piece_mask = 16'b0000_1100_0110_0000;
                5'b100_01, 5'b100_11: get_piece_mask = 16'b0010_0110_0100_0000;
                // J
                5'b101_00: get_piece_mask = 16'b0000_1110_0010_0000;
                5'b101_01: get_piece_mask = 16'b0100_0100_1100_0000;
                5'b101_10: get_piece_mask = 16'b1000_1110_0000_0000;
                5'b101_11: get_piece_mask = 16'b0110_0100_0100_0000;
                // L
                5'b110_00: get_piece_mask = 16'b0000_1110_1000_0000;
                5'b110_01: get_piece_mask = 16'b1100_0100_0100_0000;
                5'b110_10: get_piece_mask = 16'b0010_1110_0000_0000;
                5'b110_11: get_piece_mask = 16'b0100_0100_0110_0000;
                default:   get_piece_mask = 16'b0000_0110_0110_0000;
            endcase
        end
    endfunction

    // ==================================================================
    // 4. ТЕКУЩАЯ ФИГУРА И КАНДИДАТ
    // ==================================================================
    reg [2:0] cur_type = 0;
    reg [1:0] cur_rot  = 0;
    reg signed [4:0] cur_x = 3;
    reg signed [5:0] cur_y = 0;

    reg [1:0] cand_rot = 0;
    reg signed [4:0] cand_x = 3;
    reg signed [5:0] cand_y = 0;
    reg [1:0] move_kind = 0;

    // ==================================================================
    // 5. FSM
    // ==================================================================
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

    // G_CHECK: проверка 16 бит по одному (16 тактов, путь = 1 бит)
    reg [3:0]  chk_idx   = 0;
    reg        collision = 0;

    // G_LOCK: запись 16 бит по одному
    reg [3:0]  lock_idx  = 0;

    // G_LINE_SCAN: проверка строки по одной клетке (10 тактов на строку)
    reg [4:0]  scan_r    = 19;
    reg [3:0]  scan_c    = 0;
    reg        scan_ok   = 1;   // 1 = пока все клетки строки заняты

    // G_LINE_SHIFT
    reg [4:0]  shf_r     = 0;
    reg [3:0]  shf_c     = 0;

    // Рендер
    reg [3:0]  rnd_c     = 0;
    reg [4:0]  rnd_r     = 0;
    reg        go_drawn  = 0;

    assign game_over = (g_state == G_GAMEOVER);

    // ==================================================================
    // 6. КОМБИНАЦИОННАЯ ПРОВЕРКА ОДНОГО БИТА (G_CHECK)
    //    ВАЖНО: cand_x / cand_y уже signed - НЕ обнулять знак!
    // ==================================================================
    wire [15:0] cand_mask = get_piece_mask(cur_type, cand_rot);
    wire [1:0]  c_by = chk_idx[3:2];
    wire [1:0]  c_bx = chk_idx[1:0];
    wire        c_bit = cand_mask[15 - chk_idx];

    wire signed [5:0] c_tx = $signed(cand_x) + $signed({4'b0, c_bx});
    wire signed [6:0] c_ty = $signed(cand_y) + $signed({5'b0, c_by});
    wire c_in_bounds = (c_tx >= 0 && c_tx <= 9 && c_ty >= 0 && c_ty <= 19);
    wire c_hit = c_bit && (!c_in_bounds || grid[c_ty[4:0]][c_tx[3:0]] != 3'd0);

    // ==================================================================
    // 7. КОМБИНАЦИОННАЯ ПРОВЕРКА БИТА (G_LOCK)
    // ==================================================================
    wire [15:0] lock_mask = get_piece_mask(cur_type, cur_rot);
    wire [1:0]  l_by = lock_idx[3:2];
    wire [1:0]  l_bx = lock_idx[1:0];
    wire        l_bit = lock_mask[15 - lock_idx];

    wire signed [5:0] l_tx = $signed(cur_x) + $signed({4'b0, l_bx});
    wire signed [6:0] l_ty = $signed(cur_y) + $signed({5'b0, l_by});
    wire l_in_bounds = (l_tx >= 0 && l_tx <= 9 && l_ty >= 0 && l_ty <= 19);

    // ==================================================================
    // 8. ПРОВЕРКА КЛЕТКИ СТРОКИ (G_LINE_SCAN)
    // ==================================================================
    wire scan_cell_busy = (grid[scan_r][scan_c] != 3'd0);

    // ==================================================================
    // 9. РЕНДЕР
    // ==================================================================
    wire [15:0] cur_mask = get_piece_mask(cur_type, cur_rot);
    wire signed [5:0] rel_x = $signed({1'b0, rnd_c}) - $signed(cur_x);
    wire signed [6:0] rel_y = $signed({1'b0, rnd_r}) - $signed(cur_y);
    wire in_piece_box = (rel_x >= 0 && rel_x < 4 && rel_y >= 0 && rel_y < 4);
    wire piece_pixel  = in_piece_box &&
                        cur_mask[15 - {rel_y[1:0], rel_x[1:0]}] &&
                        !game_over;
    wire [2:0] grid_pixel = grid[rnd_r][rnd_c];

    integer i, j;

    // ==================================================================
    // 10. ОСНОВНОЙ AUTOMAT
    // ==================================================================
    always @(posedge clk) begin
        if (rst) begin
            g_state     <= G_RESET;
            lines_cnt   <= 0;
            ev_line     <= 0;
            ev_move     <= 0;
            ev_rotate   <= 0;
            ev_lock     <= 0;
            ev_spawn    <= 0;
            ev_gameover <= 0;
            draw_req    <= 0;
            go_drawn    <= 0;
            grav_cnt    <= 0;
            chk_idx     <= 0;
            collision   <= 0;
            lock_idx    <= 0;
            scan_r      <= 19;
            scan_c      <= 0;
            scan_ok     <= 1;
            shf_r       <= 0;
            shf_c       <= 0;
            rnd_c       <= 0;
            rnd_r       <= 0;
        end else begin
            ev_line     <= 0;
            ev_move     <= 0;
            ev_rotate   <= 0;
            ev_lock     <= 0;
            ev_spawn    <= 0;
            ev_gameover <= 0;

            case (g_state)

                // ------------------------------------------------------
                G_RESET: begin
                    for (i = 0; i < 20; i = i + 1)
                        for (j = 0; j < 10; j = j + 1)
                            grid[i][j] <= 3'd0;
                    lines_cnt <= 0;
                    go_drawn  <= 0;
                    g_state   <= G_SPAWN;
                end

                // ------------------------------------------------------
                G_SPAWN: begin
                    cur_type  <= (lfsr[2:0] == 3'd7) ? 3'd2 : lfsr[2:0];
                    cur_rot   <= 0;
                    cur_x     <= 5'sd3;
                    cur_y     <= 6'sd0;
                    cand_rot  <= 0;
                    cand_x    <= 5'sd3;
                    cand_y    <= 6'sd0;
                    move_kind <= 2'd3;      // проверка как при повороте
                    chk_idx   <= 0;
                    collision <= 0;
                    ev_spawn  <= 1'b1;
                    g_state   <= G_CHECK;
                end

                // ------------------------------------------------------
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

                // ------------------------------------------------------
                // Проверка 16 бит по одному (16 тактов), решение на 17-м
                // ------------------------------------------------------
                G_CHECK: begin
                    if (chk_idx < 4'd15) begin
                        if (c_hit) collision <= 1'b1;
                        chk_idx <= chk_idx + 4'd1;
                    end else begin
                        // последний бит: учитываем комбинационно!
                        if (!(collision | c_hit)) begin
                            cur_x   <= cand_x;
                            cur_y   <= cand_y;
                            cur_rot <= cand_rot;
                            if (move_kind == 2'd1 || move_kind == 2'd2) ev_move   <= 1'b1;
                            if (move_kind == 2'd3)                       ev_rotate <= 1'b1;
                            rnd_c   <= 0;
                            rnd_r   <= 0;
                            g_state <= G_RENDER_REQ;
                        end else if (move_kind == 2'd0) begin
                            lock_idx <= 0;
                            g_state  <= G_LOCK;
                        end else if (cur_y == 6'sd0 && move_kind == 2'd3) begin
                            rnd_c       <= 0;
                            rnd_r       <= 0;
                            go_drawn    <= 0;
                            ev_gameover <= 1'b1;
                            g_state     <= G_GAMEOVER;
                        end else begin
                            g_state <= G_PLAY;
                        end
                    end
                end

                // ------------------------------------------------------
                // Запись 16 бит в grid
                // ------------------------------------------------------
                G_LOCK: begin
                    if (l_bit && l_in_bounds)
                        grid[l_ty[4:0]][l_tx[3:0]] <= cur_type + 3'd1;
                    if (lock_idx < 4'd15) begin
                        lock_idx <= lock_idx + 4'd1;
                    end else begin
                        ev_lock <= 1'b1;
                        scan_r  <= 5'd19;
                        scan_c  <= 4'd0;
                        scan_ok <= 1'b1;
                        g_state <= G_LINE_SCAN;
                    end
                end

                // ------------------------------------------------------
                // Сканирование строки: по 1 клетке за такт
                // 10 тактов на строку, 200 тактов на весь скан
                // ------------------------------------------------------
                G_LINE_SCAN: begin
                    if (scan_c < 4'd10) begin
                        if (!scan_cell_busy)
                            scan_ok <= 1'b0;
                        scan_c <= scan_c + 4'd1;
                    end else begin
                        // все 10 клеток проверены
                        if (scan_ok) begin
                            // строка полная
                            lines_cnt <= lines_cnt + 16'd1;
                            ev_line   <= 1'b1;
                            shf_r     <= scan_r;
                            shf_c     <= 4'd0;
                            g_state   <= G_LINE_SHIFT;
                        end else if (scan_r > 5'd0) begin
                            scan_r  <= scan_r - 5'd1;
                            scan_c  <= 4'd0;
                            scan_ok <= 1'b1;
                        end else begin
                            g_state <= G_SPAWN;
                        end
                    end
                end

                // ------------------------------------------------------
                // Сдвиг строк вниз
                // ------------------------------------------------------
                G_LINE_SHIFT: begin
                    if (shf_r > 5'd0)
                        grid[shf_r][shf_c] <= grid[shf_r - 5'd1][shf_c];
                    else
                        grid[0][shf_c] <= 3'd0;

                    if (shf_c < 4'd9) begin
                        shf_c <= shf_c + 4'd1;
                    end else begin
                        shf_c <= 4'd0;
                        if (shf_r > 5'd0) begin
                            shf_r <= shf_r - 5'd1;
                        end else begin
                            // возврат к сканированию с той же строки
                            scan_r  <= scan_r;      // не меняем
                            scan_c  <= 4'd0;
                            scan_ok <= 1'b1;
                            g_state <= G_LINE_SCAN;
                        end
                    end
                end

                // ------------------------------------------------------
                // Рендер 200 клеток
                // ------------------------------------------------------
                G_RENDER_REQ: begin
                    if (!draw_req) begin
                        draw_col   <= rnd_c;
                        draw_row   <= rnd_r;
                        draw_color <= piece_pixel ? (cur_type + 3'd1) : grid_pixel;
                        draw_req   <= 1'b1;
                    end else if (draw_ack) begin
                        draw_req <= 1'b0;
                        if (rnd_c < 4'd9) begin
                            rnd_c <= rnd_c + 4'd1;
                        end else begin
                            rnd_c <= 4'd0;
                            if (rnd_r < 5'd19) rnd_r <= rnd_r + 5'd1;
                            else               g_state <= G_PLAY;
                        end
                    end
                end

                // ------------------------------------------------------
                // Game over
                // ------------------------------------------------------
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
                                rnd_c <= rnd_c + 4'd1;
                            end else begin
                                rnd_c <= 4'd0;
                                if (rnd_r < 5'd19) rnd_r <= rnd_r + 5'd1;
                                else               go_drawn <= 1'b1;
                            end
                        end
                    end
                end

                default: g_state <= G_RESET;
            endcase
        end
    end
endmodule