# Meraki MR33 (IPQ4029): JTAG/SWD-loaded U-Boot -> TFTP flash of OpenWrt

Boots a modified U-Boot into RAM over JTAG/SWD on a Meraki MR33.

Its `tftpsrv` command then lets a PC upload an OpenWrt initramfs image.

## Environment

| Item | Value |
|---|---|
| OpenOCD | latest from [GitHub master](https://github.com/openocd-org/openocd) |
| Adapter | DAPLink/CMSIS-DAP probe (such as [this one](https://www.aliexpress.us/item/3256805117494436.html), ~$5) or SEGGER J-Link |
| Target | Qualcomm IPQ4029, 4x Cortex-A7, `IPQ4029.cfg` |
| JTAG chain | dummy0 (0x6e8011dc, IR5), dummy1 (0xb74008ee, IR5), **cpu DAP (0x5ba00477, IR4)**, auto0 (0x000016dd, IR5), auto1 (0x0003d0e1, IR11) |
| Debug bases | cpu0..3 at 0x80040000 / 42000 / 44000 / 46000; CTIs 0x80010000... |
| RAM payload | `u-boot.bin`, loaded to `0x86000000` (SHA256 `91E190D5D62A7F289C1F123FE87D002A06943B1CA5C01EDBA65A49F238F20085`) |
| OpenWrt image | [download](https://downloads.openwrt.org/releases/25.12.6/targets/ipq40xx/generic/openwrt-25.12.6-ipq40xx-generic-meraki_mr33-initramfs-uImage.itb) |
| Flashing PC | static IP `192.168.1.10`, wired to MR33 LAN; tftp client |
| MR33 U-Boot IP | `192.168.1.1` |
| Serial | optional, 115200 8N1; **never send any input** (keypress blows an efuse, see warning) |

## Requirements

- A J-Link or other OpenOCD-compatible debug probe,
  e.g. a cheaper CMSIS-DAP or FTDI-based adapter.  
  The delays in `hijack-uboot.tcl` may need to be adjusted depending on your debugger;
  a different probe may need shorter or longer wait times to get a reliable hijack.  
  Additionally, the `adapter speed` in `IPQ4029.cfg` may require adjustment
  (probably upwards), depending on your probe.
- Wires to the MR33's debug connector pads, or a Tag-Connect TC2050-IDC cable with
  a TC2050-ARM2010 adapter ([pinout](https://www.tag-connect.com/wp-content/uploads/bsk-pdf-manager/2021/02/TC2050-ARM2010-2021.pdf))
  for a solderless connection. The ARM2010 adapter itself can be swapped for
  plain DuPont jumper wires if you don't have one.  
  Be mindful of wire length & signal integrity when wiring to the MR33.

> **WARNING - do not type on the serial console.**
> The RAM-loaded U-Boot is booby-trapped: any keypress on the UART
> blows a CPU efuse and permanently bricks the device. The flow is
> fully automatic (TFTP server + boot), so leave the UART disconnected
> or strictly read-only (RX only, never transmit).

> **Disclaimer**
> This process has been tested with both the 2012 and 2017 U-Boot versions. Use at your own risk!

> **Reliability:**
> Hijacking the bootloader before it loads Linux (and replacing it) is
> not 100% polished/reliable yet. Expect it to succeed roughly 1-2 out
> of 3 attempts. If the hijack or TFTP boot doesn't take,
> power-cycle the board and retry from step 1.  
> <sub>hijack now seems to work reliably</sub>

## What the hijack script actually does

In plain terms: once OpenOCD is attached over JTAG/SWD, we tell it to stop
auto-polling the chip so we're fully in control.

We then power up the debug port on cpu0 and re-probe it.

At this point cpu0 is running the factory U-Boot but hasn't booted
Linux yet, so we halt it right there, shove our own
`u-boot.bin` straight into RAM at `0x86000000`,
point the CPU's program counter at the start of that image, and let 
it run - hijacking the boot before the factory U-Boot gets to Linux.

From the chip's point of view, it just "woke up" running our U-Boot
instead of Meraki's - no flash was touched, nothing was reprogrammed,
it's all living in RAM. That's also why a plain power cycle undoes
everything.

## Procedure

### Part I - Load modified U-Boot into RAM (choose SWD or JTAG)

#### SWD (recommended, example w/CMSIS-DAP Probe)

- Connections only need to be made to two pins on the debug connector: SWDIO, SWCLK
- Presoldered [UART header](https://openwrt.org/toh/meraki/mr33#serial) exposes VCC and GND pins (connect GND)
- **Do not** connect MR33 VCC to your probe unless it has a VTref (target reference voltage) pin
- Microchip MPLAB Snap, for example, does have a VTref pin (VTG), so connect MR33 VCC -> Snap VTG
- WeAct Mini Debugger DAPLink, on the other hand, does not have a VTref pin (logic levels are 3.3V), so do not connect VCC

1. Wire CMSIS-DAP probe to [MR33 debug connector](https://openwrt.org/toh/meraki/mr33#jtag) (SWDIO to TMS, SWCLK to TCK), power the board.
2. Expeditiously start OpenOCD from the root of this project:
   ```
   openocd -f interface/cmsis-dap.cfg -c "transport select swd" -f IPQ4029.cfg -c "init; script hijack-uboot.tcl; shutdown"
   ```

#### JTAG (example w/J-Link)

- Connections need to be made to four pins on the debug connector: TDI, TDO, TMS, TCK
- Presoldered [UART header](https://openwrt.org/toh/meraki/mr33#serial) exposes VCC and GND pins (connect GND)
- ~~Connect VCC to J-Link VTref~~ VTref (pin 1) is actually VCC on my J-Link clone; in this case, do not connect

1. Wire J-Link to [MR33 debug connector](https://openwrt.org/toh/meraki/mr33#jtag), power the board.
2. Expeditiously start OpenOCD from the root of this project:
   ```
   openocd -f interface/jlink.cfg -c "transport select jtag" -f IPQ4029.cfg -c "init; script hijack-uboot.tcl; shutdown"
   ```

### Part II - Upload OpenWrt via TFTP

3. The RAM-loaded U-Boot starts its TFTP server automatically (no
   serial console or typing needed - and typing is dangerous).
4. On the PC (192.168.1.10):
   ```
   echo -e "binary\nput openwrt-25.12.6-ipq40xx-generic-meraki_mr33-initramfs-uImage.itb" | tftp 192.168.1.1
   ```
   (Windows: use `tftp -i 192.168.1.1 PUT <file>` or the Linux/WSL
   command above.)
5. U-Boot boots the uploaded image automatically. Once initramfs
   OpenWrt runs, do `sysupgrade` from it to make it permanent.

## Flashing U-Boot permanently from running OpenWrt (risky, optional)

The goal here: replace the factory U-Boot for good, without ever
touching it - no typing on its serial console, no interacting with it
at all.

**Check your U-Boot version first.** This in-Linux NAND-write
procedure is not proven on every factory U-Boot build; identify what
you actually have before attempting it, e.g. by dumping the `u-boot`
MTD partition with `dd` (`dd if=/dev/mtdX of=u-boot-dump.bin`, where
`X` is the `u-boot` partition from the layout below) and checking the
version string in the dump. If your device has the older 2012.07
U-Boot, skip this section entirely and use the standard
`ubootwrite.py` serial procedure instead (see References) - that
build can be interrupted and reflashed over UART directly.

Every reboot still goes through the factory U-Boot unless the
`u-boot` NAND region itself gets overwritten; the hijack U-Boot
only ever lives in RAM and is gone after a power cycle. The trick is
that once OpenWrt is up and running (e.g. after `sysupgrade`), it is
Linux doing the writing, not the factory U-Boot's console. There is a
documented but risky way to do this from
[halmartin/meraki-openwrt-docs](https://github.com/halmartin/meraki-openwrt-docs)
(`mr33/README.md`).

> **This can brick the device if any step fails or power is lost
> mid-write.** Only the recommended sequence below reduces that risk;
> read it fully before starting.

MR33 NAND layout (offsets exclude OOB data):

```
0x000000000000-0x000000100000 : "sbl1"
0x000000100000-0x000000200000 : "mibib"
0x000000200000-0x000000300000 : "bootconfig"
0x000000300000-0x000000400000 : "qsee"
0x000000400000-0x000000500000 : "qsee_alt"
0x000000500000-0x000000580000 : "cdt"
0x000000580000-0x000000600000 : "cdt_alt"
0x000000600000-0x000000680000 : "ddrparams"
0x000000700000-0x000000900000 : "u-boot"
0x000000900000-0x000000b00000 : "u-boot-backup"
0x000000b00000-0x000000b80000 : "ART"
0x000000c00000-0x000007c00000 : "ubi"
```

Recommended (safer) sequence, from a shell on the running OpenWrt:

1. First write the unlocked U-Boot to the `part.safe` UBI volume
   instead of NAND directly, so a bad flash still leaves a bootable
   fallback:
   ```
   ubi write $loadaddr part.safe 0x2fd48
   ```
   (this step is normally done from the U-Boot prompt, before Linux
   is even running - see the upstream doc for the full sequence).
2. Once you've confirmed the new U-Boot boots reliably from
   `part.safe`, only then flash it permanently to the real `u-boot`
   NAND region from Linux. This requires an out-of-tree kernel module
   that, by design, makes read-only MTD partitions writable - its own
   parameter name is the project's built-in warning:
   ```
   insmod mtd-rw i_want_a_brick=1
   ```
   **Note:**
   You'll need to install `kmod-mtd-rw` and `nand-utils`
   ```
   apk add nand-utils kmod-mtd-rw
   ```
3. Copy the ELF build of U-Boot (not `.bin`/`.itb`) to the router and
   verify its checksum on-device:
   ```
   scp -O u-boot.elf root@192.168.1.1:/tmp/
   md5sum /tmp/u-boot.elf
   ```
4. Erase and write the `u-boot` MTD partition (`mtd8` on MR33):
   ```
   flash_erase /dev/mtd8 0 0
   nandwrite -p /dev/mtd8 /tmp/u-boot.elf
   ```
   If either command fails, **do not reboot or power off** - the
   device will not boot. Only `u-boot.elf` is safe to write here;
   `u-boot.bin`/`u-boot.itb` will brick the `u-boot` region.
5. Once confirmed working, the temporary `part.safe` volume can be
   removed:
   ```
   ubirmvol -N part.safe /dev/ubi0
   ```

## Files

### Main
- `IPQ4029.cfg` - current target config (all 4 cores, SMP line commented out).
- `hijack-uboot.tcl` - the working command sequence (DAP power-up + load + run).
- `u-boot.bin` - the RAM-loaded U-Boot

### Other stuff
- `scan.cfg` - JTAG chain scan, SWD DPIDR
- `ft232h.cfg` - FT232H adapter config
- `dapinfo.txt` - Access Port info, ABP-AP/MEM-AP ROM table
- `u-boot.devel.elf` - halmartin MR33 U-Boot build `U-Boot 2017.07-DEVEL (Jun 13 2025 - 19:01:58 +0000)`
- `u-boot.meraki.2012.elf` - old Meraki MR33 U-Boot build `U-Boot 2012.07-g97ab7f1 [local,local] (Oct 06 2016 - 13:07:25)`
- `u-boot.meraki.2017.elf` - new Meraki MR33 U-Boot build `U-Boot 2017.07-RELEASE-g78ed34f31579 (Sep 29 2017 - 07:43:44 -0700)`
  (blows secure boot fuses on UART input)

## Notes

- Secure boot on the SoC is not bypassed; the jailbreak lies in
  running an unsigned U-Boot from RAM via JTAG after the boot
  ROM/SBL1 stage.
- [Purchase Segger J-Link 10-Pin Needle Adapter (P/N 8.06.04) from DigiKey](https://www.digikey.com/en/products/detail/segger-microcontroller-systems/8-06-04/7063164)
- [Purchase Tag-Connect TC2050-IDC from DigiKey](https://www.digikey.com/en/products/detail/tag-connect-llc/TC2050-IDC/2605366)
- [Purchase Tag-Connect TC2050-ARM2010 from DigiKey](https://www.digikey.com/en/products/detail/tag-connect-llc/TC2050-ARM2010/3528170)
- [Purchase TC2050-IDC & TC2050-ARM2010 from AliExpress](https://www.aliexpress.com/item/3256813162399602.html)
- Tag-Connect TC2050-ARM2010 adapter did not work with my J-Link (clone); I used jumper wires to connect from TC2050-IDC.

#### Notes on debug adapters
- Loading an image to RAM via JTAG worked properly for me with a J-Link (clone).
- JTAG also works reliably with an [FT232H](https://www.aliexpress.com/item/2251832637633594.html) (switch I2C to off on this particular board).
- JTAG works unreliably with [CH347T](https://www.aliexpress.us/item/3256812771099841.html) (v5.44).
- CMSIS-DAP probes (e.g. nanoDAP, MPLAB Snap, WeAct Mini Debugger), J-Link, CH347T, and FT232H work using SWD.
- I do not recommend using the nanoDAP as I experienced random USB disconnects.
- Probes attempted with JTAG (did not work in my testing, `DAP transaction stalled (WAIT)` 
 while attempting to load U-Boot into RAM):  
  [nanoDAP](https://github.com/wuxx/nanoDAP) (with clone and real STM32, and HID and bulk mode firmwares)  
  [Microchip MPLAB Snap](https://www.mouser.com/en/ProductDetail/579-PG164100) (firmware switched using pycmsisdapswitcher)  
  [Altera USB Blaster clone (CH552G-based)](https://www.aliexpress.us/item/3256802066434183.html)

## References / attribution

- Related tool:
  [sebastiaanv3/ubootwrite](https://github.com/sebastiaanv3/ubootwrite)
- [Qualcomm OpenOCD fork](https://git.codelinaro.org/clo/la/openocd-org/openocd/-/tree/qcom_changes?ref_type=heads)
- [IPQ4019 datasheet](https://github.com/Deoptim/atheros/blob/master/IPQ4019-datasheet.pdf)
- [tc-monkeytropolis/qcom_nand_extract](https://github.com/tc-monkeytropolis/qcom_nand_extract)
- [insect-secure](https://github.com/halmartin/meraki-openwrt-docs/tree/main/insect-secure) - recover from blown secure boot fuses (requires NAND removal and external programming)
- [Meraki U-Boot sources](https://github.com/riptidewave93/meraki-uboot)
- Permanent (NAND) U-Boot flashing procedure, NAND layout, and the
  `mtd-rw i_want_a_brick=1` step:
  [halmartin/meraki-openwrt-docs](https://github.com/halmartin/meraki-openwrt-docs)
  (`mr33/README.md`)
- `u-boot.bin` originates from the Google Drive share
  [1jJa8LzYnY830v3nBZdOgAk0YQK6OdbSS](https://drive.google.com/drive/folders/1jJa8LzYnY830v3nBZdOgAk0YQK6OdbSS)
  and can be extracted from `mr33-uboot.bin` with `7zip`, or via `tail -c+65 < mr33-uboot.bin | gunzip > u-boot.bin`
- `u-boot.devel.elf` originates from [halmartin/meraki-openwrt-docs](https://github.com/halmartin/meraki-openwrt-docs/tree/main/mr33) (`u-boot.elf`)
