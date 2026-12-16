-- Step 5: fine (sub-square) marker positions on the world map.
-- map_markers.x/y were integers (the square); every marker rendered at
-- its square centre. This changes them to double precision so a marker
-- can sit at an exact point inside a square (for example Riverton on
-- the riverbank), and moves every existing marker to the centre of its
-- square so nothing moves on screen.
-- Riverton is nudged onto the west bank of the river in its square
-- (the river runs through the middle of the square); the other four
-- stay at their square centres and can be dragged precisely in the app.
-- Run in the Supabase SQL editor. Safe to run before or after the app
-- update (app v146): the app reads integer rows as square centres
-- either way, and fractional writes round to the nearest square until
-- this has run, so nothing breaks in between.

alter table map_markers alter column x type double precision;
alter table map_markers alter column y type double precision;

update map_markers set x = x + 0.5, y = y + 0.5
  where x = floor(x) and y = floor(y);

update map_markers set x = 23.35, y = 25.60
  where campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
    and map_id = 'c3066226-3a61-4da9-aecd-c8d794cbf533'
    and label = 'Riverton'
    and x = 23.5 and y = 25.5;
