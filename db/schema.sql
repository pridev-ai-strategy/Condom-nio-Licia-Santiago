-- Agenda online do portal (Neon Postgres + Data API).
-- Qualquer pessoa (papel "anonymous" da Data API) pode ver, criar e cancelar reservas.
-- Ninguém pelo site consegue apagar ou editar: cancelar só muda o status, e a reserva fica no histórico.

create table if not exists reservas (
  id            bigint generated always as identity primary key,
  data          date not null,
  inicio        time not null,
  fim           time not null,
  espaco        text not null check (espaco in ('Salão de Festas','Quiosque maior','Quiosque menor','Outro')),
  quem          text not null check (length(btrim(quem)) between 1 and 80),
  obs           text not null default '' check (length(obs) <= 200),
  criada_em     timestamptz not null default now(),
  status        text not null default 'ativa' check (status in ('ativa','cancelada')),
  cancelada_em  timestamptz,
  cancelada_por text check (length(cancelada_por) <= 80),
  motivo        text check (length(motivo) <= 200),
  check (fim > inicio)
);

-- Impede duas reservas ativas no mesmo espaço e horário (exceto "Outro").
create or replace function checa_conflito() returns trigger language plpgsql as $$
begin
  if new.espaco <> 'Outro' and exists (
    select 1 from reservas r
    where r.status = 'ativa' and r.espaco = new.espaco and r.data = new.data
      and new.inicio < r.fim and r.inicio < new.fim and r.id is distinct from new.id
  ) then
    raise exception 'Este espaço já está reservado nesse horário (conflito).';
  end if;
  return new;
end $$;
drop trigger if exists reservas_conflito on reservas;
create trigger reservas_conflito before insert on reservas
  for each row execute function checa_conflito();

-- Cancelar: move para o histórico (status = cancelada), guardando quem, quando e o motivo.
create or replace function cancelar_reserva(p_id bigint, p_quem text, p_motivo text default '')
returns boolean language sql security definer set search_path = public as $$
  update reservas
     set status = 'cancelada', cancelada_em = now(),
         cancelada_por = left(btrim(p_quem), 80), motivo = left(btrim(coalesce(p_motivo,'')), 200)
   where id = p_id and status = 'ativa' and length(btrim(coalesce(p_quem,''))) > 0
  returning true;
$$;

alter table reservas enable row level security;
drop policy if exists ver on reservas;
create policy ver on reservas for select to anonymous using (true);
drop policy if exists criar on reservas;
create policy criar on reservas for insert to anonymous
  with check (status = 'ativa' and cancelada_em is null and cancelada_por is null and motivo is null);

grant usage on schema public to anonymous;
grant select on reservas to anonymous;
grant insert (data, inicio, fim, espaco, quem, obs) on reservas to anonymous;
revoke execute on function cancelar_reserva(bigint, text, text) from public;
grant execute on function cancelar_reserva(bigint, text, text) to anonymous;
