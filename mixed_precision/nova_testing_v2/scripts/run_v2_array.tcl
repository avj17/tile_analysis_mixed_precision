# Genus: synthesise the fixed (v2) unified array once, then annotate each
# precision's VCD and report power. Same setup as the October run.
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
# v2 array.sv defaults to 4x4. Do NOT use `elaborate -parameters`: it renames the
# design (sysarray_ROWS8_...), which breaks the /designs/sysarray path in the
# execute_jobs override above and segfaults syn_map. Instead set the defaults in
# the server copy of array.sv to ROWS = COLS = 8 before running (see review notes).
elaborate sysarray
create_clock -name clk -period 10 [get_ports clk]

syn_generic
syn_map
syn_opt

write_hdl > sysarray_v2_netlist.v
report_area   > area_v2.txt
report_timing > timing_v2.txt

# One precision at a time: INT8, INT6, INT4, INT2
foreach k {8 6 4 2} {
    puts "=== Power for INT$k ==="
    read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_${k}x${k}.vcd
    report_power > power_v2_${k}x${k}.txt
}
exit
