-- ============================================================
-- tb_eco.vhd
-- Prueba del eco con la linea de retardo real de 4096 muestras.
-- Revisa:
--   1) 3 x 4096 + 300 muestras al azar en todo el rango, con un
--      tramo apagado a la mitad, contra un modelo:
--        retardada = y[n - 4096] (0 si la RAM aun no da la vuelta)
--        y = saturar(x + piso(retardada / 2), +-2032) si activo, si no y = x
--      y y la bandera satura deben coincidir en cada muestra
--   2) despues de un reset (la RAM sigue llena de lo anterior):
--      impulsos de 1600 en n = 0 y -1000 en n = 100 regresan
--      exactamente en n + 4096 (800, -500), n + 8192 (400, -250)
--      y n + 12288 (200, -125); todo lo demas vale 0
--   3) latencia: sal_valida 3 ciclos despues de ent_valida
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_eco is
end entity tb_eco;

architecture sim of tb_eco is
    constant T_CLK   : time := 20 ns;
    constant RETARDO : natural := 4096;
    constant TOPE    : integer := 2032;

    signal clk        : std_logic := '0';
    signal rst        : std_logic := '1';
    signal activo     : std_logic := '1';
    signal ent_valida : std_logic := '0';
    signal x          : std_logic_vector(11 downto 0) := (others => '0');
    signal y          : std_logic_vector(11 downto 0);
    signal sal_valida : std_logic;
    signal satura     : std_logic;
    signal fin        : boolean := false;

    function piso_div (a, b : integer) return integer is
    begin
        if a >= 0 then
            return a / b;
        else
            return -((-a + b - 1) / b);
        end if;
    end function;
begin

    clk <= not clk after T_CLK / 2 when not fin;

    dut : entity work.eco
        generic map (RETARDO => RETARDO)
        port map (
            clk        => clk,
            rst        => rst,
            activo     => activo,
            ent_valida => ent_valida,
            x          => x,
            y          => y,
            sal_valida => sal_valida,
            satura     => satura
        );

    estimulo : process
        type t_mem is array (0 to RETARDO - 1) of integer;
        variable modelo_retardo                     : t_mem;
        variable puntero                            : natural;
        variable retardo_lleno                      : boolean;
        variable lfsr                               : unsigned(15 downto 0) := x"BEEF";
        variable entrada, retardada, suma, esperado : integer;
        variable satura_esperada                    : std_logic;
        variable salida                             : integer;
        variable satura_medida                      : std_logic;
        variable n_sat                              : natural := 0;
        variable activo_modelo                      : std_logic;

        procedure muestra (entrada_dut : integer; a : std_logic; salida_dut : out integer;
                           sout : out std_logic) is
        begin
            x          <= std_logic_vector(to_signed(entrada_dut, 12));
            activo     <= a;
            ent_valida <= '1';
            wait until rising_edge(clk);
            ent_valida <= '0';
            wait for 1 ns;
            assert sal_valida = '0' report "sal_valida antes de tiempo (1)" severity error;
            wait until rising_edge(clk);
            wait for 1 ns;
            assert sal_valida = '0' report "sal_valida antes de tiempo (2)" severity error;
            wait until rising_edge(clk);
            wait for 1 ns;
            assert sal_valida = '1' report "sal_valida no llego a los 3 ciclos" severity error;
            salida_dut := to_integer(signed(y));
            sout := satura;
            wait until rising_edge(clk);
            wait for 1 ns;
            assert sal_valida = '0' report "sal_valida dura mas de un ciclo" severity error;
        end procedure;

        procedure siguiente_azar is
        begin
            lfsr := lfsr(14 downto 0) & (lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
        end procedure;

        function esperado_impulso (n : integer) return integer is
        begin
            case n is
                when 0     => return 1600;
                when 100   => return -1000;
                when 4096  => return 800;
                when 4196  => return -500;
                when 8192  => return 400;
                when 8292  => return -250;
                when 12288 => return 200;
                when 12388 => return -125;
                when others => return 0;
            end case;
        end function;
    begin
        for i in 1 to 4 loop
            wait until rising_edge(clk);
        end loop;
        rst <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;

        -- 1) azar contra el modelo
        puntero       := 0;
        retardo_lleno := false;
        for n in 0 to 3 * RETARDO + 299 loop
            siguiente_azar;
            entrada := to_integer(signed(lfsr(11 downto 0)));
            if entrada > TOPE then entrada := TOPE; end if;
            if entrada < -TOPE then entrada := -TOPE; end if;
            if n >= 12000 and n < 13000 then
                activo_modelo := '0';
            else
                activo_modelo := '1';
            end if;
            -- modelo
            if retardo_lleno then
                retardada := modelo_retardo(puntero);
            else
                retardada := 0;
            end if;
            if activo_modelo = '1' then
                suma := entrada + piso_div(retardada, 2);
                if suma > TOPE then
                    esperado := TOPE;  satura_esperada := '1';
                elsif suma < -TOPE then
                    esperado := -TOPE; satura_esperada := '1';
                else
                    esperado := suma;     satura_esperada := '0';
                end if;
            else
                esperado := entrada; satura_esperada := '0';
            end if;
            modelo_retardo(puntero) := esperado;
            if puntero = RETARDO - 1 then
                puntero := 0; retardo_lleno := true;
            else
                puntero := puntero + 1;
            end if;
            -- DUT
            muestra(entrada, activo_modelo, salida, satura_medida);
            assert salida = esperado
                report "muestra " & integer'image(n) & ": y = " & integer'image(salida) &
                       ", se esperaba " & integer'image(esperado) severity error;
            assert satura_medida = satura_esperada
                report "muestra " & integer'image(n) & ": satura incorrecta" severity error;
            if satura_esperada = '1' then
                n_sat := n_sat + 1;
            end if;
        end loop;
        report "azar: " & integer'image(3 * RETARDO + 300) & " muestras, " &
               integer'image(n_sat) & " saturadas";
        assert n_sat > 100 report "la prueba no ejercito la saturacion" severity error;

        -- 2) reset e impulsos: lo viejo de la RAM no debe oirse
        rst <= '1';
        wait until rising_edge(clk);
        rst <= '0';
        wait for 1 ns;
        for n in 0 to 3 * RETARDO + 199 loop
            if n = 0 then
                entrada := 1600;
            elsif n = 100 then
                entrada := -1000;
            else
                entrada := 0;
            end if;
            muestra(entrada, '1', salida, satura_medida);
            assert salida = esperado_impulso(n)
                report "impulso: y(" & integer'image(n) & ") = " & integer'image(salida) &
                       ", se esperaba " & integer'image(esperado_impulso(n)) severity error;
            assert satura_medida = '0' report "impulso: satura no debe activarse" severity error;
        end loop;

        report "tb_eco: OK";
        fin <= true;
        wait;
    end process;

end architecture sim;
