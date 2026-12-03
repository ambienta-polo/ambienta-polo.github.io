-- =====================================================================
--  AMBIENTA-POLO 2.0 · Banco de dados (Supabase / PostgreSQL)
--  Rode este arquivo inteiro no "SQL Editor" do Supabase, uma vez.
--
--  Ideia geral (em português simples):
--   - CONTA  = um cliente (ex.: "Polos Pelotas"). Cada conta só enxerga os próprios dados.
--   - POLO   = Pelotas Centro, Pelotas Areal... (uma conta pode ter vários polos).
--   - MEMBRO = pessoa da equipe (e-mail + papel: coordenação, tutor, financeiro).
--   - ALUNO  = a pessoa, uma vez só por conta (o RA não se repete).
--   - INGRESSO = o aluno num período (Graduação 2026 · Módulo 51). É a "ficha" da ambientação.
--   - FINANCEIRO + PARCELAS = a cobrança do aluno.
--   - HISTÓRICO = tudo que foi feito com o aluno (contato, boleto, comprovante). Nunca é apagado.
--
--  A trava de segurança (RLS) fica no próprio banco: mesmo que alguém mexa no site,
--  o banco só entrega o que a pessoa pode ver.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. TABELAS
-- ---------------------------------------------------------------------

create table contas (
  id         uuid primary key default gen_random_uuid(),
  nome       text not null,
  ativa      boolean not null default true,
  criada_em  timestamptz not null default now()
);

create table polos (
  id             uuid primary key default gen_random_uuid(),
  conta_id       uuid not null references contas(id) on delete cascade,
  nome           text not null,                 -- como aparece no site: "Pelotas Centro"
  nome_relatorio text not null,                 -- como vem nos relatórios: "PELOTAS RS"
  unique (conta_id, nome_relatorio),
  unique (id, conta_id)
);

create table membros (
  id           uuid primary key default gen_random_uuid(),
  conta_id     uuid not null references contas(id) on delete cascade,
  email        text not null check (email = lower(btrim(email)) and email like '%_@_%'),
  nome         text not null,                   -- aparece na mensagem do WhatsApp
  genero       text not null default 'm' check (genero in ('m','f')),
  area         text check (area in ('EAD','Híbrido')),
  coordenacao  boolean not null default false,  -- define datas, arquiva período, edita equipe
  financeiro   boolean not null default false,  -- vê o financeiro
  ativo        boolean not null default true,
  prefs        jsonb not null default '{}',     -- modelo de mensagem, WhatsApp web/app, filtros...
  criado_em    timestamptz not null default now(),
  unique (conta_id, email)
);

create table periodos (
  id        uuid primary key default gen_random_uuid(),
  conta_id  uuid not null references contas(id) on delete cascade,
  nivel     text not null check (nivel in ('grad','pos','tec','prof')),
  ano       int  not null check (ano between 2000 and 2100),
  modulo    int  not null check (modulo between 1 and 999),
  inicio    date,
  fim       date,
  check ((inicio is null and fim is null) or (inicio is not null and fim is not null and inicio <= fim)),
  unique (conta_id, nivel, ano, modulo),
  unique (id, conta_id)
);

create table alunos (
  id         uuid primary key default gen_random_uuid(),
  conta_id   uuid not null references contas(id) on delete cascade,
  ra         text not null check (btrim(ra) <> ''),
  nome       text not null default '',
  telefone   text not null default '',
  email      text not null default '',
  polo_id    uuid,
  criado_em  timestamptz not null default now(),
  unique (conta_id, ra),
  unique (id, conta_id),
  foreign key (polo_id, conta_id) references polos(id, conta_id)
);

-- A ficha da ambientação: um aluno num período.
create table ingressos (
  id             uuid primary key default gen_random_uuid(),
  conta_id       uuid not null,
  aluno_id       uuid not null,
  periodo_id     uuid not null,
  curso          text not null default '',
  modalidade     text check (modalidade in ('EAD','Híbrido')),
  entrada        date not null default current_date,
  contato        boolean not null default false,
  contato_em     date,
  contato_por    text not null default '',
  ambientado     boolean not null default false,
  retorno        text check (retorno in ('Respondeu','Não atendeu','Pediu ajuda','Desistiu')),
  obs            text not null default '',
  arquivado_em   timestamptz,                    -- "limpar período" só arquiva; dá para desfazer
  atualizado_em  timestamptz,
  atualizado_por text,
  unique (aluno_id, periodo_id),
  foreign key (aluno_id, conta_id)   references alunos(id, conta_id)   on delete cascade,
  foreign key (periodo_id, conta_id) references periodos(id, conta_id) on delete cascade
);

