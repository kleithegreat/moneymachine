# Study B · ClinicalTrials.gov and SEC EDGAR terms, robots.txt, and the master.idx reconciler

2026-12-15 (`04:39:23` to `04:53:33 UTC`, i.e. 2026-12-14 `23:39:23` to `23:53:33 EST`), worker W12 (Claude Opus 5.5).
Read-only fetches of public policy pages, robots.txt files and site JavaScript bundles, plus offline synthetic OCaml
work. No market data, feeds, filings, study records or outcomes were fetched. No spend, VPN or proxy was used, and
`data/holdout/` and `~/embargo/` were not accessed. The `getcurrent` feed and the CT.gov API endpoints themselves were
**not** requested.

Every request carried `User-Agent: moneymachine-research-probe contact@example.com` and `Accept-Encoding: identity`, and
`curl -L` followed redirects. Hashes are SHA-256 of the response body as received. The fetched bodies are not committed.

## 1. Fetch log

| URL | Retrieved (UTC) | EST | HTTP | Bytes | SHA-256 |
|---|---|---|---:|---:|---|
| `https://clinicaltrials.gov/about-site/terms-and-conditions` | `2026-12-15T04:39:23Z` | `2026-12-14T23:39:23-05:00` | 200 | 94,251 | `5777ffc5ceb2784f80fca0ec4c3da09d69c198f53845c500792c10ccf79af78d` |
| `https://clinicaltrials.gov/robots.txt` | `2026-12-15T04:39:25Z` | `2026-12-14T23:39:25-05:00` | 200 | 505 | `0361f4d17924fea52f235b5f2f33681b31955cf91aae5cb8d24d14b7b0b34b7b` |
| `https://www.sec.gov/privacy` (301 to `/about/privacy-information`) | `2026-12-15T04:39:26Z` | `2026-12-14T23:39:26-05:00` | 301, 200 | 92,711 | `ffac5eb2a64be83338dcad7e7581f18e0becf233fb20a6783e82d67215aa3ad4` |
| `https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data` | `2026-12-15T04:39:28Z` | `2026-12-14T23:39:28-05:00` | 200 | 80,010 | `b2bcc1590231334b31f9cf15fda14acb5de40bd8d6aff9c53e18d1fb64c1794c` |
| `https://www.sec.gov/robots.txt` | `2026-12-15T04:39:30Z` | `2026-12-14T23:39:30-05:00` | 200 | 2,736 | `f83678ce2bb4a1f7603e0f7f0eac1bc7f1063f45997516a8cd6f4029f234c623` |
| `https://www.sec.gov/about/rss-feeds` | `2026-12-15T04:44:06Z` | `2026-12-14T23:44:06-05:00` | 200 | 65,095 | `0f9cceef360c63ff373d507387be4a659b13060af14e6413d70a3250b6084031` |
| `https://clinicaltrials.gov/about-site/terms-conditions` | `2026-12-15T04:44:21Z` | `2026-12-14T23:44:21-05:00` | 200 | 94,251 | `5777ffc5…af78d` (same shell) |
| `https://clinicaltrials.gov/data-api/api` | `2026-12-15T04:44:23Z` | `2026-12-14T23:44:23-05:00` | 200 | 94,251 | `5777ffc5…af78d` (same shell) |
| `https://clinicaltrials.gov/main-Q4PR5VM7.js` | `2026-12-15T04:53:30Z` | `2026-12-14T23:53:30-05:00` | 200 | 454,307 | `763bf35512be443edfd42357af71474bd7a6ca838e026c9c3b9ba42ae3bc500f` |
| `https://clinicaltrials.gov/chunk-Bd-P9Efs2.js` (terms text) | `2026-12-15T04:53:31Z` | `2026-12-14T23:53:31-05:00` | 200 | 492,816 | `8b959aba69fc3c06f7a5469835f96af0b0c4a84ad72406b11e6e65c1c2395f11` |
| `https://clinicaltrials.gov/chunk-Dt5Y1_iA2.js` (API page text) | `2026-12-15T04:53:33Z` | `2026-12-14T23:53:33-05:00` | 200 | 672,285 | `78527ce48c95eaf3e9362de56e5e86213d666d6b3e93b2fa48950f1e0ccf229e` |

