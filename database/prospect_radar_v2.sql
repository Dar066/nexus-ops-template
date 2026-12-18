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
