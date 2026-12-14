; gmIdWindows.il -- gm/Id Toolbox 2.0.0: the windows
; Copyright (c) 2026 Samarth Walse. All rights reserved.
; https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso
;
; Loaded last by gmIdToolbox.il. The three windows of the Toolbox and its
; menu in the CIW banner ("gm/Id Toolbox"):
;   1. Shared: the window grid, section frames, the status area (message,
;      badge, progress bar with its percentage in the middle; its height
;      follows the message) and the menu
;   2. Plot dashboard: plots a run's results in ViVA (gmIdShowDashboard())
;   3. User guide: the topics of USER_GUIDE.txt (gmIdHelp())
;   4. Characterization window: the settings of a run, Validate, Build and
;      run, Stop (gmIdMainShow())
; Standard C-style SKILL; developed and tested on Virtuoso IC25.1.

; ===========================================================================
; 1. Shared: grid, frames, status area, menu
; ===========================================================================
;
; Every window is 915 pixels wide. Its sections are frames from x 10 to 905;
; the fields inside them run from x 22 to 893, in two columns of 428 pixels
; (x 22 and 465) or three of 280 (x 22, 317 and 612), with 125-pixel prompts,
; on rows 34 pixels apart (fields 28 pixels high). The buttons under the
; frames are 171 pixels wide, 10 apart; the status area is under them.

procedure(gmIdUiWidth() 915)

; Pixels under the status area: a margin and Virtuoso's own Close / Help row.
procedure(gmIdUiBottom() 52)