-- A cobrança do aluno (uma linha por aluno).
create table financeiro (
  aluno_id        uuid primary key,
  conta_id        uuid not null,
  situacao        text not null default '',      -- Ativo, Evadido, Cancelado, Concluido
  curso_codigo    text not null default '',
  tipo            text not null default 'Outros',
  status          text not null default 'Em aberto' check (status in ('Em aberto','Promessa','Quitado')),
  retorno_em      date,                          -- "combinado: chamar de novo em"
  contato         boolean not null default false,
  contato_em      date,
  contato_por     text not null default '',
  obs             text not null default '',
  quitado_em      date,
  boleto          boolean not null default false,
  boleto_em       timestamptz,
  boleto_por      text not null default '',
  boleto_parcelas text not null default '',
  entrada_em      timestamptz not null default now(),
  visto_em        timestamptz,                   -- última vez que veio num relatório de inadimplentes
  atualizado_em   timestamptz,
  atualizado_por  text,
  foreign key (aluno_id, conta_id) references alunos(id, conta_id) on delete cascade
);

create table parcelas (
  id          bigint generated always as identity primary key,
  conta_id    uuid not null,
  aluno_id    uuid not null references financeiro(aluno_id) on delete cascade,
  referencia  text not null,                     -- "6/2026"
  ano         int  not null,
  valor       numeric(12,2) not null default 0,
  vencimento  date
);

-- Tudo que aconteceu com o aluno. Só se acrescenta; ninguém edita nem apaga.
create table historico (
  id         bigint generated always as identity primary key,
  conta_id   uuid not null,
  aluno_id   uuid not null,
  area       text not null check (area in ('ambientacao','financeiro')),
  tipo       text not null,                      -- contato, boleto, comprovante, status, sistema
  meio       text,                               -- WhatsApp, Ligação, E-mail, Presencial, Outro
  texto      text not null,
  por_nome   text not null default '',
  por_email  text not null default '',
  em         timestamptz not null default now(),
  foreign key (aluno_id, conta_id) references alunos(id, conta_id) on delete cascade
);

create table comprovantes (
  id             uuid primary key default gen_random_uuid(),
  conta_id       uuid not null,
  aluno_id       uuid not null,
  polo_id        uuid,
  valor          numeric(12,2) not null check (valor > 0),
  pago_em        date not null default current_date,
  enviado_em     timestamptz not null default now(),   -- quando foi mandado no grupo da liderança
  obs            text not null default '',
  registrado_por text not null default '',
  registrado_em  timestamptz not null default now(),
  foreign key (aluno_id, conta_id) references alunos(id, conta_id) on delete cascade
);

create table semanas_cobranca (
  id           uuid primary key default gen_random_uuid(),
  conta_id     uuid not null references contas(id) on delete cascade,
  de           date not null,
  ate          date not null check (de <= ate),
  lider_qtd    int,
  lider_valor  numeric(12,2),
  salvo_em     timestamptz not null default now(),
  unique (conta_id, de, ate)
);

create table importacoes (
  id         uuid primary key default gen_random_uuid(),
  conta_id   uuid not null references contas(id) on delete cascade,
  polo_id    uuid,
  tipo       text not null check (tipo in ('lista','inadimplentes','adimplentes')),
  ano_ref    text,
  resumo     jsonb not null default '{}',
  por_email  text not null default '',
  em         timestamptz not null default now()
);

-- Índices para as buscas ficarem rápidas
create index on ingressos (periodo_id) where arquivado_em is null;
create index on ingressos (aluno_id);
create index on alunos (conta_id, lower(nome));
create index on parcelas (aluno_id);
create index on historico (aluno_id, em);
create index on comprovantes (conta_id, enviado_em);
create index on financeiro (conta_id, status);

-- ---------------------------------------------------------------------
-- 2. QUEM É QUEM (funções usadas nas regras de acesso)
-- ---------------------------------------------------------------------

create function auth_email() returns text language sql stable as $$
  select lower(coalesce(auth.jwt()->>'email',''))
$$;

create function eh_membro(c uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros m join contas k on k.id = m.conta_id
                 where m.conta_id = c and m.email = auth_email() and m.ativo and k.ativa)
