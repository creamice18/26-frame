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