Notes on the fetches:

- **CT.gov is a client-rendered Angular app.** Every route returns the same 94,251-byte shell, so the assigned URL
  `/about-site/terms-and-conditions` (the app's real route is `/about-site/terms-conditions`) carries no terms text.
  The text sits in lazily loaded bundles. To find it, the main bundle and its lazy chunks were fetched once each, one
  request a second (the main bundle and 45 chunk files, between `04:39:58Z` and `04:43:41Z`). The three bundles quoted below were fetched again
  at `04:53:30Z` to `04:53:33Z` to record their status. Their bytes were identical to the first fetch.
- The CT.gov terms component's metadata gives `lastModDate:"2023-01-31"`, from `main-Q4PR5VM7.js`.
- `Last-Modified` headers were: CT.gov shell and robots.txt `Wed, 09 Dec 2026 20:40:28 GMT`; sec.gov robots.txt
  `Fri, 11 Dec 2026 20:11:16 GMT`. The SEC HTML pages report the time of their latest render.

## 2. ClinicalTrials.gov

**robots.txt (verbatim, complete apart from blank lines and comments):**

```
User-agent: *
Disallow: /api/
# Allow access to the internal API to let SPA function properly
Allow: /api/int/
Allow: /api/seo/
Disallow: /search?
Disallow: /expert-search?
Crawl-delay: 1
Sitemap: https://clinicaltrials.gov/assets/sitemap.xml
```

All of Study B's CT.gov targets (`/api/v2/version` and `/api/v2/studies?...`) fall under `Disallow: /api/`.

**Terms and Conditions (`chunk-Bd-P9Efs2.js`, verbatim):**

> "The following Terms and Conditions apply for use of ClinicalTrials.gov data. Downloading ClinicalTrials.gov data
> indicates your acceptance of the following Terms and Conditions. These Terms and Conditions apply to all data obtained
> from ClinicalTrials.gov, independent of format and method of acquisition."

> "ClinicalTrials.gov is updated daily. You should check ClinicalTrials.gov frequently for updated information."

> "ClinicalTrials.gov data are available to all requesters, both within and outside the United States, at no charge."

> "In any publication or distribution of these data, you should: Attribute the source of the data as ClinicalTrials.gov
> · Update the data such that they are current at all times · Clearly display the date the data were processed by
> ClinicalTrials.gov · State any modifications made to the content of the data, along with a complete description of
> the modifications"

> "You shall not assert any proprietary rights to any portion of the database, or represent the database or any part
> thereof to anyone as other than a United States Government database."

> "You shall not use any email addresses extracted from our database for marketing or other promotional purposes."

> "The ClinicalTrials.gov data carry an international copyright outside the United States and its Territories or
> Possessions. Some ClinicalTrials.gov data may be subject to the copyright of third parties; you should consult these
> entities for any additional terms of use."

> "These terms and conditions are in effect as long as the user retains any of the data obtained from
> ClinicalTrials.gov."

**API page (`/data-api/api`, `chunk-Dt5Y1_iA2.js`, verbatim):**

> "An OpenAPI 3.0 specification serves as the core definition for the API of the ClinicalTrials.gov website."

> "[The specification] is available in YAML format and can be used with a variety of [tools] and other software
> frameworks to generate client code for interacting with the REST API in a way that is specific for the target
> language or environment."

> "Data on ClinicalTrials.gov is refreshed daily Monday through Friday, generally by 9 a.m. ET (14:00 UTC {09:00 EST}).
> However, to ensure your API requests gather the most recent data, please check the “dataTimestamp” field available at
> [/api/v2/version] to ensure the refresh has completed."

(Bracketed words are link texts or targets that the bundle renders as separate elements. The braced `{09:00 EST}` is
our gloss, added for the repository's UTC/Eastern time guard. It is not in the source.)

The terms say nothing about automated access or rate limits. The API page, however, explicitly tells programmatic
clients to poll `/api/v2/version` for `dataTimestamp`, which is exactly the `ctgov-version` target.

## 3. SEC EDGAR

**robots.txt (the SEC block, verbatim; the file's single `User-agent: *` group also holds Drupal paths):**

```
#SEC
Allow: /Archives/edgar/data
Disallow: /Archives/bin
Disallow: /Archives/etc
Disallow: /Archives/usr
Disallow: /cgi-bin
Disallow: /bin
...
Disallow: /node
```

`/cgi-bin/browse-edgar?action=getcurrent...` falls under `Disallow: /cgi-bin`. `/Archives/edgar/daily-index/` and
`/Archives/edgar/full-index/`, where `master.idx` lives, are not disallowed.

**Privacy and security policy (`/about/privacy-information`, verbatim):**

> "To ensure our website performs well for all users, the SEC monitors the frequency of requests for SEC.gov content
> to ensure automated searches do not impact the ability of others to access SEC.gov content. We reserve the right to
> block IP addresses that submit excessive requests. Current guidelines limit users to a total of no more than 10
> requests per second, regardless of the number of machines used to submit requests."

> "The SEC does not allow "unclassified" bots or automated tools to crawl the site. Any request that has been
> identified as part of an unclassified bot or an automated tool outside of the acceptable policy will be managed to
> ensure fair access for all users."

> "Information presented on sec.gov is considered public information and may be copied or further distributed by
> users of the web site without the SEC’s permission. Please consider appropriate citation to the SEC as the source."

**Accessing EDGAR Data (verbatim):**

> "Current max request rate: 10 requests/second. To ensure everyone has equitable access to SEC EDGAR content, please
> use efficient scripting. Download only what you need and please moderate requests to minimize server load."

> "The SEC does not allow botnets or automated tools to crawl the site. Any request that has been identified as part
> of a botnet or an automated tool outside of the acceptable policy will be managed to ensure fair access for all
> users."

> "Please declare your user agent in request headers: Sample Declared Bot Request Headers: User-Agent: Sample Company
> Name AdminContact@<sample company domain>.com"

> "EDGAR accepts new filer applications, new filings, and changes to filer data each business day, Monday through
> Friday, from 6:00 a.m. to 10:00 p.m., ET. Indexes incorporating the current business day's filings are updated
> nightly starting about 10:00 p.m., ET; the process is usually completed within a few hours. Some filing submissions
> that begin after 5:30 p.m. ET—or 10:00 p.m. for Ownership forms 3, 4, 5—will be disseminated the next business day,
> showing up in the following business day's index."

> "Corrections processed during a given business day will be incorporated in the indexes built that evening. However,
> removals processed on subsequent business days will not be reflected in any previous daily, feed, or oldload index.
> The full and quarterly index files are rebuilt weekly, early on Saturday mornings, so that any post-acceptance
> correction (PAC) deletes or updates are incorporated."

**RSS Feeds (`/about/rss-feeds`, verbatim):**

> "Most current browsers include an RSS component, allowing the user to subscribe to and aggregate feeds."

> "Latest Filings. Using the Latest Filings Search, you can subscribe to all filings, or filter by company, CIK, or
> Form Type."

The page links to the example feed
`/cgi-bin/browse-edgar?action=getcurrent&type=10-k&company=&dateb=&owner=include&start=0&count=40&output=atom`, which
has the same shape as Study B's targets.

## 4. Decision and registry change

**Decision: certify both, with `retrieval = false`, and flag the robots.txt conflict for the human.**

- **CT.gov** (`[clinicaltrials]`, host prefix `clinicaltrials.gov/api/v2/`, basis "official API"). The official API
  page explicitly asks API clients to poll `/api/v2/version`. The terms cover data "independent of format and method of
  acquisition", at no charge, for everyone.
- **SEC** (`[[sec.terms]]` host `www.sec.gov/cgi-bin/browse-edgar`, basis "permitting clause"). The SEC offers the
  Latest Filings feed, filtered by form type, for subscription (that is, polling by feed readers). It explicitly
  accommodates declared scripted access up to 10 requests a second. Study B sends 3 requests a minute with
  `SEC_USER_AGENT`.
- **Why robots.txt does not decide it.** Both `Disallow` lines read as instructions to crawlers. CT.gov's sits beside
  the comment "Allow access to the internal API to let SPA function properly", and a public REST API published with an
  OpenAPI spec for generating client code is useless unless clients call it. The SEC distinguishes crawling, which it
  forbids, from declared scripted access, which it allows. Study B's poller fetches fixed URLs and follows no links.
  This is an interpretation, not an explicit grant. **It is the remaining uncertainty**, and it is written into both
  certificates' notes so a human can overrule it by deleting the two records. `retrieval = false` keeps both hosts off
  the stage 10 proxy allowlist. `ops/capture-b.nix` is still not wired into `ops/workloads.nix`.
- **Effect:** `nix build --builders '' --cores 2 --max-jobs 1 --no-link --print-out-paths
  .#checks.x86_64-linux.capture-b-plan` now prints an empty uncertified list (a single newline). Before this change it
  listed all six targets.

## 5. Offline `master.idx` reconciler (`fabric/ocaml/src/capture_b.ml`)

`getcurrent` lists only the latest 100 filings of a form type. A burst between two 60-second polls, or a poller
outage, therefore hides filings, and the poller's "full feed with no overlap" flag only hints at this. The nightly
master index is the complete list for a date. New functions:

- `parse_master_index` reads daily (`YYYYMMDD`) and full or quarterly (`YYYY-MM-DD`) master indexes. It fails closed,
  with the line number, on a missing header or rule, a bad CIK, date or form, a file name that is not
  `edgar/data/<own CIK>/<accession>.txt`, or a repeated (accession, CIK) pair. A company name containing `|` is kept
  whole.
- `reg_st_deemed_filing_date` gives the Rule 13 filing date: the same business day if the filing was accepted by
  17:30:00 ET, or by 22:00:00 ET for Forms 3, 4, 5 and their amendments, per the quote above; otherwise the next
  business day.
- `feed_sightings_of_ledger` keeps the earliest present `Edgar_getcurrent` row per accession.
- `reconcile_master_index` sorts each tracked index filing into one of:
  - `Seen`: public no earlier than max(first receipt, `updated`, Rule 13 earliest dissemination).
  - `Missed_by_feed`: recovered at max(index receipt, 06:00 ET on the date filed), because the index has no acceptance
    times.
  - `Filing_date_mismatch`: the index date differs from the date implied by the feed's acceptance time.

  It also reports `Absent_from_index` (a feed sighting deemed filed on a covered date but not in the index) and
  covered dates that the business-day calendar rejects. It refuses an index received before 06:00 ET on its latest
  date filed, which would mean a clock fault or a misdated file.

Tests (`fabric/ocaml/test/capture_b_master_idx_test.ml`) use invented CIKs, accessions and companies dated
October 2026, before the forward window, plus one EST case in March 2026.

## 6. Limitations

- `getcurrent_type_matches` assumes EDGAR's `type=` filter is a prefix match ("10-K" also covers 10-K/A and 10-KT).
  This was not verified, because no live feed was requested. Erring wide only adds reported misses.
- The reconciler has no CLI, receipt format or schedule yet. `ops/capture-b.nix`, outside this worker's scope, still
  says "Not here yet: the nightly EDGAR master.idx (capture_b.ml has no parser for it)". Scheduling the nightly fetch
  is follow-up work. `www.sec.gov/Archives/edgar/` is already certified, and robots.txt allows the index paths.
- Rule 13's 22:00 ET deadline is applied to Forms 3, 4, 5 only, as the quoted SEC page states. The existing
  `reg_st_earliest_dissemination_utc_ns` still uses 17:30 for every form, which errs late (conservative) for
  ownership forms.
- The holiday calendar has no ad hoc closures (for example, a national day of mourning). The reconciler reports such
  dates as `off_calendar_dates` rather than failing.
