select column_name, data_type, column_default from information_schema.columns where table_schema='public' and table_name='characters' order by ordinal_position;
