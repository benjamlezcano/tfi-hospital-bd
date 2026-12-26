-- =====================================================================
-- TFI Bases de Datos I - Etapa 5: Concurrencia y transacciones
-- Opcion elegida: procedimiento almacenado con transaccion + retry ante deadlock
-- Requiere Etapas 1 a 3 ejecutadas. Para las pruebas se usan DOS pestanas de
-- consulta (conexiones) en MySQL Workbench: "Sesion A" y "Sesion B".
-- =====================================================================
USE hospital_db;

-- ---------------------------------------------------------------------
-- 0) TABLA DE LOG DE ERRORES (la usa el procedimiento)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS log_errores (
    id            INT UNSIGNED NOT NULL AUTO_INCREMENT,
    fecha         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    procedimiento VARCHAR(60)  NOT NULL,
    intento       TINYINT      NOT NULL,
    errno         INT          NULL,
    sqlstate_cod  CHAR(5)      NULL,
    mensaje       VARCHAR(255) NULL,
    CONSTRAINT pk_log_errores PRIMARY KEY (id)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 1) PROCEDIMIENTO TRANSACCIONAL CON RETRY ANTE DEADLOCK
--    Operacion critica: intercambiar las salas de dos citas.
--    START TRANSACTION / COMMIT / ROLLBACK + logging + hasta 2 reintentos
--    (3 intentos en total) con backoff breve cuando ocurre el error 1213.
--    p_demora (segundos) solo sirve para ampliar la ventana del deadlock en la demo.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_intercambiar_salas;
DELIMITER $$
CREATE PROCEDURE sp_intercambiar_salas (IN p_cita_a INT UNSIGNED, IN p_cita_b INT UNSIGNED, IN p_demora DECIMAL(4,2))
BEGIN
    DECLARE v_intento INT DEFAULT 0;
    DECLARE v_ok      BOOLEAN DEFAULT FALSE;
    DECLARE v_sala_a  INT UNSIGNED;
    DECLARE v_sala_b  INT UNSIGNED;

    reintentos: WHILE v_intento < 3 AND NOT v_ok DO
        SET v_intento = v_intento + 1;

        BEGIN
            DECLARE v_errno INT;
            DECLARE v_state CHAR(5);
            DECLARE v_msg   TEXT;

            -- Deadlock (1213 / SQLSTATE 40001): deshacer, registrar, esperar y reintentar
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
                ROLLBACK;
                INSERT INTO log_errores (procedimiento, intento, errno, sqlstate_cod, mensaje)
                VALUES ('sp_intercambiar_salas', v_intento, v_errno, v_state, LEFT(v_msg, 255));
                DO SLEEP(0.2 * v_intento);                      -- backoff breve
            END;

            -- Cualquier otro error: deshacer, registrar y propagar
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
                ROLLBACK;
                INSERT INTO log_errores (procedimiento, intento, errno, sqlstate_cod, mensaje)
                VALUES ('sp_intercambiar_salas', v_intento, v_errno, v_state, LEFT(v_msg, 255));
                RESIGNAL;
            END;

            START TRANSACTION;
            SELECT sala_id INTO v_sala_a FROM cita WHERE id = p_cita_a FOR UPDATE;
            DO SLEEP(p_demora);
            SELECT sala_id INTO v_sala_b FROM cita WHERE id = p_cita_b FOR UPDATE;

            UPDATE cita SET sala_id = v_sala_b WHERE id = p_cita_a;
            UPDATE cita SET sala_id = v_sala_a WHERE id = p_cita_b;
            COMMIT;
            SET v_ok = TRUE;
        END;
    END WHILE reintentos;

    IF NOT v_ok THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Deadlock persistente: se agotaron los reintentos';
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- 2) SIMULACION DE DEADLOCK (manual, dos sesiones)
--    Ejecutar en el orden indicado (paso 1, 2, 3, 4). Citas 1 y 2001.
-- ---------------------------------------------------------------------
-- Paso 1 - SESION A:
--   START TRANSACTION;
--   UPDATE cita SET motivo = 'Sesion A paso 1' WHERE id = 1;
-- Paso 2 - SESION B:
--   START TRANSACTION;
--   UPDATE cita SET motivo = 'Sesion B paso 1' WHERE id = 2001;
-- Paso 3 - SESION A (queda esperando el bloqueo de la fila 2001):
--   UPDATE cita SET motivo = 'Sesion A paso 2' WHERE id = 2001;
-- Paso 4 - SESION B (cierra el ciclo; InnoDB detecta el deadlock y elige una victima):
--   UPDATE cita SET motivo = 'Sesion B paso 2' WHERE id = 1;
--   ==> ERROR 1213 (40001): Deadlock found when trying to get lock; try restarting transaction
-- Luego, en ambas sesiones: ROLLBACK;
-- Diagnostico:
--   SHOW ENGINE INNODB STATUS;   -- seccion "LATEST DETECTED DEADLOCK"

