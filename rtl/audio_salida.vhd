-- ============================================================
-- audio_salida.vhd
-- Etapa de salida de audio del sintetizador:
--
--   voz0..2 -> mezclador -> tremolo -> eco -> volumen -> (+) -> PWM
--                                                         ^
--                                     metronomo (clic) ---+
--
-- Formato interno: 12 bits con signo = muestra de 8 bits con 4 bits
-- de fraccion (escala completa +-2032 = +-127.0).
--   mezclador : (voz0 + voz1 + voz2) / 2, saturado
--   efecto    : 00 ninguno, 01 tremolo, 10 eco, 11 los dos
--               (tremolo primero, luego eco)
--   volumen   : 0, 25, 50, 75 o 100 %
--   final     : y / 16 (a 8 bits) + clic del metronomo, saturado a
--               +-127; el clic no pasa por el volumen
--   salida_pwm: PWM de 8 bits a 97.7 kHz con duty = muestra + 128
-- Todo avanza con tick_fs (una muestra cada 512 ciclos); la cadena
-- tarda 9 ciclos desde tick_fs hasta la muestra final y el PWM la
-- toma al empezar su siguiente periodo de 256 ciclos.
--   clip  : '1' si hubo saturacion (mezcla, eco o suma final) en
--           los ultimos ~100 ms
--   nivel : |muestra final| (0..127), para medidores
--   beat, acento: pulsos del metronomo
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity audio_salida is
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;   -- sincrono, activo en alto
        tick_fs  : in  std_logic;   -- pulso de 1 ciclo cada FS_DIV ciclos
        tick_1ms : in  std_logic;   -- pulso de 1 ciclo cada 1 ms
        voz0     : in  std_logic_vector(7 downto 0);   -- con signo
        voz1     : in  std_logic_vector(7 downto 0);
        voz2     : in  std_logic_vector(7 downto 0);
        volumen  : in  std_logic_vector(2 downto 0);   -- 0..4
        efecto   : in  std_logic_vector(1 downto 0);   -- E_*
        metro_on : in  std_logic;
        tempo    : in  std_logic_vector(1 downto 0);   -- periodo_beat_ms
        pwm      : out std_logic;
        beat     : out std_logic;
        acento   : out std_logic;
        clip     : out std_logic;
        nivel    : out std_logic_vector(7 downto 0)
    );
end entity audio_salida;

architecture estructural of audio_salida is
    constant CLIP_MS : natural := 100;

    -- efectos encendidos segun el selector
    signal activa_tremolo, activa_eco : std_logic;

    -- muestra de 12 bits a la salida de cada etapa, con su pulso de
    -- valida y, donde aplica, el aviso de saturacion
    signal muestra_mezcla, muestra_tremolo : std_logic_vector(11 downto 0);
    signal muestra_eco, muestra_volumen    : std_logic_vector(11 downto 0);
    signal valida_mezcla, valida_tremolo   : std_logic;
    signal valida_eco, valida_volumen      : std_logic;
    signal satura_mezcla, satura_eco       : std_logic;

    -- clic del metronomo, 8 bits con signo
    signal muestra_clic : std_logic_vector(7 downto 0);

    -- etapa final

    signal muestra_final        : signed(7 downto 0) := (others => '0');
    signal muestra_final_vector : std_logic_vector(7 downto 0);
    signal nivel_final          : unsigned(7 downto 0) := (others => '0');
    signal contador_clip        : natural range 0 to CLIP_MS := 0;
begin

    activa_tremolo <= '1' when efecto = E_TREMOLO or efecto = E_AMBOS else '0';
    activa_eco     <= '1' when efecto = E_ECO or efecto = E_AMBOS else '0';

    -- Cadena de audio: cada etapa avisa con su pulso de valida que
    -- la siguiente ya puede tomar la muestra
    u_mez : entity work.mezclador
        port map (
            clk        => clk,
            rst        => rst,
            ent_valida => tick_fs,
            voz0       => voz0,
            voz1       => voz1,
            voz2       => voz2,
            mezcla     => muestra_mezcla,
            sal_valida => valida_mezcla,
            satura     => satura_mezcla
        );

    u_tre : entity work.tremolo
        port map (
            clk        => clk,
            rst        => rst,
            activo     => activa_tremolo,
            ent_valida => valida_mezcla,
            x          => muestra_mezcla,
            y          => muestra_tremolo,
            sal_valida => valida_tremolo
        );

    u_eco : entity work.eco
        generic map (RETARDO => 4096)
        port map (
            clk        => clk,
            rst        => rst,
            activo     => activa_eco,
            ent_valida => valida_tremolo,
            x          => muestra_tremolo,
            y          => muestra_eco,
            sal_valida => valida_eco,
            satura     => satura_eco
        );

    u_vol : entity work.volumen
        port map (
            clk        => clk,
            rst        => rst,
            ent_valida => valida_eco,
            x          => muestra_eco,
            vol        => volumen,
            y          => muestra_volumen,
            sal_valida => valida_volumen
        );

    u_met : entity work.metronomo
        port map (
            clk      => clk,
            rst      => rst,
            tick_fs  => tick_fs,
            tick_1ms => tick_1ms,
            metro_on => metro_on,
            tempo    => tempo,
            beat     => beat,
            acento   => acento,
            clic     => muestra_clic
        );

    -- Etapa final. Con cada muestra del volumen:
    --   1) la baja a 8 bits (entre 16) y le suma el clic,
    --   2) satura el resultado a +-127,
    --   3) guarda la muestra para el PWM y su valor absoluto como nivel.
    -- Ademas sostiene clip mientras haya saturaciones recientes.
    combinar_y_saturar : process (clk)
        variable suma_final    : integer range -256 to 256;
        variable suma_saturada : integer range -127 to 127;
        variable satura_final  : boolean;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                muestra_final <= (others => '0');
                nivel_final   <= (others => '0');
                contador_clip <= 0;
            else
                satura_final := false;
                if valida_volumen = '1' then
                    suma_final := to_integer(shift_right(signed(muestra_volumen), 4)) +
                                  to_integer(signed(muestra_clic));
                    if suma_final > 127 then
                        suma_saturada := 127;
                        satura_final  := true;
                    elsif suma_final < -127 then
                        suma_saturada := -127;
                        satura_final  := true;
                    else
                        suma_saturada := suma_final;
                    end if;
                    muestra_final <= to_signed(suma_saturada, 8);
                    if suma_saturada < 0 then
                        nivel_final <= to_unsigned(-suma_saturada, 8);
                    else
                        nivel_final <= to_unsigned(suma_saturada, 8);
                    end if;
                end if;

                -- cualquier saturacion recarga el contador; clip baja
                -- CLIP_MS ms despues de la ultima
                if (valida_mezcla = '1' and satura_mezcla = '1') or
                   (valida_eco = '1' and satura_eco = '1') or satura_final then
                    contador_clip <= CLIP_MS;
                elsif tick_1ms = '1' and contador_clip /= 0 then
                    contador_clip <= contador_clip - 1;
                end if;
            end if;
        end if;
    end process;

    u_pwm : entity work.salida_pwm
        port map (
            clk     => clk,
            rst     => rst,
            muestra => muestra_final_vector,
            pwm     => pwm
        );

    muestra_final_vector <= std_logic_vector(muestra_final);
    clip                 <= '1' when contador_clip /= 0 else '0';
    nivel                <= std_logic_vector(nivel_final);

end architecture estructural;
