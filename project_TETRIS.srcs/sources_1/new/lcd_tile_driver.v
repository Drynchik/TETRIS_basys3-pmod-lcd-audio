`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12.12.2026 13:41:29
// Design Name: 
// Module Name: lcd_tile_driver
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

module lcd_tile_driver (
    input  wire       clk,
    input  wire       rst,
    input  wire       draw_req,
    output reg        draw_ack,
    input  wire [3:0] tile_col,
    input  wire [4:0] tile_row,
    input  wire [2:0] tile_color,
    output reg        lcd_cs,
    output reg        lcd_sda,
    output reg        lcd_dc,
    output reg        lcd_sck,
    output reg        lcd_rst
);

    reg [15:0] base_rgb;
    always @(*) begin
        case (tile_color)
            3'd0: base_rgb = 16'h0841; // Тёмно-серый фон стакана
            3'd1: base_rgb = 16'h07FF; // I - Голубой
            3'd2: base_rgb = 16'hFFE0; // O - Жёлтый
            3'd3: base_rgb = 16'hF81F; // T - Фиолетовый
            3'd4: base_rgb = 16'h07E0; // S - Зелёный
            3'd5: base_rgb = 16'hF800; // Z - Красный
            3'd6: base_rgb = 16'h001F; // J - Синий
            3'd7: base_rgb = 16'hFD20; // L - Оранжевый
        endcase
    end

    reg [8:0] init_rom [0:17];
    initial begin
        init_rom[0]  = 9'h0_11; // SLPOUT
        init_rom[1]  = 9'h0_21; // INVON
        init_rom[2]  = 9'h0_3A; // COLMOD
        init_rom[3]  = 9'h1_05; // RGB565
        init_rom[4]  = 9'h0_36; // MADCTL
        init_rom[5]  = 9'h1_08; // Портретная ориентация
        init_rom[6]  = 9'h0_2A; // CASET (26..105)
        init_rom[7]  = 9'h1_00;
        init_rom[8]  = 9'h1_1A;
        init_rom[9]  = 9'h1_00;
        init_rom[10] = 9'h1_69;
        init_rom[11] = 9'h0_2B; // RASET (1..160)
        init_rom[12] = 9'h1_00;
        init_rom[13] = 9'h1_01;
        init_rom[14] = 9'h1_00;
        init_rom[15] = 9'h1_A0;
        init_rom[16] = 9'h0_29; // DISPON
        init_rom[17] = 9'h0_2C; // RAMWR
    end

    wire [7:0] win_x0 = 8'd31 + (tile_col * 8'd7);
    wire [7:0] win_x1 = win_x0 + 8'd6;
    wire [7:0] win_y0 = 8'd16 + (tile_row * 8'd7);
    wire [7:0] win_y1 = win_y0 + 8'd6;

    reg [3:0] cmd_idx = 0;
    reg [8:0] win_cmd;
    always @(*) begin
        case (cmd_idx)
            4'd0:  win_cmd = 9'h0_2A;
            4'd1:  win_cmd = 9'h1_00;
            4'd2:  win_cmd = {1'b1, win_x0};
            4'd3:  win_cmd = 9'h1_00;
            4'd4:  win_cmd = {1'b1, win_x1};
            4'd5:  win_cmd = 9'h0_2B;
            4'd6:  win_cmd = 9'h1_00;
            4'd7:  win_cmd = {1'b1, win_y0};
            4'd8:  win_cmd = 9'h1_00;
            4'd9:  win_cmd = {1'b1, win_y1};
            4'd10: win_cmd = 9'h0_2C;
            default: win_cmd = 9'h0_00;
        endcase
    end

    reg [13:0] clr_cnt = 0;
    wire [6:0] scr_x = clr_cnt % 80;
    wire [7:0] scr_y = clr_cnt / 80;
    wire is_border = ((scr_x == 4 || scr_x == 75) && (scr_y >= 14 && scr_y <= 155)) ||
                     ((scr_y == 14 || scr_y == 155) && (scr_x >= 4 && scr_x <= 75));
    wire [15:0] bg_pixel = is_border ? 16'hFFFF : 16'h0000;

    reg [5:0] pix_idx = 0;
    wire [2:0] px_x = pix_idx % 7;
    wire [2:0] px_y = pix_idx / 7;
    wire [15:0] tile_pixel = (tile_color != 3'd0 && (px_x == 3'd6 || px_y == 3'd6)) ? 16'h0000 : base_rgb;

    localparam S_RST_LOW    = 4'd0,
               S_RST_HIGH   = 4'd1,
               S_INIT_SEND  = 4'd2,
               S_SLPOUT_WT  = 4'd3,
               S_CLEAR_HI   = 4'd4,
               S_CLEAR_LO   = 4'd5,
               S_IDLE       = 4'd6,
               S_TILE_CMD   = 4'd7,
               S_TILE_HI    = 4'd8,
               S_TILE_LO    = 4'd9,
               S_SPI_SHIFT  = 4'd10;

    reg [3:0]  state      = S_RST_LOW;
    reg [3:0]  next_state = S_RST_LOW;
    reg [23:0] delay_cnt  = 0;
    reg [4:0]  init_idx   = 0;

    reg [7:0]  spi_data   = 0;
    reg [3:0]  spi_bit    = 0;
    reg [2:0]  spi_div    = 0;

    always @(posedge clk) begin
        if (rst) begin
            state     <= S_RST_LOW;
            delay_cnt <= 0;
            init_idx  <= 0;
            clr_cnt   <= 0;
            draw_ack  <= 1'b0;
            lcd_cs    <= 1'b1;
            lcd_rst   <= 1'b0;
            lcd_sck   <= 1'b0;
        end else begin
            draw_ack <= 1'b0;
            case (state)
                S_RST_LOW: begin
                    lcd_rst <= 1'b0;
                    lcd_cs  <= 1'b1;
                    if (delay_cnt < 24'd2_000_000) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        state     <= S_RST_HIGH;
                    end
                end

                S_RST_HIGH: begin
                    lcd_rst <= 1'b1;
                    if (delay_cnt < 24'd12_000_000) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        init_idx  <= 0;
                        state     <= S_INIT_SEND;
                    end
                end

                S_INIT_SEND: begin
                    lcd_cs   <= 1'b0;
                    lcd_dc   <= init_rom[init_idx][8];
                    spi_data <= init_rom[init_idx][7:0];
                    spi_bit  <= 0;
                    spi_div  <= 0;
                    state    <= S_SPI_SHIFT;
                    if (init_idx == 0) next_state <= S_SLPOUT_WT;
                    else if (init_idx == 17) begin
                        clr_cnt    <= 0;
                        next_state <= S_CLEAR_HI;
                    end else next_state <= S_INIT_SEND;
                    init_idx <= init_idx + 1;
                end

                S_SLPOUT_WT: begin
                    if (delay_cnt < 24'd12_000_000) delay_cnt <= delay_cnt + 1;
                    else begin
                        delay_cnt <= 0;
                        state     <= S_INIT_SEND;
                    end
                end

                S_CLEAR_HI: begin
                    lcd_dc     <= 1'b1;
                    spi_data   <= bg_pixel[15:8];
                    spi_bit    <= 0;
                    spi_div    <= 0;
                    next_state <= S_CLEAR_LO;
                    state      <= S_SPI_SHIFT;
                end

                S_CLEAR_LO: begin
                    lcd_dc   <= 1'b1;
                    spi_data <= bg_pixel[7:0];
                    spi_bit  <= 0;
                    spi_div  <= 0;
                    if (clr_cnt < 14'd12799) begin
                        clr_cnt    <= clr_cnt + 1;
                        next_state <= S_CLEAR_HI;
                    end else begin
                        next_state <= S_IDLE;
                    end
                    state <= S_SPI_SHIFT;
                end

                S_IDLE: begin
                    if (draw_req) begin
                        cmd_idx <= 0;
                        state   <= S_TILE_CMD;
                    end
                end

                S_TILE_CMD: begin
                    lcd_dc   <= win_cmd[8];
                    spi_data <= win_cmd[7:0];
                    spi_bit  <= 0;
                    spi_div  <= 0;
                    state    <= S_SPI_SHIFT;
                    if (cmd_idx == 4'd10) begin
                        pix_idx    <= 0;
                        next_state <= S_TILE_HI;
                    end else begin
                        cmd_idx    <= cmd_idx + 1;
                        next_state <= S_TILE_CMD;
                    end
                end

                S_TILE_HI: begin
                    lcd_dc     <= 1'b1;
                    spi_data   <= tile_pixel[15:8];
                    spi_bit    <= 0;
                    spi_div    <= 0;
                    next_state <= S_TILE_LO;
                    state      <= S_SPI_SHIFT;
                end

                S_TILE_LO: begin
                    lcd_dc   <= 1'b1;
                    spi_data <= tile_pixel[7:0];
                    spi_bit  <= 0;
                    spi_div  <= 0;
                    if (pix_idx < 6'd48) begin
                        pix_idx    <= pix_idx + 1;
                        next_state <= S_TILE_HI;
                    end else begin
                        draw_ack   <= 1'b1;
                        next_state <= S_IDLE;
                    end
                    state <= S_SPI_SHIFT;
                end

                S_SPI_SHIFT: begin
                    spi_div <= spi_div + 1;
                    if (spi_div == 3'd0) begin
                        lcd_sck <= 1'b0;
                        lcd_sda <= spi_data[7];
                    end else if (spi_div == 3'd4) begin
                        lcd_sck <= 1'b1;
                    end else if (spi_div == 3'd7) begin
                        lcd_sck <= 1'b0;
                        if (spi_bit == 4'd7) state <= next_state;
                        else begin
                            spi_bit  <= spi_bit + 1;
                            spi_data <= {spi_data[6:0], 1'b0};
                        end
                    end
                end
            endcase
        end
    end
endmodule
