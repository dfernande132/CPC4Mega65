----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: fdd_util - las dos utilidades del menu sobre la disquetera fisica
--
-- Ya no hay un camino de escritura propio (floppy_scan + floppy_write + floppy_copy): las dos
-- piden a fdc_phys exactamente lo mismo que pide el u765, por el arbitro de cpc_fdd.
--
--   * FORMAT: las 40 pistas en formato DATA del CPC (una cara, 9 sectores de 512, C1-C9 en el
--     orden C1 C6 C2 C7 C3 C8 C4 C9 C5, gap 3 de formateo 52h, relleno E5). Una pista que falla
--     se cuenta (bad_o) y se sigue; protegido (NW) o sin disquete (MA) termina.
--   * COPY: la imagen .DSK o EDSK que hay en el buffer de montaje de la OTRA unidad, pista a
--     pista: un FORMAT con los ID de su Track-Info (su gap 3 y su relleno) y despues un WRITE
--     (o WRITE DELETED) de cada sector de 512 con sus datos. Las pistas vacias de un EDSK se
--     saltan; los sectores que no son de 512 se quedan formateados con el relleno; los que la
--     imagen marca sin campo de datos (ST2 MD) no se escriben. Una imagen que no es .DSK/EDSK
--     se rechaza (refused_o) sin tocar el disquete.
--
-- El buffer de montaje se lee por su puerto B (main_clk, salida registrada): una direccion y
-- tres ciclos de espera por byte, que de sobra.
--
-- fmt_i / copy_i son NIVELES (las opciones del menu). Al subir uno arranca la operacion; al
-- terminar, done_o sube y se queda hasta que la opcion baja (el firmware la desmarca al verlo).
--
-- Licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fdd_util is
generic (
   G_FMT_TRACKS : natural := 40                       -- (el banco de pruebas usa menos)
);
port (
   clk_i        : in  std_logic;
   rst_i        : in  std_logic;
   fmt_i        : in  std_logic;
   copy_i       : in  std_logic;
   active_o     : out std_logic;                      -- la utilidad tiene la disquetera
   done_o       : out std_logic := '0';
   refused_o    : out std_logic := '0';               -- protegido o imagen invalida
   nodisk_o     : out std_logic := '0';
   bad_o        : out std_logic := '0';               -- alguna pista o sector fallo
   wrote_o      : out std_logic := '0';               -- se grabo al menos una pista
   track_o      : out std_logic_vector(6 downto 0);   -- la pista en curso

   buf_addr_o   : out std_logic_vector(17 downto 0) := (others => '0');
   buf_q_i      : in  std_logic_vector(7 downto 0);

   req_o        : out std_logic := '0';
   op_o         : out std_logic_vector(1 downto 0) := "00";
   c_o, h_o, r_o, n_o : out std_logic_vector(7 downto 0) := (others => '0');
   side_o       : out std_logic := '0';
   pcn_o        : out std_logic_vector(7 downto 0) := (others => '0');
   del_o        : out std_logic := '0';
   ffirst_o     : out std_logic := '0';
   flast_o      : out std_logic := '0';
   fgap_o       : out std_logic_vector(7 downto 0) := x"52";
   ffill_o      : out std_logic_vector(7 downto 0) := x"E5";
   done_i       : in  std_logic;
   err_i        : in  std_logic_vector(15 downto 0);
   we_o         : out std_logic := '0';
   waddr_o      : out std_logic_vector(8 downto 0) := (others => '0');
   wd_o         : out std_logic_vector(7 downto 0) := (others => '0')
);
end entity fdd_util;

