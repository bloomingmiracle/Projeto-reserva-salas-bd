-- ============================================================
-- PROJETO BD 2026.2 — Sistema de Reserva de Salas e Labs
-- Arquivo: schema.sql
-- Contém: extensões, tipos, tabelas, constraints, triggers,
--         functions, views, indexes, roles
-- ============================================================

-- ============================================================
-- 0. EXTENSÕES E TIPOS
-- ============================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TYPE status_reserva AS ENUM ('ATIVA', 'CANCELADA');
CREATE TYPE tipo_usuario   AS ENUM ('ALUNO', 'PROFESSOR', 'TECNICO');
CREATE TYPE tipo_sala      AS ENUM ('SALA', 'LABORATORIO');

-- ============================================================
-- 1. TABELAS
-- ============================================================

CREATE TABLE usuario (
    id_usuario  SERIAL PRIMARY KEY,
    nome        VARCHAR(100) NOT NULL,
    email       VARCHAR(150) NOT NULL UNIQUE,
    matricula   VARCHAR(20)  NOT NULL UNIQUE,
    tipo        tipo_usuario NOT NULL,
    criado_em   TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE TABLE sala (
    id_sala     SERIAL PRIMARY KEY,
    nome        VARCHAR(50)  NOT NULL UNIQUE,
    capacidade  INT          NOT NULL CHECK (capacidade > 0),
    tipo        tipo_sala    NOT NULL,
    localizacao VARCHAR(100)
);

CREATE TABLE recurso (
    id_recurso  SERIAL PRIMARY KEY,
    nome        VARCHAR(50)  NOT NULL UNIQUE,
    descricao   TEXT
);

-- N:N entre sala e recurso
CREATE TABLE sala_recurso (
    id_sala     INT NOT NULL REFERENCES sala(id_sala)       ON DELETE CASCADE,
    id_recurso  INT NOT NULL REFERENCES recurso(id_recurso) ON DELETE CASCADE,
    quantidade  INT NOT NULL DEFAULT 1 CHECK (quantidade > 0),
    PRIMARY KEY (id_sala, id_recurso)
);

CREATE TABLE reserva (
    id_reserva  SERIAL PRIMARY KEY,
    id_usuario  INT            NOT NULL REFERENCES usuario(id_usuario) ON DELETE RESTRICT,
    id_sala     INT            NOT NULL REFERENCES sala(id_sala)       ON DELETE RESTRICT,
    periodo     TSTZRANGE      NOT NULL,
    status      status_reserva NOT NULL DEFAULT 'ATIVA',
    motivo      VARCHAR(200),
    criado_em   TIMESTAMPTZ    NOT NULL DEFAULT NOW(),

    -- Duração máxima: 4 horas
    CONSTRAINT duracao_maxima CHECK (
        EXTRACT(EPOCH FROM (upper(periodo) - lower(periodo))) <= 14400
    ),
    -- Horário dentro do permitido (06:00–22:00)
    CONSTRAINT horario_permitido CHECK (
        EXTRACT(HOUR FROM lower(periodo) AT TIME ZONE 'America/Recife') >= 6 AND
        EXTRACT(HOUR FROM upper(periodo) AT TIME ZONE 'America/Recife') <= 22
    ),
    -- Sem sobreposição na mesma sala (apenas reservas ATIVAS)
    CONSTRAINT sem_conflito EXCLUDE USING gist (
        id_sala WITH =,
        periodo WITH &&
    ) WHERE (status = 'ATIVA')
);

CREATE TABLE log_reserva (
    id_log          SERIAL PRIMARY KEY,
    id_reserva      INT            NOT NULL,
    id_usuario      INT,
    operacao        VARCHAR(10)    NOT NULL CHECK (operacao IN ('INSERT','UPDATE','DELETE')),
    status_anterior status_reserva,
    status_novo     status_reserva,
    momento         TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
    detalhes        TEXT
);

-- ============================================================
-- 2. TRIGGERS
-- ============================================================

-- 2a. Trigger de auditoria: registra toda mudança na tabela reserva
CREATE OR REPLACE FUNCTION fn_audit_reserva()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO log_reserva (id_reserva, id_usuario, operacao, status_novo, detalhes)
        VALUES (NEW.id_reserva, NEW.id_usuario, 'INSERT', NEW.status,
                'Reserva criada para sala ' || NEW.id_sala);

    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO log_reserva (id_reserva, id_usuario, operacao, status_anterior, status_novo, detalhes)
        VALUES (NEW.id_reserva, NEW.id_usuario, 'UPDATE', OLD.status, NEW.status,
                'Status alterado de ' || OLD.status || ' para ' || NEW.status);

    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO log_reserva (id_reserva, id_usuario, operacao, status_anterior, detalhes)
        VALUES (OLD.id_reserva, OLD.id_usuario, 'DELETE', OLD.status,
                'Reserva deletada fisicamente');
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER tg_audit_reserva
AFTER INSERT OR UPDATE OR DELETE ON reserva
FOR EACH ROW EXECUTE FUNCTION fn_audit_reserva();


-- 2b. Trigger de regra de negócio: máximo 3 reservas ativas futuras por usuário
CREATE OR REPLACE FUNCTION fn_limite_reservas()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    total INT;
BEGIN
    SELECT COUNT(*) INTO total
    FROM reserva
    WHERE id_usuario = NEW.id_usuario
      AND status = 'ATIVA'
      AND lower(periodo) > NOW();

    IF total >= 3 THEN
        RAISE EXCEPTION 'Usuário já possui 3 reservas ativas futuras. Cancele uma antes de criar outra.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER tg_limite_reservas
BEFORE INSERT ON reserva
FOR EACH ROW EXECUTE FUNCTION fn_limite_reservas();

-- ============================================================
-- 3. FUNCTIONS / PROCEDURES
-- ============================================================

-- 3a. criar_reserva: valida e insere dentro de uma transação
CREATE OR REPLACE FUNCTION criar_reserva(
    p_id_usuario INT,
    p_id_sala    INT,
    p_inicio     TIMESTAMPTZ,
    p_fim        TIMESTAMPTZ,
    p_motivo     VARCHAR DEFAULT NULL
)
RETURNS INT LANGUAGE plpgsql AS $$
DECLARE
    v_id_reserva INT;
BEGIN
    -- Validações básicas
    IF p_inicio >= p_fim THEN
        RAISE EXCEPTION 'Horário de início deve ser anterior ao fim.';
    END IF;

    IF p_inicio < NOW() THEN
        RAISE EXCEPTION 'Não é possível reservar no passado.';
    END IF;

    -- Inserção (os triggers cuidam do resto)
    INSERT INTO reserva (id_usuario, id_sala, periodo, motivo)
    VALUES (p_id_usuario, p_id_sala, tstzrange(p_inicio, p_fim, '[)'), p_motivo)
    RETURNING id_reserva INTO v_id_reserva;

    RETURN v_id_reserva;

EXCEPTION
    WHEN exclusion_violation THEN
        RAISE EXCEPTION 'Conflito de horário: essa sala já está reservada nesse período.';
END;
$$;


-- 3b. cancelar_reserva: muda status para CANCELADA
CREATE OR REPLACE FUNCTION cancelar_reserva(
    p_id_reserva INT,
    p_id_usuario INT
)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_status status_reserva;
    v_dono   INT;
BEGIN
    SELECT status, id_usuario INTO v_status, v_dono
    FROM reserva
    WHERE id_reserva = p_id_reserva;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Reserva % não encontrada.', p_id_reserva;
    END IF;

    IF v_dono != p_id_usuario THEN
        RAISE EXCEPTION 'Você não tem permissão para cancelar essa reserva.';
    END IF;

    IF v_status = 'CANCELADA' THEN
        RAISE EXCEPTION 'Reserva % já está cancelada.', p_id_reserva;
    END IF;

    UPDATE reserva SET status = 'CANCELADA' WHERE id_reserva = p_id_reserva;
END;
$$;


-- 3c. taxa_ocupacao: retorna % de horas ocupadas em uma sala num mês
CREATE OR REPLACE FUNCTION taxa_ocupacao(
    p_id_sala INT,
    p_ano     INT,
    p_mes     INT
)
RETURNS NUMERIC LANGUAGE plpgsql AS $$
DECLARE
    horas_ocupadas  NUMERIC;
    horas_disponiveis NUMERIC;
    dias_no_mes     INT;
BEGIN
    dias_no_mes := EXTRACT(DAY FROM
        (DATE_TRUNC('month', make_date(p_ano, p_mes, 1)) + INTERVAL '1 month - 1 day')
    );

    -- Horas disponíveis = dias × 16h (06:00–22:00)
    horas_disponiveis := dias_no_mes * 16.0;

    SELECT COALESCE(
        SUM(EXTRACT(EPOCH FROM (upper(periodo) - lower(periodo))) / 3600),
        0
    ) INTO horas_ocupadas
    FROM reserva
    WHERE id_sala = p_id_sala
      AND status = 'ATIVA'
      AND EXTRACT(YEAR FROM lower(periodo)) = p_ano
      AND EXTRACT(MONTH FROM lower(periodo)) = p_mes;

    RETURN ROUND((horas_ocupadas / horas_disponiveis) * 100, 2);
END;
$$;

-- ============================================================
-- 4. VIEWS
-- ============================================================

-- 4a. Agenda de uma sala num dia específico
CREATE OR REPLACE VIEW v_agenda_dia AS
SELECT
    s.nome          AS sala,
    u.nome          AS usuario,
    u.tipo          AS tipo_usuario,
    lower(r.periodo) AT TIME ZONE 'America/Recife' AS inicio,
    upper(r.periodo) AT TIME ZONE 'America/Recife' AS fim,
    r.motivo,
    r.status,
    r.id_sala,
    DATE(lower(r.periodo) AT TIME ZONE 'America/Recife') AS data
FROM reserva r
JOIN sala    s ON s.id_sala    = r.id_sala
JOIN usuario u ON u.id_usuario = r.id_usuario;

-- Uso: SELECT * FROM v_agenda_dia WHERE id_sala = 1 AND data = '2026-12-10';


-- 4b. Reservas por usuário
CREATE OR REPLACE VIEW v_reservas_usuario AS
SELECT
    u.id_usuario,
    u.nome          AS usuario,
    u.matricula,
    s.nome          AS sala,
    lower(r.periodo) AT TIME ZONE 'America/Recife' AS inicio,
    upper(r.periodo) AT TIME ZONE 'America/Recife' AS fim,
    r.status,
    r.motivo,
    r.id_reserva
FROM reserva r
JOIN sala    s ON s.id_sala    = r.id_sala
JOIN usuario u ON u.id_usuario = r.id_usuario;

-- Uso: SELECT * FROM v_reservas_usuario WHERE id_usuario = 1;


-- 4c. Materialized view: ocupação mensal por sala
CREATE MATERIALIZED VIEW mv_ocupacao_mensal AS
SELECT
    s.id_sala,
    s.nome                                              AS sala,
    EXTRACT(YEAR  FROM lower(r.periodo))::INT           AS ano,
    EXTRACT(MONTH FROM lower(r.periodo))::INT           AS mes,
    COUNT(*)                                            AS total_reservas,
    ROUND(SUM(EXTRACT(EPOCH FROM (upper(r.periodo) - lower(r.periodo))) / 3600), 2) AS horas_ocupadas
FROM reserva r
JOIN sala s ON s.id_sala = r.id_sala
WHERE r.status = 'ATIVA'
GROUP BY s.id_sala, s.nome, ano, mes
ORDER BY ano, mes, sala;

-- Atualizar com: REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;

-- ============================================================
-- 5. ÍNDICES
-- ============================================================

-- Índice 1: buscas por usuário em reservas (muito usado em v_reservas_usuario)
CREATE INDEX idx_reserva_usuario ON reserva(id_usuario);

-- Índice 2: buscas por sala + status (usado no EXCLUDE e nas consultas de agenda)
CREATE INDEX idx_reserva_sala_status ON reserva(id_sala, status);

-- ============================================================
-- 6. ROLE E PERMISSÕES
-- ============================================================

DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_reservas') THEN
        CREATE ROLE app_reservas LOGIN PASSWORD 'reservas2026';
    END IF;
END;
$$;

-- Sem acesso direto às tabelas
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM app_reservas;

-- Pode executar as functions
GRANT EXECUTE ON FUNCTION criar_reserva(INT, INT, TIMESTAMPTZ, TIMESTAMPTZ, VARCHAR) TO app_reservas;
GRANT EXECUTE ON FUNCTION cancelar_reserva(INT, INT)                                  TO app_reservas;
GRANT EXECUTE ON FUNCTION taxa_ocupacao(INT, INT, INT)                                TO app_reservas;

-- Pode consultar as views
GRANT SELECT ON v_agenda_dia        TO app_reservas;
GRANT SELECT ON v_reservas_usuario  TO app_reservas;
GRANT SELECT ON mv_ocupacao_mensal  TO app_reservas;
