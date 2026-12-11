# Following one piece of evidence

1. [HTTP polls](../ingest/datalayer.py) and [WebSocket frames](../recorder/RECORDER.md)
   record received bytes and time. [Archives](../ingest/ARCHIVE.md) are a
   different source: availability assumptions must be stated.
2. [Adapters](../fabric/adapters/) put bytes into the [CAS](../fabric/cas.py)
   and associate derived facts with hashes in the [catalog](../fabric/catalog.py).
   A generic JSON number is not yet a correctly dated economic release.
3. A [pod view](../fabric/views.py) scopes a [service](../fabric/mcp_server.py).
   Select versions at the decision clock. A join on event time in a final
   snapshot answers a different question from replaying historical decisions.
4. [Forecasts](../fabric/ledger.py) are scored against later outcomes.
   For executable strategies see the [confirmation-wall subproject](../subprojects/confirmation-wall/README.md).

The [blueprint](../docs/quantitative_multi_modal_data_fabric_architecture.md)
and [source playbook](../docs/Data%20Fabric%20Source%20Implementation.pdf)
are proposals. A manifest is not a deployed feed, a theorem about a model
does not certify an adapter, and a hash does not establish when a fact was known.
