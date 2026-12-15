/* Minimal DuckDB C API bindings: open, run SQL with bound parameters, read
   rows. Values cross the boundary as [Duckdb.value] (see duckdb.ml); the
   constructor tags below must stay in step with that type. */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <duckdb.h>
#include <caml/alloc.h>
#include <caml/callback.h>
#include <caml/custom.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

/* Non-constant constructors of Duckdb.value, in declaration order. */
enum { TAG_BOOL, TAG_INT, TAG_FLOAT, TAG_TEXT, TAG_UUID, TAG_TIMESTAMP, TAG_TEXT_LIST };

typedef struct {
  duckdb_database db;
  duckdb_connection conn;
  int open;
} handle;

#define Handle_val(v) ((handle *)Data_custom_val(v))

static void raise_duckdb(const char *msg)
{
  const value *exn = caml_named_value("mmcatalog.duckdb.error");
  if (exn != NULL) caml_raise_with_string(*exn, msg ? msg : "duckdb error");
  caml_failwith(msg ? msg : "duckdb error");
}

static const char *error_text(const char *err) { return err ? err : "unknown duckdb error"; }

static void close_handle(handle *h)
{
  if (h->open) {
    duckdb_disconnect(&h->conn);
    duckdb_close(&h->db);
    h->open = 0;
  }
}

static void finalize_handle(value v) { close_handle(Handle_val(v)); }

static struct custom_operations handle_ops = {
  "mmcatalog.duckdb.handle", finalize_handle, custom_compare_default, custom_hash_default,
  custom_serialize_default, custom_deserialize_default, custom_compare_ext_default,
  custom_fixed_length_default
};

CAMLprim value mmcat_duckdb_open(value v_path, value v_read_only)
{
  CAMLparam2(v_path, v_read_only);
  CAMLlocal1(res);
  duckdb_config config;
  char *err = NULL;
  handle h = { 0 };
  if (duckdb_create_config(&config) == DuckDBError) raise_duckdb("duckdb: cannot create config");
  if (Bool_val(v_read_only) && duckdb_set_config(config, "access_mode", "READ_ONLY") == DuckDBError) {
    duckdb_destroy_config(&config);
    raise_duckdb("duckdb: cannot request read-only access");
  }
  const char *path = String_val(v_path);
  if (strcmp(path, ":memory:") == 0) path = NULL;
  if (duckdb_open_ext(path, &h.db, config, &err) == DuckDBError) {
    duckdb_destroy_config(&config);
    char msg[1024];
    snprintf(msg, sizeof msg, "duckdb open: %s", err ? err : "unknown error");
    if (err) duckdb_free(err);
    raise_duckdb(msg);
  }
  duckdb_destroy_config(&config);
  if (duckdb_connect(h.db, &h.conn) == DuckDBError) {
    duckdb_close(&h.db);
    raise_duckdb("duckdb: cannot connect");
  }
  h.open = 1;
  res = caml_alloc_custom(&handle_ops, sizeof(handle), 0, 1);
  *Handle_val(res) = h;
  CAMLreturn(res);
}

CAMLprim value mmcat_duckdb_close(value v_h)
{
  CAMLparam1(v_h);
  close_handle(Handle_val(v_h));
  CAMLreturn(Val_unit);
}

static handle *live(value v_h)
{
  handle *h = Handle_val(v_h);
  if (!h->open) raise_duckdb("duckdb: connection is closed");
  return h;
}

static duckdb_value make_param(value v)
{
  if (Is_long(v)) return NULL; /* Null */
  value arg = Field(v, 0);
  switch (Tag_val(v)) {
  case TAG_BOOL: return duckdb_create_bool(Bool_val(arg));
  case TAG_INT: return duckdb_create_int64(Long_val(arg));
  case TAG_FLOAT: return duckdb_create_double(Double_val(arg));
  case TAG_TEXT:
  case TAG_UUID: return duckdb_create_varchar_length(String_val(arg), caml_string_length(arg));
  case TAG_TIMESTAMP: {
    duckdb_timestamp ts = { (int64_t)Long_val(arg) };
    return duckdb_create_timestamp_tz(ts);
  }
  case TAG_TEXT_LIST: {
    idx_t n = 0;
    for (value l = arg; l != Val_emptylist; l = Field(l, 1)) n++;
    duckdb_value *items = calloc(n ? n : 1, sizeof(duckdb_value));
    if (items == NULL) return NULL;
    idx_t i = 0;
    for (value l = arg; l != Val_emptylist; l = Field(l, 1), i++) {
      value s = Field(l, 0);
      items[i] = duckdb_create_varchar_length(String_val(s), caml_string_length(s));
    }
    duckdb_logical_type t = duckdb_create_logical_type(DUCKDB_TYPE_VARCHAR);
    duckdb_value list = duckdb_create_list_value(t, items, n);
    duckdb_destroy_logical_type(&t);
    for (i = 0; i < n; i++) duckdb_destroy_value(&items[i]);
    free(items);
    return list;
  }
  default: return NULL;
  }
}

