# Fietsatelier

Reservatiepagina voor fietsherstellingen door cursisten van de opleiding fietshersteller (Syntra AB, campus Antwerpen).

- `index.html`: de website voor cursisten (statisch, gehost op Vercel).
- `admin.html`: beheerpagina op `/admin` (inloggen met een inloglink per e-mail; enkel e-mailadressen in de tabel `admins`).
- `supabase/supabase-setup.sql`: database, regels en functies voor Supabase.
- `supabase/02-beheer-status.sql`: status per fiets (gepland, binnen, hersteld, opgehaald).

Elke wijziging op `main` zet Vercel automatisch online.
