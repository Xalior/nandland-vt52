-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 D. Rimron-Soutter
--
-- VT52 terminal for the Nandland Go Board.
--
-- 80x24 characters on 640x480 VGA, 8x16 glyphs in 20-line cells, on black.
-- Switch 3 selects the text colour. A UART and a PS/2 keyboard on the PMOD.
--
-- Escape sequences are the VT52 set (ESC A B C D H I J K Y Z) with these Heath
-- H19 additions: ESC E (clear screen), b and o (erase to cursor), j and k (save
-- and restore cursor), l (erase line), p and q (reverse video on and off),
-- v and w (line wrap on and off). ESC x and ESC y take one argument and are
-- ignored. Line wrap is on at reset.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- 8N1 receiver. i_Div is clocks per bit.
entity uart_rx is
    port (
        i_Clk   : in  std_logic;
        i_Div   : in  unsigned(14 downto 0);
        i_Rx    : in  std_logic;
        o_Data  : out std_logic_vector(7 downto 0);
        o_Valid : out std_logic
    );
end entity uart_rx;

architecture rtl of uart_rx is
    type state_t is (S_IDLE, S_START, S_DATA, S_STOP);
    signal state   : state_t := S_IDLE;
    signal rx_meta : std_logic := '1';
    signal rx      : std_logic := '1';
    signal cnt     : unsigned(14 downto 0) := (others => '0');
    signal bits    : unsigned(2 downto 0) := (others => '0');
    signal shreg   : std_logic_vector(7 downto 0) := (others => '0');
begin
    process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            rx_meta <= i_Rx;
            rx      <= rx_meta;
            o_Valid <= '0';

            case state is
                when S_IDLE =>
                    if rx = '0' then
                        cnt   <= shift_right(i_Div, 1);
                        state <= S_START;
                    end if;

                when S_START =>
                    if cnt /= 0 then
                        cnt <= cnt - 1;
                    elsif rx = '0' then
                        cnt   <= i_Div - 1;
                        bits  <= (others => '0');
                        state <= S_DATA;
                    else
                        state <= S_IDLE;
                    end if;

                when S_DATA =>
                    if cnt /= 0 then
                        cnt <= cnt - 1;
                    else
                        shreg <= rx & shreg(7 downto 1);
                        cnt   <= i_Div - 1;
                        bits  <= bits + 1;
                        if bits = 7 then
                            state <= S_STOP;
                        end if;
                    end if;

                when S_STOP =>
                    if cnt /= 0 then
                        cnt <= cnt - 1;
                    else
                        o_Valid <= rx;      -- a byte without a stop bit is dropped
                        state   <= S_IDLE;
                    end if;
            end case;
        end if;
    end process;

    o_Data <= shreg;
end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- 8N1 transmitter. i_Start is accepted when o_Ready is high.
entity uart_tx is
    port (
        i_Clk   : in  std_logic;
        i_Div   : in  unsigned(14 downto 0);
        i_Data  : in  std_logic_vector(7 downto 0);
        i_Start : in  std_logic;
        o_Ready : out std_logic;
        o_Tx    : out std_logic
    );
end entity uart_tx;

architecture rtl of uart_tx is
    signal shreg : std_logic_vector(9 downto 0) := (others => '1');
    signal bits  : integer range 0 to 10 := 0;
    signal cnt   : unsigned(14 downto 0) := (others => '0');
begin
    process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            if bits = 0 then
                if i_Start = '1' then
                    shreg <= '1' & i_Data & '0';
                    bits  <= 10;
                    cnt   <= i_Div - 1;
                end if;
            elsif cnt /= 0 then
                cnt <= cnt - 1;
            else
                shreg <= '1' & shreg(9 downto 1);
                bits  <= bits - 1;
                cnt   <= i_Div - 1;
            end if;
        end if;
    end process;

    o_Tx    <= shreg(0);
    o_Ready <= '1' when bits = 0 else '0';
end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- PS/2 receiver: one scan code byte per frame, odd parity checked.
entity ps2_rx is
    port (
        i_Clk     : in  std_logic;
        i_Ps2Clk  : in  std_logic;
        i_Ps2Data : in  std_logic;
        o_Code    : out std_logic_vector(7 downto 0);
        o_Valid   : out std_logic
    );
end entity ps2_rx;

architecture rtl of ps2_rx is
    signal clk_hist  : std_logic_vector(7 downto 0) := (others => '1');
    signal clk_filt  : std_logic := '1';
    signal clk_prev  : std_logic := '1';
    signal data_meta : std_logic := '1';
    signal data_sync : std_logic := '1';
    signal shreg     : std_logic_vector(9 downto 0) := (others => '0');
    signal bits      : integer range 0 to 10 := 0;
    signal idle      : unsigned(12 downto 0) := (others => '0');
