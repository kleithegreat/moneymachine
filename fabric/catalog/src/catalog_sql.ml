(* Copied verbatim from [fabric/catalog.py] ([_SCHEMA_SQL], [_MACROS_SQL]); keep the
   two in step so either implementation can open the other's databases. *)

let schema =
  {sql|
CREATE SCHEMA IF NOT EXISTS core;

-- One immutable object. The attribution here is the first registration only.
CREATE TABLE IF NOT EXISTS core.raw_artifacts (
    raw_hash VARCHAR PRIMARY KEY,
    source_id VARCHAR NOT NULL,
    uri VARCHAR NOT NULL,
    byte_size BIGINT NOT NULL,
    compressed_size BIGINT NOT NULL,
    ingested_at TIMESTAMPTZ NOT NULL,
    license_class VARCHAR NOT NULL
);

-- A digest can recur at many times, under different sources and terms.
CREATE TABLE IF NOT EXISTS core.artifact_receipts (
    raw_hash VARCHAR NOT NULL,
    source_id VARCHAR NOT NULL,
    license_class VARCHAR NOT NULL,
    ingested_at TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (raw_hash, source_id, license_class, ingested_at)
);

-- Audit only: a container may include later records. Never join this into pod responses.
CREATE TABLE IF NOT EXISTS core.book_lineage (
    source_id VARCHAR NOT NULL,
    license_class VARCHAR NOT NULL,
    file_hash VARCHAR NOT NULL,
    payload_hash VARCHAR NOT NULL,
    record_number BIGINT NOT NULL,
    evidence_hash VARCHAR NOT NULL,
    PRIMARY KEY (source_id, license_class, file_hash, record_number, evidence_hash)
);

CREATE TABLE IF NOT EXISTS core.dim_entity (
    entity_id UUID PRIMARY KEY,
    entity_type VARCHAR NOT NULL,
    canonical_name VARCHAR NOT NULL,
    aliases_json JSON NOT NULL DEFAULT '[]',
    external_ids_json JSON NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL
);

-- Input deltas, never merged snapshots: imports can arrive out of order.
CREATE TABLE IF NOT EXISTS core.entity_updates (
    update_id UUID PRIMARY KEY,
    entity_id UUID NOT NULL,
    known_at TIMESTAMPTZ NOT NULL,
    source_id VARCHAR,
    license_class VARCHAR,
    entity_type VARCHAR NOT NULL,
    canonical_name VARCHAR NOT NULL,
    aliases_json JSON NOT NULL,
    external_ids_json JSON NOT NULL
);

CREATE TABLE IF NOT EXISTS core.rel_entity_edge (
    edge_id UUID PRIMARY KEY,
    src_entity_id UUID NOT NULL,
    dst_entity_id UUID NOT NULL,
    rel_type VARCHAR NOT NULL,
    valid_from TIMESTAMPTZ NOT NULL,
    valid_to TIMESTAMPTZ,
    known_at TIMESTAMPTZ NOT NULL,
    confidence DOUBLE NOT NULL,
    source_id VARCHAR NOT NULL,
    license_class VARCHAR NOT NULL,
    revision_id INTEGER NOT NULL DEFAULT 1,
    revision_state VARCHAR NOT NULL DEFAULT 'ORIGINAL',
    raw_hash VARCHAR NOT NULL
);

CREATE TABLE IF NOT EXISTS core.fact_observations (
    obs_id UUID PRIMARY KEY,
    entity_id UUID NOT NULL,
    source_id VARCHAR NOT NULL,
    metric VARCHAR NOT NULL,
    value_num DOUBLE,
    value_text VARCHAR,
    unit VARCHAR,
    event_time TIMESTAMPTZ NOT NULL,
    known_at TIMESTAMPTZ NOT NULL,
    revision_id INTEGER NOT NULL DEFAULT 1,
    revision_state VARCHAR NOT NULL DEFAULT 'ORIGINAL',
    polarity VARCHAR NOT NULL DEFAULT 'OBS',
    quality_score DOUBLE NOT NULL DEFAULT 1.0,
    license_class VARCHAR NOT NULL,
    raw_hash VARCHAR NOT NULL
);

CREATE TABLE IF NOT EXISTS core.fact_documents (
    doc_id UUID PRIMARY KEY,
    entity_id UUID,
    source_id VARCHAR NOT NULL,
    doc_type VARCHAR NOT NULL,
    title VARCHAR NOT NULL,
    body_text VARCHAR NOT NULL,
    sections_json JSON NOT NULL DEFAULT '{}',
    event_time TIMESTAMPTZ NOT NULL,
    known_at TIMESTAMPTZ NOT NULL,
    revision_id INTEGER NOT NULL DEFAULT 1,
    revision_state VARCHAR NOT NULL DEFAULT 'ORIGINAL',
    polarity VARCHAR NOT NULL DEFAULT 'OBS',
    quality_score DOUBLE NOT NULL DEFAULT 1.0,
    license_class VARCHAR NOT NULL,
    raw_hash VARCHAR NOT NULL
);

CREATE TABLE IF NOT EXISTS core.fact_expectations (
    expectation_id UUID PRIMARY KEY,
    entity_id UUID NOT NULL,
    source_id VARCHAR NOT NULL,
    target_event VARCHAR NOT NULL,
    horizon_end TIMESTAMPTZ NOT NULL,
    prob_or_value DOUBLE NOT NULL,
    unit VARCHAR NOT NULL DEFAULT 'PROBABILITY',
    polarity VARCHAR NOT NULL DEFAULT 'FCST',
    known_at TIMESTAMPTZ NOT NULL,
    revision_id INTEGER NOT NULL DEFAULT 1,
    revision_state VARCHAR NOT NULL DEFAULT 'ORIGINAL',
    quality_score DOUBLE NOT NULL DEFAULT 1.0,
    license_class VARCHAR NOT NULL,
    raw_hash VARCHAR NOT NULL
);
|sql}
;;

let macros =
  {sql|
CREATE OR REPLACE MACRO core.pit_latest(
    as_of_ts,
    allowed_sources,
    allowed_licenses,
    min_quality,
    polarity_filter
) AS TABLE (
    WITH ranked AS (
        SELECT
            obs_id,
            entity_id,
            source_id,
            metric,
            value_num,
            value_text,
            unit,
            event_time,
            known_at,
            revision_id,
            revision_state,
            polarity,
            quality_score,
            license_class,
            raw_hash,
            row_number() OVER (
                PARTITION BY entity_id, source_id, metric, event_time, polarity
                ORDER BY known_at DESC, revision_id DESC, obs_id DESC
            ) AS rn
        FROM core.fact_observations
        WHERE known_at <= as_of_ts
          AND (allowed_sources IS NULL OR list_contains(allowed_sources, source_id))
          AND (allowed_licenses IS NULL OR list_contains(allowed_licenses, license_class))
          AND (polarity_filter IS NULL OR polarity = polarity_filter)
    )
    SELECT
        obs_id,
        entity_id,
        source_id,
        metric,
        value_num,
        value_text,
        unit,
        event_time,
        known_at,
        revision_id,
        revision_state,
        polarity,
        quality_score,
        license_class,
        raw_hash
    FROM ranked
    WHERE rn = 1
      AND revision_state <> 'RETRACTED'
      AND quality_score >= min_quality
);

-- A withdrawal suppresses earlier versions of the same document event.
-- Distinct events must have distinct source/entity/type/time/polarity keys.
CREATE OR REPLACE MACRO core.pit_documents(as_of_ts, allowed_sources, allowed_licenses, min_quality) AS TABLE (
    WITH eligible AS (
        SELECT * FROM core.fact_documents
        WHERE (as_of_ts IS NULL OR known_at <= as_of_ts)
          AND (allowed_sources IS NULL OR list_contains(allowed_sources, source_id))
          AND (allowed_licenses IS NULL OR list_contains(allowed_licenses, license_class))
    )
    SELECT d.* FROM eligible d
    WHERE d.revision_state <> 'RETRACTED' AND d.quality_score >= min_quality
      AND NOT EXISTS (
        SELECT 1 FROM eligible r
        WHERE r.revision_state = 'RETRACTED'
          AND r.entity_id IS NOT DISTINCT FROM d.entity_id
          AND r.source_id = d.source_id AND r.doc_type = d.doc_type
          AND r.event_time = d.event_time AND r.polarity = d.polarity
          AND (r.known_at, r.revision_id) >= (d.known_at, d.revision_id)
      )
);

CREATE OR REPLACE MACRO core.pit_edges(
    as_of_ts,
    valid_at_ts,
    allowed_sources,
    allowed_licenses,
    min_confidence
) AS TABLE (
    WITH ranked AS (
        SELECT
            edge_id,
            src_entity_id,
            dst_entity_id,
            rel_type,
            valid_from,
            valid_to,
            known_at,
            confidence,
            source_id,
            license_class,
            revision_id,
            revision_state,
            raw_hash,
            row_number() OVER (
                PARTITION BY src_entity_id, dst_entity_id, rel_type
                ORDER BY known_at DESC, revision_id DESC, edge_id DESC
            ) AS rn
        FROM core.rel_entity_edge
        WHERE known_at <= as_of_ts
          AND (allowed_sources IS NULL OR list_contains(allowed_sources, source_id))
          AND (allowed_licenses IS NULL OR list_contains(allowed_licenses, license_class))
    )
    SELECT
        edge_id,
        src_entity_id,
        dst_entity_id,
        rel_type,
        valid_from,
        valid_to,
        known_at,
        confidence,
        source_id,
        license_class,
        revision_id,
        revision_state,
        raw_hash
    FROM ranked
    WHERE rn = 1
      AND revision_state <> 'RETRACTED'
      AND valid_from <= valid_at_ts
      AND (valid_to IS NULL OR valid_to > valid_at_ts)
      AND confidence >= min_confidence
);

CREATE OR REPLACE MACRO core.pit_expectations(
    as_of_ts,
    allowed_sources,
    allowed_licenses,
    min_quality
) AS TABLE (
    WITH ranked AS (
        SELECT
            expectation_id,
            entity_id,
            source_id,
            target_event,
            horizon_end,
            prob_or_value,
            unit,
            polarity,
            known_at,
            revision_id,
            revision_state,
            quality_score,
            license_class,
            raw_hash,
            row_number() OVER (
                PARTITION BY entity_id, source_id, target_event, horizon_end
                ORDER BY known_at DESC, revision_id DESC, expectation_id DESC
            ) AS rn
        FROM core.fact_expectations
        WHERE known_at <= as_of_ts
          AND (allowed_sources IS NULL OR list_contains(allowed_sources, source_id))
          AND (allowed_licenses IS NULL OR list_contains(allowed_licenses, license_class))
    )
    SELECT
        expectation_id,
        entity_id,
        source_id,
        target_event,
        horizon_end,
        prob_or_value,
        unit,
        polarity,
        known_at,
        revision_id,
        revision_state,
        quality_score,
        license_class,
        raw_hash
    FROM ranked
    WHERE rn = 1
      AND revision_state <> 'RETRACTED'
      AND quality_score >= min_quality
);
|sql}
;;