architecture rtl of fdd_util is

   type t_us is (U_IDLE, U_RD, U_REQW, U_FID, U_NEXTF,
                 U_CHDR, U_CCHK, U_CTRK, U_CTSZ, U_CTI, U_CFID, U_CWSI, U_CWDAT, U_CWREQ,
                 U_CNEXT, U_DONE);
   signal st, rd_ret, rq_ret : t_us := U_IDLE;

   type t_b8 is array (natural range <>) of std_logic_vector(7 downto 0);
   constant C_ORDER : t_b8(0 to 8) := (x"C1", x"C6", x"C2", x"C7", x"C3", x"C8", x"C4", x"C9", x"C5");

   signal rd_cnt    : natural range 0 to 3 := 0;
   signal rd_b      : std_logic_vector(7 downto 0) := (others => '0');
   signal req_r     : std_logic := '0';
   signal busy      : std_logic := '0';

   signal trk       : natural range 0 to 127 := 0;
   signal sid       : natural range 0 to 1 := 0;
   signal k         : natural range 0 to 31 := 0;
   signal ph        : natural range 0 to 15 := 0;
   signal w         : natural range 0 to 512 := 0;

   signal hdr       : t_b8(0 to 7) := (others => (others => '0'));
   signal ti        : t_b8(0 to 3) := (others => (others => '0'));    -- N, nsec, gap 3, relleno
   signal si        : t_b8(0 to 7) := (others => (others => '0'));    -- C H R N ST1 ST2 lenL lenH
   signal edsk      : std_logic := '0';
   signal ntrk      : natural range 0 to 255 := 0;
   signal nsid      : natural range 1 to 2 := 1;
   signal tidx      : natural range 0 to 255 := 0;                   -- pista de la imagen
   signal off       : unsigned(18 downto 0) := (others => '0');       -- la Track-Info
   signal tsz       : unsigned(16 downto 0) := (others => '0');
   signal dp        : unsigned(18 downto 0) := (others => '0');       -- los datos del sector
   signal nsec      : natural range 0 to 29 := 0;
   signal slen      : unsigned(15 downto 0) := (others => '0');

   function b2sl(b : boolean) return std_logic is
   begin
      if b then
         return '1';
      end if;
      return '0';
   end function b2sl;

