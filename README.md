# Akemat Foundation

## Setup (5 langkah)

### 1. Jalankan schema di Supabase
- Buka Supabase Dashboard → SQL Editor → New Query
- Copy-paste seluruh isi file `schema.sql`
- Klik Run

### 2. Matikan konfirmasi email (untuk testing)
- Supabase Dashboard → Authentication → Providers → Email
- Matikan "Confirm email"

### 3. Isi config di index.html
Cari baris ini di index.html dan isi:
```
const SUPABASE_URL = 'https://PROJECT_ID_ANDA.supabase.co';
const SUPABASE_KEY = 'ANON_PUBLIC_KEY_ANDA_eyJ...';
```
Ambil nilai dari: Supabase Dashboard → Settings → API

### 4. Upload ke GitHub
- Upload index.html ke repo GitHub
- Aktifkan GitHub Pages (Settings → Pages → main → / root)

### 5. Selesai!
Website live dengan real database.

## File
- `index.html` — seluruh aplikasi
- `schema.sql` — jalankan sekali di Supabase SQL Editor
