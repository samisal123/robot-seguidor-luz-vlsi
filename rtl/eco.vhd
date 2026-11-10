-- ============================================================
-- eco.vhd
-- Efecto de eco (retardo con realimentacion):
--   y[n] = saturar( x[n] + y[n - RETARDO] / 2 )
-- Con RETARDO = 4096 muestras el eco llega 84 ms despues y cada
-- repeticion vale la mitad de la anterior.
-- La linea de retardo es una RAM de RETARDO x 12 bits con
-- escritura sincrona y lectura registrada (plantilla de RAM de un
-- puerto de Quartus, que la mapea en bloques M4K; en la
-- compilacion para la EP2C5 ocupa 11 de los 26 bloques). Con cada muestra se lee
-- la posicion del puntero (lo que se escribio hace RETARDO
-- muestras), se calcula y, se escribe y en esa misma posicion y
-- el puntero avanza. La RAM no necesita valores iniciales: hasta
-- que el puntero da su primera vuelta despues del reset
-- (retardo_lleno = '0') el retardo vale 0 y nunca se oye basura.
-- Con activo = '0' la muestra pasa sin cambio y en la RAM se
-- escribe x, asi al activarlo el eco empieza con lo reciente.
-- sal_valida llega 3 ciclos despues de ent_valida; acepta una
-- muestra cada 3 ciclos o mas. satura = '1' junto con sal_valida
-- si la suma se tuvo que saturar.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity eco is
    generic (
        RETARDO : positive := 4096     -- muestras
    );
    port (
        clk        : in  std_logic;
        rst        : in  std_logic;   -- sincrono, activo en alto
        activo     : in  std_logic;
        ent_valida : in  std_logic;
        x          : in  std_logic_vector(11 downto 0);
        y          : out std_logic_vector(11 downto 0);
        sal_valida : out std_logic;
        satura     : out std_logic
    );
end entity eco;

architecture rtl of eco is
    constant TOPE : integer := 2032;   -- 127 * 16

    type t_ram is array (0 to RETARDO - 1) of std_logic_vector(11 downto 0);
    signal memoria_retardo : t_ram;

    signal puntero       : natural range 0 to RETARDO - 1 := 0;
    signal dato_leido    : std_logic_vector(11 downto 0);
    signal escribir      : std_logic := '0';
    signal dato_escribir : std_logic_vector(11 downto 0) := (others => '0');
    signal retardo_lleno : std_logic := '0';

    type t_etapa_eco is (REPOSO, CALCULA, ESCRIBE);
    signal etapa_eco   : t_etapa_eco := REPOSO;
    signal entrada_reg : signed(11 downto 0) := (others => '0');
    signal activo_reg  : std_logic := '0';
    signal salida_reg  : signed(11 downto 0) := (others => '0');
    signal valida_reg  : std_logic := '0';
    signal satura_reg  : std_logic := '0';
begin

    -- Linea de retardo: escritura sincrona y lectura registrada en la
    -- misma direccion, la forma que Quartus mapea en bloques M4K
    leer_escribir_retardo : process (clk)
    begin
        if rising_edge(clk) then
            if escribir = '1' then
                memoria_retardo(puntero) <= dato_escribir;
            end if;
            dato_leido <= memoria_retardo(puntero);
        end if;
    end process;

    -- Recorre tres pasos por muestra:
    --   REPOSO   espera ent_valida y guarda la muestra de entrada
    --   CALCULA  suma la mitad de la muestra retardada y satura
    --   ESCRIBE  la RAM guarda el resultado y el puntero avanza
    calcular_eco : process (clk)
        variable retardada     : integer range -2048 to 2047;
        variable suma          : integer range -4096 to 4096;
        variable suma_saturada : integer range -2032 to 2032;
    begin
        if rising_edge(clk) then
            escribir   <= '0';
            valida_reg <= '0';
            if rst = '1' then
                etapa_eco     <= REPOSO;
                puntero       <= 0;
                retardo_lleno <= '0';
                salida_reg    <= (others => '0');
                satura_reg    <= '0';
            else
                case etapa_eco is
                    when REPOSO =>
                        -- dato_leido ya trae la posicion del puntero: no
                        -- ha cambiado desde la ultima escritura
                        if ent_valida = '1' then
                            entrada_reg <= signed(x);
                            activo_reg  <= activo;
                            etapa_eco   <= CALCULA;
                        end if;

                    when CALCULA =>
                        if retardo_lleno = '1' then
                            retardada := to_integer(signed(dato_leido));
                        else
                            retardada := 0;
                        end if;
                        -- y = x + retardada / 2 (corrimiento aritmetico), saturado
                        suma := to_integer(entrada_reg) +
                                to_integer(shift_right(to_signed(retardada, 12), 1));
                        if suma > TOPE then
                            suma_saturada := TOPE;
                        elsif suma < -TOPE then
                            suma_saturada := -TOPE;
                        else
                            suma_saturada := suma;
                        end if;
                        -- sin efecto la muestra pasa igual, pero tambien se
                        -- guarda para que el eco arranque con lo reciente
                        if activo_reg = '1' then
                            salida_reg    <= to_signed(suma_saturada, 12);
                            dato_escribir <= std_logic_vector(to_signed(suma_saturada, 12));
                            if suma > TOPE or suma < -TOPE then
                                satura_reg <= '1';
                            else
                                satura_reg <= '0';
                            end if;
                        else
                            salida_reg    <= entrada_reg;
                            dato_escribir <= std_logic_vector(entrada_reg);
                            satura_reg    <= '0';
                        end if;
                        escribir  <= '1';
                        etapa_eco <= ESCRIBE;

                    when ESCRIBE =>
                        -- en este flanco la RAM guarda dato_escribir en la
                        -- posicion del puntero
                        if puntero = RETARDO - 1 then
                            puntero       <= 0;
                            retardo_lleno <= '1';
                        else
                            puntero <= puntero + 1;
                        end if;
                        valida_reg <= '1';
                        etapa_eco  <= REPOSO;
                end case;
            end if;
        end if;
    end process;

    y          <= std_logic_vector(salida_reg);
    sal_valida <= valida_reg;
    satura     <= satura_reg;

end architecture rtl;