begin

   active_o <= busy;
   req_o    <= req_r;
   track_o  <= std_logic_vector(to_unsigned(trk mod 128, 7));

   p_main : process (clk_i)
      procedure rd(a : unsigned; ret : t_us) is
      begin
         buf_addr_o <= std_logic_vector(a(17 downto 0));
         rd_cnt     <= 3;
         rd_ret     <= ret;
         st         <= U_RD;
      end procedure rd;

      procedure ask(o : std_logic_vector(1 downto 0); ret : t_us) is
      begin
         op_o   <= o;
         pcn_o  <= std_logic_vector(to_unsigned(trk, 8));
         side_o <= b2sl(sid = 1);
         req_r  <= not req_r;
         rq_ret <= ret;
         st     <= U_REQW;
      end procedure ask;

      variable v_len : unsigned(15 downto 0);
   begin
      if rising_edge(clk_i) then
         we_o <= '0';

         case st is
            when U_IDLE =>
               busy <= '0';
               if fmt_i = '0' and copy_i = '0' then
                  done_o    <= '0';
                  refused_o <= '0';
                  nodisk_o  <= '0';
               elsif (fmt_i = '1' or copy_i = '1') and done_o = '0' then
                  busy    <= '1';
                  bad_o   <= '0';
                  wrote_o <= '0';
                  trk     <= 0;
                  sid     <= 0;
                  k       <= 0;
                  ph      <= 0;
                  if copy_i = '1' then
                     st <= U_CHDR;
                  else
                     st <= U_FID;
                  end if;
               end if;

            -- un byte del buffer de montaje
            when U_RD =>
               if rd_cnt = 0 then
                  rd_b <= buf_q_i;
                  st   <= rd_ret;
               else
                  rd_cnt <= rd_cnt - 1;
               end if;

            -- una peticion a fdc_phys y su respuesta
            when U_REQW =>
               if done_i = req_r then
                  if err_i = x"0002" then
                     refused_o <= '1';               -- protegido: no se sigue
                     st        <= U_DONE;
                  elsif err_i = x"0001" and op_o = "11" then
                     nodisk_o <= '1';                -- sin indices: no hay disquete
                     st       <= U_DONE;
                  else
                     if err_i /= x"0000" then
                        bad_o <= '1';
                     elsif op_o = "11" and flast_o = '1' then
                        wrote_o <= '1';
                     end if;
                     st <= rq_ret;
                  end if;
               end if;

            ---------------------------------------------------------------------------------
            -- FORMAT: 40 pistas DATA
            ---------------------------------------------------------------------------------
            when U_FID =>
               c_o      <= std_logic_vector(to_unsigned(trk, 8));
               h_o      <= x"00";
               r_o      <= C_ORDER(k);
               n_o      <= x"02";
               ffirst_o <= b2sl(k = 0);
               flast_o  <= b2sl(k = 8);
               fgap_o   <= x"52";
               ffill_o  <= x"E5";
               ask("11", U_NEXTF);

            when U_NEXTF =>
               if k /= 8 then
                  k  <= k + 1;
                  st <= U_FID;
               elsif trk = G_FMT_TRACKS - 1 then
                  st <= U_DONE;
               else
                  k   <= 0;
                  trk <= trk + 1;
                  st  <= U_FID;
               end if;

            ---------------------------------------------------------------------------------
            -- COPY: la cabecera (0-3: firma, 30h pistas, 31h caras, 32h-33h tamano de pista)
            ---------------------------------------------------------------------------------
            when U_CHDR =>
               if ph /= 0 then
                  hdr(ph - 1) <= rd_b;
               end if;
               if ph = 8 then
                  st <= U_CCHK;
               else
                  ph <= ph + 1;
                  if ph < 4 then
                     rd(to_unsigned(ph, 19), U_CHDR);
                  else
                     rd(to_unsigned(16#30# + ph - 4, 19), U_CHDR);
                  end if;
               end if;

            when U_CCHK =>
               ntrk <= to_integer(unsigned(hdr(4)));
               if hdr(5) = x"02" then
                  nsid <= 2;
               else
                  nsid <= 1;
               end if;
               tidx <= 0;
               off  <= to_unsigned(256, 19);
               trk  <= 0;
               sid  <= 0;
               -- "EXTENDED CPC DSK File" o "MV - CPCEMU Disk-File"; si no, no es una imagen
               edsk <= '0';
               if hdr(0) = x"45" and hdr(1) = x"58" and hdr(2) = x"54" and hdr(3) = x"45" then
                  edsk <= '1';
               end if;
               if not ((hdr(0) = x"45" and hdr(1) = x"58" and hdr(2) = x"54" and hdr(3) = x"45") or
                       (hdr(0) = x"4D" and hdr(1) = x"56" and hdr(2) = x"20" and hdr(3) = x"2D")) or
                  unsigned(hdr(4)) = 0 or unsigned(hdr(4)) > 84 or
                  (hdr(5) /= x"01" and hdr(5) /= x"02") then
                  refused_o <= '1';
                  st        <= U_DONE;
               else
                  st <= U_CTRK;
               end if;
            -- la pista siguiente de la imagen: su tamano
            when U_CTRK =>
               if tidx = ntrk * nsid then
                  st <= U_DONE;
               elsif edsk = '1' then
                  rd(to_unsigned(16#34# + tidx, 19), U_CTSZ);
               else
                  tsz <= resize(unsigned(hdr(7)) & unsigned(hdr(6)), 17);
                  st  <= U_CTSZ;
               end if;

            when U_CTSZ =>
               if edsk = '1' then
                  tsz <= resize(unsigned(rd_b) & x"00", 17);
               end if;
               ph <= 0;
               st <= U_CTI;
               if edsk = '1' and rd_b = x"00" then
                  st <= U_CNEXT;                      -- pista vacia en el EDSK: se salta
               end if;

            -- la Track-Info: 14h N, 15h sectores, 16h gap 3, 17h relleno
            when U_CTI =>
               if off + tsz > 2 ** 18 or tsz < 256 then
                  bad_o <= '1';
                  st    <= U_DONE;                    -- se sale del buffer: la imagen no cabe
               else
                  if ph /= 0 then
                     ti(ph - 1) <= rd_b;
                  end if;
                  if ph = 4 then
                     if unsigned(ti(1)) = 0 then
                        st <= U_CNEXT;                -- sin sectores: nada que grabar
                     else
                        nsec <= 29;
                        if unsigned(ti(1)) < 29 then
                           nsec <= to_integer(unsigned(ti(1)));
                        end if;
                        k  <= 0;
                        ph <= 0;
                        st <= U_CFID;
                     end if;
                  else
                     ph <= ph + 1;
                     rd(off + 16#14# + ph, U_CTI);
                  end if;
               end if;

            -- FORMAT de la pista: un ID por peticion (C, H, R, N de su entrada de sector)
            when U_CFID =>
               if ph /= 0 then
                  si(ph - 1) <= rd_b;
               end if;
               if ph = 4 then
                  c_o      <= si(0);
                  h_o      <= si(1);
                  r_o      <= si(2);
                  n_o      <= rd_b;                   -- (si(3) se escribe este mismo ciclo)
                  ffirst_o <= b2sl(k = 0);
                  flast_o  <= b2sl(k = nsec - 1);
                  fgap_o   <= ti(2);
                  if ti(2) = x"00" then
                     fgap_o <= x"52";
                  end if;
                  ffill_o  <= ti(3);
                  ph       <= 0;
                  if k = nsec - 1 then
                     k  <= 0;
                     dp <= off + 256;
                     ask("11", U_CWSI);
                  else
                     k <= k + 1;
                     ask("11", U_CFID);
                  end if;
               else
                  ph <= ph + 1;
                  rd(off + 16#18# + 8 * k + ph, U_CFID);
               end if;

            -- los sectores: su entrada (C H R N ST1 ST2 longitud)
            when U_CWSI =>
               if ph /= 0 then
                  si(ph - 1) <= rd_b;
               end if;
               if ph = 8 then
                  -- longitud: EDSK la da la entrada (su ultimo byte llega ahora en rd_b); .DSK, la
                  -- del N de la pista
                  if edsk = '1' then
                     v_len := unsigned(rd_b) & unsigned(si(6));
                  else
                     v_len := shift_left(to_unsigned(128, 16), to_integer(unsigned(ti(0)(2 downto 0))));
                  end if;
                  slen <= v_len;
                  ph   <= 0;
                  w    <= 0;
                  if si(3) = x"02" and v_len >= 512 and si(5)(0) = '0' then
                     st <= U_CWDAT;
                  else
                     -- no es de 512, o la imagen dice que no tiene datos: solo formateado
                     dp <= dp + v_len;
                     if k = nsec - 1 then
                        st <= U_CNEXT;
                     else
                        k  <= k + 1;
                        st <= U_CWSI;
                     end if;
                  end if;
               else
                  ph <= ph + 1;
                  rd(off + 16#18# + 8 * k + ph, U_CWSI);
               end if;
            -- sus 512 bytes al buffer de escritura de fdc_phys
            when U_CWDAT =>
               if w /= 0 then
                  we_o    <= '1';
                  waddr_o <= std_logic_vector(to_unsigned(w - 1, 9));
                  wd_o    <= rd_b;
               end if;
               if w = 512 then
                  st <= U_CWREQ;
               else
                  w <= w + 1;
                  rd(dp + w, U_CWDAT);
               end if;

            when U_CWREQ =>
               c_o   <= si(0);
               h_o   <= si(1);
               r_o   <= si(2);
               n_o   <= x"02";
               del_o <= si(5)(6);                     -- ST2 CM: datos borrados
               dp    <= dp + slen;
               ph    <= 0;
               if k = nsec - 1 then
                  ask("01", U_CNEXT);
               else
                  k <= k + 1;
                  ask("01", U_CWSI);
               end if;

            -- la pista siguiente de la imagen
            when U_CNEXT =>
               off  <= off + tsz;
               tidx <= tidx + 1;
               if sid + 1 = nsid then
                  sid <= 0;
                  trk <= trk + 1;
               else
                  sid <= sid + 1;
               end if;
               st <= U_CTRK;

            when U_DONE =>
               done_o <= '1';
               busy   <= '0';
               st     <= U_IDLE;
         end case;

         if rst_i = '1' then
            st     <= U_IDLE;
            busy   <= '0';
            done_o <= '0';
         end if;
      end if;
   end process p_main;

end architecture rtl;
