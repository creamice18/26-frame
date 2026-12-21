-- Jalankan SEKALI di SQL Editor: tabel jadwal sesi
create table if not exists sessions(
 id uuid primary key default gen_random_uuid(),
 client_name text not null, phone text, type text default 'lainnya',
 session_date date not null, start_time text not null, end_time text not null,
 location text, price int default 0, pay text default 'belum', note text,
 status text default 'booked', created_at timestamptz default now());
alter table sessions enable row level security;
create policy admin_s on sessions for all to authenticated using(true) with check(true);
grant select,insert,update,delete on sessions to authenticated;
