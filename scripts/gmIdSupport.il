; gmIdSupport.il -- gm/Id Toolbox 2.0.0: shared support
; Copyright (c) 2026 Samarth Walse. All rights reserved.
; https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso
;
; Loaded first by gmIdToolbox.il. Holds what every other file uses:
;   - the Toolbox revision and its folder (<toolbox>: the folder that holds
;     scripts/, runs/, settings.txt and load.log);
;   - the library and cell lists of the Characterization window, the parsing of
;     typed numbers (widths, lengths) without evaluating any SKILL;
;   - the window settings kept between Virtuoso sessions (settings.txt).
; Standard C-style SKILL; developed and tested on Virtuoso IC25.1.

unless(boundp('gmIdUiState) gmIdUiState = makeTable('gmIdUiState nil))
unless(boundp('gmIdSetState) gmIdSetState = makeTable('gmIdSettings nil))

procedure(gmIdToolboxRevision() "2.0.0")

; ---------------------------------------------------------------------------
; The Toolbox folder
; ---------------------------------------------------------------------------

; The message of the error errset caught last, read from errset.errset
; (its fifth element holds the "*Error* ..." text), without "*Error* ", the
; "gmId backend: " style prefix and trailing newlines; nil when unreadable.
; Lets a window show the reason of a failure instead of pointing at the CIW.
procedure(gmIdErrorText()
  let((name info data text)
    name = stringToSymbol("errset.errset")
    info = when(boundp(name) symeval(name))
    data = when(listp(info) && length(info) >= 5 nth(4 info))
    ; one or two terms: the first string that has a message in it
    foreach(item cond((stringp(data) list(data)) (listp(data) data) (t nil))
      when(!text && stringp(item)
        text = gmIdErrorTrim(item)))
    text
  )
)

; "*Error* gmId backend: message\n" -> "message"; nil when nothing is left.
procedure(gmIdErrorTrim(text)
  let((cut i)
    when(strlen(text) >= 7 && substring(text 1 7) == "*Error*"
      text = if(strlen(text) > 7 then substring(text 8) else ""))
    while(text != "" && member(substring(text 1 1) list(" " "\t" "\n" "\r"))
      text = if(strlen(text) > 1 then substring(text 2) else ""))
    when(strlen(text) > 6 && substring(text 1 4) == "gmId"
      i = 5
      while(!cut && i < min(strlen(text) 32)
        when(substring(text i 2) == ": " && pcreMatchp("^gmId[A-Za-z ]*$" substring(text 1 i - 1))
          cut = i + 2)
        i = i + 1)
      when(cut && cut <= strlen(text)
        text = substring(text cut)))
    while(text != "" && member(substring(text strlen(text) 1) list("\n" "\r" " " "\t"))
      text = if(strlen(text) > 1 then substring(text 1 strlen(text) - 1) else ""))
    unless(text == "" text)
  )
)

; <toolbox>: the folder above the scripts folder gmIdToolbox.il was loaded
; from. Without the loader (a file loaded by itself) it is the Virtuoso
; working directory.
procedure(gmIdToolboxFolder()
  let((folder)
    folder = when(boundp('gmIdLoaderState) && gmIdLoaderState gmIdLoaderState['folder])
    if(stringp(folder) && folder != "" then folder else getWorkingDir())
  )
)

; ---------------------------------------------------------------------------
; Libraries, cells and typed numbers
; ---------------------------------------------------------------------------

