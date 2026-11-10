-- ============================================================
-- tb_sinte_top.vhd
-- Prueba del sintetizador completo con el reloj de 50 MHz de la
-- tarjeta (el modelo del PLL lo baja a 25 MHz) y dos modelos de
-- teclado en los pines. El audio se reconstruye de AUDIO_PWM
-- contando los ciclos de 50 MHz en alto de cada ventana de 1024
-- (una muestra): 2 periodos de PWM de 512 dan 4 * (muestra + 128);
-- se le resta 512. La frecuencia se mide con el tiempo entre
-- cruces por cero. Los modos se cambian con la tecla MODO (A del
-- teclado 2); ACCION es la B y METRONOMO la C del teclado 2.
-- Revisa:
--   1) arranque: LEDs apagados y silencio
--   2) tecla A del teclado 1: 440 Hz
--   3) acorde de 3 teclas en los dos teclados: el pico del audio
--      crece (suenan 3 voces)
--   4) al soltar, el audio queda en silencio despues del release
--   5) octava + (tecla B del teclado 1): A5 = 880 Hz en el teclado
--      1 y A6 = 1760 Hz en el teclado 2; octava - la regresa
--   6) configuracion (3 veces MODO): forma triangular y release de
--      20 ms desde el teclado 1; los LEDs parpadean con el numero
--      del parametro (5 = release); de regreso en interpretacion A4
--      sigue en 440 Hz, la onda ya no es cuadrada y calla a los
--      50 ms de soltar
--   7) grabacion (ACCION inicia y finaliza; D4 parpadea en espera y
--      queda fijo mientras graba) de una melodia corta y su
--      reproduccion (D5 fijo): la primera nota suena a su
--      frecuencia, la segunda entra 100 ms despues (+-5 ms, por el
--      barrido de 4 ms del teclado) y al terminar D5 vuelve a
--      parpadear
--   8) metronomo con su tecla: destello en D2 y clic en el audio
--      sin notas; al apagarlo D2 ya no destella
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_sinte_top is
end entity tb_sinte_top;

architecture sim of tb_sinte_top is
    constant T_CLK : time := 20 ns;    -- 50 MHz de la tarjeta
    constant FS    : real := 48828.125;

    signal clk       : std_logic := '0';
    signal BTN_RESET : std_logic := '1';
    signal LED       : std_logic_vector(2 downto 0);            -- D2, D4, D5 ('0' = encendido)
    signal TEC1_FIL  : std_logic_vector(3 downto 0);
    signal TEC1_COL  : std_logic_vector(3 downto 0);
    signal TEC2_FIL  : std_logic_vector(3 downto 0);
    signal TEC2_COL  : std_logic_vector(3 downto 0);
    signal AUDIO_PWM : std_logic;

    signal presion1 : std_logic_vector(15 downto 0) := (others => '0');
    signal presion2 : std_logic_vector(15 downto 0) := (others => '0');

    signal audio     : integer := 0;     -- muestra reconstruida (4x)
    signal n_muestra : natural := 0;
    signal fin       : boolean := false;

    -- teclas (4*fila + columna)
    constant TECLA_1   : natural := 0;    -- C
    constant TECLA_3   : natural := 2;    -- D
    constant TECLA_5   : natural := 5;    -- E
    constant TECLA_A   : natural := 3;
    constant TECLA_B   : natural := 7;
    constant TECLA_C   : natural := 11;
    constant TECLA_D   : natural := 15;
    constant TECLA_AST : natural := 12;   -- * = A

