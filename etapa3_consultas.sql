-- =====================================================================
-- TFI Bases de Datos I - Etapa 3: Consultas avanzadas y reportes
-- Requiere Etapa 1 y Etapa 2 ejecutadas (base hospital_db con ~305.000 filas)
-- =====================================================================
USE hospital_db;

-- ---------------------------------------------------------------------
-- A) CUATRO CONSULTAS
-- ---------------------------------------------------------------------

-- Q1 (JOIN de 4 tablas): citas atendidas por hospital y departamento en el 1er trimestre 2026
-- Utilidad: la direccion del hospital ve que servicios tuvieron mas demanda real.
SELECT h.nombre AS hospital, d.nombre AS departamento, COUNT(*) AS citas_atendidas
FROM cita c
JOIN medico       m ON m.id = c.medico_id
JOIN departamento d ON d.id = m.departamento_id
JOIN hospital     h ON h.id = d.hospital_id
WHERE c.estado = 'ATENDIDA'
  AND c.fecha_hora >= '2026-01-01' AND c.fecha_hora < '2026-04-01'
GROUP BY h.id, h.nombre, d.id, d.nombre
ORDER BY citas_atendidas DESC
LIMIT 15;

-- Q2 (JOIN de 5 tablas): ficha de las citas de un paciente (medico, matricula, sala, estado)
-- Utilidad: recepcion/consultorio ve el historial completo de un paciente en una sola consulta.
SELECT p.apellido, p.nombre, c.fecha_hora, c.estado,
       CONCAT(m.apellido, ', ', m.nombre) AS medico, ma.numero AS matricula,
       d.nombre AS departamento, s.numero AS sala
FROM paciente p
JOIN cita         c  ON c.paciente_id = p.id
JOIN medico       m  ON m.id  = c.medico_id
JOIN matricula    ma ON ma.medico_id = m.id
JOIN departamento d  ON d.id  = m.departamento_id
JOIN sala         s  ON s.id  = c.sala_id
WHERE p.id = 25000
ORDER BY c.fecha_hora;

-- Q3 (GROUP BY + HAVING): medicos con al menos 100 citas y tasa de cancelacion mayor al 24%
-- Utilidad: detecta medicos con ausentismo/cancelaciones altas para reorganizar agendas.
SELECT m.id, CONCAT(m.apellido, ', ', m.nombre) AS medico, m.especialidad,
       COUNT(*) AS total_citas,
       SUM(c.estado = 'CANCELADA') AS canceladas,
       ROUND(100 * SUM(c.estado = 'CANCELADA') / COUNT(*), 1) AS pct_cancelacion
FROM medico m
JOIN cita c ON c.medico_id = m.id
GROUP BY m.id, m.apellido, m.nombre, m.especialidad
HAVING COUNT(*) >= 100 AND SUM(c.estado = 'CANCELADA') / COUNT(*) > 0.24
ORDER BY pct_cancelacion DESC
LIMIT 15;

-- Q4 (subconsulta): pacientes con mas citas que el promedio por paciente
-- Utilidad: identifica pacientes frecuentes (seguimiento de cronicos, planes de atencion).
SELECT p.id, p.apellido, p.nombre, t.total_citas
FROM paciente p
JOIN (SELECT paciente_id, COUNT(*) AS total_citas
      FROM cita GROUP BY paciente_id) t ON t.paciente_id = p.id
WHERE t.total_citas > (SELECT AVG(x.cnt)
                       FROM (SELECT COUNT(*) AS cnt FROM cita GROUP BY paciente_id) x)
ORDER BY t.total_citas DESC
LIMIT 15;

-- ---------------------------------------------------------------------
-- B) VISTA UTIL: agenda futura de los medicos
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_agenda_medico AS
SELECT c.id AS cita_id, c.fecha_hora, c.estado,
       m.id AS medico_id, CONCAT(m.apellido, ', ', m.nombre) AS medico, m.especialidad,
       CONCAT(p.apellido, ', ', p.nombre) AS paciente,
       h.nombre AS hospital, d.nombre AS departamento, s.numero AS sala
FROM cita c
JOIN medico       m ON m.id = c.medico_id
JOIN paciente     p ON p.id = c.paciente_id
JOIN sala         s ON s.id = c.sala_id
JOIN departamento d ON d.id = s.departamento_id
JOIN hospital     h ON h.id = d.hospital_id
WHERE c.estado = 'PROGRAMADA' AND c.fecha_hora >= '2026-11-19';

-- Uso de la vista:
SELECT * FROM v_agenda_medico WHERE hospital = 'Hospital Regional 01' ORDER BY fecha_hora LIMIT 20;

-- ---------------------------------------------------------------------
-- C) MEDICION CON / SIN INDICE (3 consultas representativas)
--    Cada consulta se ejecuta 3 veces y se informa la MEDIANA.
--    En MySQL Workbench el tiempo se lee en "Action Output > Duration".
-- ---------------------------------------------------------------------

