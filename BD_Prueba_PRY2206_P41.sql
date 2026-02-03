SHOW USER;

SELECT table_name
FROM user_tables
ORDER BY table_name;

DESC CLIENTE;
DESC TIPO_CLIENTE;
DESC TARJETA_CLIENTE;
DESC TRANSACCION_TARJETA_CLIENTE;
DESC TIPO_TRANSACCION_TARJETA;
DESC DETALLE_PUNTOS_TARJETA_CATB;
DESC RESUMEN_PUNTOS_TARJETA_CATB;

ALTER SESSION DISABLE PARALLEL DML;
COMMIT;

DECLARE
    --AÑO A PROCESAR (AÑO ANTERIOR)
    v_anno NUMBER := EXTRACT(YEAR FROM SYSDATE) - 1;

    v_tramo1_min NUMBER := 500000;
    v_tramo1_max NUMBER := 700000;
    v_tramo2_min NUMBER := 700001;
    v_tramo2_max NUMBER := 900000;
    v_tramo3_min NUMBER := 900001;

    --VARRAY DE PUNTOS
    TYPE t_puntos IS VARRAY(4) OF NUMBER;
    v_puntos t_puntos := t_puntos(250, 300, 550, 700);

    --REGISTRO PL/SQL
    TYPE r_transaccion IS RECORD (
        numrun        NUMBER(10),
        dvrun         VARCHAR2(1),
        nro_tarjeta   NUMBER(30),
        nro_transac   NUMBER(10),
        fecha_transac DATE,
        tipo_transac  VARCHAR2(40),
        monto         NUMBER(10),
        tipo_cliente  VARCHAR2(30)
    );

    v_reg r_transaccion;
    
    -- CURSOR VARIABLE (DETALLE)
    TYPE ref_cursor IS REF CURSOR;
    c_detalle ref_cursor;


    -- CURSOR EXPLICITO CON PARAMETRO (RESUMEN)
    CURSOR c_resumen (p_mes NUMBER) IS
        SELECT
            NVL(SUM(CASE WHEN tipo_transaccion LIKE '%Compra%' THEN monto_transaccion END),0),
            NVL(SUM(CASE WHEN tipo_transaccion LIKE '%Compra%' THEN puntos_allthebest END),0),
            NVL(SUM(CASE WHEN tipo_transaccion LIKE '%Avance%' 
                          AND tipo_transaccion NOT LIKE '%Súper%' THEN monto_transaccion END),0),
            NVL(SUM(CASE WHEN tipo_transaccion LIKE '%Avance%' 
                          AND tipo_transaccion NOT LIKE '%Súper%' THEN puntos_allthebest END),0),
            NVL(SUM(CASE WHEN tipo_transaccion LIKE '%Súper%' THEN monto_transaccion END),0),
            NVL(SUM(CASE WHEN tipo_transaccion LIKE '%Súper%' THEN puntos_allthebest END),0)
        FROM detalle_puntos_tarjeta_catb
        WHERE EXTRACT(YEAR FROM fecha_transaccion) = v_anno
          AND EXTRACT(MONTH FROM fecha_transaccion) = p_mes;

    -- VARIABLES
    v_monto_anual   NUMBER;
    v_puntos_base  NUMBER;
    v_puntos_extra NUMBER;
    v_puntos_total NUMBER;
    v_monto_compra   NUMBER;
    v_puntos_compra  NUMBER;
    v_monto_avance   NUMBER;
    v_puntos_avance  NUMBER;
    v_monto_savance  NUMBER;
    v_puntos_savance NUMBER;

