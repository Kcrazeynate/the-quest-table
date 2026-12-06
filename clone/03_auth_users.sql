-- fake users, password CloneTest123! (clone only)
insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','b9544048-5add-48bf-b465-24cd339c5bb0','authenticated','authenticated','clone-nathan@example.com',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{"provider":"email","providers":["email"]}','{}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('b9544048-5add-48bf-b465-24cd339c5bb0','b9544048-5add-48bf-b465-24cd339c5bb0',jsonb_build_object('sub','b9544048-5add-48bf-b465-24cd339c5bb0','email','clone-nathan@example.com','email_verified',true),'email',now(),now(),now())
on conflict do nothing;
insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','3872e26d-70db-400d-a1cc-126d91e80654','authenticated','authenticated','clone-angela@example.com',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{"provider":"email","providers":["email"]}','{}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('3872e26d-70db-400d-a1cc-126d91e80654','3872e26d-70db-400d-a1cc-126d91e80654',jsonb_build_object('sub','3872e26d-70db-400d-a1cc-126d91e80654','email','clone-angela@example.com','email_verified',true),'email',now(),now(),now())
on conflict do nothing;
insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','91918c14-5d6c-4891-b111-4883b56329e7','authenticated','authenticated','clone-rick@example.com',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{"provider":"email","providers":["email"]}','{}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('91918c14-5d6c-4891-b111-4883b56329e7','91918c14-5d6c-4891-b111-4883b56329e7',jsonb_build_object('sub','91918c14-5d6c-4891-b111-4883b56329e7','email','clone-rick@example.com','email_verified',true),'email',now(),now(),now())
on conflict do nothing;