$$;
create function eh_coord(c uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros m join contas k on k.id = m.conta_id
                 where m.conta_id = c and m.email = auth_email() and m.ativo and m.coordenacao and k.ativa)
$$;
create function eh_fin(c uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros m join contas k on k.id = m.conta_id
                 where m.conta_id = c and m.email = auth_email() and m.ativo and m.financeiro and k.ativa)
$$;
-- Nome de quem está usando (o que escolheu nas preferências, senão o nome da equipe)
create function meu_nome(c uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(m.prefs->>'nome',''), m.nome, auth_email())
  from membros m where m.conta_id = c and m.email = auth_email()
$$;

-- Carimbo automático de "atualizado em / por"
create function carimbar() returns trigger language plpgsql as $$
begin
  new.atualizado_em := now();
  new.atualizado_por := nullif(auth_email(), '');
  return new;
end $$;
create trigger t_carimbo before update on ingressos  for each row execute function carimbar();
create trigger t_carimbo before update on financeiro for each row execute function carimbar();

-- Ninguém tira a própria coordenação nem se desativa (para a conta nunca ficar sem dono)
create function proteger_membro() returns trigger language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    if old.email = auth_email() then raise exception 'Você não pode remover o seu próprio e-mail.'; end if;
    return old;
  end if;
  if old.email = auth_email() and ((old.coordenacao and not new.coordenacao) or (old.ativo and not new.ativo)) then
    raise exception 'Você não pode tirar a sua própria coordenação.';
  end if;
  return new;
end $$;
create trigger t_proteger before update or delete on membros for each row execute function proteger_membro();

-- ---------------------------------------------------------------------
-- 3. REGRAS DE ACESSO (RLS)
-- ---------------------------------------------------------------------

alter table contas           enable row level security;
alter table polos            enable row level security;
alter table membros          enable row level security;
alter table periodos         enable row level security;
alter table alunos           enable row level security;
alter table ingressos        enable row level security;
alter table financeiro       enable row level security;
alter table parcelas         enable row level security;
alter table historico        enable row level security;
alter table comprovantes     enable row level security;
alter table semanas_cobranca enable row level security;
alter table importacoes      enable row level security;

-- contas e polos: ver os seus; mudar polos só a coordenação
create policy ver on contas for select to authenticated using (eh_membro(id));
create policy ver on polos  for select to authenticated using (eh_membro(conta_id));
create policy coord on polos for all to authenticated using (eh_coord(conta_id)) with check (eh_coord(conta_id));

-- equipe: todos veem quem é da equipe; só a coordenação adiciona/edita/remove
create policy ver on membros for select to authenticated using (eh_membro(conta_id));
create policy coord_ins on membros for insert to authenticated with check (eh_coord(conta_id));
create policy coord_upd on membros for update to authenticated using (eh_coord(conta_id)) with check (eh_coord(conta_id));
create policy coord_del on membros for delete to authenticated using (eh_coord(conta_id));

-- períodos: todos veem e criam (a importação cria); datas e exclusão só coordenação
create policy ver on periodos for select to authenticated using (eh_membro(conta_id));
create policy criar on periodos for insert to authenticated with check (eh_membro(conta_id));
create policy coord_upd on periodos for update to authenticated using (eh_coord(conta_id)) with check (eh_coord(conta_id));
create policy coord_del on periodos for delete to authenticated using (eh_coord(conta_id));

-- alunos: a equipe vê quem está na ambientação; o financeiro vê todos
create policy ver on alunos for select to authenticated using (
  eh_fin(conta_id) or (eh_membro(conta_id) and exists (select 1 from ingressos i where i.aluno_id = alunos.id)));
create policy criar on alunos for insert to authenticated with check (eh_membro(conta_id));
create policy editar on alunos for update to authenticated using (eh_membro(conta_id)) with check (eh_membro(conta_id));
create policy coord_del on alunos for delete to authenticated using (eh_coord(conta_id));

-- ambientação
create policy ver on ingressos for select to authenticated using (eh_membro(conta_id));
create policy criar on ingressos for insert to authenticated with check (eh_membro(conta_id));
create policy editar on ingressos for update to authenticated using (eh_membro(conta_id)) with check (eh_membro(conta_id));
create policy coord_del on ingressos for delete to authenticated using (eh_coord(conta_id));

