#!/usr/bin/env bash
# Tests for the spells that read or convert files.
# Run it from anywhere: tests/spells-documents.sh
#
# tests/lib/checks.sh has the helpers: expect, in_dir, with_stand_ins and more.

# Many checks hand a line of shell to `bash -c` in single quotes, so that it
# runs later, inside the check. shellcheck takes that for a mistake.
# shellcheck disable=SC2016

# shellcheck source=tests/lib/checks.sh
source "$(dirname "$0")/lib/checks.sh"

# --- jpg2jxl -----------------------------------------------------------------
mkdir pics
cp "$SPELLS/tests/fixtures/photo.jpg" pics/one.jpg
cp "$SPELLS/tests/fixtures/photo.jpg" "pics/two words.JPEG"

expect "2 converted, 0 skipped, 0 failed" jpg2jxl pics jxl
expect "0 converted, 2 skipped, 0 failed" jpg2jxl pics jxl
echo "not a picture" >notes.txt
expect "is not a .jpg/.jpeg file" jpg2jxl notes.txt

# --- cxls, cdoc, chtml and cpdf ----------------------------------------------
# Each fixture holds the same small report, saved in a different format.
fixtures=$SPELLS/tests/fixtures

expect "│ Ada    │      42 │ 2024-03-01 │" cxls "$fixtures/sample.xlsx"
expect "│ Linus  │     7.5 │ 2025-01-15 │" cxls "$fixtures/sample.xls"
expect "Hello from the second sheet" cxls "$fixtures/sample.ods" --sheet 2
expect $'Scores\nNotes' cxls "$fixtures/sample.xlsx" --list
expect "has no sheet 'Nope'. Its sheets are: Scores, Notes." cxls "$fixtures/sample.xlsx" --sheet Nope
expect "is not a spreadsheet" cxls "$fixtures/sample.pdf"

expect '<h1 id="quarterly-report">Quarterly Report</h1>' cdoc "$fixtures/sample.docx"
# pandoc drops the header row of an .odt table, unless cdoc steps in.
expect "<td>Name</td>" cdoc "$fixtures/sample.odt"
expect "This is a <strong>sample</strong> document" cdoc "$fixtures/sample.doc"
expect "is not a .docx, .odt or .doc file" cdoc "$fixtures/sample.pdf"

# From a pipe, as chtml reads when it gets no file.
doc_as_markdown() { cdoc "$1" | chtml; }

expect "| Ada   | 42    |" chtml "$fixtures/sample.html"
expect "This is a **sample** document with a [link](https://example.com)." doc_as_markdown "$fixtures/sample.docx"
expect "'nope.html' not found" chtml nope.html

expect "## **Highlights**" cpdf "$fixtures/sample.pdf"
expect "|Linus|7|" cpdf "$fixtures/sample.pdf"
expect "is not a PDF file" cpdf "$fixtures/sample.html"

# A reader that stops early, as `| head` does, ends the spell quietly. The same
# file many times over is more than the spell can print before it notices.
# into_a_closed_pipe <times> <spell> <file>: its exit status, and its errors.
into_a_closed_pipe() {
  local times=$1 spell=$2 file=$3 files=() i
  for ((i = 0; i < times; i++)); do files+=("$file"); done
  "$spell" "${files[@]}" 2>closed-pipe-errors | true
  echo "exit status ${PIPESTATUS[0]}, errors: $(cat closed-pipe-errors)."
}
expect "exit status 1, errors: ." into_a_closed_pipe 100 cxls "$fixtures/sample.xlsx"
expect "exit status 1, errors: ." into_a_closed_pipe 100 cpdf "$fixtures/sample.pdf"

# --- excoveralls-report ------------------------------------------------------
mkdir -p coverage/cover
cat >coverage/cover/excoveralls.html <<'HTML'
<span class="cov high">100.0</span> <a href="#lib/app/a.ex"><span class="dirname">lib/app/</span><span class="basename">a.ex</span></a>
<span class="cov none">0.0</span> <a href="#lib/app/b.ex"><span class="dirname">lib/app/</span><span class="basename">b.ex</span></a>
<span class="cov medium">50.0</span> <a href="#lib/app/orders/c.ex"><span class="dirname">lib/app/orders/</span><span class="basename">c.ex</span></a>
<span class="cov high">80.0</span> <a href="#lib/app_web/live/d.ex"><span class="dirname">lib/app_web/live/</span><span class="basename">d.ex</span></a>
<span class="cov high">90.0</span> <a href="#lib/mix/tasks/e.ex"><span class="dirname">lib/mix/tasks/</span><span class="basename">e.ex</span></a>
HTML

