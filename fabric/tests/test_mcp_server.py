"""End-to-end tests for `CausalFabricService` MCP tools and entity blinding."""

from __future__ import annotations

import asyncio
import hashlib
from datetime import UTC, datetime
from pathlib import Path

import pytest

from fabric.cas import CASStore
from fabric.catalog import FabricCatalog
from fabric.ledger import ForecastLedger
from fabric.mcp_server import CausalFabricService, create_mcp_server
from fabric.search import PitSearchIndex
from fabric.views import PodView


def test_search_ranking_and_aliases_ignore_ineligible_history() -> None:
    early = "2024-01-01T00:00:00Z"
    later = "2024-01-02T00:00:00Z"
    view = PodView(pod_id="scoped", allowed_sources=("news",), allowed_licenses=("PUBLIC_DOMAIN",), min_quality=0.7)
    with FabricCatalog() as cat:
        service = CausalFabricService(cat, pod_view=view)

        def name(label: str, when: str, license_class: str | None = "PUBLIC_DOMAIN") -> str:
            return cat.upsert_entity(
                entity_type="COMPANY",
                canonical_name=label,
                aliases=[f"{label} alias"],
                updated_at=when,
                entity_id="aaaaaa00-0000-0000-0000-000000000001",
                source_id="news" if license_class else None,
                license_class=license_class,
            )

        eid = name("Alpha", early)

        def doc(title: str, when: str, quality: float = 1.0, state: str = "ORIGINAL", source: str = "news") -> None:
            cat.add_document(
                entity_id=eid,
                doc_type="release",
                source_id=source,
                title=title,
                body_text=title,
                known_at=when,
                event_time=early,
                license_class="PUBLIC_DOMAIN",
                quality_score=quality,
                revision_state=state,
                raw_hash=hashlib.sha256(title.encode()).hexdigest(),
            )

        doc("Alpha gamma", early)
        doc("gamma", early)
        before = service.search_documents("Alpha gamma", as_of_utc=early)
        assert [hit["title"] for hit in before["hits"]] == ["Alpha gamma", "gamma"]
        assert before["hits"][0]["score"] > before["hits"][1]["score"]
        name("Beta", later)
        name("Private", early, "RESTRICTED_INTERNAL")
        name("Unsourced", early, None)
        doc("gamma " * 50, later)
        doc("gamma low quality", early, 0.1)
        doc("gamma other publisher", early, source="other")
        assert before == service.search_documents("Alpha gamma", as_of_utc=early)
        for term in ("Beta", "Private", "Unsourced"):
            assert not service.resolve_entity(term, as_of_utc=early)["entities"]
        [entity] = service.resolve_entity("Alpha", as_of_utc=early)["entities"]
        assert entity["aliases"] == ["Alpha alias"]
        assert service.resolve_entity("Beta", as_of_utc=later)["entities"]
        doc("withdrawn", later, quality=0.0, state="RETRACTED")
        assert not service.search_documents("Alpha gamma", as_of_utc=later)["hits"]
        assert before == service.search_documents("Alpha gamma", as_of_utc=early)
        ids = [hit["doc_id"] for hit in before["hits"]]
        assert cat.diff_document_versions(doc_ids=ids, as_of=early, pod_view=view)["from_doc_id"] == ids[0]
        with pytest.raises(KeyError, match="not visible"):
            cat.diff_document_versions(doc_ids=ids, as_of=later, pod_view=view)


