-- Prospect Radar (Workflow 8) · B2B lead finder for Infinity AI
-- Run once in Supabase → SQL Editor. Safe to re-run (IF NOT EXISTS / ON CONFLICT).
-- Finds small businesses on OpenStreetMap, reads their own website for published
-- contacts (generic email, WhatsApp), scores them with Groq and keeps them here.

-- 1) Cities to search (centre point + radius)
CREATE TABLE IF NOT EXISTS prospect_cities (
  id           serial PRIMARY KEY,
  country      text NOT NULL,
  market_group text NOT NULL,          -- Gulf, USA, SE Asia, UK/EU, AU/NZ (same as the sheet)
  city         text NOT NULL,
  lat          double precision NOT NULL,
  lon          double precision NOT NULL,
  radius_m     int  NOT NULL DEFAULT 8000,
  dial_code    text NOT NULL,          -- e.g. 971
  priority     int  NOT NULL DEFAULT 2, -- 1 = searched first
  UNIQUE (country, city)
);

-- 2) Business segments → OpenStreetMap tags
CREATE TABLE IF NOT EXISTS prospect_segments (
  id             serial PRIMARY KEY,
  name           text UNIQUE NOT NULL,
  osm_filters    text[] NOT NULL,      -- Overpass tag filters, e.g. ["shop"="beauty"]
  industry_label text NOT NULL
);

-- 3) Campaigns = every segment × city pair; the workflow picks the one run longest ago
CREATE TABLE IF NOT EXISTS prospect_campaigns (
  id          serial PRIMARY KEY,
  segment_id  int NOT NULL REFERENCES prospect_segments(id) ON DELETE CASCADE,
  city_id     int NOT NULL REFERENCES prospect_cities(id) ON DELETE CASCADE,
  active      boolean NOT NULL DEFAULT true,
  last_run_at timestamptz,
  runs        int NOT NULL DEFAULT 0,
  last_found  int,
  last_new    int,
  UNIQUE (segment_id, city_id)
);

