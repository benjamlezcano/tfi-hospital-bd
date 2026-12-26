-- =====================================================================
-- TFI Bases de Datos I - UTN TUP a Distancia
-- Etapa 1: Modelado y definicion de constraints
-- Sistema de Gestion Hospitalaria (base: TPI Programacion II)
-- Motor: MySQL 8.0.16+ (los CHECK recien se hacen cumplir desde esa version)
-- =====================================================================

DROP DATABASE IF EXISTS hospital_db;
CREATE DATABASE hospital_db CHARACTER SET utf8mb4;
USE hospital_db;

-- ---------------------------------------------------------------------
-- 1) CREACION DE TABLAS
-- ---------------------------------------------------------------------

-- HOSPITAL
CREATE TABLE hospital (
    id        INT UNSIGNED NOT NULL AUTO_INCREMENT,
    nombre    VARCHAR(100) NOT NULL,
    direccion VARCHAR(150) NOT NULL,
    telefono  VARCHAR(20)  NULL,
    CONSTRAINT pk_hospital        PRIMARY KEY (id),
    CONSTRAINT uq_hospital_nombre UNIQUE (nombre)
) ENGINE=InnoDB;

-- DEPARTAMENTO (un hospital tiene muchos departamentos)
CREATE TABLE departamento (
    id          INT UNSIGNED NOT NULL AUTO_INCREMENT,
    hospital_id INT UNSIGNED NOT NULL,
    nombre      VARCHAR(80)  NOT NULL,
    CONSTRAINT pk_departamento          PRIMARY KEY (id),
    CONSTRAINT uq_departamento_hosp_nom UNIQUE (hospital_id, nombre),
    CONSTRAINT fk_departamento_hospital FOREIGN KEY (hospital_id)
        REFERENCES hospital (id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- SALA (un departamento tiene muchas salas)
CREATE TABLE sala (
    id              INT UNSIGNED NOT NULL AUTO_INCREMENT,
    departamento_id INT UNSIGNED NOT NULL,
    numero          SMALLINT UNSIGNED NOT NULL,
    capacidad       TINYINT UNSIGNED  NOT NULL,
    CONSTRAINT pk_sala              PRIMARY KEY (id),
    CONSTRAINT uq_sala_depto_numero UNIQUE (departamento_id, numero),
    CONSTRAINT ck_sala_capacidad    CHECK (capacidad BETWEEN 1 AND 50),
    CONSTRAINT fk_sala_departamento FOREIGN KEY (departamento_id)
        REFERENCES departamento (id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- MEDICO (pertenece a un departamento)
CREATE TABLE medico (
    id              INT UNSIGNED NOT NULL AUTO_INCREMENT,
    departamento_id INT UNSIGNED NOT NULL,
    nombre          VARCHAR(60)  NOT NULL,
    apellido        VARCHAR(60)  NOT NULL,
    dni             VARCHAR(8)   NOT NULL,
    email           VARCHAR(120) NOT NULL,
    especialidad    VARCHAR(60)  NOT NULL,
    CONSTRAINT pk_medico              PRIMARY KEY (id),
    CONSTRAINT uq_medico_dni          UNIQUE (dni),
    CONSTRAINT uq_medico_email        UNIQUE (email),
    CONSTRAINT ck_medico_dni          CHECK (dni REGEXP '^[0-9]{7,8}$'),
    CONSTRAINT fk_medico_departamento FOREIGN KEY (departamento_id)
        REFERENCES departamento (id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- MATRICULA (relacion 1 a 1 con MEDICO: el UNIQUE en medico_id la garantiza)
CREATE TABLE matricula (
    id                INT UNSIGNED NOT NULL AUTO_INCREMENT,
    medico_id         INT UNSIGNED NOT NULL,
    numero            VARCHAR(20)  NOT NULL,
    fecha_emision     DATE         NOT NULL,
    fecha_vencimiento DATE         NULL,
    CONSTRAINT pk_matricula         PRIMARY KEY (id),
    CONSTRAINT uq_matricula_medico  UNIQUE (medico_id),
    CONSTRAINT uq_matricula_numero  UNIQUE (numero),
    CONSTRAINT ck_matricula_fechas  CHECK (fecha_vencimiento IS NULL OR fecha_vencimiento > fecha_emision),
    CONSTRAINT fk_matricula_medico  FOREIGN KEY (medico_id)
        REFERENCES medico (id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- PACIENTE
CREATE TABLE paciente (
    id               INT UNSIGNED NOT NULL AUTO_INCREMENT,
    nombre           VARCHAR(60)  NOT NULL,
    apellido         VARCHAR(60)  NOT NULL,
    dni              VARCHAR(8)   NOT NULL,
    fecha_nacimiento DATE         NOT NULL,
    telefono         VARCHAR(20)  NULL,
    CONSTRAINT pk_paciente       PRIMARY KEY (id),
    CONSTRAINT uq_paciente_dni   UNIQUE (dni),
    CONSTRAINT ck_paciente_dni   CHECK (dni REGEXP '^[0-9]{7,8}$'),
    CONSTRAINT ck_paciente_fnac  CHECK (fecha_nacimiento >= '1900-01-01')
) ENGINE=InnoDB;

-- HISTORIA_CLINICA (relacion 1 a 1 con PACIENTE)
CREATE TABLE historia_clinica (
    id              INT UNSIGNED NOT NULL AUTO_INCREMENT,
    paciente_id     INT UNSIGNED NOT NULL,
    nro_historia    VARCHAR(20)  NOT NULL,
    grupo_sanguineo VARCHAR(3)   NULL,
    fecha_apertura  DATE         NOT NULL,
    observaciones   TEXT         NULL,
    CONSTRAINT pk_historia          PRIMARY KEY (id),
    CONSTRAINT uq_historia_paciente UNIQUE (paciente_id),
    CONSTRAINT uq_historia_nro      UNIQUE (nro_historia),
    CONSTRAINT ck_historia_grupo    CHECK (grupo_sanguineo IS NULL
        OR grupo_sanguineo IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
    CONSTRAINT fk_historia_paciente FOREIGN KEY (paciente_id)
        REFERENCES paciente (id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- CITA (une paciente, medico y sala)
CREATE TABLE cita (
    id          INT UNSIGNED NOT NULL AUTO_INCREMENT,
    paciente_id INT UNSIGNED NOT NULL,
    medico_id   INT UNSIGNED NOT NULL,
    sala_id     INT UNSIGNED NOT NULL,
    fecha_hora  DATETIME     NOT NULL,
    estado      VARCHAR(12)  NOT NULL DEFAULT 'PROGRAMADA',
    motivo      VARCHAR(200) NULL,
    CONSTRAINT pk_cita              PRIMARY KEY (id),
    CONSTRAINT uq_cita_medico_hora  UNIQUE (medico_id, fecha_hora),
    CONSTRAINT ck_cita_estado       CHECK (estado IN ('PROGRAMADA','ATENDIDA','CANCELADA')),
    CONSTRAINT fk_cita_paciente     FOREIGN KEY (paciente_id)
        REFERENCES paciente (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_cita_medico       FOREIGN KEY (medico_id)
        REFERENCES medico (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_cita_sala         FOREIGN KEY (sala_id)
        REFERENCES sala (id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 2) VALIDACION PRACTICA
--    (ejecutar de a una sentencia y sacar captura de cada resultado)
-- ---------------------------------------------------------------------

-- INSERCION CORRECTA 1: cadena completa de datos validos
INSERT INTO hospital (nombre, direccion, telefono)
VALUES ('Hospital Central de Ejemplo', 'Av. Principal 1200, Catamarca', '0383-4000000');

INSERT INTO departamento (hospital_id, nombre) VALUES (1, 'Cardiologia');

INSERT INTO sala (departamento_id, numero, capacidad) VALUES (1, 101, 4);

INSERT INTO medico (departamento_id, nombre, apellido, dni, email, especialidad)
VALUES (1, 'Laura', 'Gomez', '28123456', 'laura.gomez@hospital.test', 'Cardiologia');

INSERT INTO matricula (medico_id, numero, fecha_emision, fecha_vencimiento)
VALUES (1, 'MP-10001', '2015-03-10', '2030-03-10');

INSERT INTO paciente (nombre, apellido, dni, fecha_nacimiento, telefono)
VALUES ('Carlos', 'Perez', '30123456', '1985-07-22', '3834112233');

INSERT INTO historia_clinica (paciente_id, nro_historia, grupo_sanguineo, fecha_apertura)
VALUES (1, 'HC-000001', 'O+', '2026-01-15');

-- INSERCION CORRECTA 2: una cita valida
INSERT INTO cita (paciente_id, medico_id, sala_id, fecha_hora, estado, motivo)
VALUES (1, 1, 1, '2026-12-01 09:30:00', 'PROGRAMADA', 'Control cardiologico anual');

SELECT * FROM cita;

-- INSERCION ERRONEA 1: viola UNIQUE (DNI de paciente repetido)
-- Error esperado: 1062 (23000) Duplicate entry '30123456' for key 'paciente.uq_paciente_dni'
INSERT INTO paciente (nombre, apellido, dni, fecha_nacimiento)
VALUES ('Ana', 'Lopez', '30123456', '1990-01-01');

-- INSERCION ERRONEA 2: viola CHECK (capacidad de sala = 0)
-- Error esperado: 3819 (HY000) Check constraint 'ck_sala_capacidad' is violated.
INSERT INTO sala (departamento_id, numero, capacidad) VALUES (1, 102, 0);

-- INSERCION ERRONEA 3: viola FK (paciente inexistente)
-- Error esperado: 1452 (23000) Cannot add or update a child row: a foreign key constraint fails
INSERT INTO cita (paciente_id, medico_id, sala_id, fecha_hora)
VALUES (9999, 1, 1, '2026-12-02 10:00:00');

-- ---------------------------------------------------------------------
-- 3) LIMPIEZA ANTES DE LA CARGA MASIVA (Etapa 2)
--    Descomentar para dejar las tablas vacias y con ids reiniciados.
-- ---------------------------------------------------------------------
-- SET FOREIGN_KEY_CHECKS = 0;
-- TRUNCATE TABLE cita; TRUNCATE TABLE historia_clinica; TRUNCATE TABLE paciente;
-- TRUNCATE TABLE matricula; TRUNCATE TABLE medico; TRUNCATE TABLE sala;
-- TRUNCATE TABLE departamento; TRUNCATE TABLE hospital;
-- SET FOREIGN_KEY_CHECKS = 1;
