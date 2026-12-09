insert into public.profiles (user_id, display_name) values ('78dbfa37-a928-435c-b4f3-a8ded97ea74a', 'Scratch S9') on conflict (user_id) do nothing; select 'x' as s;