-- 4) Prospects (columns mirror the Prospects sheet, D → AA)
CREATE TABLE IF NOT EXISTS prospects (
  id                    serial PRIMARY KEY,
  source                text NOT NULL DEFAULT 'osm',
  source_ref            text UNIQUE,      -- e.g. node/123456 (stops duplicates)
  domain                text UNIQUE,      -- one business per website
  campaign_id           int REFERENCES prospect_campaigns(id) ON DELETE SET NULL,
  business              text,
  country               text,
  market_group          text,
  city_area             text,
  industry              text,
  website               text,
  generic_email         text,
  whatsapp              text,
  phone                 text,
  instagram             text,
  public_contact_person text DEFAULT 'not listed',
  opening_hours         text,
  language              text,
  booking_method        text,
  automation_gap        text,             -- High / Medium / Low
  ai_chatbot_status     text,             -- None found, Booking widget only, Basic chatbot, AI chatbot, AI voice agent, Unverified
  need_signals          text,
  pain_point            text,
  opening_line          text,
  suggested_service     text,
  best_channel          text,             -- WhatsApp / Email / Website form / Phone
  source_url            text,             -- page where the contact was found
  contact_verified      text,
  outreach_status       text DEFAULT 'Not contacted',
  email_mx_ok           boolean,
  fit_score             int,
  status                text NOT NULL DEFAULT 'found', -- found → processing → scored / no_contact / failed
  digested              boolean NOT NULL DEFAULT false,
  exported              boolean NOT NULL DEFAULT false,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS prospects_status_idx ON prospects (status, created_at);

-- 5) Do-not-contact list (domain, email or phone). Checked before any prospect is saved.
CREATE TABLE IF NOT EXISTS prospect_optouts (
  value      text PRIMARY KEY,
  reason     text,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Row Level Security: no public access (n8n connects as the database owner)
ALTER TABLE prospect_cities    ENABLE ROW LEVEL SECURITY;
ALTER TABLE prospect_segments  ENABLE ROW LEVEL SECURITY;
ALTER TABLE prospect_campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE prospects          ENABLE ROW LEVEL SECURITY;
ALTER TABLE prospect_optouts   ENABLE ROW LEVEL SECURITY;

-- Seed: segments
INSERT INTO prospect_segments (name, osm_filters, industry_label) VALUES
 ('Beauty salons and barbers', ARRAY['["shop"="beauty"]','["shop"="hairdresser"]'], 'Beauty salon / barber'),
 ('Spas and wellness',         ARRAY['["shop"="massage"]','["leisure"="spa"]','["amenity"="spa"]'], 'Spa / wellness'),
 ('Automotive services',       ARRAY['["shop"="car_repair"]','["shop"="tyres"]','["amenity"="car_wash"]'], 'Automotive service'),
 ('Real estate agencies',      ARRAY['["office"="estate_agent"]'], 'Real estate agency'),
 ('Fitness and gyms',          ARRAY['["leisure"="fitness_centre"]'], 'Fitness / gym'),
 ('Education and tutoring',    ARRAY['["amenity"="language_school"]','["amenity"="driving_school"]','["amenity"="music_school"]','["amenity"="prep_school"]'], 'Education / tutoring'),
 ('Travel agencies',           ARRAY['["shop"="travel_agency"]'], 'Travel agency'),
 ('Photography and events',    ARRAY['["craft"="photographer"]','["shop"="photo"]','["amenity"="events_venue"]'], 'Photography / events'),
 ('Retail and local services', ARRAY['["shop"="florist"]','["shop"="optician"]','["shop"="jewelry"]','["shop"="gift"]'], 'Retail / local service'),
 ('Cleaning and home services',ARRAY['["shop"="dry_cleaning"]','["shop"="laundry"]','["craft"="plumber"]','["craft"="electrician"]','["craft"="hvac"]'], 'Cleaning / home service'),
 ('Pet grooming',              ARRAY['["shop"="pet_grooming"]','["amenity"="veterinary"]'], 'Pet grooming / vet')
ON CONFLICT (name) DO NOTHING;

-- Seed: cities (priority 1 = Gulf + USA, as in the Research Queue)
INSERT INTO prospect_cities (country, market_group, city, lat, lon, radius_m, dial_code, priority) VALUES
 ('UAE','Gulf','Dubai',25.2048,55.2708,12000,'971',1),
 ('UAE','Gulf','Abu Dhabi',24.4539,54.3773,10000,'971',1),
 ('UAE','Gulf','Sharjah',25.3463,55.4209,8000,'971',1),
 ('Saudi Arabia','Gulf','Riyadh',24.7136,46.6753,15000,'966',1),
 ('Saudi Arabia','Gulf','Jeddah',21.4858,39.1925,12000,'966',1),
 ('Saudi Arabia','Gulf','Dammam',26.4207,50.0888,10000,'966',1),
 ('Qatar','Gulf','Doha',25.2854,51.5310,10000,'974',1),
 ('Kuwait','Gulf','Kuwait City',29.3759,47.9774,10000,'965',1),
 ('Bahrain','Gulf','Manama',26.2285,50.5860,8000,'973',1),
 ('Oman','Gulf','Muscat',23.5880,58.3829,10000,'968',1),
 ('USA','USA','New York',40.7128,-74.0060,8000,'1',1),
 ('USA','USA','Los Angeles',34.0522,-118.2437,10000,'1',1),
 ('USA','USA','Chicago',41.8781,-87.6298,8000,'1',1),
 ('USA','USA','Houston',29.7604,-95.3698,10000,'1',1),
 ('USA','USA','Dallas',32.7767,-96.7970,10000,'1',1),
 ('USA','USA','Miami',25.7617,-80.1918,8000,'1',1),
 ('USA','USA','Atlanta',33.7490,-84.3880,8000,'1',1),
 ('USA','USA','Phoenix',33.4484,-112.0740,10000,'1',1),
 ('USA','USA','San Diego',32.7157,-117.1611,8000,'1',1),
 ('USA','USA','Seattle',47.6062,-122.3321,8000,'1',1),
 ('Malaysia','SE Asia','Kuala Lumpur',3.1390,101.6869,10000,'60',2),
 ('Malaysia','SE Asia','Penang',5.4141,100.3288,8000,'60',2),
 ('Malaysia','SE Asia','Johor Bahru',1.4927,103.7414,8000,'60',2),
 ('Indonesia','SE Asia','Jakarta',-6.2088,106.8456,12000,'62',2),
 ('Indonesia','SE Asia','Bali',-8.6705,115.2126,12000,'62',2),
 ('Indonesia','SE Asia','Surabaya',-7.2575,112.7521,10000,'62',2),
 ('Indonesia','SE Asia','Bandung',-6.9175,107.6191,8000,'62',2),
 ('United Kingdom','UK/EU','London',51.5074,-0.1278,8000,'44',2),
 ('United Kingdom','UK/EU','Manchester',53.4808,-2.2426,8000,'44',2),
 ('United Kingdom','UK/EU','Birmingham',52.4862,-1.8904,8000,'44',2),
 ('Germany','UK/EU','Berlin',52.5200,13.4050,8000,'49',2),
 ('Germany','UK/EU','Munich',48.1351,11.5820,8000,'49',2),
 ('Germany','UK/EU','Hamburg',53.5511,9.9937,8000,'49',2),
 ('France','UK/EU','Paris',48.8566,2.3522,6000,'33',2),
 ('France','UK/EU','Lyon',45.7640,4.8357,6000,'33',2),
 ('Netherlands','UK/EU','Amsterdam',52.3676,4.9041,6000,'31',2),
 ('Netherlands','UK/EU','Rotterdam',51.9244,4.4777,6000,'31',2),
 ('Spain','UK/EU','Madrid',40.4168,-3.7038,8000,'34',2),
 ('Spain','UK/EU','Barcelona',41.3874,2.1686,6000,'34',2),
 ('Ireland','UK/EU','Dublin',53.3498,-6.2603,6000,'353',2),
 ('Italy','UK/EU','Milan',45.4642,9.1900,6000,'39',2),
 ('Australia','AU/NZ','Sydney',-33.8688,151.2093,10000,'61',2),
 ('Australia','AU/NZ','Melbourne',-37.8136,144.9631,10000,'61',2),
 ('Australia','AU/NZ','Brisbane',-27.4698,153.0251,10000,'61',2),
 ('Australia','AU/NZ','Perth',-31.9505,115.8605,10000,'61',2),
 ('Australia','AU/NZ','Adelaide',-34.9285,138.6007,8000,'61',2),
 ('New Zealand','AU/NZ','Auckland',-36.8485,174.7633,10000,'64',2),
 ('New Zealand','AU/NZ','Wellington',-41.2865,174.7762,8000,'64',2),
 ('New Zealand','AU/NZ','Christchurch',-43.5321,172.6362,8000,'64',2)
ON CONFLICT (country, city) DO NOTHING;

-- Seed: one campaign per segment × city
INSERT INTO prospect_campaigns (segment_id, city_id)
SELECT s.id, c.id FROM prospect_segments s CROSS JOIN prospect_cities c
ON CONFLICT (segment_id, city_id) DO NOTHING;

-- Export view: columns in the same order as the Prospects sheet, D → AA.
-- Supabase → SQL Editor: SELECT * FROM prospects_export;  → Export → CSV, paste at column D.
CREATE OR REPLACE VIEW prospects_export WITH (security_invoker = on) AS
SELECT
  business                                  AS "Business",
  country                                   AS "Country",
  market_group                              AS "Market group",
  city_area                                 AS "City / Area",
  industry                                  AS "Industry",
  website                                   AS "Website",
  coalesce(generic_email, 'not listed')     AS "Generic email",
  coalesce(whatsapp, 'not listed')          AS "WhatsApp (published)",
  coalesce(phone, 'not listed')             AS "Phone",
  coalesce(instagram, 'not listed')         AS "Instagram",
  coalesce(public_contact_person,'not listed') AS "Public contact person",
  coalesce(opening_hours, 'not listed')     AS "Opening hours",
  language                                  AS "Language",
  booking_method                            AS "Booking method",
  automation_gap                            AS "Automation gap",
  ai_chatbot_status                         AS "AI / chatbot status",
  need_signals                              AS "Need signals",
  pain_point                                AS "Pain point",
  opening_line                              AS "Opening line",
  suggested_service                         AS "Suggested service",
  best_channel                              AS "Best channel",
  source_url                                AS "Source URL",
  contact_verified                          AS "Contact verified?",
  outreach_status                           AS "Outreach status",
  fit_score                                 AS "Fit score (not in sheet)",
  id                                        AS "Radar ID (not in sheet)"
FROM prospects
WHERE status = 'scored' AND NOT exported AND fit_score >= 50
ORDER BY fit_score DESC;

-- After pasting into the sheet, mark them so they are not exported twice:
-- UPDATE prospects SET exported = true WHERE status = 'scored' AND NOT exported AND fit_score >= 50;

-- Opt-out (someone asks not to be contacted):
-- INSERT INTO prospect_optouts (value, reason) VALUES ('example.com', 'asked not to be contacted');
-- UPDATE prospects SET outreach_status = 'Do not contact' WHERE domain = 'example.com';

-- ===== v2 upgrade (same as prospect_radar_v2.sql) =====
-- Prospect Radar · upgrade v2 (run once in Supabase → SQL Editor on the existing database)
-- 1) record where each email came from + which booking system the site uses
-- 4) healthcare segments first, salons / barbers as a smaller share
-- 6) do-not-contact list checked before scoring (prospect_optouts)
-- 8) export view: website emails first, OpenStreetMap emails flagged in "Contact verified?"

