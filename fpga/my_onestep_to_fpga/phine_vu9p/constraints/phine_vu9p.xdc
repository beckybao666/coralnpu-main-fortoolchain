###############################################################################
# PHINE PD-VU9P-LSI SOLO minimal board constraints
###############################################################################
#
# Source documents:
#   - PD-VU9P-SOLO-UG_PHINE.2024.02.P3_2503.pdf
#   - PD-VU9P-LSI_PINLIST_20221013.xlsx
#   - Pinlist/CLK/gclk.xdc
#   - Pinlist/IO/IO.xdc
#   - IP/Backdoor/FPGA_VU9P.xdc
#
# This constraint file only binds the minimal UART smoke bring-up pins:
#   - 200 MHz differential board oscillator;
#   - active-low user push switch used as reset;
#   - USB-UART RX/TX;
#   - two user LEDs.
#
# Do not directly source the vendor full-board FPGA_VU9P_loc.xdc for this
# project.  It constrains many ports that are not present in the current
# CoralNPU top-level wrapper.

###############################################################################
# 200 MHz board oscillator
###############################################################################
#
# PHINE signal names:
#   FP_200M_CLK_P : BC10
#   FP_200M_CLK_N : BD10

set_property PACKAGE_PIN BC10 [get_ports {FP_200M_CLK_P}]
set_property PACKAGE_PIN BD10 [get_ports {FP_200M_CLK_N}]
set_property IOSTANDARD LVDS [get_ports {FP_200M_CLK_P}]
set_property IOSTANDARD LVDS [get_ports {FP_200M_CLK_N}]
set_property DIFF_TERM_ADV TERM_100 [get_ports {FP_200M_CLK_P}]

create_clock -period 5.000 -name fp_clk_200m [get_ports {FP_200M_CLK_P}]

###############################################################################
# User push switch reset
###############################################################################
#
# FP_PSW is normally high and goes low when pressed.

set_property PACKAGE_PIN AR20 [get_ports {FP_PSW}]
set_property IOSTANDARD LVCMOS18 [get_ports {FP_PSW}]

###############################################################################
# USB-UART
###############################################################################

set_property PACKAGE_PIN BD18 [get_ports {FP_USB_UART_RX}]
set_property PACKAGE_PIN BD20 [get_ports {FP_USB_UART_TX}]
set_property IOSTANDARD LVCMOS18 [get_ports {FP_USB_UART_RX}]
set_property IOSTANDARD LVCMOS18 [get_ports {FP_USB_UART_TX}]

###############################################################################
# User LEDs
###############################################################################
#
# PHINE user LEDs are active-high.  Use only LED1/LED2 for the current minimal
# bring-up path.  LED3/LED4 share package pins with LocalBus reset signals in
# the pin list and are intentionally left unused here.

set_property PACKAGE_PIN BE19 [get_ports {FP_LED[0]}]
set_property PACKAGE_PIN BD17 [get_ports {FP_LED[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {FP_LED[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports {FP_LED[1]}]
