# nandland-vt52

A VT52 serial terminal for the [Nandland Go Board](https://nandland.com/the-go-board/), which has a Lattice iCE40 HX1K FPGA. It shows 80x24 characters on a VGA monitor, reads a PS/2 keyboard, and talks to a 3.3 V serial port on the board's PMOD connector.

It is a small terminal for the serial console of a router, a single-board computer or a dev board, without a laptop.

## What you need

- A Nandland Go Board
- A VGA monitor that accepts 640x480 at 60 Hz
- A PS/2 keyboard, and a breakout board with a level shifter. Read [PS/2 keyboard](#ps2-keyboard) before you connect one.
- A device with a 3.3 V TTL serial port

## Program the prebuilt bitstream

Download `vt52.bin` from the [releases page](../../releases). Connect the Go Board by USB, then write the bitstream to the board's flash:

```
iceprog vt52.bin
```

`iceprog` is part of [Project IceStorm](https://github.com/YosysHQ/icestorm), and the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) includes it. The prebuilt bitstream uses the UK keyboard layout.

## Build from source

You need the OSS CAD Suite, which has yosys with the GHDL plugin, nextpnr-ice40, icepack and iceprog. Load its environment, then build and program:

```
source /path/to/oss-cad-suite/environment
make
make prog
```

If the suite is not on your PATH, give its location instead:

```
make SUITE=/path/to/oss-cad-suite
```

The bitstream is `build/vt52.bin`.

`vt52_tables.vhdl` holds the font and the keyboard maps. `gen_tables.py` makes it from `fonts/font_8x16.c`, and `make` runs the script again when either file changes. That step needs Python 3.

For a US keyboard, set `UK_LAYOUT` to `false` in the generics of the `vt52` entity in `vt52.vhdl`, then build.

## Wiring

All connections are on the PMOD connector:

| PMOD pin | Signal |
|---|---|
| 2 | Serial TX, out of the FPGA |
| 3 | Serial RX, into the FPGA |
| 5, 11 | Ground |
| 6, 12 | 3.3 V |
| 7 | PS/2 clock |
| 8 | PS/2 data |

The FPGA turns on its internal pull-ups for pins 3, 7 and 8.

### Serial port

The serial port uses 3.3 V logic levels. Connect TX to the RX of the other device, RX to its TX, and the two grounds together.

The FPGA's pins are not 5 V tolerant. A 5 V TTL serial port needs a level shifter. An RS-232 port, such as the DE-9 connector on old equipment, uses voltages up to ±12 V and will damage the FPGA. Use a MAX3232-type converter for RS-232.

### PS/2 keyboard

A PS/2 keyboard cannot connect directly to the PMOD:

- The keyboard needs 5 V power, and the PMOD has only 3.3 V. Take 5 V from another supply, such as a USB port, and connect its ground to the Go Board's ground.
- The keyboard's clock and data lines are open-collector, and both directions use them. They go to 5 V through the keyboard's pull-ups, and the FPGA's pins are not 5 V tolerant.
- Some keyboards work with 3.3 V on the clock and data lines. Many do not: they need 5 V on those lines as well as on their power pin.

Use a bidirectional level shifter of the BSS138 MOSFET type for the clock and data lines. Connect its high side to the keyboard and its 5 V supply, and its low side to the PMOD and its 3.3 V pin. A one-way buffer does not work, because the keyboard and the host both pull the lines low.

The [pmod](pmod/) directory has a board design that does this. It has two PS/2 sockets, the level shifters, a 5 V input and a serial header, with production files for JLCPCB.

The terminal only listens to the keyboard. It sends no commands, so the Caps Lock light stays off.

## Controls

| Control | Function |
|---|---|
| Switch 1 | Baud rate down |
| Switch 2 | Baud rate up |
| Switch 3 | Text colour: white, yellow, magenta, red, cyan, green, blue, black, then white again |
| Switch 4 | Clear the screen and reset the terminal |
| 7-segment display | The first two digits of the baud rate |
| LED 4 | Bell |

The baud rates are 1200, 2400, 4800, 9600, 19200, 38400, 57600 and 115200, shown as `12`, `24`, `48`, `96`, `19`, `38`, `57` and `11`. The format is 8 data bits, no parity, 1 stop bit, with no flow control. At power-on, the rate is 115200 and the colour is white.

## Terminal

The terminal follows the VT52 escape sequences:

| Sequence | Function |
|---|---|
| `ESC A`, `ESC B`, `ESC C`, `ESC D` | Cursor up, down, right, left |
| `ESC H` | Cursor home |
| `ESC I` | Reverse line feed. At the top row, the screen scrolls down. |
| `ESC J` | Erase to the end of the screen |
| `ESC K` | Erase to the end of the line |
| `ESC Y` row col | Move the cursor. Row and column are each sent as value + 32. |
| `ESC Z` | Identify. The terminal answers `ESC / K`. |

It also follows these Heath H19 sequences:

| Sequence | Function |
|---|---|
| `ESC E` | Clear the screen and home the cursor |
| `ESC b` | Erase from the start of the screen to the cursor |
| `ESC j`, `ESC k` | Save and restore the cursor position |
| `ESC l` | Erase the line |
| `ESC o` | Erase from the start of the line to the cursor |
| `ESC p`, `ESC q` | Reverse video on and off |
| `ESC v`, `ESC w` | Line wrap on and off |

`ESC x` and `ESC y` take one argument and do nothing. The control characters are CR, LF, BS, tab (every 8 columns) and BEL, which lights LED 4.

Line wrap is on at reset, so long lines in a boot log are not lost. A real VT52 does not wrap.

Keys:

- The cursor keys send `ESC A` to `ESC D`.
- Backspace and Delete send DEL (0x7F), which a Linux shell expects by default.
- The terminal does not read Num Lock, so the keypad always sends digits.
- The pound sign and the not sign on a UK keyboard send nothing, because they are not ASCII.

## Limits

- Received bytes wait in a 512-byte buffer while the terminal clears the screen. Bytes that arrive when the buffer is full are lost, because there is no flow control.
- The pixel clock is the board's 25 MHz clock, not the VGA standard 25.175 MHz, so the refresh rate is 59.5 Hz. Most monitors accept it.
- The design uses almost all of the HX1K's logic cells.

## Licence

GPL-2.0-only. See [LICENSE](LICENSE). The board design in `pmod/` has its own licence, CERN-OHL-P-2.0. See [pmod/LICENSE](pmod/LICENSE).

The font is the first 128 glyphs of `lib/fonts/font_8x16.c` from the Linux kernel, which is GPL-2.0.
