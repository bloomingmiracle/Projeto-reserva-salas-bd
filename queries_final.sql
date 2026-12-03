-- ============================================================
-- PROJETO BD 2026.2 — 5 Consultas Analíticas Documentadas
-- ============================================================

-- ============================================================
-- CONSULTA 1 — JOIN + GROUP BY/HAVING
-- "Salas com mais de 50 reservas ativas, mostrando total e
--  horas médias por reserva"
-- ============================================================
\echo '=========================================================='
\echo 'CONSULTA 1 -- JOIN + GROUP BY/HAVING'
\echo 'Salas com mais de 50 reservas ativas (total e horas medias)'
\echo '=========================================================='
SELECT
    s.nome                                                        AS sala,
    s.tipo,
    COUNT(r.id_reserva)                                           AS total_reservas,
    ROUND(AVG(EXTRACT(EPOCH FROM (upper(r.periodo) - lower(r.periodo))) / 3600), 2) AS media_horas
FROM reserva r
JOIN sala s ON s.id_sala = r.id_sala
WHERE r.status = 'ATIVA'
GROUP BY s.id_sala, s.nome, s.tipo
HAVING COUNT(r.id_reserva) > 50
ORDER BY total_reservas DESC;


-- ============================================================
-- CONSULTA 2 — Subconsulta correlacionada
-- "Usuários que já reservaram todas as salas do tipo LABORATORIO
--  pelo menos uma vez"
-- ============================================================
\echo ''
\echo '=========================================================='
\echo 'CONSULTA 2 -- Subconsulta correlacionada'
\echo 'Usuarios que reservaram todos os laboratorios pelo menos uma vez'
\echo '=========================================================='
SELECT u.id_usuario, u.nome, u.matricula
FROM usuario u
WHERE NOT EXISTS (
    SELECT 1
    FROM sala s
    WHERE s.tipo = 'LABORATORIO'
      AND NOT EXISTS (
          SELECT 1
          FROM reserva r
          WHERE r.id_usuario = u.id_usuario
            AND r.id_sala    = s.id_sala
            AND r.status     = 'ATIVA'
      )
);


-- ============================================================
-- CONSULTA 3 — CTE
-- "Top 3 usuários com mais horas reservadas por mês
--  nos últimos 3 meses"
-- ============================================================
\echo ''
\echo '=========================================================='
\echo 'CONSULTA 3 -- CTE'
\echo 'Top 3 usuarios com mais horas reservadas por mes (ultimos 3 meses)'
\echo '=========================================================='
WITH reservas_recentes AS (
    SELECT
        r.id_usuario,
        EXTRACT(YEAR  FROM lower(r.periodo))::INT AS ano,
        EXTRACT(MONTH FROM lower(r.periodo))::INT AS mes,
        SUM(EXTRACT(EPOCH FROM (upper(r.periodo) - lower(r.periodo))) / 3600) AS horas_totais
    FROM reserva r
    WHERE r.status = 'ATIVA'
      AND lower(r.periodo) >= NOW() - INTERVAL '3 months'
    GROUP BY r.id_usuario, ano, mes
),
ranking AS (
    SELECT
        rr.id_usuario,
        u.nome,
        rr.ano,
        rr.mes,
        ROUND(rr.horas_totais::NUMERIC, 2) AS horas_totais,
        RANK() OVER (PARTITION BY rr.ano, rr.mes ORDER BY rr.horas_totais DESC) AS posicao
    FROM reservas_recentes rr
    JOIN usuario u ON u.id_usuario = rr.id_usuario
)
SELECT nome, ano, mes, horas_totais, posicao
FROM ranking
WHERE posicao <= 3
ORDER BY ano, mes, posicao;


-- ============================================================
-- CONSULTA 4 — Window function: RANK() OVER
-- "Ranking de salas por total de reservas em cada mês,
--  mostrando posição relativa dentro do mês"
-- Nota: a CTE agrupa primeiro; o RANK() é aplicado depois,
-- evitando referência a r.periodo fora do escopo do GROUP BY.
-- ============================================================
\echo ''
\echo '=========================================================='
\echo 'CONSULTA 4 -- Window function: RANK() OVER'
\echo 'Ranking de salas por reservas em cada mes'
\echo '=========================================================='
WITH reservas_por_mes AS (
    SELECT
        s.nome                                          AS sala,
        EXTRACT(YEAR  FROM lower(r.periodo))::INT       AS ano,
        EXTRACT(MONTH FROM lower(r.periodo))::INT       AS mes,
        COUNT(*)                                        AS reservas_no_mes
    FROM reserva r
    JOIN sala s ON s.id_sala = r.id_sala
    WHERE r.status = 'ATIVA'
    GROUP BY s.id_sala, s.nome, ano, mes
)
SELECT
    sala,
    ano,
    mes,
    reservas_no_mes,
    RANK() OVER (
        PARTITION BY ano, mes
        ORDER BY reservas_no_mes DESC
    )                                                   AS posicao_no_mes
FROM reservas_por_mes
ORDER BY ano, mes, posicao_no_mes;


-- ============================================================
-- CONSULTA 5 — CTE + JOIN + subconsulta
-- "Relatório de log: operações por usuário com total de
--  cancelamentos e comparação com média geral"
-- ============================================================
\echo ''
\echo '=========================================================='
\echo 'CONSULTA 5 -- CTE + JOIN + subconsulta'
\echo 'Cancelamentos por usuario vs. media geral'
\echo '=========================================================='
WITH cancelamentos AS (
    SELECT
        l.id_usuario,
        COUNT(*) AS total_cancelamentos
    FROM log_reserva l
    WHERE l.operacao = 'UPDATE'
      AND l.status_novo = 'CANCELADA'
    GROUP BY l.id_usuario
),
media_geral AS (
    SELECT AVG(total_cancelamentos) AS media
    FROM cancelamentos
)
SELECT
    u.nome,
    u.matricula,
    u.tipo,
    c.total_cancelamentos,
    ROUND(mg.media, 2)                                AS media_geral,
    CASE
        WHEN c.total_cancelamentos > mg.media THEN 'Acima da media'
        WHEN c.total_cancelamentos = mg.media THEN 'Na media'
        ELSE 'Abaixo da media'
    END                                               AS classificacao
FROM cancelamentos c
JOIN usuario u ON u.id_usuario = c.id_usuario
CROSS JOIN media_geral mg
ORDER BY c.total_cancelamentos DESC;
