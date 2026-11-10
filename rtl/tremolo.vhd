-- ============================================================
-- tremolo.vhd
-- Efecto de tremolo: modula la amplitud con un LFO triangular de
-- unos 5 Hz y profundidad de 50 %.
--   LFO: acumulador de fase de 20 bits que avanza INC_LFO por
--        muestra; f = INC_LFO * Fs / 2**20 (107 -> 4.98 Hz).
--        La onda triangular sube de 0 a 255 en medio periodo y
--        baja en el otro.
--   ganancia = 256 - triangular / 2   (de 256 = 1.0 a 129 = 0.504)
--   y = x * ganancia / 256            (corrimiento aritmetico)
-- Con activo = '0' la muestra pasa sin cambio (el LFO sigue).
-- Muestras de 12 bits con signo; |y| <= |x|, nunca satura.
-- Tres etapas registradas (LFO, producto, escala): sal_valida
-- llega 3 ciclos despues de ent_valida. Acepta una muestra por
-- ciclo.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity tremolo is
    port (
        clk        : in  std_logic;
        rst        : in  std_logic;   -- sincrono, activo en alto
        activo     : in  std_logic;
        ent_valida : in  std_logic;
        x          : in  std_logic_vector(11 downto 0);
        y          : out std_logic_vector(11 downto 0);
        sal_valida : out std_logic
    );
end entity tremolo;

architecture rtl of tremolo is
    constant FS_HZ   : natural := CLK_HZ_SIS / FS_DIV;                 -- 48 828
    constant INC_LFO : natural := (5 * 2**20 + FS_HZ / 2) / FS_HZ;     -- 107

    signal fase_lfo                     : unsigned(19 downto 0) := (others => '0');
    signal ganancia                     : unsigned(8 downto 0) := to_unsigned(256, 9);
    signal muestra_etapa1               : signed(11 downto 0) := (others => '0');
    signal muestra_etapa2               : signed(11 downto 0) := (others => '0');
    signal producto                     : signed(21 downto 0) := (others => '0');
    signal activo_etapa1                : std_logic := '0';
    signal activo_etapa2                : std_logic := '0';
    signal valida_etapa1, valida_etapa2 : std_logic := '0';
    signal salida_reg                   : signed(11 downto 0) := (others => '0');
    signal valida_reg                   : std_logic := '0';
begin

    -- Cada etapa pasa la muestra, su bandera de activo y su pulso de
    -- valida a la siguiente, asi el efecto puede prenderse a mitad de
    -- camino sin mezclar muestras
    aplicar_tremolo : process (clk)
        variable triangular : unsigned(7 downto 0);
    begin
        if rising_edge(clk) then
            valida_etapa1 <= '0';
            valida_etapa2 <= '0';
            valida_reg    <= '0';
            if rst = '1' then
                fase_lfo   <= (others => '0');
                ganancia   <= to_unsigned(256, 9);
                salida_reg <= (others => '0');
            else
                -- Etapa 1: LFO triangular, ganancia y captura de la muestra
                if ent_valida = '1' then
                    fase_lfo <= fase_lfo + INC_LFO;
                    if fase_lfo(19) = '0' then
                        triangular := fase_lfo(18 downto 11);
                    else
                        triangular := 255 - fase_lfo(18 downto 11);
                    end if;
                    ganancia       <= to_unsigned(256, 9) - resize(triangular(7 downto 1), 9);
                    muestra_etapa1 <= signed(x);
                    activo_etapa1  <= activo;
                    valida_etapa1  <= '1';
                end if;
                -- Etapa 2: producto x * ganancia
                if valida_etapa1 = '1' then
                    producto       <= muestra_etapa1 * signed('0' & ganancia);
                    muestra_etapa2 <= muestra_etapa1;
                    activo_etapa2  <= activo_etapa1;
                    valida_etapa2  <= '1';
                end if;
                -- Etapa 3: escala entre 256 o paso directo
                if valida_etapa2 = '1' then
                    if activo_etapa2 = '1' then
                        salida_reg <= resize(shift_right(producto, 8), 12);
                    else
                        salida_reg <= muestra_etapa2;
                    end if;
                    valida_reg <= '1';
                end if;
            end if;
        end if;
    end process;

    y          <= std_logic_vector(salida_reg);
    sal_valida <= valida_reg;

end architecture rtl;
