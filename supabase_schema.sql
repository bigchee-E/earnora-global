-- Earnora Global starter schema. Run in Supabase SQL Editor.
-- Member balances are derived from the ledger; clients cannot edit balances or award themselves money.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  country text,
  created_at timestamptz not null default now()
);

create table if not exists public.reward_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(12,2) not null,
  currency text not null default 'USD' check (currency = 'USD'),
  entry_type text not null check (entry_type in ('credit','debit','adjustment')),
  source text not null,
  external_reference text unique,
  status text not null default 'pending' check (status in ('pending','verified','reversed')),
  created_at timestamptz not null default now()
);

create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  currency text not null default 'USD' check (currency = 'USD'),
  method text not null check (method in ('paypal','bank_transfer','mobile_money')),
  status text not null default 'requested' check (status in ('requested','under_review','approved','paid','rejected')),
  created_at timestamptz not null default now()
);

create or replace function public.create_profile_for_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, full_name, country)
  values (new.id, new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'country')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile after insert on auth.users
for each row execute procedure public.create_profile_for_new_user();

alter table public.profiles enable row level security;
alter table public.reward_ledger enable row level security;
alter table public.withdrawal_requests enable row level security;

drop policy if exists "Members can read own profile" on public.profiles;
create policy "Members can read own profile" on public.profiles for select to authenticated using (auth.uid() = id);
drop policy if exists "Members can update own profile" on public.profiles;
create policy "Members can update own profile" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
drop policy if exists "Members can read own ledger" on public.reward_ledger;
create policy "Members can read own ledger" on public.reward_ledger for select to authenticated using (auth.uid() = user_id);
-- Intentionally no member insert/update/delete policy on reward_ledger.
drop policy if exists "Members can read own withdrawals" on public.withdrawal_requests;
create policy "Members can read own withdrawals" on public.withdrawal_requests for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Members can request own withdrawals" on public.withdrawal_requests;
create policy "Members can request own withdrawals" on public.withdrawal_requests for insert to authenticated with check (auth.uid() = user_id and status = 'requested');
