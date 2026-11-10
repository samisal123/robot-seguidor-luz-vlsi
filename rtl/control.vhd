-- ============================================================
-- control.vhd
-- Unidad principal de control. Lleva el modo de operacion,
-- guarda los parametros del sintetizador, interpreta las teclas
-- de funcion (columna A-D de los dos teclados) y manda las ordenes
-- al secuenciador.
--
-- Modo: 00 interpretacion, 01 grabacion, 10 reproduccion,
--       11 configuracion. Despues del reset: interpretacion.
--
-- Teclado 2, en cualquier modo:
--   A MODO       pasa al siguiente modo (interpretacion,
--                grabacion, reproduccion, configuracion, ...)
--   B ACCION     en grabacion inicia o finaliza la grabacion; en
--                reproduccion inicia o detiene la reproduccion
--   C METRONOMO  enciende o apaga el metronomo
--   D VOLUMEN    volumen siguiente: 0 (silencio), 1, 2, 3, 4, 0...
-- Teclado 1:
--   Interpretacion, grabacion y reproduccion:
--     A octava -, B octava +, C forma siguiente, D efecto siguiente
--   Configuracion:
--     A valor -, B valor +, C parametro anterior,
--     D parametro siguiente
--   Parametros de configuracion: forma, attack, decay, sustain,
--   release, volumen y tempo (synth_pkg). Los valores se quedan en
--   sus limites (no dan la vuelta); forma, efecto y volumen si dan
--   la vuelta con sus teclas directas.
--
-- metro_suena = metro_on, salvo mientras se reproduce una
-- secuencia (el metronomo se usa al interpretar y al grabar).
-- Si se cambia de modo a mitad de una grabacion o reproduccion,
-- esta se termina (cmd_parar).
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity control is
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;   -- sincrono, activo en alto
        func           : in  std_logic_vector(7 downto 0);   -- pulsos A-D teclado 1 (3..0) y 2 (7..4)
        estado_sec     : in  std_logic_vector(1 downto 0);
        modo           : out std_logic_vector(1 downto 0);
        forma          : out std_logic_vector(1 downto 0);
        atk            : out std_logic_vector(1 downto 0);
        dec            : out std_logic_vector(1 downto 0);
        sus            : out std_logic_vector(1 downto 0);
        rel            : out std_logic_vector(1 downto 0);
        volumen        : out std_logic_vector(2 downto 0);   -- 0 silencio .. 4
        tempo          : out std_logic_vector(1 downto 0);
        efecto         : out std_logic_vector(1 downto 0);
        metro_on       : out std_logic;
        metro_suena    : out std_logic;
        octava         : out std_logic_vector(2 downto 0);
        parametro      : out std_logic_vector(2 downto 0);   -- 0 forma .. 6 tempo
        cmd_grabar     : out std_logic;
        cmd_reproducir : out std_logic;
        cmd_parar      : out std_logic
    );
end entity control;

architecture rtl of control is
    constant VOL_MAX : natural := 4;

    signal modo_actual         : std_logic_vector(1 downto 0) := M_INT;
    signal forma_actual        : natural range 0 to 3 := 0;   -- cuadrada
    signal attack_actual       : natural range 0 to 3 := 0;   -- 2 ms
    signal decay_actual        : natural range 0 to 3 := 1;   -- 200 ms
    signal sustain_actual      : natural range 0 to 3 := 2;   -- 75 %
    signal release_actual      : natural range 0 to 3 := 1;   -- 150 ms
    signal volumen_actual      : natural range 0 to VOL_MAX := 3;
    signal tempo_actual        : natural range 0 to 3 := 2;   -- 120 BPM
    signal efecto_actual       : natural range 0 to 3 := 0;   -- sin efecto
    signal metronomo_encendido : std_logic := '0';
    signal octava_actual       : natural range OCT_MIN to OCT_MAX := 4;
    signal parametro_actual    : natural range 0 to N_PARAM - 1 := P_FORMA;

    -- ordenes al secuenciador: pulsos de un ciclo
    signal orden_grabar, orden_reproducir, orden_parar : std_logic := '0';

    -- teclas de funcion del teclado 2 (pulsos de un ciclo)
    alias tecla_modo      : std_logic is func(4);
    alias tecla_accion    : std_logic is func(5);
    alias tecla_metronomo : std_logic is func(6);
    alias tecla_volumen   : std_logic is func(7);

    -- Suben o bajan un valor de configuracion sin pasar del limite
    function subir (valor, maximo : natural) return natural is
    begin
        if valor < maximo then
            return valor + 1;
        else
            return valor;
        end if;
    end function;

    function bajar (valor, minimo : natural) return natural is
    begin
        if valor > minimo then
            return valor - 1;
        else
            return valor;
        end if;
    end function;
