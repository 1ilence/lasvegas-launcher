-- Nightcrawler: "mirando ahora". Pegar todo en Supabase → SQL Editor → Run. Se puede correr de nuevo sin problema.
-- Anónimo: sin cookies y sin IPs. Cada pestaña manda un "latido" por minuto con un id al azar; se cuentan las
-- pestañas que latieron en los últimos 2 minutos. La IP solo se usa para un hash que cambia cada día (no se guarda),
-- y con eso una misma conexión suma como mucho 5. Solo cuentan los latidos que vienen de la página publicada.

create schema if not exists privado;
revoke all on schema privado from public, anon, authenticated;

create table if not exists privado.ajustes (clave text primary key, valor text not null);
insert into privado.ajustes (clave, valor) values ('sal', encode(extensions.gen_random_bytes(16), 'hex')) on conflict do nothing;

create table if not exists privado.vivos (
  sid text primary key check (sid ~ '^[a-z0-9]{16,40}$'),
  ip_hash text,
  visto timestamptz not null default now()
);
alter table privado.ajustes enable row level security;
alter table privado.vivos enable row level security;
create index if not exists vivos_visto on privado.vivos (visto);
create index if not exists vivos_ip on privado.vivos (ip_hash, visto);

create or replace function privado.hash_ip() returns text
language plpgsql stable security definer set search_path = '' as $$
declare hdr json; ip text; sal text;
begin
  hdr := nullif(current_setting('request.headers', true), '')::json;
  ip := btrim(split_part(coalesce(hdr ->> 'cf-connecting-ip', hdr ->> 'x-real-ip', hdr ->> 'x-forwarded-for', ''), ',', 1));
  if ip = '' then return null; end if;
  select valor into sal from privado.ajustes where clave = 'sal';
  return encode(extensions.digest(ip || '|' || current_date::text || '|' || coalesce(sal, ''), 'sha256'), 'hex');
end $$;

create or replace function public.latido(p_sid text) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare hdr json; h text;
begin
  hdr := nullif(current_setting('request.headers', true), '')::json;
  if coalesce(hdr ->> 'origin', '') = 'https://1ilence.github.io' and p_sid ~ '^[a-z0-9]{16,40}$' then
    h := privado.hash_ip();
    if exists (select 1 from privado.vivos where sid = p_sid)
       or h is null
       or (select count(*) from privado.vivos where ip_hash = h and visto > now() - interval '2 minutes') < 5 then
      insert into privado.vivos (sid, ip_hash, visto) values (p_sid, h, now())
        on conflict (sid) do update set visto = now(), ip_hash = excluded.ip_hash;
    end if;
  end if;
  delete from privado.vivos where visto < now() - interval '10 minutes';
  return (select count(*)::int from privado.vivos where visto > now() - interval '2 minutes');
end $$;

revoke all on function privado.hash_ip() from public, anon, authenticated;
revoke all on function public.latido(text) from public;
grant execute on function public.latido(text) to anon, authenticated;