def test_mcp_six_tools_causal_isolation_and_blinding(tmp_path: Path) -> None:
    cas = CASStore(tmp_path)
    now = datetime(2026, 3, 5, tzinfo=UTC)
    ledger = ForecastLedger(tmp_path / "ledger.sqlite", clock=lambda: now)
    with FabricCatalog() as cat:
        h_v1 = cas.put(b"v1-sec").sha256
        h_v2 = cas.put(b"v2-sec").sha256
        h_obs = cas.put(b"temp-obs").sha256
        cat.record_artifact(cas.put(b"v1-sec"), source_id="sec_edgar", ingested_at="2026-01-01T00:00:00Z")
        cat.record_artifact(cas.put(b"v2-sec"), source_id="sec_edgar", ingested_at="2026-02-01T00:00:00Z")
        cat.record_artifact(cas.put(b"temp-obs"), source_id="macro_datalayer", ingested_at="2026-01-01T00:00:00Z")

        nvda = cat.upsert_entity(
            entity_type="COMPANY",
            canonical_name="NVIDIA",
            aliases=["NVDA"],
            external_ids={"ticker": "NVDA", "lon": "-121.96", "lat": "37.37"},
            updated_at="2026-01-01T00:00:00Z",
        )
        tsmc = cat.upsert_entity(
            entity_type="COMPANY", canonical_name="TSMC", aliases=["TSM"], updated_at="2026-01-01T00:00:00Z"
        )
        cat.add_edge(
            src_entity_id=nvda,
            dst_entity_id=tsmc,
            rel_type="FABRICATED_BY",
            valid_from="2025-01-01T00:00:00Z",
            known_at="2026-01-02T00:00:00Z",
            source_id="sec_edgar",
            raw_hash=h_v1,
        )
        cat.add_observation(
            entity_id=nvda,
            source_id="macro_datalayer",
            metric="t2m_c",
            value_num=18.5,
            unit="C",
            event_time="2026-01-15T12:00:00Z",
            known_at="2026-01-15T12:05:00Z",
            raw_hash=h_obs,
        )
        cat.add_document(
            entity_id=nvda,
            source_id="sec_edgar",
            doc_type="10K",
            title="NVIDIA 2026 Filing",
            body_text="NVIDIA relies on TSMC foundry supply.\nMargin stable.",
            sections={"risk": "TSMC concentration risk."},
            event_time="2026-01-20T00:00:00Z",
            known_at="2026-01-21T00:00:00Z",
            raw_hash=h_v1,
        )
        cat.add_document(
            entity_id=nvda,
            source_id="sec_edgar",
            doc_type="10K",
            title="NVIDIA Q1 Amendment",
            body_text="NVIDIA relies on TSMC foundry supply.\nPackaging capacity constrained.",
            sections={"risk": "TSMC CoWoS bottleneck added."},
            event_time="2026-02-20T00:00:00Z",
            known_at="2026-02-21T00:00:00Z",
            revision_id=2,
            raw_hash=h_v2,
        )

        blind_view = PodView(pod_id="pod_alpha", blinding_mode="BLINDED_ENTITIES", blind_salt="secret-42")
        idx = PitSearchIndex()
        idx.index_from_catalog(cat)
        service = CausalFabricService(
            cat,
            pod_view=blind_view,
            search_index=idx,
            ledger=ledger,
            pinned_as_of="2026-03-01T00:00:00Z",
        )

        # 1. Resolve entity + blinding check
        res = service.resolve_entity("NVIDIA", as_of_utc="2026-02-28T00:00:00Z")
        assert len(res["entities"]) == 1
        masked_nvda = res["entities"][0]["entity_id"]
        assert masked_nvda.startswith("ENT_")
        assert res["entities"][0]["canonical_name"] == masked_nvda
        assert len(res["edges"]) == 1

        # 2. Query PIT series using masked entity pseudonym
        series = service.query_pit_series(masked_nvda, ["t2m_c"], as_of_utc="2026-02-28T00:00:00Z")
        assert series["count"] == 1
        assert series["observations"][0]["value_num"] == pytest.approx(18.5)

        # 3. Search documents with blind redaction and pinned clock guard
        docs = service.search_documents("Packaging capacity", as_of_utc="2026-02-28T00:00:00Z")
        assert len(docs["hits"]) == 1
        hit = docs["hits"][0]
        assert hit["doc_id"].startswith("DOC_")
        assert "NVIDIA" not in hit["title"]
        assert "TSMC" not in hit["snippet"]

        with pytest.raises(ValueError, match="exceeds pinned pod clock"):
            service.search_documents("Packaging", as_of_utc="2026-04-01T00:00:00Z")

        # 4. Diff document versions (t_prev -> t_curr) with blind redaction
        diff = service.diff_document_versions(
            source_id="sec_edgar",
            entity_id=masked_nvda,
            doc_type="10K",
            t_prev_utc="2026-02-01T00:00:00Z",
            t_curr_utc="2026-02-28T00:00:00Z",
            as_of_utc="2026-02-28T00:00:00Z",
        )
        assert any("Packaging capacity constrained." in line for line in diff["added_lines"])
        assert "NVIDIA" not in diff["unified_diff"]
        assert "TSMC" not in str(diff["section_diffs"])

        # 5. Sample spatial tensor
        tensor = service.sample_spatial_tensor(
            [-123.0, 36.0, -121.0, 38.0],
            "t2m_c",
            "2026-01-01T00:00:00Z",
            "2026-02-01T00:00:00Z",
            as_of_utc="2026-02-28T00:00:00Z",
        )
        assert tensor["summary"]["count"] == 1
        assert tensor["summary"]["mean"] == pytest.approx(18.5)

        # 6. Register prospective forecast -> ledger records canonical entity ID & citations
        with pytest.raises(ValueError, match="strictly after"):
            service.register_prospective_forecast(masked_nvda, "past", "2026-03-03T00:00:00Z", 0.9, [])
        reg = service.register_prospective_forecast(
            entity_id=masked_nvda,
            target_event="COWOS_SHORTAGE_Q2",
            horizon_end_utc="2026-06-30T00:00:00Z",
            prob_estimate=0.81,
            rationale_citations=[{"doc_id": hit["doc_id"], "entity_id": masked_nvda}],
            crowd_baseline=0.55,
        )
        assert reg["submitted_at"] == now.isoformat()
        assert reg["entity_id"] == masked_nvda
        assert ledger.verify_chain() is True
        assert ledger.count_forecasts("pod_alpha") == 1

        # Verify FastMCP server registers all 6 tools
        server = create_mcp_server(service)
        tools = asyncio.run(server.list_tools())
        register = next(t for t in tools if t.name == "register_prospective_forecast")
        assert "submitted_at_utc" not in register.inputSchema["properties"]
        assert {t.name for t in tools} == {
            "resolve_entity",
            "query_pit_series",
            "search_documents",
            "diff_document_versions",
            "sample_spatial_tensor",
            "register_prospective_forecast",
        }