-- ---------------------------------------------------------------------
-- 3) DEADLOCK + RETRY AUTOMATICO CON EL PROCEDIMIENTO
--    Lanzar casi al mismo tiempo (dentro de los 2 segundos) cada llamada en su sesion.
--    Ordenes opuestos => deadlock; la victima se reintenta y termina bien.
-- ---------------------------------------------------------------------
-- SESION A:  CALL sp_intercambiar_salas(1, 2001, 2);
-- SESION B:  CALL sp_intercambiar_salas(2001, 1, 2);
-- Verificar:
--   SELECT * FROM log_errores;                         -- 1 fila con errno 1213
--   SELECT id, sala_id FROM cita WHERE id IN (1, 2001);

-- ---------------------------------------------------------------------
-- 4) NIVELES DE AISLAMIENTO: REPEATABLE READ vs READ COMMITTED
--    Diferencia observable: lectura repetida dentro de una misma transaccion.
-- ---------------------------------------------------------------------
-- 4.a) REPEATABLE READ (por defecto en MySQL)
-- SESION A:  SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
--            START TRANSACTION;
--            SELECT motivo FROM cita WHERE id = 5;          -- lectura 1
-- SESION B:  UPDATE cita SET motivo = 'Modificado por B' WHERE id = 5;   (autocommit)
-- SESION A:  SELECT motivo FROM cita WHERE id = 5;          -- lectura 2: MISMO valor que la lectura 1
--            COMMIT;
--            SELECT motivo FROM cita WHERE id = 5;          -- ahora si ve 'Modificado por B'
--
-- 4.b) READ COMMITTED
-- SESION A:  SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
--            START TRANSACTION;
--            SELECT motivo FROM cita WHERE id = 6;          -- lectura 1
-- SESION B:  UPDATE cita SET motivo = 'Modificado por B' WHERE id = 6;   (autocommit)
-- SESION A:  SELECT motivo FROM cita WHERE id = 6;          -- lectura 2: ve 'Modificado por B' (lectura no repetible)
--            COMMIT;

-- ---------------------------------------------------------------------
-- 5) IMPACTO DE LOS INDICES EN LA CONTENCION
--    Un UPDATE con filtro SIN indice recorre (y bloquea) toda la tabla;
--    CON indice solo bloquea las filas que coinciden.
-- ---------------------------------------------------------------------
-- Preparacion (SESION B y A): SET SESSION innodb_lock_wait_timeout = 5;
--
-- 5.a) SIN INDICE
--   DROP INDEX idx_paciente_ape_nom ON paciente;           -- (si existe, de la Etapa 3)
--   SESION A: START TRANSACTION;
--             UPDATE paciente SET telefono = '3830000000' WHERE apellido = 'Molina' AND nombre = 'Hugo';
--   SESION B: UPDATE paciente SET telefono = '3831111111' WHERE id = 10;   -- fila NO relacionada
--             ==> queda esperando y falla: ERROR 1205 (HY000): Lock wait timeout exceeded
--   SESION A: ROLLBACK;
--
-- 5.b) CON INDICE
--   CREATE INDEX idx_paciente_ape_nom ON paciente (apellido, nombre);
--   SESION A: START TRANSACTION;
--             UPDATE paciente SET telefono = '3830000000' WHERE apellido = 'Molina' AND nombre = 'Hugo';
--   SESION B: UPDATE paciente SET telefono = '3831111111' WHERE id = 10;   -- se ejecuta al instante
--   SESION A: ROLLBACK;

-- ---------------------------------------------------------------------
-- 6) (OPCIONAL) CARGA CONCURRENTE CON mysqlslap  (desde la terminal)
-- ---------------------------------------------------------------------
-- mysqlslap -u root -p --concurrency=10 --iterations=3 --create-schema=hospital_db ^
--   --query="SELECT COUNT(*) FROM cita WHERE paciente_id = 777" --number-of-queries=1000
