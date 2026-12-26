-- =====================================================================
-- TFI Bases de Datos I - Etapa 2: Generacion y carga masiva (SQL puro)
-- Volumen total: ~305.000 filas
--   hospital 10 | departamento 100 | sala 1.000 | medico 2.000
--   matricula 2.000 | paciente 50.000 | historia_clinica 50.000 | cita 200.000
-- Requiere haber ejecutado antes la Etapa 1 (esquema hospital_db).
-- =====================================================================
USE hospital_db;

-- Limpieza de los datos de prueba de la Etapa 1 (deja ids reiniciados)
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE cita;      TRUNCATE TABLE historia_clinica; TRUNCATE TABLE paciente;
TRUNCATE TABLE matricula; TRUNCATE TABLE medico;           TRUNCATE TABLE sala;
TRUNCATE TABLE departamento; TRUNCATE TABLE hospital;
SET FOREIGN_KEY_CHECKS = 1;

-- Permite que la CTE recursiva genere hasta 1.000.000 de numeros
SET SESSION cte_max_recursion_depth = 1000000;

-- ---------------------------------------------------------------------
-- 1) TABLA SEMILLA: secuencia 1..200000 (base de todos los INSERT ... SELECT)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS seq;
CREATE TABLE seq (n INT UNSIGNED NOT NULL PRIMARY KEY) ENGINE=InnoDB;

INSERT INTO seq (n)
WITH RECURSIVE s (n) AS (
    SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 200000
)
SELECT n FROM s;

-- ---------------------------------------------------------------------
-- 2) MAESTRAS (cantidades fijas -> garantizan cardinalidades)
-- ---------------------------------------------------------------------

-- 10 hospitales
INSERT INTO hospital (nombre, direccion, telefono)
SELECT CONCAT('Hospital Regional ', LPAD(n, 2, '0')),
       CONCAT('Calle ', n, ' Nro ', 100 + n * 7),
       CONCAT('0383-4', LPAD(n, 6, '0'))
FROM seq WHERE n <= 10;

-- 10 hospitales x 10 especialidades = 100 departamentos (CROSS JOIN controlado)
INSERT INTO departamento (hospital_id, nombre)
SELECT h.id,
       ELT(s.n, 'Cardiologia','Pediatria','Traumatologia','Clinica Medica','Neurologia',
                'Ginecologia','Dermatologia','Oftalmologia','Urologia','Gastroenterologia')
FROM hospital h
CROSS JOIN (SELECT n FROM seq WHERE n <= 10) s
ORDER BY h.id, s.n;

-- 100 departamentos x 10 salas = 1.000 salas (numeros 101..110)
INSERT INTO sala (departamento_id, numero, capacidad)
SELECT d.id, 100 + s.n, 1 + MOD(d.id * 7 + s.n * 3, 12)
FROM departamento d
CROSS JOIN (SELECT n FROM seq WHERE n <= 10) s
ORDER BY d.id, s.n;

-- ---------------------------------------------------------------------
-- 3) MEDICOS (2.000, 20 por departamento) y MATRICULAS (1 a 1)
-- ---------------------------------------------------------------------
INSERT INTO medico (departamento_id, nombre, apellido, dni, email, especialidad)
SELECT 1 + MOD(s.n - 1, 100),
       ELT(1 + MOD(s.n, 20), 'Juan','Maria','Carlos','Laura','Pedro','Ana','Luis','Sofia','Diego','Lucia',
                             'Martin','Paula','Jorge','Julia','Pablo','Valeria','Hugo','Carla','Raul','Silvia'),
       ELT(1 + MOD(s.n * 7, 20), 'Gomez','Perez','Rodriguez','Fernandez','Lopez','Diaz','Martinez','Sanchez',
                                 'Romero','Torres','Alvarez','Ruiz','Flores','Acosta','Medina','Herrera',
                                 'Suarez','Aguirre','Rojas','Molina'),
       LPAD(20000000 + s.n, 8, '0'),
       CONCAT('medico', s.n, '@hospital.test'),
       d.nombre
FROM seq s
JOIN departamento d ON d.id = 1 + MOD(s.n - 1, 100)
WHERE s.n <= 2000
ORDER BY s.n;

INSERT INTO matricula (medico_id, numero, fecha_emision, fecha_vencimiento)
SELECT m.id,
       CONCAT('MP-', LPAD(m.id, 6, '0')),
       DATE_ADD('2005-01-01', INTERVAL MOD(m.id * 37, 6000) DAY),
       CASE WHEN MOD(m.id, 10) = 0 THEN NULL                       -- 10% sin vencimiento
            ELSE DATE_ADD('2005-01-01', INTERVAL MOD(m.id * 37, 6000) + 5475 DAY) END  -- +15 anios
