ALTER TABLE jobs ADD COLUMN input_source TEXT NOT NULL DEFAULT 'manual' CHECK(input_source IN ('manual','sample','live'));
UPDATE jobs SET input_source=CASE WHEN source='sample' THEN 'sample' WHEN audio_path IS NOT NULL THEN 'live' ELSE 'manual' END;