; The libraries of the library manager, sorted.
procedure(gmIdUiLibraries()
  let((names)
    names = ddGetLibList()~>name
    if(names then sort(names 'alphalessp) else list("<no libraries>"))
  )
)

; The cells of a library that have a symbol view, sorted, after the
; "<select device>" placeholder. No cellview is opened.
procedure(gmIdUiSymbolCells(libName)
  let((libObj names cellObj)
    libObj = ddGetObj(libName)
    when(libObj
      foreach(cellObj libObj~>cells
        when(ddGetObj(libName cellObj~>name "symbol")
          names = cons(cellObj~>name names))))
    cons("<select device>" sort(names 'alphalessp))
  )
)

; A positive number typed as a decimal or scientific literal with an optional
; SPICE scale suffix ("5u", "1.5e-6", "200n"). Typed text is never evaluated.
procedure(gmIdUiPositiveLiteral(token context)
  let((value)
    unless(pcreMatchp(
      "^[+]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)(?:[eE][+-]?[0-9]+)?(?:[fpnumkKMGT]|meg)?$"
      token)
      error("%s: invalid numeric literal '%s'.\n" context token))
    value = cdfParseFloatString(token)
    unless(numberp(value) && value > 0.0
      error("%s: values must be positive.\n" context))
    value
  )
)

; "5u 30u, 200u" -> list(5e-06 3e-05 0.0002).
procedure(gmIdUiPositiveList(text context)
  let((tokens values token)
    tokens = parseString(text " ,\t\n")
    unless(tokens error("%s: enter at least one value.\n" context))
    foreach(token tokens
      values = cons(gmIdUiPositiveLiteral(token context) values))
    reverse(values)
  )
)

; Widths "5u 30u 200u" and Lengths "280n 340n; 580n; 1.5u" (one group per
; width, groups separated by ';') -> the explicit (W L) pairs, in order.
; Never a Cartesian product; a repeated pair is an error.
procedure(gmIdUiGeometryPairs(widthText lengthText)
  let((widths groups lengths pairs index group lValue)
    widths = gmIdUiPositiveList(widthText "Widths")
    when(pcreMatchp("^[ \t]*;|;[ \t]*$|;[ \t]*;" lengthText)
      error("Lengths: a group between ';' is empty.\n"))
    groups = parseString(lengthText ";")
    unless(length(widths) == length(groups)
      error("Lengths: give one group per width (%d widths, %d groups).\n"
        length(widths) length(groups)))
    index = 0
    foreach(group groups
      lengths = gmIdUiPositiveList(group "Lengths")
      foreach(lValue lengths
        let((pair)
          pair = list(nth(index widths) lValue)
          when(member(pair pairs) error("Duplicate W/L pair: %L.\n" pair))
          pairs = cons(pair pairs)))
      index = index + 1)
    reverse(pairs)
  )
)

; ---------------------------------------------------------------------------
; Window settings (<toolbox>/settings.txt)
; ---------------------------------------------------------------------------
;
; Kept: every field of the Characterization window and the plot dashboard's
; Run, Device, X axis, Y axis and "Stop curves at |Vgs| = VDD" (the Lengths
; selection is not kept). Written whenever one of them changes, at Validate
; and when Virtuoso exits; read when the windows are made in a new session.
; Plain text, one setting per line, the value being the rest of the line:
;   GMID_SETTINGS 1
;   saved <time> toolbox <revision>
;   main.widths 5u 30u 200u
;   board.xMetric gm/Id (1/V)
; An empty results folder means the default one. A value that no longer fits
; its field (a library that is gone) leaves that field at its default;
; unknown lines are ignored. The file is written to settings.txt.tmp first
; and then renamed, so an interrupted write never leaves half a file.
; Virtuoso calls gmIdSettingsAtExit() before it exits (regExitBefore); it
; always returns t, so it never stops the exit.

procedure(gmIdSettingsPath()
  strcat(gmIdToolboxFolder() "/settings.txt")
)

; A line without its line end.
procedure(gmIdSettingsChomp(line)
  let((n)
    n = strlen(line)
    while(n > 0 && member(substring(line n 1) list("\n" "\r"))
      n = n - 1)
    if(n > 0 then substring(line 1 n) else "")
  )
)

; One line per value: line ends and tabs become spaces.
procedure(gmIdSettingsClean(text)
  let((out index ch)
    if(pcreMatchp("[\r\n\t]" text) then
      out = ""
      for(index 1 strlen(text)
        ch = substring(text index 1)
        out = strcat(out if(member(ch list("\n" "\r" "\t")) then " " else ch)))
      out
    else
      text)
  )
)

; A field value as text: strings as they are, numbers in %.15g (2.5 ->
; "2.5"), t and nil for check boxes.
procedure(gmIdSettingsText(value)
  cond(
    (stringp(value) gmIdSettingsClean(value))
    (fixp(value) sprintf(nil "%d" value))
    (floatp(value) sprintf(nil "%.15g" value))
    ((value == t) "t")
    ((value == nil) "nil")
    (t gmIdSettingsClean(sprintf(nil "%L" value))))
)

; "2.5" -> 2.5; anything that is not a plain number -> nil.
procedure(gmIdSettingsNumber(text)
  when(stringp(text) &&
       pcreMatchp("^[ ]*[-+]?([0-9]+[.]?[0-9]*|[.][0-9]+)([eE][-+]?[0-9]+)?[ ]*$" text)
    atof(text))
)

; The lines of a settings file: list(header list(key value) ...), or nil
; when there is no file. Comment lines and the "saved" line are skipped.
procedure(gmIdSettingsLines(path)
  let((port line text key header rows)
    when(isFile(path)
      unwindProtect(
        progn(
          port = infile(path)
          when(port
            while(gets(line port)
              text = gmIdSettingsChomp(line)
              key = car(parseString(text " "))
              cond(
                (!key nil)
                (pcreMatchp("^#" key) nil)
                (!header header = text)
                (member(key list("saved" "GMID_SETTINGS")) nil)
                (substring(text 1 strlen(key)) != key nil)
                (t
                  rows = cons(list(key if(strlen(text) > strlen(key) + 1 then
                                         substring(text strlen(key) + 2)
                                       else
                                         ""))
                              rows))))))
        when(port close(port)))
      cons(header reverse(rows)))
  )
)

; The settings file as a table "main.widths" -> "5u 30u 200u", or nil when
; there is no file or it is not a settings file.
procedure(gmIdSettingsRead()
  let((path lines table row)
    path = gmIdSettingsPath()
    lines = gmIdSettingsLines(path)
    when(lines
      if(car(lines) == "GMID_SETTINGS 1" then
        table = makeTable('gmIdSavedSettings nil)
        foreach(row cdr(lines) table[car(row)] = cadr(row))
      else
        printf("gmId: %s is not a settings file of the gm/Id Toolbox; it is ignored (and replaced when a setting changes).\n"
          path)))
    table
  )
)

; The settings of this session: read from the file the first time.
procedure(gmIdSettingsValues()
  let((outcome saved)
    unless(gmIdSetState['values]
      outcome = errset(gmIdSettingsRead() t)
      saved = when(outcome car(outcome))
      gmIdSetState['values] = if(saved then saved else makeTable('gmIdSavedSettings nil))
      gmIdSetState['readFrom] = when(saved gmIdSettingsPath()))
    gmIdSetState['values]
  )
)

procedure(gmIdSettingsGet(key)
  let((values)
    values = gmIdSettingsValues()
    values[key]
  )
)

procedure(gmIdSettingsPut(key value)
  let((values)
    values = gmIdSettingsValues()
    values[key] = gmIdSettingsText(value)
    t
  )
)

; Write `text` (the setting lines) to `path` through a temporary file.
procedure(gmIdSettingsWrite(path text)
  let((temporary port)
    temporary = strcat(path ".tmp")
    port = outfile(temporary)
    unless(port error("gmId settings: cannot write %L.\n" temporary))
    unwindProtect(
      progn(
        fprintf(port "# gm/Id Toolbox: the fields of the Characterization window and the choices of\n")
        fprintf(port "# the plot dashboard. Written whenever one of them changes; read when the\n")
        fprintf(port "# windows open in a new Virtuoso session. Delete this file to start from the\n")
        fprintf(port "# defaults.\n")
        fprintf(port "GMID_SETTINGS 1\n")
        fprintf(port "saved %s toolbox %s\n" getCurrentTime() gmIdToolboxRevision())
        fprintf(port "%s" text))
      close(port))
    unless(renameFile(temporary path)
      ; a file system that does not let a rename replace a file
      deleteFile(path)
      unless(renameFile(temporary path)
        error("gmId settings: cannot replace %L.\n" path)))
    t
  )
)


; Save the settings of this session if they changed. Never raises: a
; failure prints one warning per session and returns nil.
procedure(gmIdSettingsSave()
  let((values keys key text path outcome)
    values = gmIdSettingsValues()
    keys = sort(getq(values ?) 'alphalessp)
    text = ""
    foreach(key keys
      text = strcat(text key " " values[key] "\n"))
    if(text == gmIdSetState['savedText] then
      t
    else
      path = car(errset(gmIdSettingsPath() nil))
      outcome = when(path errset(gmIdSettingsWrite(path text) nil))
      if(outcome && car(outcome) then
        gmIdSetState['savedText] = text
        t
      else
        unless(gmIdSetState['warned]
          gmIdSetState['warned] = t
          printf("gmId: WARNING: the window settings could not be saved to %s (is that folder writable?). They are kept for this session only.\n"
            if(path then path else "the Toolbox folder")))
        nil))
  )
)

; Called by Virtuoso before it exits (registered below).
procedure(gmIdSettingsAtExit()
  when(isCallable('gmIdMainRemember) errset(gmIdMainRemember() nil))
  when(isCallable('gmIdBdRemember) errset(gmIdBdRemember() nil))
  t
)

; Registered once: an earlier registration of this session is removed first.
procedure(gmIdSettingsInstallExitHook()
  when(isCallable('regExitBefore)
    when(isCallable('remExitProc) errset(remExitProc('gmIdSettingsAtExit) nil))
    car(errset(regExitBefore('gmIdSettingsAtExit) nil)))
)

errset(gmIdSettingsInstallExitHook() t)
