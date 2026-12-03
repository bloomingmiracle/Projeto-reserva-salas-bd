#!/usr/bin/env python3
"""
PROJETO BD 2026.2 — Sistema de Reserva de Salas e Laboratórios
App CLI em Python usando psycopg2.

Instalar dependência: pip install psycopg2-binary
"""

import psycopg2
import psycopg2.extras
from datetime import datetime
import sys
sys.stdout.reconfigure(encoding='utf-8')

# ============================================================
# CONFIGURAÇÃO DE CONEXÃO
# Ajuste os campos conforme seu ambiente PostgreSQL
# ============================================================
DB_CONFIG = {
    "host":     "localhost",
    "port":     5432,
    "dbname":   "reservas_db",
    "user":     "postgres",
    "password": "postgres",
    "options":  "-c lc_messages=C",
}


def get_conn():
    return psycopg2.connect(**DB_CONFIG)


def separador():
    print("\n" + "=" * 55 + "\n")


# ============================================================
# FUNCIONALIDADE 1 — Listar agenda de uma sala em um dia
# ============================================================
def listar_agenda():
    separador()
    print("📅  AGENDA DE UMA SALA")

    try:
        id_sala = int(input("ID da sala: "))
        data    = input("Data (AAAA-MM-DD): ").strip()
        datetime.strptime(data, "%Y-%m-%d")  # valida formato
    except ValueError:
        print("❌  Entrada inválida.")
        return

    sql = """
        SELECT sala, usuario, tipo_usuario, inicio, fim, motivo, status
        FROM v_agenda_dia
        WHERE id_sala = %s AND data = %s
        ORDER BY inicio;
    """

    with get_conn() as conn:
        with conn.cursor(cursor_factory=psycopg2.extras.DictCursor) as cur:
            cur.execute(sql, (id_sala, data))
            rows = cur.fetchall()

    if not rows:
        print(f"\nNenhuma reserva encontrada para a sala {id_sala} em {data}.")
        return

    print(f"\nAgenda da sala '{rows[0]['sala']}' — {data}:\n")
    print(f"{'Início':<8}  {'Fim':<8}  {'Usuário':<20}  {'Status':<10}  Motivo")
    print("-" * 70)
    for r in rows:
        inicio = r['inicio'].strftime("%H:%M")
        fim    = r['fim'].strftime("%H:%M")
        print(f"{inicio:<8}  {fim:<8}  {r['usuario']:<20}  {r['status']:<10}  {r['motivo'] or '-'}")


# ============================================================
# FUNCIONALIDADE 2 — Criar reserva (chama criar_reserva())
# ============================================================
def criar_reserva():
    separador()
    print("📝  CRIAR RESERVA")

    try:
        id_usuario = int(input("ID do usuário: "))
        id_sala    = int(input("ID da sala: "))
        inicio_str = input("Início (AAAA-MM-DD HH:MM): ").strip()
        fim_str    = input("Fim    (AAAA-MM-DD HH:MM): ").strip()
        motivo     = input("Motivo (opcional): ").strip() or None

        fmt = "%Y-%m-%d %H:%M"
        inicio = datetime.strptime(inicio_str, fmt)
        fim    = datetime.strptime(fim_str,    fmt)
    except ValueError:
        print("❌  Entrada inválida. Use o formato indicado.")
        return

    sql = "SELECT criar_reserva(%s, %s, %s, %s, %s) AS id_reserva;"

    try:
        with get_conn() as conn:
            with conn.cursor() as cur:
                cur.execute(sql, (id_usuario, id_sala, inicio, fim, motivo))
                id_reserva = cur.fetchone()[0]
            conn.commit()
        print(f"\n✅  Reserva criada com sucesso! ID: {id_reserva}")
    except psycopg2.Error as e:
        # O banco retorna mensagens claras via RAISE EXCEPTION
        print(f"\n❌  {e.pgerror.strip() if e.pgerror else str(e)}")


# ============================================================
# FUNCIONALIDADE 3 — Cancelar reserva (chama cancelar_reserva())
# ============================================================
def cancelar_reserva():
    separador()
    print("❌  CANCELAR RESERVA")

    try:
        id_reserva = int(input("ID da reserva: "))
        id_usuario = int(input("Seu ID de usuário: "))
    except ValueError:
        print("❌  Entrada inválida.")
        return

    sql = "SELECT cancelar_reserva(%s, %s);"

    try:
        with get_conn() as conn:
            with conn.cursor() as cur:
                cur.execute(sql, (id_reserva, id_usuario))
            conn.commit()
        print(f"\n✅  Reserva {id_reserva} cancelada com sucesso.")
    except psycopg2.Error as e:
        print(f"\n❌  {e.pgerror.strip() if e.pgerror else str(e)}")


# ============================================================
# FUNCIONALIDADE 4 — Relatório de ocupação por sala no mês
# (consulta a materialized view mv_ocupacao_mensal)
# ============================================================
def relatorio_ocupacao():
    separador()
    print("📊  RELATÓRIO DE OCUPAÇÃO MENSAL")

    try:
        ano = int(input("Ano  (ex: 2026): "))
        mes = int(input("Mês  (1-12):     "))
        if not (1 <= mes <= 12):
            raise ValueError
    except ValueError:
        print("❌  Entrada inválida.")
        return

    # Atualiza a materialized view antes de consultar
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute("REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;")
        conn.commit()

    sql = """
        SELECT sala, total_reservas, horas_ocupadas,
               taxa_ocupacao(id_sala, %s, %s) AS taxa_pct
        FROM mv_ocupacao_mensal
        WHERE ano = %s AND mes = %s
        ORDER BY horas_ocupadas DESC;
    """

    with get_conn() as conn:
        with conn.cursor(cursor_factory=psycopg2.extras.DictCursor) as cur:
            cur.execute(sql, (ano, mes, ano, mes))
            rows = cur.fetchall()

    if not rows:
        print(f"\nNenhum dado de ocupação para {mes:02d}/{ano}.")
        return

    print(f"\nOcupação — {mes:02d}/{ano}:\n")
    print(f"{'Sala':<20}  {'Reservas':>8}  {'Horas':>8}  {'Ocupação':>10}")
    print("-" * 55)
    for r in rows:
        print(f"{r['sala']:<20}  {r['total_reservas']:>8}  {r['horas_ocupadas']:>8.1f}  {r['taxa_pct']:>9.2f}%")


# ============================================================
# MENU PRINCIPAL
# ============================================================
def menu():
    opcoes = {
        "1": ("Listar agenda de uma sala em um dia",   listar_agenda),
        "2": ("Criar reserva",                          criar_reserva),
        "3": ("Cancelar reserva",                       cancelar_reserva),
        "4": ("Relatório de ocupação mensal",           relatorio_ocupacao),
        "0": ("Sair",                                   None),
    }

    while True:
        separador()
        print("🏫  SISTEMA DE RESERVA DE SALAS E LABORATÓRIOS — UFPB\n")
        for k, (desc, _) in opcoes.items():
            print(f"  [{k}] {desc}")
        print()

        escolha = input("Opção: ").strip()

        if escolha == "0":
            print("\nAté logo!\n")
            break
        elif escolha in opcoes:
            opcoes[escolha][1]()
        else:
            print("❌  Opção inválida.")


if __name__ == "__main__":
    menu()
