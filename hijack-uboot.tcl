# Load a custom U-Boot into RAM over JTAG/SWD on the Meraki MR33 (IPQ4029).

# Stop OpenOCD's background polling so we can drive reset/DAP state by hand
# without it fighting us mid-sequence.
poll off

# Select cpu0 as the active target for the commands below.
targets IPQ4029.cpu0

# Power up the Debug Access Port (CSYSPWRUPREQ/CDBGPWRUPREQ bits) so the DAP
# is actually usable; without this, register/memory access can fail or stick.
if { [using_jtag] } {
   # CSYSPWRUPREQ CDBGPWRUPREQ STICKYERR STICKYCMP STICKYORUN
   IPQ4029.dap dpreg 0x4 0x50000032
} elseif { [using_swd] } {
   # ORUNERRCLR WDERRCLR STKERRCLR STKCMPCLR
   # https://support.arm.com/documentation/ihi0031/a/Debug-Port-Registers/Debug-Port--DP--register-descriptions/The-AP-Abort-Register--ABORT?lang=en
   IPQ4029.dap dpreg 0x0 0x1e
   # CSYSPWRUPREQ CDBGPWRUPREQ
   # https://support.arm.com/documentation/ihi0031/a/Debug-Port-Registers/Debug-Port--DP--register-descriptions/The-Control-Status-Register--CTRL-STAT?lang=en
   IPQ4029.dap dpreg 0x4 0x50000000
}
sleep 50

# Probe cpu0 again now that the DAP is powered, to refresh OpenOCD's view of it.
IPQ4029.cpu0 arp_examine

if { [using_jtag] } {
   # Pulse the system reset line (SRST) to put the SoC boot ROM/SBL back into a
   # known early state, then release it and give the chip time to come back up.
   adapter assert srst
   sleep 150
   adapter deassert srst
} elseif { [using_swd] } {
   # Initialize core debug (reset)
   cortex_a dbginit
}
sleep 500

# Re-power the DAP and re-examine cpu0 after the reset, since the reset can
# drop debug power again. The extra sleep lets early boot code run its course
# before we interrupt it.
if { [using_jtag] } {
   IPQ4029.dap dpreg 0x4 0x50000032
} elseif { [using_swd] } {
   IPQ4029.dap dpreg 0x0 0x1e
   IPQ4029.dap dpreg 0x4 0x50000000
}
sleep 50
IPQ4029.cpu0 arp_examine
sleep 1000

# At this point cpu0 is running the factory U-Boot (it has not yet loaded/
# booted Linux). Halt it right there, load our own U-Boot image into RAM,
# point the program counter at its entry address, and let the core run from
# there instead - replacing the factory U-Boot before it gets to Linux.
halt
load_image u-boot.bin 0x86000000 bin
reg pc 0x86000000
resume

# Notes / things that were tried but are not currently needed:
#
## Step 3: CRITICAL - Clear and invalidate caches to force CPU to fetch the new code
#IPQ4029.cpu0 cache l1 d flush_all
#IPQ4029.cpu0 cache l1 i inval_all
#IPQ4029.cpu0 cache l2x flush_all