FROM medico m;

-- ---------------------------------------------------------------------
-- 4) PACIENTES (50.000) e HISTORIAS CLINICAS (1 a 1)
--    RAND(7) con semilla fija => resultados reproducibles
-- ---------------------------------------------------------------------
INSERT INTO paciente (nombre, apellido, dni, fecha_nacimiento, telefono)
SELECT ELT(1 + MOD(n, 20), 'Juan','Maria','Carlos','Laura','Pedro','Ana','Luis','Sofia','Diego','Lucia',
                           'Martin','Paula','Jorge','Julia','Pablo','Valeria','Hugo','Carla','Raul','Silvia'),
       ELT(1 + MOD(n * 11 + FLOOR(n / 20), 20), 'Gomez','Perez','Rodriguez','Fernandez','Lopez','Diaz','Martinez','Sanchez',
                                'Romero','Torres','Alvarez','Ruiz','Flores','Acosta','Medina','Herrera',
                                'Suarez','Aguirre','Rojas','Molina'),
       LPAD(30000000 + n, 8, '0'),
       DATE_ADD('1940-01-01', INTERVAL FLOOR(POW(RAND(7), 0.8) * 29000) DAY),   -- sesgo hacia edades menores
       CASE WHEN MOD(n, 8) = 0 THEN NULL ELSE CONCAT('383', LPAD(MOD(n * 7919, 10000000), 7, '0')) END
FROM seq WHERE n <= 50000
ORDER BY n;

INSERT INTO historia_clinica (paciente_id, nro_historia, grupo_sanguineo, fecha_apertura, observaciones)
SELECT p.id,
       CONCAT('HC-', LPAD(p.id, 7, '0')),
       CASE WHEN r < 0.03 THEN NULL
            WHEN r < 0.43 THEN 'O+'  WHEN r < 0.73 THEN 'A+'  WHEN r < 0.82 THEN 'B+'
            WHEN r < 0.86 THEN 'O-'  WHEN r < 0.90 THEN 'A-'  WHEN r < 0.94 THEN 'AB+'
            WHEN r < 0.97 THEN 'B-'  ELSE 'AB-' END,
       DATE_ADD('2015-01-01', INTERVAL MOD(p.id * 13, 4000) DAY),
       NULL
FROM (SELECT id, RAND(11) AS r FROM paciente ORDER BY id) p;

-- ---------------------------------------------------------------------
-- 5) CITAS (200.000)
--    * 100 citas por medico, en horarios distintos (respeta UNIQUE medico+fecha_hora)
--    * la sala siempre es del mismo departamento que el medico
--    * pacientes con distribucion sesgada (algunos con muchas citas)
-- ---------------------------------------------------------------------
INSERT INTO cita (paciente_id, medico_id, sala_id, fecha_hora, estado, motivo)
SELECT 1 + FLOOR(POW(RAND(5), 1.6) * 50000),
       x.medico_id,
       sa.id,
       x.fh,
       CASE WHEN x.fh < '2026-11-19'
                 THEN CASE WHEN x.r < 0.80 THEN 'ATENDIDA' WHEN x.r < 0.95 THEN 'CANCELADA' ELSE 'PROGRAMADA' END
            ELSE CASE WHEN x.r < 0.90 THEN 'PROGRAMADA' ELSE 'CANCELADA' END
       END,
       ELT(1 + MOD(x.n, 6), 'Control de rutina','Consulta por dolor','Resultados de estudios',
                            'Seguimiento de tratamiento','Primera consulta','Renovacion de receta')
FROM (
    SELECT n,
           1 + MOD(n - 1, 2000)                                   AS medico_id,
           DATE_ADD(
               DATE_ADD('2026-01-05 08:00:00',
                        INTERVAL FLOOR(FLOOR((n - 1) / 2000) / 16) * 50 + MOD(7 * (1 + MOD(n - 1, 2000)), 50) DAY),
               INTERVAL MOD(FLOOR((n - 1) / 2000), 16) * 30 MINUTE) AS fh,
           RAND(3)                                                AS r
    FROM seq WHERE n <= 200000
) x
JOIN medico m ON m.id = x.medico_id
JOIN sala  sa ON sa.departamento_id = m.departamento_id AND sa.numero = 101 + MOD(x.n + FLOOR((x.n - 1) / 2000), 10)
ORDER BY x.n;