static value make_some(int tag, value arg)
{
  CAMLparam1(arg);
  CAMLlocal1(res);
  res = caml_alloc_small(1, tag);
  Field(res, 0) = arg;
  CAMLreturn(res);
}

static value read_cell(duckdb_type type, void *data, idx_t row, const char **unsupported)
{
  CAMLparam0();
  CAMLlocal1(arg);
  switch (type) {
  case DUCKDB_TYPE_BOOLEAN: CAMLreturn(make_some(TAG_BOOL, Val_bool(((bool *)data)[row])));
  case DUCKDB_TYPE_TINYINT: CAMLreturn(make_some(TAG_INT, Val_long(((int8_t *)data)[row])));
  case DUCKDB_TYPE_SMALLINT: CAMLreturn(make_some(TAG_INT, Val_long(((int16_t *)data)[row])));
  case DUCKDB_TYPE_INTEGER: CAMLreturn(make_some(TAG_INT, Val_long(((int32_t *)data)[row])));
  case DUCKDB_TYPE_UINTEGER: CAMLreturn(make_some(TAG_INT, Val_long(((uint32_t *)data)[row])));
  case DUCKDB_TYPE_BIGINT: {
    int64_t v = ((int64_t *)data)[row];
    if (v < Min_long || v > Max_long) {
      *unsupported = "BIGINT out of int range";
      CAMLreturn(Val_unit);
    }
    CAMLreturn(make_some(TAG_INT, Val_long(v)));
  }
  case DUCKDB_TYPE_HUGEINT: {
    duckdb_hugeint v = ((duckdb_hugeint *)data)[row];
    /* Counts and sums of counts fit in an OCaml int; anything else is refused. */
    if (!((v.upper == 0 && v.lower <= (uint64_t)Max_long) || (v.upper == -1 && v.lower >= (uint64_t)Min_long))) {
      *unsupported = "HUGEINT out of int range";
      CAMLreturn(Val_unit);
    }
    CAMLreturn(make_some(TAG_INT, Val_long((int64_t)v.lower)));
  }
  case DUCKDB_TYPE_FLOAT:
    arg = caml_copy_double(((float *)data)[row]);
    CAMLreturn(make_some(TAG_FLOAT, arg));
  case DUCKDB_TYPE_DOUBLE:
    arg = caml_copy_double(((double *)data)[row]);
    CAMLreturn(make_some(TAG_FLOAT, arg));
  case DUCKDB_TYPE_TIMESTAMP:
  case DUCKDB_TYPE_TIMESTAMP_TZ: {
    /* Also refuses DuckDB's +/-infinity timestamps, stored as +/-INT64_MAX. */
    int64_t v = ((duckdb_timestamp *)data)[row].micros;
    if (v < Min_long || v > Max_long) {
      *unsupported = "TIMESTAMP out of int range";
      CAMLreturn(Val_unit);
    }
    CAMLreturn(make_some(TAG_TIMESTAMP, Val_long(v)));
  }
  case DUCKDB_TYPE_VARCHAR: {
    duckdb_string_t *s = &((duckdb_string_t *)data)[row];
    uint32_t len = duckdb_string_t_length(*s);
    arg = caml_alloc_initialized_string(len, duckdb_string_t_data(s));
    CAMLreturn(make_some(TAG_TEXT, arg));
  }
  case DUCKDB_TYPE_UUID: {
    duckdb_hugeint v = ((duckdb_hugeint *)data)[row];
    /* DuckDB stores UUIDs with the top bit flipped so they sort as signed. */
    uint64_t hi = (uint64_t)v.upper ^ ((uint64_t)1 << 63);
    uint64_t lo = v.lower;
    char buf[37];
    snprintf(buf, sizeof buf, "%08x-%04x-%04x-%04x-%012llx", (unsigned)(hi >> 32),
             (unsigned)((hi >> 16) & 0xffff), (unsigned)(hi & 0xffff), (unsigned)(lo >> 48),
             (unsigned long long)(lo & 0xffffffffffffULL));
    arg = caml_copy_string(buf);
    CAMLreturn(make_some(TAG_UUID, arg));
  }
  default:
    *unsupported = "unsupported column type";
    CAMLreturn(Val_unit);
  }
}

