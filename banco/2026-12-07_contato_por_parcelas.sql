-- Contato feito e boleto enviado passam a valer para as parcelas que existiam na hora da marcação.
-- Parcela nova depois disso = precisa contatar/cobrar de novo (o site mostra desmarcado + "nova: 12/2026").
-- O histórico não muda.

alter table financeiro add column if not exists contato_parcelas text not null default '';

-- Contatos já marcados (nov/2026): ficam valendo para as parcelas atuais (último relatório: 17/11).
update financeiro f
   set contato_parcelas = coalesce((select string_agg(x.referencia, ' | ' order by x.ano, split_part(x.referencia,'/',1)::int)
                                      from parcelas x where x.aluno_id = f.aluno_id), '')
 where f.contato and f.contato_parcelas = '';

-- Mesma visão, com a coluna nova no fim.
create or replace view v_financeiro with (security_invoker = true) as
select f.aluno_id, f.conta_id, f.situacao, f.curso_codigo, f.tipo, f.status, f.retorno_em, f.contato, f.contato_em, f.contato_por,
       f.obs, f.quitado_em, f.boleto, f.boleto_em, f.boleto_por, f.boleto_parcelas, f.entrada_em, f.visto_em, f.atualizado_em, f.atualizado_por,
       a.ra, a.nome, a.telefone, a.email, a.polo_id, po.nome as polo, po.nome_relatorio,
       coalesce(px.qtd, 0) as qtd, coalesce(px.valor, 0) as valor, px.venc_min, coalesce(px.lista, '') as parcelas,
       f.contato_parcelas
from financeiro f
join alunos a on a.id = f.aluno_id
left join polos po on po.id = a.polo_id
left join lateral (
  select count(*) as qtd, sum(valor) as valor, min(vencimento) as venc_min,
         string_agg(referencia, ' | ' order by ano, split_part(referencia,'/',1)::int) as lista
  from parcelas x where x.aluno_id = f.aluno_id
) px on true;

create or replace function parcelas_atuais(p_aluno uuid) returns text language sql stable set search_path = public as $$
  select coalesce(string_agg(referencia, ' | ' order by ano, split_part(referencia,'/',1)::int), '') from parcelas where aluno_id = p_aluno
$$;

create or replace function registrar_contato(p_aluno uuid, p_area text, p_meio text, p_texto text) returns void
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
    update financeiro set contato = true, contato_em = current_date, contato_por = eu, contato_parcelas = parcelas_atuais(p_aluno)
    where aluno_id = p_aluno;
  end if;
end $$;

-- Salvar a ficha do financeiro. campos: {status, retorno_em, contato, contato_em, boleto, obs}
-- Marcar contato/boleto de novo (mesmo já marcado) atualiza as parcelas cobertas.
create or replace function salvar_financeiro(p_aluno uuid, p jsonb) returns setof v_financeiro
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
      f.contato_parcelas := parcelas_atuais(p_aluno);
      insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
      values (f.conta_id, p_aluno, 'financeiro', 'contato', 'marcou contato feito', eu, auth_email());
    else f.contato_por := ''; f.contato_em := null; f.contato_parcelas := ''; end if;
  elsif p ? 'contato_em' then f.contato_em := nullif(p->>'contato_em','')::date;
  end if;
  if p ? 'boleto' and ((p->>'boleto')::boolean or f.boleto) then
    f.boleto := (p->>'boleto')::boolean;
    if f.boleto then
      f.boleto_parcelas := parcelas_atuais(p_aluno);
      f.boleto_em := now(); f.boleto_por := eu; txt := 'boleto enviado';
    else
      f.boleto_em := null; f.boleto_por := ''; f.boleto_parcelas := ''; txt := 'desmarcou o envio do boleto';
    end if;
    insert into historico (conta_id, aluno_id, area, tipo, texto, por_nome, por_email)
    values (f.conta_id, p_aluno, 'financeiro', 'boleto', txt, eu, auth_email());
  end if;
  update financeiro set status = f.status, quitado_em = f.quitado_em, retorno_em = f.retorno_em, obs = f.obs,
    contato = f.contato, contato_em = f.contato_em, contato_por = f.contato_por, contato_parcelas = f.contato_parcelas,
    boleto = f.boleto, boleto_em = f.boleto_em, boleto_por = f.boleto_por, boleto_parcelas = f.boleto_parcelas
  where aluno_id = p_aluno;
  return query select * from v_financeiro where aluno_id = p_aluno;
end $$;

revoke execute on function parcelas_atuais(uuid) from public, anon;
grant execute on function parcelas_atuais(uuid) to authenticated;

-- Ajuste aplicado depois: contato feito no mesmo dia ou antes do boleto usa a foto do boleto (mais fiel que as parcelas de hoje).
update financeiro set contato_parcelas = boleto_parcelas
where contato and boleto and boleto_parcelas <> '' and contato_em is not null and contato_em <= (boleto_em at time zone 'America/Sao_Paulo')::date
  and contato_parcelas <> boleto_parcelas;
