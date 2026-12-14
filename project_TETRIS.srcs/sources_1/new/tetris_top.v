//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12.12.2026 13:39:40
// Design Name: 
// Module Name: tetris_top
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
//Связывает кнопки (с подавлением дребезга), 
//игровой автомат и драйвер дисплея.
//// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns / 1ps

// ----------------------------------------------------------------------
// Верхний модуль
// ----------------------------------------------------------------------
module tetris_top (
    input  wire clk,        // 100 МГц
    input  wire btnC,       // сброс
    input  wire btnL,
    input  wire btnR,
    input  wire btnU,
    input  wire btnD,
    input  wire sw0,        // вкл/выкл звука
    output wire lcd_cs,
    output wire lcd_sda,
    output wire lcd_dc,
    output wire lcd_sck,
    output wire lcd_rst,
    output wire audio_out,
    output wire [3:0] seg_an,       // аноды
    output wire [6:0] seg_data      // сегменты
);

    // ------------------------------------------------------------------
    // Тактирование
    // ------------------------------------------------------------------
    wire clk100;
    BUFG bufg_clk (.I(clk), .O(clk100));

    // ------------------------------------------------------------------
    // Обработка кнопок: антидребезг + auto-repeat
    //   L, R, D - с авто-повтором; U (поворот) - без, чтобы фигура
    //   не крутилась без остановки при удержании
    // ------------------------------------------------------------------
    wire press_l, press_r, press_u, press_d;

    btn_debounce #(.AUTOREPEAT(1)) u_dbn_l (
        .clk(clk100), .btn(btnL), .press(press_l));

    btn_debounce #(.AUTOREPEAT(1)) u_dbn_r (
        .clk(clk100), .btn(btnR), .press(press_r));

    btn_debounce #(.AUTOREPEAT(0)) u_dbn_u (
        .clk(clk100), .btn(btnU), .press(press_u));

    btn_debounce #(.AUTOREPEAT(1)) u_dbn_d (
        .clk(clk100), .btn(btnD), .press(press_d));

    // ------------------------------------------------------------------
    // Межмодульные сигналы
    // ------------------------------------------------------------------
    wire [15:0] lines_cnt;
    wire        game_over;
    wire        ev_line, ev_move, ev_rotate, ev_lock, ev_spawn, ev_gameover;
    wire        draw_req, draw_ack;
    wire [3:0]  draw_col;
    wire [4:0]  draw_row;
    wire [2:0]  draw_color;

    // ------------------------------------------------------------------
    // Ядро
    // ------------------------------------------------------------------
    tetris_core u_core (
        .clk       (clk100),
        .rst       (btnC),
        .move_left (press_l),
        .move_right(press_r),
        .rotate    (press_u),
        .soft_drop (press_d),
        .lines_cnt (lines_cnt),

        .ev_line   (ev_line),
        .ev_move   (ev_move),
        .ev_rotate (ev_rotate),
        .ev_lock   (ev_lock),
        .ev_spawn  (ev_spawn),
        .ev_gameover(ev_gameover),

        .game_over (game_over),
        .draw_req  (draw_req),
        .draw_ack  (draw_ack),
        .draw_col  (draw_col),
        .draw_row  (draw_row),
        .draw_color(draw_color)
    );

    // ------------------------------------------------------------------
    // LCD
    // ------------------------------------------------------------------
    lcd_tile_driver u_lcd (
        .clk       (clk100),
        .rst       (btnC),
        .draw_req  (draw_req),
        .draw_ack  (draw_ack),
        .tile_col  (draw_col),
        .tile_row  (draw_row),
        .tile_color(draw_color),
        .lcd_cs    (lcd_cs),
        .lcd_sda   (lcd_sda),
        .lcd_dc    (lcd_dc),
        .lcd_sck   (lcd_sck),
        .lcd_rst   (lcd_rst)
    );

    // ------------------------------------------------------------------
    // Аудио
    // ------------------------------------------------------------------
    tetris_audio u_audio (
        .clk       (clk100),
        .rst       (btnC),
        .enable    (sw0),
        .ev_line   (ev_line),
        .ev_move   (ev_move),
        .ev_rotate (ev_rotate),
        .ev_lock   (ev_lock),
        .ev_spawn  (ev_spawn),
        .ev_gameover(ev_gameover),
        .game_over (game_over),
        .audio_out (audio_out)
    );
    
    
    seg7_display u_seg (
        .clk  (clk100),
        .rst  (btnC),
        .value(lines_cnt),
        .an   (seg_an),
        .seg  (seg_data)
    );

endmodule

