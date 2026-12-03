# Sistema de Reserva de Salas e Laboratórios

Projeto da disciplina de Banco de Dados (BD 2026.2) — UFPB.  
Sistema de reserva de salas e laboratórios com toda a lógica de negócio implementada no PostgreSQL.

## Arquivos

| Arquivo | Descrição |
|---|---|
| `schema.sql` | DDL completo: tabelas, constraints, triggers, functions, views, índices, roles |
| `seed.sql` | Dados de teste: salas, usuários, recursos e 10 mil reservas via `generate_series` |
| `queries_final.sql` | 5 consultas analíticas (JOIN, GROUP BY, CTE, subquery, window function) |
| `explain_analyze.sql` | Comparação de desempenho com `EXPLAIN ANALYZE` antes e depois dos índices |
| `app.py` | Aplicação CLI em Python com as 4 funcionalidades do sistema |
| `DER.pdf` | Diagrama Entidade-Relacionamento |
| `justificativa_3fn.pdf` | Justificativa de normalização — 3ª Forma Normal |

## Funcionalidades do banco

- **Controle de conflito** — `EXCLUDE USING gist` com `TSTZRANGE` impede sobreposição de reservas na mesma sala
- **Auditoria** — trigger registra toda inserção, atualização e cancelamento em `log_reserva`
- **Limite de reservas** — trigger impede mais de 3 reservas ativas futuras por usuário
- **Functions** — `criar_reserva`, `cancelar_reserva`, `taxa_ocupacao`
- **Views** — `v_agenda_dia`, `v_reservas_usuario`, `mv_ocupacao_mensal` (materialized)
- **Segurança** — role `app_reservas` com acesso apenas às functions e views, sem acesso direto às tabelas

## Como executar

```bash
# Criar o banco e rodar o schema
psql -U postgres -c "CREATE DATABASE reservas_db;"
psql -U postgres -d reservas_db -f schema.sql

# Popular com dados de teste
psql -U postgres -d reservas_db -f seed.sql

# Rodar a aplicação
python app.py
```

## Tecnologias

- PostgreSQL 17
- Python 3 + psycopg2
- Extensão `btree_gist`
