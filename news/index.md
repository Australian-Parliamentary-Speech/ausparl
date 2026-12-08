# Changelog

## ausparl 0.2.0

- ausparl now uses database version 1.22
  (<doi:10.5281/zenodo.24906063>), built from Hansard CSV 1.22 with
  ausparlbuild 1.2.0 (schema 7.0.1).
  [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  installs it beside any 1.0.0 copy you have; delete the old folder
  under `tools::R_user_dir("ausparl", "cache")` to free 9.5 GB. Changes
  in the data:
  - It adds the last 12 sitting days of 2026 (to 26 November 2026), and
    uses ParlInfo’s revised proofs for 56 other days of 2026.
  - Non-speech rows that name a member (written questions and answers,
    petitions, notices of motion, incorporated documents and tables) now
    carry the member’s `PHID`: 609,313 rows that had none. They are
    still procedural rows, so
    [`get_speeches()`](https://australian-parliamentary-speech.github.io/ausparl/reference/get_speeches.md)
    and
    [`get_speech_turns()`](https://australian-parliamentary-speech.github.io/ausparl/reference/get_speech_turns.md)
    return the same rows as before;
    [`get_actions()`](https://australian-parliamentary-speech.github.io/ausparl/reference/get_actions.md)
    and the `add_*()` helpers now link them to the member.
  - [`get_interjections()`](https://australian-parliamentary-speech.github.io/ausparl/reference/get_interjections.md)
    (and `n_interjections_received` in
    [`member_activity()`](https://australian-parliamentary-speech.github.io/ausparl/reference/member_activity.md)
    and its kin) targets are always a speech, question, answer or quote;
    with 1.0.0, 18,087 pointed at a procedural row.
  - [`get_provenance()`](https://australian-parliamentary-speech.github.io/ausparl/reference/get_provenance.md)
    fills `schema_generation` for every sitting day.
- The database now has its own Zenodo record on the project’s account
  (concept <doi:10.5281/zenodo.24906062>). Version 1.0.0 stays at
  <doi:10.5281/zenodo.24452577>
  ([\#17](https://github.com/Australian-Parliamentary-Speech/ausparl/issues/17)).
- The README acknowledges the HASS Digital Research Hub (HDRH),
  Australian National University, which first built the database.
- The bundled sample database (`db_connect(sample = TRUE)`) is rebuilt
  from database 1.22 (schema 7.0.1). It still has eight sitting days,
  one per chamber and XML era; the House day of the v2.2 era is now 20
  January 2026 (was 29 February 2024). It has 1,461 actions and 307
  members
  ([\#19](https://github.com/Australian-Parliamentary-Speech/ausparl/issues/19)).
- [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  downloads the database over several connections at once, 8 by default,
  set with the new `connections` argument or
  `options(ausparl.download_connections = )`. Zenodo is in Geneva, and
  far from Europe one connection is limited by the distance rather than
  by your bandwidth. From Canberra the whole 9.4 GB database took 36
  minutes over 8 connections (4.4 MB/s, MD5 check included), against
  about 5 hours over one connection (0.5 MB/s); on the ANU campus
  network the 9.5 GB database 1.22 took 20 minutes (8 MB/s)
  ([\#19](https://github.com/Australian-Parliamentary-Speech/ausparl/issues/19)).
  The pieces are written into the one partial file, so no extra disk
  space is needed; a `hansard.duckdb.part.ranges` file beside it records
  each piece’s progress, so an interrupted download still resumes. A
  partial download from an earlier ausparl is finished over one
  connection. The checksum check, the lock and background downloads are
  unchanged
  ([\#15](https://github.com/Australian-Parliamentary-Speech/ausparl/issues/15)).

## ausparl 0.1.4

- The database version is now named as on its Zenodo record: `1.0.0`. It
  is the same database (same file and checksum) that earlier releases
  pinned under a longer label.
  [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  and
  [`db_connect()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_connect.md)
  recognise a copy you downloaded with an earlier release by its
  checksum, and move it under the new name instead of downloading it
  again. A copy downloaded with `db_download(dir = )` is relabelled in
  place.
- DESCRIPTION records the database file’s MD5 checksum
  (`Config/ausparl/data_md5`), so that check needs no network.
- The error
  [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  gives when a download into the same place is already running is now
  built without variables used only inside the message template, so the
  package lints clean. The message itself is unchanged; a new test
  covers it in full.

## ausparl 0.1.3

- [`db_connect()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_connect.md)
  with no arguments now also finds the full database used earlier in the
  session (as
  [`db_info()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_info.md)
  and the query functions already did), and `hansard.duckdb` in the
  working directory or its `dataset/` folder, where
  `db_download(dir = )` puts it. It says which file it opened, and the
  “no database” error explains where such copies are found.

## ausparl 0.1.2

- The “Getting started” vignette is held back from this release while it
  is revised.
  [`vignette("database")`](https://australian-parliamentary-speech.github.io/ausparl/articles/database.md)
  remains; the worked example in `example/` covers a first analysis.
- `db_download(background = TRUE)` downloads the database in the
  background, so you can keep working: as a background job in RStudio,
  or in a separate R process elsewhere.
- [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  keeps a lock file next to the partial download, so a second download
  into the same place cannot corrupt it. Calling
  [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  while one runs reports its progress.
- In a background job,
  [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  shows curl’s progress bar, which it otherwise shows only in
  interactive sessions.
- [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  no longer deletes the download when its checksum cannot be computed
  (the file is missing or unreadable, for example because a second
  download into the same place removed it). It keeps the partial file
  and says how to resume. It also says that the checksum step takes
  about a minute.

## ausparl 0.1.1

- Added authors: Pat Leslie, Marija Taflaga, Kenneth Benoit, Rohan
  Alexander and Keith Dowding, alongside Guangnan Zhu. Pat Leslie is now
  the maintainer.
- Tests pass with duckdb 2.x, which keeps one database instance per
  file: the raw test connection opens its own copy of the sample.
  [`db_connect()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_connect.md)
  explains the error duckdb 2.x gives when another connection holds the
  file with different settings.
- Added `CITATION.cff` and a suggested citation in the README.
- The worked example in `example/` shows how to connect:
  `db_connect(sample = TRUE)` for the bundled sample, or
  `db_connect(path = )` for a full copy.
- New vignette,
  [`vignette("database")`](https://australian-parliamentary-speech.github.io/ausparl/articles/database.md):
  a guide to the tables, identifiers, turn types, speaker resolution,
  date-scoped context views and provenance of the Hansard database. It
  runs on the bundled sample database.
- The package help page,
  [`?ausparl`](https://australian-parliamentary-speech.github.io/ausparl/reference/ausparl-package.md),
  now gives an overview of the functions by task, the common arguments,
  the package options and the environment variables.
- `citation("ausparl")` lists all authors and the pinned database
  version and its DOI.
- Added a pkgdown configuration for a documentation website.

## ausparl 0.1.0

- First release: read-only query access to the Australian Hansard DuckDB
  database, with
  [`db_download()`](https://australian-parliamentary-speech.github.io/ausparl/reference/db_download.md)
  for the pinned database version (1.0.0), table getters, speech and
  turn queries, full-text search, date-scoped context joins, activity
  summaries,
  [`as_corpus()`](https://australian-parliamentary-speech.github.io/ausparl/reference/as_corpus.md)
  for quanteda and
  [`result_provenance()`](https://australian-parliamentary-speech.github.io/ausparl/reference/result_provenance.md).
