# pins.xdc - PYNQ-Z2 physical constraints for pynq_top

# 125 MHz PL oscillator
set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports clk_125]
create_clock -add -name sys_clk_pin -period 8.00 -waveform {0 4} [get_ports clk_125]

# buttons (BTN0..3)
set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports {btn[0]}]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports {btn[1]}]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports {btn[2]}]
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports {btn[3]}]

# slide switches (SW0, SW1)
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports {sw[0]}]
set_property -dict { PACKAGE_PIN M19 IOSTANDARD LVCMOS33 } [get_ports {sw[1]}]

# LEDs (LD0..3)
set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports {led[3]}]

# UART TX on the Raspberry-Pi header (RPIO14 = RPi TXD position)
set_property -dict { PACKAGE_PIN V6  IOSTANDARD LVCMOS33 } [get_ports uart_txd]

# HDMI TX (TMDS pairs wired DIRECTLY to PL pins - no external PHY)
set_property -dict { PACKAGE_PIN L16 IOSTANDARD TMDS_33 } [get_ports tmds_clk_p]
set_property -dict { PACKAGE_PIN L17 IOSTANDARD TMDS_33 } [get_ports tmds_clk_n]
set_property -dict { PACKAGE_PIN K17 IOSTANDARD TMDS_33 } [get_ports {tmds_data_p[0]}]
set_property -dict { PACKAGE_PIN K18 IOSTANDARD TMDS_33 } [get_ports {tmds_data_n[0]}]
set_property -dict { PACKAGE_PIN K19 IOSTANDARD TMDS_33 } [get_ports {tmds_data_p[1]}]
set_property -dict { PACKAGE_PIN J19 IOSTANDARD TMDS_33 } [get_ports {tmds_data_n[1]}]
set_property -dict { PACKAGE_PIN J18 IOSTANDARD TMDS_33 } [get_ports {tmds_data_p[2]}]
set_property -dict { PACKAGE_PIN H18 IOSTANDARD TMDS_33 } [get_ports {tmds_data_n[2]}]

# clock-domain crossings that are BY DESIGN unsynchronised
set_false_path -from [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT0]] \
               -to   [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT1]]