begin

    clk <= not clk after T_CLK / 2 when not fin;

    dut : entity work.sinte_top
        port map (
            CLOCK_50  => clk,
            BTN_RESET => BTN_RESET,
            TEC1_COL  => TEC1_COL,
            TEC2_COL  => TEC2_COL,
            LED       => LED,
            TEC1_FIL  => TEC1_FIL,
            TEC2_FIL  => TEC2_FIL,
            AUDIO_PWM => AUDIO_PWM
        );

    teclado1 : entity work.modelo_teclado
        port map (filas => TEC1_FIL, cols => TEC1_COL, presion => presion1);

    teclado2 : entity work.modelo_teclado
        port map (filas => TEC2_FIL, cols => TEC2_COL, presion => presion2);

    -- audio reconstruido del PWM
    reconstruye : process (clk)
        variable ciclos_alto, k : natural := 0;
    begin
        if rising_edge(clk) then
            if AUDIO_PWM = '1' then
                ciclos_alto := ciclos_alto + 1;
            end if;
            k := k + 1;
            if k = 1024 then
                audio     <= ciclos_alto - 512;
                n_muestra <= n_muestra + 1;
                k           := 0;
                ciclos_alto := 0;
            end if;
        end if;
    end process;

    estimulo : process
        procedure espera_ms (n : natural) is
        begin
            wait for n * 1 ms;
        end procedure;

        -- frecuencia de p periodos (cruces por cero hacia arriba)
        procedure mide (p : natural; f : out real) is
            variable valor_previo, valor                        : integer;
            variable c                                          : natural := 0;
            variable muestra_primer_cruce, muestra_ultimo_cruce : natural := 0;
            variable esperas                                    : natural := 0;
        begin
            valor_previo := audio;
            loop
                wait on n_muestra;
                valor := audio;
                esperas := esperas + 1;
                if valor_previo < 0 and valor >= 0 then
                    if c = 0 then
                        muestra_primer_cruce := n_muestra;
                    end if;
                    c := c + 1;
                    if c = p + 1 then
                        muestra_ultimo_cruce := n_muestra;
                        exit;
                    end if;
                end if;
                valor_previo := valor;
                exit when esperas > 20000;
            end loop;
            if muestra_ultimo_cruce > muestra_primer_cruce then
                f := FS * real(p) / real(muestra_ultimo_cruce - muestra_primer_cruce);
            else
                f := 0.0;
            end if;
        end procedure;

        procedure revisa_f (f, esperada : real; msg : string) is
        begin
            assert abs (f - esperada) / esperada < 0.005
                report "tb_sinte_top: " & msg & ": " & integer'image(integer(f)) & " Hz, se esperaban "
                       & integer'image(integer(esperada)) severity error;
        end procedure;

        -- pico de |audio| en n muestras y fraccion (en %) de muestras
        -- con |audio| menor que la mitad del pico (casi 0 en una
        -- cuadrada, cerca de 50 en una triangular)
        procedure forma_audio (n : natural; pico : out natural; medios : out natural) is
            type t_m is array (1 to 4000) of integer;
            variable muestras : t_m;
            variable p, c     : natural := 0;
        begin
            for i in 1 to n loop
                wait on n_muestra;
                muestras(i) := audio;
                if abs (audio) > p then
                    p := abs (audio);
                end if;
            end loop;
            for i in 1 to n loop
                if 2 * abs (muestras(i)) < p then
                    c := c + 1;
                end if;
            end loop;
            pico   := p;
            medios := (100 * c) / n;
        end procedure;

        -- pulsa una tecla 30 ms y la suelta 30 ms (el antirrebote pide 20)
        procedure pulsa (signal p : out std_logic_vector(15 downto 0); k : natural) is
        begin
            p <= (others => '0');
            p(k) <= '1';
            espera_ms(30);
            p <= (others => '0');
            espera_ms(30);
        end procedure;

        -- teclas del teclado 2: A MODO, B ACCION, C METRONOMO
        procedure modo_sig is
        begin
            pulsa(presion2, TECLA_A);
        end procedure;

        procedure silencio (n : natural; msg : string) is
        begin
            for i in 1 to n loop
                wait on n_muestra;
                assert audio = 0
                    report "tb_sinte_top: " & msg & ": deberia haber silencio" severity error;
            end loop;
        end procedure;

        variable f                                      : real;
        variable tiempo_inicio, tiempo_fin              : time;
        variable se_vio_clic, se_vio                    : boolean;
        variable ceros                                  : natural;
        variable pico1, pico3, medios, pico_t, medios_t : natural;
    begin
        -- 1) arranque
        espera_ms(5);
        assert LED = "111" report "tb_sinte_top: LEDs encendidos al arrancar" severity error;
        silencio(50, "arranque");

        -- 2) A4 en el teclado 1
        report "tb_sinte_top: paso 2 A4";
        presion1(TECLA_AST) <= '1';
        espera_ms(30);
        mide(12, f);
        revisa_f(f, 440.0, "A4");
        forma_audio(400, pico1, medios);
        assert medios < 10
            report "tb_sinte_top: la forma inicial debe ser cuadrada (" & integer'image(medios) & " %)"
            severity error;

        -- 3) acorde: A4 + D4 (teclado 1) + E5 (teclado 2)
        report "tb_sinte_top: paso 3 acorde";
        presion1(TECLA_3) <= '1';
        presion2(TECLA_5) <= '1';
        espera_ms(30);
        forma_audio(2000, pico3, medios);
        assert 2 * pico3 > 3 * pico1
            report "tb_sinte_top: el acorde debe sonar con 3 voces (pico " & integer'image(pico3)
                   & " contra " & integer'image(pico1) & ")" severity error;

        -- 4) soltar todo: release de 150 ms
        report "tb_sinte_top: paso 4 soltar";
        presion1 <= (others => '0');
        presion2 <= (others => '0');
        espera_ms(190);
        silencio(100, "tras soltar");

        -- 5) octava +: A5 en el teclado 1 y A6 en el teclado 2
        report "tb_sinte_top: paso 5 octavas";
        pulsa(presion1, TECLA_B);
        presion1(TECLA_AST) <= '1';
        espera_ms(30);
        mide(12, f);
        revisa_f(f, 880.0, "A5");
        presion1 <= (others => '0');
        espera_ms(190);
        presion2(TECLA_AST) <= '1';
        espera_ms(30);
        mide(24, f);
        revisa_f(f, 1760.0, "A6 en el teclado 2");
        presion2 <= (others => '0');
        espera_ms(190);
        pulsa(presion1, TECLA_A);
        presion1(TECLA_AST) <= '1';
        espera_ms(30);
        mide(12, f);
        revisa_f(f, 440.0, "A4 al regresar la octava");
        presion1 <= (others => '0');
        espera_ms(190);

        -- 6) configuracion: forma triangular y release de 20 ms
        report "tb_sinte_top: paso 6 configuracion";
        modo_sig;                          -- grabacion
        modo_sig;                          -- reproduccion
        modo_sig;                          -- configuracion
        pulsa(presion1, TECLA_B);                 -- forma: valor + = triangular
        for i in 1 to 4 loop
            pulsa(presion1, TECLA_D);             -- parametro siguiente hasta release
        end loop;
        pulsa(presion1, TECLA_A);                 -- release: valor - = 20 ms
        -- parametro 5 (release) en binario: D5 y D2 parpadeando
        se_vio := false;
        for i in 1 to 300 loop
            espera_ms(1);
            if LED = "010" then se_vio := true; end if;
            assert LED = "010" or LED = "111"
                report "tb_sinte_top: en configuracion los LEDs deben mostrar 5 (release)" severity error;
        end loop;
        assert se_vio report "tb_sinte_top: en configuracion no parpadeo el numero del parametro" severity error;
        modo_sig;                          -- interpretacion
        presion1(TECLA_AST) <= '1';
        espera_ms(30);
        mide(12, f);
        revisa_f(f, 440.0, "A4 triangular");
        forma_audio(400, pico_t, medios_t);
        assert medios_t > 30
            report "tb_sinte_top: la forma debe ser triangular (" & integer'image(medios_t) & " %)"
            severity error;
        presion1 <= (others => '0');
        espera_ms(50);
        silencio(50, "con release de 20 ms");

        -- 7) grabacion: C4 60 ms, silencio 40 ms, E4 50 ms
        report "tb_sinte_top: paso 7 grabacion";
        modo_sig;                          -- grabacion
        pulsa(presion2, TECLA_B);                 -- ACCION: inicia
        -- D4 fijo mientras graba
        presion1(TECLA_1) <= '1';
        for i in 1 to 6 loop
            espera_ms(10);
            assert LED(1) = '0' report "tb_sinte_top: D4 debe quedar fijo mientras graba" severity error;
        end loop;
        presion1 <= (others => '0');
        espera_ms(40);
        presion1(TECLA_5) <= '1';
        espera_ms(50);
        presion1 <= (others => '0');
        espera_ms(30);
        assert LED(1) = '0' report "tb_sinte_top: D4 debe seguir fijo hasta finalizar" severity error;
        pulsa(presion2, TECLA_B);                 -- ACCION: finaliza
        -- en espera D4 vuelve a parpadear: se apaga dentro de un segundo
        wait until LED(1) = '1' for 1100 ms;
        assert LED(1) = '1' report "tb_sinte_top: ACCION debe finalizar la grabacion" severity error;

        -- reproduccion
        report "tb_sinte_top: paso 7 reproduccion";
        modo_sig;                          -- reproduccion
        presion2(TECLA_B) <= '1';                 -- ACCION: inicia
        wait until audio /= 0 for 100 ms;
        tiempo_inicio := now;
        assert LED(2) = '0' report "tb_sinte_top: D5 debe estar fijo al reproducir" severity error;
        mide(8, f);
        revisa_f(f, 261.63, "C4 reproducido");
        presion2 <= (others => '0');
        -- fin de C4 (release de 20 ms): 50 muestras seguidas en 0 (1 ms;
        -- un solo 0 puede ser un cruce de la onda); luego entra E4
        ceros := 0;
        for i in 1 to 10000 loop
            wait on n_muestra;
            if audio = 0 then ceros := ceros + 1; else ceros := 0; end if;
            exit when ceros = 50;
        end loop;
        assert ceros = 50 report "tb_sinte_top: no hubo silencio entre C4 y E4" severity error;
        for i in 1 to 10000 loop
            wait on n_muestra;
            exit when audio /= 0;
        end loop;
        tiempo_fin := now;
        assert abs ((tiempo_fin - tiempo_inicio) - 100 ms) <= 5 ms
            report "tb_sinte_top: E4 debe entrar 100 ms despues de C4 ("
                   & time'image(tiempo_fin - tiempo_inicio) & ")" severity error;
        assert LED(2) = '0' report "tb_sinte_top: D5 debe seguir fijo" severity error;
        mide(8, f);
        revisa_f(f, 329.63, "E4 reproducido");
        -- al terminar D5 vuelve a parpadear
        wait until LED(2) = '1' for 1200 ms;
        assert LED(2) = '1' report "tb_sinte_top: la reproduccion debe terminar sola" severity error;
        silencio(50, "al terminar la reproduccion");

        -- 8) metronomo
        report "tb_sinte_top: paso 8 metronomo";
        modo_sig;                          -- configuracion
        modo_sig;                          -- interpretacion
        presion2(TECLA_C) <= '1';                 -- METRONOMO
        wait until LED(0) = '0' for 40 ms;
        assert LED(0) = '0'
            report "tb_sinte_top: el metronomo debe encender y marcar el primer tiempo (D2)" severity error;
        se_vio_clic := false;
        for i in 1 to 200 loop
            wait on n_muestra;
            if audio /= 0 then
                se_vio_clic := true;
            end if;
        end loop;
        assert se_vio_clic report "tb_sinte_top: el metronomo no sono" severity error;
        presion2 <= (others => '0');
        espera_ms(30);
        pulsa(presion2, TECLA_C);
        wait until LED(0) = '0' for 600 ms;
        assert LED(0) = '1' report "tb_sinte_top: con el metronomo apagado D2 no debe destellar"
            severity error;

        report "tb_sinte_top: OK";
        fin <= true;
        wait;
    end process;

end architecture sim;
