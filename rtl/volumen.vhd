-- ============================================================
-- volumen.vhd
-- Control digital de volumen, independiente de la envolvente:
--   vol = 0 silencio, 1 = 25 %, 2 = 50 %, 3 = 75 %, 4 = 100 %
--   y = (x * vol) / 4  (corrimiento aritmetico, redondeo hacia
--   abajo); vol de 5 a 7 se toma como 4.
-- x * vol se arma con corrimientos y una suma (sin multiplicador).
-- Muestras de 12 bits con signo; |y| <= |x|.
-- sal_valida llega 1 ciclo despues de ent_valida.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity volumen is
    port (
        clk        : in  std_logic;
        rst        : in  std_logic;   -- sincrono, activo en alto
        ent_valida : in  std_logic;
        x          : in  std_logic_vector(11 downto 0);
        vol        : in  std_logic_vector(2 downto 0);
        y          : out std_logic_vector(11 downto 0);
        sal_valida : out std_logic
    );
end entity volumen;

architecture rtl of volumen is
    signal salida_reg : signed(11 downto 0) := (others => '0');
    signal valida_reg : std_logic := '0';
begin

    -- Multiplica por el volumen (0 a 4) con corrimientos y una suma,
    -- y divide entre 4 con un corrimiento aritmetico
    escalar_volumen : process (clk)
        variable muestra_ext : signed(14 downto 0);
        variable producto    : signed(14 downto 0);
    begin
        if rising_edge(clk) then
            valida_reg <= '0';
            if rst = '1' then
                salida_reg <= (others => '0');
            elsif ent_valida = '1' then
                muestra_ext := resize(signed(x), 15);
                case vol is
                    when "000"  => producto := (others => '0');            -- 0
                    when "001"  => producto := muestra_ext;                         -- x
                    when "010"  => producto := shift_left(muestra_ext, 1);          -- 2x
                    when "011"  => producto := muestra_ext + shift_left(muestra_ext, 1);     -- 3x
                    when others => producto := shift_left(muestra_ext, 2);          -- 4x
                end case;
                salida_reg <= resize(shift_right(producto, 2), 12);
                valida_reg <= '1';
            end if;
        end if;
    end process;

    y          <= std_logic_vector(salida_reg);
    sal_valida <= valida_reg;

end architecture rtl;
