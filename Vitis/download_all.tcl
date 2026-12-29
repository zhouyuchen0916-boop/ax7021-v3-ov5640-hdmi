# AX7021 V3.0 / Zynq-7020, Vitis XSCT 2023.1.
# One RAM-only download: PL bitstream + PS initialization + Cortex-A9 ELF.
# The caller passes an owned, short SUBST root to avoid Windows path issues.
if {[llength $argv] != 1} {
    puts stderr "Usage: xsct download_all.tcl <project-root>"
    exit 2
}
set root [string trimright [string map {\\ /} [lindex $argv 0]] /]
set bit_file "$root/Vivado/design_1_wrapper.bit"
set elf_file "$root/Vitis/manual_build/an5642_single.elf"
set ps_init "$root/Vitis/design_1_wrapper/hw/ps7_init.tcl"
if {![file isfile $ps_init]} { set ps_init "$root/Vitis/tmp/one_click/ps7_init.tcl" }
set stage "input check"
set connected 0
if {[catch {
    foreach required_file [list $bit_file $elf_file $ps_init] {
        if {![file isfile $required_file] || [file size $required_file] == 0} {
            error "Required input missing or empty: $required_file"
        }
    }
    set stage "connect JTAG"
    puts "STEP 1/5: connect to local hw_server"
    connect
    set connected 1
    puts "JTAG_TARGETS_BEGIN"
    puts [targets]
    puts "JTAG_TARGETS_END"
    set stage "select Cortex-A9 core 0"
    # -set refuses an empty or ambiguous target list; never silently picks a board.
    targets -set -nocase -filter {name =~ "ARM*#0"}
    set stage "system reset"
    puts "STEP 2/5: reset Zynq"
    rst -system
    after 1000
    targets -set -nocase -filter {name =~ "ARM*#0"}
    catch {stop}
    set stage "PL bitstream"
    puts "STEP 3/5: program PL: $bit_file"
    fpga $bit_file
    set stage "PS and DDR initialization"
    puts "STEP 4/5: initialize PS clocks and DDR"
    source $ps_init
    ps7_init
    ps7_post_config
    set stage "PS application"
    puts "STEP 5/5: download and run: $elf_file"
    dow $elf_file
    con
} message]} {
    puts stderr "AX7021_DOWNLOAD_FAILED at ${stage}: $message"
    puts stderr "Check board power, JTAG USB data cable, boot mode and drivers."
    if {$connected} {catch {disconnect}}
    exit 1
}
catch {disconnect}
puts "AX7021_DOWNLOAD_OK"
puts "Application started. UART: 115200 8N1. View HDMI through the capture card."
exit 0
