create extension if not exists pgcrypto;
create table galleries(
 id uuid primary key default gen_random_uuid(),
 slug text unique not null, client_name text not null, title text not null,
 pin text not null check (pin ~ '^[0-9]{4,6}$'),
 plan text not null default 'basic' check (plan in ('basic','premium')),
 max_selection int generated always as (case when plan='premium' then 30 else 20 end) stored,
 status text not null default 'pending' check (status in ('pending','submitted')),
 created_at timestamptz default now());
create table photos(
 id uuid primary key default gen_random_uuid(),
 gallery_id uuid not null references galleries(id) on delete cascade,
 file_name text not null, storage_path text not null,
 is_selected boolean not null default false, edit_note text,
 created_at timestamptz default now());
create index on photos(gallery_id);
create function enforce_quota() returns trigger language plpgsql as $$
begin
 if new.is_selected and (select count(*) from photos where gallery_id=new.gallery_id and is_selected and id<>new.id)
  >= (select max_selection from galleries where id=new.gallery_id) then raise exception 'Kuota pilihan penuh'; end if;
 return new; end $$;
create trigger quota before insert or update on photos for each row execute function enforce_quota();
alter table galleries enable row level security; alter table photos enable row level security;
create policy admin_g on galleries for all to authenticated using(true) with check(true);
create policy admin_p on photos for all to authenticated using(true) with check(true);

create function client_open(p_slug text,p_pin text) returns json language plpgsql security definer set search_path=public as $$
declare g galleries;
begin select * into g from galleries where slug=p_slug and pin=p_pin;
 if not found then return null; end if;
 return json_build_object('id',g.id,'slug',g.slug,'client_name',g.client_name,'title',g.title,'plan',g.plan,'status',g.status,
  'photos',coalesce((select json_agg(json_build_object('id',p.id,'file_name',p.file_name,'storage_path',p.storage_path,'is_selected',p.is_selected,'edit_note',p.edit_note)) from photos p where p.gallery_id=g.id),'[]'::json));
end $$;
create function client_toggle(p_slug text,p_pin text,p_photo uuid,p_selected boolean) returns void language plpgsql security definer set search_path=public as $$
declare g galleries;
begin select * into g from galleries where slug=p_slug and pin=p_pin and status='pending';
 if not found then raise exception 'Akses ditolak'; end if;
 update photos set is_selected=p_selected where id=p_photo and gallery_id=g.id; end $$;
create function client_note(p_slug text,p_pin text,p_photo uuid,p_note text) returns void language plpgsql security definer set search_path=public as $$
declare g galleries;
begin select * into g from galleries where slug=p_slug and pin=p_pin and status='pending';
 if not found then raise exception 'Akses ditolak'; end if;
 update photos set edit_note=left(p_note,500) where id=p_photo and gallery_id=g.id; end $$;
create function client_submit(p_slug text,p_pin text) returns void language plpgsql security definer set search_path=public as $$
begin update galleries set status='submitted' where slug=p_slug and pin=p_pin and status='pending';
 if not found then raise exception 'Akses ditolak'; end if; end $$;
grant execute on function client_open(text,text),client_toggle(text,text,uuid,boolean),client_note(text,text,uuid,text),client_submit(text,text) to anon;

insert into storage.buckets(id,name,public) values('previews','previews',true);
create policy up_prev on storage.objects for insert to authenticated with check(bucket_id='previews');
create policy del_prev on storage.objects for delete to authenticated using(bucket_id='previews');

-- Wajib karena "Grant API access to new tables automatically" tidak dicentang:
grant select,insert,update,delete on galleries,photos to authenticated;

-- Jalankan SEKALI di SQL Editor (untuk waktu selesai sesi)
alter table galleries add column if not exists submitted_at timestamptz;
update galleries set submitted_at=now() where status='submitted' and submitted_at is null;
create or replace function client_submit(p_slug text,p_pin text) returns void language plpgsql security definer set search_path=public as $$
begin update galleries set status='submitted',submitted_at=now() where slug=p_slug and pin=p_pin and status='pending';
 if not found then raise exception 'Akses ditolak'; end if; end $$;
create or replace function clear_submitted() returns trigger language plpgsql as $$
begin if new.status='pending' then new.submitted_at=null; end if; return new; end $$;
drop trigger if exists clr on galleries;
create trigger clr before update on galleries for each row execute function clear_submitted();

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

-- Jalankan SEKALI di SQL Editor: batasi tebakan PIN (5x salah = kunci 10 menit per galeri)
alter table galleries add column if not exists submitted_at timestamptz;
create table if not exists pin_attempts(slug text primary key, fails int not null default 0, first_at timestamptz not null default now());
alter table pin_attempts enable row level security;
create or replace function auth_gallery(p_slug text,p_pin text) returns galleries language plpgsql security definer set search_path=public as $$
declare g galleries; a pin_attempts;
begin
 select * into a from pin_attempts where slug=p_slug;
 if found and a.fails>=5 and a.first_at>now()-interval '10 minutes' then raise exception 'terkunci'; end if;
 select * into g from galleries where slug=p_slug and pin=p_pin;
 if found then delete from pin_attempts where slug=p_slug; return g; end if;
 insert into pin_attempts(slug,fails,first_at) values(p_slug,1,now()) on conflict(slug) do update set
  fails=case when pin_attempts.first_at<now()-interval '10 minutes' then 1 else pin_attempts.fails+1 end,
  first_at=case when pin_attempts.first_at<now()-interval '10 minutes' then now() else pin_attempts.first_at end;
 return null;
end $$;
revoke all on function auth_gallery(text,text) from public,anon,authenticated;
drop function if exists client_open(text,text);drop function if exists client_toggle(text,text,uuid,boolean);
drop function if exists client_note(text,text,uuid,text);drop function if exists client_submit(text,text);
create function client_open(p_slug text,p_pin text) returns json language plpgsql security definer set search_path=public as $$
declare g galleries;
begin g:=auth_gallery(p_slug,p_pin); if g.id is null then return null; end if;
 return json_build_object('id',g.id,'slug',g.slug,'client_name',g.client_name,'title',g.title,'plan',g.plan,'status',g.status,
  'photos',coalesce((select json_agg(json_build_object('id',p.id,'file_name',p.file_name,'storage_path',p.storage_path,'is_selected',p.is_selected,'edit_note',p.edit_note)) from photos p where p.gallery_id=g.id),'[]'::json));
end $$;
create function client_toggle(p_slug text,p_pin text,p_photo uuid,p_selected boolean) returns boolean language plpgsql security definer set search_path=public as $$
declare g galleries;
begin g:=auth_gallery(p_slug,p_pin); if g.id is null or g.status<>'pending' then return false; end if;
 update photos set is_selected=p_selected where id=p_photo and gallery_id=g.id; return true; end $$;
create function client_note(p_slug text,p_pin text,p_photo uuid,p_note text) returns boolean language plpgsql security definer set search_path=public as $$
declare g galleries;
begin g:=auth_gallery(p_slug,p_pin); if g.id is null or g.status<>'pending' then return false; end if;
 update photos set edit_note=left(p_note,500) where id=p_photo and gallery_id=g.id; return true; end $$;
create function client_submit(p_slug text,p_pin text) returns boolean language plpgsql security definer set search_path=public as $$
declare g galleries;
begin g:=auth_gallery(p_slug,p_pin); if g.id is null or g.status<>'pending' then return false; end if;
 update galleries set status='submitted',submitted_at=now() where id=g.id; return true; end $$;
grant execute on function client_open(text,text),client_toggle(text,text,uuid,boolean),client_note(text,text,uuid,text),client_submit(text,text) to anon;
