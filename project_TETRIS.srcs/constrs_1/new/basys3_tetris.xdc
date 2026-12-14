## Тактовый генератор 100 МГц
set_property -dict {PACKAGE_PIN W5 IOSTANDARD LVCMOS33} [get_ports clk]
create_clock -period 10.000 -name sys_clk_pin -waveform {0.000 5.000} -add [get_ports clk]

set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

## Кнопки управления (под вертикальную ориентацию)
set_property -dict {PACKAGE_PIN U18 IOSTANDARD LVCMOS33} [get_ports btnC]
set_property -dict {PACKAGE_PIN W19 IOSTANDARD LVCMOS33} [get_ports btnU]
set_property -dict {PACKAGE_PIN T18 IOSTANDARD LVCMOS33} [get_ports btnR]
set_property -dict {PACKAGE_PIN U17 IOSTANDARD LVCMOS33} [get_ports btnL]
set_property -dict {PACKAGE_PIN T17 IOSTANDARD LVCMOS33} [get_ports btnD]

## Тумблер SW0 (включение/выключение музыки)
set_property -dict {PACKAGE_PIN V17 IOSTANDARD LVCMOS33} [get_ports sw0]

### Светодиоды LD0..LD15 (счётчик сгоревших линий)
#set_property -dict { PACKAGE_PIN U16  IOSTANDARD LVCMOS33 } [get_ports led[0]]
#set_property -dict { PACKAGE_PIN E19  IOSTANDARD LVCMOS33 } [get_ports led[1]]
#set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports led[2]]
#set_property -dict { PACKAGE_PIN V19  IOSTANDARD LVCMOS33 } [get_ports led[3]]
#set_property -dict { PACKAGE_PIN W18  IOSTANDARD LVCMOS33 } [get_ports led[4]]
#set_property -dict { PACKAGE_PIN U15  IOSTANDARD LVCMOS33 } [get_ports led[5]]
#set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports led[6]]
#set_property -dict { PACKAGE_PIN V14  IOSTANDARD LVCMOS33 } [get_ports led[7]]
#set_property -dict { PACKAGE_PIN V13  IOSTANDARD LVCMOS33 } [get_ports led[8]]
#set_property -dict { PACKAGE_PIN V3   IOSTANDARD LVCMOS33 } [get_ports led[9]]
#set_property -dict { PACKAGE_PIN W3   IOSTANDARD LVCMOS33 } [get_ports led[10]]
#set_property -dict { PACKAGE_PIN U3   IOSTANDARD LVCMOS33 } [get_ports led[11]]
#set_property -dict { PACKAGE_PIN P3   IOSTANDARD LVCMOS33 } [get_ports led[12]]
#set_property -dict { PACKAGE_PIN N3   IOSTANDARD LVCMOS33 } [get_ports led[13]]
#set_property -dict { PACKAGE_PIN P1   IOSTANDARD LVCMOS33 } [get_ports led[14]]
#set_property -dict { PACKAGE_PIN L1   IOSTANDARD LVCMOS33 } [get_ports led[15]]

## Разъем PMOD JC (Дисплей MuseLab PMOD-LCD-0.96)
set_property -dict {PACKAGE_PIN K17 IOSTANDARD LVCMOS33} [get_ports lcd_cs]
set_property -dict {PACKAGE_PIN M18 IOSTANDARD LVCMOS33} [get_ports lcd_sda]
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports lcd_dc]
set_property -dict {PACKAGE_PIN P18 IOSTANDARD LVCMOS33} [get_ports lcd_sck]
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports lcd_rst]

## Семисегментный индикатор (Basys 3)
set_property -dict {PACKAGE_PIN W7 IOSTANDARD LVCMOS33} [get_ports {seg_data[0]}]
set_property -dict {PACKAGE_PIN W6 IOSTANDARD LVCMOS33} [get_ports {seg_data[1]}]
set_property -dict {PACKAGE_PIN U8 IOSTANDARD LVCMOS33} [get_ports {seg_data[2]}]
set_property -dict {PACKAGE_PIN V8 IOSTANDARD LVCMOS33} [get_ports {seg_data[3]}]
set_property -dict {PACKAGE_PIN U5 IOSTANDARD LVCMOS33} [get_ports {seg_data[4]}]
set_property -dict {PACKAGE_PIN V5 IOSTANDARD LVCMOS33} [get_ports {seg_data[5]}]
set_property -dict {PACKAGE_PIN U7 IOSTANDARD LVCMOS33} [get_ports {seg_data[6]}]

set_property -dict {PACKAGE_PIN U2 IOSTANDARD LVCMOS33} [get_ports {seg_an[0]}]
set_property -dict {PACKAGE_PIN U4 IOSTANDARD LVCMOS33} [get_ports {seg_an[1]}]
set_property -dict {PACKAGE_PIN V4 IOSTANDARD LVCMOS33} [get_ports {seg_an[2]}]
set_property -dict {PACKAGE_PIN W4 IOSTANDARD LVCMOS33} [get_ports {seg_an[3]}]

## Разъем PMOD JB (Аудиомодуль PMOD-Audio V1.2 -> JB7)
set_property -dict {PACKAGE_PIN A15 IOSTANDARD LVCMOS33} [get_ports audio_out]

#set_input_delay -clock sys_clk_pin 5.000 [get_ports {btnC btnL btnR btnU btnD sw0}]
#set_output_delay -clock sys_clk_pin 5.000 [get_ports {lcd_cs lcd_sda lcd_dc lcd_sck lcd_rst audio_out}]

set_property SLEW SLOW [get_ports audio_out]
## Объявляем медленные/асинхронные интерфейсы как false path
## Это убирает TIMING-18 и не заставляет анализатор проверять бессмысленные пути
set_false_path -from [get_ports {btnC btnL btnR btnU btnD sw0}]
set_false_path -to [get_ports {lcd_cs lcd_sda lcd_dc lcd_sck lcd_rst audio_out}]