-- ============================================================================
-- 33-retencao-pix-inativos.sql — DagiMarquei (22/12/2026) — docs/35
-- SINAL PIX MANUAL (docs/26 §5.3) + CLIENTES INATIVOS 30/60 dias (§5.1):
--   A) barbearias.pix_chave + sinal_valor_centavos (config SÓ DONO)
--   B) agendamentos.sinal_pix_recebido_em — «sinal recebido» no cartão
--      (dono E funcionário da casa podem marcar; histórico RN3)
--   C) painel_clientes_inativos — quem não volta há 30 / 60 dias
--      Fonte da última visita: pagamentos não estornados (agenda +
--      mensalidade) + vendas do PDV com cliente — fonte única RN2.
-- Sem gateway, sem envio automático, sem job — custo R$ 0.
-- Régua: revoke do anon/public + grant authenticated (401/42501 = fechado).
-- ============================================================================

-- ============================================================
-- A) CONFIG DA CASA
-- ============================================================
alter table public.barbearias
  add column if not exists pix_chave text
  check (pix_chave is null or char_length(pix_chave) <= 100);
alter table public.barbearias
  add column if not exists sinal_valor_centavos integer
  check (sinal_valor_centavos is null or sinal_valor_centavos >= 0);

create or replace function public.painel_sinal_pix_config_salvar(
  p_pix_chave         text default null,
  p_sinal_centavos    integer default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_ch   text;
  v_val  integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  v_ch := nullif(btrim(coalesce(p_pix_chave, '')), '');
  if v_ch is not null and char_length(v_ch) > 100 then
    return jsonb_build_object('ok', false, 'erro', 'chave_longa');
  end if;
  v_val := p_sinal_centavos;
  if v_val is not null and (v_val < 0 or v_val > 500000) then
    return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  end if;
  if v_val is not null and v_val > 0 and v_ch is null then
    return jsonb_build_object('ok', false, 'erro', 'chave_obrigatoria');
  end if;

  update public.barbearias
     set pix_chave = v_ch,
         sinal_valor_centavos = v_val
   where id = v_bar;

  return jsonb_build_object('ok', true,
    'pix_chave', v_ch, 'sinal_valor_centavos', v_val);
end $$;

create or replace function public.painel_sinal_pix_config_obter()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  return jsonb_build_object('ok', true,
    'pix_chave', (select pix_chave from public.barbearias where id = v_bar),
    'sinal_valor_centavos',
      (select sinal_valor_centavos from public.barbearias where id = v_bar));
end $$;

-- ============================================================
-- B) «SINAL RECEBIDO» no cartão do agendamento
-- ============================================================
-- evento 'sinal_pix' entra no catálogo do histórico (régua do SQL 28)
alter table public.agendamento_historico
  drop constraint if exists agendamento_historico_evento_check;
alter table public.agendamento_historico
  add constraint agendamento_historico_evento_check
  check (evento in ('criado','alterado','remarcado','cancelado','atendido',
                    'pagamento','restaurado','sinal_confirmado','sinal_recusado','sinal_pix'));

alter table public.agendamentos
  add column if not exists sinal_pix_recebido_em timestamptz;
alter table public.agendamentos
  add column if not exists sinal_pix_recebido_por uuid;

create or replace function public.painel_sinal_pix_marcar(
  p_agendamento_id uuid,
  p_desmarcar      boolean default false
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_ator uuid;
  v_papel text;
  v_esta boolean;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := public.usuario_painel_papel();
  if v_papel not in ('dono', 'funcionario') then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  v_ator := auth.uid();

  if p_desmarcar then
    update public.agendamentos
       set sinal_pix_recebido_em = null,
           sinal_pix_recebido_por = null
     where id = p_agendamento_id and barbearia_id = v_bar;
    if not found then
      return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
    end if;
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar, p_agendamento_id, 'sinal_pix',
       jsonb_build_object('marcado', false), v_papel, v_ator);
    return jsonb_build_object('ok', true, 'marcado', false);
  end if;

  select sinal_pix_recebido_em is not null into v_esta
    from public.agendamentos
   where id = p_agendamento_id and barbearia_id = v_bar;
  if v_esta is null then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;
  if v_esta then
    return jsonb_build_object('ok', true, 'marcado', true, 'ja_estava', true);
  end if;

  update public.agendamentos
     set sinal_pix_recebido_em = now(),
         sinal_pix_recebido_por = v_ator
   where id = p_agendamento_id and barbearia_id = v_bar;
  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar, p_agendamento_id, 'sinal_pix',
     jsonb_build_object('marcado', true), v_papel, v_ator);
  return jsonb_build_object('ok', true, 'marcado', true);
end $$;