begin
    process (i_Clk)
        variable frame : std_logic_vector(10 downto 0);
    begin
        if rising_edge(i_Clk) then
            clk_hist  <= clk_hist(6 downto 0) & i_Ps2Clk;
            data_meta <= i_Ps2Data;
            data_sync <= data_meta;
            o_Valid   <= '0';

            -- The PS/2 clock edges are slow. It changes state only after eight
            -- equal samples.
            if clk_hist = x"00" then
                clk_filt <= '0';
            elsif clk_hist = x"ff" then
                clk_filt <= '1';
            end if;
            clk_prev <= clk_filt;

            if clk_prev = '1' and clk_filt = '0' then
                idle  <= (others => '0');
                frame := data_sync & shreg;
                shreg <= frame(10 downto 1);
                if bits = 10 then
                    bits <= 0;
                    -- start bit 0, 8 data bits, odd parity, stop bit 1
                    if frame(0) = '0' and frame(10) = '1' and xor frame(9 downto 1) = '1' then
                        o_Code  <= frame(8 downto 1);
                        o_Valid <= '1';
                    end if;
                else
                    bits <= bits + 1;
                end if;
            elsif idle /= (idle'range => '1') then
                idle <= idle + 1;
            else
                bits <= 0;          -- 328 us without a clock edge: start a new frame
            end if;
        end if;
    end process;
end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vt52_tables.all;

-- Scan code set 2 to ASCII. Cursor keys send the VT52 sequences ESC A to D.
entity keyboard is
    generic (
        UK_LAYOUT : boolean
    );
    port (
        i_Clk   : in  std_logic;
        i_Code  : in  std_logic_vector(7 downto 0);
        i_Valid : in  std_logic;
        o_Byte  : out std_logic_vector(7 downto 0);
        o_Esc   : out std_logic;    -- send ESC before o_Byte
        o_Valid : out std_logic
    );
end entity keyboard;

architecture rtl of keyboard is
    function pick_keymap(uk : boolean) return keymap_t is
    begin
        if uk then
            return KEYMAP_UK;
        else
            return KEYMAP_US;
        end if;
    end function;

    constant KEYMAP : keymap_t := pick_keymap(UK_LAYOUT);

    signal brk       : std_logic := '0';
    signal ext       : std_logic := '0';
    signal shift_l   : std_logic := '0';
    signal shift_r   : std_logic := '0';
    signal ctrl      : std_logic := '0';
    signal caps      : std_logic := '0';
    signal caps_held : std_logic := '0';
    signal km_addr   : unsigned(8 downto 0) := (others => '0');
    signal km_q      : std_logic_vector(7 downto 0) := (others => '0');
    signal lookup    : std_logic_vector(1 downto 0) := "00";
begin
    process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            km_q <= KEYMAP(to_integer(km_addr));
        end if;
    end process;

    process (i_Clk)
        variable ch : std_logic_vector(7 downto 0);
    begin
        if rising_edge(i_Clk) then
            o_Valid <= '0';
            o_Esc   <= '0';
            lookup  <= lookup(0) & '0';

            -- The keymap read takes two clocks.
            if lookup(1) = '1' and km_q /= x"00" then
                ch := km_q;
                if ctrl = '1' and ch(6) = '1' then
                    ch := "000" & ch(4 downto 0);
                end if;
                o_Byte  <= ch;
                o_Valid <= '1';
            end if;

            if i_Valid = '1' then
                if i_Code = x"E0" then
                    ext <= '1';
                elsif i_Code = x"F0" then
                    brk <= '1';
                else
                    brk <= '0';
                    ext <= '0';

                    if i_Code = x"12" and ext = '0' then
                        shift_l <= not brk;
                    elsif i_Code = x"59" then
                        shift_r <= not brk;
                    elsif i_Code = x"14" then
                        ctrl <= not brk;
                    elsif i_Code = x"58" and ext = '0' then
                        if brk = '0' and caps_held = '0' then
                            caps <= not caps;
                        end if;
                        caps_held <= not brk;
                    elsif brk = '0' and ext = '1' then
                        case i_Code is
                            when x"75"  => o_Byte <= x"41"; o_Esc <= '1'; o_Valid <= '1';   -- up
                            when x"72"  => o_Byte <= x"42"; o_Esc <= '1'; o_Valid <= '1';   -- down
                            when x"74"  => o_Byte <= x"43"; o_Esc <= '1'; o_Valid <= '1';   -- right
                            when x"6B"  => o_Byte <= x"44"; o_Esc <= '1'; o_Valid <= '1';   -- left
                            when x"71"  => o_Byte <= x"7F"; o_Valid <= '1';                  -- delete
                            when x"5A"  => o_Byte <= x"0D"; o_Valid <= '1';                  -- keypad enter
                            when x"4A"  => o_Byte <= x"2F"; o_Valid <= '1';                  -- keypad /
                            when others => null;
                        end case;
                    elsif brk = '0' and i_Code(7) = '0' then
                        km_addr <= caps & (shift_l or shift_r) & unsigned(i_Code(6 downto 0));
                        lookup  <= lookup(0) & '1';
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Interprets the received bytes and writes the screen RAM.
--
-- The screen is a circular buffer of 24 rows of 80 bytes. o_Top is the
-- physical row shown at the top, so a scroll changes o_Top and clears one row.
-- Bit 7 of a screen byte selects reverse video.
entity vt52_engine is
    port (
        i_Clk    : in  std_logic;
        i_Reset  : in  std_logic;   -- clear the screen and home the cursor
        i_Empty  : in  std_logic;
        i_Data   : in  std_logic_vector(7 downto 0);
        o_Pop    : out std_logic;
        o_WrEn   : out std_logic;
        o_WrAddr : out unsigned(10 downto 0);
        o_WrData : out std_logic_vector(7 downto 0);
        o_Row    : out unsigned(4 downto 0);
        o_Col    : out unsigned(6 downto 0);
        o_Top    : out unsigned(4 downto 0);
        o_Bell   : out std_logic;
        o_Ident  : out std_logic    -- answer ESC / K
    );
end entity vt52_engine;

architecture rtl of vt52_engine is
    constant LAST_ROW : unsigned(4 downto 0) := to_unsigned(23, 5);
    constant LAST_COL : unsigned(6 downto 0) := to_unsigned(79, 7);

    type state_t is (S_IDLE, S_TAKE, S_FILL, S_RESUME);
    type esc_t is (E_NONE, E_ESC, E_Y1, E_Y2, E_ARG);

    signal state  : state_t := S_IDLE;
    signal esc    : esc_t := E_NONE;
    signal row    : unsigned(4 downto 0) := (others => '0');
    signal col    : unsigned(6 downto 0) := (others => '0');
    signal top    : unsigned(4 downto 0) := (others => '0');
    signal sv_row : unsigned(4 downto 0) := (others => '0');
    signal sv_col : unsigned(6 downto 0) := (others => '0');
    signal y_arg  : unsigned(7 downto 0) := (others => '0');
    signal rev    : std_logic := '0';
    signal wrap   : std_logic := '1';
    signal pend   : std_logic := '0';   -- the last column is written: wrap before the next character
    signal held   : std_logic_vector(7 downto 0) := (others => '0');
    signal held_v : std_logic := '0';   -- character to write after a wrap
    signal fr, er : unsigned(4 downto 0) := (others => '0');
    signal fc, ec : unsigned(6 downto 0) := (others => '0');

    function addr_of(r : unsigned(4 downto 0); c : unsigned(6 downto 0);
                     t : unsigned(4 downto 0)) return unsigned is
        variable p : unsigned(5 downto 0);
        variable a : unsigned(10 downto 0);
    begin
        p := ('0' & r) + ('0' & t);
        if p >= 24 then
            p := p - 24;
        end if;
        a := shift_left(resize(p, 11), 6) + shift_left(resize(p, 11), 4) + resize(c, 11);
        return a;
    end function;

begin

    process (i_Clk)
        variable b : unsigned(7 downto 0);

        procedure fill(r0 : unsigned(4 downto 0); c0 : unsigned(6 downto 0);
                       r1 : unsigned(4 downto 0); c1 : unsigned(6 downto 0)) is
        begin
            fr    <= r0;
            fc    <= c0;
            er    <= r1;
            ec    <= c1;
            state <= S_FILL;
        end procedure;

        procedure line_feed is
        begin
            if row = LAST_ROW then
                if top = LAST_ROW then
                    top <= (others => '0');
                else
                    top <= top + 1;
                end if;
                fill(LAST_ROW, (others => '0'), LAST_ROW, LAST_COL);
            else
                row <= row + 1;
            end if;
        end procedure;

        procedure put(ch : std_logic_vector(7 downto 0)) is
        begin
            o_WrEn   <= '1';
            o_WrAddr <= addr_of(row, col, top);
            o_WrData <= rev & ch(6 downto 0);
            if col /= LAST_COL then
                col <= col + 1;
            elsif wrap = '1' then
                pend <= '1';
            end if;
        end procedure;

    begin
        if rising_edge(i_Clk) then
            o_WrEn  <= '0';
            o_Bell  <= '0';
            o_Ident <= '0';

            case state is
                when S_IDLE =>
                    if i_Empty = '0' then
                        state <= S_TAKE;
                    end if;

                when S_TAKE =>
                    b     := unsigned(i_Data);
                    state <= S_IDLE;

                    case esc is
                        when E_NONE =>
                            if b >= 16#20# and b < 16#7F# then
                                if pend = '1' then
                                    pend   <= '0';
                                    col    <= (others => '0');
                                    held   <= i_Data;
                                    held_v <= '1';
                                    state  <= S_RESUME;
                                    line_feed;
                                else
                                    put(i_Data);
                                end if;
                            else
                                case to_integer(b) is
                                    when 16#07# =>
                                        o_Bell <= '1';
                                    when 16#08# =>
                                        pend <= '0';
                                        if col /= 0 then
                                            col <= col - 1;
                                        end if;
                                    when 16#09# =>
                                        pend <= '0';
                                        if col < 72 then
                                            col <= (col(6 downto 3) + 1) & "000";
                                        elsif col /= LAST_COL then
                                            col <= col + 1;
                                        end if;
                                    when 16#0A# =>
                                        line_feed;
                                    when 16#0D# =>
                                        pend <= '0';
                                        col  <= (others => '0');
                                    when 16#1B# =>
                                        esc <= E_ESC;
                                    when others =>
                                        null;
                                end case;
                            end if;

                        when E_ESC =>
                            esc <= E_NONE;
                            case character'val(to_integer(b)) is
                                when 'A' =>
                                    pend <= '0';
                                    if row /= 0 then
                                        row <= row - 1;
                                    end if;
                                when 'B' =>
                                    pend <= '0';
                                    if row /= LAST_ROW then
                                        row <= row + 1;
                                    end if;
                                when 'C' =>
                                    pend <= '0';
                                    if col /= LAST_COL then
                                        col <= col + 1;
                                    end if;
                                when 'D' =>
                                    pend <= '0';
                                    if col /= 0 then
                                        col <= col - 1;
                                    end if;
                                when 'H' =>
                                    pend <= '0';
                                    row  <= (others => '0');
                                    col  <= (others => '0');
                                when 'I' =>
                                    pend <= '0';
                                    if row /= 0 then
                                        row <= row - 1;
                                    else
                                        if top = 0 then
                                            top <= LAST_ROW;
                                        else
                                            top <= top - 1;
                                        end if;
                                        fill((others => '0'), (others => '0'), (others => '0'), LAST_COL);
                                    end if;
                                when 'J' =>
                                    fill(row, col, LAST_ROW, LAST_COL);
                                when 'K' =>
                                    fill(row, col, row, LAST_COL);
                                when 'Y' =>
                                    esc <= E_Y1;
                                when 'Z' =>
                                    o_Ident <= '1';
                                when 'E' =>
                                    pend <= '0';
                                    row  <= (others => '0');
                                    col  <= (others => '0');
                                    fill((others => '0'), (others => '0'), LAST_ROW, LAST_COL);
                                when 'b' =>
                                    fill((others => '0'), (others => '0'), row, col);
                                when 'j' =>
                                    sv_row <= row;
                                    sv_col <= col;
                                when 'k' =>
                                    pend <= '0';
                                    row  <= sv_row;
                                    col  <= sv_col;
                                when 'l' =>
                                    fill(row, (others => '0'), row, LAST_COL);
                                when 'o' =>
                                    fill(row, (others => '0'), row, col);
                                when 'p' =>
                                    rev <= '1';
                                when 'q' =>
                                    rev <= '0';
                                when 'v' =>
                                    wrap <= '1';
                                when 'w' =>
                                    wrap <= '0';
                                    pend <= '0';
                                when 'x' | 'y' =>
                                    esc <= E_ARG;
                                when others =>
                                    null;
                            end case;

                        when E_Y1 =>
                            y_arg <= b - 32;
                            esc   <= E_Y2;

                        when E_Y2 =>
                            -- An argument out of range leaves that coordinate unchanged.
                            esc  <= E_NONE;
                            pend <= '0';
                            if y_arg <= LAST_ROW then
                                row <= y_arg(4 downto 0);
                            end if;
                            if b - 32 <= LAST_COL then
                                col <= resize(b - 32, 7);
                            end if;

                        when E_ARG =>
                            esc <= E_NONE;
                    end case;

                when S_FILL =>
                    o_WrEn   <= '1';
                    o_WrAddr <= addr_of(fr, fc, top);
                    o_WrData <= x"20";
                    if fr = er and fc = ec then
                        state <= S_RESUME;
                    elsif fc = LAST_COL then
                        fc <= (others => '0');
                        fr <= fr + 1;
                    else
                        fc <= fc + 1;
                    end if;

                when S_RESUME =>
                    state <= S_IDLE;
                    if held_v = '1' then
                        held_v <= '0';
                        put(held);
                    end if;
            end case;

            if i_Reset = '1' then
                esc    <= E_NONE;
                row    <= (others => '0');
                col    <= (others => '0');
                rev    <= '0';
                wrap   <= '1';
                pend   <= '0';
                held_v <= '0';
                fill((others => '0'), (others => '0'), LAST_ROW, LAST_COL);
            end if;
        end if;
    end process;

    -- The FIFO advances at the end of S_TAKE, so S_IDLE sees the new empty flag.
    o_Pop <= '1' when state = S_TAKE else '0';
    o_Row <= row;
    o_Col <= col;
    o_Top <= top;
end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vt52_tables.all;

entity vt52 is
    generic (
        UK_LAYOUT     : boolean := true;
        DEBOUNCE_BITS : natural := 18   -- switches are sampled every 2**18 clocks, 10.5 ms
    );
    port (
        i_Clk        : in  std_logic;   -- 25 MHz

        i_Switch_1   : in  std_logic;   -- baud rate down
        i_Switch_2   : in  std_logic;   -- baud rate up
        i_Switch_3   : in  std_logic;   -- text colour
        i_Switch_4   : in  std_logic;   -- clear the screen

        o_LED_4      : out std_logic;   -- bell

        o_Segment1_A : out std_logic;   -- baud rate, first two digits
        o_Segment1_B : out std_logic;
        o_Segment1_C : out std_logic;
        o_Segment1_D : out std_logic;
        o_Segment1_E : out std_logic;
        o_Segment1_F : out std_logic;
        o_Segment1_G : out std_logic;
        o_Segment2_A : out std_logic;
        o_Segment2_B : out std_logic;
        o_Segment2_C : out std_logic;
        o_Segment2_D : out std_logic;
        o_Segment2_E : out std_logic;
        o_Segment2_F : out std_logic;
        o_Segment2_G : out std_logic;

        i_PMOD_RX    : in  std_logic;
        o_PMOD_TX    : out std_logic;
        i_PS2_Clk    : in  std_logic;
        i_PS2_Data   : in  std_logic;

        o_VGA_HSync  : out std_logic;
        o_VGA_VSync  : out std_logic;
        o_VGA_Red_0  : out std_logic;
        o_VGA_Red_1  : out std_logic;
        o_VGA_Red_2  : out std_logic;
        o_VGA_Grn_0  : out std_logic;
        o_VGA_Grn_1  : out std_logic;
        o_VGA_Grn_2  : out std_logic;
        o_VGA_Blu_0  : out std_logic;
        o_VGA_Blu_1  : out std_logic;
        o_VGA_Blu_2  : out std_logic
    );
end entity vt52;

architecture rtl of vt52 is

    -- Baud rates 1200 to 115200, as 25 MHz clocks per bit, and the first two
    -- digits shown on the display.
    subtype baud_t is integer range 0 to 7;
    type div_table_t is array (baud_t) of natural;
    type digit_table_t is array (baud_t) of integer range 0 to 9;
    constant BAUD_DIV : div_table_t := (20833, 10417, 5208, 2604, 1302, 651, 434, 217);
    constant DIGIT_HI : digit_table_t := (1, 2, 4, 9, 1, 3, 5, 1);
    constant DIGIT_LO : digit_table_t := (2, 4, 8, 6, 9, 8, 7, 1);

    -- Segments A to G, left to right. The display is active low.
    type seg_table_t is array (0 to 9) of std_logic_vector(6 downto 0);
    constant SEGMENTS : seg_table_t := (
        "0000001", "1001111", "0010010", "0000110", "1001100",
        "0100100", "0100000", "0001111", "0000000", "0000100"
    );

    -- 640x480 at 60 Hz, with a 25 MHz pixel clock.
    constant H_VISIBLE    : natural := 640;
    constant H_SYNC_START : natural := 656;
    constant H_SYNC_END   : natural := 752;
    constant H_LAST       : natural := 799;
    constant V_VISIBLE    : natural := 480;
    constant V_SYNC_START : natural := 490;
    constant V_SYNC_END   : natural := 492;
    constant V_LAST       : natural := 524;

    -- A text cell is 20 lines. The 16-line glyph starts on line 2.
    constant CELL_LAST   : natural := 19;
    constant GLYPH_FIRST : natural := 2;
    constant GLYPH_LAST  : natural := 17;

    signal sample_count : unsigned(DEBOUNCE_BITS - 1 downto 0) := (others => '0');
    signal sw_meta      : std_logic_vector(4 downto 1) := (others => '0');
    signal sw_sync      : std_logic_vector(4 downto 1) := (others => '0');
    signal sw_held      : std_logic_vector(4 downto 1) := (others => '0');
    signal baud         : baud_t := 7;
    signal clear        : std_logic := '0';
    signal colour       : unsigned(2 downto 0) := "111";   -- red, green, blue
    signal div          : unsigned(14 downto 0);

    signal rx_data      : std_logic_vector(7 downto 0);
    signal rx_valid     : std_logic;

    type fifo_t is array (0 to 511) of std_logic_vector(7 downto 0);
    signal fifo         : fifo_t;
    signal fifo_wp      : unsigned(8 downto 0) := (others => '0');
    signal fifo_rp      : unsigned(8 downto 0) := (others => '0');
    signal fifo_q       : std_logic_vector(7 downto 0);
    signal fifo_empty   : std_logic;
    signal fifo_pop     : std_logic;

    type cram_t is array (0 to 2047) of std_logic_vector(7 downto 0);
    signal cram         : cram_t := (others => x"20");
    signal wr_en        : std_logic;
    signal wr_addr      : unsigned(10 downto 0);
    signal wr_data      : std_logic_vector(7 downto 0);
    signal cur_row      : unsigned(4 downto 0);
    signal cur_col      : unsigned(6 downto 0);
    signal top          : unsigned(4 downto 0);
    signal bell         : std_logic;
    signal ident        : std_logic;
    signal bell_count   : unsigned(22 downto 0) := (others => '0');

    signal ps2_code     : std_logic_vector(7 downto 0);
    signal ps2_valid    : std_logic;
    signal kb_byte      : std_logic_vector(7 downto 0);
    signal kb_esc       : std_logic;
    signal kb_valid     : std_logic;

    type txq_t is array (0 to 2) of std_logic_vector(7 downto 0);
    signal txq          : txq_t := (others => x"00");
    signal txq_n        : integer range 0 to 3 := 0;
    signal kb_pend      : std_logic := '0';
    signal kb_pend_esc  : std_logic := '0';
    signal kb_hold      : std_logic_vector(7 downto 0) := (others => '0');
    signal id_pend      : std_logic := '0';
    signal tx_data      : std_logic_vector(7 downto 0) := (others => '0');
    signal tx_start     : std_logic := '0';
    signal tx_ready     : std_logic;

    signal hcnt         : unsigned(9 downto 0) := (others => '0');
    signal vcnt         : unsigned(9 downto 0) := (others => '0');
    signal vrow         : unsigned(4 downto 0) := (others => '0');
    signal vline        : integer range 0 to CELL_LAST := 0;
    signal frame        : unsigned(5 downto 0) := (others => '0');
    signal rd_addr      : unsigned(10 downto 0);
    signal char_q       : std_logic_vector(7 downto 0) := (others => '0');
    signal font_addr    : unsigned(10 downto 0);
    signal font_q       : std_logic_vector(7 downto 0) := (others => '0');
    signal shifter      : std_logic_vector(7 downto 0) := (others => '0');
    signal pixel        : std_logic := '0';
    signal hsync_d      : std_logic_vector(3 downto 0) := (others => '1');
    signal vsync_d      : std_logic_vector(3 downto 0) := (others => '1');
    signal visible_d    : std_logic_vector(3 downto 0) := (others => '0');
    signal seg_hi       : std_logic_vector(6 downto 0);
    signal seg_lo       : std_logic_vector(6 downto 0);

begin

    ---------------------------------------------------------------- switches

    p_switches : process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            sw_meta <= i_Switch_4 & i_Switch_3 & i_Switch_2 & i_Switch_1;
            sw_sync <= sw_meta;
            sample_count <= sample_count + 1;
            clear <= '0';

            if sample_count = 0 then
                sw_held <= sw_sync;
                if sw_sync(1) = '1' and sw_held(1) = '0' and baud /= 0 then
                    baud <= baud - 1;
                elsif sw_sync(2) = '1' and sw_held(2) = '0' and baud /= 7 then
                    baud <= baud + 1;
                end if;
                -- White, yellow, magenta, red, cyan, green, blue, black, white.
                if sw_sync(3) = '1' and sw_held(3) = '0' then
                    colour <= colour - 1;
                end if;
                if sw_sync(4) = '1' and sw_held(4) = '0' then
                    clear <= '1';
                end if;
            end if;
        end if;
    end process;

    div <= to_unsigned(BAUD_DIV(baud), 15);

    seg_hi <= SEGMENTS(DIGIT_HI(baud));
    seg_lo <= SEGMENTS(DIGIT_LO(baud));

    o_Segment1_A <= seg_hi(6);
    o_Segment1_B <= seg_hi(5);
    o_Segment1_C <= seg_hi(4);
    o_Segment1_D <= seg_hi(3);
    o_Segment1_E <= seg_hi(2);
    o_Segment1_F <= seg_hi(1);
    o_Segment1_G <= seg_hi(0);
    o_Segment2_A <= seg_lo(6);
    o_Segment2_B <= seg_lo(5);
    o_Segment2_C <= seg_lo(4);
    o_Segment2_D <= seg_lo(3);
    o_Segment2_E <= seg_lo(2);
    o_Segment2_F <= seg_lo(1);
    o_Segment2_G <= seg_lo(0);

    o_LED_4 <= '1' when bell_count /= 0 else '0';

    ---------------------------------------------------------------- serial

    u_rx : entity work.uart_rx
        port map (i_Clk => i_Clk, i_Div => div, i_Rx => i_PMOD_RX,
                  o_Data => rx_data, o_Valid => rx_valid);

    u_tx : entity work.uart_tx
        port map (i_Clk => i_Clk, i_Div => div, i_Data => tx_data, i_Start => tx_start,
                  o_Ready => tx_ready, o_Tx => o_PMOD_TX);

    -- Received bytes wait here while the engine clears the screen. Bytes that
    -- arrive when the FIFO is full are dropped.
    p_fifo : process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            if rx_valid = '1' and fifo_wp + 1 /= fifo_rp then
                fifo(to_integer(fifo_wp)) <= rx_data;
                fifo_wp <= fifo_wp + 1;
            end if;
            fifo_q <= fifo(to_integer(fifo_rp));
            if fifo_pop = '1' then
                fifo_rp <= fifo_rp + 1;
            end if;
        end if;
    end process;

    fifo_empty <= '1' when fifo_wp = fifo_rp else '0';

    -- Bytes to send: the identify answer, or one key.
    p_txq : process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            tx_start <= '0';

            if txq_n = 0 then
                if id_pend = '1' then
                    id_pend <= '0';
                    txq     <= (x"1B", x"2F", x"4B");
                    txq_n   <= 3;
                elsif kb_pend = '1' then
                    kb_pend <= '0';
                    if kb_pend_esc = '1' then
                        txq   <= (x"1B", kb_hold, x"00");
                        txq_n <= 2;
                    else
                        txq   <= (kb_hold, x"00", x"00");
                        txq_n <= 1;
                    end if;
                end if;
            elsif tx_ready = '1' and tx_start = '0' then
                tx_data  <= txq(0);
                tx_start <= '1';
                txq      <= (txq(1), txq(2), x"00");
                txq_n    <= txq_n - 1;
            end if;

            if ident = '1' then
                id_pend <= '1';
            end if;
            if kb_valid = '1' then
                kb_pend     <= '1';
                kb_pend_esc <= kb_esc;
                kb_hold     <= kb_byte;
            end if;
        end if;
    end process;

    ---------------------------------------------------------------- keyboard

    u_ps2 : entity work.ps2_rx
        port map (i_Clk => i_Clk, i_Ps2Clk => i_PS2_Clk, i_Ps2Data => i_PS2_Data,
                  o_Code => ps2_code, o_Valid => ps2_valid);

    u_kbd : entity work.keyboard
        generic map (UK_LAYOUT => UK_LAYOUT)
        port map (i_Clk => i_Clk, i_Code => ps2_code, i_Valid => ps2_valid,
                  o_Byte => kb_byte, o_Esc => kb_esc, o_Valid => kb_valid);

    ---------------------------------------------------------------- terminal

    u_engine : entity work.vt52_engine
        port map (i_Clk => i_Clk, i_Reset => clear,
                  i_Empty => fifo_empty, i_Data => fifo_q, o_Pop => fifo_pop,
                  o_WrEn => wr_en, o_WrAddr => wr_addr, o_WrData => wr_data,
                  o_Row => cur_row, o_Col => cur_col, o_Top => top,
                  o_Bell => bell, o_Ident => ident);

    p_bell : process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            if bell = '1' then
                bell_count <= (others => '1');
            elsif bell_count /= 0 then
                bell_count <= bell_count - 1;
            end if;
        end if;
    end process;

    p_cram : process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            if wr_en = '1' then
                cram(to_integer(wr_addr)) <= wr_data;
            end if;
            char_q <= cram(to_integer(rd_addr));
        end if;
    end process;

    ---------------------------------------------------------------- video

    p_counters : process (i_Clk)
    begin
        if rising_edge(i_Clk) then
            if hcnt /= H_LAST then
                hcnt <= hcnt + 1;
            else
                hcnt <= (others => '0');
                if vcnt /= V_LAST then
                    vcnt <= vcnt + 1;
                    if vline /= CELL_LAST then
                        vline <= vline + 1;
                    else
                        vline <= 0;
                        vrow  <= vrow + 1;
                    end if;
                else
                    vcnt  <= (others => '0');
                    vline <= 0;
                    vrow  <= (others => '0');
                    frame <= frame + 1;
                end if;
            end if;
        end if;
    end process;

    -- Each 8-pixel cell: the screen RAM is read on clock 0 of the cell, the
    -- font ROM on clock 1, and the shifter loads on clock 2. The first pixel
    -- leaves the output register on clock 4, so sync and blanking are delayed
    -- by 4 clocks.
    p_rd_addr : process (vrow, top, hcnt)
        variable p : unsigned(5 downto 0);
    begin
        p := ('0' & vrow) + ('0' & top);
        if p >= 24 then
            p := p - 24;
        end if;
        rd_addr <= shift_left(resize(p, 11), 6) + shift_left(resize(p, 11), 4)
                   + resize(hcnt(9 downto 3), 11);
    end process;

    font_addr <= unsigned(char_q(6 downto 0)) & to_unsigned(vline - GLYPH_FIRST, 4)
                 when vline >= GLYPH_FIRST and vline <= GLYPH_LAST
                 else unsigned(char_q(6 downto 0)) & "0000";

    p_pixels : process (i_Clk)
        variable glyph  : std_logic_vector(7 downto 0);
        variable invert  : std_logic;
        variable visible : std_logic;
        variable hsync_n : std_logic;
        variable vsync_n : std_logic;
    begin
        if rising_edge(i_Clk) then
            font_q <= FONT(to_integer(font_addr));

            if hcnt(2 downto 0) = "010" then
                if vline >= GLYPH_FIRST and vline <= GLYPH_LAST then
                    glyph := font_q;
                else
                    glyph := (others => '0');
                end if;
                invert := char_q(7);
                if vrow = cur_row and hcnt(9 downto 3) = cur_col and frame(5) = '1' then
                    invert := not invert;   -- block cursor, blinks at 0.9 Hz
                end if;
                shifter <= glyph xor (7 downto 0 => invert);
            else
                shifter <= shifter(6 downto 0) & '0';
            end if;

            pixel <= shifter(7) and visible_d(2);

            visible := '0';
            hsync_n := '1';
            vsync_n := '1';
            if hcnt < H_VISIBLE and vcnt < V_VISIBLE then
                visible := '1';
            end if;
            if hcnt >= H_SYNC_START and hcnt < H_SYNC_END then
                hsync_n := '0';
            end if;
            if vcnt >= V_SYNC_START and vcnt < V_SYNC_END then
                vsync_n := '0';
            end if;
            visible_d <= visible_d(2 downto 0) & visible;
            hsync_d   <= hsync_d(2 downto 0) & hsync_n;
            vsync_d   <= vsync_d(2 downto 0) & vsync_n;
        end if;
    end process;

    o_VGA_HSync <= hsync_d(3);
    o_VGA_VSync <= vsync_d(3);
    o_VGA_Red_0 <= pixel and colour(2);
    o_VGA_Red_1 <= pixel and colour(2);
    o_VGA_Red_2 <= pixel and colour(2);
    o_VGA_Grn_0 <= pixel and colour(1);
    o_VGA_Grn_1 <= pixel and colour(1);
    o_VGA_Grn_2 <= pixel and colour(1);
    o_VGA_Blu_0 <= pixel and colour(0);
    o_VGA_Blu_1 <= pixel and colour(0);
    o_VGA_Blu_2 <= pixel and colour(0);

end architecture rtl;
