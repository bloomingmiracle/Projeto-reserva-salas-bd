-- ============================================================
-- PROJETO BD 2026.2 — Seed Data
-- Popula o banco com dados realistas para testes e demonstração
-- ============================================================

-- Garante que os horários usem o fuso horário de Recife (UTC-3)
SET timezone = 'America/Recife';

-- ============================================================
-- 0. LIMPEZA — permite re-executar o seed sem erros de duplicata
-- ============================================================
TRUNCATE log_reserva, reserva, sala_recurso, usuario, sala, recurso
RESTART IDENTITY CASCADE;

-- ============================================================
-- 1. RECURSOS
-- ============================================================
INSERT INTO recurso (nome, descricao) VALUES
    ('Projetor',        'Projetor multimídia HDMI'),
    ('Computadores',    'Estações de trabalho com Linux'),
    ('Ar-condicionado', 'Split 18000 BTUs'),
    ('Quadro Branco',   'Quadro magnético com marcadores'),
    ('Sistema de Som',  'Caixas de som e microfone sem fio'),
    ('Webcam HD',       'Câmera para videoconferência'),
    ('Smart TV',        'TV 55" com HDMI e Miracast');

-- ============================================================
-- 2. SALAS E LABORATÓRIOS
-- ============================================================
INSERT INTO sala (nome, capacidade, tipo, localizacao) VALUES
    ('Sala A101',    40, 'SALA',        'Bloco A, 1º andar'),
    ('Sala A102',    40, 'SALA',        'Bloco A, 1º andar'),
    ('Sala B201',    35, 'SALA',        'Bloco B, 2º andar'),
    ('Sala B202',    35, 'SALA',        'Bloco B, 2º andar'),
    ('Sala C301',    50, 'SALA',        'Bloco C, 3º andar'),
    ('Lab Info 1',   30, 'LABORATORIO', 'Bloco D, Térreo'),
    ('Lab Info 2',   30, 'LABORATORIO', 'Bloco D, Térreo'),
    ('Lab Redes',    25, 'LABORATORIO', 'Bloco D, 1º andar'),
    ('Lab IA',       20, 'LABORATORIO', 'Bloco E, 2º andar'),
    ('Sala Reunião', 15, 'SALA',        'Bloco A, Térreo');

-- ============================================================
-- 3. SALA_RECURSO
-- ============================================================
INSERT INTO sala_recurso (id_sala, id_recurso, quantidade) VALUES
    -- Salas comuns: projetor, ar, quadro
    (1, 1, 1), (1, 3, 1), (1, 4, 1),
    (2, 1, 1), (2, 3, 1), (2, 4, 1),
    (3, 1, 1), (3, 3, 1), (3, 4, 1),
    (4, 1, 1), (4, 3, 1), (4, 4, 1),
    (5, 1, 2), (5, 3, 2), (5, 4, 2), (5, 5, 1),
    -- Labs: computadores, ar, projetor
    (6, 2, 30), (6, 1, 1), (6, 3, 2),
    (7, 2, 30), (7, 1, 1), (7, 3, 2),
    (8, 2, 25), (8, 1, 1), (8, 3, 1), (8, 6, 2),
    (9, 2, 20), (9, 1, 1), (9, 7, 1),
    -- Sala reunião: tv, webcam, ar
    (10, 7, 1), (10, 6, 2), (10, 3, 1), (10, 5, 1);

-- ============================================================
-- 4. USUÁRIOS (100 usuários: 70 alunos, 20 professores, 10 técnicos)
-- ============================================================
INSERT INTO usuario (nome, email, matricula, tipo)
SELECT
    'Usuário ' || n,
    'usuario' || n || '@ufpb.edu.br',
    LPAD(n::TEXT, 8, '0'),
    CASE
        WHEN n <= 70  THEN 'ALUNO'::tipo_usuario
        WHEN n <= 90  THEN 'PROFESSOR'::tipo_usuario
        ELSE               'TECNICO'::tipo_usuario
    END
FROM generate_series(1, 100) AS n;

-- ============================================================
-- 5. RESERVAS (~12.000 reservas nos últimos 12 meses)
--
-- Estratégia de slots fixos (sem conflito garantido):
--   Slots a cada 3h: 06h, 09h, 12h, 15h, 18h
--   Duração máxima: 3h → fim máximo = 21h ≤ 22h ✓
--   Gap de 3h entre slots = nunca sobrepõe [) com [) ✓
--   Uma entrada por (sala, dia, slot) → sem violação EXCLUDE ✓
-- ============================================================
ALTER TABLE reserva DISABLE TRIGGER tg_limite_reservas;

INSERT INTO reserva (id_usuario, id_sala, periodo, status, motivo, criado_em)
SELECT
    (random() * 99 + 1)::INT                                    AS id_usuario,
    slot.id_sala,
    tstzrange(
        slot.inicio,
        slot.inicio + (trunc(random() * 3 + 1)::INT || ' hours')::INTERVAL,
        '[)'
    )                                                           AS periodo,
    CASE WHEN random() < 0.9 THEN 'ATIVA' ELSE 'CANCELADA' END::status_reserva,
    'Reserva gerada para testes',
    slot.inicio - (random() * 3)::INT * INTERVAL '1 day'       AS criado_em
FROM (
    -- Gera combinações únicas de (sala, dia, slot-hora): sem sobreposição possível
    SELECT
        s.id_sala,
        date_trunc('day', NOW() - g.dias * INTERVAL '1 day')
            + (h.hora || ' hours')::INTERVAL                   AS inicio
    FROM generate_series(1, 365)  AS g(dias)
    CROSS JOIN generate_series(6, 18, 3) AS h(hora)   -- 06, 09, 12, 15, 18
    CROSS JOIN sala s
    WHERE EXTRACT(DOW FROM
              date_trunc('day', NOW() - g.dias * INTERVAL '1 day')
          ) BETWEEN 1 AND 5                           -- seg–sex apenas
    ORDER BY random()
    LIMIT 13000
) slot
LIMIT 12000;

ALTER TABLE reserva ENABLE TRIGGER tg_limite_reservas;

-- ============================================================
-- 6. LOG DE AUDITORIA — cancelamentos gerados no seed
-- ============================================================
INSERT INTO log_reserva (id_reserva, id_usuario, operacao,
                          status_anterior, status_novo, detalhes)
SELECT
    id_reserva, id_usuario, 'UPDATE', 'ATIVA', 'CANCELADA',
    'Cancelamento registrado no seed'
FROM reserva
WHERE status = 'CANCELADA';

-- Atualiza a materialized view após o seed
REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