ALTER TABLE prospects ADD COLUMN IF NOT EXISTS email_source text;      -- 'website', 'osm' or NULL
ALTER TABLE prospects ADD COLUMN IF NOT EXISTS booking_platform text;  -- e.g. Square, Fresha, None found, Not checked

-- Segment weight: 1 = searched most, 3 = least
ALTER TABLE prospect_segments ADD COLUMN IF NOT EXISTS priority int NOT NULL DEFAULT 2;
UPDATE prospect_segments SET priority = 3 WHERE name = 'Beauty salons and barbers';

-- Vets move to their own healthcare segment
UPDATE prospect_segments SET osm_filters = ARRAY['["shop"="pet_grooming"]'] WHERE name = 'Pet grooming';

INSERT INTO prospect_segments (name, osm_filters, industry_label, priority) VALUES
 ('Dental clinics',                ARRAY['["amenity"="dentist"]','["healthcare"="dentist"]'], 'Dental clinic', 1),
 ('Medical and aesthetic clinics', ARRAY['["amenity"="clinic"]','["healthcare"="clinic"]','["healthcare:speciality"="dermatology"]'], 'Medical / aesthetic clinic', 1),
 ('Physiotherapy',                 ARRAY['["healthcare"="physiotherapist"]'], 'Physiotherapy clinic', 1),
 ('Veterinary clinics',            ARRAY['["amenity"="veterinary"]'], 'Veterinary clinic', 1)
