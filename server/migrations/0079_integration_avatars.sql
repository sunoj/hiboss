-- Where an agent's avatar came from: NULL (unset or agent-chosen), 'manual' (an admin set it for an
-- integration; a sender's avatar_url never replaces it), or the https URL a webhook sender supplied,
-- whose copy now lives in attachments. avatar_updated_at limits how often a sender may change it.
ALTER TABLE api_keys ADD COLUMN avatar_source TEXT;

ALTER TABLE api_keys ADD COLUMN avatar_updated_at TEXT;
