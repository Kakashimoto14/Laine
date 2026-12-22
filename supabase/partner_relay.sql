-- Laine Partner Mode relay (Supabase / Postgres).
--
-- Zero-knowledge by design: the server stores only random identifiers, hashes and AES-256-GCM
-- ciphertext produced on the phone. It never receives a cycle date, symptom, mood, name or any
-- plaintext health field. Tables have RLS on with NO policies and no grants, so nothing can be
-- read or written directly; the only way in is the five SECURITY DEFINER functions below.
--
-- Setup: create a Supabase project, open SQL Editor, run this file once (safe to re-run when
-- upgrading from v0.7.1). Then add the project URL and anon key as the GitHub secrets
-- LAINE_RELAY_URL and LAINE_RELAY_ANON_KEY.
--
-- v0.7.2 security hardening:
--  - Invite secrets carry 128 bits of entropy (26-char Crockford Base32), making offline
--    brute-force of pending handshakes infeasible even for the database operator.
--  - Removed the global failed-claim wipe in claim_pairing (which allowed an unauthenticated
--    caller to DoS all pending pairings across all users with 5 bogus calls).
--  - create_pairing refuses to overwrite an existing lookup (ON CONFLICT DO NOTHING).
--  - partner_rooms carry a 30-day rolling TTL (refreshed on authenticated push) so abandoned
--    rooms are purged automatically.
--  - Hex token format is validated before decode() in push/revoke RPCs.

create extension if not exists pgcrypto with schema extensions;

-- ---- Tables -------------------------------------------------------------------------------

create table if not exists public.partner_pairings (
  lookup      text primary key check (length(lookup) = 64),       -- HMAC-SHA256 of the invite secret, hex
  blob        text not null check (length(blob) <= 4096),         -- handshake sealed with HKDF-SHA256 + AES-256-GCM
  attempts    int  not null default 0,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default now() + interval '10 minutes'
);

create table if not exists public.partner_rooms (
  room_id          uuid primary key,
  ciphertext       text not null check (length(ciphertext) <= 32768), -- base64 AES-GCM blob
  nonce            text not null check (length(nonce) <= 64),
  updated_at       timestamptz not null default now(),
  expires_at       timestamptz not null default now() + interval '30 days',
  write_token_hash text not null check (length(write_token_hash) = 64)
);

-- Safe migration for existing v0.7.1 deployments.
alter table public.partner_rooms
  add column if not exists expires_at timestamptz not null default now() + interval '30 days';

alter table public.partner_pairings enable row level security;
alter table public.partner_rooms    enable row level security;
revoke all on public.partner_pairings from anon, authenticated;
revoke all on public.partner_rooms    from anon, authenticated;

-- ---- RPCs ---------------------------------------------------------------------------------

create or replace function public.create_pairing(p_lookup text, p_blob text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_lookup is null or length(p_lookup) <> 64 or p_lookup !~ '^[0-9a-f]+$' then
    raise exception 'invalid_lookup';
  end if;
  delete from partner_pairings where expires_at < now();
  if (select count(*) from partner_pairings) > 500 then
    raise exception 'busy';
  end if;
  insert into partner_pairings(lookup, blob) values (p_lookup, p_blob)
  on conflict (lookup) do nothing;
  return found;
end $$;

-- Single use: returns the sealed handshake once and deletes it.
create or replace function public.claim_pairing(p_lookup text)
returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v_blob text;
begin
  if p_lookup is null or length(p_lookup) <> 64 or p_lookup !~ '^[0-9a-f]+$' then
    return null;
  end if;
  delete from partner_pairings where expires_at < now();
  delete from partner_pairings where lookup = p_lookup returning blob into v_blob;
  return v_blob;
end $$;

create or replace function public.push_partner_blob(p_room uuid, p_token text, p_ciphertext text, p_nonce text)
returns timestamptz
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text;
  v_now  timestamptz := now();
begin
  if p_token is null or length(p_token) <> 64 or p_token !~ '^[0-9a-f]+$' then
    raise exception 'forbidden';
  end if;
  v_hash := encode(digest(decode(p_token, 'hex'), 'sha256'), 'hex');
  delete from partner_rooms where expires_at < v_now;
  insert into partner_rooms(room_id, ciphertext, nonce, updated_at, expires_at, write_token_hash)
  values (p_room, p_ciphertext, p_nonce, v_now, v_now + interval '30 days', v_hash)
  on conflict (room_id) do update
    set ciphertext = excluded.ciphertext,
        nonce      = excluded.nonce,
        updated_at = v_now,
        expires_at = v_now + interval '30 days'
    where partner_rooms.write_token_hash = v_hash;
  if not found then
    raise exception 'forbidden';
  end if;
  return v_now;
end $$;

create or replace function public.pull_partner_blob(p_room uuid)
returns table(ciphertext text, nonce text, updated_at timestamptz)
language sql security definer set search_path = public, extensions as $$
  select r.ciphertext, r.nonce, r.updated_at
  from partner_rooms r
  where r.room_id = p_room and r.expires_at >= now();
$$;

create or replace function public.revoke_partner_room(p_room uuid, p_token text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_token is null or length(p_token) <> 64 or p_token !~ '^[0-9a-f]+$' then
    return false;
  end if;
  delete from partner_rooms where expires_at < now();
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

-- Laine has no signed-in users: only the anon key calls the relay (applied live 2026-12-22).
revoke execute on function public.create_pairing(text, text)                from authenticated;
revoke execute on function public.claim_pairing(text)                       from authenticated;
revoke execute on function public.push_partner_blob(uuid, text, text, text) from authenticated;
revoke execute on function public.pull_partner_blob(uuid)                   from authenticated;
revoke execute on function public.revoke_partner_room(uuid, text)           from authenticated;
