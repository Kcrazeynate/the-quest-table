-- Marker seniority chains (2026-12-09, Nathan): places on a world
-- map nest biggest-to-smallest so markers never stack. A place can
-- sit inside another place (a tavern inside a city, a chamber
-- inside a ruin); the live map draws only the top marker of a
-- chain and fans the children out around it when tapped.
--
-- parent_id: the place this place sits inside (same map). Null =
-- top level. Deleting the parent frees the children (set null),
-- it never deletes them.
-- priority: the DM's seniority override within a group. Automatic
-- grouping picks a group's top marker by kind rank (City over
-- Town over Village ...), then earliest created; a DM can promote
-- any place with "Make main place", which raises its priority
-- above the rest of its group. Default 0 = no override.
--
-- Safe to run before or after the app update: older app versions
-- select * on map_markers and ignore the extra columns, and the
-- app treats a missing parent_id/priority field as top level / 0.

alter table map_markers
  add column if not exists parent_id uuid references map_markers(id) on delete set null;

alter table map_markers
  add column if not exists priority integer not null default 0;

create index if not exists map_markers_parent_id_idx on map_markers(parent_id);
