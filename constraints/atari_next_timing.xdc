# Timing exceptions, read after atari_next_issue5.xdc (which defines the 50 MHz clock; the MMCM output clocks are derived).
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Every other path is a normal single-cycle path. In particular these stay as they are:
#   beat_* -> pins, clk_sys -> clk_mem, E0 -> E1                               8.815 ns
#   acap_* -> port A / port O result, clk_cap -> clk_sys, E3 + 2.755 -> E0     6.060 ns
#   slot phase, clk_mem falling -> clk_cap                                     7.163 ns
# E0..E3 are the four clk_mem edges of a clk_sys period, E0 is the clk_sys edge (see rtl/platform/sram_tdm.vhd).

# ---- multiboot: trigger level from clk_sys into the first synchroniser flip-flop (clk_icap)
set_false_path -to [get_pins -hier -filter {NAME =~ *reload_i/trg_s_reg[0]/D}]

# ---- objects of the SRAM controller
set c_sys [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *clocks_i/mmcm_i/CLKOUT0}]]
set c_mem [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *clocks_i/mmcm_i/CLKOUT1}]]
set c_cap [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *clocks_i/mmcm_i/CLKOUT2}]]

# registers loaded at the start of a slot (clk_mem): IOB outputs, WE and three-state ODDR, write flag, V attributes
set r_slot [get_cells -hier -filter {IS_SEQUENTIAL && (NAME =~ *core_i/mem/pin_* || NAME =~ *core_i/mem/g_data*pin_tri_i || NAME =~ *core_i/mem/wr_held_reg* || NAME =~ *core_i/mem/vpipe_*)}]
# access of port A / O (clk_sys)
set r_beat [get_cells -hier -filter {IS_SEQUENTIAL && NAME =~ *core_i/mem/beat_*}]
# attributes of the V access (clk_mem) and captured V data (clk_cap)
set r_vpipe [get_cells -hier -filter {IS_SEQUENTIAL && NAME =~ *core_i/mem/vpipe_*}]
set r_vcap [get_cells -hier -filter {IS_SEQUENTIAL && NAME =~ *core_i/mem/vcap_*}]
set r_acap [get_cells -hier -filter {IS_SEQUENTIAL && NAME =~ *core_i/mem/acap_*}]

# ---- port V request, clk_sys -> clk_mem: launched at E0, used only at E3 (slot_first = slot_v = 1).
# Third capture edge = 26.45 ns; hold is checked at the launch edge E0.
set_multicycle_path 3 -setup -end -from $c_sys -to $r_slot
set_multicycle_path 2 -hold  -end -from $c_sys -to $r_slot
# The A / O registers go to the same flip-flops but are used at E1: they keep one clk_mem period (8.815 ns).
# "-from cells" has priority over "-from clock".
set_multicycle_path 1 -setup -end -from $r_beat -to $r_slot
set_multicycle_path 0 -hold  -end -from $r_beat -to $r_slot

# ---- port V read data back into a port V request (address made from v_rdata), clk_cap -> clk_mem:
# launched at E1 + 2.755, used only at E3. Second capture edge = 14.87 ns; hold is checked at E1.
set_multicycle_path 2 -setup -end -from $r_vcap -to $r_slot
set_multicycle_path 1 -hold  -end -from $r_vcap -to $r_slot

# ---- port V read data into the core, clk_cap -> clk_sys: the registers change only at E1 + 2.755 (take_v),
# captured at the next E0 = 23.69 ns. The default would be the launch edge E3 + 2.755 (6.06 ns), two
# clk_cap periods later, so the launch edge is moved back by two.
set_multicycle_path 3 -setup -start -from $r_vcap -to $c_sys
set_multicycle_path 2 -hold  -start -from $r_vcap -to $c_sys

# ---- attributes of the V access, clk_mem -> clk_cap: change only at E3, taken over with the read data at
# E1 + 2.755 of the next period = third clk_cap edge, 20.39 ns. The previous take-over was at E1 + 2.755, 14.87 ns
# before the change, so the hold edge (E2 + 2.755) is on the safe side.
set_multicycle_path 3 -setup -end -from $r_vpipe -to $r_vcap
set_multicycle_path 2 -hold  -end -from $r_vpipe -to $r_vcap

# ---- SRAM data pads to the port A / O capture registers. These are fabric flip-flops, so the route has to be bounded
# (input buffer + route + setup). Budget: 20.385 ns - tAA 10 ns = 10.4 ns for output, board and this path.
set_max_delay 4.5 -datapath_only -from [get_ports {ram_data_io[*]}] -to $r_acap
