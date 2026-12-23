-- Product image storage for the Buyzo admin and approved shopkeepers.
-- Product photos are public to display in the catalogue; upload/manage access is restricted.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images', 'product-images', true, 5242880, array['image/jpeg','image/png','image/webp','image/gif'])
on conflict (id) do update set
  public = true,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif'];

drop policy if exists "Public can view product images" on storage.objects;
create policy "Public can view product images"
on storage.objects for select to anon, authenticated
using (bucket_id = 'product-images');

drop policy if exists "Admins and approved sellers upload product images" on storage.objects;
create policy "Admins and approved sellers upload product images"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'product-images'
  and (
    (select private.is_admin())
    or exists (
      select 1 from public.shops s
      where s.owner_id = (select auth.uid()) and s.status = 'approved'
    )
  )
);

drop policy if exists "Admins and approved sellers update product images" on storage.objects;
create policy "Admins and approved sellers update product images"
on storage.objects for update to authenticated
using (
  bucket_id = 'product-images'
  and (
    (select private.is_admin())
    or exists (
      select 1 from public.shops s
      where s.owner_id = (select auth.uid()) and s.status = 'approved'
    )
  )
)
with check (
  bucket_id = 'product-images'
  and (
    (select private.is_admin())
    or exists (
      select 1 from public.shops s
      where s.owner_id = (select auth.uid()) and s.status = 'approved'
    )
  )
);

drop policy if exists "Admins and approved sellers delete product images" on storage.objects;
create policy "Admins and approved sellers delete product images"
on storage.objects for delete to authenticated
using (
  bucket_id = 'product-images'
  and (
    (select private.is_admin())
    or exists (
      select 1 from public.shops s
      where s.owner_id = (select auth.uid()) and s.status = 'approved'
    )
  )
);
