-- Laine Partner Mode relay (Supabase / Postgres).
--
-- Zero-knowledge by design: the server stores only random identifiers, hashes and AES-256-GCM
-- ciphertext produced on the phone. It never receives a cycle date, symptom, mood, name or any
-- plaintext health field. Tables have RLS on with NO policies and no grants, so nothing can be
-- read or written directly; the only way in is the five SECURITY DEFINER functions below.
--
-- Setup: create a Supabase project, open SQL Editor, run this file once. Then add the project
-- URL and anon key as the GitHub secrets LAINE_RELAY_URL and LAINE_RELAY_ANON_KEY.
--
-- Honest limit: a 6-digit code has 1,000,000 values. Claims are capped (5 failed attempts delete
-- every pending pairing) and pairings live 10 minutes, but whoever operates this database could
-- try every code against a pending handshake during those 10 minutes. Run your own project.

create extension if not exists pgcrypto with schema extensions;

-- ---- Tables -------------------------------------------------------------------------------

create table if not exists public.partner_pairings (
  lookup      text primary key check (length(lookup) = 64),       -- SHA-256 of the code, hex
  blob        text not null check (length(blob) <= 4096),         -- handshake sealed with the code
  attempts    int  not null default 0,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default now() + interval '10 minutes'
);

create table if not exists public.partner_rooms (
  room_id          uuid primary key,
  ciphertext       text not null check (length(ciphertext) <= 32768), -- base64 AES-GCM blob
  nonce            text not null check (length(nonce) <= 64),
  updated_at       timestamptz not null default now(),
  write_token_hash text not null check (length(write_token_hash) = 64)
);

alter table public.partner_pairings enable row level security;
alter table public.partner_rooms    enable row level security;
revoke all on public.partner_pairings from anon, authenticated;
revoke all on public.partner_rooms    from anon, authenticated;

-- ---- RPCs ---------------------------------------------------------------------------------

create or replace function public.create_pairing(p_lookup text, p_blob text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  delete from partner_pairings where expires_at < now();
  if (select count(*) from partner_pairings) > 500 then
    raise exception 'busy';
  end if;
  insert into partner_pairings(lookup, blob) values (p_lookup, p_blob)
  on conflict (lookup) do update set blob = excluded.blob, attempts = 0,
    created_at = now(), expires_at = now() + interval '10 minutes';
  return true;
end $$;

-- Single use: returns the sealed handshake once and deletes it. A wrong code counts as a failed
-- attempt against every pending pairing; after 5, they are deleted.
create or replace function public.claim_pairing(p_lookup text)
returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v_blob text;
begin
  delete from partner_pairings where expires_at < now();
  delete from partner_pairings where lookup = p_lookup returning blob into v_blob;
  if v_blob is null then
    update partner_pairings set attempts = attempts + 1;
    delete from partner_pairings where attempts >= 5;
  end if;
  return v_blob;
end $$;

create or replace function public.push_partner_blob(p_room uuid, p_token text, p_ciphertext text, p_nonce text)
returns timestamptz
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text := encode(digest(decode(p_token, 'hex'), 'sha256'), 'hex');
  v_now  timestamptz := now();
begin
  insert into partner_rooms(room_id, ciphertext, nonce, updated_at, write_token_hash)
  values (p_room, p_ciphertext, p_nonce, v_now, v_hash)
  on conflict (room_id) do update
    set ciphertext = excluded.ciphertext, nonce = excluded.nonce, updated_at = v_now
    where partner_rooms.write_token_hash = v_hash;
  if not found then
    raise exception 'forbidden';
  end if;
  return v_now;
end $$;

create or replace function public.pull_partner_blob(p_room uuid)
returns table(ciphertext text, nonce text, updated_at timestamptz)
language sql security definer set search_path = public, extensions as $$
  select r.ciphertext, r.nonce, r.updated_at from partner_rooms r where r.room_id = p_room;
$$;

create or replace function public.revoke_partner_room(p_room uuid, p_token text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  delete from partner_rooms
  where room_id = p_room and write_token_hash = encode(digest(decode(p_token, 'hex'), 'sha256'), 'hex');
  return found;
end $$;

revoke all on function public.create_pairing(text, text)                     from public;
revoke all on function public.claim_pairing(text)                            from public;
revoke all on function public.push_partner_blob(uuid, text, text, text)      from public;
revoke all on function public.pull_partner_blob(uuid)                        from public;
revoke all on function public.revoke_partner_room(uuid, text)                from public;
grant execute on function public.create_pairing(text, text)                  to anon;
grant execute on function public.claim_pairing(text)                         to anon;
grant execute on function public.push_partner_blob(uuid, text, text, text)   to anon;
grant execute on function public.pull_partner_blob(uuid)                     to anon;
grant execute on function public.revoke_partner_room(uuid, text)             to anon;
