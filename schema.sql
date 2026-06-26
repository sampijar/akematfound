-- ════════════════════════════════════════════
-- AKEMAT FOUNDATION — Supabase SQL Schema
-- Jalankan di: Supabase Dashboard → SQL Editor → New Query
-- ════════════════════════════════════════════

-- ── 1. PROFILES (extends auth.users) ──────────
create table public.profiles (
  id              uuid references auth.users(id) on delete cascade primary key,
  role            text not null check (role in ('patient','nurse','donor','proposer')),
  first_name      text not null,
  last_name       text,
  phone           text,
  city            text,
  avatar_emoji    text default '👤',
  created_at      timestamptz default now(),

  -- Khusus perawat
  spec            text,
  education       text,
  experience_years int default 0,
  str_number      text,
  sip_number      text,
  price_per_visit  int default 200000,
  is_available    boolean default true,
  rating          numeric(3,2) default 0,
  review_count    int default 0,
  emoji           text default '👩‍⚕️',

  -- Khusus pengaju
  org_name        text,
  org_category    text,
  bank_info       text
);

-- Aktifkan Row Level Security
alter table public.profiles enable row level security;

-- Policy: siapa pun bisa lihat profil (untuk cari perawat)
create policy "profiles_public_read" on public.profiles
  for select using (true);

-- Policy: user hanya bisa edit profil sendiri
create policy "profiles_own_write" on public.profiles
  for all using (auth.uid() = id);

