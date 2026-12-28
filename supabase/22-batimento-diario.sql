-- ============================================================
-- DAGIMARQUEI — 22-batimento-diario.sql
-- Capítulo 10 do Planejamento (decisão do dono em 11/12/2026):
-- KEEP-ALIVE — agendamento fictício DIÁRIO no estabelecimento de TESTE,
-- para o projeto do Supabase FREE não ser pausado por inatividade.
--
-- Como funciona:
--   Um agendador externo gratuito (cron-job.org — guia docs/19) faz 1
--   chamada HTTP por dia para a RPC abaixo. A chamada já conta como
--   atividade do banco; e a agenda da casa de teste ganha movimento
--   realista para as demonstrações.
--
-- Garantias (aprovadas no cap. 13.4 do Planejamento):
--   • IDEMPOTENTE: rodar duas vezes no mesmo dia não duplica nada;
--   • escreve SOMENTE no estabelecimento de teste (id fixo abaixo);
--   • grava tudo com origem 'sistema' — nunca se confunde com
--     agendamento de cliente real (nem cobra, nem avisa como cliente);
--   • se o horário escolhido estiver ocupado, tenta outro; se todos
--     estiverem, NÃO força (a chamada já cumpriu o papel de atividade).
--
-- Custo: R$ 0. Seguro para rodar quantas vezes quiser no dia.
-- ============================================================

begin;

-- ------------------------------------------------------------
-- 1) O sistema passa a poder criar agendamento (origem 'sistema')
-- ------------------------------------------------------------
alter table public.agendamentos drop constraint if exists agendamentos_origem_check;
alter table public.agendamentos
  add constraint agendamentos_origem_check
  check (origem in ('link', 'painel', 'sistema'));

-- ------------------------------------------------------------
-- 2) RPC do batimento — chamada HTTP externa, sem login
-- ------------------------------------------------------------
create or replace function public.demo_batimento_diario()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  -- CASA DE TESTE (seed 02-seed-demo.sql — Navalha Nobre).
  -- A função só escreve nesta casa, nunca em casa real.
  v_bar constant uuid := '11111111-1111-1111-1111-111111111111';

  v_fuso      text;
  v_dia       date;
  v_existente uuid;
  v_cliente   uuid;
  v_serv      uuid;
  v_dur       integer;
  v_preco     integer;
  v_prof      uuid;
  v_ag        uuid;
  v_hora      integer;
  v_inicio    timestamptz;
begin
  -- a casa de teste precisa existir (seed rodado)
  select fuso into v_fuso from public.barbearias where id = v_bar;
  if v_fuso is null then
    return jsonb_build_object('ok', false, 'erro', 'casa_de_teste_ausente');
  end if;

  v_dia := (now() at time zone v_fuso)::date;

  -- IDEMPOTÊNCIA: já existe batimento hoje (mesmo cancelado não recria)
  select id into v_existente
    from public.agendamentos
   where barbearia_id = v_bar
     and origem = 'sistema'
     and (inicio at time zone v_fuso)::date = v_dia
   order by criado_em desc
   limit 1;
  if v_existente is not null then
    return jsonb_build_object('ok', true, 'acao', 'ja_existia',
      'agendamento_id', v_existente, 'dia', v_dia);
  end if;

  -- cliente fictício da casa de teste (telefone fixo, 1 por casa)
  insert into public.clientes (barbearia_id, nome, telefone)
  values (v_bar, 'Cliente Batimento (sistema)', '11900000000')
  on conflict (barbearia_id, telefone)
  do update set nome = excluded.nome
  returning id into v_cliente;

  -- serviço e profissional: o primeiro em ordem de exibição
  select id, preco_centavos, duracao_minutos
    into v_serv, v_preco, v_dur
    from public.servicos
   where barbearia_id = v_bar and ativo
   order by ordem_exibicao, nome
   limit 1;
  if v_serv is null then
    return jsonb_build_object('ok', false, 'erro', 'casa_sem_servico');
  end if;

  select id into v_prof
    from public.profissionais
   where barbearia_id = v_bar and ativo
   order by ordem_exibicao, nome
   limit 1;
  if v_prof is null then
    return jsonb_build_object('ok', false, 'erro', 'casa_sem_profissional');
  end if;

  -- horário preferido 14:00; se conflitar com agendamento real,
  -- tenta 16:00 e 17:00 antes de desistir sem forçar
  foreach v_hora in array array[14, 16, 17] loop
    begin
      v_inicio := (v_dia::text || ' ' || lpad(v_hora::text, 2, '0') || ':00')::timestamp
                  at time zone v_fuso;
      insert into public.agendamentos
        (barbearia_id, cliente_id, profissional_id, servico_id,
         inicio, fim, duracao_minutos_snapshot, preco_centavos_snapshot,
         status, origem, observacao)
      values
        (v_bar, v_cliente, v_prof, v_serv,
         v_inicio, v_inicio + make_interval(mins => v_dur), v_dur, v_preco,
         'agendado', 'sistema', 'Batimento diário automático (keep-alive — cap. 10)')
      returning id into v_ag;
      exit;  -- inseriu, sai do loop
    exception when others then
      if sqlerrm like '%agendamentos_sem_conflito%' then
        v_ag := null;  -- horário ocupado, tenta o próximo
      else
        raise;         -- outro erro: deixa subir
      end if;
    end;
  end loop;

  if v_ag is null then
    -- a chamada já cumpriu o papel (atividade registrada); não força
    return jsonb_build_object('ok', true, 'acao', 'pulado',
      'motivo', 'todos_os_horarios_ocupados', 'dia', v_dia);
  end if;

  -- trilha imutável (RN3) com origem 'sistema'
  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem)
  values
    (v_bar, v_ag, 'criado',
     jsonb_build_object('batimento', true, 'observacao',
                        'Agendamento fictício diário do keep-alive'),
     'sistema');

  return jsonb_build_object('ok', true, 'acao', 'criado',
    'agendamento_id', v_ag, 'dia', v_dia, 'inicio', v_inicio);
end $$;

-- acesso: só pela chave pública (agendador externo) e logados;
-- nada para o papel public
revoke all on function public.demo_batimento_diario() from public;
grant execute on function public.demo_batimento_diario() to anon;
grant execute on function public.demo_batimento_diario() to authenticated;

commit;

-- ------------------------------------------------------------
-- Como testar (SQL Editor):
--   select public.demo_batimento_diario();      → ok:true, acao:criado
--   select public.demo_batimento_diario();      → ok:true, acao:ja_existia
-- Como ativar o disparo diário: guia docs/19-BATIMENTO-DIARIO-MONITORAMENTO.md
-- ------------------------------------------------------------
