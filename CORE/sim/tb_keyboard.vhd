-- v1.7 (M17003): banco de pruebas del mapa de teclas de keyboard.vhd.
-- Comprueba los simbolos nuevos (= + * libra, [ ] { }, \ `, |), que el Shift que el core
-- anade o quita es el correcto, y que al soltar las teclas en cualquier orden no queda
-- ninguna tecla del CPC pulsada.
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_keyboard is
end tb_keyboard;

architecture sim of tb_keyboard is
   -- codigos de tecla del MEGA65 (keyboard.vhd)
   constant K_LSHIFT : integer := 15;
   constant K_RSHIFT : integer := 52;
   constant K_PLUS   : integer := 40;
   constant K_MINUS  : integer := 43;
   constant K_COLON  : integer := 45;
   constant K_AT     : integer := 46;
   constant K_GBP    : integer := 48;
   constant K_AST    : integer := 49;
   constant K_SEMI   : integer := 50;
   constant K_EQUAL  : integer := 53;
   constant K_UP     : integer := 54;   -- flecha arriba (simbolo)
   constant K_LEFT   : integer := 57;   -- flecha izquierda (simbolo)
   constant K_MEGA   : integer := 61;
   constant K_A      : integer := 10;
   constant K_RETURN : integer := 1;
   constant K_SLASH  : integer := 55;
   constant K_7      : integer := 24;
   constant K_CTRL   : integer := 58;

   signal clk     : std_logic := '0';
   signal key_num : integer range 0 to 79 := 0;
   signal key_n   : std_logic := '1';
   signal row     : std_logic_vector(3 downto 0) := x"0";
   signal col     : std_logic_vector(7 downto 0);
   signal done    : boolean := false;

   type t_mat is array (0 to 9) of std_logic_vector(7 downto 0);
begin
   clk <= not clk after 5 ns when not done;

   dut : entity work.keyboard
      port map (clk_main_i => clk, key_num_i => key_num, key_pressed_n_i => key_n,
                cpc_row_i => row, cpc_col_o => col,
                joy1_i => (others => '0'), joy2_i => (others => '0'));

   process
      procedure key(k : integer; down : boolean) is
      begin
         key_num <= k;
         if down then key_n <= '0'; else key_n <= '1'; end if;
         wait until rising_edge(clk);
         wait until rising_edge(clk);
      end procedure;

      -- lee la matriz entera (activo alto)
      procedure read_mat(m : out t_mat) is
      begin
         for r in 0 to 9 loop
            row <= std_logic_vector(to_unsigned(r, 4));
            wait for 1 ns;
            m(r) := not col;
         end loop;
      end procedure;

      -- espera exactamente las teclas del CPC (fila, bit) dadas; -1 = ninguna
      procedure expect(name : string; r1, b1, r2, b2 : integer; r3 : integer := -1; b3 : integer := 0) is
         variable m, e : t_mat := (others => (others => '0'));
      begin
         if r1 >= 0 then e(r1)(b1) := '1'; end if;
         if r2 >= 0 then e(r2)(b2) := '1'; end if;
         if r3 >= 0 then e(r3)(b3) := '1'; end if;
         read_mat(m);
         for r in 0 to 9 loop
            assert m(r) = e(r)
               report "FALLO " & name & ": fila " & integer'image(r) & " = " &
                      integer'image(to_integer(unsigned(m(r)))) & ", esperado " &
                      integer'image(to_integer(unsigned(e(r))))
               severity failure;
         end loop;
         report "OK: " & name;
      end procedure;

      procedure none(name : string) is
      begin
         expect(name & " (soltado)", -1, 0, -1, 0);
      end procedure;

      -- CPC: Shift = fila 2 bit 5
      constant SR : integer := 2; constant SB : integer := 5;
   begin
      wait until rising_edge(clk);
      none("inicio");

      -- = + * libra: tecla del CPC + Shift anadido
      key(K_EQUAL, true);  expect("=", 3, 1, SR, SB);  key(K_EQUAL, false); none("=");
      key(K_PLUS, true);   expect("+", 3, 4, SR, SB);  key(K_PLUS, false);  none("+");
      key(K_AST, true);    expect("*", 3, 5, SR, SB);  key(K_AST, false);   none("*");
      key(K_GBP, true);    expect("libra", 3, 0, SR, SB); key(K_GBP, false); none("libra");

      -- teclas de siempre, sin y con Shift
      key(K_COLON, true);  expect(":", 3, 5, -1, 0);   key(K_COLON, false); none(":");
      key(K_SEMI, true);   expect(";", 3, 4, -1, 0);   key(K_SEMI, false);  none(";");
      key(K_UP, true);     expect("^", 3, 0, -1, 0);   key(K_UP, false);    none("^");
      key(K_LSHIFT, true); key(K_MINUS, true); expect("Shift + - (=)", 3, 1, SR, SB);
      key(K_LSHIFT, false); expect("- tras soltar Shift", 3, 1, -1, 0);
      key(K_MINUS, false); none("Shift + -");
      key(K_LSHIFT, true); key(K_AT, true); expect("Shift + @ (|)", 3, 2, SR, SB);
      key(K_AT, false); key(K_LSHIFT, false); none("Shift + @");

      -- Shift + : / ; = [ / ] sin Shift del CPC; soltar en los dos ordenes
      key(K_LSHIFT, true); key(K_COLON, true); expect("Shift + : ([)", 2, 1, -1, 0);
      key(K_LSHIFT, false); expect(": tras soltar Shift", 3, 5, -1, 0);
      key(K_COLON, false); none("Shift + : (Shift primero)");
      key(K_RSHIFT, true); key(K_SEMI, true); expect("Shift dcho + ; (])", 2, 3, -1, 0);
      key(K_SEMI, false); expect("Shift solo", SR, SB, -1, 0);
      key(K_RSHIFT, false); none("Shift + ; (; primero)");

      -- MEGA + : / ; = { / } (Shift del CPC + [ / ])
      key(K_MEGA, true); key(K_COLON, true); expect("MEGA + : ({)", 2, 1, SR, SB);
      key(K_MEGA, false); expect(": tras soltar MEGA", 3, 5, -1, 0);
      key(K_COLON, false); none("MEGA + :");
      key(K_MEGA, true); key(K_SEMI, true); expect("MEGA + ; (})", 2, 3, SR, SB);
      key(K_SEMI, false); key(K_MEGA, false); none("MEGA + ;");

      -- MEGA + / = \ ; MEGA + 7 = ` (Shift + \) ; la flecha izquierda queda libre
      key(K_MEGA, true); key(K_SLASH, true); expect("MEGA + / (\)", 2, 6, -1, 0);
      key(K_MEGA, false); expect("/ tras soltar MEGA", 3, 6, -1, 0);
      key(K_SLASH, false); none("MEGA + /");
      key(K_MEGA, true); key(K_7, true); expect("MEGA + 7 (`)", 2, 6, SR, SB);
      key(K_7, false); key(K_MEGA, false); none("MEGA + 7");
      key(K_7, true); expect("7", 5, 1, -1, 0); key(K_7, false); none("7");
      key(K_LEFT, true); none("flecha izquierda libre"); key(K_LEFT, false);

      -- Shift + flecha arriba = | (Shift + @), sin ^
      key(K_LSHIFT, true); key(K_UP, true); expect("Shift + flecha arriba (|)", 3, 2, SR, SB);
      key(K_LSHIFT, false); expect("flecha arriba tras soltar Shift", 3, 0, -1, 0);
      key(K_UP, false); none("Shift + flecha arriba");

      -- = mientras se mantiene una letra, y soltar en otro orden
      key(K_A, true); key(K_EQUAL, true); expect("A + =", 8, 5, 3, 1, SR, SB);
      key(K_EQUAL, false); expect("A tras soltar =", 8, 5, -1, 0);
      key(K_A, false); none("A + =");

      -- RETURN = Enter principal; MEGA + RETURN = Enter pequeno; CTRL + MEGA + RETURN (RUN")
      key(K_RETURN, true); expect("RETURN", 2, 2, -1, 0); key(K_RETURN, false); none("RETURN");
      key(K_MEGA, true); key(K_RETURN, true); expect("MEGA + RETURN (Enter pequeno)", 0, 6, -1, 0);
      key(K_MEGA, false); expect("RETURN tras soltar MEGA", 2, 2, -1, 0);
      key(K_RETURN, false); none("MEGA + RETURN");
      key(K_CTRL, true); key(K_MEGA, true); key(K_RETURN, true);
      expect("CTRL + MEGA + RETURN", 0, 6, 2, 7);
      key(K_CTRL, false); key(K_RETURN, false); key(K_MEGA, false); none("CTRL + MEGA + RETURN");

      report "TB_KEYBOARD PASADO";
      done <= true;
      wait;
   end process;
end sim;
