# VT52 PS/2 PMOD

A PMOD breakout for the [nandland-vt52](https://github.com/Xalior/nandland-vt52) terminal on the Nandland Go Board. It plugs into the Go Board's PMOD socket and gives the terminal two PS/2 sockets, a 3.3 V serial header and a 5 V supply for the keyboard and mouse.

The Go Board's FPGA pins are 3.3 V and are not 5 V tolerant. PS/2 devices need 5 V. This board shifts the PS/2 clock and data lines between the two, protects the socket side against static, and powers the sockets from its own 5 V input.

The board is 48 x 46 mm, two layers. The KiCad 10 project is `vt52-pmod.kicad_pro`. Every symbol and footprint it uses is in `lib/`, so it opens on any machine without extra libraries. Except for the UART header, the connectors have no 3D model, so a 3D view shows only their pads.

## Fitting it to the Go Board

The PMOD plug sits on one edge and its pins point out past the edge. Push it into the Go Board's PMOD socket with both boards component side up, so the two boards lie flat and end to end.

Pin 1 of the plug has a square pad and the label CTS. Pins 6 and 12, the 3.3 V supply, are at the other end, labelled 3V3. Seen from the component side with the plug toward you, the PS/2 sockets and the USB-C socket face away on the far edge, the UART header points out of the left edge, and the USB-A socket out of the right edge.

## PMOD pin map

Pins 1 to 6 are the upper row of the plug, pins 7 to 12 the lower row. "In" and "out" are from the FPGA's view.

| PMOD pin | Signal | Goes to |
|---|---|---|
| 1 | CTS, into the FPGA | UART header pin 2 |
| 2 | TX, out of the FPGA | UART header pin 4 |
| 3 | RX, into the FPGA | UART header pin 5 |
| 4 | RTS, out of the FPGA | UART header pin 6 |
| 5, 11 | Ground | Board ground |
| 6, 12 | 3.3 V from the Go Board | Low side of the level shifters |
| 7 | Keyboard clock | KBD socket, through a level shifter |
| 8 | Keyboard data | KBD socket, through a level shifter |
| 9 | Mouse clock | MOUSE socket, through a level shifter |
| 10 | Mouse data | MOUSE socket, through a level shifter |

The VT52 terminal uses pins 2, 3, 7 and 8. CTS, RTS and the mouse port are there for other designs.

The silkscreen names pins 1 to 6 on the top, beside the plug. Pins 7 to 12 are named on the bottom: KC and KD for keyboard clock and data, MC and MD for mouse clock and data.

## PS/2 ports

The socket marked KBD is the keyboard port, on PMOD pins 7 and 8. The socket marked MOUSE is on pins 9 and 10. Both are the usual PS/2 mini-DIN-6 pinout:

| Socket pin | Signal |
|---|---|
| 1 | Data |
| 3 | Ground |
| 4 | +5 V |
| 5 | Clock |
| 2, 6 | Not connected |

Each clock and data line has its own BSS138 level shifter, the standard bidirectional open-drain circuit. There is a 10k pull-up to 3.3 V on the PMOD side and a 10k pull-up to 5 V on the socket side. Either side can pull the line low, which PS/2 needs, because the keyboard and the host both drive clock and data.

An SRV05-4 TVS array clamps the four socket-side lines, with its supply pin on +5 V.

The level shifters take their 3.3 V from the Go Board, so the Go Board must be powered for the PS/2 ports to work.

## Power

Nothing on this board makes 3.3 V. That rail comes only from the Go Board through the PMOD plug, and the PMOD plug carries no 5 V.

The 5 V for the PS/2 sockets comes from one of two inputs:

- The USB-C socket, power only. It uses VBUS and ground, and each CC pin has a 5.1k resistor to ground, so a USB-C charger or port turns its 5 V on. The board cannot tell how much current the source offers.
- The 2-pin header marked EXT IN, for a bench supply or another 5 V source. The pins are marked +5V and GND.

The 3-pin header JP1 chooses the source. Put the shunt on the centre pin and the pin marked EXT, or on the centre pin and the pin marked USB-C. Only the chosen input reaches the rail, so one input can never feed back into the other. With no shunt fitted, the 5 V rail is off.

From the centre pin of JP1 the supply goes through a resettable PTC fuse, a RUILON SMD1812P150TF/16. It holds 1.5 A at 25 °C, 1.23 A at 40 °C and 1.09 A at 50 °C. Its datasheet gives a resistance of 0.04 to 0.16 ohm, so at 1 A it drops 0.04 to 0.16 V. With a 5.00 V input the rail is 4.84 to 4.96 V at 1 A, and closer to 5 V at lighter loads. There is no diode in the path.

The +5 V rail after the fuse feeds both PS/2 sockets and the USB-A socket.

### USB-A socket

The USB-A socket is a 5 V output only. VBUS and ground are connected, the data pins are not. A USB-A to micro-B cable from here to the Go Board's USB socket powers the Go Board from this board's 5 V input.

## UART header

The 6-pin right-angle header is in the order of an FTDI USB serial cable's connector. Its silkscreen labels are from the FPGA's view, so TX is the FPGA's output:

| Header pin | Label | PMOD pin |
|---|---|---|
| 1 | GND | 5, 11 |
| 2 | CTS | 1, into the FPGA |
| 3 | NC | Not connected |
| 4 | TX | 2, out of the FPGA |
| 5 | RX | 3, into the FPGA |
| 6 | RTS | 4, out of the FPGA |

Because the order and directions match an FTDI cable, the header connects pin for pin to a target board's FTDI-style header, the same way the cable would.

Do not plug an FTDI cable straight into this header. Both ends would drive the TX and RTS pins, which can damage the FPGA. To connect to a 3.3 V USB serial cable, cross the wires: TX to RX, RX to TX, CTS to RTS and RTS to CTS, with ground to ground.

Pin 3 is where the FTDI cable has VCC. It is not connected on this board, so a cable or target that puts 5 V on that pin cannot feed it into the Go Board's 3.3 V rail.

The four signals go straight to the FPGA pins at 3.3 V, with no level shifting. Connect only 3.3 V logic to this header.

## Ordering from JLCPCB

Everything for the order is in `production/`:

- `vt52-pmod-gerbers.zip`: Gerber and drill files.
- `vt52-pmod-bom.csv`: the bill of materials, with JLCPCB part numbers in the LCSC column.
- `vt52-pmod-cpl.csv`: the placement file.

1. On jlcpcb.com, start a PCB order and upload `vt52-pmod-gerbers.zip`. It is a 2-layer board. The other settings can stay at their defaults.
2. Turn on PCB assembly, top side.
3. Upload `vt52-pmod-bom.csv` as the BOM and `vt52-pmod-cpl.csv` as the CPL.
4. Check that every part matched in stock. The connectors are through-hole parts, and JLCPCB assembles them as through-hole parts.
5. Check every part in the placement preview before you confirm. The CPL file already has JLCPCB's 180 degree offset for the SOT-23 and SOT-23-6 parts.

The BOM leaves out the jumper shunt for JP1. Buy a 2.54 mm shunt with the order, for example LCSC C100114, or use any 2.54 mm shunt you have.

## Licence

The board design is licensed under the CERN Open Hardware Licence Version 2, Permissive (CERN-OHL-P-2.0). See [LICENSE](LICENSE).

The passive, transistor and TVS footprints and all the 3D models in `lib/` come from KiCad's own libraries, which are under CC-BY-SA 4.0 with an exception that lets you use them in your own designs.
