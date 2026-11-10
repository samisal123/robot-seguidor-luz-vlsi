-- ============================================================
-- metronomo.vhd
-- Metronomo de 60, 90, 120 o 150 BPM con clic audible.
-- Tiempos: cuenta milisegundos con tick_1ms y marca un tiempo cada
-- obtener_periodo_beat_ms(tempo) ms (1000, 667, 500 o 400;
-- synth_pkg).
-- Al encender metro_on el primer tiempo es inmediato y lleva
-- acento; despues hay acento en 1 de cada 4 tiempos (compas de 4).
-- Si tempo cambia a uno mas rapido, el siguiente tiempo cae en el
-- siguiente milisegundo si el contador ya paso el nuevo periodo.
--   beat   : pulso de 1 ciclo por tiempo
--   acento : '1' junto con beat en el primer tiempo del compas
-- Clic: tono cuadrado de 2 kHz (3 kHz en el acento) de unos 25 ms
-- cuya amplitud baja en linea recta de CLIC_AMP a 0. Se calcula una
-- muestra por tick_fs:
--   fase       : acumulador de 16 bits, f = incremento * Fs / 2**16
--                (2684 -> 1999.7 Hz, 4027 -> 3000.2 Hz)
--   envolvente : 16 bits; arranca en CLIC_AMP * 1024 y baja DEC_ENV
--                por muestra; amplitud = envolvente / 1024
--                (48 -> 0 en 1204 muestras = 24.7 ms)
--   clic = +amplitud o -amplitud segun el bit alto de la fase
-- Al apagar metro_on ya no hay tiempos nuevos; el clic que sonaba
-- termina solo.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity metronomo is
    generic (
        CLK_HZ   : natural := CLK_HZ_SIS;
        CLIC_AMP : natural := 48          -- amplitud inicial del clic, de 127
    );
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;   -- sincrono, activo en alto
        tick_fs  : in  std_logic;
        tick_1ms : in  std_logic;
        metro_on : in  std_logic;
        tempo    : in  std_logic_vector(1 downto 0);
        beat     : out std_logic;
        acento   : out std_logic;
        clic     : out std_logic_vector(7 downto 0)   -- con signo, cambia con tick_fs
    );
end entity metronomo;

architecture rtl of metronomo is
    constant FS_HZ   : natural := CLK_HZ / FS_DIV;                     -- 48 828
    constant INC_2K  : natural := (2000 * 65536 + FS_HZ / 2) / FS_HZ;  -- 2684
    constant INC_3K  : natural := (3000 * 65536 + FS_HZ / 2) / FS_HZ;  -- 4027
    constant N_CLIC  : natural := (25 * (CLK_HZ / 1000)) / FS_DIV;     -- 1220 muestras
    constant ENV_INI : natural := CLIC_AMP * 1024;                      -- 49 152
    constant DEC_ENV : natural := ENV_INI / N_CLIC;                     -- 40

    signal encendido_reg : std_logic := '0';
    signal contador_ms   : natural range 0 to 1023 := 0;   -- ms desde el ultimo tiempo
    signal numero_tiempo : natural range 0 to 3 := 0;      -- tiempo siguiente dentro del compas
    signal beat_reg      : std_logic := '0';
    signal acento_reg    : std_logic := '0';
    signal incremento    : unsigned(15 downto 0) := to_unsigned(INC_2K, 16);
    signal fase          : unsigned(15 downto 0) := (others => '0');
    signal envolvente    : unsigned(15 downto 0) := (others => '0');
    signal clic_reg      : signed(7 downto 0) := (others => '0');
begin

    -- En cada ciclo: 1) decide si hay un tiempo nuevo, 2) con
    -- tick_fs calcula la siguiente muestra del clic y 3) si hubo
    -- tiempo nuevo, reinicia el clic con su tono
    marcar_tiempos : process (clk)
        variable dispara   : boolean;   -- hay un tiempo en este ciclo
        variable es_acento : boolean;   -- y es el primero del compas
        variable amplitud  : signed(7 downto 0);
    begin
        if rising_edge(clk) then
            beat_reg   <= '0';
            acento_reg <= '0';
            if rst = '1' then
                encendido_reg <= '0';
                contador_ms   <= 0;
                numero_tiempo <= 0;
                incremento    <= to_unsigned(INC_2K, 16);
                fase          <= (others => '0');
                envolvente    <= (others => '0');
                clic_reg      <= (others => '0');
            else
                encendido_reg <= metro_on;
                dispara   := false;
                es_acento := false;

                -- 1) Tiempos del metronomo
                if metro_on = '1' then
                    if encendido_reg = '0' then
                        -- recien encendido: tiempo inmediato con acento
                        dispara       := true;
                        es_acento     := true;
                        contador_ms   <= 0;
                        numero_tiempo <= 1;
                    elsif tick_1ms = '1' then
                        if contador_ms >= obtener_periodo_beat_ms(tempo) - 1 then
                            -- se cumplio el periodo: tiempo nuevo y
                            -- avanza la posicion dentro del compas
                            dispara     := true;
                            es_acento   := (numero_tiempo = 0);
                            contador_ms <= 0;
                            if numero_tiempo = 3 then
                                numero_tiempo <= 0;
                            else
                                numero_tiempo <= numero_tiempo + 1;
                            end if;
                        else
                            contador_ms <= contador_ms + 1;
                        end if;
                    end if;
                end if;

                -- 2) Clic: una muestra por tick_fs. Tono cuadrado con el
                --    bit alto de la fase y amplitud que baja con la
                --    envolvente hasta llegar a 0
                if tick_fs = '1' then
                    amplitud := signed(resize(envolvente(15 downto 10), 8));
                    if fase(15) = '0' then
                        clic_reg <= amplitud;
                    else
                        clic_reg <= -amplitud;
                    end if;
                    fase <= fase + incremento;
                    if envolvente > DEC_ENV then
                        envolvente <= envolvente - DEC_ENV;
                    else
                        envolvente <= (others => '0');
                    end if;
                end if;

                -- 3) Un tiempo nuevo arranca el clic desde el principio;
                --    el acento usa el tono de 3 kHz
                if dispara then
                    beat_reg <= '1';
                    if es_acento then
                        acento_reg <= '1';
                        incremento <= to_unsigned(INC_3K, 16);
                    else
                        incremento <= to_unsigned(INC_2K, 16);
                    end if;
                    fase       <= (others => '0');
                    envolvente <= to_unsigned(ENV_INI, 16);
                end if;
            end if;
        end if;
    end process;

    beat   <= beat_reg;
    acento <= acento_reg;
    clic   <= std_logic_vector(clic_reg);

end architecture rtl;
