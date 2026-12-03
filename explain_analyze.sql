-- ============================================================
-- PROJETO BD 2026.2 — EXPLAIN ANALYZE
-- Execute ANTES de criar os índices, capture o output,
-- depois crie os índices, execute de novo e compare.
-- ============================================================

-- ============================================================
-- CONSULTA A — Busca reservas de um usuário específico
-- (testa idx_reserva_usuario)
-- ============================================================

-- ANTES do índice:
-- DROP INDEX IF EXISTS idx_reserva_usuario;
EXPLAIN ANALYZE
SELECT r.id_reserva, s.nome, r.periodo, r.status
FROM reserva r
JOIN sala s ON s.id_sala = r.id_sala
WHERE r.id_usuario = 5
ORDER BY lower(r.periodo) DESC;

-- Criar índice:
-- CREATE INDEX idx_reserva_usuario ON reserva(id_usuario);

-- DEPOIS do índice: execute o mesmo EXPLAIN ANALYZE acima.


-- ============================================================
-- CONSULTA B — Agenda de uma sala num intervalo de datas
-- (testa idx_reserva_sala_status)
-- ============================================================

-- ANTES do índice:
-- DROP INDEX IF EXISTS idx_reserva_sala_status;
EXPLAIN ANALYZE
SELECT r.id_reserva, u.nome, r.periodo, r.motivo
FROM reserva r
JOIN usuario u ON u.id_usuario = r.id_usuario
WHERE r.id_sala = 6
  AND r.status  = 'ATIVA'
  AND lower(r.periodo) >= '2026-11-01'
  AND lower(r.periodo) <  '2026-12-01'
ORDER BY lower(r.periodo);

-- Criar índice:
-- CREATE INDEX idx_reserva_sala_status ON reserva(id_sala, status);

-- DEPOIS do índice: execute o mesmo EXPLAIN ANALYZE acima.

-- ============================================================
-- O QUE OBSERVAR NO OUTPUT:
-- Sem índice: "Seq Scan" (varre a tabela inteira)
-- Com índice: "Index Scan" ou "Bitmap Index Scan" (muito mais rápido)
-- Compare os campos: actual time, rows, Execution Time
-- ============================================================
