(** One catalog call per JSON object, for scripted use and for differential
    tests against [fabric/catalog.py].

    Input: [{"op": <FabricCatalog method name>, "args": {<keyword arguments>}}],
    with times as ISO-8601 strings, [pod_view] as a [PodView] object and
    [record] as a CAS record object. Extra ops: ["search"] (catalog-rebuilt
    search, [PitSearchIndex.search(..., catalog=...)]) and ["redact_text"]
    ([EntityBlinder(salt).redact_text], [entity_aliases] as [[term, alias]]
    pairs).

    Output: [{"ok": <result as JSON, times as isoformat()>}] or
    [{"error": "ValueError" | "KeyError" | "DuckDBError" | "BadArgs", "message": ...}]. *)

val run : Catalog.t -> Yojson.Safe.t -> Yojson.Safe.t
