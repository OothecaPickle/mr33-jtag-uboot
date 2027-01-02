# Load a custom U-Boot into RAM over JTAG/SWD on the Meraki MR33 (IPQ4029).

# Stop OpenOCD's background polling so we can drive DAP state by hand
# without it fighting us mid-sequence.
poll off

# Select cpu0 as the active target for the commands below.
targets IPQ4029.cpu0

# Power up the Debug Access Port (CSYSPWRUPREQ/CDBGPWRUPREQ bits) so the DAP
# is actually usable; without this, register/memory access can fail or stick.
if { [using_jtag] } {
   # CSYSPWRUPREQ CDBGPWRUPREQ CDBGRSTREQ STICKYERR STICKYCMP STICKYORUN
   IPQ4029.dap dpreg 0x4 0x54000032
} elseif { [using_swd] } {
   # ORUNERRCLR WDERRCLR STKERRCLR STKCMPCLR
   # https://support.arm.com/documentation/ihi0031/a/Debug-Port-Registers/Debug-Port--DP--register-descriptions/The-AP-Abort-Register--ABORT?lang=en
   IPQ4029.dap dpreg 0x0 0x1e
   # CSYSPWRUPREQ CDBGPWRUPREQ CDBGRSTREQ
   # https://support.arm.com/documentation/ihi0031/a/Debug-Port-Registers/Debug-Port--DP--register-descriptions/The-Control-Status-Register--CTRL-STAT?lang=en
   IPQ4029.dap dpreg 0x4 0x54000000
}
sleep 50

# Probe cpu0 again now that the DAP is powered, to refresh OpenOCD's view of it.
# The sleep lets early boot code run its course before we interrupt it.
# (meant to ensure the Meraki is in U-Boot, not PBL or SBL1, when cpu0 is halted)
IPQ4029.cpu0 arp_examine
sleep 1500

# At this point cpu0 is running the factory U-Boot (it has not yet loaded/
# booted Linux). Halt it right there, load our own U-Boot image into RAM,
# point the program counter at its entry address, and let the core run from
# there instead - replacing the factory U-Boot before it gets to Linux.
halt
load_image u-boot.bin 0x86000000 bin
reg pc 0x86000000

# halmartin "U-Boot 2017.07-DEVEL (Jun 13 2025 - 19:01:58 +0000)" (0x87300000 entry address)
#load_image u-boot.devel.elf 0x0 elf
#reg pc 0x87300000

# Meraki "U-Boot 2012.07-g97ab7f1 [local,local] (Oct 06 2016 - 13:07:25)" (0x87300000 entry address)
#load_image u-boot.meraki.2012.elf 0x0 elf
#reg pc 0x87300000
#
# DOES NOT WORK
# 
# [...]
#    Uncompressing Kernel Image ... data abort
# pc : [<8f1aa27c>]	   lr : [<8f136cdc>]
# sp : 8f0e991c  ip : 0000000a	 fp : 840000e4
# r10: 00000001  r9 : 00800000	 r8 : 8f0e9f68
# r7 : 80208000  r6 : 8f0e99ac	 r5 : fffffff1  r4 : 8f0e9934
# r3 : 8f1d5ea8  r2 : 00002530	 r1 : 00000001  r0 : a00000d3
# Flags: NzCv  IRQs off  FIQs off  Mode SVC_32
# Resetting CPU ...
#
# resetting ...

# Meraki "U-Boot 2017.07-RELEASE-g78ed34f31579 (Sep 29 2017 - 07:43:44 -0700)" (0x87300000 entry address)
#load_image u-boot.meraki.2017.elf 0x0 elf
#reg pc 0x87300000

resume

# Notes / things that were tried but are not currently needed:
#
# Clear and invalidate caches to force CPU to fetch the new code
#IPQ4029.cpu0 cache l1 d flush_all
#IPQ4029.cpu0 cache l1 i inval_all
#IPQ4029.cpu0 cache l2x flush_all