-- financeiro: só quem tem acesso ao financeiro
create policy fin on financeiro       for all to authenticated using (eh_fin(conta_id)) with check (eh_fin(conta_id));
create policy fin on parcelas         for all to authenticated using (eh_fin(conta_id)) with check (eh_fin(conta_id));
create policy fin on comprovantes     for all to authenticated using (eh_fin(conta_id)) with check (eh_fin(conta_id));
create policy fin on semanas_cobranca for all to authenticated using (eh_fin(conta_id)) with check (eh_fin(conta_id));

-- histórico: ver e acrescentar, conforme a área. Sem editar e sem apagar.
create policy ver on historico for select to authenticated using (
  (area = 'ambientacao' and eh_membro(conta_id)) or (area = 'financeiro' and eh_fin(conta_id)));
create policy criar on historico for insert to authenticated with check (
  por_email = auth_email() and
  ((area = 'ambientacao' and eh_membro(conta_id)) or (area = 'financeiro' and eh_fin(conta_id))));

-- importações: a lista de alunos todos veem; as do financeiro só o financeiro
create policy ver on importacoes for select to authenticated using (
  (tipo = 'lista' and eh_membro(conta_id)) or eh_fin(conta_id));
create policy criar on importacoes for insert to authenticated with check (
  (tipo = 'lista' and eh_membro(conta_id)) or eh_fin(conta_id));

-- Visitante sem login não vê nada
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage on all sequences in schema public to authenticated;

-- ---------------------------------------------------------------------
-- 4. VISÕES (o que o site lê)
-- ---------------------------------------------------------------------

create view v_ambientacao with (security_invoker = true) as
select i.id, i.conta_id, i.periodo_id, p.nivel, p.ano, p.modulo, p.inicio, p.fim,
       a.id as aluno_id, a.ra, a.nome, a.telefone, a.email, i.curso, i.modalidade,
       a.polo_id, po.nome as polo,
       i.entrada, i.contato, i.contato_em, i.contato_por, i.ambientado, i.retorno, i.obs,
       i.atualizado_em, i.atualizado_por,
       case when not i.contato then 0 when not i.ambientado then 1 else 2 end as etapa
from ingressos i
join periodos p on p.id = i.periodo_id
join alunos a   on a.id = i.aluno_id
left join polos po on po.id = a.polo_id
where i.arquivado_em is null;

create view v_financeiro with (security_invoker = true) as
select f.*, a.ra, a.nome, a.telefone, a.email, a.polo_id, po.nome as polo, po.nome_relatorio,
       coalesce(px.qtd, 0) as qtd, coalesce(px.valor, 0) as valor, px.venc_min, coalesce(px.lista, '') as parcelas
from financeiro f
join alunos a on a.id = f.aluno_id
left join polos po on po.id = a.polo_id
left join lateral (
  select count(*) as qtd, sum(valor) as valor, min(vencimento) as venc_min,
         string_agg(referencia, ' | ' order by ano, split_part(referencia,'/',1)::int) as lista
  from parcelas x where x.aluno_id = f.aluno_id
) px on true;

grant select on v_ambientacao, v_financeiro to authenticated;

-- ---------------------------------------------------------------------
-- 5. AÇÕES DO SITE (funções). Rodam com as permissões de quem chama:
--    as regras de acesso acima continuam valendo dentro delas.
-- ---------------------------------------------------------------------

-- "PELOTAS RS", "Pelotas", "pelotas  rs" -> "PELOTAS"
create function chave_polo(t text) returns text language sql immutable as $$
  select regexp_replace(regexp_replace(upper(btrim(coalesce(t,''))), '\s+', ' ', 'g'), '\s*(-\s*)?RS$', '')
$$;

