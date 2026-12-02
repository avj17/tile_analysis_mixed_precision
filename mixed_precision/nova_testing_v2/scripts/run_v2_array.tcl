# Genus script as run on sarcs1 (Dec 2, 2026). array.sv must have ROWS = COLS = 8 (default is 4).
# Do not use "elaborate -parameters": it renames the design and syn_map segfaults with the execute_jobs override.
set_db common_ui false
set_attribute power_engine legacy /
set_attribute auto_super_thread false /
set_attribute super_thread_servers {} /
set_attribute auto_ungroup none /
catch { ::rc_st::fg::execute_jobs }
namespace eval ::rc_st::fg {
    proc execute_jobs {send_cmd pass jobs keep_order fg_func fg_defs args} {
        set all_defs $fg_defs
        foreach j $jobs {
            if {[string match "/designs/*" $j]} { lappend all_defs $j } else { lappend all_defs "/designs/sysarray/subdesigns/$j" }
        }
        if {[llength $all_defs] > 0} { $fg_func $all_defs }
    }
}
set_attribute library /home/sarcs/PDK/mybox-selected/Standard_Cell/core_cell_library/9-track/tcbn65lp_220a/FE/NLDM_extracted/TSMCHOME/digital/Front_End/timing_power_noise/NLDM/tcbn65lp_220a/tcbn65lptc.lib

read_hdl -sv {mac.sv pe.sv array.sv}
elaborate sysarray
create_clock -name clk -period 10 [get_ports clk]
syn_generic
syn_map
syn_opt
write_hdl > sysarray_v2_netlist.v

read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_8x8.vcd
report_power > power_v2_8x8.txt
read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_6x6.vcd
report_power > power_v2_6x6.txt
read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_4x4.vcd
report_power > power_v2_4x4.txt
read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_2x2.vcd
report_power > power_v2_2x2.txt

report_area > area_v2.txt
report_timing > timing_v2.txt
exit