-- Estadisticas actualizadas para que EXPLAIN sea representativo
ANALYZE TABLE hospital, departamento, sala, medico, matricula, paciente, historia_clinica, cita;

-- ---------------------------------------------------------------------
-- 6) PRUEBAS DE CONSISTENCIA (cuadro de verificaciones)
-- ---------------------------------------------------------------------

-- V1: conteos por tabla
SELECT 'hospital' AS tabla, COUNT(*) AS filas FROM hospital
UNION ALL SELECT 'departamento',     COUNT(*) FROM departamento
UNION ALL SELECT 'sala',             COUNT(*) FROM sala
UNION ALL SELECT 'medico',           COUNT(*) FROM medico
UNION ALL SELECT 'matricula',        COUNT(*) FROM matricula
UNION ALL SELECT 'paciente',         COUNT(*) FROM paciente
UNION ALL SELECT 'historia_clinica', COUNT(*) FROM historia_clinica
UNION ALL SELECT 'cita',             COUNT(*) FROM cita
UNION ALL SELECT 'TOTAL', (SELECT COUNT(*) FROM hospital) + (SELECT COUNT(*) FROM departamento)
    + (SELECT COUNT(*) FROM sala) + (SELECT COUNT(*) FROM medico) + (SELECT COUNT(*) FROM matricula)
    + (SELECT COUNT(*) FROM paciente) + (SELECT COUNT(*) FROM historia_clinica) + (SELECT COUNT(*) FROM cita);

-- V2: FK huerfanas (todas deben dar 0)
SELECT 'cita sin paciente' AS verificacion, COUNT(*) AS huerfanas
  FROM cita c LEFT JOIN paciente p ON p.id = c.paciente_id WHERE p.id IS NULL
UNION ALL SELECT 'cita sin medico', COUNT(*)
  FROM cita c LEFT JOIN medico m ON m.id = c.medico_id WHERE m.id IS NULL
UNION ALL SELECT 'cita sin sala', COUNT(*)
  FROM cita c LEFT JOIN sala s ON s.id = c.sala_id WHERE s.id IS NULL
UNION ALL SELECT 'medico sin departamento', COUNT(*)
  FROM medico m LEFT JOIN departamento d ON d.id = m.departamento_id WHERE d.id IS NULL
UNION ALL SELECT 'sala sin departamento', COUNT(*)
  FROM sala s LEFT JOIN departamento d ON d.id = s.departamento_id WHERE d.id IS NULL
UNION ALL SELECT 'departamento sin hospital', COUNT(*)
  FROM departamento d LEFT JOIN hospital h ON h.id = d.hospital_id WHERE h.id IS NULL;

-- V3: cardinalidades 1 a 1 (medico-matricula, paciente-historia): deben dar 0
SELECT 'medico sin matricula' AS verificacion, COUNT(*) AS casos
  FROM medico m LEFT JOIN matricula x ON x.medico_id = m.id WHERE x.id IS NULL
UNION ALL SELECT 'paciente sin historia clinica', COUNT(*)
  FROM paciente p LEFT JOIN historia_clinica h ON h.paciente_id = p.id WHERE h.id IS NULL;

-- V4: coherencia de dominio: la sala de cada cita pertenece al departamento del medico (debe dar 0)
SELECT COUNT(*) AS citas_con_sala_de_otro_depto
FROM cita c
JOIN medico m ON m.id = c.medico_id
JOIN sala   s ON s.id = c.sala_id
WHERE s.departamento_id <> m.departamento_id;

-- V5: porcentaje de citas por estado (planificado: ~78% ATENDIDA, ~19% CANCELADA, ~3% PROGRAMADA)
SELECT estado, COUNT(*) AS cantidad, ROUND(100 * COUNT(*) / (SELECT COUNT(*) FROM cita), 1) AS porcentaje
FROM cita GROUP BY estado ORDER BY cantidad DESC;

-- V6: rangos de valores de dominio
SELECT MIN(capacidad) AS cap_min, MAX(capacidad) AS cap_max FROM sala;
SELECT MIN(fecha_nacimiento) AS nac_min, MAX(fecha_nacimiento) AS nac_max FROM paciente;
SELECT MIN(fecha_hora) AS cita_min, MAX(fecha_hora) AS cita_max FROM cita;

-- La tabla semilla ya no hace falta (opcional):
-- DROP TABLE seq;