-- Indices de prueba (se crean/eliminan para comparar)
-- (idx_paciente_ape_nom e idx_cita_fecha no existen en el esquema original;
--  el indice de FK fk_cita_paciente si existe y se "apaga" con IGNORE INDEX)

-- ===== C1. IGUALDAD: pacientes por apellido y nombre =====
-- SIN indice (full scan sobre 50.000 filas)
EXPLAIN SELECT * FROM paciente WHERE apellido = 'Molina' AND nombre = 'Hugo';
EXPLAIN ANALYZE SELECT * FROM paciente WHERE apellido = 'Molina' AND nombre = 'Hugo';
SELECT SQL_NO_CACHE COUNT(*) FROM paciente WHERE apellido = 'Molina' AND nombre = 'Hugo';  -- x3

CREATE INDEX idx_paciente_ape_nom ON paciente (apellido, nombre);
-- CON indice
EXPLAIN SELECT * FROM paciente WHERE apellido = 'Molina' AND nombre = 'Hugo';
EXPLAIN ANALYZE SELECT * FROM paciente WHERE apellido = 'Molina' AND nombre = 'Hugo';
SELECT SQL_NO_CACHE COUNT(*) FROM paciente WHERE apellido = 'Molina' AND nombre = 'Hugo';  -- x3

-- ===== C2. RANGO: citas de una semana =====
-- SIN indice (full scan sobre 200.000 filas)
EXPLAIN SELECT estado, COUNT(*) FROM cita
WHERE fecha_hora BETWEEN '2026-03-02 00:00:00' AND '2026-03-08 23:59:59' GROUP BY estado;
EXPLAIN ANALYZE SELECT estado, COUNT(*) FROM cita
WHERE fecha_hora BETWEEN '2026-03-02 00:00:00' AND '2026-03-08 23:59:59' GROUP BY estado;
SELECT SQL_NO_CACHE estado, COUNT(*) FROM cita
WHERE fecha_hora BETWEEN '2026-03-02 00:00:00' AND '2026-03-08 23:59:59' GROUP BY estado;  -- x3

CREATE INDEX idx_cita_fecha ON cita (fecha_hora);
-- CON indice
EXPLAIN SELECT estado, COUNT(*) FROM cita
WHERE fecha_hora BETWEEN '2026-03-02 00:00:00' AND '2026-03-08 23:59:59' GROUP BY estado;
EXPLAIN ANALYZE SELECT estado, COUNT(*) FROM cita
WHERE fecha_hora BETWEEN '2026-03-02 00:00:00' AND '2026-03-08 23:59:59' GROUP BY estado;
SELECT SQL_NO_CACHE estado, COUNT(*) FROM cita
WHERE fecha_hora BETWEEN '2026-03-02 00:00:00' AND '2026-03-08 23:59:59' GROUP BY estado;  -- x3

-- ===== C3. JOIN: citas de los pacientes 'Hugo Molina' (paciente.id = cita.paciente_id) =====
-- SIN indice en la FK de cita (IGNORE INDEX) -> sin camino indexado hacia cita
EXPLAIN SELECT COUNT(*) FROM paciente p
JOIN cita c IGNORE INDEX (fk_cita_paciente) ON c.paciente_id = p.id
WHERE p.apellido = 'Molina' AND p.nombre = 'Hugo';
EXPLAIN ANALYZE SELECT COUNT(*) FROM paciente p
JOIN cita c IGNORE INDEX (fk_cita_paciente) ON c.paciente_id = p.id
WHERE p.apellido = 'Molina' AND p.nombre = 'Hugo';
SELECT SQL_NO_CACHE COUNT(*) FROM paciente p
JOIN cita c IGNORE INDEX (fk_cita_paciente) ON c.paciente_id = p.id
WHERE p.apellido = 'Molina' AND p.nombre = 'Hugo';  -- x3

-- CON indice en la FK
EXPLAIN SELECT COUNT(*) FROM paciente p
JOIN cita c FORCE INDEX (fk_cita_paciente) ON c.paciente_id = p.id
WHERE p.apellido = 'Molina' AND p.nombre = 'Hugo';
EXPLAIN ANALYZE SELECT COUNT(*) FROM paciente p
JOIN cita c FORCE INDEX (fk_cita_paciente) ON c.paciente_id = p.id
WHERE p.apellido = 'Molina' AND p.nombre = 'Hugo';
SELECT SQL_NO_CACHE COUNT(*) FROM paciente p
JOIN cita c FORCE INDEX (fk_cita_paciente) ON c.paciente_id = p.id
WHERE p.apellido = 'Molina' AND p.nombre = 'Hugo';  -- x3

-- Para repetir la medicion "sin indice" de C1 y C2:
-- DROP INDEX idx_paciente_ape_nom ON paciente;
-- DROP INDEX idx_cita_fecha ON cita;