-- Trigger: otomatis buat profil saat user baru daftar
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer as $$
begin
  insert into public.profiles (
    id, role, first_name, last_name, phone, city,
    spec, education, experience_years, str_number, sip_number,
    price_per_visit, is_available, emoji,
    org_name, org_category, bank_info
  ) values (
    new.id,
    coalesce(new.raw_user_meta_data->>'role', 'patient'),
    coalesce(new.raw_user_meta_data->>'first_name', ''),
    coalesce(new.raw_user_meta_data->>'last_name', ''),
    coalesce(new.raw_user_meta_data->>'phone', ''),
    coalesce(new.raw_user_meta_data->>'city', ''),
    coalesce(new.raw_user_meta_data->>'spec', null),
    coalesce(new.raw_user_meta_data->>'education', null),
    coalesce((new.raw_user_meta_data->>'experience_years')::int, 0),
    coalesce(new.raw_user_meta_data->>'str_number', null),
    coalesce(new.raw_user_meta_data->>'sip_number', null),
    coalesce((new.raw_user_meta_data->>'price_per_visit')::int, 200000),
    coalesce((new.raw_user_meta_data->>'is_available')::boolean, true),
    coalesce(new.raw_user_meta_data->>'emoji', '👩‍⚕️'),
    coalesce(new.raw_user_meta_data->>'org_name', null),
    coalesce(new.raw_user_meta_data->>'org_category', null),
    coalesce(new.raw_user_meta_data->>'bank_info', null)
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();


-- ── 2. PROJECTS ───────────────────────────────
create table public.projects (
  id              uuid default gen_random_uuid() primary key,
  proposer_id     uuid references public.profiles(id) on delete set null,
  title           text not null,
  description     text,
  emoji           text default '📋',
  category        text,
  target_amount   bigint not null default 1000000,
  raised_amount   bigint default 0,
  donor_count     int default 0,
  days_left       int default 30,
  bank_info       text,
  status          text default 'review' check (status in ('review','active','completed','rejected')),
  created_at      timestamptz default now()
);

alter table public.projects enable row level security;

-- Semua orang bisa baca project aktif
create policy "projects_public_read" on public.projects
  for select using (status = 'active' or auth.uid() = proposer_id);

-- Pengaju hanya bisa insert/update project sendiri
create policy "projects_proposer_write" on public.projects
  for insert with check (auth.uid() = proposer_id);

create policy "projects_proposer_update" on public.projects
  for update using (auth.uid() = proposer_id);


-- ── 3. BOOKINGS ───────────────────────────────
create table public.bookings (
  id              uuid default gen_random_uuid() primary key,
  patient_id      uuid references public.profiles(id) on delete cascade,
  nurse_id        uuid references public.profiles(id) on delete cascade,
  service         text not null,
  visit_date      date not null,
  visit_time      text not null,
  note            text,
  status          text default 'pending' check (status in ('pending','confirmed','completed','cancelled')),
  created_at      timestamptz default now()
);

alter table public.bookings enable row level security;

-- Pasien bisa lihat booking sendiri
create policy "bookings_patient_read" on public.bookings
  for select using (auth.uid() = patient_id or auth.uid() = nurse_id);

-- Pasien bisa buat booking
create policy "bookings_patient_insert" on public.bookings
  for insert with check (auth.uid() = patient_id);

-- Perawat bisa update status
create policy "bookings_nurse_update" on public.bookings
  for update using (auth.uid() = nurse_id or auth.uid() = patient_id);


-- ── 4. DONATIONS ──────────────────────────────
create table public.donations (
  id              uuid default gen_random_uuid() primary key,
  user_id         uuid references public.profiles(id) on delete set null,
  project_id      uuid references public.projects(id) on delete cascade,
  amount          bigint not null,
  payment_method  text,
  is_anonymous    boolean default false,
  status          text default 'pending' check (status in ('pending','verified','failed')),
  created_at      timestamptz default now()
);

alter table public.donations enable row level security;

-- User bisa lihat donasi sendiri
create policy "donations_own_read" on public.donations
  for select using (auth.uid() = user_id);

-- Pengaju bisa lihat donasi masuk untuk project mereka
create policy "donations_proposer_read" on public.donations
  for select using (
    exists (
      select 1 from public.projects p
      where p.id = donations.project_id and p.proposer_id = auth.uid()
    )
  );

-- User bisa insert donasi
create policy "donations_insert" on public.donations
  for insert with check (auth.uid() = user_id);

-- Fungsi: update raised_amount & donor_count otomatis saat donasi verified
create or replace function public.update_project_on_donation()
returns trigger language plpgsql security definer as $$
begin
  if NEW.status = 'verified' and (OLD.status is null or OLD.status <> 'verified') then
    update public.projects
    set raised_amount = raised_amount + NEW.amount,
        donor_count   = donor_count + 1
    where id = NEW.project_id;
  end if;
  return NEW;
end;
$$;

create trigger on_donation_verified
  after insert or update on public.donations
  for each row execute procedure public.update_project_on_donation();


-- ── 5. SEED DATA — Project dummy aktif ───────
-- Ganti proposer_id dengan UUID admin Anda jika perlu
-- Untuk sekarang biarkan null, tetap tampil di publik

insert into public.projects (title, description, emoji, category, target_amount, raised_amount, donor_count, days_left, status) values
  ('Perawatan Lansia Dhuafa Bogor',       'Memberikan layanan perawat gratis bagi lansia kurang mampu di wilayah Bogor.',      '👴', 'Lansia',      15000000,  9800000, 134, 18, 'active'),
  ('Bantuan Pasca Operasi Keluarga Miskin','Mendanai perawat untuk merawat pasien pasca operasi dari keluarga pra-sejahtera.', '🏥', 'Medis',       20000000, 14500000, 208, 25, 'active'),
  ('Program Ibu Sehat Indonesia',          'Perawatan ibu hamil dan pasca melahirkan bagi keluarga tidak mampu.',              '👶', 'Ibu & Bayi',  25000000,  8200000,  97, 40, 'active'),
  ('Pelatihan 50 Perawat Desa',            'Melatih 50 tenaga kesehatan lokal menjadi perawat komunitas terverifikasi.',       '📚', 'Pendidikan',  30000000, 22000000, 315, 12, 'active'),
  ('Alat Medis Darurat Komunitas',         'Pengadaan oksimeter dan tensi meter untuk 20 pos kesehatan komunitas.',            '🩺', 'Alat',        12000000, 11200000, 420,  5, 'active'),
  ('Rehabilitasi Stroke Tanpa Biaya',      'Layanan fisioterapi gratis bagi penyintas stroke dari keluarga tidak mampu.',      '💪', 'Rehabilitasi',18000000,  5600000,  71, 55, 'active');


-- ════════════════════════════════════════════
-- SELESAI! Sekarang pergi ke:
-- Authentication → Email Templates (opsional: matikan konfirmasi email)
-- Authentication → Settings → disable "Confirm email" untuk testing
-- ════════════════════════════════════════════