BEGIN

    -- LIMPIEZA DE TABLAS
    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_puntos_tarjeta_catb';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_puntos_tarjeta_catb';

    -- CURSOR DETALLE
    OPEN c_detalle FOR
        SELECT
            c.numrun,
            c.dvrun,
            tc.nro_tarjeta,
            t.nro_transaccion,
            t.fecha_transaccion,
            tt.nombre_tptran_tarjeta,
            t.monto_transaccion,
            tp.nombre_tipo_cliente
        FROM cliente c
        JOIN tipo_cliente tp ON c.cod_tipo_cliente = tp.cod_tipo_cliente
        JOIN tarjeta_cliente tc ON c.numrun = tc.numrun
        JOIN transaccion_tarjeta_cliente t ON tc.nro_tarjeta = t.nro_tarjeta
        JOIN tipo_transaccion_tarjeta tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno
        ORDER BY t.fecha_transaccion, c.numrun, t.nro_transaccion;
        
    -- PROCESO DETALLE
    LOOP
        FETCH c_detalle INTO v_reg;
        EXIT WHEN c_detalle%NOTFOUND;
        --
        SELECT SUM(t.monto_transaccion)
        INTO v_monto_anual
        FROM transaccion_tarjeta_cliente t
        JOIN tarjeta_cliente tc ON t.nro_tarjeta = tc.nro_tarjeta
        WHERE tc.numrun = v_reg.numrun
          AND EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno;
          --
        v_puntos_base := TRUNC(v_reg.monto / 100000) * v_puntos(1);
        v_puntos_extra := 0;

        IF v_reg.tipo_cliente IN ('DUEÑA DE CASA','PENSIONADO') THEN
            IF v_monto_anual BETWEEN v_tramo1_min AND v_tramo1_max THEN
                v_puntos_extra := TRUNC(v_reg.monto / 100000) * v_puntos(2);
            ELSIF v_monto_anual BETWEEN v_tramo2_min AND v_tramo2_max THEN
                v_puntos_extra := TRUNC(v_reg.monto / 100000) * v_puntos(3);
            ELSIF v_monto_anual >= v_tramo3_min THEN
                v_puntos_extra := TRUNC(v_reg.monto / 100000) * v_puntos(4);
            END IF;
        END IF;

        v_puntos_total := v_puntos_base + v_puntos_extra;

        INSERT INTO detalle_puntos_tarjeta_catb
        VALUES (
            v_reg.numrun,
            v_reg.dvrun,
            v_reg.nro_tarjeta,
            v_reg.nro_transac,
            v_reg.fecha_transac,
            v_reg.tipo_transac,
            v_reg.monto,
            v_puntos_total
        );
    END LOOP;

    CLOSE c_detalle;


    -- RESUMEN MENSUAL
    FOR m IN 1..12 LOOP
        OPEN c_resumen(m);
        FETCH c_resumen INTO
            v_monto_compra, v_puntos_compra,
            v_monto_avance, v_puntos_avance,
            v_monto_savance, v_puntos_savance;
        CLOSE c_resumen;

        INSERT INTO resumen_puntos_tarjeta_catb
        VALUES (
            LPAD(m,2,'0') || v_anno,
            v_monto_compra, v_puntos_compra,
            v_monto_avance, v_puntos_avance,
            v_monto_savance, v_puntos_savance
        );
    END LOOP;

    COMMIT;
END;
/


DECLARE
    -- AÑO A PROCESAR (AÑO ANTERIOR)
    v_anno NUMBER := EXTRACT(YEAR FROM SYSDATE) - 1;

    -- CURSOR DETALLE (EXPLICITO)
    CURSOR c_detalle IS
        SELECT
            c.numrun,
            c.dvrun,
            tc.nro_tarjeta,
            t.nro_transaccion,
            t.fecha_transaccion,
            tt.nombre_tptran_tarjeta AS tipo_transaccion,
            t.monto_total_transaccion
        FROM cliente c
        JOIN tarjeta_cliente tc ON c.numrun = tc.numrun
        JOIN transaccion_tarjeta_cliente t ON tc.nro_tarjeta = t.nro_tarjeta
        JOIN tipo_transaccion_tarjeta tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno
          AND tt.nombre_tptran_tarjeta IN ('Avance','Súper Avance')
        ORDER BY t.fecha_transaccion, c.numrun;


    -- CURSOR RESUMEN CON PARÁMETRO (EXPLICITO)
    CURSOR c_resumen (p_mes NUMBER) IS
        SELECT
            tipo_transaccion,
            SUM(monto_transaccion) AS total_monto,
            SUM(aporte_sbif)       AS total_aporte
        FROM detalle_aporte_sbif
        WHERE EXTRACT(MONTH FROM fecha_transaccion) = p_mes
        GROUP BY tipo_transaccion
        ORDER BY tipo_transaccion;

    -- VARIABLES
    v_porcentaje NUMBER;
    v_aporte     NUMBER;

BEGIN

    -- LIMPIEZA DE TABLAS
    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_aporte_sbif';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_aporte_sbif';

 
    -- PROCESO DETALLE
    FOR r IN c_detalle LOOP

        -- Obtención porcentaje SBIF segun tramo
        SELECT porc_aporte_sbif
        INTO v_porcentaje
        FROM tramo_aporte_sbif
        WHERE r.monto_total_transaccion
              BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;

        -- Calculo del aporte SBIF (PL/SQL)
        v_aporte := TRUNC(r.monto_total_transaccion * v_porcentaje / 100);

        -- Insercion detalle
        INSERT INTO detalle_aporte_sbif
        VALUES (
            r.numrun,
            r.dvrun,
            r.nro_tarjeta,
            r.nro_transaccion,
            r.fecha_transaccion,
            r.tipo_transaccion,
            r.monto_total_transaccion,
            v_aporte
        );
    END LOOP;

    -- PROCESO RESUMEN MENSUAL
    FOR m IN 1..12 LOOP
        FOR r2 IN c_resumen(m) LOOP
            INSERT INTO resumen_aporte_sbif
            VALUES (
                LPAD(m,2,'0') || v_anno,
                r2.tipo_transaccion,
                r2.total_monto,
                r2.total_aporte
            );
        END LOOP;
    END LOOP;

    COMMIT;
END;
/