begin

    -- Cada tecla de funcion llega como un pulso de un ciclo. En cada
    -- ciclo el proceso revisa, en este orden: la tecla MODO, las
    -- teclas del teclado 1 (segun el modo), VOLUMEN y METRONOMO, y
    -- al final decide si hay que mandar una orden al secuenciador.
    atender_teclas : process (clk)
        variable pide_menos, pide_mas : boolean;
    begin
        if rising_edge(clk) then
            orden_grabar     <= '0';
            orden_reproducir <= '0';
            orden_parar      <= '0';
            if rst = '1' then
                modo_actual         <= M_INT;
                forma_actual        <= 0;
                attack_actual       <= 0;
                decay_actual        <= 1;
                sustain_actual      <= 2;
                release_actual      <= 1;
                volumen_actual      <= 3;
                tempo_actual        <= 2;
                efecto_actual       <= 0;
                metronomo_encendido <= '0';
                octava_actual       <= 4;
                parametro_actual    <= P_FORMA;
            else
                -- 1) MODO recorre los cuatro modos; el contador de 2 bits
                --    regresa solo de configuracion a interpretacion
                if tecla_modo = '1' then
                    modo_actual <= std_logic_vector(unsigned(modo_actual) + 1);
                end if;

                -- 2) Teclado 1. En configuracion, C y D eligen el
                --    parametro y A y B cambian su valor; en los otros
                --    modos son octava, forma y efecto directos
                if modo_actual = M_CONF then
                    pide_menos := func(0) = '1';
                    pide_mas   := func(1) = '1';
                    if func(2) = '1' then
                        parametro_actual <= (parametro_actual + N_PARAM - 1) mod N_PARAM;
                    elsif func(3) = '1' then
                        parametro_actual <= (parametro_actual + 1) mod N_PARAM;
                    elsif pide_menos or pide_mas then
                        case parametro_actual is
                            when P_FORMA =>
                                if pide_mas then
                                    forma_actual <= subir(forma_actual, 3);
                                else
                                    forma_actual <= bajar(forma_actual, 0);
                                end if;
                            when P_ATTACK =>
                                if pide_mas then
                                    attack_actual <= subir(attack_actual, 3);
                                else
                                    attack_actual <= bajar(attack_actual, 0);
                                end if;
                            when P_DECAY =>
                                if pide_mas then
                                    decay_actual <= subir(decay_actual, 3);
                                else
                                    decay_actual <= bajar(decay_actual, 0);
                                end if;
                            when P_SUSTAIN =>
                                if pide_mas then
                                    sustain_actual <= subir(sustain_actual, 3);
                                else
                                    sustain_actual <= bajar(sustain_actual, 0);
                                end if;
                            when P_RELEASE =>
                                if pide_mas then
                                    release_actual <= subir(release_actual, 3);
                                else
                                    release_actual <= bajar(release_actual, 0);
                                end if;
                            when P_VOLUMEN =>
                                if pide_mas then
                                    volumen_actual <= subir(volumen_actual, VOL_MAX);
                                else
                                    volumen_actual <= bajar(volumen_actual, 0);
                                end if;
                            when others =>
                                if pide_mas then
                                    tempo_actual <= subir(tempo_actual, 3);
                                else
                                    tempo_actual <= bajar(tempo_actual, 0);
                                end if;
                        end case;
                    end if;
                else
                    if func(0) = '1' then octava_actual <= bajar(octava_actual, OCT_MIN); end if;
                    if func(1) = '1' then octava_actual <= subir(octava_actual, OCT_MAX); end if;
                    if func(2) = '1' then forma_actual <= (forma_actual + 1) mod 4; end if;
                    if func(3) = '1' then efecto_actual <= (efecto_actual + 1) mod 4; end if;
                end if;

                -- 3) VOLUMEN y METRONOMO funcionan en cualquier modo
                if tecla_volumen = '1' then
                    volumen_actual <= (volumen_actual + 1) mod (VOL_MAX + 1);
                end if;
                if tecla_metronomo = '1' then
                    metronomo_encendido <= not metronomo_encendido;
                end if;

                -- 4) Ordenes al secuenciador. En espera, ACCION inicia
                --    la grabacion o la reproduccion segun el modo. Si ya
                --    esta grabando o reproduciendo, ACCION la termina, y
                --    tambien salir del modo que le corresponde
                if estado_sec = S_ESPERA then
                    if tecla_accion = '1' and modo_actual = M_GRA then
                        orden_grabar <= '1';
                    elsif tecla_accion = '1' and modo_actual = M_REP then
                        orden_reproducir <= '1';
                    end if;
                elsif tecla_accion = '1'
                      or (estado_sec = S_GRABANDO and modo_actual /= M_GRA)
                      or (estado_sec = S_REPRODUCE and modo_actual /= M_REP) then
                    orden_parar <= '1';
                end if;
            end if;
        end if;
    end process;

    modo        <= modo_actual;
    forma       <= std_logic_vector(to_unsigned(forma_actual, 2));
    atk         <= std_logic_vector(to_unsigned(attack_actual, 2));
    dec         <= std_logic_vector(to_unsigned(decay_actual, 2));
    sus         <= std_logic_vector(to_unsigned(sustain_actual, 2));
    rel         <= std_logic_vector(to_unsigned(release_actual, 2));
    volumen     <= std_logic_vector(to_unsigned(volumen_actual, 3));
    tempo       <= std_logic_vector(to_unsigned(tempo_actual, 2));
    efecto      <= std_logic_vector(to_unsigned(efecto_actual, 2));
    metro_on    <= metronomo_encendido;
    metro_suena <= metronomo_encendido when estado_sec /= S_REPRODUCE else '0';
    octava      <= std_logic_vector(to_unsigned(octava_actual, 3));
    parametro   <= std_logic_vector(to_unsigned(parametro_actual, 3));

    cmd_grabar     <= orden_grabar;
    cmd_reproducir <= orden_reproducir;
    cmd_parar      <= orden_parar;

end architecture rtl;
