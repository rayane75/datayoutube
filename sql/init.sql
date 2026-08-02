CREATE OR REPLACE VIEW s AS
SELECT * FROM read_json_auto('data/raw/*.ndjson*', union_by_name = true);
