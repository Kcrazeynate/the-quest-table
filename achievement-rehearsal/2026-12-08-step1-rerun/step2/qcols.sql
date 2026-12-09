select column_name, column_default from information_schema.columns where table_schema='public' and table_name='quests' order by ordinal_position;