expect "5 files, 64.0% average coverage" in_dir coverage excoveralls-report
expect "lib/app/a.ex,100.0,high" cat coverage/cover/coverage_report.csv
# Files are grouped by the folder under the app's own folder, whatever the
# app is called. The web layer is one group.
expect "| (root) | 2 | 50.0% | 0.0% | 100.0% |" cat coverage/cover/coverage_report.md
expect "| orders/ | 1 | 50.0% |" cat coverage/cover/coverage_report.md
expect "| web/ | 1 | 80.0% |" cat coverage/cover/coverage_report.md
expect "| mix/ | 1 | 90.0% |" cat coverage/cover/coverage_report.md

# One file on each side of every limit between two levels, and the whole of
# what the spell writes and prints.
mkdir -p levels/cover
for pct in 100.0 99.9 80.0 79.9 50.0 49.9 0.1 0.0; do
  echo "<span class=\"cov x\">$pct</span> <a href=\"#lib/app/at-$pct.ex\"><span class=\"dirname\">lib/app/</span><span class=\"basename\">at-$pct.ex</span></a>"
done >levels/cover/excoveralls.html

cat >levels/printed <<'TEXT'
◆ Parsing cover/excoveralls.html
Wrote cover/coverage_report.md ✓
Wrote cover/coverage_report.csv ✓

  Bucket        Files   Share
  ────────────  ─────  ──────
  100%              1     12%
  80-99%            2     25%
  50-79%            2     25%
  1-49%             2     25%
  0%                1     12%

◆ 8 files, 57.5% average coverage
TEXT
expect "$(cat levels/printed)" in_dir levels excoveralls-report
cat >levels/csv <<'TEXT'
file,coverage_pct,level
lib/app/at-0.0.ex,0.0,none
lib/app/at-0.1.ex,0.1,low
lib/app/at-49.9.ex,49.9,low
lib/app/at-50.0.ex,50.0,medium
lib/app/at-79.9.ex,79.9,medium
lib/app/at-80.0.ex,80.0,high
lib/app/at-99.9.ex,99.9,high
lib/app/at-100.0.ex,100.0,high
TEXT
expect "$(cat levels/csv)" cat levels/cover/coverage_report.csv
cat >levels/markdown <<'TEXT'
# Coverage Report

Generated from: cover/excoveralls.html

## Summary

| Metric | Value |
|--------|-------|
| Total files | 8 |
| Average coverage | 57.5% |
| Files at 100% | 1 (12%) |
| Files at 80-99% | 2 (25%) |
| Files at 50-79% | 2 (25%) |
| Files at 1-49% | 2 (25%) |
| Files at 0% | 1 (12%) |

## Coverage by Module Group

| Module | Files | Avg Coverage | Min | Max |
|--------|-------|-------------|-----|-----|
| (root) | 8 | 57.5% | 0.0% | 100.0% |

## Files with 0% Coverage

- `lib/app/at-0.0.ex`

## Files with Low Coverage (1-49%)

| File | Coverage |
|------|----------|
| `lib/app/at-0.1.ex` | 0.1% |
| `lib/app/at-49.9.ex` | 49.9% |

## Files with Medium Coverage (50-79%)

| File | Coverage |
|------|----------|
| `lib/app/at-50.0.ex` | 50.0% |
| `lib/app/at-79.9.ex` | 79.9% |

## All Files (sorted by coverage, ascending)

| File | Coverage | Level |
|------|----------|-------|
| `lib/app/at-0.0.ex` | 0.0% | none |
| `lib/app/at-0.1.ex` | 0.1% | low |
| `lib/app/at-49.9.ex` | 49.9% | low |
| `lib/app/at-50.0.ex` | 50.0% | medium |
| `lib/app/at-79.9.ex` | 79.9% | medium |
| `lib/app/at-80.0.ex` | 80.0% | high |
| `lib/app/at-99.9.ex` | 99.9% | high |
| `lib/app/at-100.0.ex` | 100.0% | high |
TEXT
expect "$(cat levels/markdown)" cat levels/cover/coverage_report.md

# --- fulldoctest (only what it would run; the real thing downloads GHC) ------
expect "haskellPackages.doctest --run" fulldoctest --dry-run -p gloss Demo.hs -- --verbose

finish