; A titled frame around a section (a group box), as list(field placement);
; where frames cannot be made, the title alone as a label. An untitled frame
; that cannot be made: nil.
procedure(gmIdUiFrame(name title y height)
  let((outcome field)
    when(isCallable('hiCreateFrameField)
      outcome = if(title then
                  errset(hiCreateFrameField(?name name ?labelText title) nil)
                else
                  errset(hiCreateFrameField(?name name) nil))
      field = when(outcome car(outcome)))
    cond(
      ((field && title) list(field list(10 y) list(895 height) 18))
      (field list(field list(10 y) list(895 height)))
      (title list(hiCreateLabel(?name name ?labelText title) list(14 y) list(400 18)))
      (t nil))
  )
)

; ---------------------------------------------------------------------------
; Status area
; ---------------------------------------------------------------------------
; A rich-text (hypertext) field. From left to right: a badge saying what kind
; of message it is (red "!" = needs attention, green "OK" = success, none =
; information), the message in the window's own text colour, and during a
; run a progress bar with the percentage done in its middle. Plain ASCII in
; the badges, so they render in every font. Where a hypertext field cannot
; be made, a read-only string field shows "(!) message  [47%]" instead.

procedure(gmIdStatusEscape(text)
  let((out index ch)
    out = ""
    for(index 1 strlen(text)
      ch = substring(text index 1)
      out = strcat(out cond((ch == "&" "&amp;") (ch == "<" "&lt;") (ch == ">" "&gt;")
                            (ch == "\n" "<br>") (t ch))))
    out
  )
)

; Badge colour and text for a kind, or nil (information).
procedure(gmIdStatusBadge(kind)
  cond(
    ((kind == 'attention) list("#d32f2f" "!"))
    ((kind == 'success) list("#2e7d32" "OK"))
    (t nil))
)

; progress: list(passedFraction failedFraction), each 0..1; or nil.
procedure(gmIdStatusPercent(progress)
  round(100.0 * max(0.0 min(1.0 car(progress) + cadr(progress))))
)

; Colour of the bar at pixel x: green before `done`, red before `failed`
; (pixel positions, done <= failed), grey after.
procedure(gmIdStatusBarColour(x done failed)
  cond(
    ((x < done) "#2e7d32")
    ((x < failed) "#c62828")
    (t "#757575"))
)

; The cells for pixels x0 to x1 of the bar, split where the colour changes.
procedure(gmIdStatusBarCells(x0 x1 done failed)
  let((cuts cells a b)
    cuts = list(x1)
    when(failed > x0 && failed < x1 cuts = cons(failed cuts))
    when(done > x0 && done < x1 && done != failed cuts = cons(done cuts))
    cells = ""
    a = x0
    foreach(b cuts
      when(b > a
        cells = strcat(cells sprintf(nil "<td width=\"%d\" bgcolor=\"%s\"></td>"
                  b - a gmIdStatusBarColour(a done failed)))
        a = b))
    cells
  )
)

; Estimated width in pixels of a bold digit or "%" (DejaVu Sans, 10 pt).
procedure(gmIdStatusCharWidth(ch)
  if(ch == "%" then 13 else 9)
)

; The progress bar, 200 pixels: green = W/L passed, red = failed, grey = to
; do, the percentage done in its middle in white. Every cell has a fixed
; width, so the bar never changes width. The text sits in one cell placed
; symmetrically about the middle, so it stays centred whatever the fill and
; the font (a font wider than estimated widens that cell, white-space:nowrap,
; instead of wrapping it: still centred); each character takes the colour
; of the bar under it.
procedure(gmIdStatusBarHtml(progress)
  let((width ok bad done failed text textWidth left right x spans index ch)
    width = 200
    ok = max(0.0 min(1.0 car(progress)))
    bad = max(0.0 min(1.0 - ok cadr(progress)))
    done = round(width * ok)
    failed = round(width * (ok + bad))
    text = sprintf(nil "%d%%" gmIdStatusPercent(progress))
    textWidth = 0
    for(index 1 strlen(text)
      textWidth = textWidth + gmIdStatusCharWidth(substring(text index 1)))
    left = (width - textWidth) / 2
    right = width - left
    x = left + (right - left - textWidth) / 2.0
    spans = ""
    for(index 1 strlen(text)
      ch = substring(text index 1)
      spans = strcat(spans sprintf(nil "<span style=\"background-color:%s\">%s</span>"
                gmIdStatusBarColour(x + gmIdStatusCharWidth(ch) / 2.0 done failed) ch))
      x = x + gmIdStatusCharWidth(ch))
    strcat("<table width=\"200\" cellspacing=\"0\" cellpadding=\"0\" border=\"0\"><tr>"
      gmIdStatusBarCells(0 left done failed)
      sprintf(nil "<td width=\"%d\" bgcolor=\"%s\" align=\"center\" style=\"white-space:nowrap\"><font color=\"#ffffff\"><b>%s</b></font></td>"
        right - left gmIdStatusBarColour(width / 2 done failed) spans)
      gmIdStatusBarCells(right width done failed)
      "</tr></table>")
  )
)

procedure(gmIdStatusHtml(message kind progress)
  let((badge)
    badge = gmIdStatusBadge(kind)
    strcat(
      "<table width=\"100%\" cellspacing=\"0\" cellpadding=\"3\"><tr>"
      if(badge then
        sprintf(nil "<td width=\"%d\" valign=\"top\"><table cellspacing=\"0\" cellpadding=\"1\" border=\"0\"><tr><td width=\"%d\" bgcolor=\"%s\" align=\"center\"><font color=\"#ffffff\"><b>%s</b></font></td></tr></table></td>"
          if(cadr(badge) == "!" then 26 else 36) if(cadr(badge) == "!" then 22 else 32) car(badge) cadr(badge))
      else
        "")
      sprintf(nil "<td valign=\"top\">%s</td>" gmIdStatusEscape(if(stringp(message) then message else "")))
      if(progress then
        sprintf(nil "<td width=\"212\" align=\"right\" valign=\"top\">%s</td>" gmIdStatusBarHtml(progress))
      else
        "")
      "</tr></table>")
  )
)

; Returns list(field isHypertext).
procedure(gmIdStatusCreate(name text)
  let((outcome field)
    when(isCallable('hiCreateHypertextField)
      outcome = errset(hiCreateHypertextField(?name name ?value gmIdStatusHtml(text 'normal nil)
        ?hasVerticalScrollbar nil ?hasHorizontalScrollbar nil) nil)
      field = when(outcome car(outcome)))
    if(field then
      list(field t)
    else
      list(hiCreateStringField(?name name ?prompt "Status" ?editable nil ?value text) nil))
  )
)

; Plain text of a status for a string field (no hypertext): "(!) ...".
procedure(gmIdStatusPlain(message kind progress)
  let((badge text)
    badge = gmIdStatusBadge(kind)
    text = if(stringp(message) then message else "")
    when(badge text = sprintf(nil "(%s) %s" cadr(badge) text))
    if(progress then sprintf(nil "%s  [%d%%]" text gmIdStatusPercent(progress)) else text)
  )
)

; The text last put in each status field is remembered here (a hypertext
; field may hand back its HTML rewritten), so an unchanged status is not
; set again on every refresh.
procedure(gmIdStatusSet(form name isHtml message kind progress)
  let((field text key)
    field = car(errset(get(form name) nil))
    unless(gmIdBdState['statusShown]
      gmIdBdState['statusShown] = makeTable('gmIdStatusShown nil))
    key = sprintf(nil "%L.%L" car(errset(form->hiFormSym nil)) name)
    when(field
      text = if(isHtml then gmIdStatusHtml(message kind progress) else gmIdStatusPlain(message kind progress))
      unless(gmIdBdState['statusShown][key] == text && field->value != nil
        field->value = text
        gmIdBdState['statusShown][key] = text))
    t
  )
)

; Lines a message takes in the status area: about 7 pixels a character, in
; the 610 pixels beside the badge and the bar (85 characters), or the 830
; pixels beside the badge alone (115); each line break starts a line.
procedure(gmIdStatusLines(message progress)
  let((perLine lines piece)
    perLine = if(progress then 85 else 115)
    lines = 0
    foreach(piece parseString(if(stringp(message) then message else "") "\n")
      lines = lines + 1 + (strlen(piece) - 1) / perLine)
    max(1 lines)
  )
)

; Height in pixels of a status area showing `lines` lines (3 to 12).
procedure(gmIdStatusHeight(lines)
  18 + 17 * max(3 min(12 lines))
)

; Resize the status field of a form on the screen: t when done.
; hiResizeField is given the field's name (its reference page says s_field);
; where that is refused, the field itself. The way that works is kept for the
; session, and after a refusal of both it is not tried again (each refusal
; prints a warning in the CIW).
procedure(gmIdStatusResize(form size)
  let((mode outcome)
    mode = gmIdBdState['resizeMode]
    cond(
      ((mode == 'none || !isCallable('hiResizeField)) nil)
      ((mode == 'name) car(errset(hiResizeField(form 'statusField size) nil)))
      ((mode == 'field) car(errset(hiResizeField(form get(form 'statusField) size) nil)))
      (t
        outcome = errset(hiResizeField(form 'statusField size) nil)
        if(outcome && car(outcome) then
          gmIdBdState['resizeMode] = 'name
        else
          outcome = errset(hiResizeField(form get(form 'statusField) size) nil)
          gmIdBdState['resizeMode] = if(outcome && car(outcome) then 'field else 'none))
        outcome && car(outcome)))
  )
)

; Make a window's status area as tall as its message needs (3 to 12 lines)
; and the window as tall as that. state: the window's state table, which
; keeps 'statusHeight; top: the status area's y; progress: the bar is shown
; (the message is narrower). While a run is in progress (growOnly) the area
; only grows, so the window does not jump with every progress message.
; Where Virtuoso cannot resize the field (hiResizeField) the area keeps its
; 3 lines.
procedure(gmIdStatusFit(form state top message progress @optional growOnly)
  let((current wanted outcome)
    current = state['statusHeight]
    unless(fixp(current) current = gmIdStatusHeight(3))
    wanted = gmIdStatusHeight(gmIdStatusLines(message progress))
    when(growOnly && wanted < current wanted = current)
    when(wanted != current
      outcome = gmIdStatusResize(form list(895 wanted))
      when(outcome
        state['statusHeight] = wanted
        when(isCallable('hiSetFormSize)
          errset(hiSetFormSize(form list(gmIdUiWidth() top + wanted + gmIdUiBottom())) nil))))
    t
  )
)

; ---------------------------------------------------------------------------
; Menu
; ---------------------------------------------------------------------------

; The "gm/Id Toolbox" menu in the CIW banner: Characterization..., Plot
; dashboard..., User guide.... Made once per session.
procedure(gmIdToolboxInstallMenu()
  let((ciw menus)
    ciwMenuInit()
    ciw = hiGetCIWindow()
    unless(ciw error("gm/Id Toolbox: the CIW is not interactive; open the windows with gmIdMainShow().\n"))
    menus = hiGetBannerMenus(ciw)
    unless(boundp('gmIdToolboxMenu) && gmIdToolboxMenu
      gmIdToolboxMenu = hiCreatePulldownMenu('gmIdToolboxMenu "gm/Id Toolbox"
        list(
          hiCreateMenuItem(?name 'gmIdToolboxMainItem ?itemText "Characterization..."
            ?callback "gmIdMainShow()")
          hiCreateMenuItem(?name 'gmIdToolboxBoardItem ?itemText "Plot dashboard..."
            ?callback "gmIdShowDashboard()")
          hiCreateMenuItem(?name 'gmIdToolboxGuideItem ?itemText "User guide..."
            ?callback "gmIdHelp()"))))
    unless(member('gmIdToolboxMenu menus)
      hiInsertBannerMenu(ciw gmIdToolboxMenu length(menus)))
    t
  )
)

; ===========================================================================
; 2. Plot dashboard
; ===========================================================================

unless(boundp('gmIdBdState) gmIdBdState = makeTable('gmIdBoardState nil))
unless(gmIdBdState['subwindowCounts]
  gmIdBdState['subwindowCounts] = makeTable('gmIdBdSubwindowCounts nil))
unless(fixp(gmIdBdState['serial]) gmIdBdState['serial] = 0)

; ---------------------------------------------------------------------------
; Names and formats of the graphs
; ---------------------------------------------------------------------------

procedure(gmIdBdParent(path)
  let((parts)
    parts = reverse(cdr(reverse(parseString(path "/"))))
    if(parts then strcat("/" buildString(parts "/")) else path)
  )
)

procedure(gmIdBdLess(a b) a < b)

; A length as the legends show it ("280 nm", "1.5 um"); see gmIdSpLength().
procedure(gmIdBdLength(value)
  gmIdSpLength(value)
)

; The X/Y list: the seven gm/Id-method quantities, then Vgs, Vth, Vdsat.
; Other keys (fT, Id, gm, gds, cgg, Vds, Vbs) stay available to
; gmIdPlotResult().
procedure(gmIdBdMetricKeys()
  list("gmOverId" "gmOverGds" "gmOverCgg" "idOverW" "gmOverW" "gdsOverId" "vov"
       "vgs" "vth" "vdsat")
)

; Cyclic-field rows (choice, metric key): "gm/Id (1/V)", "gm/gds (V/V)", ...
procedure(gmIdBdMetrics()
  let((key rows)
    foreach(key gmIdBdMetricKeys()
      rows = cons(list(gmIdXyLabel(gmIdXySpec(key)) key) rows))
    reverse(rows)
  )
)

procedure(gmIdBdMetricKey(choice)
  let((row key)
    foreach(row gmIdBdMetrics()
      when(!key && car(row) == choice key = cadr(row)))
    unless(key error("gmId dashboard: unsupported metric choice %L.\n" choice))
    key
  )
)

procedure(gmIdBdMetricChoice(key)
  let((row choice)
    foreach(row gmIdBdMetrics()
      when(cadr(row) == key choice = car(row)))
    choice
  )
)

procedure(gmIdBdDeviceChoices()
  list("Both (PMOS | NMOS)" "NMOS" "PMOS")
)

; Graph panels for a Device choice, left to right; one subwindow each.
; Panel = (device keys, device label); 'M0 = NMOS, 'M1 = PMOS. "Both" is
; gmIdPlotResult()'s name for "Both (PMOS | NMOS)"; "Both on one graph" is the
; fallback when ViVA cannot make two subwindows.
procedure(gmIdBdPanels(choice)
  cond(
    (member(choice list("Both (PMOS | NMOS)" "Both"))
      list(list(list('M1) "PMOS") list(list('M0) "NMOS")))
    ((choice == "Both on one graph") list(list(list('M0 'M1) "NMOS + PMOS")))
    ((choice == "NMOS") list(list(list('M0) "NMOS")))
    ((choice == "PMOS") list(list(list('M1) "PMOS")))
    (t error("gmId dashboard: unsupported device choice %L.\n" choice)))
)

; "Stop curves at |Vgs| = VDD" (each curve ends before its first sample
; with |Vgs| > VDD, where the bench is not realizable).
procedure(gmIdBdLimit()
  let((field)
    field = car(errset(get(gmIdBoardForm 'vddStop) nil))
    when(field && field->value t)
  )
)

procedure(gmIdBdPlural(count word)
  sprintf(nil "%d %s%s" count word if(count == 1 then "" else "s"))
)

; What the graph holds, shown after the title.
procedure(gmIdBdContext(tag targets repeated)
  let((first)
    first = car(targets)
    if(length(targets) == 1 then
      sprintf(nil "%s, W = %s, L = %s" tag
        gmIdBdLength(car(first['geometry])) gmIdBdLength(cadr(first['geometry])))
    else
      sprintf(nil "%s, %s" tag gmIdBdPlural(length(targets) if(repeated then "W/L" else "length"))))
  )
)

; "NMOS - gm/gds vs gm/Id (run_03, 6 lengths)".
procedure(gmIdBdTitle(deviceLabel xSpec ySpec context)
  sprintf(nil "%s - %s vs %s (%s)" deviceLabel car(ySpec) car(xSpec) context)
)

; Legend of one curve: "L = 280 nm"; "L = 280 nm,
; W = 5 um" when the run has a length at more than one width; the device
; first when NMOS and PMOS share one graph.
procedure(gmIdBdLegend(result deviceKey withDevice repeatedL)
  let((text)
    text = if(repeatedL then
             sprintf(nil "L = %s, W = %s" gmIdBdLength(cadr(result['geometry]))
               gmIdBdLength(car(result['geometry])))
           else
             sprintf(nil "L = %s" gmIdBdLength(cadr(result['geometry]))))
    if(withDevice then strcat(if(deviceKey == 'M0 then "NMOS: " else "PMOS: ") text) else text)
  )
)

procedure(gmIdBdRepeatedLengths(targets)
  let((result text seen repeated)
    foreach(result targets
      text = gmIdBdLength(cadr(result['geometry]))
      if(member(text seen) then repeated = t else seen = cons(text seen)))
    repeated
  )
)

; Best effort: plotting never fails because of a title.
procedure(gmIdBdSetTitle(window title @optional subwindow)
  let((outcome)
    when(isCallable('awvDisplaySubwindowTitle)
      outcome = if(fixp(subwindow) then
                  errset(awvDisplaySubwindowTitle(window title ?subwindow subwindow) nil)
                else
                  errset(awvDisplaySubwindowTitle(window title) nil))
      when(outcome car(outcome)))
  )
)

; ---------------------------------------------------------------------------
; Status, runs, lengths and info lines
; ---------------------------------------------------------------------------

procedure(gmIdBdFormReady()
  boundp('gmIdBoardForm) && gmIdBoardForm && gmIdBdState['formRevision] == gmIdToolboxRevision()
)

; y of the dashboard's status area.
procedure(gmIdBdStatusTop() 454)

; kind: 'normal (information), 'attention (red "!") or 'success (green "OK").
; ciwText: what the CIW gets instead of the message (when the message
; repeats an *Error* the CIW already shows).
procedure(gmIdBdStatus(message @optional (kind 'normal) ciwText)
  gmIdBdState['message] = message
  gmIdBdState['messageKind] = kind
  gmIdBdShowStatus()
  printf("gmId dashboard: %s\n" if(stringp(ciwText) then ciwText else message))
  t
)

procedure(gmIdBdShowStatus()
  when(gmIdBdFormReady()
    gmIdStatusSet(gmIdBoardForm 'statusField gmIdBdState['statusHtml]
      gmIdBdState['message] gmIdBdState['messageKind] nil)
    when(gmIdBdState['statusHtml] &&
         (!isCallable('hiIsFormDisplayed) || hiIsFormDisplayed(gmIdBoardForm))
      gmIdStatusFit(gmIdBoardForm gmIdBdState gmIdBdStatusTop() gmIdBdState['message] nil)))
  t
)

procedure(gmIdBdNoRuns() "<no runs yet>")

; Results folder: the Characterization window's field, else the default.
procedure(gmIdBdRoot()
  let((text)
    text = when(boundp('gmIdMainForm) && gmIdMainForm
             car(errset(gmIdMainForm->resultsFolder->value nil)))
    if(stringp(text) && text != "" then text else gmIdSpDefaultRoot())
  )
)

; "run_03/W5u_L280n" (a result key) or "run_03" -> "run_03".
procedure(gmIdBdTagOf(selection)
  when(stringp(selection) && selection != ""
    car(parseString(selection "/")))
)

procedure(gmIdBdRunChoices()
  let((runs)
    runs = car(errset(gmIdSpRunList(gmIdBdRoot()) t))
    if(runs then runs else list(gmIdBdNoRuns()))
  )
)

procedure(gmIdBdLastRunTag()
  cond(
    (gmIdSpState['lastRun] gmIdSpState['lastRun]['tag])
    (gmIdSpState['lastResult] gmIdSpState['lastResult]['runTag])
    (t nil))
)

; The Lengths list of a run: 'labels in list order (shortest L first) and
; 'keys label -> result key. A length simulated at several widths is
; labelled with its width too.
procedure(gmIdBdItems(tag results)
  let((items keys labels result label repeated)
    repeated = gmIdBdRepeatedLengths(results)
    keys = makeTable('gmIdBdItemKeys nil)
    foreach(result results
      label = gmIdBdLegend(result 'M0 nil repeated)
      when(keys[label] label = sprintf(nil "%s [%s]" label result['resultKey]))
      keys[label] = result['resultKey]
      labels = cons(label labels))
    items = makeTable('gmIdBdItems nil)
    items['tag] = tag
    items['labels] = reverse(labels)
    items['keys] = keys
    items['repeated] = repeated
    items
  )
)

; The default selection: up to six evenly spaced lengths,
; round(linspace(1, N, min(6, N))).
procedure(gmIdBdDefaultLabels(labels)
  let((count picks k index chosen)
    count = length(labels)
    picks = min(6 count)
    cond(
      ((count == 0) nil)
      ((picks == 1) list(car(labels)))
      (t
        for(k 0 picks - 1
          index = round(1.0 + k * (count - 1.0) / (picks - 1.0))
          chosen = cons(nth(index - 1 labels) chosen))
        reverse(chosen)))
  )
)

procedure(gmIdBdSetLengths(labels chosen)
  when(gmIdBdFormReady()
    gmIdBoardForm->lengthList->choices = labels
    gmIdBoardForm->lengthList->value = chosen)
  t
)

procedure(gmIdBdClearInfo()
  when(gmIdBdFormReady()
    gmIdBoardForm->runInfo->value = ""
    gmIdBoardForm->sweepInfo->value = "")
  t
)

; "; |Vgs| > VDD from 1.2 mA (NMOS), 0.4 mA (PMOS)" or "".
; Also "; Id < Idc from 4.06 mA (NMOS, up to 3.1%)" where the
; channel current falls below the forced current (gate/bulk current).
; Also "; valid up to 4.9 mA (PMOS: gm not positive)".
procedure(gmIdBdVddNote(result)
  strcat(
    if(gmIdSpVddNote(result) then strcat("; |Vgs| > VDD from " gmIdSpVddNote(result)) else "")
    if(getd('gmIdSpLostNote) && gmIdSpLostNote(result) then
      strcat("; Id < Idc from " gmIdSpLostNote(result))
    else "")
    if(getd('gmIdSpInvalidNote) && gmIdSpInvalidNote(result) then
      strcat("; valid up to " gmIdSpInvalidNote(result))
    else ""))
)

procedure(gmIdBdInfo(result shown total)
  let((folder)
    folder = if(stringp(result['psfDirectory]) then
               gmIdBdParent(gmIdBdParent(result['psfDirectory]))
             else
               "?")
    ; The devices too, now that runs can use different tsmcN65 MOS cells
    gmIdBoardForm->runInfo->value = sprintf(nil "%d of %d W/L shown | %s / %s | Spectre mode %s | %s | %s"
      shown total
      if(stringp(result['nmosCell]) then result['nmosCell] else "?")
      if(stringp(result['pmosCell]) then result['pmosCell] else "?")
      if(result['spectreMode] then result['spectreMode] else "unknown")
      if(result['origin] == "RELOADED" then "read from disk" else "simulated this session")
      folder)
    ; The process corner of the W/L, when its manifest has one
    gmIdBoardForm->sweepInfo->value = sprintf(nil "VDD %g V, VBS %g V (NMOS), %g V (PMOS), %g C%s, diode-connected (Vds = Vgs) | Idc %s%s"
      result['vdd] result['vbsN] result['vbsP] result['temperature]
      if(stringp(result['corner]) then sprintf(nil ", corner %s" result['corner]) else "")
      gmIdSpSweepText(result) gmIdBdVddNote(result))
    t
  )
)

; Make `tag` the dashboard's run: read it from disk if needed and fill the
; Lengths list with the default selection (up to six evenly spaced).
procedure(gmIdBdSelectRun(tag)
  let((active result results items chosen)
    gmIdBdState['run] = tag
    gmIdBdState['items] = nil
    if(tag == gmIdBdNoRuns() then
      gmIdBdSetLengths(nil nil)
      gmIdBdClearInfo()
      gmIdBdStatus(sprintf(nil "No runs in %s yet. Use Build and run in the Characterization window." gmIdBdRoot())
        'attention)
      nil
    else
      active = gmIdSpState['active] && gmIdSpState['active]['tag] == tag
      ; the active run's finished W/L are in memory already
      unless(active gmIdLoadRun(tag gmIdBdRoot()))
      foreach(result gmIdSpRunResults(tag)
        when(result['simulationVerified] && result['nativeVectorsMaterialized]
          results = cons(result results)))
      results = reverse(results)
      unless(results
        gmIdBdSetLengths(nil nil)
        gmIdBdClearInfo()
        error("gmId dashboard: run %s has no passed W/L %s.\n" tag
          if(active then "yet (it is running)" else "in memory or on disk")))
      items = gmIdBdItems(tag results)
      gmIdBdState['items] = items
      chosen = gmIdBdDefaultLabels(items['labels])
      gmIdBdSetLengths(items['labels] chosen)
      gmIdBdInfo(car(results) length(chosen) length(results))
      t)
  )
)

; Results to draw: the selected lengths of the run, in list order.
procedure(gmIdBdTargets()
  let((items selected label key result targets)
    items = gmIdBdState['items]
    unless(items error("gmId dashboard: choose a run with results first.\n"))
    selected = gmIdBoardForm->lengthList->value
    foreach(label items['labels]
      when(member(label selected)
        key = items['keys][label]
        result = gmIdSpState['results][key]
        unless(result && result['simulationVerified]
          error("gmId dashboard: %s of run %s is no longer in memory; press Refresh runs.\n"
            label items['tag]))
        targets = cons(result targets)))
    unless(targets
      error("gmId dashboard: select at least one length (or press Select all lengths).\n"))
    reverse(targets)
  )
)

; ---------------------------------------------------------------------------
; Traces and panels (all checks run before any graph is touched)
; ---------------------------------------------------------------------------

; First `count` samples of a display waveform, as a new waveform.
procedure(gmIdBdHead(wave count)
  let((xVec yVec newX newY i head)
    xVec = drGetWaveformXVec(wave)
    yVec = drGetWaveformYVec(wave)
    newX = drCreateVec('double count)
    newY = drCreateVec('double count)
    for(i 0 count - 1
      drSetElem(newX i drGetElem(xVec i))
      drSetElem(newY i drGetElem(yVec i)))
    newX->name = xVec->name
    newX->units = xVec->units
    newY->name = yVec->name
    newY->units = yVec->units
    head = drCreateWaveform(newX newY)
    unless(head && drVectorLength(drGetWaveformXVec(head)) == count
      error("gmId dashboard: could not shorten a curve.\n"))
    putpropq(head "joined" plotStyle)
    head
  )
)

procedure(gmIdBdTraceList(targets deviceKeys xSpec ySpec)
  let((result deviceKey trace traces)
    foreach(result targets
      foreach(deviceKey deviceKeys
        trace = gmIdXyPair(result deviceKey xSpec ySpec)
        traces = cons(list(result deviceKey trace) traces)))
    reverse(traces)
  )
)

; Overlays send gmIdXyPair's per-trace lines to /dev/null (CIW stays short).
procedure(gmIdBdTraces(targets deviceKeys xSpec ySpec)
  let((port traces)
    unwindProtect(
      progn(
        when(length(targets) > 1 port = outfile("/dev/null"))
        if(port then
          let((poport)
            poport = port
            traces = gmIdBdTraceList(targets deviceKeys xSpec ySpec))
        else
          traces = gmIdBdTraceList(targets deviceKeys xSpec ySpec))
        traces)
      when(port close(port)))
  )
)

; gmIdXyPair() gives every trace fresh display vectors; set the units the
; axes show (gm/gds is cached unitless and shown as V/V).
procedure(gmIdBdDisplayUnits(wave xSpec ySpec)
  let((xVec yVec)
    xVec = drGetWaveformXVec(wave)
    yVec = drGetWaveformYVec(wave)
    unless(xVec->units == gmIdXyUnits(xSpec) xVec->units = gmIdXyUnits(xSpec))
    unless(yVec->units == gmIdXyUnits(ySpec) yVec->units = gmIdXyUnits(ySpec))
    wave
  )
)

; One table per panel: 'label 'waves 'legends 'strips 'title 'shortened.
; limit = t: each curve stops before its first sample with |Vgs| > VDD.
; Every curve stops before the end of its device's valid data
; (device['invalidFrom]), ticked or not ('cut).
procedure(gmIdBdBuildPanels(targets panels xSpec ySpec context repeated @optional limit)
  let((panel deviceKeys traces item trace built waves legends strips
       withDevice drawn wave from shortened dropped owner device cut invalid)
    when(limit context = strcat(context ", |Vgs| up to VDD"))
    foreach(panel panels
      deviceKeys = car(panel)
      withDevice = length(deviceKeys) > 1
      traces = gmIdBdTraces(targets deviceKeys xSpec ySpec)
      waves = nil
      legends = nil
      strips = nil
      shortened = 0
      dropped = 0
      cut = 0
      foreach(item traces
        trace = caddr(item)
        wave = gmIdBdDisplayUnits(trace['waveform] xSpec ySpec)
        from = nil
        owner = car(item)
        device = owner[cadr(item)]
        when(limit
          from = device['aboveVddFrom])
        invalid = device['invalidFrom]
        when(fixp(invalid) && (!fixp(from) || invalid < from)
          from = invalid
          cut = cut + 1)
        cond(
          ((fixp(from) && from < 2) dropped = dropped + 1 wave = nil)
          (fixp(from) shortened = shortened + 1 wave = gmIdBdHead(wave from)))
        when(wave
          waves = cons(wave waves)
          legends = cons(gmIdBdLegend(car(item) cadr(item) withDevice repeated) legends)
          strips = cons(1 strips)))
      unless(waves
        error("gmId dashboard: every %s curve starts above VDD (or outside the model's valid range); untick Stop curves at |Vgs| = VDD.\n" cadr(panel)))
      built = makeTable('gmIdBdPanel nil)
      built['cut] = cut
      built['shortened] = shortened
      built['dropped] = dropped
      built['label] = cadr(panel)
      built['waves] = reverse(waves)
      built['legends] = reverse(legends)
      built['strips] = reverse(strips)
      built['title] = gmIdBdTitle(cadr(panel) xSpec ySpec context)
      drawn = cons(built drawn))
    reverse(drawn)
  )
)

; ---------------------------------------------------------------------------
; Graph windows and subwindows
; ---------------------------------------------------------------------------

procedure(gmIdBdWindowLive(window)
  window && member(window gmIdBdState['ownedWindows]) &&
    member(window awvGetWindowList()) && member(window hiGetWindowList())
)

; Set the layout default for new graph windows. .cdsenv declares it as a
; string; the cyclic form is tried too in case a release registers it so.
procedure(gmIdBdSetLayout(value)
  car(errset(envSetVal("viva.graphFrame" "graphLayoutType" 'string value) nil)) ||
  car(errset(envSetVal("viva.graphFrame" "graphLayoutType" 'cyclic value) nil))
)

; Make new windows lay their subwindows out side by side. Returns the layout
; now in effect for new windows ("Horizontal" when set), nil if unknown.
procedure(gmIdBdLayoutBegin()
  let((current)
    when(isCallable('envGetVal) && isCallable('envSetVal)
      current = car(errset(envGetVal("viva.graphFrame" "graphLayoutType") nil))
      when(stringp(current) && current != "Horizontal" && gmIdBdSetLayout("Horizontal")
        unless(gmIdBdState['layoutRestore] gmIdBdState['layoutRestore] = current)
        current = "Horizontal"))
    when(stringp(current) current)
  )
)

; Put ViVA's own layout default back a few seconds after the last plot.
procedure(gmIdBdLayoutEnd()
  let((serial)
    when(stringp(gmIdBdState['layoutRestore]) && isCallable('hiRegTimer)
      serial = if(fixp(gmIdBdState['layoutSerial]) then gmIdBdState['layoutSerial] + 1 else 1)
      gmIdBdState['layoutSerial] = serial
      hiRegTimer(sprintf(nil "gmIdBdLayoutRestore(%d)" serial) 30))
    t
  )
)

procedure(gmIdBdLayoutRestore(serial)
  when(serial == gmIdBdState['layoutSerial] && stringp(gmIdBdState['layoutRestore])
    gmIdBdSetLayout(gmIdBdState['layoutRestore])
    gmIdBdState['layoutRestore] = nil)
  t
)

; Subwindow numbers of a window, ascending. Without awvGetSubwindowList the
; count this module has made is used.
procedure(gmIdBdSubwindows(window)
  let((listed item numbers count index)
    when(isCallable('awvGetSubwindowList)
      listed = car(errset(awvGetSubwindowList(window) nil))
      unless(listp(listed) listed = nil))
    foreach(item listed when(fixp(item) numbers = cons(item numbers)))
    cond(
      (numbers sort(numbers 'gmIdBdLess))
      (t
        count = if(listed then length(listed) else gmIdBdState['subwindowCounts][window])
        unless(fixp(count) && count >= 1 count = 1)
        for(index 1 count numbers = cons(index numbers))
        reverse(numbers)))
  )
)

; Give the window exactly `count` subwindows. Returns their numbers, or nil.
procedure(gmIdBdFitSubwindows(window count)
  let((numbers before ok)
    numbers = gmIdBdSubwindows(window)
    ok = t
    while(ok && length(numbers) < count
      before = length(numbers)
      ok = nil
      when(isCallable('awvAddSubwindow) && isCallable('awvSetCurrentSubwindow)
        gmIdBdLayoutBegin()
        when(fixp(car(errset(awvAddSubwindow(window) nil)))
          gmIdBdState['subwindowCounts][window] = before + 1
          numbers = gmIdBdSubwindows(window)
          ok = length(numbers) > before)))
    while(ok && length(numbers) > count
      before = length(numbers)
      ok = nil
      when(isCallable('awvSetCurrentSubwindow) && isCallable('awvDeleteSubwindow) &&
           car(errset(awvSetCurrentSubwindow(window car(last(numbers))) nil)) &&
           car(errset(awvDeleteSubwindow(window) nil))
        gmIdBdState['subwindowCounts][window] = before - 1
        numbers = gmIdBdSubwindows(window)
        ok = length(numbers) < before))
    when(ok && length(numbers) == count numbers)
  )
)

; New graph window; `owned` = the dashboard's own (reused by Plot / refresh).
procedure(gmIdBdCreateWindow(owned)
  let((layout window)
    layout = gmIdBdLayoutBegin()
    window = awvCreatePlotWindow()
    unless(window error("gmId dashboard: could not create a ViVA graph.\n"))
    gmIdBdState['subwindowCounts][window] = 1
    gmIdBdState['lastLayout] = layout
    when(owned
      gmIdBdState['ownedWindows] = cons(window gmIdBdState['ownedWindows])
      gmIdBdState['window] = window
      gmIdBdState['windowRevision] = gmIdToolboxRevision())
    window
  )
)

; Window for `count` panels; returns the subwindow numbers to draw in, or nil
; when two subwindows cannot be made (record['window] is set either way).
; Reuse the dashboard's graph unless Plot in new window was pressed, it was
; closed, or it is a single-panel window that should become two panels (its
; layout is Auto).
procedure(gmIdBdPrepareWindow(newGraph count record)
  let((window reuse numbers)
    window = gmIdBdState['window]
    reuse = !newGraph && gmIdBdWindowLive(window) &&
            (count == 1 || gmIdBdState['windowRevision] == gmIdToolboxRevision())
    when(reuse
      unless(awvClearPlotWindow(window)
        error("gmId dashboard: could not clear its graph %L; press Plot in new window.\n" window))
      numbers = gmIdBdFitSubwindows(window count)
      ; a graph that cannot drop its second subwindow is replaced
      unless(numbers || count > 1 reuse = nil))
    unless(reuse
      window = gmIdBdCreateWindow(t)
      numbers = gmIdBdFitSubwindows(window count))
    record['window] = window
    record['windowReused] = reuse
    record['subwindows] = numbers
    numbers
  )
)

; Draw each panel in its subwindow, left to right, with its own title.
; One panel in a one-subwindow graph is drawn without selecting a
; subwindow; a reused graph may have had two, so it selects.
procedure(gmIdBdDrawPanels(window drawn numbers reused)
  let((panel index number curves select chosen)
    index = 0
    curves = 0
    select = isCallable('awvSetCurrentSubwindow) &&
             (length(drawn) > 1 || length(numbers) > 1 || reused)
    foreach(panel drawn
      number = nth(index numbers)
      chosen = nil
      when(select
        chosen = car(errset(awvSetCurrentSubwindow(window number) nil))
        unless(chosen || length(drawn) == 1
          error("gmId dashboard: could not select subwindow %L of graph %L; choose Device = Both on one graph.\n"
            number window)))
      when(chosen && reused && isCallable('awvClearSubwindowHistory)
        errset(awvClearSubwindowHistory(window ?subwindow number) nil))
      panel['plotApiReturn] = awvPlotWaveform(window panel['waves]
        ?expr panel['legends] ?stripNumber panel['strips])
      panel['subwindow] = number
      panel['titleSet] = gmIdBdSetTitle(window panel['title] if(chosen then number else nil))
      curves = curves + length(panel['waves])
      index = index + 1)
    curves
  )
)

; ---------------------------------------------------------------------------
; Keeping the dashboard in front of its graph
; ---------------------------------------------------------------------------
; Drawing raises the ViVA window. After every plot the dashboard is shown
; again at once and once more half a second later (the graph window may
; come up after the plot call returns), so the graph updates behind it.

procedure(gmIdBdFormShown()
  gmIdBdFormReady() &&
    (!isCallable('hiIsFormDisplayed) || car(errset(hiIsFormDisplayed(gmIdBoardForm) nil)))
)

procedure(gmIdBdKeepOnTop()
  let((serial)
    when(gmIdBdFormShown()
      errset(hiDisplayForm(gmIdBoardForm) nil)
      serial = gmIdBdState['serial] + 1
      gmIdBdState['serial] = serial
      gmIdBdState['raiseSerial] = serial
      when(isCallable('hiRegTimer)
        errset(hiRegTimer(sprintf(nil "gmIdBdRaise(%d)" serial) 5) nil)))
    t
  )
)

procedure(gmIdBdRaise(serial)
  when(serial == gmIdBdState['raiseSerial] && gmIdBdFormShown()
    errset(hiDisplayForm(gmIdBoardForm) nil))
  t
)

; ---------------------------------------------------------------------------
; Plotting
; ---------------------------------------------------------------------------

procedure(gmIdBdRun(newGraph record)
  let((tag items targets result xKey yKey deviceChoice panels xSpec ySpec drawn
       numbers curves window first note extras limit panel shortened context cut)
    unless(isCallable('awvCreatePlotWindow) && isCallable('awvPlotWaveform) &&
           isCallable('awvClearPlotWindow) && isCallable('awvGetWindowList) &&
           isCallable('hiGetWindowList)
      error("gmId dashboard: required ViVA/HI window functions are unavailable.\n"))
    tag = gmIdBoardForm->runChoice->value
    when(tag == gmIdBdNoRuns()
      error("gmId dashboard: there is no run to plot yet; use Build and run in the Characterization window.\n"))
    unless(gmIdBdState['items] && gmIdBdState['items]['tag] == tag
      gmIdBdSelectRun(tag))
    items = gmIdBdState['items]
    xKey = gmIdBdMetricKey(gmIdBoardForm->xMetric->value)
    yKey = gmIdBdMetricKey(gmIdBoardForm->yMetric->value)
    deviceChoice = gmIdBoardForm->deviceChoice->value
    panels = gmIdBdPanels(deviceChoice)
    limit = gmIdBdLimit()
    xSpec = gmIdXySpec(xKey)
    ySpec = gmIdXySpec(yKey)
    targets = gmIdBdTargets()
    foreach(result targets gmIdSpEnsureExtras(result))
    unless(length(targets) > 1
      extras = gmIdSpExtrasIn(list(xSpec ySpec))
      unless(gmIdSwCacheCheck(car(targets)) && (!extras || gmIdSpExtrasCheck(car(targets) extras))
        error("gmId dashboard: cached result failed its integrity check.\n")))
    gmIdBdInfo(car(targets) length(targets) length(items['labels]))
    context = gmIdBdContext(tag targets items['repeated])
    record['run] = tag
    record['xKey] = xKey
    record['yKey] = yKey
    record['deviceChoice] = deviceChoice
    record['resultKeys] = nil
    foreach(result targets record['resultKeys] = cons(result['resultKey] record['resultKeys]))
    record['resultKeys] = reverse(record['resultKeys])
    record['targetCount] = length(targets)
    drawn = gmIdBdBuildPanels(targets panels xSpec ySpec context items['repeated] limit)
    record['status] = "TRACES_READY"
    numbers = gmIdBdPrepareWindow(newGraph length(drawn) record)
    window = record['window]
    unless(numbers
      ; ViVA could not make two subwindows: both devices in one graph instead
      record['sideBySideFailed] = t
      drawn = gmIdBdBuildPanels(targets gmIdBdPanels("Both on one graph") xSpec ySpec context
        items['repeated] limit)
      numbers = list(car(gmIdBdSubwindows(window))))
    curves = gmIdBdDrawPanels(window drawn numbers record['windowReused])
    shortened = 0
    cut = 0
    foreach(panel drawn
      shortened = shortened + panel['shortened] + panel['dropped]
      when(fixp(panel['cut]) cut = cut + panel['cut]))
    record['shortened] = shortened
    record['cut] = cut
    record['panels] = drawn
    first = car(drawn)
    record['title] = first['title]
    record['status] = "PLOT_SUBMITTED"
    gmIdBdState['lastPlot] = record
    gmIdBdState['armed] = t
    note = cond(
      (record['sideBySideFailed]
        " ViVA could not make two subwindows, so both devices share one graph.")
      ((length(panels) > 1 && !record['windowReused] && gmIdBdState['lastLayout] != "Horizontal")
        " If PMOS and NMOS appear one below the other: Graph > Layout > Horizontal.")
      ((limit && shortened > cut)
        sprintf(nil " %d curve(s) stop where |Vgs| reaches VDD%s." shortened - cut
          if(cut > 0 then sprintf(nil ", %d where the model leaves its valid range" cut) else "")))
      ; Curves cut at the end of the valid data, ticked or not
      ((cut > 0)
        sprintf(nil " %d curve(s) stop where the model leaves its valid range (beyond |Vgs| = VDD; see the CIW)." cut))
      (t ""))
    gmIdBdStatus(sprintf(nil "%s vs %s: %s, %s, %d curve(s).%s"
      car(ySpec) car(xSpec) context deviceChoice curves note))
    window
  )
)

; A failure's reason for the status area (gmIdErrorText(), read right
; after the errset that caught it), or where to read it.
procedure(gmIdBdReason(problem)
  cond(
    (!stringp(problem) "see the CIW error just above.")
    (pcreMatchp("[.!?]$" problem) problem)
    (t strcat(problem ".")))
)

procedure(gmIdBdPlot(@optional (newGraph nil))
  let((record outcome problem)
    cond(
      (gmIdBdState['busy] nil)
      (!gmIdBdFormReady()
        printf("gmId dashboard: open it with gmIdShowDashboard() first.\n")
        nil)
      (t
        gmIdBdState['busy] = t
        record = makeTable('gmIdBdPlotAttempt nil)
        record['status] = "PREPARING"
        gmIdBdState['lastAttempt] = record
        outcome = errset(gmIdBdRun(newGraph record) t)
        problem = unless(outcome gmIdErrorText())
        gmIdBdLayoutEnd()
        gmIdBdState['busy] = nil
        if(outcome then
          gmIdBdKeepOnTop()
          car(outcome)
        else
          record['failedAt] = record['status]
          record['status] = "PLOT_FAILED"
          gmIdBdState['armed] = nil
          gmIdBdStatus(sprintf(nil "Plot failed: %s Change the selection, or press Plot or Plot in new window to retry."
            gmIdBdReason(problem)) 'attention
            when(problem "Plot failed (the *Error* above)."))
          nil)))
  )
)

; Quick plot of one result in a new window (gmIdPlotResult); not the
; dashboard's own graph, so the dashboard never draws over it.
procedure(gmIdBdQuickPlot(result xKey yKey deviceChoice)
  let((xSpec ySpec panels drawn record window outcome extras context)
    unless(isCallable('awvCreatePlotWindow) && isCallable('awvPlotWaveform)
      error("gmId plot: ViVA plotting functions are unavailable.\n"))
    xSpec = gmIdXySpec(xKey)
    ySpec = gmIdXySpec(yKey)
    gmIdSpEnsureExtras(result)
    extras = gmIdSpExtrasIn(list(xSpec ySpec))
    unless(gmIdSwCacheCheck(result) && (!extras || gmIdSpExtrasCheck(result extras))
      error("gmId plot: cached result failed its integrity check.\n"))
    panels = gmIdBdPanels(deviceChoice)
    context = gmIdBdContext(result['runTag] list(result) nil)
    drawn = gmIdBdBuildPanels(list(result) panels xSpec ySpec context nil)
    record = makeTable('gmIdBdQuickPlot nil)
    outcome = errset(
      progn(
        window = gmIdBdCreateWindow(nil)
        record['window] = window
        record['subwindows] = gmIdBdFitSubwindows(window length(drawn))
        unless(record['subwindows]
          drawn = gmIdBdBuildPanels(list(result) gmIdBdPanels("Both on one graph")
            xSpec ySpec context nil)
          record['subwindows] = list(car(gmIdBdSubwindows(window))))
        gmIdBdDrawPanels(window drawn record['subwindows] nil))
      t)
    gmIdBdLayoutEnd()
    unless(outcome error("gmId plot: drawing failed; see the message above.\n"))
    window
  )
)

; ---------------------------------------------------------------------------
; Selection changes
; ---------------------------------------------------------------------------

; Device, X, Y and the |Vgs| = VDD box: redraw at once.
procedure(gmIdBdChanged()
  when(gmIdBdFormReady() && !gmIdBdState['busy]
    gmIdBdRemember()
    if(gmIdBdState['armed] then
      gmIdBdPlot()
    else
      gmIdBdStatus("Selection stored. Press Plot.")))
  t
)

; Lengths: redraw 0.6 s after the last click, so picking several lengths
; one after another draws once.
procedure(gmIdBdLengthsChanged()
  let((serial)
    when(gmIdBdFormReady() && !gmIdBdState['busy]
      serial = gmIdBdState['serial] + 1
      gmIdBdState['serial] = serial
      gmIdBdState['lengthSerial] = serial
      unless(isCallable('hiRegTimer) &&
             car(errset(hiRegTimer(sprintf(nil "gmIdBdLengthsSettled(%d)" serial) 6) nil))
        gmIdBdChanged()))
    t
  )
)

procedure(gmIdBdLengthsSettled(serial)
  when(serial == gmIdBdState['lengthSerial]
    gmIdBdChanged())
  t
)

procedure(gmIdBdRunChanged()
  let((outcome problem)
    when(gmIdBdFormReady() && !gmIdBdState['busy]
      gmIdBdState['busy] = t
      outcome = errset(gmIdBdSelectRun(gmIdBoardForm->runChoice->value) t)
      problem = unless(outcome gmIdErrorText())
      gmIdBdState['busy] = nil
      gmIdBdRemember()
      cond(
        (!outcome
          gmIdBdStatus(strcat("Could not show this run: " gmIdBdReason(problem)) 'attention
            when(problem "Could not show this run (the *Error* above).")))
        (car(outcome) gmIdBdPlot())))
    t
  )
)

; Select all lengths (the default selection comes back when the run is
; chosen again).
procedure(gmIdBdAllLengths()
  let((items)
    items = gmIdBdState['items]
    when(gmIdBdFormReady() && !gmIdBdState['busy] && items
      gmIdBdState['busy] = t
      ; busy is cleared even after an error, so the dashboard stays usable
      unwindProtect(gmIdBdSetLengths(items['labels] items['labels])
        gmIdBdState['busy] = nil)
      gmIdBdPlot())
    t
  )
)

; ---------------------------------------------------------------------------
; Export CSV, Delete run
; ---------------------------------------------------------------------------

procedure(gmIdBdSelectedRun()
  let((tag)
    tag = when(gmIdBdFormReady() gmIdBoardForm->runChoice->value)
    when(stringp(tag) && tag != gmIdBdNoRuns() tag)
  )
)

; nmos_LUT.csv / pmos_LUT.csv of the selected run (all its W/L).
procedure(gmIdBdExportCsv()
  let((outcome tag folder problem)
    tag = gmIdBdSelectedRun()
    cond(
      (gmIdBdState['busy] nil)
      (!tag gmIdBdStatus("There is no run to export." 'attention) nil)
      (t
        gmIdBdState['busy] = t
        outcome = errset(gmIdExportCsv(tag) t)
        problem = unless(outcome gmIdErrorText())
        gmIdBdState['busy] = nil
        if(outcome then
          folder = car(outcome)
          gmIdBdStatus(sprintf(nil "Run %s exported: %s/nmos_LUT.csv and pmos_LUT.csv." tag folder)
            'success)
        else
          gmIdBdStatus(strcat("CSV export failed: " gmIdBdReason(problem)) 'attention
            when(problem "CSV export failed (the *Error* above).")))
        folder))
  )
)

; Delete run...: asks first (Yes/No), then gmIdDeleteRun() removes the
; run's folder (W/L folders, PSF, CSV exports, logs), its bench cell(s) and
; its results in memory.
procedure(gmIdBdDeleteRun()
  let((tag text)
    tag = gmIdBdSelectedRun()
    cond(
      (gmIdBdState['busy] nil)
      (!tag gmIdBdStatus("There is no run to delete." 'attention))
      (gmIdSpState['active] && gmIdSpState['active]['tag] == tag
        gmIdBdStatus(sprintf(nil "Run %s is running; stop it in the Characterization window first." tag) 'attention))
      (!isCallable('hiDisplayAppDBox)
        gmIdBdStatus(sprintf(nil "No confirmation dialog available; type gmIdDeleteRun(\"%s\") in the CIW to delete the run." tag)
          'attention))
      (t
        text = sprintf(nil "Delete run %s?\n\nThis deletes its results folder %s/%s (every W/L folder, PSF data, CSV exports and logs), its bench cell(s) in the bench library, and its results in memory.\n\nThis cannot be undone."
          tag gmIdBdRoot() tag)
        hiDisplayAppDBox(?name 'gmIdBdDeleteBox ?dboxBanner "gm/Id Toolbox - Delete run"
          ?dboxText text ?dialogType hicWarningDialog ?dialogStyle 'modal
          ?buttonLayout 'YesNo ?callback sprintf(nil "gmIdBdDeleteConfirmed(%L)" tag))))
    t
  )
)

procedure(gmIdBdDeleteConfirmed(tag)
  let((outcome window problem)
    unless(gmIdBdState['busy]
      gmIdBdState['busy] = t
      outcome = errset(gmIdDeleteRun(tag gmIdBdRoot()) t)
      problem = unless(outcome gmIdErrorText())
      gmIdBdState['busy] = nil
      if(outcome then
        ; the dashboard's graph no longer shows a run that exists
        window = gmIdBdState['window]
        when(gmIdBdState['lastPlot] && gmIdBdState['lastPlot]['run] == tag && gmIdBdWindowLive(window)
          errset(awvClearPlotWindow(window) nil))
        gmIdBdState['run] = nil
        gmIdBdState['items] = nil
        gmIdShowDashboard()
        gmIdBdStatus(sprintf(nil "Run %s deleted: results folder, bench cell(s) and results in memory." tag)
          'success)
      else
        gmIdBdStatus(sprintf(nil "Run %s was not deleted (or not completely): %s" tag
          gmIdBdReason(problem)) 'attention
          when(problem sprintf(nil "Run %s was not deleted (or not completely; the *Error* above)." tag)))))
    t
  )
)

; ---------------------------------------------------------------------------
; Choices kept between sessions
; ---------------------------------------------------------------------------

; Device, X, Y and the |Vgs| box of a dashboard about to be replaced, as
; text ("t"/"nil" for the box), for the new one.
procedure(gmIdBdCarryOver(oldForm)
  let((carried name field)
    carried = makeTable('gmIdBdCarry nil)
    foreach(name list('deviceChoice 'xMetric 'yMetric 'vddStop)
      field = car(errset(get(oldForm name) nil))
      when(field
        carried[name] = cond(
          ((name == 'vddStop) if(field->value == t then "t" else "nil"))
          (stringp(field->value) field->value)
          (t nil))))
    carried
  )
)

; Starting value of a dashboard choice: from the dashboard of an earlier
; version replaced in this session, else from the last session (settings
; file), else `default`. Only values found in `choices` are taken.
procedure(gmIdBdStartChoice(name choices default)
  let((carried saved)
    carried = when(gmIdBdState['carried] gmIdBdState['carried][name])
    saved = when(isCallable('gmIdSettingsGet) gmIdSettingsGet(strcat("board." name)))
    cond(
      (stringp(carried) && member(carried choices) carried)
      (stringp(saved) && member(saved choices) saved)
      (t default))
  )
)

; Keep the dashboard's choices for the next session (settings.txt).
procedure(gmIdBdRemember()
  let((run)
    when(gmIdBdFormReady() && isCallable('gmIdSettingsPut)
      run = gmIdBdSelectedRun()
      when(run gmIdSettingsPut("board.runChoice" run))
      gmIdSettingsPut("board.deviceChoice" gmIdBoardForm->deviceChoice->value)
      gmIdSettingsPut("board.xMetric" gmIdBoardForm->xMetric->value)
      gmIdSettingsPut("board.yMetric" gmIdBoardForm->yMetric->value)
      gmIdSettingsPut("board.vddStop" if(gmIdBoardForm->vddStop->value then "t" else "nil"))
      gmIdSettingsSave())
  )
)

; ---------------------------------------------------------------------------
; Form
; ---------------------------------------------------------------------------

; Each version makes its own form; a window left open by an older version
; in this session is closed and replaced.
procedure(gmIdBdFormName()
  stringToSymbol(sprintf(nil "gmIdBoardForm_%s" buildString(parseString(gmIdToolboxRevision() ".") "_")))
)

procedure(gmIdBdRetireOldForm()
  when(boundp('gmIdBoardForm) && gmIdBoardForm && gmIdBdState['formRevision] != gmIdToolboxRevision()
    gmIdBdState['carried] = gmIdBdCarryOver(gmIdBoardForm)
    errset(
      when(!isCallable('hiIsFormDisplayed) || hiIsFormDisplayed(gmIdBoardForm)
        hiFormCancel(gmIdBoardForm))
      nil)
    printf("gmId dashboard: the plot dashboard of an earlier version was replaced by the gm/Id Toolbox %s one (its choices were kept).\n"
      gmIdToolboxRevision())
    gmIdBoardForm = nil)
  t
)

procedure(gmIdBdCreateForm(runs run)
  let((row choices runChoice deviceChoice xMetric yMetric lengthList allButton
       vddStop vddFlag runInfo sweepInfo plotButton newButton exportButton deleteButton
       refreshButton status fields frame)
    foreach(row gmIdBdMetrics() choices = cons(car(row) choices))
    choices = reverse(choices)
    runChoice = hiCreateCyclicField(?name 'runChoice ?prompt "Run"
      ?choices runs ?value run ?callback "gmIdBdRunChanged()")
    deviceChoice = hiCreateCyclicField(?name 'deviceChoice ?prompt "Device"
      ?choices gmIdBdDeviceChoices()
      ?value gmIdBdStartChoice('deviceChoice gmIdBdDeviceChoices() car(gmIdBdDeviceChoices()))
      ?callback "gmIdBdChanged()")
    xMetric = hiCreateCyclicField(?name 'xMetric ?prompt "X axis"
      ?choices choices ?value gmIdBdStartChoice('xMetric choices gmIdBdMetricChoice("gmOverId"))
      ?callback "gmIdBdChanged()")
    yMetric = hiCreateCyclicField(?name 'yMetric ?prompt "Y axis"
      ?choices choices ?value gmIdBdStartChoice('yMetric choices gmIdBdMetricChoice("gmOverGds"))
      ?callback "gmIdBdChanged()")
    lengthList = hiCreateListBoxField(?name 'lengthList ?prompt "Lengths"
      ?choices nil ?value nil ?multipleSelect t ?numRows 8
      ?changeCB "gmIdBdLengthsChanged()")
    allButton = hiCreateButton(?name 'allButton ?buttonText "Select all lengths"
      ?callback "gmIdBdAllLengths()")
    vddFlag = gmIdBdStartChoice('vddStop list("t" "nil") "nil") == "t"
    vddStop = hiCreateBooleanButton(?name 'vddStop ?buttonText "Stop curves at |Vgs| = VDD"
      ?value vddFlag ?callback "gmIdBdChanged()")
    runInfo = hiCreateStringField(?name 'runInfo ?prompt "Summary" ?editable nil ?value "")
    sweepInfo = hiCreateStringField(?name 'sweepInfo ?prompt "Bias and sweep" ?editable nil ?value "")
    plotButton = hiCreateButton(?name 'plotButton ?buttonText "Plot" ?callback "gmIdBdPlot()")
    newButton = hiCreateButton(?name 'newButton ?buttonText "Plot in new window" ?callback "gmIdBdPlot(t)")
    exportButton = hiCreateButton(?name 'exportButton ?buttonText "Export CSV"
      ?callback "gmIdBdExportCsv()")
    deleteButton = hiCreateButton(?name 'deleteButton ?buttonText "Delete run..."
      ?callback "gmIdBdDeleteRun()")
    refreshButton = hiCreateButton(?name 'refreshButton ?buttonText "Refresh runs"
      ?callback "gmIdShowDashboard()")
    status = gmIdStatusCreate('statusField "Ready.")
    gmIdBdState['statusHtml] = cadr(status)
    gmIdBdState['statusHeight] = gmIdStatusHeight(3)
    ; Frames: What to plot (y 8), Curves (108), Run details (312); buttons
    ; at y 412, status area at gmIdBdStatusTop() = 454.
    foreach(frame list(gmIdUiFrame('plotFrame "What to plot" 8 92)
                       gmIdUiFrame('lengthsFrame "Curves" 108 196)
                       gmIdUiFrame('detailsFrame "Run details" 312 92))
      when(frame fields = cons(frame fields)))
    fields = append(reverse(fields) list(
      list(runChoice     22:30  428:28 125)
      list(deviceChoice 465:30  428:28 125)
      list(xMetric       22:64  428:28 125)
      list(yMetric      465:64  428:28 125)
      list(lengthList    22:130 428:166 125)
      list(allButton    465:130 200:30)
      list(vddStop      465:168 428:28)
      list(runInfo       22:334 871:28 125)
      list(sweepInfo     22:368 871:28 125)
      list(plotButton    10:412 171:32)
      list(newButton    191:412 171:32)
      list(exportButton 372:412 171:32)
      list(deleteButton 553:412 171:32)
      list(refreshButton 734:412 171:32)
      list(car(status)   list(10 gmIdBdStatusTop()) list(895 gmIdBdState['statusHeight]))))
    gmIdBoardForm = hiCreateAppForm(?name gmIdBdFormName()
      ?formTitle "gm/Id Toolbox - Plot dashboard"
      ?fields fields ?buttonLayout 'Close ?dontBlock t
      ?initialSize list(gmIdUiWidth() gmIdBdStatusTop() + gmIdBdState['statusHeight] + gmIdUiBottom())
      ?minSize list(gmIdUiWidth() gmIdBdStatusTop() + gmIdBdState['statusHeight] + gmIdUiBottom()))
    gmIdBdState['formRevision] = gmIdToolboxRevision()
    gmIdBdState['carried] = nil
    ; the window's own Help button (bottom right) opens the user guide
    gmIdHelpAttach(gmIdBoardForm 'gmIdHelpBoardAction)
    gmIdBoardForm
  )
)

; Fill the form (made if needed) and choose the run: `tag` if given, else
; the run shown last, else the run simulated last, else the run shown last
; in an earlier session, else the last by name.
; Called with busy = t, so the field updates cannot trigger a plot.
procedure(gmIdBdOpen(tag)
  let((runs run recent saved)
    gmIdBdRetireOldForm()
    ; leftovers of deleted runs that this session could not remove yet
    errset(gmIdSpEmptyTrash(gmIdBdRoot()) nil)
    runs = gmIdBdRunChoices()
    recent = gmIdBdLastRunTag()
    ; the run shown last in an earlier session
    saved = when(isCallable('gmIdSettingsGet) gmIdSettingsGet("board.runChoice"))
    run = cond(
      (tag && member(tag runs) tag)
      (gmIdBdState['run] && member(gmIdBdState['run] runs) gmIdBdState['run])
      (recent && member(recent runs) recent)
      (saved && member(saved runs) saved)
      (t car(last(runs))))
    when(tag && !member(tag runs)
      printf("gmId dashboard: run %s was not found in %s; showing %s.\n" tag gmIdBdRoot() run))
    if(gmIdBdFormReady() then
      gmIdBoardForm->runChoice->choices = runs
      gmIdBoardForm->runChoice->value = run
    else
      gmIdBdCreateForm(runs run))
    gmIdBdSelectRun(run)
  )
)

; Open (or refresh) the dashboard. selection: a run name or a result key
; ("run_03/W5u_L280n"); default: see gmIdBdOpen().
procedure(gmIdShowDashboard(@optional selection)
  let((outcome problem)
    if(gmIdBdState['busy] then
      nil
    else
      gmIdBdState['busy] = t
      outcome = errset(gmIdBdOpen(gmIdBdTagOf(selection)) t)
      problem = unless(outcome gmIdErrorText())
      gmIdBdState['busy] = nil
      when(gmIdBdFormReady()
        hiDisplayForm(gmIdBoardForm)
        gmIdBdShowStatus())
      gmIdBdRemember()
      cond(
        (!outcome
          gmIdBdState['armed] = nil
          gmIdBdStatus(strcat("Could not show this run: " gmIdBdReason(problem)) 'attention
            when(problem "Could not show this run (the *Error* above)."))
          nil)
        (car(outcome) gmIdBdPlot())
        (t nil)))
  )
)


; ===========================================================================
; 3. User guide
; ===========================================================================
;
; USER_GUIDE.txt (in the scripts folder) split into topics at its "== "
; lines; the text before the first one is the topic "About this guide".

unless(boundp('gmIdHelpState) gmIdHelpState = makeTable('gmIdHelpState nil))

; The ML text field holds at most 8191 bytes; topics are kept well below.
procedure(gmIdHelpMaxBytes() 8000)

procedure(gmIdHelpFile()
  let((scripts)
    scripts = when(boundp('gmIdLoaderState) && gmIdLoaderState gmIdLoaderState['scripts])
    unless(stringp(scripts)
      error("gmId help: load the gm/Id Toolbox with gmIdToolbox.il first.\n"))
    strcat(scripts "/USER_GUIDE.txt")
  )
)

; Returns a list of list(title text). Text before the first "== " line
; becomes the topic "About this guide".
procedure(gmIdHelpSections(path)
  let((port line title lines sections)
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId help: cannot read %L.\n" path))
        title = "About this guide"
        while(gets(line port)
          if(pcreMatchp("^== " line) then
            when(lines
              sections = cons(list(title gmIdHelpText(reverse(lines))) sections))
            title = car(parseString(substring(line 4) "\r\n"))
            unless(title title = "Untitled topic")
            lines = list(line)
          else
            lines = cons(line lines)))
        when(lines
          sections = cons(list(title gmIdHelpText(reverse(lines))) sections))
        t)
      when(port close(port)))
    reverse(sections)
  )
)

procedure(gmIdHelpText(lines)
  let((text)
    text = buildString(lines "")
    when(strlen(text) > gmIdHelpMaxBytes()
      text = strcat(substring(text 1 gmIdHelpMaxBytes() - 200)
        "\n... (this topic continues: press \"Whole guide in a text window\")\n"))
    text
  )
)

procedure(gmIdHelpTitles()
  let((row titles)
    foreach(row gmIdHelpState['sections] titles = cons(car(row) titles))
    reverse(titles)
  )
)

; Case-insensitive "text contains part" without regular expressions, so any
; characters typed in a topic are taken literally.
procedure(gmIdHelpContains(text part)
  let((n m i found)
    text = lowerCase(text)
    part = lowerCase(part)
    n = strlen(text)
    m = strlen(part)
    for(i 1 n - m + 1
      when(!found && substring(text i m) == part found = t))
    found
  )
)

; Topic lookup: exact title, then a number ("5" -> "5. ..."), then any
; title containing the words (case-insensitive). Defaults to the first topic.
procedure(gmIdHelpMatch(titles topic)
  let((title found)
    when(stringp(topic) && topic != ""
      foreach(title titles
        when(!found && title == topic found = title))
      foreach(title titles
        when(!found && pcreMatchp("^[0-9]+$" topic) &&
             pcreMatchp(strcat("^" topic "[.] ") title)
          found = title))
      foreach(title titles
        when(!found && gmIdHelpContains(title topic)
          found = title)))
    if(found then found else car(titles))
  )
)

procedure(gmIdHelpShowTopic(title)
  let((row text)
    foreach(row gmIdHelpState['sections]
      when(!text && car(row) == title text = cadr(row)))
    unless(text text = sprintf(nil "No topic %L in the guide.\n" title))
    gmIdHelpForm->guideText->value = text
    gmIdHelpState['topic] = title
    t
  )
)

procedure(gmIdHelpSelect(title)
  gmIdHelpState['updating] = t
  unwindProtect(
    gmIdHelpForm->guideTopic->value = title
    gmIdHelpState['updating] = nil)
  gmIdHelpShowTopic(title)
)

procedure(gmIdHelpTopicChanged()
  when(boundp('gmIdHelpForm) && gmIdHelpForm && !gmIdHelpState['updating]
    gmIdHelpShowTopic(gmIdHelpForm->guideTopic->value))
  t
)

; Previous / Next, wrapping around at either end.
procedure(gmIdHelpStep(delta)
  let((titles count position index title)
    when(boundp('gmIdHelpForm) && gmIdHelpForm
      titles = gmIdHelpTitles()
      count = length(titles)
      index = 0
      foreach(title titles
        when(title == gmIdHelpState['topic] position = index)
        index = index + 1)
      unless(position position = 0)
      position = position + delta
      when(position < 0 position = count - 1)
      when(position >= count position = 0)
      gmIdHelpSelect(nth(position titles)))
    t
  )
)

procedure(gmIdHelpViewFile()
  let((path outcome)
    path = gmIdHelpFile()
    outcome = errset(view(path) nil)
    unless(outcome && car(outcome)
      printf("gmId help: open the guide in any text editor: %s\n" path))
    t
  )
)

; Makes a form's own Help button (bottom right) open this guide.
procedure(gmIdHelpAttach(form action)
  let((outcome formSymbol)
    outcome = errset(form->hiFormSym nil)
    formSymbol = when(outcome car(outcome))
    when(formSymbol && symbolp(formSymbol)
      errset(putprop(formSymbol action 'hiHelpAction) nil))
    formSymbol
  )
)

; Help-button actions; HI may pass context arguments, which are not needed.
procedure(gmIdHelpMainAction(@rest unused) gmIdHelp("Characterization window"))
procedure(gmIdHelpBoardAction(@rest unused) gmIdHelp("Plot dashboard"))
procedure(gmIdHelpSelfAction(@rest unused) gmIdHelp("About this guide"))

procedure(gmIdHelpCreateForm(titles)
  let((topicField previousButton nextButton textField wholeButton fileField)
    topicField = hiCreateCyclicField(?name 'guideTopic ?prompt "Topic"
      ?choices titles ?value car(titles) ?callback "gmIdHelpTopicChanged()")
    previousButton = hiCreateButton(?name 'previousButton ?buttonText "< Previous topic"
      ?callback "gmIdHelpStep(-1)")
    nextButton = hiCreateButton(?name 'nextButton ?buttonText "Next topic >"
      ?callback "gmIdHelpStep(1)")
    textField = hiCreateMLTextField(?name 'guideText ?prompt "" ?value "" ?editable nil
      ?hasHorizontalScrollbar t ?hasVerticalScrollbar t)
    wholeButton = hiCreateButton(?name 'wholeButton ?buttonText "Whole guide in a text window"
      ?callback "gmIdHelpViewFile()")
    fileField = hiCreateStringField(?name 'fileField ?prompt "File" ?editable nil
      ?value gmIdHelpFile())
    gmIdHelpForm = hiCreateAppForm(?name 'gmIdHelpForm
      ?formTitle "gm/Id Toolbox - User guide"
      ?fields list(
        list(topicField      10:10  575:28 60)
        list(previousButton 595:10  150:28)
        list(nextButton     755:10  150:28)
        list(textField       10:48  895:540 0)
        list(wholeButton     10:598 260:30)
        list(fileField      280:598 625:28 40))
      ?buttonLayout 'Close ?dontBlock t
      ?initialSize list(gmIdUiWidth() 680) ?minSize list(gmIdUiWidth() 680))
    gmIdHelpAttach(gmIdHelpForm 'gmIdHelpSelfAction)
    gmIdHelpForm
  )
)

procedure(gmIdHelpOpenForm(topic)
  let((titles)
    titles = gmIdHelpTitles()
    if(boundp('gmIdHelpForm) && gmIdHelpForm then
      ; Same form, refreshed topic list (the guide may have been updated).
      gmIdHelpState['updating] = t
      unwindProtect(
        gmIdHelpForm->guideTopic->choices = titles
        gmIdHelpState['updating] = nil)
    else
      gmIdHelpCreateForm(titles))
    gmIdHelpSelect(gmIdHelpMatch(titles topic))
    hiDisplayForm(gmIdHelpForm)
    t
  )
)

procedure(gmIdHelp(@optional topic)
  let((path outcome)
    path = gmIdHelpFile()
    unless(isFile(path)
      error("gmId help: the guide %L is missing; download the complete gm/Id Toolbox again.\n" path))
    gmIdHelpState['sections] = gmIdHelpSections(path)
    unless(gmIdHelpState['sections]
      error("gmId help: the guide %L is empty.\n" path))
    outcome = errset(gmIdHelpOpenForm(topic) t)
    unless(outcome
      printf("gmId help: the help window could not be opened; showing the guide as text.\n")
      gmIdHelpViewFile())
    t
  )
)


; ===========================================================================
; 4. Characterization window
; ===========================================================================

unless(boundp('gmIdMainState) gmIdMainState = makeTable('gmIdMainApp nil))
unless(gmIdMainState['timerSerial] gmIdMainState['timerSerial] = 0)

procedure(gmIdMainStepKinds()
  list("Log (pts/decade)" "Linear (A)")
)

; Device parameters, as shown and as the configuration has it.
procedure(gmIdMainDeviceParamChoices()
  list("Automatic" "Model, W and L only")
)

procedure(gmIdMainDeviceParamsOf(choice)
  if(choice == "Model, W and L only" then "generic" else "auto")
)

; The window's Device parameters ("auto" or "generic"; "auto" without it).
procedure(gmIdMainDeviceParams()
  let((field)
    field = when(gmIdMainFormReady() car(errset(get(gmIdMainForm 'deviceParams) nil)))
    gmIdMainDeviceParamsOf(when(field field->value))
  )
)

; The corners of a device library's model files (gmIdModelCorners,
; typical first), or ("tt").
procedure(gmIdMainCornerChoices(lib)
  let((outcome)
    outcome = when(stringp(lib) && isCallable('gmIdModelCorners)
                errset(gmIdModelCorners(lib) nil))
    if(outcome && car(outcome) then car(outcome) else list("tt"))
  )
)

; The Corner after its list changed: the same corner in any case (ss
; -> SS), a typical one for a typical one (tt -> NN), else the first one.
procedure(gmIdMainCornerFor(choices old)
  let((typical choice found)
    typical = if(isCallable('gmIdMdTypicalWords) then gmIdMdTypicalWords()
                else list("tt" "nn" "typ" "typical" "nom" "nominal" "tm"))
    when(stringp(old)
      foreach(choice choices
        when(!found && lowerCase(choice) == lowerCase(old) found = choice))
      when(!found && member(lowerCase(old) typical)
        foreach(choice choices
          when(!found && member(lowerCase(choice) typical) found = choice))))
    if(found then found else car(choices))
  )
)

; The entries typed in Advanced options, Model files (rows (path
; [section]), gmIdSpUserModels), or nil: blank, or not (yet) readable.
procedure(gmIdMainTypedRows()
  let((field text outcome)
    field = when(gmIdMainFormReady() car(errset(get(gmIdMainForm 'modelFiles) nil)))
    text = when(field field->value)
    when(stringp(text) && pcreMatchp("[^ \t;]" text)
      outcome = errset(gmIdSpUserModels(text) nil)
      when(outcome car(outcome)))
  )
)

; The corners of the typed model files (gmIdMdTypedCorners), or nil.
procedure(gmIdMainTypedCorners()
  let((rows outcome)
    rows = gmIdMainTypedRows()
    when(rows && isCallable('gmIdMdTypedCorners)
      outcome = errset(gmIdMdTypedCorners(rows) nil)
      when(outcome car(outcome)))
  )
)

; The one corner the typed sections name (top_ss: ss), or nil (none,
; or several).
procedure(gmIdMainTypedSectionCorner()
  let((row label labels)
    when(isCallable('gmIdMdCornerLabel)
      foreach(row gmIdMainTypedRows()
        label = when(cadr(row) gmIdMdCornerLabel(cadr(row)))
        when(label && !member(lowerCase(label) labels)
          labels = cons(lowerCase(label) labels))))
    when(length(labels) == 1 car(labels))
  )
)

; Whether the Corner is used: Model files is blank. Or the
; typed model files have corner sections.
procedure(gmIdMainCornerUsed()
  let((field)
    field = when(gmIdMainFormReady() car(errset(get(gmIdMainForm 'modelFiles) nil)))
    !(field && stringp(field->value) && pcreMatchp("[^ \t;]" field->value)) ||
      (gmIdMainTypedCorners() && t)
  )
)

; The Corner list: the typed model files' corners when they have
; some, else the device library's (gmIdMainCornerChoices). Its value: the
; corner `prefer` names (a saved one, the one just typed), else the present
; one, in the list's spelling (gmIdMainCornerFor).
procedure(gmIdMainCornerRefresh(@optional prefer)
  let((field corners old)
    field = when(gmIdMainFormReady() car(errset(get(gmIdMainForm 'corner) nil)))
    when(field
      corners = gmIdMainTypedCorners()
      unless(corners corners = gmIdMainCornerChoices(gmIdMainForm->pdkLibrary->value))
      old = if(stringp(prefer) then prefer else field->value)
      unless(equal(corners field->choices) field->choices = corners)
      field->value = gmIdMainCornerFor(corners old))
    t
  )
)

; Step value + kind -> list(linear step in A or nil, points per decade or nil).
; "100/dec" in the value means 100 points per decade whatever the kind.
procedure(gmIdMainStepSetting(value kind)
  let((text)
    text = if(stringp(value) then value else "")
    cond(
      (pcreMatchp("^[ \t]*[0-9]+[ \t]*/[ \t]*[dD][eE][cC][ \t]*$" text)
        list(nil atoi(car(parseString(text " \t/")))))
      ((kind == "Linear (A)")
        list(gmIdUiPositiveLiteral(text "linear current step (a current such as 5u or 50u)") nil))
      (pcreMatchp("^[ \t]*[0-9]+[ \t]*$" text)
        list(nil atoi(car(parseString(text " \t")))))
      (t
        error("gmId app: with Step = Log (pts/decade) enter a whole number of points per decade, such as 100 or 2000 (found %L).\n"
          text)))
  )
)

procedure(gmIdMainFormReady()
  boundp('gmIdMainForm) && gmIdMainForm && gmIdMainState['formRevision] == gmIdToolboxRevision()
)

; ---------------------------------------------------------------------------
; Status area and progress
; ---------------------------------------------------------------------------

; kind: 'normal (no badge), 'attention (red "!"), 'success (green "OK").
; ciwText: what the CIW gets instead of the message (when the message
; repeats an *Error* the CIW already shows).
procedure(gmIdMainStatus(message @optional (kind 'normal) ciwText)
  gmIdMainState['status] = message
  gmIdMainState['statusKind] = kind
  gmIdMainShowStatus()
  printf("gmId app: %s\n" if(stringp(ciwText) then ciwText else message))
  t
)

procedure(gmIdMainShowStatus()
  let((message progress)
    when(gmIdMainFormReady()
      message = if(stringp(gmIdMainState['status]) then gmIdMainState['status] else "")
      ; The bar belongs to the run: shown while it is active and with its
      ; final message, until the next Validate or change of settings.
      progress = when(gmIdMainState['showProgress] ||
                      (gmIdMainState['batch] && eq(gmIdMainState['batch] gmIdSpState['active]))
                   gmIdMainProgress())
      gmIdStatusSet(gmIdMainForm 'statusField gmIdMainState['statusHtml]
        message gmIdMainState['statusKind] progress)
      when(gmIdMainState['statusHtml] && gmIdMainState['instantiated]
        gmIdStatusFit(gmIdMainForm gmIdMainState gmIdMainStatusTop() message progress
          progress && eq(gmIdMainState['batch] gmIdSpState['active]))))
    t
  )
)

; Share of the W/L being prepared or simulated that is already done.
procedure(gmIdMainJobFraction(job)
  cond(
    ((job['status] == "PREPARING") 0.05)
    ((job['status] == "BUILDING_BENCH") 0.1)
    (member(job['status] list("WRITING_DECK" "CHECKING_DECK")) 0.3)
    ((job['status] == "RUNNING") 0.5)
    (member(job['status] list("FINALIZE_PENDING" "COLLECTING")) 0.85)
    (t 0.0))
)

; Progress bar of the current or last run: list(passed failed) as fractions
; of its W/L, or nil (no run started from this window).
procedure(gmIdMainProgress()
  let((batch total job partial)
    batch = gmIdMainState['batch]
    when(batch && batch['jobs]
      total = 1.0 * length(batch['jobs])
      job = batch['currentJob]
      partial = if(job && eq(batch gmIdSpState['active]) then gmIdMainJobFraction(job) else 0.0)
      list((batch['completed] + partial) / total batch['failed] / total))
  )
)

procedure(gmIdMainDirty()
  unless(gmIdMainState['refreshing]
    gmIdMainState['plan] = nil
    when(gmIdMainFormReady()
      gmIdMainForm->summaryField->value = "Settings changed: press Validate.")
    ; Once per series of changes, not once per field (the CIW would
    ; otherwise get one such line per edited field)
    unless(gmIdMainState['status] == "Settings changed: press Validate (Build and run validates too)."
      gmIdMainStatus("Settings changed: press Validate (Build and run validates too)." 'attention))
    unless(gmIdSpState['active] gmIdMainState['showProgress] = nil)
    ; kept for the next Virtuoso session
    gmIdMainRemember())
  t
)

; ---------------------------------------------------------------------------
; Field helpers
; ---------------------------------------------------------------------------

procedure(gmIdMainRootText()
  let((text)
    text = when(gmIdMainFormReady() gmIdMainForm->resultsFolder->value)
    if(stringp(text) && text != "" then text else gmIdSpDefaultRoot())
  )
)

; First run_NN with no folder on disk, unused in this session and with no
; cell gmId_run_NN or gmId_run_NN_* left in the target library.
procedure(gmIdMainNewTag()
  let((root index candidate selected lib libObj cellNames name prefix used)
    root = gmIdMainRootText()
    lib = if(gmIdMainFormReady() then gmIdMainForm->targetLibrary->value else "gmId_characterization")
    libObj = when(stringp(lib) && lib != "" ddGetObj(lib))
    when(libObj cellNames = libObj~>cells~>name)
    index = 1
    while(index <= 999 && !selected
      candidate = sprintf(nil "run_%02d" index)
      prefix = strcat("gmId_" candidate "_")
      used = nil
      foreach(name cellNames
        when(stringp(name) &&
             (name == strcat("gmId_" candidate) ||
              (strlen(name) > strlen(prefix) && substring(name 1 strlen(prefix)) == prefix))
          used = t))
      unless(used || gmIdSpState['runs][candidate] || isDir(strcat(root "/" candidate)) ||
             isFile(strcat(root "/" candidate))
        selected = candidate)
      index = index + 1)
    unless(selected error("gmId app: no free automatic run name; type one.\n"))
    selected
  )
)

procedure(gmIdMainNewName()
  let((tag)
    unless(gmIdSpState['active] || !gmIdMainFormReady()
      tag = gmIdMainNewTag()
      gmIdMainState['refreshing] = t
      unwindProtect(gmIdMainForm->runTag->value = tag gmIdMainState['refreshing] = nil)
      gmIdMainDirty())
    t
  )
)

; Switching Linear/Log puts a value of the new kind in the Step field when
; the old one does not fit it: 100 points per decade, or a 5 uA step.
procedure(gmIdMainStepKindChanged()
  let((value kind integer)
    when(gmIdMainFormReady() && !gmIdMainState['refreshing]
      value = gmIdMainForm->sweepStep->value
      kind = gmIdMainForm->stepKind->value
      integer = stringp(value) && pcreMatchp("^[ \t]*[0-9]+[ \t]*(/[ \t]*[dD][eE][cC][ \t]*)?$" value)
      gmIdMainState['refreshing] = t
      unwindProtect(
        cond(
          ((kind == "Linear (A)" && (integer || !stringp(value) || value == ""))
            gmIdMainForm->sweepStep->value = "5u")
          ((kind != "Linear (A)" && !integer)
            gmIdMainForm->sweepStep->value = "100")
          (t nil))
        gmIdMainState['refreshing] = nil)
      gmIdMainDirty())
    t
  )
)

; A device list's value after its choices changed: the old cell if
; the library has it, else nch_25/pch_25, else its first cell whose name
; says n-/p-channel (nch, nmos, nfet / pch, pmos, pfet anywhere in the
; name, gmIdGeoChannel), else its first cell.
procedure(gmIdMainPreferredCell(choices old preferred channel)
  let((cell found)
    cond(
      (member(old choices) old)
      (member(preferred choices) preferred)
      (t
        foreach(cell choices
          when(!found && stringp(cell) && gmIdGeoChannel(cell) == channel found = cell))
        if(found then found else car(choices))))
  )
)

procedure(gmIdMainDeviceChoices()
  let((choices oldN oldP)
    choices = gmIdUiSymbolCells(gmIdMainForm->pdkLibrary->value)
    oldN = gmIdMainForm->nmosCell->value
    oldP = gmIdMainForm->pmosCell->value
    unless(choices choices = list("<select device>"))
    gmIdMainForm->nmosCell->choices = choices
    gmIdMainForm->pmosCell->choices = choices
    gmIdMainForm->nmosCell->value = gmIdMainPreferredCell(choices oldN "nch_25" "n")
    gmIdMainForm->pmosCell->value = gmIdMainPreferredCell(choices oldP "pch_25" "p")
    ; The corners of the library's model files (or of the typed ones)
    gmIdMainCornerRefresh()
    t
  )
)

procedure(gmIdMainPdkChanged()
  unless(gmIdMainState['refreshing]
    unwindProtect(
      progn(gmIdMainState['refreshing] = t gmIdMainDeviceChoices())
      gmIdMainState['refreshing] = nil)
    gmIdMainDirty())
  t
)

; Library and device lists are re-read whenever the window is shown.
procedure(gmIdMainRefreshChoices()
  let((choices old)
    when(gmIdMainFormReady() && !gmIdSpState['active]
      choices = gmIdUiLibraries()
      old = gmIdMainForm->pdkLibrary->value
      unwindProtect(
        progn(
          gmIdMainState['refreshing] = t
          unless(equal(choices gmIdMainForm->pdkLibrary->choices)
            gmIdMainForm->pdkLibrary->choices = choices
            gmIdMainForm->pdkLibrary->value = if(member(old choices) then old else car(choices)))
          gmIdMainDeviceChoices()
          ; Spectre executables found now (the typed value is kept)
          when(gmIdMainForm->spectreCommand->items
            errset(gmIdMainForm->spectreCommand->items = gmIdSpSpectreCandidates() nil)))
        gmIdMainState['refreshing] = nil))
    t
  )
)

; ---------------------------------------------------------------------------
; Validate and Build and run
; ---------------------------------------------------------------------------

; Read the form into a fresh settings table (same keys the verified factory uses).
procedure(gmIdMainCollect(form)
  let((cfg lib nCell pCell pairs startValue stopValue stepSetting tag target problem
       deviceParams modelFiles field)
    lib = form->pdkLibrary->value
    nCell = form->nmosCell->value
    pCell = form->pmosCell->value
    ; MOS cells of any PDK, sized as Device parameters says; a pair
    ; the Toolbox cannot use gets the reason and the way to a device report
    ; (gmIdGeoUnsupported)
    field = car(errset(get(form 'deviceParams) nil))
    deviceParams = gmIdMainDeviceParamsOf(when(field field->value))
    problem = gmIdGeoUnsupported(lib nCell pCell deviceParams)
    when(problem error("gmId app: %s.\n" problem))
    field = car(errset(get(form 'modelFiles) nil))
    modelFiles = gmIdSpUserModels(when(field field->value))
    unless(ddGetObj(lib nCell "symbol") && ddGetObj(lib pCell "symbol")
      error("gmId app: device symbols %s/%s and %s/%s must be visible.\n" lib nCell lib pCell))
    target = form->targetLibrary->value
    unless(stringp(target) && pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" target)
      error("gmId app: the bench library name must start with a letter and use letters, digits or underscores.\n"))
    tag = form->runTag->value
    unless(stringp(tag) && strlen(tag) <= 40 && pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" tag)
      error("gmId app: run name must start with a letter: at most 40 letters, digits or underscores.\n"))
    gmIdSwReal(form->vdd->value "VDD")
    gmIdSwReal(form->vbsN->value "NMOS VBS")
    gmIdSwReal(form->vbsP->value "PMOS VBS")
    unless(form->vdd->value > 0.0 error("gmId app: VDD must be positive.\n"))
    pairs = gmIdUiGeometryPairs(form->widths->value form->lengthGroups->value)
    startValue = gmIdUiPositiveLiteral(form->sweepStart->value "current start")
    stopValue = gmIdUiPositiveLiteral(form->sweepStop->value "current stop")
    stepSetting = gmIdMainStepSetting(form->sweepStep->value form->stepKind->value)
    gmIdSpSpec(startValue stopValue car(stepSetting) cadr(stepSetting))
    cfg = makeTable('gmIdMainConfiguration nil)
    cfg['deviceLibrary] = lib
    cfg['nmosCell] = nCell
    cfg['pmosCell] = pCell
    cfg['pdkProfile] = ""
    cfg['targetLCV] = list(target strcat("gmId_" tag) "schematic")
    cfg['maestroLCV] = list(target strcat("gmId_" tag) "unused")
    cfg['vdd] = 1.0 * form->vdd->value
    cfg['vbsN] = 1.0 * form->vbsN->value
    cfg['vbsP] = 1.0 * form->vbsP->value
    cfg['geometryPairs] = pairs
    cfg['biasMode] = 'diodeConnected
    cfg['sweepParameter] = "Idc"
    cfg['sweepStart] = startValue
    cfg['sweepStop] = stopValue
    cfg['sweepStep] = car(stepSetting)
    cfg['sweepPerDecade] = cadr(stepSetting)
    cfg['backend] = "DIRECT_SPECTRE"
    cfg['spectreMode] = form->spectreMode->value
    cfg['deviceParams] = deviceParams
    cfg['modelFiles] = modelFiles
    ; The process corner of the automatic model plan
    field = car(errset(get(form 'corner) nil))
    cfg['corner] = when(field && stringp(field->value) field->value)
    gmIdMainState['requestedTag] = tag
    cfg
  )
)

; "17 W/L to run (new run run_03)" etc. for the Plan line.
procedure(gmIdMainPlanText(plan)
  let((count megabytes text)
    count = length(plan['jobs])
    megabytes = 1.0 * count * plan['spec]['pointCount] * 70 * 8 / 1048576.0
    text = if(plan['existingRun] then
             sprintf(nil "%d W/L to add to run %s (%d of the form's %d already done)"
               count plan['tag] plan['alreadyDone] plan['geometryTotal])
           else
             sprintf(nil "%d W/L in new run %s" count plan['tag]))
    ; The corner (early: the line is cut at the window's edge), or the
    ; model files typed in Advanced options instead
    text = strcat(text gmIdMainCornerText(plan))
    text = strcat(text sprintf(nil "; Idc %s; ~%.0f MB in memory"
      gmIdSpSweepText(plan['spec]) megabytes))
    when(plan['spec]['requestedStop]
      text = strcat(text sprintf(nil "; stop %s is between grid points, so the sweep ends at %s"
        gmIdSpCurrentText(plan['spec]['requestedStop]) gmIdSpCurrentText(plan['spec]['stop]))))
    when(plan['libraryMissing]
      text = strcat(text sprintf(nil "; library %s will be created" car(plan['frozenConfig]['targetLCV]))))
    ; How the devices are sized, when not through PDK callbacks
    when(plan['deviceModes] && member("generic" plan['deviceModes])
      text = strcat(text
        if(car(plan['deviceModes]) == cadr(plan['deviceModes]) then
          "; devices: model, W and L only"
        else
          sprintf(nil "; NMOS %s, PMOS %s"
            if(car(plan['deviceModes]) == "generic" then "model, W and L only" else "PDK callbacks")
            if(cadr(plan['deviceModes]) == "generic" then "model, W and L only" else "PDK callbacks")))))
    text
  )
)

; ", corner ss" (with " (2 model sections stay at tt, see the CIW)"
; when the plan keeps some at another corner) or ", your model files
; (Corner not used)". ", corner ss of your model files" when the
; typed sections follow the Corner.
procedure(gmIdMainCornerText(plan)
  let((text)
    cond(
      ((plan['modelSource] == "user" && !plan['corner]) ", your model files (Corner not used)")
      (!plan['corner] "")
      (t
        text = strcat(", corner " plan['corner]
                 if(plan['modelSource] == "user" then " of your model files" else ""))
        cond(
          (!plan['modelNote] text)
          ((car(plan['modelNote]) == 1)
            sprintf(nil "%s (1 model section stays at %s, see the CIW)"
              text cadr(plan['modelNote])))
          (t
            sprintf(nil "%s (%d model sections stay at %s, see the CIW)"
              text car(plan['modelNote]) cadr(plan['modelNote]))))))
  )
)

; "corner ss", "corner ss of your model files" or "your model files"
; for the Validate status.
procedure(gmIdMainCornerPhrase(plan)
  cond(
    ((plan['corner] && plan['modelSource] == "user")
      sprintf(nil "corner %s of your model files" plan['corner]))
    (plan['corner] strcat("corner " plan['corner]))
    (t "your model files"))
)

; The NOTE lines Validate prints about the devices (generic cells:
; model and deck parameters; names that do not say n or p), or nil.
procedure(gmIdMainDeviceNote(cfg)
  when(isCallable('gmIdGeoDeviceNotes)
    gmIdGeoDeviceNotes(cfg['deviceLibrary] cfg['nmosCell] cfg['pmosCell] cfg['deviceParams]))
)

procedure(gmIdMainCheck()
  let((cfg plan note)
    when(gmIdSpState['active]
      error("gmId app: a run is active; wait for it or press Stop.\n"))
    cfg = gmIdMainCollect(gmIdMainForm)
    ; The configuration of the last Validate, for gmIdDiscoverModels() and
    ; gmIdDeviceReport() without arguments.
    gmIdUiState['config] = cfg
    plan = gmIdSpPlan(cfg gmIdMainState['requestedTag]
      gmIdMainForm->spectreCommand->value gmIdMainForm->resultsFolder->value)
    gmIdMainState['plan] = plan
    cond(
      (plan['otherSettings]
        gmIdMainForm->summaryField->value = sprintf(nil "Run %s has other settings: %s."
          plan['tag] buildString(plan['otherSettings] "; "))
        gmIdMainStatus(sprintf(nil "Run %s already exists with other settings: %s. Press New name for a new run, or set them back to add W/L to %s."
          plan['tag] buildString(plan['otherSettings] "; ") plan['tag]) 'attention))
      (plan['nothingToDo]
        gmIdMainForm->summaryField->value = sprintf(nil "Run %s already has all %d W/L of the form."
          plan['tag] plan['geometryTotal])
        gmIdMainStatus(sprintf(nil "Run %s already has every W/L of the form: nothing to run. Add widths or lengths, or press New name for a new run."
          plan['tag]) 'attention))
      (t
        gmIdMainForm->summaryField->value = gmIdMainPlanText(plan)
        printf("gmId app: Spectre program %L is %s (%s).\n" gmIdMainForm->spectreCommand->value
          plan['spectre] if(plan['spectreVersion] then plan['spectreVersion] else "version unknown"))
        foreach(note gmIdMainDeviceNote(cfg)
          printf("gmId app: NOTE %s.\n" note))
        gmIdMainStatus(sprintf(nil "Validation passed: %d W/L %s run %s, %s. Spectre %s, mode %s (%s). Press Build and run."
          length(plan['jobs]) if(plan['existingRun] then "to add to" else "in new")
          plan['tag] gmIdMainCornerPhrase(plan)
          gmIdSpSpectreLabel(plan['spectre] plan['spectreVersion])
          plan['spectreMode] plan['spectreModeSource]) 'success)))
    plan
  )
)

procedure(gmIdMainValidate()
  let((outcome problem)
    cond(
      (gmIdMainState['busy] nil)
      (!gmIdMainFormReady() printf("gmId app: open the Characterization window with gmIdMainShow() first.\n") nil)
      (t
        gmIdMainState['busy] = t
        gmIdMainState['plan] = nil
        unless(gmIdSpState['active] gmIdMainState['showProgress] = nil)
        gmIdMainRemember()
        outcome = errset(gmIdMainCheck() t)
        gmIdMainState['busy] = nil
        if(outcome then
          car(outcome)
        else
          ; The window shows the reason; the CIW has it as the *Error* above.
          problem = gmIdErrorText()
          gmIdMainForm->summaryField->value = "Validation failed: nothing was created."
          gmIdMainStatus(if(problem then sprintf(nil "Validation failed: %s Nothing was created." problem)
                         else "Validation failed: read the CIW error just above. Nothing was created.")
            'attention "Validation failed (the *Error* above): nothing was created.")
          nil)))
  )
)

procedure(gmIdMainRun()
  let((plan tag outcome problem)
    plan = gmIdMainValidate()
    cond(
      (!plan nil)
      (plan['otherSettings] nil)
      (plan['nothingToDo] nil)
      (t
        outcome = errset(gmIdSpStart(plan) t)
        tag = when(outcome car(outcome))
        if(tag && gmIdSpState['active] && gmIdSpState['active]['tag] == tag then
          gmIdMainState['batch] = gmIdSpState['active]
          gmIdMainState['plan] = nil
          gmIdMainState['timerPending] = nil
          gmIdMainState['timerSerial] = gmIdMainState['timerSerial] + 1
          gmIdMainState['showProgress] = t
          gmIdMainStatus(sprintf(nil "Run %s: %d W/L started%s. Spectre runs in the background."
            tag length(gmIdMainState['batch]['jobs])
            if(plan['existingRun] then sprintf(nil " (added to the %d it had)" plan['alreadyDone]) else "")))
          gmIdMainUpdate()
          gmIdMainSchedule()
        else
          problem = unless(outcome gmIdErrorText())
          gmIdMainStatus(if(problem then sprintf(nil "The run was not started: %s" problem)
                         else "The run was not started: read the CIW error just above.")
            'attention "The run was not started (the *Error* above)."))))
    tag
  )
)

procedure(gmIdMainStop()
  if(gmIdSpState['active] then
    gmIdStopRun()
    gmIdMainStatus("Stop requested: the W/L in progress finishes, then the run ends. Build and run continues it later.")
  else
    gmIdMainStatus("No active run."))
  t
)

; ---------------------------------------------------------------------------
; Monitoring a run
; ---------------------------------------------------------------------------

procedure(gmIdMainButtons()
  let((active name field)
    active = gmIdSpState['active] != nil
    when(gmIdMainFormReady()
      foreach(name list('pdkLibrary 'nmosCell 'pmosCell 'targetLibrary 'runTag 'newNameButton
                        'vdd 'vbsN 'vbsP 'widths 'lengthGroups
                        'sweepStart 'sweepStop 'sweepStep 'stepKind 'spectreCommand 'spectreMode
                        'deviceParams 'modelFiles
                        'resultsFolder 'validateButton 'runButton 'resetButton)
        field = car(errset(get(gmIdMainForm name) nil))
        when(field hiSetFieldEnabled(field !active)))
      ; Corner is greyed out while Model files decides the sections
      ; (only when the typed files name no corner)
      field = car(errset(get(gmIdMainForm 'corner) nil))
      when(field hiSetFieldEnabled(field !active && gmIdMainCornerUsed()))
      hiSetFieldEnabled(gmIdMainForm->stopButton active))
    t
  )
)

procedure(gmIdMainRunningText(batch)
  let((job text)
    text = sprintf(nil "Run %s: %d of %d W/L done%s." batch['tag]
      batch['completed] + batch['failed] length(batch['jobs])
      if(batch['failed] > 0 then sprintf(nil " (%d failed)" batch['failed]) else ""))
    job = batch['currentJob]
    when(job && member(job['status] list("PREPARING" "BUILDING_BENCH" "WRITING_DECK" "CHECKING_DECK"
                                         "RUNNING" "FINALIZE_PENDING" "COLLECTING"))
      text = strcat(text sprintf(nil " Now %s: %s." gmIdSpGeoText(job['geometry])
        cond(
          (member(job['status] list("PREPARING" "BUILDING_BENCH")) "building the bench")
          (member(job['status] list("WRITING_DECK" "CHECKING_DECK")) "writing the deck")
          ((job['status] == "RUNNING") "Spectre running")
          (t "reading the results")))))
    when(batch['stopRequested] text = strcat(text " Stop requested."))
    text
  )
)

procedure(gmIdMainFinishedText(batch)
  let((total)
    total = length(batch['jobs])
    cond(
      ((batch['status] == "RUN_PASS")
        list(sprintf(nil "Run %s finished: all %d W/L passed. The plot dashboard shows it." batch['tag] total)
          'success))
      ((batch['status] == "RUN_STOPPED")
        list(sprintf(nil "Run %s stopped: %d of %d W/L done. Build and run with the same name continues it."
          batch['tag] batch['completed] + batch['failed] total) 'attention))
      ; W/L outside the device model's size range fail again on retry
      ((batch['status] == "RUN_DONE_WITH_FAILURES" && fixp(batch['outOfRange]))
        list(sprintf(nil "Run %s finished: %d passed, %d failed, %d of them outside the size range of the device's model (see the CIW). Remove those W/L from the form; Build and run with the same name retries the others."
          batch['tag] batch['completed] batch['failed] batch['outOfRange]) 'attention))
      ((batch['status] == "RUN_DONE_WITH_FAILURES")
        list(sprintf(nil "Run %s finished: %d passed, %d failed (see the CIW). Build and run with the same name retries the failed W/L."
          batch['tag] batch['completed] batch['failed]) 'attention))
      (t
        list(sprintf(nil "Run %s: %s. %s" batch['tag] batch['status]
          if(stringp(batch['reason]) then batch['reason] else "")) 'attention)))
  )
)

procedure(gmIdMainUpdate()
  let((batch finished)
    gmIdMainButtons()
    batch = gmIdMainState['batch]
    when(batch && gmIdMainFormReady()
      if(eq(batch gmIdSpState['active]) then
        gmIdMainState['status] = gmIdMainRunningText(batch)
        gmIdMainState['statusKind] = 'normal
        gmIdMainShowStatus()
      else
        ; Finished: report once, then show the run in the plot dashboard.
        unless(eq(batch gmIdMainState['reportedBatch])
          gmIdMainState['reportedBatch] = batch
          finished = gmIdMainFinishedText(batch)
          gmIdMainStatus(car(finished) cadr(finished))
          when(batch['completed] > 0
            errset(gmIdShowDashboard(batch['tag]) t)))))
    t
  )
)

procedure(gmIdMainSchedule()
  let((batch serial outcome)
    batch = gmIdMainState['batch]
    when(batch && eq(batch gmIdSpState['active]) && !gmIdMainState['timerPending]
      serial = gmIdMainState['timerSerial] + 1
      gmIdMainState['timerSerial] = serial
      outcome = errset(hiRegTimer(sprintf(nil "gmIdMainPoll(%d)" serial) 10) t)
      if(outcome && car(outcome) then
        gmIdMainState['timerPending] = t
      else
        printf("gmId app: the window's 1 s refresh timer was not registered; the run continues (gmIdRunStatus() shows it).\n")))
    gmIdMainState['timerPending]
  )
)

procedure(gmIdMainPoll(serial)
  let((outcome)
    when(gmIdMainState['timerSerial] == serial && gmIdMainState['timerPending]
      gmIdMainState['timerPending] = nil
      outcome = errset(gmIdMainUpdate() t)
      if(outcome then
        gmIdMainSchedule()
      else
        printf("gmId app: window refresh failed (the run continues); gmIdRunStatus() shows it.\n")))
    t
  )
)

; ---------------------------------------------------------------------------
; Window
; ---------------------------------------------------------------------------

procedure(gmIdMainString(name prompt value @optional (editable t))
  hiCreateStringField(?name name ?prompt prompt ?value value ?editable editable
    ?callback if(editable then "gmIdMainDirty()" else ""))
)

; Spectre program: a list of the Spectre executables found that can also be
; typed in (hiCreateComboField); a plain string field where that is missing.
procedure(gmIdMainSpectreField()
  let((outcome field)
    when(isCallable('hiCreateComboField)
      outcome = errset(hiCreateComboField(?name 'spectreCommand ?prompt "Spectre program"
        ?items gmIdSpSpectreCandidates() ?value "spectre" ?editable t
        ?callback "gmIdMainDirty()") nil)
      field = when(outcome car(outcome)))
    unless(field
      field = gmIdMainString('spectreCommand "Spectre program" "spectre"))
    field
  )
)

procedure(gmIdMainFormName()
  stringToSymbol(sprintf(nil "gmIdMainForm_%s" buildString(parseString(gmIdToolboxRevision() ".") "_")))
)

; ---------------------------------------------------------------------------
; Fields kept between sessions, defaults, Reset to defaults
; ---------------------------------------------------------------------------

; Every input field, in the order they are put back (the device library
; first: it decides the NMOS/PMOS lists).
procedure(gmIdMainSavedFields()
  list('pdkLibrary 'nmosCell 'pmosCell 'corner 'targetLibrary 'runTag 'resultsFolder
       'vdd 'vbsN 'vbsP 'widths 'lengthGroups 'sweepStart 'sweepStop 'stepKind
       'sweepStep 'spectreCommand 'spectreMode 'deviceParams 'modelFiles 'advancedOptions)
)

; Default value of every input field (the run name excepted: the next free
; one is chosen once the window exists).
procedure(gmIdMainDefaults()
  let((values libraries devices)
    values = makeTable('gmIdMainDefaults nil)
    libraries = gmIdUiLibraries()
    values['pdkLibrary] = if(member("tsmcN65" libraries) then "tsmcN65" else car(libraries))
    devices = gmIdUiSymbolCells(values['pdkLibrary])
    unless(devices devices = list("<select device>"))
    values['nmosCell] = if(member("nch_25" devices) then "nch_25" else car(devices))
    values['pmosCell] = if(member("pch_25" devices) then "pch_25" else car(devices))
    values['targetLibrary] = "gmId_characterization"
    values['resultsFolder] = gmIdSpDefaultRoot()
    values['vdd] = 2.5
    values['vbsN] = 0.0
    values['vbsP] = 0.0
    values['widths] = "5u 30u 200u"
    values['lengthGroups] = "0.28u 0.34u 0.40u 0.46u 0.52u; 0.58u 0.64u 0.70u 0.76u 0.82u 0.88u 0.94u 1u; 1.5u 2u 2.5u 3u"
    values['sweepStart] = "0.5u"
    values['sweepStop] = "5m"
    values['stepKind] = car(gmIdMainStepKinds())
    values['sweepStep] = "100"
    values['spectreCommand] = "spectre"
    values['spectreMode] = "Same as ADE"
    values['deviceParams] = car(gmIdMainDeviceParamChoices())
    values['modelFiles] = ""
    ; The library's typical corner; Advanced options closed
    values['corner] = car(gmIdMainCornerChoices(values['pdkLibrary]))
    values['advancedOptions] = 'hidden
    values
  )
)

; Write the window's fields to the settings file (settings.txt). The default
; results folder is kept as "" (= default), so it follows the Toolbox folder.
procedure(gmIdMainRemember()
  let((name field value)
    when(gmIdMainFormReady() && isCallable('gmIdSettingsPut)
      foreach(name gmIdMainSavedFields()
        field = car(errset(get(gmIdMainForm name) nil))
        when(field
          value = field->value
          when(name == 'resultsFolder && stringp(value) &&
               (value == "" || gmIdSpSameFolder(value gmIdSpDefaultRoot()))
            value = "")
          ; Advanced options open (t) or closed (nil)
          when(name == 'advancedOptions value = gmIdMainAdvancedShown())
          gmIdSettingsPut(strcat("main." name) value)))
      gmIdSettingsSave())
  )
)

; The last session's fields (settings file) as field -> value: numbers for
; VDD and both VBS; an empty results folder (= the default) is left out.
; nil when nothing was saved.
procedure(gmIdMainSavedValues()
  let((values name text number count)
    values = makeTable('gmIdMainSaved nil)
    count = 0
    when(isCallable('gmIdSettingsGet)
      foreach(name gmIdMainSavedFields()
        text = gmIdSettingsGet(strcat("main." name))
        cond(
          (!stringp(text) nil)
          ((name == 'resultsFolder)
            when(text != "" values[name] = text count = count + 1))
          (member(name list('vdd 'vbsN 'vbsP))
            number = gmIdSettingsNumber(text)
            when(number values[name] = number count = count + 1))
          ; Advanced options, "t" (open) or "nil"
          ((name == 'advancedOptions)
            values[name] = if(text == "t" then 'shown else 'hidden)
            count = count + 1)
          (t values[name] = text count = count + 1))))
    when(count > 0 values)
  )
)

; The fields of the Characterization window of an earlier version loaded in
; this session, kept when that window is replaced: a table field -> value.
procedure(gmIdMainCarryOver(oldForm)
  let((values name field)
    values = makeTable('gmIdMainCarry nil)
    foreach(name list('pdkLibrary 'nmosCell 'pmosCell 'targetLibrary 'runTag 'vdd 'vbsN 'vbsP
                      'widths 'lengthGroups 'sweepStart 'sweepStop 'sweepStep 'stepKind
                      'spectreCommand 'spectreMode 'resultsFolder 'deviceParams 'modelFiles
                      'corner)
      field = car(errset(get(oldForm name) nil))
      when(field values[name] = field->value))
    field = car(errset(get(oldForm 'advancedOptions) nil))
    when(field
      values['advancedOptions] = if(gmIdMainOpen(field->value) then 'shown else 'hidden))
    values
  )
)

procedure(gmIdMainRetireOldForm()
  let((carried)
    when(boundp('gmIdMainForm) && gmIdMainForm && gmIdMainState['formRevision] != gmIdToolboxRevision()
      carried = gmIdMainCarryOver(gmIdMainForm)
      errset(
        when(!isCallable('hiIsFormDisplayed) || hiIsFormDisplayed(gmIdMainForm)
          hiFormCancel(gmIdMainForm))
        nil)
      printf("gmId app: the window of an earlier version was replaced by the gm/Id Toolbox %s Characterization window (your settings were kept).\n"
        gmIdToolboxRevision())
      gmIdMainForm = nil)
    carried
  )
)

; Put `values` (field -> value) into the window, in gmIdMainSavedFields()
; order. A value that does not fit its field (not in its list, not a
; number) is skipped, so that field keeps its value. Returns how many fields
; were set.
procedure(gmIdMainApply(values)
  let((name value field count)
    count = 0
    when(values
      gmIdMainState['refreshing] = t
      unwindProtect(
        progn(
          foreach(name gmIdMainSavedFields()
            value = values[name]
            field = car(errset(get(gmIdMainForm name) nil))
            when(field && value != nil
              cond(
                (member(name list('pdkLibrary 'nmosCell 'pmosCell 'spectreMode 'stepKind
                                  'deviceParams 'corner))
                  when(member(value field->choices)
                    field->value = value
                    count = count + 1
                    when(name == 'pdkLibrary gmIdMainDeviceChoices())))
                ; Advanced options open or closed ('shown, 'hidden)
                ((name == 'advancedOptions)
                  when(member(value list('shown 'hidden)) &&
                       gmIdMainSetOpen(field value == 'shown)
                    count = count + 1))
                (member(name list('vdd 'vbsN 'vbsP))
                  when(numberp(value)
                    field->value = 1.0 * value
                    count = count + 1))
                (stringp(value)
                  field->value = value
                  count = count + 1))))
          ; The Corner list follows Model files, put back after it
          when(values['corner] || values['modelFiles]
            gmIdMainCornerRefresh(values['corner]))
          gmIdMainState['typedText] = car(errset(gmIdMainForm->modelFiles->value nil)))
        gmIdMainState['refreshing] = nil))
    count
  )
)

; Reset to defaults...: asks first (Yes/No).
procedure(gmIdMainReset()
  cond(
    (!gmIdMainFormReady() nil)
    (gmIdSpState['active]
      gmIdMainStatus("A run is active: reset the fields after it has finished." 'attention))
    (!isCallable('hiDisplayAppDBox) gmIdMainResetConfirmed())
    (t
      hiDisplayAppDBox(?name 'gmIdMainResetBox ?dboxBanner "gm/Id Toolbox - Reset to defaults"
        ?dboxText "Put every field of this window back to its default value?\n\nYour runs, results and libraries are not changed. The present values are printed in the CIW first, so you can copy them back."
        ?dialogType hicWarningDialog ?dialogStyle 'modal ?buttonLayout 'YesNo
        ?callback "gmIdMainResetConfirmed()")))
  t
)

procedure(gmIdMainResetConfirmed()
  let((name field)
    when(gmIdMainFormReady() && !gmIdSpState['active]
      printf("gmId app: the fields before Reset to defaults:\n")
      foreach(name gmIdMainSavedFields()
        field = car(errset(get(gmIdMainForm name) nil))
        when(field printf("  %L %L\n" name field->value)))
      gmIdMainApply(gmIdMainDefaults())
      gmIdMainState['refreshing] = t
      unwindProtect(gmIdMainForm->runTag->value = gmIdMainNewTag() gmIdMainState['refreshing] = nil)
      ; Advanced options closed again; Corner usable again
      gmIdMainAdvancedLayout()
      gmIdMainButtons()
      gmIdMainState['plan] = nil
      gmIdMainForm->summaryField->value = "Press Validate to check the plan."
      gmIdMainRemember()
      gmIdMainStatus("Every field is back at its default; runs, results and libraries are unchanged. Validate, then Build and run."))
    t
  )
)

; ---------------------------------------------------------------------------
; Advanced options (Device parameters and Model files)
; ---------------------------------------------------------------------------

; Whether a disclosure triangle or check box value means open: not nil and
; not 0.
procedure(gmIdMainOpen(value)
  cond(
    ((value == nil) nil)
    ((value == 0) nil)
    (t t))
)

; Open (t) or close (nil) the triangle or check box: its value t or nil,
; else 1 or 0 (the reference page calls the triangle's value an integer in
; one place). t when the value was taken.
procedure(gmIdMainSetOpen(field open)
  if(errset(field->value = if(open then t else nil) nil) then
    t
  else
    when(errset(field->value = if(open then 1 else 0) nil) t))
)

procedure(gmIdMainAdvancedShown()
  let((field)
    field = when(gmIdMainFormReady() car(errset(get(gmIdMainForm 'advancedOptions) nil)))
    when(field gmIdMainOpen(field->value))
  )
)

; The fields of the Advanced options section (shown while it is open), and
; the fields below it (they move up by gmIdMainAdvancedRise() while it is
; closed).
procedure(gmIdMainAdvancedRow()
  list('advancedFrame 'corner 'deviceParams 'modelFiles 'spectreCommand 'spectreMode)
)

procedure(gmIdMainLowerFields()
  list('summaryField 'validateButton 'runButton 'stopButton 'dashboardButton
       'resetButton 'statusField)
)

; Height of the Advanced options frame and its gap: the window is made with
; the section open; closed, the fields below it sit this much higher.
procedure(gmIdMainAdvancedRise() 124)

; y of the status area: 608 with Advanced options open, 484 closed.
procedure(gmIdMainStatusTop()
  if(gmIdMainState['advancedUp] then 608 - gmIdMainAdvancedRise() else 608)
)

; The window's size for the present section state and status height.
procedure(gmIdMainSize()
  let((height)
    height = gmIdMainState['statusHeight]
    unless(fixp(height) height = gmIdStatusHeight(3))
    list(gmIdUiWidth() gmIdMainStatusTop() + height + gmIdUiBottom())
  )
)

; The Advanced options control: a disclosure triangle (IC6.1.6 and later),
; or a check box with the same name and meaning. Returns list(field
; triangle?). The triangle has no label of its own (its ?labelText is
; a prompt, hidden in a 2-D form without a prompt box): the title is the
; button gmIdMainAdvancedTitle() beside it. The check box keeps its text.
procedure(gmIdMainAdvancedField()
  let((outcome field)
    when(isCallable('hiCreateDisclosureTriangle)
      outcome = errset(hiCreateDisclosureTriangle(?name 'advancedOptions
        ?value nil ?persistent nil ?callback "gmIdMainAdvancedToggled()") nil)
      field = when(outcome car(outcome)))
    if(field then
      list(field t)
    else
      list(hiCreateBooleanButton(?name 'advancedOptions ?buttonText "Advanced options"
             ?value nil ?callback "gmIdMainAdvancedToggled()") nil))
  )
)

; The title beside the triangle, a button: clicking "Advanced
; options" opens or closes the section, like the triangle.
procedure(gmIdMainAdvancedTitle()
  hiCreateButton(?name 'advancedTitle ?buttonText "Advanced options"
    ?callback "gmIdMainAdvancedClicked()")
)

; The title button was clicked: the triangle changes over, then the layout
; follows it (the triangle's own callback is held back meanwhile).
procedure(gmIdMainAdvancedClicked()
  let((field)
    field = when(gmIdMainFormReady() car(errset(get(gmIdMainForm 'advancedOptions) nil)))
    when(field
      gmIdMainState['refreshing] = t
      unwindProtect(gmIdMainSetOpen(field !gmIdMainOpen(field->value))
        gmIdMainState['refreshing] = nil)
      gmIdMainAdvancedLayout()
      gmIdMainRemember())
    t
  )
)

; Show or hide the Advanced options section as its triangle says. The window
; is made with the section open; closed, its fields are hidden, the fields
; below move up by gmIdMainAdvancedRise() (hiOffsetFields, on an
; instantiated form) and the window shrinks (hiSetFormSize). When a move is
; refused the fields stay where they are: a closed section then leaves an
; empty band, and an open one shows only where it covers nothing.
procedure(gmIdMainAdvancedLayout()
  let((shown name field outcome)
    when(gmIdMainFormReady()
      shown = gmIdMainAdvancedShown()
      unless(shown
        foreach(name gmIdMainAdvancedRow()
          field = car(errset(get(gmIdMainForm name) nil))
          when(field errset(field->invisible = t nil))))
      when(gmIdMainState['instantiated] && isCallable('hiOffsetFields)
        cond(
          ((!shown && !gmIdMainState['advancedUp])
            outcome = errset(hiOffsetFields(gmIdMainForm gmIdMainLowerFields()
                               list(0 0 - gmIdMainAdvancedRise())) nil)
            when(outcome && car(outcome)
              gmIdMainState['advancedUp] = t
              when(isCallable('hiSetFormSize)
                errset(hiSetFormSize(gmIdMainForm gmIdMainSize()) nil))))
          ((shown && gmIdMainState['advancedUp])
            outcome = errset(hiOffsetFields(gmIdMainForm gmIdMainLowerFields()
                               list(0 gmIdMainAdvancedRise())) nil)
            when(outcome && car(outcome)
              gmIdMainState['advancedUp] = nil
              when(isCallable('hiSetFormSize)
                errset(hiSetFormSize(gmIdMainForm gmIdMainSize()) nil))))))
      when(shown
        if(gmIdMainState['advancedUp] then
          gmIdMainStatus("Advanced options could not be opened: Virtuoso did not move this window's fields back down (hiOffsetFields). Close the section to keep its settings as they are." 'attention)
        else
          foreach(name gmIdMainAdvancedRow()
            field = car(errset(get(gmIdMainForm name) nil))
            when(field errset(field->invisible = nil nil))))))
    t
  )
)

; The triangle (or check box) was clicked: layout only; the plan is the same.
procedure(gmIdMainAdvancedToggled()
  unless(gmIdMainState['refreshing]
    gmIdMainAdvancedLayout()
    gmIdMainRemember())
  t
)

; A field of Advanced options not at its default: the window opens the
; section by itself, so nothing hidden changes a run. Corner (not the
; first, typical corner of its list), Spectre program (not "spectre") and
; Spectre mode (not "Same as ADE") too.
procedure(gmIdMainAdvancedInUse()
  let((params files corner choices program mode)
    params = car(errset(gmIdMainForm->deviceParams->value nil))
    files = car(errset(gmIdMainForm->modelFiles->value nil))
    corner = car(errset(gmIdMainForm->corner->value nil))
    choices = car(errset(gmIdMainForm->corner->choices nil))
    program = car(errset(gmIdMainForm->spectreCommand->value nil))
    mode = car(errset(gmIdMainForm->spectreMode->value nil))
    (stringp(params) && params != car(gmIdMainDeviceParamChoices())) ||
      (stringp(files) && pcreMatchp("[^ \t;]" files)) ||
      (stringp(corner) && choices && corner != car(choices)) ||
      (stringp(program) && buildString(parseString(program) " ") != "spectre") ||
      (stringp(mode) && mode != car(gmIdSpModeChoices()))
  )
)

; Model files changed: the Corner lists the typed files' corners and shows
; the corner their sections name (top_ss: ss); it is greyed out when they
; name none.
procedure(gmIdMainModelFilesChanged()
  let((text)
    unless(gmIdMainState['refreshing]
      text = car(errset(gmIdMainForm->modelFiles->value nil))
      unless(equal(text gmIdMainState['typedText])
        gmIdMainState['typedText] = text
        gmIdMainState['refreshing] = t
        unwindProtect(gmIdMainCornerRefresh(gmIdMainTypedSectionCorner())
          gmIdMainState['refreshing] = nil))
      gmIdMainButtons()
      gmIdMainDirty())
    t
  )
)

; ---------------------------------------------------------------------------
; Making and showing the window
; ---------------------------------------------------------------------------

procedure(gmIdMainCreateForm()
  let((defaults libraries devices fields frame pdkLibrary nmosCell pmosCell
       targetLibrary runTag newNameButton vdd vbsN vbsP widths lengthGroups sweepStart
       sweepStop sweepStep stepKind spectreCommand spectreMode resultsFolder summaryField
       status validateButton runButton stopButton dashboardButton resetButton
       deviceParams modelFiles corner advancedOptions advanced advancedRow)
    defaults = gmIdMainDefaults()
    libraries = gmIdUiLibraries()
    devices = gmIdUiSymbolCells(defaults['pdkLibrary])
    unless(devices devices = list("<select device>"))
    pdkLibrary = hiCreateCyclicField(?name 'pdkLibrary ?prompt "Device library"
      ?choices libraries ?value defaults['pdkLibrary] ?callback "gmIdMainPdkChanged()")
    targetLibrary = gmIdMainString('targetLibrary "Bench library" defaults['targetLibrary])
    nmosCell = hiCreateCyclicField(?name 'nmosCell ?prompt "NMOS cell"
      ?choices devices ?value defaults['nmosCell] ?callback "gmIdMainDirty()")
    pmosCell = hiCreateCyclicField(?name 'pmosCell ?prompt "PMOS cell"
      ?choices devices ?value defaults['pmosCell] ?callback "gmIdMainDirty()")
    runTag = gmIdMainString('runTag "Run name" "run_01")
    newNameButton = hiCreateButton(?name 'newNameButton ?buttonText "New name"
      ?callback "gmIdMainNewName()")
    resultsFolder = gmIdMainString('resultsFolder "Results folder" defaults['resultsFolder])
    vdd = hiCreateFloatField(?name 'vdd ?prompt "VDD (V)" ?value defaults['vdd] ?callback "gmIdMainDirty()")
    vbsN = hiCreateFloatField(?name 'vbsN ?prompt "NMOS VBS (V)" ?value defaults['vbsN] ?callback "gmIdMainDirty()")
    vbsP = hiCreateFloatField(?name 'vbsP ?prompt "PMOS VBS (V)" ?value defaults['vbsP] ?callback "gmIdMainDirty()")
    widths = gmIdMainString('widths "Widths (m)" defaults['widths])
    lengthGroups = gmIdMainString('lengthGroups "Lengths (m)" defaults['lengthGroups])
    sweepStart = gmIdMainString('sweepStart "Start (A)" defaults['sweepStart])
    sweepStop = gmIdMainString('sweepStop "Stop (A)" defaults['sweepStop])
    stepKind = hiCreateCyclicField(?name 'stepKind ?prompt ""
      ?choices gmIdMainStepKinds() ?value defaults['stepKind] ?callback "gmIdMainStepKindChanged()")
    sweepStep = gmIdMainString('sweepStep "" defaults['sweepStep])
    corner = hiCreateCyclicField(?name 'corner ?prompt "Corner"
      ?choices gmIdMainCornerChoices(defaults['pdkLibrary]) ?value defaults['corner]
      ?callback "gmIdMainDirty()")
    deviceParams = hiCreateCyclicField(?name 'deviceParams ?prompt "Device parameters"
      ?choices gmIdMainDeviceParamChoices() ?value defaults['deviceParams]
      ?callback "gmIdMainDirty()")
    modelFiles = hiCreateStringField(?name 'modelFiles ?prompt "Model files"
      ?value defaults['modelFiles] ?editable t ?callback "gmIdMainModelFilesChanged()")
    spectreCommand = gmIdMainSpectreField()
    spectreMode = hiCreateCyclicField(?name 'spectreMode ?prompt "Spectre mode"
      ?choices gmIdSpModeChoices() ?value defaults['spectreMode] ?callback "gmIdMainDirty()")
    ; Advanced options: a disclosure triangle and its title button, or a
    ; check box where there is no triangle
    advanced = gmIdMainAdvancedField()
    advancedOptions = car(advanced)
    advancedRow = if(cadr(advanced) then
                    list(list(advancedOptions 14:376 24:24)
                         list(gmIdMainAdvancedTitle() 40:374 170:28))
                  else
                    list(list(advancedOptions 14:375 300:26)))
    summaryField = gmIdMainString('summaryField "Plan" "Press Validate to check the plan." nil)
    validateButton = hiCreateButton(?name 'validateButton ?buttonText "Validate" ?callback "gmIdMainValidate()")
    runButton = hiCreateButton(?name 'runButton ?buttonText "Build and run" ?callback "gmIdMainRun()")
    stopButton = hiCreateButton(?name 'stopButton ?buttonText "Stop" ?callback "gmIdMainStop()")
    dashboardButton = hiCreateButton(?name 'dashboardButton ?buttonText "Plot dashboard" ?callback "gmIdShowDashboard()")
    resetButton = hiCreateButton(?name 'resetButton ?buttonText "Reset to defaults..."
      ?callback "gmIdMainReset()")
    status = gmIdStatusCreate('statusField "Ready: Validate, then Build and run.")
    gmIdMainState['statusHtml] = cadr(status)
    gmIdMainState['statusHeight] = gmIdStatusHeight(3)
    ; The window is made with Advanced options open (closed, everything from
    ; the Plan down sits gmIdMainAdvancedRise() higher):
    ;   y   8 Devices frame         y 374 Advanced options title
    ;   y 108 Run frame             y 406 Advanced options frame
    ;   y 174 Bias and sizes frame  y 530 Plan
    ;   y 308 Drain-current sweep   y 566 buttons, y 608 status area
    foreach(frame list(gmIdUiFrame('devicesFrame "Devices" 8 92)
                       gmIdUiFrame('runFrame "Run" 108 58)
                       gmIdUiFrame('biasFrame "Bias and sizes" 174 126)
                       gmIdUiFrame('sweepFrame "Drain-current sweep" 308 58)
                       gmIdUiFrame('advancedFrame nil 406 116))
      when(frame fields = cons(frame fields)))
    fields = append(reverse(fields) append(advancedRow list(
      list(pdkLibrary      22:30  428:28 125) list(targetLibrary  465:30  428:28 125)
      list(nmosCell        22:64  428:28 125) list(pmosCell       465:64  428:28 125)
      list(runTag          22:130 318:28 125) list(newNameButton  348:129 102:30)
      list(resultsFolder  465:130 428:28 125)
      list(vdd             22:196 280:28 125) list(vbsN           317:196 280:28 125)
      list(vbsP           612:196 281:28 125)
      list(widths          22:230 871:28 125)
      list(lengthGroups    22:264 871:28 125)
      list(sweepStart      22:330 280:28 125) list(sweepStop      317:330 280:28 125)
      list(stepKind       612:330 170:28 0)   list(sweepStep      787:330 106:28 0)
      list(corner          22:418 428:28 125) list(deviceParams   465:418 428:28 125)
      list(modelFiles      22:452 871:28 125)
      list(spectreCommand  22:486 428:28 125) list(spectreMode    465:486 428:28 125)
      list(summaryField    10:530 895:28 137)
      list(validateButton  10:566 171:32)     list(runButton      191:566 171:32)
      list(stopButton     372:566 171:32)     list(dashboardButton 553:566 171:32)
      list(resetButton    734:566 171:32)
      list(car(status) list(10 608) list(895 gmIdMainState['statusHeight])))))
    gmIdMainState['advancedUp] = nil
    gmIdMainForm = hiCreateAppForm(?name gmIdMainFormName()
      ?formTitle "gm/Id Toolbox - Characterization"
      ?fields fields ?buttonLayout 'Close ?dontBlock t
      ?initialSize gmIdMainSize()
      ?minSize list(gmIdUiWidth() 608 - gmIdMainAdvancedRise() + gmIdMainState['statusHeight] + gmIdUiBottom()))
    gmIdMainState['formRevision] = gmIdToolboxRevision()
    ; not instantiated yet; the lower fields are in their low places
    gmIdMainState['instantiated] = nil
    ; the run name is chosen once the window (and its bench library) exists
    gmIdMainState['refreshing] = t
    unwindProtect(gmIdMainForm->runTag->value = gmIdMainNewTag() gmIdMainState['refreshing] = nil)
    ; the window's own Help button (bottom right) opens the user guide
    gmIdHelpAttach(gmIdMainForm 'gmIdHelpMainAction)
    gmIdMainButtons()
    gmIdMainForm
  )
)

; The window of a new session starts with the fields of the last one
; (settings.txt); a window replacing one of another version in this session
; takes that window's fields (newer still).
procedure(gmIdMainShow()
  let((carried restored)
    carried = gmIdMainRetireOldForm()
    unless(gmIdMainFormReady()
      gmIdMainCreateForm()
      restored = gmIdMainApply(gmIdMainSavedValues()) > 0
      when(restored
        printf("gmId app: fields restored from %s (your last session).
" gmIdSettingsPath()))
      gmIdMainApply(carried)
      ; Advanced options opens by itself when it holds a non-default value
      when(gmIdMainAdvancedInUse() && !gmIdMainAdvancedShown()
        gmIdMainState['refreshing] = t
        unwindProtect(gmIdMainSetOpen(gmIdMainForm->advancedOptions t)
          gmIdMainState['refreshing] = nil))
      gmIdMainRemember()
      cond(
        (gmIdMainState['status] nil)
        (restored
          gmIdMainState['status] = "Fields as you left them in your last session (kept in settings.txt). Validate, then Build and run."
          gmIdMainState['statusKind] = 'normal)
        (t
          gmIdMainState['status] = "Ready: Validate, then Build and run."
          gmIdMainState['statusKind] = 'normal)))
    gmIdMainRefreshChoices()
    ; place the Advanced options section before the window appears when the
    ; form can be instantiated first, and again once it is displayed
    unless(gmIdMainState['instantiated] || !isCallable('hiInstantiateForm)
      when(car(errset(hiInstantiateForm(gmIdMainForm) nil))
        gmIdMainState['instantiated] = t))
    gmIdMainAdvancedLayout()
    hiDisplayForm(gmIdMainForm)
    gmIdMainState['instantiated] = t
    gmIdMainAdvancedLayout()
    gmIdMainShowStatus()
    gmIdMainUpdate()
    gmIdMainSchedule()
    t
  )
)

; The menu in the CIW banner (in a session without an interactive CIW the
; windows open from the CIW commands).
unless(errset(gmIdToolboxInstallMenu() t)
  printf("gm/Id Toolbox: the banner menu could not be installed; use gmIdMainShow().
"))
