#!/usr/bin/env bash
# Check tool profiles against profiles/SCHEMA.md in testFramer.
# usage: lint-profile.sh <profile.md> ...
# For each file it prints one line per problem, as <file>:<line>: <problem>,
# then a count, and the exit status is 1. A clean file prints its counts. A
# missing file or no arguments exits 2.
# Bash and POSIX awk only, so it runs in a working repo whatever the SUT's
# language. It checks the schema's Checklist, plus the shapes the schema's
# sections describe, as far as python.md (the finished example) follows them.
set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "usage: lint-profile.sh <profile.md> ..." >&2
  exit 2
fi
for f in "$@"; do
  [[ -f $f ]] || { echo "lint-profile.sh: no such file: $f" >&2; exit 2; }
done

read -r -d '' prog <<'AWK' || true
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function bare(s) { gsub(/`/, "", s); return trim(s) }
function isdate(s) { return s ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ }
function problem(line, msg) {
  nprob++
  print (line ? file ":" line ": " : file ": ") msg
}

# Split a table row into c[1..n] and return n. An escaped \| stays in its cell.
function cells(row, c,    m, i, parts) {
  gsub(/\\\|/, "\001", row)
  row = trim(row); sub(/^\|/, "", row); sub(/\|$/, "", row)
  m = split(row, parts, "|")
  for (i = 1; i <= m; i++) { c[i] = trim(parts[i]); gsub("\001", "|", c[i]) }
  return m
}

function frontmatter(line,    k, key, val) {
  sub(/[ \t]+#.*$/, "", line)
  if (trim(line) == "") return
  k = index(line, ":")
  if (!k) { problem(NR, "front matter line '" line "' isn't <key>: <value>"); return }
  key = trim(substr(line, 1, k - 1)); val = trim(substr(line, k + 1))
  if (!(key in KEYOK)) problem(NR, "front matter key '" key "' isn't one of profile, kind, origin, checked, devbox")
  FM[key] = val; FMLINE[key] = NR
}

# The first non-blank line of a section tells empty and None. sections apart.
function content() {
  if (sec == "") return
  if (!seccount) secfirst = trim($0)
  seccount++
}

function endsection() {
  if (!(sec in SECIDX)) return
  if (!seccount) {
    EMPTY[sec] = 1
    problem(secline, "'## " sec "' is empty. Write None. and a one-sentence reason")
  } else if (secfirst ~ /^None\./) {
    NONE[sec] = 1
    if (secfirst == "None." && seccount == 1) problem(secline, "'## " sec "' says None. with no reason")
  }
}

function h2(line,    name, idx) {
  endsection()
  name = trim(substr(line, 4))
  if (!nh2 && !h1) problem(NR, "no H1 title before '## " name "'")
  nh2++
  seccount = 0; secfirst = ""; secline = NR; curtool = 0; afterfence = 0
  if (name in SECAT) { problem(NR, "second '## " name "'"); sec = "dup:" name; return }
  SECAT[name] = NR
  if (!(name in SECIDX)) {
    problem(NR, "unexpected H2 '## " name "'. The seven, in order: " SECLIST)
    sec = "unknown:" name
    return
  }
  idx = SECIDX[name]
  if (idx < maxsec) problem(NR, "'## " name "' comes after '## " SEC[maxsec] "'. The seven, in order: " SECLIST)
  else maxsec = idx
  sec = name
}

function table(row,    n, c, start) {
  if (row ~ /^[ \t]*\|[-:| \t]+$/ && row ~ /-/) { prevtable = 1; return }
  start = !prevtable
  prevtable = 1
  n = cells(row, c)
  if (sec == "Detection") {
    if (!dethead) {
      dethead = 1
      if (!(n == 2 && c[1] == "Signal" && c[2] == "Means"))
        problem(NR, "Detection table header is '" trim(row) "', want '| Signal | Means |'")
      return
    }
    detrows++
    if (n != 2) problem(NR, "Detection row has " n " cells, want 2")
    else if (c[1] == "" || c[2] == "") problem(NR, "Detection row has an empty cell")
  } else if (sec == "Environment") {
    if (start && n == 3 && c[1] == "Package" && c[2] == "Add when" && c[3] == "Version checked") envtable = 1
  } else if (sec == "Candidates") {
    if (!candhead) {
      candhead = 1
      if (!(n == 4 && c[1] == "Job" && c[2] == "Candidate" && c[3] == "Fits when" && c[4] == "Cost"))
        problem(NR, "Candidates table header is '" trim(row) "', want '| Job | Candidate | Fits when | Cost |'")
      return
    }
    if (n != 4) { problem(NR, "Candidates row has " n " cells, want 4"); return }
    nrow++
    RLINE[nrow] = NR; RJOB[nrow] = c[1]; RCAND[nrow] = bare(c[2]); RFITS[nrow] = c[3]; RCOST[nrow] = c[4]
  }
}

function newtool(name) {
  ntool++
  TNAME[ntool] = name; TLINE[ntool] = NR; TORDER[ntool] = ""; TRECS[ntool] = 0
  if (bare(name) in TIDX) problem(NR, "second '### " name "' under Tools")
  else TIDX[bare(name)] = ntool
  curtool = ntool
}

# The four fields lead each tool, so a field after its first record is prose.
function toolfield(line,    k, f) {
  if (TRECS[curtool]) return
  line = substr(line, 3)
  k = index(line, ":")
  f = substr(line, 1, k - 1)
  if (!(f in FIELDOK) || ((curtool, f) in TVAL)) return
  TVAL[curtool, f] = trim(substr(line, k + 1)); TVLINE[curtool, f] = NR
  TORDER[curtool] = TORDER[curtool] (TORDER[curtool] == "" ? "" : ", ") f
}

function startrec(    s, k) {
  inrec = 1; RECLINE = NR; RECSEC = sec; lastf = ""
  split("", recseen); split("", recval)
  s = substr($0, 4)
  k = index(s, "`")
  RECCMD = k ? substr(s, 1, k - 1) : s
  if (sec == "Tools" && curtool) TRECS[curtool]++
}

function subbullet(line,    f, v) {
  sub(/^[ \t]+- /, "", line)
  f = ""; v = ""
  if (match(line, /^[A-Za-z_-]+:/)) { f = substr(line, 1, RLENGTH - 1); v = trim(substr(line, RLENGTH + 1)) }
  if (f == "does" || f == "result" || f == "checked") { recseen[f] = 1; recval[f] = v; lastf = f; return }
  problem(NR, "record `" RECCMD "` has a '" (f != "" ? f : trim(line)) "' sub-bullet. Records hold does, result and checked")
  lastf = ""
}

function closerec(    i, f, v, d) {
  if (!inrec) return
  inrec = 0; nrec++
  if (RECSEC == "Pre-warm") prewarm++
  for (i = 1; i <= 3; i++) {
    f = RF[i]
    if (!(f in recseen)) problem(RECLINE, "record `" RECCMD "` has no " f)
    else if (recval[f] == "") problem(RECLINE, "record `" RECCMD "` has an empty " f)
  }
  v = recval["checked"]
  if (v == "") return
  d = substr(v, 1, 10)
  if (isdate(d)) {
    if (mindate == "" || d < mindate) { mindate = d; mincmd = RECCMD }
  } else if (!index(v, "[claude] unverified")) {
    problem(RECLINE, "record `" RECCMD "` checked is '" v "', want <YYYY-MM-DD>, <where>, <versions> or [claude] unverified")
  }
}

# A pitfall runs from a paragraph that opens in bold to the next one. A
# paragraph straight after a code block continues the pitfall above it.
function pitline(line) {
  if (!inpara) {
    if (line ~ /^\*\*/) {
      closepit()
      PITLINE = NR; PITTEXT = ""
      if (match(line, /^\*\*([^*]|\*[^*])*\*\*/)) PITTITLE = substr(line, 1, RLENGTH)
      else PITTITLE = substr(line, 1, 40)
    } else if (!(seccount == 1 && line ~ /^None\./) && !(PITLINE && afterfence)) {
      problem(NR, "Pitfalls paragraph doesn't start with the symptom in bold")
    }
    afterfence = 0
  }
  inpara = 1
  if (PITLINE) PITTEXT = PITTEXT " " line
}

function closepit() {
  if (!PITLINE) return
  if (PITTEXT !~ /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/ && !index(PITTEXT, "[claude] unverified"))
    problem(PITLINE, "pitfall '" PITTITLE "' has no Checked <date> or [claude] unverified")
  PITLINE = 0; PITTEXT = ""
}

function sourceline(line) {
  SRCTEXT = SRCTEXT "\n" line
  if (secfirst ~ /^None\./) return
  if (line !~ /^- .+: https?:\/\/[^ ]+ \((read|link checked) [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\)$/)
    problem(NR, "Sources line isn't '- <title>: <URL> (read <date>)' or '(link checked <date>)'")
}

function usable(s) { return (s in SECAT) && !(s in NONE) && !(s in EMPTY) }

BEGIN {
  nsec = split("Detection Environment Candidates Tools Pitfalls Pre-warm Sources", SEC, " ")
  for (i = 1; i <= nsec; i++) SECIDX[SEC[i]] = i
  SECLIST = "Detection, Environment, Candidates, Tools, Pitfalls, Pre-warm, Sources"
  njob = split("E2E API Component Unit Coverage Property Mutation Chaos", JOB, " ")
  for (i = 1; i <= njob; i++) JOBIDX[JOB[i]] = i
  JOBLIST = "E2E, API, Component, Unit, Coverage, Property, Mutation, Chaos"
  nkey = split("profile kind origin checked devbox", KEY, " ")
  for (i = 1; i <= nkey; i++) KEYOK[KEY[i]] = 1
  split("jobs package version docs", FIELD, " ")
  for (i = 1; i <= 4; i++) FIELDOK[FIELD[i]] = 1
  split("does result checked", RF, " ")
  base = file; sub(/^.*\//, "", base)
  stem = base; sub(/\.md$/, "", stem)
}

{ sub(/\r$/, "") }

NR == 1 && $0 == "---" { infm = 1; hadfm = 1; next }
NR == 1 { problem(1, "no front matter. Line 1 must be ---") }
infm {
  if ($0 == "---") infm = 0
  else frontmatter($0)
  next
}

/^[ \t]*(```|~~~)/ {
  closerec()
  content()
  infence = !infence
  if (!infence) afterfence = 1
  inpara = 0; prevtable = 0
  next
}
infence { next }

inrec {
  if ($0 ~ /^[ \t]+- /) { subbullet($0); next }
  if ($0 ~ /^[ \t]+[^ \t]/) { if (lastf != "") recval[lastf] = recval[lastf] " " trim($0); next }
  closerec()
}

/^[ \t]*$/ { inpara = 0; prevtable = 0; next }

/^# / { closepit(); if (!nh2) h1++; inpara = 0; next }
/^## / { closepit(); h2($0); inpara = 0; prevtable = 0; next }
/^### / {
  closepit(); content()
  if (sec == "Tools") newtool(trim(substr($0, 5)))
  else curtool = 0
  inpara = 0; prevtable = 0
  next
}

/^- `/ && sec != "Sources" { content(); startrec(); inpara = 0; next }

{
  content()
  line = trim($0)
  if ($0 ~ /^[ \t]*\|/) table($0)
  else prevtable = 0
  if (sec == "Sources") sourceline(line)
  if (sec == "Pitfalls") pitline(line)
  if (sec == "Tools" && curtool && $0 ~ /^- [A-Za-z]+:/) toolfield($0)
}

END {
  if (infm) problem(0, "front matter has no closing ---")
  closerec(); closepit(); endsection()

  if (hadfm) {
    for (i = 1; i <= nkey; i++) if (!(KEY[i] in FM)) problem(0, "front matter has no '" KEY[i] ":'")
    if (("profile" in FM) && FM["profile"] != stem)
      problem(FMLINE["profile"], "profile is '" FM["profile"] "' but the file is " base)
    if (("kind" in FM) && FM["kind"] != "language" && FM["kind"] != "cross-language")
      problem(FMLINE["kind"], "kind is '" FM["kind"] "', want language or cross-language")
    if (("origin" in FM) && FM["origin"] != "preset" && FM["origin"] != "researched")
      problem(FMLINE["origin"], "origin is '" FM["origin"] "', want preset or researched")
    if (("devbox" in FM) && FM["devbox"] !~ /^\[.*\]$/)
      problem(FMLINE["devbox"], "devbox is '" FM["devbox"] "', want a list like [python@3.13]")
    if ("checked" in FM) {
      if (!isdate(FM["checked"]))
        problem(FMLINE["checked"], "checked is '" FM["checked"] "', want YYYY-MM-DD")
      else if (mindate != "" && FM["checked"] != mindate)
        problem(FMLINE["checked"], "checked is " FM["checked"] " but the oldest command record is " mindate " (`" mincmd "`). Set checked to " mindate)
    }
  }

  for (i = 1; i <= nsec; i++)
    if (!(SEC[i] in SECAT)) problem(0, "missing H2 '## " SEC[i] "'. The seven, in order: " SECLIST)

  if (usable("Detection")) {
    if (!dethead) problem(SECAT["Detection"], "Detection has no '| Signal | Means |' table")
    else if (!detrows) problem(SECAT["Detection"], "Detection table has no rows")
  }
  if (usable("Environment") && !envtable)
    problem(SECAT["Environment"], "Environment has no '| Package | Add when | Version checked |' table")
  if (usable("Pre-warm") && !prewarm)
    problem(SECAT["Pre-warm"], "'## Pre-warm' has no command records. Use them, with one install from the cache alone, or write None. and a reason")
  if (FM["origin"] == "researched" && ("Sources" in NONE))
    problem(SECAT["Sources"], "a researched profile cites its sources, so '## Sources' can't be None.")

  for (t = 1; t <= ntool; t++) {
    nm = "'### " TNAME[t] "'"
    missing = 0
    for (j = 1; j <= 4; j++) {
      f = FIELD[j]
      if (!((t, f) in TVAL)) { problem(TLINE[t], nm " has no " f " field"); missing = 1 }
      else if (TVAL[t, f] == "") problem(TVLINE[t, f], nm " " f " field is empty")
    }
    if (!missing && TORDER[t] != "jobs, package, version, docs")
      problem(TLINE[t], nm " fields are " TORDER[t] ". Want jobs, package, version, docs")
    if ((t, "jobs") in TVAL) {
      n = split(TVAL[t, "jobs"], parts, ",")
      for (j = 1; j <= n; j++) {
        jb = trim(parts[j])
        if (jb == "") continue
        if (jb in JOBIDX) TJOB[t, jb] = 1
        else problem(TVLINE[t, "jobs"], nm " jobs lists '" jb "', which isn't a job. Jobs are " JOBLIST)
      }
    }
    if (((t, "docs") in TVAL) && TVAL[t, "docs"] != "") {
      n = split(TVAL[t, "docs"], parts, "[ ,<>`]+")
      urls = 0
      for (j = 1; j <= n; j++) {
        u = parts[j]; sub(/[).;]+$/, "", u)
        if (u !~ /^https?:\/\//) continue
        urls++
        if (!index(SRCTEXT, u)) problem(TVLINE[t, "docs"], nm " docs link " u " isn't in Sources")
      }
      if (!urls) problem(TVLINE[t, "docs"], nm " docs has no URL")
    }
  }

  if ("Candidates" in SECAT) {
    if (!candhead) problem(SECAT["Candidates"], "Candidates has no table. Copy it from the Skeleton in SCHEMA.md")
    else {
      maxj = 0
      for (r = 1; r <= nrow; r++) {
        job = RJOB[r]; cand = RCAND[r]
        if (!(job in JOBIDX)) { problem(RLINE[r], "Candidates job '" job "' isn't one of " JOBLIST); continue }
        jobrows[job]++
        if (JOBIDX[job] < maxj) problem(RLINE[r], "Candidates row for " job " comes after a " JOB[maxj] " row. Jobs go " JOBLIST)
        else maxj = JOBIDX[job]
        if (cand == "") { problem(RLINE[r], "Candidates row for " job " has an empty Candidate cell"); continue }
        if (cand == "None.") {
          jobnone[job]++
          if (RFITS[r] == "") problem(RLINE[r], "Candidates None. row for " job " needs the reason in Fits when")
          continue
        }
        label = job " (" cand ")"
        if (RFITS[r] == "") problem(RLINE[r], "Candidates row for " label " has an empty Fits when cell")
        if (RCOST[r] == "") problem(RLINE[r], "Candidates row for " label " has an empty Cost cell")
        if (cand ~ /^[A-Za-z0-9][A-Za-z0-9._-]*\.md$/) continue
        if (!(cand in TIDX)) {
          problem(RLINE[r], "Candidates names '" cand "' for " job ", but Tools has no '### " cand "'. Use a Tools H3 name, another profile's file name such as browser.md, or None.")
          continue
        }
        named[cand] = 1
        t = TIDX[cand]
        if (((t, "jobs") in TVAL) && !((t, job) in TJOB))
          problem(RLINE[r], "Candidates names '" cand "' for " job ", but its jobs field doesn't list " job)
      }
      for (j = 1; j <= njob; j++) {
        job = JOB[j]
        if (!jobrows[job]) problem(SECAT["Candidates"], "Candidates has no row for " job ". Add one, with None. and a reason if no tool fits")
        else if (jobnone[job] && jobrows[job] > 1) problem(SECAT["Candidates"], "Candidates has None. and another row for " job ". None. stands alone")
      }
      for (t = 1; t <= ntool; t++)
        if (!(bare(TNAME[t]) in named)) problem(TLINE[t], "'### " TNAME[t] "' isn't named in Candidates")
    }
  }

  if (nprob) {
    print file ": " nprob (nprob == 1 ? " problem" : " problems")
    exit 1
  }
  print file ": valid, " nrec " command records, " nrow " candidate rows, " ntool " tools"
}
AWK

status=0
for f in "$@"; do
  awk -v file="$f" "$prog" "$f" || status=1
done
exit "$status"