ON CONFLICT (name) DO NOTHING;

INSERT INTO prospect_campaigns (segment_id, city_id)
SELECT s.id, c.id FROM prospect_segments s CROSS JOIN prospect_cities c
ON CONFLICT (segment_id, city_id) DO NOTHING;

-- Old rows whose email came from OpenStreetMap (not the website) must not be emailed
UPDATE prospects SET email_source = 'website'
WHERE generic_email IS NOT NULL AND source_url IS NOT NULL AND source_url NOT LIKE '%openstreetmap.org%' AND email_source IS NULL
  AND contact_verified LIKE '%business website%';

-- Export view: same columns as the Prospects sheet (D → AA); emails only when found on the website
CREATE OR REPLACE VIEW prospects_export WITH (security_invoker = on) AS
SELECT
  business                                  AS "Business",
  country                                   AS "Country",
  market_group                              AS "Market group",
  city_area                                 AS "City / Area",
  industry                                  AS "Industry",
  website                                   AS "Website",
  CASE WHEN email_source IN ('website', 'osm') THEN generic_email ELSE 'not listed' END AS "Generic email",
  coalesce(whatsapp, 'not listed')          AS "WhatsApp (published)",
  coalesce(phone, 'not listed')             AS "Phone",
  coalesce(instagram, 'not listed')         AS "Instagram",
  coalesce(public_contact_person,'not listed') AS "Public contact person",
  coalesce(opening_hours, 'not listed')     AS "Opening hours",
  language                                  AS "Language",
  booking_method                            AS "Booking method",
  automation_gap                            AS "Automation gap",
  ai_chatbot_status                         AS "AI / chatbot status",
  need_signals                              AS "Need signals",
  pain_point                                AS "Pain point",
  opening_line                              AS "Opening line",
  suggested_service                         AS "Suggested service",
  best_channel                              AS "Best channel",
  source_url                                AS "Source URL",
  contact_verified                          AS "Contact verified?",
  outreach_status                           AS "Outreach status",
  fit_score                                 AS "Fit score (not in sheet)",
  id                                        AS "Radar ID (not in sheet)"
FROM prospects
WHERE status = 'scored' AND NOT exported AND fit_score >= 50
  AND (best_channel <> 'Email' OR email_source IN ('website', 'osm'))
ORDER BY fit_score DESC, (email_source = 'website') DESC NULLS LAST;

-- 6) Do-not-contact: add bounced emails, "not interested" replies and businesses already in the master database
-- INSERT INTO prospect_optouts (value, reason) VALUES
--   ('bounced@example.com', 'bounced 18-Dec'),
--   ('example.com', 'already in master database')
-- ON CONFLICT (value) DO NOTHING;
