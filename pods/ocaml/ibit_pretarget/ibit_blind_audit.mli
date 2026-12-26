(** Historical IBIT association experiment (H-1): the blind audit's signature, and quote
    files read against it.

    [ibit_sip normalize] leaves two files that hold no price: [report.json] and
    [provenance.txt]. A person audits them and writes [audit.json]:

    {v
{"schema":"mm-ibit-blind-audit/1","pretarget_sha256":"<identity>",
 "report_sha256":"<of report.json>","provenance_sha256":"<of provenance.txt>",
 "decision":"passed","signed_by":"<name>","signed_at":"2026-01-02T03:04:05Z"}
    v}

    Every field is required, and no other is allowed. Quotes are exported and judged only
    under a signature over exactly those files. Nothing here writes one or assumes one. *)

type signed

(** Arguments are the files' bytes. [Error] lists every reason: an incomplete or negative
    record, another identity, other files, an edited report or provenance, or a provenance
    made for another pre-target record. *)
val verify
  :  Ibit_pretarget.cleared
  -> audit:string
  -> report:string
  -> provenance:string
  -> (signed, string list) result

val audit_sha256 : signed -> string
val provenance_sha256 : signed -> string

(** The signed text of [provenance.txt]. *)
val provenance : signed -> string

(** One session's quotes from its exported bytes. [read] is called only for a session the
    signed provenance calls ready, and the bytes must have the hash it records. *)
val day : signed -> int -> read:(unit -> string) -> (Ibit_quote_file.day, string) result