/* Returns (column names, rows as value arrays, newest first). */
static value read_result(duckdb_result *res)
{
  CAMLparam0();
  CAMLlocal5(names, rows, row, cell, cons);
  CAMLlocal1(out);
  idx_t ncols = duckdb_column_count(res);
  names = caml_alloc(ncols, 0);
  for (idx_t c = 0; c < ncols; c++) Store_field(names, c, Val_int(0));
  duckdb_type *types = calloc(ncols ? ncols : 1, sizeof(duckdb_type));
  if (types == NULL) {
    duckdb_destroy_result(res);
    raise_duckdb("duckdb: out of memory");
  }
  for (idx_t c = 0; c < ncols; c++) {
    /* Allocate into a root first: Store_field may compute its slot address before the call. */
    cell = caml_copy_string(duckdb_column_name(res, c));
    Store_field(names, c, cell);
    types[c] = duckdb_column_type(res, c);
  }
  rows = Val_emptylist;
  const char *unsupported = NULL;
  duckdb_data_chunk chunk;
  while (unsupported == NULL && (chunk = duckdb_fetch_chunk(*res)) != NULL) {
    idx_t n = duckdb_data_chunk_get_size(chunk);
    for (idx_t r = 0; r < n && unsupported == NULL; r++) {
      row = caml_alloc(ncols, 0);
      for (idx_t c = 0; c < ncols; c++) Store_field(row, c, Val_int(0));
      for (idx_t c = 0; c < ncols && unsupported == NULL; c++) {
        duckdb_vector vec = duckdb_data_chunk_get_vector(chunk, c);
        uint64_t *validity = duckdb_vector_get_validity(vec);
        if (validity != NULL && !duckdb_validity_row_is_valid(validity, r)) continue;
        cell = read_cell(types[c], duckdb_vector_get_data(vec), r, &unsupported);
        if (unsupported == NULL) Store_field(row, c, cell);
      }
      cons = caml_alloc_small(2, 0);
      Field(cons, 0) = row;
      Field(cons, 1) = rows;
      rows = cons;
    }
    duckdb_destroy_data_chunk(&chunk);
  }
  free(types);
  duckdb_destroy_result(res);
  if (unsupported != NULL) raise_duckdb(unsupported);
  out = caml_alloc_tuple(2);
  Store_field(out, 0, names);
  Store_field(out, 1, rows);
  CAMLreturn(out);
}

CAMLprim value mmcat_duckdb_exec(value v_h, value v_sql)
{
  CAMLparam2(v_h, v_sql);
  handle *h = live(v_h);
  duckdb_result res;
  if (duckdb_query(h->conn, String_val(v_sql), &res) == DuckDBError) {
    char msg[4096];
    snprintf(msg, sizeof msg, "%s", error_text(duckdb_result_error(&res)));
    duckdb_destroy_result(&res);
    raise_duckdb(msg);
  }
  duckdb_destroy_result(&res);
  CAMLreturn(Val_unit);
}

CAMLprim value mmcat_duckdb_query(value v_h, value v_sql, value v_params)
{
  CAMLparam3(v_h, v_sql, v_params);
  handle *h = live(v_h);
  duckdb_prepared_statement stmt;
  char msg[4096];
  if (duckdb_prepare(h->conn, String_val(v_sql), &stmt) == DuckDBError) {
    snprintf(msg, sizeof msg, "%s", error_text(duckdb_prepare_error(stmt)));
    duckdb_destroy_prepare(&stmt);
    raise_duckdb(msg);
  }
  mlsize_t n = Wosize_val(v_params);
  for (mlsize_t i = 0; i < n; i++) {
    value p = Field(v_params, i);
    duckdb_state st;
    if (Is_long(p)) {
      st = duckdb_bind_null(stmt, i + 1);
    } else {
      duckdb_value dv = make_param(p);
      if (dv == NULL) {
        duckdb_destroy_prepare(&stmt);
        raise_duckdb("duckdb: cannot build parameter");
      }
      st = duckdb_bind_value(stmt, i + 1, dv);
      duckdb_destroy_value(&dv);
    }
    if (st == DuckDBError) {
      snprintf(msg, sizeof msg, "duckdb: cannot bind parameter %lu: %s", (unsigned long)(i + 1),
               error_text(duckdb_prepare_error(stmt)));
      duckdb_destroy_prepare(&stmt);
      raise_duckdb(msg);
    }
  }
  duckdb_result res;
  if (duckdb_execute_prepared(stmt, &res) == DuckDBError) {
    snprintf(msg, sizeof msg, "%s", error_text(duckdb_result_error(&res)));
    duckdb_destroy_result(&res);
    duckdb_destroy_prepare(&stmt);
    raise_duckdb(msg);
  }
  duckdb_destroy_prepare(&stmt);
  CAMLreturn(read_result(&res));
}
