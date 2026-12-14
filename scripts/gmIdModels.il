; gmIdModels.il -- gm/Id Toolbox 2.0.0: model files and process corners
; Copyright (c) 2026 Samarth Walse. All rights reserved.
; https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso
;
; Loaded by gmIdToolbox.il after gmIdSupport.il. Finds, without running a
; simulation and without changing the PDK, the Spectre model files and the
; section (process corner) a device pair needs:
;   - the corners a library offers (the Corner list of the Characterization
;     window): gmIdModelCorners(lib)
;   - the model plan of a run: which files and sections to include for the
;     chosen corner, from the PDK's own settings (ADE model files, the
;     library's model folders) or from the Model files typed in the window
;   - the discovery report printed at Validate: gmIdDiscoverModels()
; Standard C-style SKILL; developed and tested on Virtuoso IC25.1.

unless(boundp('gmIdModelDiscoveryState)
  gmIdModelDiscoveryState = makeTable('gmIdModelDiscoveryState nil))

procedure(gmIdMdRevision() gmIdToolboxRevision())

; What another Toolbox revision loaded in this session kept (the
; corners of each library, section names, the last plan) is dropped.
unless(gmIdModelDiscoveryState['revision] == gmIdMdRevision()
  gmIdModelDiscoveryState['corners] = nil
  gmIdModelDiscoveryState['sections] = nil
  gmIdModelDiscoveryState['lastReport] = nil
  gmIdModelDiscoveryState['revision] = gmIdMdRevision())

; The lines gmIdMdInspect reads, list(per file, in all, per search).
; The tests make them small.
procedure(gmIdMdLineLimits() list(60000 250000))

procedure(gmIdMdUnique(items)
  let((result item other seen)
    foreach(item items
      seen = nil
      foreach(other result when(equal(item other) seen = t))
      unless(seen result = cons(item result)))
    reverse(result)
  )
)

; Whether two section names are the same in any case (nil: a file's
; statements outside sections, or an include of the whole file). One PDK's
; default entry names section TOP_TT of top.scs, whose header says
; top_tt; a plan uses the file's own spelling, which Spectre always takes.
procedure(gmIdMdSameSection(a b)
  (a == nil && b == nil) ||
    (stringp(a) && stringp(b) && lowerCase(a) == lowerCase(b))
)

; The file's own spelling of section `name` (any case), or nil.
procedure(gmIdMdHasSection(sections name)
  let((section found)
    foreach(section sections
      when(!found && gmIdMdSameSection(section name) found = section))
    found
  )
)

procedure(gmIdMdInside(path root)
  stringp(path) && stringp(root) && strlen(path) > strlen(root) &&
    substring(path 1 strlen(root) + 1) == strcat(root "/")
)

procedure(gmIdMdOwned(path roots)
  let((owned root)
    foreach(root roots when(gmIdMdInside(path root) owned = t))
    owned
  )
)

; The second argument t requests a full path without following symbolic links.
; Only existing files/directories proceed to protected canonical resolution.
; Return nil for absent, cyclic, inaccessible or otherwise unresolvable paths.
procedure(gmIdMdResolvePath(path)
  let((result plainPath)
    when(stringp(path) && path != ""
      result = errset(simplifyFilename(path t) nil)
      when(result && stringp(car(result))
        plainPath = car(result)
        result = errset(isDir(plainPath) || isFile(plainPath) nil)
        when(result && car(result)
          result = errset(simplifyFilename(plainPath) nil)
          when(result && stringp(car(result)) && car(result) != ""
            car(result))
        )
      )
    )
  )
)

procedure(gmIdMdSkipPath(path budget @optional (reason "UNRESOLVABLE"))
  unless(budget['badPaths]
    budget['badPaths] = makeTable('gmIdMdBadPaths nil))
  unless(budget['badPaths][path]
    budget['badPaths][path] = t
    budget['pathSkips] = if(numberp(budget['pathSkips]) then
                           budget['pathSkips] + 1 else 1)
    budget['limited] = t
    ; The corner search (gmIdModelCorners) reads quietly
    when(budget['pathSkips] <= 8 && !budget['quiet]
      printf("  SKIPPED_MODEL_PATH=%L REASON=%s\n" path reason))
  )
  nil
)

procedure(gmIdMdRoots(libName)
  let((libObj readPath techName techObj bases base suffix path roots result)
    libObj = ddGetObj(libName)
    unless(libObj error("gmId models: selected library %L is not visible.\n" libName))
    readPath = gmIdMdResolvePath(libObj~>readPath)
    unless(readPath && isDir(readPath)
      error("gmId models: selected library directory cannot be resolved: %L.\n"
        libObj~>readPath))
    bases = list(readPath)
    result = errset(techGetTechLibName(libObj) nil)
    when(result
      techName = car(result)
      when(stringp(techName) && techName != libName
        techObj = ddGetObj(techName)
        when(techObj
          path = gmIdMdResolvePath(techObj~>readPath)
          when(path && isDir(path)
            bases = append(bases list(path))))))
    foreach(base gmIdMdUnique(bases)
      foreach(suffix list("/models/spectre" "/Models/Spectre"
          "/models/Spectre" "/Models/spectre" "/spectre"
          "/../models/spectre" "/../Models/Spectre"
          "/../models/Spectre" "/../Models/spectre"
          "/models" "/Models" "/../models" "/../Models")
        path = gmIdMdResolvePath(strcat(base suffix))
        when(path && isDir(path) roots = cons(path roots))))
    ; Cadence's generic PDKs keep the library two levels below the PDK
    ; folder (gpdk180/libs.oa22/gpdk180) and the models beside libs.oa22
    ; (gpdk180/models/spectre). Only when the nearer places have no model
    ; folder, so that a PDK's own models stay the nearest ones.
    unless(roots
      foreach(base gmIdMdUnique(bases)
        foreach(suffix list("/../../models/spectre" "/../../Models/Spectre"
            "/../../models/Spectre" "/../../Models/spectre"
            "/../../models" "/../../Models")
          path = gmIdMdResolvePath(strcat(base suffix))
          when(path && isDir(path) roots = cons(path roots)))))
    list(readPath techName gmIdMdUnique(reverse(roots)))
  )
)

; CDF model identifiers are read, never evaluated as CEL/SKILL expressions.
procedure(gmIdMdModelId(libName cellName)
  let((cdfData param value simInfo spectreInfo)
    unless(ddGetObj(libName cellName "symbol")
      error("gmId models: missing selected symbol %s/%s.\n" libName cellName))
    cdfData = cdfGetCellCDF(ddGetObj(libName cellName))
    unless(cdfData error("gmId models: selected device has no effective CDF.\n"))
    param = cdfFindParamByName(cdfData "model")
    when(param value = param->defValue)
    unless(stringp(value) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_.$:-]*$" value)
      value = nil
      simInfo = cdfData->simInfo
      when(listp(simInfo) && null(car(simInfo))
        spectreInfo = simInfo->spectre
        when(listp(spectreInfo) && null(car(spectreInfo))
          value = spectreInfo->componentName))
      unless(stringp(value) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_.$:-]*$" value) &&
             !member(value list("subckt" "subcircuit" "mos" "mosfet"))
        value = nil))
    value
  )
)

; Normalize Cadence's list-of-lists or cdsenv path;section string formats.
; Unsupported quoting/row layouts mark the complete hint unusable for auto-use.
procedure(gmIdMdNormalize(raw)
  let((rows complete row parts token)
    complete = t
    cond(
      (null(raw) nil)
      (stringp(raw)
        if(pcreMatchp("[\"']" raw) then
          complete = nil
        else
          foreach(token parseString(raw " \t\r\n")
            parts = parseString(token ";")
            if(length(parts) >= 1 && length(parts) <= 2 then
              rows = cons(parts rows)
            else
              complete = nil))))
      (listp(raw)
        foreach(row raw
          if(listp(row) && stringp(car(row)) && length(row) <= 2 &&
             (null(cadr(row)) || stringp(cadr(row))) then
            rows = cons(if(cadr(row) && cadr(row) != "" then
                          list(car(row) cadr(row)) else list(car(row))) rows)
          else
            complete = nil)))
      (t complete = nil))
    list(reverse(rows) complete)
  )
)

procedure(gmIdMdWalk(path depth budget visited files)
  let((names name full rawFull rawPath dirs result)
    rawPath = path
    path = gmIdMdResolvePath(rawPath)
    if(path then
      unless(visited[path]
        visited[path] = t
        if(budget['dirs] >= 100 then
          budget['limited] = t
        else
          budget['dirs] = budget['dirs] + 1
          result = errset(getDirFiles(path) nil)
          if(result then
            names = sort(car(result) 'alphalessp)
            ; Direct model files first, then bounded child directories.
            foreach(name names
              unless(member(name list("." ".."))
                rawFull = strcat(path "/" name)
                full = gmIdMdResolvePath(rawFull)
                when(full && budget['roots] && !member(full budget['roots]) &&
                     !gmIdMdOwned(full budget['roots])
                  gmIdMdSkipPath(rawFull budget "OUTSIDE_MODEL_ROOT")
                  full = nil
                )
                if(full then
                  if(isDir(full) then
                    unless(visited[full]
                      when(depth < 3 dirs = cons(full dirs))
                      when(depth >= 3 budget['limited] = t)
                    )
                  else
                    when(isFile(full) && pcreMatchp("(?i)[.](scs|lib|sp|spi|spice|mod|mdl|model|inc)$" name)
                      unless(files[full]
                        if(budget['files] < 120 then
                          files[full] = t
                          budget['files] = budget['files] + 1
                        else
                          budget['limited] = t
                        )
                      )
                    )
                  )
                else
                  gmIdMdSkipPath(rawFull budget)
                )
              )
            )
            foreach(full reverse(dirs)
              gmIdMdWalk(full depth + 1 budget visited files)
            )
          else
            budget['limited] = t
          )
        )
      )
    else
      gmIdMdSkipPath(rawPath budget)
    )
    t
  )
)

procedure(gmIdMdIncludePath(parentPath includePath)
  let((parts directory)
    if(pcreMatchp("^[/~$]" includePath) then
      gmIdMdResolvePath(includePath)
    else
      parts = reverse(cdr(reverse(parseString(parentPath "/"))))
      directory = strcat("/" buildString(parts "/"))
      gmIdMdResolvePath(strcat(directory "/" includePath)))
  )
)

; "g45n1svt.1" (a binned model) declares g45n1svt.
procedure(gmIdMdDeclaredName(name)
  let((parts)
    parts = parseString(name ".")
    if(length(parts) > 1 && pcreMatchp("^[0-9]+$" car(last(parts))) then
      buildString(reverse(cdr(reverse(parts))) ".")
    else
      name)
  )
)

; The identifier a declaration line declares, or nil. Spectre "model",
; "subckt" and "inline subckt" lines; SPICE ".model"/".subckt" lines, whose
; names are not case-sensitive. Caseless for a Spectre file that says
; "simulator ... insensitive=yes".
procedure(gmIdMdDeclaration(tokens identifiers @optional caseless)
  let((kind name base found identifier)
    kind = lowerCase(car(tokens))
    name = cadr(tokens)
    when(kind == "inline"
      if(cadr(tokens) == "subckt" then
        kind = "inline subckt"
        name = caddr(tokens)
      else
        name = nil))
    when(stringp(name)
      base = gmIdMdDeclaredName(name)
      foreach(identifier identifiers
        when(!found && stringp(identifier) &&
             (base == identifier ||
              ((caseless || member(kind list(".model" ".subckt"))) &&
               lowerCase(base) == lowerCase(identifier)))
          found = identifier)))
    when(found list(found kind))
  )
)

procedure(gmIdMdInspect(path identifiers budget)
  let((port line tokens first section stack sections definitions opaque protected
       includeCount lineCount truncated spectre result name quoteParts target
       attrs selector selectorTail includeRefs includeFile protectPattern unprotectPattern
       declared caseless fileLimit totalLimit missingIncludes envIncludes)
    result = makeTable('gmIdMdFileMetadata nil)
    includeCount = 0
    lineCount = 0
    fileLimit = car(gmIdMdLineLimits())
    totalLimit = cadr(gmIdMdLineLimits())
    protectPattern = pcreCompile("(?i)(begin_protected|^[ \t]*protect([ \t]|$)|pragma[ \t]+protect[ \t]+begin)")
    unprotectPattern = pcreCompile("(?i)(end_protected|^[ \t]*unprotect([ \t]|$)|pragma[ \t]+protect[ \t]+end)")
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId models: cannot read candidate %L.\n" path))
        while(lineCount < fileLimit && budget['lines] < totalLimit && gets(line port)
          lineCount = lineCount + 1
          budget['lines] = budget['lines] + 1
          when(pcreExecute(protectPattern line)
            opaque = t
            protected = t)
          when(pcreExecute(unprotectPattern line)
            protected = nil)
          unless(protected
            tokens = parseString(line " \t\r\n()")
            when(tokens && !pcreMatchp("^(//|[*])" car(tokens))
              first = car(tokens)
              ; Names of a case-insensitive Spectre file match in any case
              when(first == "simulator" &&
                   (member("insensitive=yes" tokens) || member("insensitive=true" tokens))
                caseless = t)
              cond(
                (first == "simulator" && member("lang=spectre" tokens) spectre = t)
                (first == "section" && cadr(tokens)
                  spectre = t
                  section = cadr(tokens)
                  stack = cons(section stack)
                  sections = cons(section sections))
                (first == "endsection"
                  stack = cdr(stack)
                  section = car(stack))
                (first == "include"
                  includeCount = includeCount + 1
                  target = nil
                  attrs = nil
                  selector = nil
                  quoteParts = parseString(line "\"")
                  if(length(quoteParts) >= 2 && pcreMatchp("\"" line) then
                    target = cadr(quoteParts)
                    when(caddr(quoteParts)
                      attrs = parseString(caddr(quoteParts) " =\t\r\n"))
                  else
                    target = cadr(tokens)
                    attrs = parseString(buildString(cddr(tokens) " ") " =\t\r\n"))
                  selectorTail = member("section" attrs)
                  when(selectorTail selector = cadr(selectorTail))
                  when(target && target != "" &&
                       !member("\\" tokens) &&
                       (!selectorTail || (stringp(selector) &&
                         pcreMatchp("^[A-Za-z_][A-Za-z0-9_-]*$" selector)))
                    includeFile = gmIdMdIncludePath(path target)
                    if(includeFile then
                      includeRefs = cons(list(section includeFile selector) includeRefs)
                    else
                      ; Kept per section: a corner file whose section
                      ; reads a missing file is not used; a path with $ in
                      ; it may be one Spectre finds (its environment)
                      if(pcreMatchp("[$]" target) then
                        envIncludes = cons(list(section target) envIncludes)
                      else
                        missingIncludes = cons(list(section target) missingIncludes))
                      gmIdMdSkipPath(strcat(path " -> " target) budget)
                    )
                  ))
                (member(lowerCase(first) list("model" "subckt" "inline" ".model" ".subckt"))
                  unless(member(lowerCase(first) list(".model" ".subckt")) spectre = t)
                  ; Inline subckt, binned and SPICE declarations
                  declared = gmIdMdDeclaration(tokens identifiers caseless)
                  when(declared
                    definitions = cons(list(section car(declared) cadr(declared))
                                    definitions)))))))
        when(lineCount >= fileLimit || budget['lines] >= totalLimit
          truncated = t
          budget['limited] = t)
        result['path] = path
        result['modified] = fileTimeModified(path)
        result['sections] = gmIdMdUnique(reverse(sections))
        result['definitions] = gmIdMdUnique(reverse(definitions))
        result['opaque] = opaque
        result['includes] = includeCount
        result['includeRefs] = gmIdMdUnique(reverse(includeRefs))
        result['missingIncludes] = reverse(missingIncludes)
        result['envIncludes] = reverse(envIncludes)
        result['truncated] = truncated
        result['spectre] = spectre
        result
      )
      when(port close(port))
    )
  )
)

; Whether a section is for the corner: its corner (gmIdMdCornerLabel,
; the first part naming one: tt for tt, tt_25 and top_tt) in any case. A
; section naming no corner, for a corner the list of corner names does not
; have, as before: the corner, then the end of the name, _ or -.
procedure(gmIdMdCornerMatch(section corner)
  let((label)
    when(stringp(section) && stringp(corner)
      label = gmIdMdCornerLabel(section)
      if(label then
        lowerCase(label) == lowerCase(corner)
      else
        !member(lowerCase(corner) gmIdMdCornerWords()) &&
          pcreMatchp("^[A-Za-z0-9_]+$" corner) &&
          pcreMatchp(sprintf(nil "(?i)^%s($|[_-])" corner) section)))
  )
)

; Only literal model definitions/includes are traced. Selecting a section
; follows statements in that section; an unsectioned child follows only its
; global declarations. Opaque/unreadable children cannot prove coverage here.
; Whether section `section` of `path` includes, directly or through
; other includes, section targetSection of targetPath.
procedure(gmIdMdReaches(path section targetPath targetSection catalog visited depth)
  let((key info found includeRef)
    key = sprintf(nil "%L|%L" path section)
    unless(visited[key] || depth > 8
      visited[key] = t
      info = catalog[path]
      when(info && !info['truncated]
        foreach(includeRef info['includeRefs]
          when(!found && gmIdMdSameSection(car(includeRef) section)
            found = (cadr(includeRef) == targetPath && gmIdMdSameSection(caddr(includeRef) targetSection)) ||
                    gmIdMdReaches(cadr(includeRef) caddr(includeRef) targetPath targetSection
                      catalog visited depth + 1)))))
    found
  )
)

; The matches no other match includes. gpdk045.scs section tt includes
; gpdk045_mos.scs section tt; both declare the devices, and the outer one,
; the PDK's corner file, is the entry point (it holds the inner one).
procedure(gmIdMdOutermost(matches catalog)
  let((kept entry other inner)
    foreach(entry matches
      inner = nil
      foreach(other matches
        when(!inner && !equal(other entry) &&
             gmIdMdReaches(car(other) cadr(other) car(entry) cadr(entry) catalog
               makeTable('gmIdMdReach nil) 0)
          inner = t))
      unless(inner kept = cons(entry kept)))
    reverse(kept)
  )
)

; For tt, a section with another typical name (gpdk180: NN; also typ,
; typical, nom, nominal, tm), alone or with a suffix (NN_hvt).
; The typical name in any part (top_nn), as gmIdMdCornerLabel finds it.
procedure(gmIdMdCornerAliasMatch(section corner)
  let((label)
    label = when(stringp(section) gmIdMdCornerLabel(section))
    stringp(label) && stringp(corner) && lowerCase(corner) == "tt" &&
      member(lowerCase(label) list("nn" "typ" "typical" "nom" "nominal" "tm")) && t
  )
)

; The (file section) entries whose section is labeled with the corner
; (alias: has another typical name) and declares the identifier, directly
; or through includes.
procedure(gmIdMdMatches(paths catalog identifier corner alias)
  let((path info section matches labeled)
    when(identifier
      foreach(path paths
        info = catalog[path]
        when(info && info['spectre] && !info['truncated]
          foreach(section info['sections]
            labeled = if(alias then gmIdMdCornerAliasMatch(section corner)
                      else gmIdMdCornerMatch(section corner))
            when(labeled &&
                 gmIdMdCovers(path section identifier catalog
                   makeTable('gmIdMdCoverage nil) 0)
              matches = cons(list(path section) matches))))))
    gmIdMdUnique(reverse(matches))
  )
)

; The path below the nearest model root that holds it ("3.5_models/
; gpdk045_mos.scs"), or the path itself.
procedure(gmIdMdRelative(path roots)
  let((best root rest)
    foreach(root roots
      when(gmIdMdInside(path root)
        rest = substring(path strlen(root) + 2)
        when(!best || strlen(rest) < strlen(best) best = rest)))
    if(best then best else path)
  )
)

; Folders between the nearest model root and the file (gpdk045.scs in
; models/spectre: 0; 3.5_models/gpdk045_mos.scs: 1); 99 outside every root.
procedure(gmIdMdDepth(path roots)
  if(gmIdMdOwned(path roots) then
    length(parseString(gmIdMdRelative(path roots) "/")) - 1
  else
    99)
)

; Whether the file is named after the library (gpdk045.scs, gpdk045).
procedure(gmIdMdNamedAfter(path libName)
  let((base parts)
    base = car(last(parseString(path "/")))
    parts = parseString(base ".")
    when(length(parts) > 1 base = buildString(reverse(cdr(reverse(parts))) "."))
    stringp(base) && stringp(libName) && lowerCase(base) == lowerCase(libName)
  )
)

; A candidate's rank: (depth namedAfterLibrary includeStatements).
procedure(gmIdMdKey(entry catalog roots libName)
  let((info)
    info = catalog[car(entry)]
    list(gmIdMdDepth(car(entry) roots)
         gmIdMdNamedAfter(car(entry) libName)
         if(info && fixp(info['includes]) then info['includes] else 0))
  )
)

; Whether rank a comes before rank b: nearer the model root, then
; named after the library, then more include statements.
procedure(gmIdMdKeyBefore(a b)
  cond(
    (car(a) != car(b) car(a) < car(b))
    (!cadr(a) != !cadr(b) cadr(a) && t)
    (t caddr(a) > caddr(b)))
)

procedure(gmIdMdRowBefore(a b)
  gmIdMdKeyBefore(cadr(a) cadr(b))
)

; Rows (entry rank), best first.
procedure(gmIdMdRanked(entries catalog roots libName)
  let((rows entry)
    foreach(entry entries
      rows = cons(list(entry gmIdMdKey(entry catalog roots libName)) rows))
    sort(reverse(rows) 'gmIdMdRowBefore)
  )
)

; Whether the first ranked row is the only best one.
procedure(gmIdMdClear(ranked)
  ranked && (null(cdr(ranked)) || gmIdMdKeyBefore(cadr(car(ranked)) cadr(cadr(ranked))))
)

; What made the first row the best one.
procedure(gmIdMdReason(first second)
  cond(
    (car(first) != car(second) "the one nearest the model folder")
    (!cadr(first) != !cadr(second) "the one named after the library")
    (t "the one with the most include statements"))
)

procedure(gmIdMdEntryText(entry roots)
  if(cadr(entry) then
    sprintf(nil "%s section %s" gmIdMdRelative(car(entry) roots) cadr(entry))
  else
    gmIdMdRelative(car(entry) roots))
)

; One model plan from the outermost candidates of both devices, or nil.
; Candidates declaring both devices come first; among them the best ranked
; one (gmIdMdKeyBefore) is used when it is the only best one. gpdk045 v5.0
; keeps an older model set in models/spectre/3.5_models beside its main file
; models/spectre/gpdk045.scs. Returns list(entries note).
procedure(gmIdMdChoose(nOuter pOuter catalog roots libName)
  let((both entry nRanked pRanked row plan note others shown chosen)
    foreach(entry nOuter when(member(entry pOuter) both = cons(entry both)))
    both = reverse(both)
    if(both then
      nRanked = gmIdMdRanked(both catalog roots libName)
      pRanked = nRanked
    else
      nRanked = gmIdMdRanked(nOuter catalog roots libName)
      pRanked = gmIdMdRanked(pOuter catalog roots libName))
    when(length(nRanked) > 1 || length(pRanked) > 1
      shown = nil
      foreach(row append(nRanked pRanked)
        unless(member(car(row) shown)
          shown = cons(car(row) shown)
          printf("  CANDIDATE=%L SECTION=%L DEPTH=%d NAMED_AFTER_LIBRARY=%L INCLUDES=%d\n"
            car(car(row)) cadr(car(row)) car(cadr(row)) cadr(cadr(row)) caddr(cadr(row))))))
    if(gmIdMdClear(nRanked) && gmIdMdClear(pRanked) then
      plan = gmIdMdUnique(list(car(car(nRanked)) car(car(pRanked))))
      foreach(row append(cdr(nRanked) cdr(pRanked))
        unless(member(car(row) plan) || member(gmIdMdEntryText(car(row) roots) others)
          others = cons(gmIdMdEntryText(car(row) roots) others)))
      when(others
        row = if(cdr(nRanked) then nRanked else pRanked)
        chosen = nil
        foreach(entry plan chosen = cons(gmIdMdEntryText(entry roots) chosen))
        note = sprintf(nil "%d candidate model files declare the devices; chosen: %s (%s); not used: %s"
          length(others) + length(plan)
          buildString(reverse(chosen) " and ")
          gmIdMdReason(cadr(car(row)) cadr(cadr(row)))
          buildString(reverse(others) ", ")))
    else
      printf("  CANDIDATES_TIE: no single best candidate; type the model file and section in the Characterization window's Advanced options, Model files\n"))
    list(plan note)
  )
)

procedure(gmIdMdCovers(path section identifier catalog visited depth)
  let((key info found definition includeRef)
    key = sprintf(nil "%L|%L|%L" path section identifier)
    unless(visited[key] || depth > 8
      visited[key] = t
      info = catalog[path]
      when(info && !info['truncated]
        foreach(definition info['definitions]
          when(gmIdMdSameSection(car(definition) section) && cadr(definition) == identifier
            found = t))
        foreach(includeRef info['includeRefs]
          when(!found && gmIdMdSameSection(car(includeRef) section)
            found = gmIdMdCovers(cadr(includeRef) caddr(includeRef) identifier
                      catalog visited depth + 1)))))
    found
  )
)

; ---------------------------------------------------------------------------
; Corner files, when the model files cannot prove a plan
; ---------------------------------------------------------------------------

; Whether section `section` of `path` declares `identifier`, directly or
; through its include statements, as far as the files were read: 'yes; 'no
; when every file it reads was read in full and none declares it; 'unknown
; otherwise (a file too long, protected, unreadable or not read). Also
; 'unknown for a section the search did not find in the file, and for a file
; it does not read as Spectre (another syntax: an earlier reading "does
; not declare the devices" for corners.scs came from such files); names
; of sections in any case.
procedure(gmIdMdEvidence(path section identifier catalog visited depth)
  let((key info result definition includeRef child)
    key = sprintf(nil "%L|%L" path section)
    cond(
      (visited[key] 'no)
      (depth > 8 'unknown)
      (t
        visited[key] = t
        info = catalog[path]
        if(info then
          result = if(info['truncated] || info['opaque] then 'unknown else 'no)
          when(!info['spectre] || (section && !gmIdMdHasSection(info['sections] section))
            result = 'unknown)
          ; a file read through a path with $ in it could not be searched
          foreach(includeRef info['envIncludes]
            when(gmIdMdSameSection(car(includeRef) section) result = 'unknown))
          foreach(definition info['definitions]
            when(gmIdMdSameSection(car(definition) section) && cadr(definition) == identifier
              result = 'yes))
          foreach(includeRef info['includeRefs]
            when(result != 'yes && gmIdMdSameSection(car(includeRef) section)
              child = gmIdMdEvidence(cadr(includeRef) caddr(includeRef) identifier
                        catalog visited depth + 1)
              cond(
                ((child == 'yes) result = 'yes)
                ((child == 'unknown) result = 'unknown))))
          result
        else
          'unknown)))
  )
)

; Whether a section is named like both devices: the part after its corner
; (_25 of tt_25) ends the name of each, or comes before _ or . (nch_25,
; nch_25_mac).
procedure(gmIdMdNamedLike(section identifiers)
  let((suffix identifier all)
    suffix = gmIdMdCornerSuffix(section)
    when(stringp(suffix) && pcreMatchp("^[_-][A-Za-z0-9_-]+$" suffix) && identifiers
      all = t
      foreach(identifier identifiers
        unless(stringp(identifier) &&
               pcreMatchp(sprintf(nil "(?i)%s($|[_.])" suffix) identifier)
          all = nil)))
    all
  )
)

; Whether rank a comes before rank b: lists of numbers, smaller first.
procedure(gmIdMdRankBefore(a b)
  cond(
    ((!a || !b) nil)
    ((car(a) != car(b)) car(a) < car(b))
    (t gmIdMdRankBefore(cdr(a) cdr(b))))
)

procedure(gmIdMdCornerFileBefore(a b)
  gmIdMdRankBefore(cadr(a) cadr(b))
)

; list(entries note) from the PDK's corner files, or list(nil nil). A corner
; file (for example models/spectre/top.scs, sections top_tt top_ss ...)
; has sections for two or more corners (gmIdMdCornerSections); its section
; for the corner (for tt, a typical one when it has none) includes other
; files, all present. One known not to declare a device is left out; the
; rest are ranked: declares both devices (as far as read), named like the
; devices, nearest the model folder, named after the library, most files
; included by the section, fewest name parts. A unique best one is used.
procedure(gmIdMdCornerFilePlan(paths catalog roots corner identifiers libName)
  let((typical path info cornerRows labels sections row section includes missing
       includeRef verdicts identifier rank rows ranked best second note others
       typicalUsed entry declares includeCount)
    typical = list("nn" "typ" "typical" "nom" "nominal" "tm")
    foreach(path paths
      info = catalog[path]
      when(info && info['spectre] && info['sections]
        cornerRows = gmIdMdCornerSections(info['sections])
        labels = gmIdMdCornerSet(cornerRows)
        when(length(labels) >= 2
          sections = nil
          typicalUsed = nil
          foreach(row cornerRows
            when(lowerCase(cadr(row)) == lowerCase(corner) sections = cons(car(row) sections)))
          when(!sections && lowerCase(corner) == "tt"
            foreach(row cornerRows
              when(member(lowerCase(cadr(row)) typical) sections = cons(car(row) sections)))
            typicalUsed = t)
          foreach(section reverse(sections)
            includes = nil
            missing = nil
            foreach(includeRef info['includeRefs]
              when(gmIdMdSameSection(car(includeRef) section) && cadr(includeRef) != path
                includes = cons(cadr(includeRef) includes)
                unless(isFile(cadr(includeRef)) missing = cons(cadr(includeRef) missing))))
            foreach(includeRef info['missingIncludes]
              when(gmIdMdSameSection(car(includeRef) section)
                includes = cons(cadr(includeRef) includes)
                missing = cons(cadr(includeRef) missing)))
            foreach(includeRef info['envIncludes]
              when(gmIdMdSameSection(car(includeRef) section)
                includes = cons(cadr(includeRef) includes)))
            cond(
              ; a section that includes no other file is not a corner file's
              (!includes nil)
              (missing
                printf("  CORNER_FILE_REJECTED=%L SECTION=%L REASON=MISSING_INCLUDE %L\n"
                  path section car(missing)))
              (t
                verdicts = nil
                foreach(identifier identifiers
                  verdicts = cons(if(stringp(identifier) then
                                    gmIdMdEvidence(path section identifier catalog
                                      makeTable('gmIdMdEvidenceSeen nil) 0)
                                  else 'unknown) verdicts))
                if(member('no verdicts) then
                  printf("  CORNER_FILE_REJECTED=%L SECTION=%L REASON=DOES_NOT_DECLARE_THE_DEVICES\n"
                    path section)
                else
                  ; the section's include statements of other files
                  includeCount = length(includes)
                  rank = list(if(member('unknown verdicts) then 1 else 0)
                              if(gmIdMdNamedLike(section identifiers) then 0 else 1)
                              gmIdMdDepth(path roots)
                              if(gmIdMdNamedAfter(path libName) then 0 else 1)
                              0 - includeCount
                              gmIdMdPartCount(section))
                  rows = cons(list(list(path section) rank labels typicalUsed) rows))))))))
    ranked = sort(reverse(rows) 'gmIdMdCornerFileBefore)
    foreach(row ranked
      entry = car(row)
      rank = cadr(row)
      declares = if(car(rank) == 0 then "yes" else "unknown")
      includeCount = 0 - nth(4 rank)
      printf("  CORNER_FILE_CANDIDATE=%L SECTION=%L CORNERS=%s DECLARES_BOTH=%s NAMED_LIKE_DEVICES=%L DEPTH=%d NAMED_AFTER_LIBRARY=%L INCLUDES=%d PARTS=%d\n"
        car(entry) cadr(entry) buildString(caddr(row) " ") declares
        if(cadr(rank) == 0 then t else nil) caddr(rank)
        if(cadddr(rank) == 0 then t else nil) includeCount nth(5 rank)))
    best = car(ranked)
    second = cadr(ranked)
    cond(
      (!best list(nil nil))
      ((second && !gmIdMdRankBefore(cadr(best) cadr(second)))
        foreach(row ranked
          unless(gmIdMdRankBefore(cadr(best) cadr(row))
            others = cons(sprintf(nil "%s %s" car(car(row)) cadr(car(row))) others)))
        printf("  CORNER_FILES_TIE: no single best corner file; type one of them in the Characterization window's Advanced options, Model files: %s\n"
          buildString(reverse(others) ", or "))
        list(nil nil))
      (t
        entry = car(best)
        declares = car(cadr(best)) == 0
        note = sprintf(nil "corner file %s section %s used (%sits sections are for %s)%s"
          gmIdMdRelative(car(entry) roots) cadr(entry)
          if(cadddr(best) then sprintf(nil "the typical section for %s; " corner) else "")
          buildString(caddr(best) " ")
          if(declares then
            ": it declares both devices through its include statements"
          else
            ": the model files it includes could not all be read (long or protected), so Spectre checks the devices at the first W/L"))
        foreach(row cdr(ranked)
          others = cons(gmIdMdEntryText(car(row) roots) others))
        when(others
          note = sprintf(nil "%s; not used: %s" note buildString(reverse(others) ", ")))
        list(list(entry) note)))
  )
)

; A model plan remains a candidate until a controlled Spectre run proves it.
procedure(gmIdMdDefaultPlan(rows complete roots catalog corner)
  let((valid row path section info entries labeled)
    valid = complete && rows
    foreach(row rows
      path = gmIdMdResolvePath(car(row))
      section = cadr(row)
      ; Entries of other libraries are left out (see gmIdMdNativePlan)
      unless(path && !gmIdMdOwned(path roots)
        info = when(path catalog[path])
        unless(gmIdMdOwned(path roots) && isFile(path) && info
          valid = nil)
        if(section then
          unless(gmIdMdCornerMatch(section corner) && info &&
                 gmIdMdHasSection(info['sections] section)
            valid = nil)
          when(gmIdMdCornerMatch(section corner) labeled = t)
        else
          when(info && info['sections] valid = nil))
        entries = cons(if(section then list(path section) else list(path)) entries)))
    ; A bare unlabeled file does not establish a requested TT/FF/etc. corner.
    when(valid && labeled gmIdMdUnique(reverse(entries)))
  )
)

; Check only the sections explicitly requested by native modelFiles metadata.
; Model bodies are not parsed. A file with no requested sections is opened to
; check readability; its global contents remain for Spectre to validate.
procedure(gmIdMdProbeSections(path requested budget)
  let((port line lineCount remaining wanted found missing name section tokens
       protected opaque sectionPattern protectPattern unprotectPattern info lowered
       spelling)
    wanted = sort(gmIdMdUnique(requested) 'alphalessp)
    foreach(name wanted
      unless(member(lowerCase(name) lowered) lowered = cons(lowerCase(name) lowered)))
    spelling = makeTable('gmIdMdSectionSpelling nil)
    remaining = length(lowered)
    lineCount = 0
    found = makeTable('gmIdMdRequestedSections nil)
    sectionPattern = pcreCompile("^[ \t]*section[ \t]+")
    protectPattern = pcreCompile("(?i)(begin_protected|^[ \t]*protect([ \t]|$)|pragma[ \t]+protect[ \t]+begin)")
    unprotectPattern = pcreCompile("(?i)(end_protected|^[ \t]*unprotect([ \t]|$)|pragma[ \t]+protect[ \t]+end)")
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId models: cannot read native model file %L.\n" path))
        while(remaining > 0 && lineCount < 1000000 && budget['lines] < 2000000 &&
              gets(line port)
          lineCount = lineCount + 1
          budget['lines] = budget['lines] + 1
          when(pcreExecute(protectPattern line)
            protected = t
            opaque = t)
          when(pcreExecute(unprotectPattern line)
            protected = nil)
          when(!protected && pcreExecute(sectionPattern line)
            tokens = parseString(line " \t\r\n")
            section = cadr(tokens)
            ; In any case (TOP_TT for top_tt); the file's spelling kept
            when(section && member(lowerCase(section) lowered) && !found[lowerCase(section)]
              found[lowerCase(section)] = section
              remaining = remaining - 1
            )
          )
        )
        foreach(name wanted
          if(found[lowerCase(name)] then
            spelling[name] = found[lowerCase(name)]
          else
            missing = cons(name missing)))
        info = makeTable('gmIdMdNativeMetadata nil)
        info['path] = path
        info['modified] = fileTimeModified(path)
        info['requested] = wanted
        info['missing] = reverse(missing)
        info['complete] = null(missing)
        ; Requested name -> the file's spelling
        info['spelling] = spelling
        info['metadataOnly] = t
        info['lines] = lineCount
        info['opaque] = opaque
        info['limitHit] = remaining > 0 &&
          (lineCount >= 1000000 || budget['lines] >= 2000000)
        printf("  NATIVE_SECTION_PROBE_FILE=%L\n" path)
        printf("    REQUESTED=%d MATCHED=%d LINES=%d LIMIT_HIT=%L\n"
          length(wanted) length(wanted) - length(missing) lineCount info['limitHit])
        when(missing printf("    MISSING_REQUESTED_SECTIONS=%L\n" info['missing]))
        info
      )
      when(port close(port))
    )
  )
)

; Every section name of a model file, in file order (headers only; the
; same bounds as the native probe). nil for an unreadable file. Cached per
; path in the caller's table. `limit` lines in all (budget['lines]).
procedure(gmIdMdFileSections(path cache budget @optional (limit 2000000))
  let((port line lineCount sections tokens protected sectionPattern protectPattern
       unprotectPattern outcome)
    if(cache[path] then
      car(cache[path])
    else
      sectionPattern = pcreCompile("^[ \t]*section[ \t]+")
      protectPattern = pcreCompile("(?i)(begin_protected|^[ \t]*protect([ \t]|$)|pragma[ \t]+protect[ \t]+begin)")
      unprotectPattern = pcreCompile("(?i)(end_protected|^[ \t]*unprotect([ \t]|$)|pragma[ \t]+protect[ \t]+end)")
      lineCount = 0
      outcome = errset(
        unwindProtect(
          progn(
            port = infile(path)
            unless(port error("gmId models: cannot read %L.\n" path))
            while(lineCount < 1000000 && budget['lines] < limit && gets(line port)
              lineCount = lineCount + 1
              budget['lines] = budget['lines] + 1
              when(pcreExecute(protectPattern line) protected = t)
              when(pcreExecute(unprotectPattern line) protected = nil)
              when(!protected && pcreExecute(sectionPattern line)
                tokens = parseString(line " \t\r\n")
                when(cadr(tokens) && !member(cadr(tokens) sections)
                  sections = cons(cadr(tokens) sections))))
            reverse(sections))
          when(port close(port)))
        nil)
      sections = when(outcome car(outcome))
      cache[path] = list(sections)
      sections)
  )
)

; The section of a PDK's own default model file to use for a corner:
; the file's section of that name, or for tt a typical section under another
; name (NN, typ, typical, nom, nominal, tm), or nil.
procedure(gmIdMdCornerSection(sections corner)
  let((found name aliases)
    foreach(name sections
      when(!found && lowerCase(name) == lowerCase(corner) found = name))
    when(!found && lowerCase(corner) == "tt"
      aliases = list("nn" "typ" "typical" "nom" "nominal" "tm")
      foreach(name sections
        when(!found && member(lowerCase(name) aliases) found = name)))
    found
  )
)

; ---------------------------------------------------------------------------
; Corners of a library's model files (the Characterization window's Corner list)
; ---------------------------------------------------------------------------

; Corner names, in the order the Corner list shows them: typical first.
procedure(gmIdMdCornerWords()
  list("tt" "nn" "typ" "typical" "nom" "nominal" "tm"
       "ss" "ff" "sf" "fs" "snfp" "fnsp" "ssg" "ffg" "sfg" "fsg" "ssa" "ffa"
       "wp" "ws" "wo" "wz" "slow" "fast")
)

procedure(gmIdMdTypicalWords()
  list("tt" "nn" "typ" "typical" "nom" "nominal" "tm")
)

; The parts of a section name split at _ and -, the separators kept:
; "top_tt" -> ("top" "_" "tt"); the name parts are at even places.
procedure(gmIdMdNameParts(name)
  let((count index char current parts)
    current = ""
    count = strlen(name)
    for(index 1 count
      char = substring(name index 1)
      if(char == "_" || char == "-" then
        parts = cons(char cons(current parts))
        current = ""
      else
        current = strcat(current char)))
    reverse(cons(current parts))
  )
)

; List(corner place) for the first name part that names a corner, as
; the file writes it: ("tt" 0) for tt_25, ("tt" 1) for top_tt, ("NN" 0) for
; NN; nil for mc, stat, mos, ttmacro ...
procedure(gmIdMdCornerToken(section)
  let((parts place found words)
    when(stringp(section)
      words = gmIdMdCornerWords()
      parts = gmIdMdNameParts(section)
      place = 0
      while(parts && !found
        when(member(lowerCase(car(parts)) words) found = list(car(parts) place))
        place = place + 1
        parts = cddr(parts)))
    found
  )
)

; The corner a section is for, as the file writes it: "ss" for ss, ss_25 or
; ss-hvt, "NN" for NN, "tt" for top_tt; nil for mc, stat, mos ...
procedure(gmIdMdCornerLabel(section)
  car(gmIdMdCornerToken(section))
)

; The section name with its corner part replaced: top_tt and ss ->
; top_ss, tt_25 and ss -> ss_25; nil when no part names a corner.
procedure(gmIdMdCornerReplaced(section corner)
  let((token parts index part out)
    token = gmIdMdCornerToken(section)
    when(token
      parts = gmIdMdNameParts(section)
      index = 0
      foreach(part parts
        out = cons(if(index == 2 * cadr(token) then corner else part) out)
        index = index + 1)
      buildString(reverse(out) ""))
  )
)

; The pattern of a corner section, in lower case: "top_*" for top_tt.
procedure(gmIdMdCornerFrame(section)
  let((replaced)
    replaced = gmIdMdCornerReplaced(section "*")
    when(replaced lowerCase(replaced))
  )
)

; The part of a section name after its corner part: "_25" for tt_25
; and top_tt_25, "" for tt and top_tt, nil for a name naming no corner.
procedure(gmIdMdCornerSuffix(section)
  let((token parts index part out)
    token = gmIdMdCornerToken(section)
    when(token
      parts = gmIdMdNameParts(section)
      index = 0
      foreach(part parts
        when(index > 2 * cadr(token) out = cons(part out))
        index = index + 1)
      buildString(reverse(out) ""))
  )
)

; How many parts a section name has (top_tt: 2, tt: 1).
procedure(gmIdMdPartCount(section)
  (length(gmIdMdNameParts(section)) + 1) / 2
)

; The corner sections of a file's sections, list((section corner) ...)
; in file order. A corner in the first part counts (tt, tt_25, NN); one in
; a later part (top_tt) when the file has that pattern for two or more
; corners (top_tt top_ss ...): a lone res_typ is not a corner.
procedure(gmIdMdCornerSections(sections)
  let((name token frames frame rows row result)
    frames = makeTable('gmIdMdCornerFrames nil)
    foreach(name sections
      token = gmIdMdCornerToken(name)
      when(token
        frame = gmIdMdCornerFrame(name)
        unless(member(lowerCase(car(token)) frames[frame])
          frames[frame] = cons(lowerCase(car(token)) frames[frame]))
        rows = cons(list(name car(token) cadr(token) frame) rows)))
    foreach(row reverse(rows)
      when(caddr(row) == 0 || length(frames[cadddr(row)]) >= 2
        result = cons(list(car(row) cadr(row)) result)))
    reverse(result)
  )
)

; The different corners of (section corner) rows, in lower case.
procedure(gmIdMdCornerSet(rows)
  let((row corners)
    foreach(row rows
      unless(member(lowerCase(cadr(row)) corners)
        corners = cons(lowerCase(cadr(row)) corners)))
    reverse(corners)
  )
)

; A file's size in bytes, 0 when unknown.
procedure(gmIdMdSize(path)
  let((outcome)
    outcome = errset(fileLength(path) nil)
    if(outcome && fixp(car(outcome)) then car(outcome) else 0)
  )
)

procedure(gmIdMdSizeBefore(a b)
  if(cadr(a) != cadr(b) then cadr(a) < cadr(b) else alphalessp(car(a) car(b)))
)

; Paths, the smallest file first (then by name): corner files such as
; top.scs are small, model card files large.
procedure(gmIdMdBySize(paths)
  let((rows path row result)
    foreach(path paths rows = cons(list(path gmIdMdSize(path)) rows))
    foreach(row sort(rows 'gmIdMdSizeBefore) result = cons(car(row) result))
    reverse(result)
  )
)

procedure(gmIdMdScanBefore(a b)
  cond(
    ((cadr(a) != cadr(b)) cadr(a) < cadr(b))
    ((caddr(a) != caddr(b)) caddr(a) < caddr(b))
    (t alphalessp(car(a) car(b))))
)

; Model files in the order the directory search reads them: nearest
; the model folder first, then the smallest first, then by name.
procedure(gmIdMdScanOrder(paths roots)
  let((rows path row result)
    foreach(path paths
      rows = cons(list(path gmIdMdDepth(path roots) gmIdMdSize(path)) rows))
    foreach(row sort(rows 'gmIdMdScanBefore) result = cons(car(row) result))
    reverse(result)
  )
)

; The corner labels of these files' sections, each once (the first
; spelling), in the Corner list's order: list(labels filesWithCorners).
; The smallest file first; once corners are found, files over 4 MB are
; left out (model cards, not corner files); a later name part counts as
; gmIdMdCornerSections says.
procedure(gmIdMdLabelsOf(paths cache budget)
  let((path row label labels seen labeled word ordered)
    seen = makeTable('gmIdMdLabelsSeen nil)
    foreach(path gmIdMdBySize(paths)
      unless(labels && gmIdMdSize(path) > 4194304
        foreach(row gmIdMdCornerSections(gmIdMdFileSections(path cache budget 1000000))
          label = cadr(row)
          unless(member(path labeled) labeled = cons(path labeled))
          unless(seen[lowerCase(label)]
            seen[lowerCase(label)] = t
            labels = cons(label labels)))))
    foreach(word gmIdMdCornerWords()
      foreach(label labels
        when(lowerCase(label) == word ordered = cons(label ordered))))
    list(reverse(ordered) reverse(labeled))
  )
)

; The sections of (path section) entries, in order.
procedure(gmIdMdSectionsOf(entries)
  let((entry sections)
    foreach(entry entries sections = cons(cadr(entry) sections))
    reverse(sections)
  )
)

; "a.scs 3.5_models/b.scs": paths below the nearest model root.
procedure(gmIdMdRelativeText(paths roots)
  let((path parts)
    foreach(path paths parts = cons(gmIdMdRelative(path roots) parts))
    buildString(reverse(parts) " ")
  )
)

; "tt ss ff sf fs (gpdk045.scs)" for the CIW.
procedure(gmIdMdCornersText(labels files roots)
  sprintf(nil "%s (%s)" buildString(labels " ")
    if(length(files) == 1 then
      gmIdMdRelative(car(files) roots)
    else
      sprintf(nil "%d files" length(files))))
)

; Corner labels of `libName`'s model files, typical first, for the main
; window's Corner list; ("tt") when none is found. Kept per library for the
; session; `refresh` reads the files again. The CIW gets one line per search.
procedure(gmIdModelCorners(libName @optional refresh)
  let((cache entry rootsResult roots budget sectionCache rows result row path files
       found source report visited walkFiles depth depthFiles sibling)
    unless(gmIdModelDiscoveryState['corners]
      gmIdModelDiscoveryState['corners] = makeTable('gmIdMdCorners nil))
    cache = gmIdModelDiscoveryState['corners]
    entry = unless(refresh cache[libName])
    unless(entry
      budget = makeTable('gmIdMdCornerBudget nil)
      budget['lines] = 0
      budget['dirs] = 0
      budget['files] = 0
      budget['pathSkips] = 0
      budget['quiet] = t
      sectionCache = makeTable('gmIdMdCornerSections nil)
      rootsResult = errset(gmIdMdRoots(libName) nil)
      roots = when(rootsResult caddr(car(rootsResult)))
      budget['roots] = roots
      when(roots
        ; 1. the session's default model files that belong to this PDK
        result = errset(asiGetEnvOptionVal(asiGetTool('spectre) "modelFiles") nil)
        when(result rows = car(gmIdMdNormalize(car(result))))
        result = errset(envGetVal("spectre.envOpts" "modelFiles") nil)
        when(result rows = append(rows car(gmIdMdNormalize(car(result)))))
        foreach(row rows
          path = gmIdMdResolvePath(car(row))
          when(path && gmIdMdOwned(path roots) && isFile(path)
            unless(member(path files) files = cons(path files))
            ; A default file with one corner (a PDK's top.scs:
            ; top_tt) and the corner file beside it (corners.scs)
            when(cadr(row) && gmIdMdCornerToken(cadr(row)) &&
                 length(gmIdMdCornerSet(gmIdMdCornerSections(gmIdMdSessionSections(path)))) < 2
              sibling = gmIdMdSiblingCornerFile(path cadr(row))
              when(sibling && !member(car(sibling) files)
                files = cons(car(sibling) files)))))
        found = gmIdMdLabelsOf(reverse(files) sectionCache budget)
        source = "the PDK's default model files"
        ; 2. the files of this library's last model plan
        unless(car(found)
          files = nil
          report = gmIdModelDiscoveryState['lastReport]
          when(report && report['library] == libName
            foreach(row report['entries]
              unless(member(car(row) files) files = cons(car(row) files))))
          found = gmIdMdLabelsOf(reverse(files) sectionCache budget)
          source = "its last model plan")
        ; 3. the model files nearest its model folder that have corner sections
        unless(car(found)
          visited = makeTable('gmIdMdCornerVisited nil)
          walkFiles = makeTable('gmIdMdCornerFiles nil)
          foreach(path roots gmIdMdWalk(path 0 budget visited walkFiles))
          files = sort(getq(walkFiles ?) 'alphalessp)
          depth = 0
          while(!car(found) && depth <= 3
            depthFiles = nil
            foreach(path files
              when(gmIdMdDepth(path roots) == depth depthFiles = cons(path depthFiles)))
            found = gmIdMdLabelsOf(reverse(depthFiles) sectionCache budget)
            depth = depth + 1)
          source = "its model folder"))
      entry = list(car(found) cadr(found) source budget['lines])
      cache[libName] = entry
      if(car(entry) then
        printf("gmId models: corners of %s, from %s: %s.\n" libName source
          gmIdMdCornersText(car(found) cadr(found) roots))
      else
        printf("gmId models: no corner sections found in %s's model files%s; Corner offers tt.\n"
          libName if(roots then "" else " (no model folder found)"))))
    if(car(entry) then append(car(entry) nil) else list("tt"))
  )
)

; ---------------------------------------------------------------------------
; Default lists made for another corner (tsmcN65: tt, tt_25, tt_bip ...)
; ---------------------------------------------------------------------------

; The one corner of a default list's sections of this PDK ("tt" for tt,
; tt_25, tt_bip ...; Top_tt too), or nil: none, or more than one (tt
; and ss_25).
procedure(gmIdMdDefaultsCorner(rows roots)
  let((row path label labels)
    foreach(row rows
      path = gmIdMdResolvePath(car(row))
      label = when(cadr(row) gmIdMdCornerLabel(cadr(row)))
      when((!path || gmIdMdOwned(path roots)) && label &&
           member(lowerCase(label) list("tt" "ss" "ff" "sf" "fs"))
        unless(member(lowerCase(label) labels) labels = cons(lowerCase(label) labels))))
    when(length(labels) == 1 car(labels))
  )
)

; The section for `corner` that replaces `section` (made for corner `from`):
; the file's section named the same with the corner part replaced (tt_25
; -> ss_25, tt -> ss; Top_tt -> top_ss), in any case; nil when the
; file has none.
procedure(gmIdMdSwitched(section from corner sections)
  let((token wanted name found)
    token = gmIdMdCornerToken(section)
    when(token && lowerCase(car(token)) == lowerCase(from)
      wanted = lowerCase(gmIdMdCornerReplaced(section corner))
      foreach(name sections
        when(!found && lowerCase(name) == wanted found = name)))
    found
  )
)

; Whether a section names a process corner or Monte Carlo in any part
; (tt_25, top_ss, top_mc): a default list holding one for another corner
; cannot give the requested corner.
procedure(gmIdMdCompeting(section)
  let((parts found)
    parts = gmIdMdNameParts(section)
    while(parts && !found
      when(member(lowerCase(car(parts)) list("tt" "ss" "ff" "sf" "fs" "mc")) found = t)
      parts = cddr(parts))
    found
  )
)

; Whether sections kept at the defaults' corner `from` (path section)
; declare a device: list('declares places), list('unknown files) when a file
; they read could not be read in full (protected, too long, unreadable), or
; list('clear nil). Follows their include statements (at most 40 files). A
; kept section named like a device's model (tt_25 for nch_25 or nch_25_mac:
; the part after the corner, then the end of the name, _ or .) counts as
; declaring it when no readable declaration says so: its declarations may
; be encrypted.
procedure(gmIdMdKeptCheck(kept identifiers roots @optional from)
  let((budget catalog visited pairs pair key path section info definition includeRef
       declares unknown count outcome suffix identifier named)
    when(stringp(from)
      foreach(pair kept
        section = cadr(pair)
        ; The part after the corner part, wherever it is (top_tt_25)
        suffix = gmIdMdCornerSuffix(section)
        when(suffix && pcreMatchp("^[_-][A-Za-z0-9_-]+$" suffix)
          foreach(identifier identifiers
            when(stringp(identifier) &&
                 pcreMatchp(sprintf(nil "(?i)%s($|[_.])" suffix) identifier)
              named = cons(sprintf(nil "%s is named like %s" gmIdMdEntryText(pair roots)
                             identifier) named))))))
    budget = makeTable('gmIdMdKeptBudget nil)
    budget['lines] = 0
    budget['pathSkips] = 0
    budget['roots] = roots
    catalog = makeTable('gmIdMdKeptCatalog nil)
    visited = makeTable('gmIdMdKeptVisited nil)
    pairs = append(kept nil)
    count = 0
    while(pairs
      pair = car(pairs)
      pairs = cdr(pairs)
      path = car(pair)
      section = cadr(pair)
      key = sprintf(nil "%L|%L" path section)
      unless(visited[key]
        visited[key] = t
        unless(catalog[path]
          count = count + 1
          outcome = when(count <= 40 errset(gmIdMdInspect(path identifiers budget) nil))
          catalog[path] = if(outcome then car(outcome) else 'unreadable))
        info = catalog[path]
        if(info == 'unreadable then
          unless(member(path unknown) unknown = cons(path unknown))
        else
          when((info['truncated] || info['opaque]) && !member(path unknown)
            unknown = cons(path unknown))
          foreach(definition info['definitions]
            when(gmIdMdSameSection(car(definition) section)
              declares = cons(sprintf(nil "%s declares %s" gmIdMdEntryText(pair roots)
                                cadr(definition)) declares)))
          foreach(includeRef info['includeRefs]
            when(gmIdMdSameSection(car(includeRef) section)
              pairs = append(pairs list(list(cadr(includeRef) caddr(includeRef)))))))))
    cond(
      (declares list('declares reverse(declares)))
      (named list('declares reverse(named)))
      (unknown list('unknown reverse(unknown)))
      (t list('clear nil)))
  )
)

; ---------------------------------------------------------------------------
; The corner file beside a default file that has one corner
; ---------------------------------------------------------------------------

; The folder of a file path.
procedure(gmIdMdFolderOf(path)
  strcat("/" buildString(reverse(cdr(reverse(parseString(path "/")))) "/"))
)

; What a section includes (any case): "file|section" for each include
; statement, the target as written for one that could not be resolved,
; sorted.
procedure(gmIdMdSectionIncludes(info section)
  let((includeRef found)
    foreach(includeRef info['includeRefs]
      when(gmIdMdSameSection(car(includeRef) section)
        found = cons(sprintf(nil "%s|%s" cadr(includeRef)
                  if(stringp(caddr(includeRef)) then lowerCase(caddr(includeRef)) else ""))
                  found)))
    foreach(includeRef append(info['missingIncludes] info['envIncludes])
      when(gmIdMdSameSection(car(includeRef) section)
        found = cons(cadr(includeRef) found)))
    sort(gmIdMdUnique(found) 'alphalessp)
  )
)

; A corner file beside `path` for an entry (path section) whose file has no
; section for a corner: a file of the same folder, at most 4 MB, that has
; section `section` (any case) and sections for two corners or more
; (gmIdMdCornerSections). Example: a PDK's default top.scs has
; top_tt only; corners.scs beside it top_tt ... top_fs. Returns
; list(file same): same is t when the file's section `section` includes the
; same files and sections as path's. Of several: the one with the same
; includes, then the one with the most corners; nil when that leaves more
; than one.
procedure(gmIdMdSiblingCornerFile(path section)
  let((folder outcome names name full sections corners budget info mine same row
       candidates score best bestScore tie)
    folder = gmIdMdFolderOf(path)
    outcome = errset(getDirFiles(folder) nil)
    names = when(outcome sort(car(outcome) 'alphalessp))
    budget = makeTable('gmIdMdSiblingBudget nil)
    budget['lines] = 0
    budget['pathSkips] = 0
    budget['quiet] = t
    info = car(errset(gmIdMdInspect(path nil budget) nil))
    mine = when(info gmIdMdSectionIncludes(info section))
    foreach(name names
      full = strcat(folder "/" name)
      when(pcreMatchp("(?i)[.](scs|sp|spi|spice|inc|lib|mod|mdl|model)$" name) &&
           full != path && isFile(full) && gmIdMdSize(full) <= 4194304
        sections = gmIdMdSessionSections(full)
        when(gmIdMdHasSection(sections section)
          corners = gmIdMdCornerSet(gmIdMdCornerSections(sections))
          when(length(corners) >= 2
            info = car(errset(gmIdMdInspect(full nil budget) nil))
            same = when(info && mine equal(gmIdMdSectionIncludes(info section) mine))
            candidates = cons(list(full same length(corners)) candidates)))))
    foreach(row candidates
      score = list(if(cadr(row) then 0 else 1) 0 - caddr(row))
      cond(
        ((!best || gmIdMdRankBefore(score bestScore))
          best = row
          bestScore = score
          tie = nil)
        (!gmIdMdRankBefore(bestScore score)
          tie = t)))
    when(best && !tie list(car(best) cadr(best)))
  )
)

; Preserve an entire native setup after checking PDK scope, readable files and
; all explicit sections. Auxiliary sections are retained; recognized competing
; TT/SS/FF/SF/FS/MC labels cannot silently become the requested process corner.
; A list made for one other corner (tsmcN65: tt*) is switched to the
; requested one section by section; `identifiers` (the devices' model names)
; serve to check the sections that have no version for it.
procedure(gmIdMdNativePlan(hints roots corner @optional identifiers)
  let((hint normalized rows valid labeled row path section entries paths wanted
       catalog budget info requested probe selected foreign sectionCache substitute
       substituted auxiliary note anyLabeled from target switched kept check notes
       sibling entry spelled spelledEntries)
    catalog = makeTable('gmIdMdNativeCatalog nil)
    budget = makeTable('gmIdMdNativeBudget nil)
    sectionCache = makeTable('gmIdMdSectionCache nil)
    budget['lines] = 0
    foreach(hint hints
      unless(selected
        normalized = cadr(hint)
        rows = car(normalized)
        valid = cadr(normalized) && rows
        labeled = nil
        entries = nil
        paths = nil
        wanted = makeTable('gmIdMdNativeWanted nil)
        foreign = 0
        substituted = nil
        auxiliary = nil
        note = nil
        switched = nil
        kept = nil
        notes = nil
        ; A section is replaced only when none of the PDK's own entries
        ; is labeled with the corner (gpdk045: mc only; gpdk180: stat only),
        ; and only a plain label (mc, stat): ss_25 never becomes tt
        anyLabeled = nil
        foreach(row rows
          path = gmIdMdResolvePath(car(row))
          when((!path || gmIdMdOwned(path roots)) && cadr(row) &&
               gmIdMdCornerMatch(cadr(row) corner)
            anyLabeled = t))
        ; The list's own corner when it is made for one other corner
        from = unless(anyLabeled gmIdMdDefaultsCorner(rows roots))
        foreach(row rows
          path = gmIdMdResolvePath(car(row))
          section = cadr(row)
          if(path && !gmIdMdOwned(path roots) then
            ; Another library's model file is not part of this setup
            foreign = foreign + 1
          else
            unless(path valid = nil)
            when(section
              ; The PDK's own file with another section (gpdk045: mc;
              ; gpdk180: stat) uses its section for the corner, if it has one
              substitute = nil
              when(path && !anyLabeled && !from && pcreMatchp("^[A-Za-z]+$" section) &&
                   !gmIdMdCornerMatch(section corner)
                substitute = gmIdMdCornerSection(
                  gmIdMdFileSections(path sectionCache budget) corner))
              cond(
                (gmIdMdCornerMatch(section corner)
                  labeled = t)
                ; Tt_25 -> ss_25 for corner ss; kept when the file has none
                ((from && path && gmIdMdCornerMatch(section from))
                  target = gmIdMdSwitched(section from corner
                             gmIdMdFileSections(path sectionCache budget))
                  ; None in that file, which has one corner: the corner
                  ; file beside it (for example top.scs top_tt only;
                  ; corners.scs top_tt ... top_fs)
                  unless(target
                    sibling = gmIdMdSiblingCornerFile(path section)
                    when(sibling
                      target = gmIdMdSwitched(section from corner
                                 gmIdMdSessionSections(car(sibling)))
                      when(target
                        printf("  %s: %s HAS NO %s VERSION OF SECTION %s; %s BESIDE IT HAS %s (ITS %s INCLUDES THE SAME FILES: %L)\n"
                          car(hint) gmIdMdRelative(path roots) corner section
                          gmIdMdRelative(car(sibling) roots) target section cadr(sibling))
                        notes = cons(
                          if(cadr(sibling) then
                            sprintf(nil "%s has only section %s; %s beside it gives %s (its %s includes the same files)"
                              gmIdMdRelative(path roots) section gmIdMdRelative(car(sibling) roots)
                              target section)
                          else
                            sprintf(nil "%s has only section %s; %s beside it gives %s, but its %s includes other files: to take every corner from %s, type it in Model files"
                              gmIdMdRelative(path roots) section gmIdMdRelative(car(sibling) roots)
                              target section gmIdMdRelative(car(sibling) roots)))
                          notes)
                        path = car(sibling))))
                  if(target then
                    switched = cons(list(path section target) switched)
                    section = target
                    labeled = t
                  else
                    kept = cons(list(path section) kept)))
                (substitute
                  printf("  %s: %s SECTION %s REPLACED BY %s (CORNER %s)\n"
                    car(hint) path section substitute corner)
                  substituted = cons(list(path section substitute) substituted)
                  section = substitute
                  labeled = t)
                ; In any name part (top_ss, top_mc)
                (gmIdMdCompeting(section)
                  valid = nil)
                (t
                  auxiliary = cons(section auxiliary))
              )
            )
            when(path
              paths = cons(path paths)
              entries = cons(if(section then list(path section) else list(path)) entries)
              when(section wanted[path] = cons(section wanted[path]))
            )
          )
        )
        when(foreign > 0
          printf("  %s: %d ENTRIES OF OTHER LIBRARIES IGNORED (outside this PDK's model roots)\n"
            car(hint) foreign))
        paths = gmIdMdUnique(reverse(paths))
        ; The switch, and the sections that have no version for the corner
        when(from && valid
          printf("  %s: CORNER SWITCH %s -> %s: %d SECTION%s SWITCHED, %d KEPT\n"
            car(hint) from corner length(switched) if(length(switched) == 1 then "" else "S")
            length(kept))
          when(kept
            printf("    KEPT_SECTIONS=%L\n" gmIdMdSectionsOf(reverse(kept)))
            check = gmIdMdKeptCheck(reverse(kept) identifiers roots from)
            cond(
              ((car(check) == 'declares)
                printf("  %s: CORNER %s NOT AVAILABLE FOR THE DEVICES: %s\n"
                  car(hint) corner buildString(cadr(check) "; "))
                valid = nil)
              ((car(check) == 'unknown)
                notes = cons(sprintf(nil "%d section(s) have no %s version and stay at %s (%s); not all the files they read could be searched for the devices (%s): if one holds them, they stay at %s"
                  length(kept) corner from buildString(gmIdMdSectionsOf(reverse(kept)) " ")
                  gmIdMdRelativeText(cadr(check) roots) from) notes))
              (t
                notes = cons(sprintf(nil "%d section(s) have no %s version and stay at %s (%s); they do not declare the devices"
                  length(kept) corner from buildString(gmIdMdSectionsOf(reverse(kept)) " ")) notes)))))
        ; No section for the corner in any of the PDK's default files:
        ; their own non-corner default sections (gpdk180: stat) as given
        when(valid && !labeled && paths && auxiliary
          note = sprintf(nil "no %s section in the PDK's default model files; their default section(s) %s used as given"
            corner buildString(gmIdMdUnique(reverse(auxiliary)) " "))
          printf("  %s: NOTE %s\n" car(hint) note)
          labeled = t)
        when(notes
          note = buildString(reverse(notes) "; ")
          printf("  %s: NOTE %s\n" car(hint) note))
        when(valid && labeled
          foreach(path paths
            requested = sort(gmIdMdUnique(wanted[path]) 'alphalessp)
            info = catalog[path]
            unless(info && equal(info['requested] requested)
              probe = errset(gmIdMdProbeSections(path requested budget) nil)
              if(probe then
                info = car(probe)
              else
                info = makeTable('gmIdMdNativeMetadataFailure nil)
                info['requested] = requested
                info['complete] = nil
                printf("  NATIVE_MODEL_FILE_UNREADABLE=%L\n" path)
              )
              catalog[path] = info
            )
            unless(info['complete] valid = nil)
          )
          ; Each section as its file writes it (TOP_TT -> top_tt)
          when(valid
            spelledEntries = nil
            foreach(entry reverse(entries)
              info = catalog[car(entry)]
              spelled = when(cadr(entry) && info && info['spelling] info['spelling][cadr(entry)])
              when(stringp(spelled) && spelled != cadr(entry)
                printf("  %s: SECTION %s IS WRITTEN %s IN %s; THAT SPELLING IS USED\n"
                  car(hint) cadr(entry) spelled gmIdMdRelative(car(entry) roots))
                entry = list(car(entry) spelled))
              spelledEntries = cons(entry spelledEntries))
            entries = spelledEntries)
          when(valid
            selected = makeTable('gmIdMdNativePlan nil)
            selected['entries] = gmIdMdUnique(reverse(entries))
            selected['paths] = paths
            selected['catalog] = catalog
            selected['source] = car(hint)
            selected['lines] = budget['lines]
            selected['substituted] = reverse(substituted)
            selected['note] = note
            selected['cornerFrom] = from
            selected['switched] = reverse(switched)
            selected['kept] = reverse(kept)
            printf("  NATIVE_MODEL_PLAN_METADATA_PASS ENTRIES=%d FILES=%d\n"
              length(selected['entries]) length(paths))
          )
        )
      )
    )
    selected
  )
)

; "48 entries: "<file>" (tt_bip tt_dio ... 46 sections), "<file>" (stat)":
; rows (path [section]) grouped by file, at most `limit` section names each.
procedure(gmIdMdRowsText(rows @optional (limit 8))
  let((paths sections row path names count parts shown)
    sections = makeTable('gmIdMdRowsByPath nil)
    foreach(row rows
      path = car(row)
      unless(member(path paths) paths = cons(path paths))
      when(cadr(row) sections[path] = cons(cadr(row) sections[path])))
    foreach(path reverse(paths)
      names = reverse(sections[path])
      count = length(names)
      shown = nil
      while(names && length(shown) < limit
        shown = cons(car(names) shown)
        names = cdr(names))
      parts = cons(
        cond(
          ((count == 0) sprintf(nil "%L (no section)" path))
          ((count <= limit) sprintf(nil "%L (%s)" path buildString(reverse(shown) " ")))
          (t sprintf(nil "%L (%s ... %d sections)" path buildString(reverse(shown) " ") count)))
        parts))
    if(rows then
      sprintf(nil "%d %s: %s" length(rows) if(length(rows) == 1 then "entry" else "entries")
        buildString(reverse(parts) ", "))
    else
      "none")
  )
)

; A default model list as Validate prints it: compact when the list is
; readable, else as it is.
procedure(gmIdMdDefaultsText(raw normalized verbose)
  if(verbose || !cadr(normalized) then
    sprintf(nil "=%L" raw)
  else
    strcat(": " gmIdMdRowsText(car(normalized))))
)

procedure(gmIdMdDiscover(cfg corner @optional verbose)
  let((libName nCell pCell rootsData roots root nId pId identifiers rawTool rawEnv
       toolResult envResult hints hint normalized budget visited files path info
       catalog inspectResult report defaultPlan plan status row nMatches pMatches
       allPaths shown queue queued pathSeen includeRef child nativePlan
       nOuter pOuter aliasN aliasP note choice toolRows envRows)
    libName = cfg['deviceLibrary]
    nCell = cfg['nmosCell]
    pCell = cfg['pmosCell]
    unless(stringp(corner) && pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" corner)
      error("gmId models: invalid logical process-corner label.\n"))
    printf("\n========== GMID MODEL DISCOVERY BEGIN ==========\n")
    printf("  DISCOVERY_REVISION=%s LIBRARY=%L DEVICES=%L CORNER=%L\n"
      gmIdMdRevision() libName list(nCell pCell) corner)
    rootsData = gmIdMdRoots(libName)
    roots = caddr(rootsData)
    printf("  LIBRARY_READ_PATH=%L TECHNOLOGY_LIBRARY=%L\n" car(rootsData) cadr(rootsData))
    printf("  DERIVED_MODEL_ROOTS=%L\n" roots)
    nId = gmIdMdModelId(libName nCell)
    pId = gmIdMdModelId(libName pCell)
    identifiers = gmIdMdUnique(list(nId pId))
    printf("  CDF_MODEL_IDENTIFIERS NMOS=%L PMOS=%L\n" nId pId)
    toolResult = errset(asiGetEnvOptionVal(asiGetTool('spectre) "modelFiles") nil)
    envResult = errset(envGetVal("spectre.envOpts" "modelFiles") nil)
    when(toolResult rawTool = car(toolResult))
    when(envResult rawEnv = car(envResult))
    toolRows = gmIdMdNormalize(rawTool)
    envRows = gmIdMdNormalize(rawEnv)
    ; Compact unless verbose (gmIdDiscoverModels, device report)
    printf("  SPECTRE_TOOL_DEFAULTS%s\n" gmIdMdDefaultsText(rawTool toolRows verbose))
    if(!verbose && rawEnv && cadr(envRows) && cadr(toolRows) && equal(car(envRows) car(toolRows)) then
      printf("  SPECTRE_ENV_DEFAULTS: the same entries\n")
    else
      printf("  SPECTRE_ENV_DEFAULTS%s\n" gmIdMdDefaultsText(rawEnv envRows verbose)))
    hints = list(list("SPECTRE_TOOL_DEFAULTS" toolRows)
                 list("SPECTRE_ENV_DEFAULTS" envRows))
    budget = makeTable('gmIdMdBudget nil)
    budget['dirs] = 0
    budget['files] = 0
    budget['lines] = 0
    budget['pathSkips] = 0
    budget['roots] = roots
    nativePlan = gmIdMdNativePlan(hints roots corner identifiers)
    if(nativePlan then
      plan = nativePlan['entries]
      catalog = nativePlan['catalog]
      allPaths = nativePlan['paths]
      budget['lines] = nativePlan['lines]
      status = "AUTO_PDK_DEFAULTS_CANDIDATE"
      printf("  DISCOVERY_MODE=NATIVE_DEFAULTS; DIRECTORY_SCAN_REQUESTED=nil\n")
      printf("  SELECTED_SOURCE=%s\n" nativePlan['source])
      when(nativePlan['note] printf("  MODEL_PLAN_NOTE=%s\n" nativePlan['note]))
    else
      printf("  DISCOVERY_MODE=DIRECTORY_FALLBACK\n")
      visited = makeTable('gmIdMdVisited nil)
      files = makeTable('gmIdMdFiles nil)
      foreach(root roots gmIdMdWalk(root 0 budget visited files))
      ; Make native hinted files a priority, but only within this PDK's roots.
      allPaths = nil
      foreach(hint hints
        normalized = cadr(hint)
        foreach(row car(normalized)
          path = gmIdMdResolvePath(car(row))
          unless(path gmIdMdSkipPath(car(row) budget))
          when(gmIdMdOwned(path roots) && isFile(path)
            allPaths = cons(path allPaths))))
      ; Nearest the model folder first, the smallest first: corner files
      ; are read before long model card files use up the lines
      allPaths = gmIdMdUnique(append(reverse(allPaths)
                   gmIdMdScanOrder(sort(getq(files ?) 'alphalessp) roots)))
      catalog = makeTable('gmIdMdCatalog nil)
      queue = allPaths
      queued = makeTable('gmIdMdQueuedIncludes nil)
      pathSeen = makeTable('gmIdMdReadFiles nil)
      shown = 0
      while(queue
        path = car(queue)
        queue = cdr(queue)
        unless(pathSeen[path]
          pathSeen[path] = t
          inspectResult = errset(gmIdMdInspect(path identifiers budget) nil)
          if(inspectResult then
            info = car(inspectResult)
            catalog[path] = info
            when(shown < 30 || info['definitions]
              printf("\n  FILE=%L\n" path)
              printf("    SECTIONS=%L\n" info['sections])
              printf("    DEVICE_DECLARATIONS=%L\n" info['definitions])
              printf("    INCLUDE_COUNT=%d OPAQUE=%L TRUNCATED=%L\n"
                info['includes] info['opaque] info['truncated])
              shown = shown + 1)
            foreach(includeRef info['includeRefs]
              child = cadr(includeRef)
              when(gmIdMdOwned(child roots) && isFile(child) && !pathSeen[child] && !queued[child]
                if(member(child allPaths) || length(allPaths) < 140 then
                  queued[child] = t
                  unless(member(child allPaths) allPaths = append(allPaths list(child)))
                  ; After the files already waiting
                  queue = append(queue list(child))
                else budget['limited] = t)))
          else
            budget['limited] = t
            printf("  UNREADABLE_CANDIDATE=%L\n" path))))
      ; Include traversal can establish device coverage in a corner wrapper.
      ; A match that another match includes is part of that one, so the
      ; outer one is kept (gmIdMdOutermost). Outer alternatives are
      ; ranked (gmIdMdChoose); only a tie stays ambiguous.
      nMatches = gmIdMdMatches(allPaths catalog nId corner nil)
      pMatches = gmIdMdMatches(allPaths catalog pId corner nil)
      ; Gpdk180 names its typical corner NN: another typical name only
      ; when no section labeled with the corner declares both devices
      when((!nMatches || !pMatches) && lowerCase(corner) == "tt"
        aliasN = gmIdMdMatches(allPaths catalog nId corner t)
        aliasP = gmIdMdMatches(allPaths catalog pId corner t)
        when(aliasN && aliasP
          nMatches = aliasN
          pMatches = aliasP
          note = sprintf(nil "no section labeled %s declares both devices; the typical section %s is used"
            corner cadr(car(aliasN)))
          printf("  CORNER_ALIAS: %s\n" note)))
      foreach(hint hints
        unless(plan
          normalized = cadr(hint)
          defaultPlan = gmIdMdDefaultPlan(car(normalized) cadr(normalized)
                        roots catalog corner)
          when(defaultPlan
            plan = defaultPlan
            status = "AUTO_PDK_DEFAULTS_CANDIDATE"
            printf("\n  SELECTED_SOURCE=%s\n" car(hint)))))
      nOuter = gmIdMdOutermost(nMatches catalog)
      pOuter = gmIdMdOutermost(pMatches catalog)
      unless(plan
        when(nId && pId && !budget['limited] && nOuter && pOuter
          choice = gmIdMdChoose(nOuter pOuter catalog roots libName)
          when(car(choice)
            plan = car(choice)
            status = "AUTO_DEVICE_DECLARATION_CANDIDATE"
            when(cadr(choice)
              note = if(note then strcat(note "; " cadr(choice)) else cadr(choice))))))
      ; The PDK's corner file, when the files read could not prove a
      ; plan (too long or protected; a PDK's top.scs top_tt ...).
      ; Not over a tie of proven candidates.
      unless(plan || (nId && pId && !budget['limited] && nOuter && pOuter)
        choice = gmIdMdCornerFilePlan(allPaths catalog roots corner list(nId pId) libName)
        when(car(choice)
          plan = car(choice)
          status = "AUTO_CORNER_FILE_CANDIDATE"
          note = cadr(choice)))
      unless(plan note = nil)
    )
    unless(status
      status = if(nMatches || pMatches || rawTool || rawEnv then
                 "AMBIGUOUS_OR_UNVERIFIED" else "NO_MATCHING_MODEL_PLAN"))
    report = makeTable('gmIdMdReport nil)
    report['revision] = gmIdMdRevision()
    report['library] = libName
    report['libraryReadPath] = car(rootsData)
    report['nmosCell] = nCell
    report['pmosCell] = pCell
    report['corner] = corner
    report['modelIdentifiers] = list(nId pId)
    report['entries] = plan
    report['status] = status
    report['catalog] = catalog
    report['scanLimited] = budget['limited]
    report['pathSkips] = budget['pathSkips]
    report['discoveryMode] = if(nativePlan then "NATIVE_DEFAULTS" else "DIRECTORY_FALLBACK")
    report['simulationVerified] = nil
    report['substituted] = when(nativePlan nativePlan['substituted])
    report['note] = if(nativePlan then nativePlan['note] else note)
    ; A default list switched to the corner (tsmcN65: tt* -> ss*)
    report['cornerFrom] = when(nativePlan nativePlan['cornerFrom])
    report['switched] = when(nativePlan nativePlan['switched])
    report['kept] = when(nativePlan nativePlan['kept])
    gmIdModelDiscoveryState['lastReport] = report
    if(nativePlan then
      printf("\n  DEVICE_MODEL_AND_DEPENDENCY_CHECK=DEFERRED_TO_SPECTRE\n")
    else
      printf("\n  NMOS_MATCHING_ENTRIES=%L\n" nMatches)
      printf("  PMOS_MATCHING_ENTRIES=%L\n" pMatches)
      unless(equal(nOuter nMatches) && equal(pOuter pMatches)
        printf("  OUTERMOST_ENTRIES NMOS=%L PMOS=%L\n" nOuter pOuter))
      when(note printf("  MODEL_PLAN_NOTE=%s\n" note))
    )
    printf("  SCANNED_DIRECTORIES=%d FILES=%d LINES=%d SCAN_LIMITED=%L\n"
      budget['dirs] length(allPaths) budget['lines] budget['limited])
    printf("  SKIPPED_MODEL_PATHS=%d\n" budget['pathSkips])
    if(verbose then
      printf("  SELECTED_MODEL_ENTRIES=%L\n" plan)
    else
      printf("  SELECTED_MODEL_ENTRIES: %s\n" gmIdMdRowsText(plan)))
    printf("  RESULT=%s; SIMULATION_VERIFIED=nil\n" status)
    printf("========== GMID MODEL DISCOVERY END ==========\n\n")
    status
  )
)

; For the corner of the last Validate when none is given.
procedure(gmIdDiscoverModels(@optional corner)
  let((cfg result)
    unless(boundp('gmIdUiState) && gmIdUiState['config]
      error("gmId models: press Validate in the Characterization window first (gm/Id Toolbox > Characterization...); gmIdDiscoverModels() uses its device library and cells.\n"))
    cfg = gmIdUiState['config]
    unless(corner corner = gmIdMdConfigCorner(cfg))
    gmIdModelDiscoveryState['lastReport] = nil
    result = errset(gmIdMdDiscover(cfg corner t) t)
    if(result then car(result) else nil)
  )
)

; ---------------------------------------------------------------------------
; Model files typed in the Characterization window (Advanced options, Model files)
; ---------------------------------------------------------------------------

; A file's section names (gmIdMdFileSections), kept for the session until
; the file changes.
procedure(gmIdMdSessionSections(path)
  let((cache entry modified budget sections)
    unless(gmIdModelDiscoveryState['sections]
      gmIdModelDiscoveryState['sections] = makeTable('gmIdMdSessionSections nil))
    cache = gmIdModelDiscoveryState['sections]
    modified = car(errset(fileTimeModified(path) nil))
    entry = cache[path]
    if(entry && car(entry) == modified then
      cadr(entry)
    else
      budget = makeTable('gmIdMdSessionBudget nil)
      budget['lines] = 0
      sections = gmIdMdFileSections(path makeTable('gmIdMdOneFile nil) budget)
      cache[path] = list(modified sections)
      sections)
  )
)

; The corners of (section corner) rows, each once (the first spelling),
; typical first.
procedure(gmIdMdOrderedLabels(rows)
  let((seen labels row word label ordered)
    seen = makeTable('gmIdMdOrderedSeen nil)
    foreach(row rows
      unless(seen[lowerCase(cadr(row))]
        seen[lowerCase(cadr(row))] = t
        labels = cons(cadr(row) labels)))
    foreach(word gmIdMdCornerWords()
      foreach(label labels
        when(lowerCase(label) == word ordered = cons(label ordered))))
    reverse(ordered)
  )
)

; The corners of typed model files (rows (path [section])), typical first:
; the Characterization window's Corner list while Model files holds them. nil when
; their files have no corner sections.
procedure(gmIdMdTypedCorners(rows)
  let((row paths path cornerRows sibling)
    foreach(row rows
      path = car(row)
      when(stringp(path) && !member(path paths) paths = cons(path paths))
      ; A typed file with one corner (top.scs top_tt): the corner
      ; file beside it too (corners.scs)
      when(stringp(path) && cadr(row) && gmIdMdCornerToken(cadr(row)) &&
           length(gmIdMdCornerSet(gmIdMdCornerSections(gmIdMdSessionSections(path)))) < 2
        sibling = gmIdMdSiblingCornerFile(path cadr(row))
        when(sibling && !member(car(sibling) paths) paths = cons(car(sibling) paths))))
    foreach(path reverse(paths)
      cornerRows = append(cornerRows gmIdMdCornerSections(gmIdMdSessionSections(path))))
    gmIdMdOrderedLabels(cornerRows)
  )
)

; The section of (section corner) rows for the corner (for tt, a typical
; one when none is labeled tt): the one named like the devices, else the one
; with the fewest name parts, else the shortest, else the first; nil when
; there is none.
procedure(gmIdMdBestCornerSection(cornerRows corner @optional identifiers)
  let((typical row candidates section best score bestScore)
    typical = list("nn" "typ" "typical" "nom" "nominal" "tm")
    foreach(row cornerRows
      when(lowerCase(cadr(row)) == lowerCase(corner) candidates = cons(car(row) candidates)))
    when(!candidates && lowerCase(corner) == "tt"
      foreach(row cornerRows
        when(member(lowerCase(cadr(row)) typical) candidates = cons(car(row) candidates))))
    foreach(section reverse(candidates)
      score = list(if(identifiers && gmIdMdNamedLike(section identifiers) then 0 else 1)
                   gmIdMdPartCount(section) strlen(section))
      when(!best || gmIdMdRankBefore(score bestScore)
        best = section
        bestScore = score))
    best
  )
)

; "a b c ... (12 sections)": at most `limit` names.
procedure(gmIdMdFirstNames(names limit)
  let((shown rest)
    rest = names
    while(rest && length(shown) < limit
      shown = cons(car(rest) shown)
      rest = cdr(rest))
    if(rest then
      sprintf(nil "%s ... (%d sections)" buildString(reverse(shown) " ") length(names))
    else
      buildString(reverse(shown) " "))
  )
)

; Model files typed in the Characterization window (rows (path [section]), as
; gmIdSpUserModels reads them) for the corner:
;  - a section naming a corner (top_tt, tt_25) becomes the same file's
;    section for the corner (top_ss, ss_25); one that has none stays as
;    typed, and the files it reads are searched for the devices as for a
;    default list (gmIdMdKeptCheck): when they declare them, or nothing
;    could be switched, the corner cannot be given (error);
;  - a file typed without a section that has corner sections gets its
;    section for the corner (gmIdMdBestCornerSection);
;  - other entries (stat, mos, a file without sections) stay as typed.
; Returns a table: entries, corner (nil when no entry follows it: the
; Corner is not used), switched (path from to), chosen (path section),
; kept (path section), keptFrom, note.
procedure(gmIdMdTypedPlan(rows corner @optional identifiers roots)
  let((plan row path section sections token target cornerRows candidate entries
       switched chosen kept from used atCorner check note text sibling besideNotes)
    unless(stringp(corner) && pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" corner)
      error("gmId models: Model files: %L is not a process corner.\n" corner))
    foreach(row rows
      path = car(row)
      section = cadr(row)
      token = when(section gmIdMdCornerToken(section))
      cond(
        (token
          used = t
          if(lowerCase(car(token)) == lowerCase(corner) then
            atCorner = t
            entries = cons(list(path section) entries)
          else
            target = gmIdMdSwitched(section car(token) corner gmIdMdSessionSections(path))
            ; None in that file: the corner file beside it
            ; (top.scs top_tt -> corners.scs top_ss)
            unless(target
              sibling = gmIdMdSiblingCornerFile(path section)
              target = when(sibling
                         gmIdMdSwitched(section car(token) corner
                           gmIdMdSessionSections(car(sibling))))
              when(target
                besideNotes = cons(sprintf(nil "%s has no section %s; %s beside it is used (its %s includes %s files)"
                  path gmIdMdCornerReplaced(section corner) car(sibling) section
                  if(cadr(sibling) then "the same" else "other")) besideNotes)
                path = car(sibling)))
            if(target then
              switched = cons(list(path section target) switched)
              entries = cons(list(path target) entries)
            else
              kept = cons(list(path section) kept)
              unless(member(lowerCase(car(token)) from) from = cons(lowerCase(car(token)) from))
              entries = cons(list(path section) entries))))
        (section
          entries = cons(list(path section) entries))
        (t
          sections = gmIdMdSessionSections(path)
          cornerRows = gmIdMdCornerSections(sections)
          candidate = gmIdMdBestCornerSection(cornerRows corner identifiers)
          cond(
            (candidate
              used = t
              chosen = cons(list(path candidate) chosen)
              entries = cons(list(path candidate) entries))
            (cornerRows
              error("gmId models: Model files: %s has no section for corner %s (its corners: %s). Choose one of them as Corner, or type the section after the file.\n"
                path corner buildString(gmIdMdOrderedLabels(cornerRows) " ")))
            (sections
              error("gmId models: Model files: %s has sections (%s) and none of them is for a process corner: type the section after the file.\n"
                path gmIdMdFirstNames(sections 6)))
            (t
              entries = cons(list(path) entries))))))
    kept = reverse(kept)
    when(kept
      text = buildString(gmIdMdSectionsOf(kept) " ")
      cond(
        ((!switched && !chosen && !atCorner)
          row = car(kept)
          error("gmId models: Model files: %s has no section %s for corner %s (its corners: %s). Choose one of them as Corner, or type the section you want.\n"
            car(row) gmIdMdCornerReplaced(cadr(row) corner) corner
            buildString(gmIdMdOrderedLabels(gmIdMdCornerSections(gmIdMdSessionSections(car(row)))) " ")))
        (t
          check = gmIdMdKeptCheck(kept identifiers roots car(from))
          cond(
            ((car(check) == 'declares)
              error("gmId models: Model files: corner %s is not available for the devices: %s has no %s version (%s).\n"
                corner text corner buildString(cadr(check) "; ")))
            ((car(check) == 'unknown)
              note = sprintf(nil "%d typed section(s) have no %s version and stay as typed (%s); not all the files they read could be searched for the devices (%s)"
                length(kept) corner text gmIdMdRelativeText(cadr(check) roots)))
            (t
              note = sprintf(nil "%d typed section(s) have no %s version and stay as typed (%s); they do not declare the devices"
                length(kept) corner text))))))
    when(besideNotes
      note = if(note then
               sprintf(nil "%s; %s" buildString(reverse(besideNotes) "; ") note)
             else
               buildString(reverse(besideNotes) "; ")))
    plan = makeTable('gmIdMdTypedPlan nil)
    plan['entries] = reverse(entries)
    plan['corner] = when(used corner)
    plan['switched] = reverse(switched)
    plan['chosen] = reverse(chosen)
    plan['kept] = kept
    plan['keptFrom] = car(from)
    plan['note] = note
    plan
  )
)

; The configuration's corner (cfg['corner], the Characterization window's
; Corner; tt when it has none).
procedure(gmIdMdConfigCorner(cfg)
  if(stringp(cfg['corner]) && cfg['corner] != "" then cfg['corner] else "tt")
)

; The model plan of a configuration at its corner: list(path [section]) rows,
; copied from the last discovery report when it is for the same library,
; cells, corner and unchanged files, else from a new discovery; nil when
; there is none.
procedure(gmIdModelPlanForConfig(cfg)
  let((report entries row path result libObj valid info corner)
    corner = gmIdMdConfigCorner(cfg)
    report = gmIdModelDiscoveryState['lastReport]
    libObj = ddGetObj(cfg['deviceLibrary])
    valid = report && report['revision] == gmIdMdRevision() && libObj &&
      report['library] == cfg['deviceLibrary] &&
      report['nmosCell] == cfg['nmosCell] && report['pmosCell] == cfg['pmosCell] &&
      report['corner] == corner &&
      report['libraryReadPath] == gmIdMdResolvePath(libObj~>readPath)
    when(valid
      foreach(row report['entries]
        path = car(row)
        info = report['catalog][path]
        unless(isFile(path) && info && info['modified] == fileTimeModified(path)
          valid = nil)))
    unless(valid
      gmIdModelDiscoveryState['lastReport] = nil
      gmIdMdDiscover(cfg corner)
      report = gmIdModelDiscoveryState['lastReport])
    when(report
      printf("  MODEL_PLAN_STATUS=%s SIMULATION_VERIFIED=%L\n"
        report['status] report['simulationVerified])
      foreach(row report['entries]
        path = car(row)
        entries = cons(if(cadr(row) then list(path cadr(row)) else list(path)) entries))
      result = reverse(entries))
    result
  )
)
