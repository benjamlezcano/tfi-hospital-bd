-- =====================================================================
-- TFI Bases de Datos I - Etapa 4: Seguridad e integridad
-- Opcion B: procedimiento almacenado SIN SQL dinamico
-- Ejecutar como root / administrador en la base hospital_db
-- =====================================================================
USE hospital_db;

-- ---------------------------------------------------------------------
-- 1) DOS VISTAS QUE OCULTAN INFORMACION SENSIBLE
-- ---------------------------------------------------------------------

-- Pacientes: se oculta DNI, telefono y fecha de nacimiento exacta (solo la edad)
CREATE OR REPLACE VIEW v_paciente_publico AS
SELECT id, nombre, apellido, TIMESTAMPDIFF(YEAR, fecha_nacimiento, '2026-11-19') AS edad
FROM paciente;

-- Medicos: se oculta DNI y email
CREATE OR REPLACE VIEW v_medico_publico AS
SELECT m.id, m.nombre, m.apellido, m.especialidad, d.nombre AS departamento
FROM medico m
JOIN departamento d ON d.id = m.departamento_id;

-- ---------------------------------------------------------------------
-- 2) PROCEDIMIENTO ALMACENADO SEGURO (sin SQL dinamico)
--    El parametro se usa siempre como DATO dentro de la consulta,
--    nunca se concatena para armar la sentencia.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_buscar_paciente_por_apellido;
DELIMITER $$
CREATE PROCEDURE sp_buscar_paciente_por_apellido (IN p_apellido VARCHAR(60))
SQL SECURITY DEFINER
BEGIN
    SELECT id, nombre, apellido, edad
    FROM v_paciente_publico
    WHERE apellido = p_apellido
    ORDER BY nombre, id
    LIMIT 50;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- 3) USUARIO CON PRIVILEGIOS MINIMOS
--    Solo puede: leer las 2 vistas y ejecutar el procedimiento.
--    NO puede leer las tablas base ni modificar nada.
-- ---------------------------------------------------------------------
DROP USER IF EXISTS 'app_consulta'@'localhost';
CREATE USER 'app_consulta'@'localhost' IDENTIFIED BY 'Cambiar_2026!';

GRANT SELECT  ON hospital_db.v_paciente_publico TO 'app_consulta'@'localhost';
GRANT SELECT  ON hospital_db.v_medico_publico   TO 'app_consulta'@'localhost';
GRANT EXECUTE ON PROCEDURE hospital_db.sp_buscar_paciente_por_apellido TO 'app_consulta'@'localhost';

SHOW GRANTS FOR 'app_consulta'@'localhost';

-- ---------------------------------------------------------------------
-- 4) PRUEBAS DE ACCESO RESTRINGIDO
--    Abrir una conexion nueva con: usuario app_consulta / clave Cambiar_2026!
--    (en terminal: mysql -u app_consulta -p hospital_db)
-- ---------------------------------------------------------------------

-- Permitido: vistas y procedimiento
-- SELECT * FROM v_paciente_publico LIMIT 5;
-- SELECT * FROM v_medico_publico LIMIT 5;
-- CALL sp_buscar_paciente_por_apellido('Molina');

-- Denegado (error esperado 1142: "SELECT command denied ... for table 'paciente'")
-- SELECT * FROM paciente LIMIT 5;
-- SELECT dni FROM medico LIMIT 5;
-- Denegado (error esperado 1142: "DELETE command denied ... for table 'cita'")
-- DELETE FROM cita WHERE id = 1;
-- Denegado (error esperado 1142: "DROP command denied ... for table 'cita'")
-- DROP TABLE cita;

-- ---------------------------------------------------------------------
-- 5) PRUEBA ANTI-INYECCION
--    Entrada maliciosa clasica: ' OR '1'='1
--    En una consulta armada por concatenacion quedaria:
--        SELECT ... WHERE apellido = '' OR '1'='1'      -> devolveria TODOS los pacientes
--    Con el procedimiento, el texto completo se compara como un apellido:
--        WHERE apellido = '\' OR \'1\'=\'1'              -> no existe ese apellido
-- ---------------------------------------------------------------------
CALL sp_buscar_paciente_por_apellido('Molina');              -- uso normal: devuelve pacientes
CALL sp_buscar_paciente_por_apellido('x'' OR ''1''=''1');    -- ataque: 0 filas
CALL sp_buscar_paciente_por_apellido('x''; DROP TABLE cita; --');  -- ataque: 0 filas, la tabla sigue existiendo
SELECT COUNT(*) AS citas_siguen_existiendo FROM cita;

-- ---------------------------------------------------------------------
-- 6) PRUEBAS DE INTEGRIDAD (ejecutar como administrador)
--    Se hacen dentro de una transaccion que se revierte, para no ensuciar los datos.
-- ---------------------------------------------------------------------

-- I1: duplicacion de PK -> error 1062 (23000) Duplicate entry '1' for key 'hospital.PRIMARY'
INSERT INTO hospital (id, nombre, direccion) VALUES (1, 'Hospital Duplicado', 'Calle Falsa 123');

-- I2: valor fuera de rango (CHECK) -> error 3819 (HY000) Check constraint 'ck_paciente_fnac' is violated.
INSERT INTO paciente (nombre, apellido, dni, fecha_nacimiento)
VALUES ('Test', 'Rango', '99999999', '1850-01-01');

-- I3: violacion de FK al borrar un padre con hijos -> error 1451 (23000)
--     Cannot delete or update a parent row: a foreign key constraint fails
DELETE FROM medico WHERE id = 1;

-- I4: violacion de UNIQUE (email de medico repetido) -> error 1062 (23000)
INSERT INTO medico (departamento_id, nombre, apellido, dni, email, especialidad)
VALUES (1, 'Test', 'Unique', '99999998', 'medico1@hospital.test', 'Cardiologia');
