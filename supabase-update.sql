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