-- ============================================================
-- C) CLIENTES INATIVOS — última visita = último pagamento sem estorno
--    (agenda + mensalidade) ou venda no PDV com cliente
-- ============================================================
create or replace function public.painel_clientes_inativos()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_fuso text;
  v_hoje date;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone coalesce(v_fuso, 'America/Sao_Paulo'))::date;

  return jsonb_build_object('ok', true, 'hoje', v_hoje,
    'd30', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.dias_desde desc nulls first, x.nome)
        from (
          select c.id, c.nome, c.telefone,
                 case when u.ultimo is null then null
                      else (v_hoje - (u.ultimo at time zone coalesce(v_fuso,'America/Sao_Paulo'))::date)::int
                 end as dias_desde,
                 u.ultimo
            from public.clientes c
            left join (
              select g.cliente_id, max(g.quando) as ultimo
                from (
                  select coalesce(pg.cliente_id, a.cliente_id) as cliente_id,
                         pg.recebido_em as quando
                    from public.pagamentos pg
                    left join public.agendamentos a on a.id = pg.agendamento_id
                   where pg.barbearia_id = v_bar
                     and pg.estornado_em is null
                     and coalesce(pg.cliente_id, a.cliente_id) is not null
                  union all
                  select v.cliente_id, v.criado_em
                    from public.pdv_vendas v
                   where v.barbearia_id = v_bar
                     and v.total_centavos > 0
                     and v.cliente_id is not null
                ) g
               group by g.cliente_id
            ) u on u.cliente_id = c.id
           where c.barbearia_id = v_bar
             and (u.ultimo is null
                  or (v_hoje - (u.ultimo at time zone coalesce(v_fuso,'America/Sao_Paulo'))::date) > 30)
        ) x
    ), '[]'::jsonb),
    'd60', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.dias_desde desc nulls first, x.nome)
        from (
          select c.id, c.nome, c.telefone,
                 case when u.ultimo is null then null
                      else (v_hoje - (u.ultimo at time zone coalesce(v_fuso,'America/Sao_Paulo'))::date)::int
                 end as dias_desde,
                 u.ultimo
            from public.clientes c
            left join (
              select g.cliente_id, max(g.quando) as ultimo
                from (
                  select coalesce(pg.cliente_id, a.cliente_id) as cliente_id,
                         pg.recebido_em as quando
                    from public.pagamentos pg
                    left join public.agendamentos a on a.id = pg.agendamento_id
                   where pg.barbearia_id = v_bar
                     and pg.estornado_em is null
                     and coalesce(pg.cliente_id, a.cliente_id) is not null
                  union all
                  select v.cliente_id, v.criado_em
                    from public.pdv_vendas v
                   where v.barbearia_id = v_bar
                     and v.total_centavos > 0
                     and v.cliente_id is not null
                ) g
               group by g.cliente_id
            ) u on u.cliente_id = c.id
           where c.barbearia_id = v_bar
             and (u.ultimo is null
                  or (v_hoje - (u.ultimo at time zone coalesce(v_fuso,'America/Sao_Paulo'))::date) > 60)
        ) x
    ), '[]'::jsonb));
end $$;

-- ============================================================
-- PIX + SELO no link do cliente (comprovante ?ag=) — anon
-- ============================================================
create or replace function public.cliente_sinal_pix_link(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
  v_casa uuid;
  r_bar  record;
  v_cfg  public.fidelidade_config%rowtype;
  v_saldo integer := 0;
  v_prem record;
begin
  v_hash := encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex');
  select l.barbearia_id into v_casa
    from public.links_acesso l
   where l.token_hash = v_hash
     and l.revogado_em is null
     and (l.expira_em is null or l.expira_em > now());
  if v_casa is null then
    return jsonb_build_object('ok', false, 'erro', 'link_invalido');
  end if;

  select * into r_bar from public.barbearias b where b.id = v_casa;

  -- fidelidade (D3) — só se o programa estiver ligado
  select * into v_cfg from public.fidelidade_config
   where barbearia_id = v_casa and ativo = true;
  if found then
    select p.pontos_custo, s.nome as servico_nome into v_prem
      from public.fidelidade_premios p
      join public.servicos s on s.id = p.servico_id
     where p.barbearia_id = v_casa and p.ativo = true
     order by p.pontos_custo limit 1;
    return jsonb_build_object('ok', true,
      'pix_chave', r_bar.pix_chave,
      'sinal_valor_centavos', r_bar.sinal_valor_centavos,
      'fidelidade', jsonb_build_object(
        'ativo', true,
        'premio_nome', v_prem.servico_nome,
        'premio_pontos', v_prem.pontos_custo));
  end if;

  return jsonb_build_object('ok', true,
    'pix_chave', r_bar.pix_chave,
    'sinal_valor_centavos', r_bar.sinal_valor_centavos,
    'fidelidade', jsonb_build_object('ativo', false));
end $$;

-- ============================================================
-- RÉGUAS DE ACESSO (padrão do projeto)
-- ============================================================
revoke all on function public.painel_sinal_pix_config_salvar(text,integer)
  from public, anon, authenticated;
revoke all on function public.painel_sinal_pix_config_obter()
  from public, anon, authenticated;
revoke all on function public.painel_sinal_pix_marcar(uuid,boolean)
  from public, anon, authenticated;
revoke all on function public.painel_clientes_inativos()
  from public, anon, authenticated;
revoke all on function public.cliente_sinal_pix_link(text)
  from public, anon, authenticated;

grant execute on function public.painel_sinal_pix_config_salvar(text,integer) to authenticated;
grant execute on function public.painel_sinal_pix_config_obter()             to authenticated;
grant execute on function public.painel_sinal_pix_marcar(uuid,boolean)       to authenticated;
grant execute on function public.painel_clientes_inativos()                  to authenticated;
grant execute on function public.cliente_sinal_pix_link(text)                to anon, authenticated;

-- ============================================================================
-- FIM — 33-retencao-pix-inativos.sql
-- ============================================================================