-- Importar a lista de alunos novos (um ou vários períodos de uma vez).
-- grupos = [{nivel, ano, modulo, alunos:[{ra,nome,curso,tel,email,polo,modalidade}]}]
-- Regras de sempre: quem já existe não perde nada; só completa o que está vazio.
-- (security definer: a função grava por conta própria, mas só depois de conferir que a pessoa é da conta;
--  assim a tutora consegue cadastrar aluno novo mesmo que ele já exista só no financeiro)
create function importar_lista(p_conta uuid, p_grupos jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare g jsonb; x jsonb; v_per uuid; v_aluno uuid; v_polo uuid; ins boolean;
        n_novos int; n_exist int; res jsonb := '[]';
begin
  if not eh_membro(p_conta) then raise exception 'Seu e-mail não tem acesso a esta conta.'; end if;
  for g in select * from jsonb_array_elements(p_grupos) loop
    if g->>'nivel' not in ('grad','pos','tec','prof') then raise exception 'Tipo de curso inválido.'; end if;
    insert into periodos (conta_id, nivel, ano, modulo)
    values (p_conta, g->>'nivel', (g->>'ano')::int, (g->>'modulo')::int)
    on conflict (conta_id, nivel, ano, modulo) do nothing;
    select id into v_per from periodos where conta_id = p_conta and nivel = g->>'nivel'
       and ano = (g->>'ano')::int and modulo = (g->>'modulo')::int;
    n_novos := 0; n_exist := 0;
    for x in select * from jsonb_array_elements(g->'alunos') loop
      continue when coalesce(btrim(x->>'ra'),'') = '';
      select id into v_polo from polos where conta_id = p_conta and chave_polo(nome_relatorio) = chave_polo(x->>'polo');
      insert into alunos (conta_id, ra, nome, telefone, email, polo_id)
      values (p_conta, btrim(x->>'ra'), coalesce(x->>'nome',''), coalesce(x->>'tel',''), coalesce(x->>'email',''), v_polo)
      on conflict (conta_id, ra) do update set
        nome     = case when alunos.nome = '' then excluded.nome else alunos.nome end,
        telefone = case when alunos.telefone = '' then excluded.telefone else alunos.telefone end,
        email    = case when alunos.email = '' then excluded.email else alunos.email end,
        polo_id  = coalesce(alunos.polo_id, excluded.polo_id)
      returning id into v_aluno;
      insert into ingressos (conta_id, aluno_id, periodo_id, curso, modalidade)
      values (p_conta, v_aluno, v_per, coalesce(x->>'curso',''), nullif(x->>'modalidade',''))
      on conflict (aluno_id, periodo_id) do update set
        modalidade   = coalesce(excluded.modalidade, ingressos.modalidade),   -- vem da lista, pode corrigir
        arquivado_em = null
      returning (xmax = 0) into ins;
      if ins then n_novos := n_novos + 1; else n_exist := n_exist + 1; end if;
    end loop;
    res := res || jsonb_build_object('nivel', g->>'nivel', 'ano', (g->>'ano')::int, 'modulo', (g->>'modulo')::int,
                                     'novos', n_novos, 'ja_existiam', n_exist);
  end loop;
  insert into importacoes (conta_id, tipo, resumo, por_email) values (p_conta, 'lista', jsonb_build_object('grupos', res), auth_email());
  return res;
end $$;

-- Salvar a ficha da ambientação. Se outra pessoa já registrou o contato, não sobrescreve.
-- campos: {contato, contato_em, ambientado, retorno, obs}
create function salvar_ingresso(p_id uuid, p jsonb) returns jsonb
language plpgsql set search_path = public as $$
declare r ingressos; eu text; conflito boolean := false;
begin
  select * into r from ingressos where id = p_id for update;
  if not found then raise exception 'Ficha não encontrada (ou sem acesso).'; end if;
  eu := meu_nome(r.conta_id);
  if (p->>'contato')::boolean is true and r.contato and r.contato_por <> '' and r.contato_por <> eu then
    conflito := true; p := p - 'contato' - 'contato_em';
  end if;
  if p ? 'contato' then
    r.contato := (p->>'contato')::boolean;
    if r.contato then
      r.contato_por := eu;
      r.contato_em := coalesce(nullif(p->>'contato_em','')::date, r.contato_em, current_date);
    else
      r.contato_por := ''; r.contato_em := null;
    end if;
  elsif p ? 'contato_em' then
    r.contato_em := nullif(p->>'contato_em','')::date;
  end if;
  if p ? 'ambientado' then r.ambientado := (p->>'ambientado')::boolean; end if;
  if p ? 'retorno'    then r.retorno := nullif(p->>'retorno',''); end if;
  if p ? 'obs'        then r.obs := coalesce(p->>'obs',''); end if;
  update ingressos set contato = r.contato, contato_em = r.contato_em, contato_por = r.contato_por,
         ambientado = r.ambientado, retorno = r.retorno, obs = r.obs
  where id = p_id returning * into r;
  return to_jsonb(r) || jsonb_build_object('conflito', conflito);
end $$;

-- "Limpar período": arquiva as fichas (não apaga). Precisa digitar o nome do período.
create function arquivar_periodo(p_periodo uuid, p_confirmacao text) returns int
language plpgsql set search_path = public as $$
declare pe periodos; nome text; n int;
begin
  select * into pe from periodos where id = p_periodo;
  if not found or not eh_coord(pe.conta_id) then raise exception 'Apenas a coordenação pode limpar um período.'; end if;
  nome := case pe.nivel when 'grad' then '' else upper(pe.nivel) || '-' end || pe.ano || '-M' || pe.modulo;
  if p_confirmacao is distinct from nome then raise exception 'Confirmação incorreta. Digite exatamente %.', nome; end if;
  update ingressos set arquivado_em = now() where periodo_id = p_periodo and arquivado_em is null;
  get diagnostics n = row_count;
  return n;
end $$;

-- Preferências da própria pessoa (nome na mensagem, modelo, WhatsApp web/app, filtros).
-- Só mexe nas preferências: ninguém consegue se dar coordenação por aqui.
create function salvar_prefs(p_conta uuid, p jsonb) returns jsonb
language sql security definer set search_path = public as $$
  update membros set prefs = prefs || (p - 'coordenacao' - 'financeiro')
  where conta_id = p_conta and email = auth_email() and ativo
  returning prefs
$$;

-- Registrar um contato no histórico (ambientação ou financeiro) e marcar contato feito.
create function registrar_contato(p_aluno uuid, p_area text, p_meio text, p_texto text) returns void
language plpgsql set search_path = public as $$
declare c uuid; eu text;
begin
  select conta_id into c from alunos where id = p_aluno;
  if c is null then raise exception 'Aluno não encontrado (ou sem acesso).'; end if;
  p_texto := left(btrim(regexp_replace(coalesce(p_texto,''), '\s+', ' ', 'g')), 500);
  if p_texto = '' then raise exception 'Escreva o que foi conversado.'; end if;
  if p_meio not in ('WhatsApp','Ligação','E-mail','Presencial','Outro') then p_meio := 'Outro'; end if;
  eu := meu_nome(c);
  insert into historico (conta_id, aluno_id, area, tipo, meio, texto, por_nome, por_email)
  values (c, p_aluno, p_area, 'contato', p_meio, p_texto, eu, auth_email());
  if p_area = 'financeiro' then
    update financeiro set contato = true, contato_em = current_date, contato_por = eu where aluno_id = p_aluno;
  end if;
end $$;

-- Importar relatório de INADIMPLENTES de um polo.
-- alunos = [{ra,nome,situacao,curso,tel,email, parcelas:[{ref:'6/2026', valor:123.45, venc:'2026-06-10'}]}]
-- Status, promessa, contato e observações NUNCA mudam. Quem marca "Quitado" é a equipe.
create function importar_inadimplentes(p_polo uuid, p_alunos jsonb, p_polo_do_relatorio boolean, p_ano_ref text)
returns jsonb language plpgsql set search_path = public as $$
declare c uuid; x jsonb; v_aluno uuid; ins boolean; anos int[]; agora timestamptz := now();
        n_novos int := 0; n_atual int := 0; n_quit int := 0; st text;
begin
  select conta_id into c from polos where id = p_polo;
  if c is null or not eh_fin(c) then raise exception 'Sem acesso ao financeiro deste polo.'; end if;
  if p_ano_ref !~ '^\d{4}$' then p_ano_ref := null; end if;
  for x in select * from jsonb_array_elements(p_alunos) loop
    continue when coalesce(btrim(x->>'ra'),'') = '';
    insert into alunos (conta_id, ra, nome, telefone, email, polo_id)
    values (c, btrim(x->>'ra'), coalesce(x->>'nome',''), coalesce(x->>'tel',''), coalesce(x->>'email',''), p_polo)
    on conflict (conta_id, ra) do update set
      nome     = case when alunos.nome = '' then excluded.nome else alunos.nome end,
      telefone = case when alunos.telefone = '' then excluded.telefone else alunos.telefone end,
      email    = case when alunos.email = '' then excluded.email else alunos.email end,
      polo_id  = case when p_polo_do_relatorio or alunos.polo_id is null then excluded.polo_id else alunos.polo_id end
    returning id into v_aluno;
    insert into financeiro (aluno_id, conta_id, situacao, curso_codigo, tipo, entrada_em, visto_em)
    values (v_aluno, c, coalesce(x->>'situacao',''), coalesce(x->>'curso',''), tipo_do_curso(x->>'curso'), agora, agora)
    on conflict (aluno_id) do update set situacao = excluded.situacao, curso_codigo = excluded.curso_codigo,
      tipo = excluded.tipo, visto_em = agora
    returning (xmax = 0), status into ins, st;
    if ins then n_novos := n_novos + 1; else n_atual := n_atual + 1; if st = 'Quitado' then n_quit := n_quit + 1; end if; end if;
    -- Parcelas: relatório de um ano só troca as parcelas daquele ano (e dos anos que vieram nele)
    if p_ano_ref is null then
      delete from parcelas where aluno_id = v_aluno;
    else
      select array_agg(distinct split_part(e->>'ref','/',2)::int) || p_ano_ref::int into anos
      from jsonb_array_elements(coalesce(x->'parcelas','[]')) e;
      delete from parcelas where aluno_id = v_aluno and ano = any(anos);
    end if;
    insert into parcelas (conta_id, aluno_id, referencia, ano, valor, vencimento)
    select c, v_aluno, e->>'ref', split_part(e->>'ref','/',2)::int, coalesce((e->>'valor')::numeric,0), nullif(e->>'venc','')::date
    from jsonb_array_elements(coalesce(x->'parcelas','[]')) e;
  end loop;
  insert into importacoes (conta_id, polo_id, tipo, ano_ref, resumo, por_email)
  values (c, p_polo, 'inadimplentes', p_ano_ref, jsonb_build_object('novos', n_novos, 'atualizados', n_atual, 'quitados_no_relatorio', n_quit), auth_email());
  return jsonb_build_object('novos', n_novos, 'atualizados', n_atual, 'quitados_no_relatorio', n_quit, 'em', agora);
end $$;

create function tipo_do_curso(cod text) returns text language sql immutable as $$
  select case split_part(coalesce(cod,''),'_',1)
    when 'EGRAD' then 'Graduação' when 'EPOS' then 'Pós-graduação' when 'ETEC' then 'Técnico'
    when 'EPRO' then 'Profissionalizante' when 'ESPRE' then 'ESPRE' else 'Outros' end
$$;

-- Importar relatório de ADIMPLENTES: quem está em cobrança e aparece aqui vira "Quitado".
create function importar_adimplentes(p_conta uuid, p_ras text[]) returns jsonb
language plpgsql set search_path = public as $$
declare n_quit int; n_base int;
begin
  if not eh_fin(p_conta) then raise exception 'Sem acesso ao financeiro.'; end if;
  select count(*) into n_base from financeiro f join alunos a on a.id = f.aluno_id
   where f.conta_id = p_conta and a.ra = any(p_ras);
  with q as (
    update financeiro f set status = 'Quitado', quitado_em = current_date
    from alunos a where a.id = f.aluno_id and f.conta_id = p_conta and a.ra = any(p_ras) and f.status <> 'Quitado'
    returning f.aluno_id
  ), h as (
    insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
    select p_conta, aluno_id, 'financeiro', 'status', 'quitado pelo relatório de adimplentes', meu_nome(p_conta), auth_email() from q
    returning 1
  ) select count(*) into n_quit from h;
  insert into importacoes (conta_id, tipo, resumo, por_email)
  values (p_conta, 'adimplentes', jsonb_build_object('quitados', n_quit, 'na_base', n_base, 'total', coalesce(array_length(p_ras,1),0)), auth_email());
  return jsonb_build_object('quitados', n_quit, 'na_base', n_base, 'total', coalesce(array_length(p_ras,1),0));
end $$;

-- Salvar a ficha do financeiro. campos: {status, retorno_em, contato, contato_em, boleto, obs}
create function salvar_financeiro(p_aluno uuid, p jsonb) returns setof v_financeiro
language plpgsql set search_path = public as $$
declare f financeiro; eu text; txt text;
begin
  select * into f from financeiro where aluno_id = p_aluno for update;
  if not found then raise exception 'Aluno não encontrado no financeiro (ou sem acesso).'; end if;
  eu := meu_nome(f.conta_id);
  if p ? 'status' then
    if p->>'status' not in ('Em aberto','Promessa','Quitado') then raise exception 'Status inválido.'; end if;
    if p->>'status' <> f.status then
      f.status := p->>'status';
      f.quitado_em := case when f.status = 'Quitado' then current_date end;
      insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
      values (f.conta_id, p_aluno, 'financeiro', 'status', 'mudou o status para ' || f.status, eu, auth_email());
    end if;
  end if;
  if p ? 'retorno_em' then f.retorno_em := nullif(p->>'retorno_em','')::date; end if;
  if p ? 'obs' then f.obs := coalesce(p->>'obs',''); end if;
  if p ? 'contato' then
    f.contato := (p->>'contato')::boolean;
    if f.contato then
      f.contato_por := eu; f.contato_em := coalesce(nullif(p->>'contato_em','')::date, f.contato_em, current_date);
      insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
      values (f.conta_id, p_aluno, 'financeiro', 'contato', 'marcou contato feito', eu, auth_email());
    else f.contato_por := ''; f.contato_em := null; end if;
  elsif p ? 'contato_em' then f.contato_em := nullif(p->>'contato_em','')::date;
  end if;
  if p ? 'boleto' and (p->>'boleto')::boolean is distinct from f.boleto then
    f.boleto := (p->>'boleto')::boolean;
    if f.boleto then
      select coalesce(string_agg(referencia, ' | ' order by ano, split_part(referencia,'/',1)::int),'')
        into f.boleto_parcelas from parcelas where aluno_id = p_aluno;
      f.boleto_em := now(); f.boleto_por := eu; txt := 'boleto enviado';
    else
      f.boleto_em := null; f.boleto_por := ''; f.boleto_parcelas := ''; txt := 'desmarcou o envio do boleto';
    end if;
    insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
    values (f.conta_id, p_aluno, 'financeiro', 'boleto', txt, eu, auth_email());
  end if;
  update financeiro set status = f.status, quitado_em = f.quitado_em, retorno_em = f.retorno_em, obs = f.obs,
    contato = f.contato, contato_em = f.contato_em, contato_por = f.contato_por,
    boleto = f.boleto, boleto_em = f.boleto_em, boleto_por = f.boleto_por, boleto_parcelas = f.boleto_parcelas
  where aluno_id = p_aluno;
  return query select * from v_financeiro where aluno_id = p_aluno;
end $$;

-- 1234.5 -> "1.234,50" (formato brasileiro, sem depender da configuração do servidor)
create function reais(v numeric) returns text language sql immutable as $$
  select translate(to_char(v, 'FM999,999,990.00'), ',.', '.,')
$$;

-- Comprovante de pagamento (é o que conta na Semana de Cobrança)
create function registrar_comprovante(p_aluno uuid, p_valor numeric, p_pago_em date, p_quitar boolean, p_obs text, p_enviado_em timestamptz)
returns uuid language plpgsql set search_path = public as $$
declare a alunos; eu text; novo uuid;
begin
  select * into a from alunos where id = p_aluno;
  if not found or not eh_fin(a.conta_id) then raise exception 'Sem acesso ao financeiro.'; end if;
  p_valor := round(p_valor, 2);
  if p_valor is null or p_valor <= 0 then raise exception 'Informe o valor do comprovante.'; end if;
  eu := meu_nome(a.conta_id);
  p_obs := left(btrim(coalesce(p_obs,'')), 300);
  insert into comprovantes (conta_id, aluno_id, polo_id, valor, pago_em, enviado_em, obs, registrado_por)
  values (a.conta_id, p_aluno, a.polo_id, p_valor, coalesce(p_pago_em, current_date), coalesce(p_enviado_em, now()), p_obs, eu)
  returning id into novo;
  insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
  values (a.conta_id, p_aluno, 'financeiro', 'comprovante',
          'comprovante recebido R$ ' || reais(p_valor) || case when p_obs <> '' then ' · ' || p_obs else '' end,
          eu, auth_email());
  if p_quitar then perform salvar_financeiro(p_aluno, '{"status":"Quitado"}'); end if;
  return novo;
end $$;

-- Apagar comprovante lançado errado (fica registrado no histórico)
create function remover_comprovante(p_id uuid) returns boolean
language plpgsql set search_path = public as $$
declare cp comprovantes;
begin
  delete from comprovantes where id = p_id returning * into cp;
  if not found then return false; end if;
  insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
  values (cp.conta_id, cp.aluno_id, 'financeiro', 'comprovante',
          'apagou comprovante R$ ' || reais(cp.valor), meu_nome(cp.conta_id), auth_email());
  return true;
end $$;

-- As funções internas não são chamadas direto pelo site
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
