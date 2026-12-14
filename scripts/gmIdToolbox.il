; gmIdToolbox.il -- gm/Id Toolbox 2.0.0: the loader
; Copyright (c) 2026 Samarth Walse. All rights reserved.
; https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso
;
; Load this file once per Virtuoso session, by its absolute path:
;   in the CIW:   load("/home/<you>/cadence_designs/gmId_toolbox/scripts/gmIdToolbox.il")
;   in .cdsinit:  loadi("/home/<you>/cadence_designs/gmId_toolbox/scripts/gmIdToolbox.il")
; (loadi is load that prints an error in the CIW and goes on, so the lines
; after it in .cdsinit still run). To get only the menu at start-up, set
; gmIdToolboxNoWindow = t before that line.
; It loads the five files of the Toolbox in this order:
;   gmIdSupport.il  shared support: folders, typed numbers, window settings
;   gmIdModels.il   model files and process corners
;   gmIdDevices.il  device sizing and the bench schematic
;   gmIdEngine.il   the Spectre runs and their results
;   gmIdWindows.il  the windows and the "gm/Id Toolbox" menu
; writes what they print while loading to <toolbox>/load.log, adds the menu
; "gm/Id Toolbox" to the CIW and opens the Characterization window.
; <toolbox> is the folder that holds scripts/ (the folder you downloaded).
; Loading it again (after an update) replaces the windows; it is refused
; while a run, a bench build or a plot is in progress.

unless(boundp('gmIdLoaderState) && gmIdLoaderState
  gmIdLoaderState = makeTable('gmIdLoader nil))

; The folder of a file, as an absolute path ("scripts/x.il" is taken from
; the Virtuoso working directory).
procedure(gmIdLoadDirectory(filename)
  let((parts directories root piece)
    unless(stringp(filename) && filename != ""
      error("gm/Id Toolbox: the loader's own file name is unavailable; load gmIdToolbox.il by its absolute path.\n"))
    parts = parseString(filename "/")
    unless(parts error("gm/Id Toolbox: malformed file name %L.\n" filename))
    directories = reverse(cdr(reverse(parts)))
    root = if(pcreMatchp("^/" filename) then "" else getWorkingDir())
    foreach(piece directories root = strcat(root "/" piece))
    if(root == "" then "/" else root)
  )
)

procedure(gmIdLoaderFiles()
  list("gmIdSupport.il" "gmIdModels.il" "gmIdDevices.il" "gmIdEngine.il" "gmIdWindows.il")
)

; The "*Error* ..." text of the error errset caught last (errset.errset),
; or nil. (gmIdErrorText() of gmIdSupport.il, which may not be loaded yet.)
procedure(gmIdLoaderErrorText()
  let((name info data text)
    name = stringToSymbol("errset.errset")
    info = when(boundp(name) symeval(name))
    data = when(listp(info) && length(info) >= 5 nth(4 info))
    foreach(item cond((stringp(data) list(data)) (listp(data) data) (t nil))
      when(!text && stringp(item) text = item))
    text
  )
)

; Load one file; what it prints goes to logPort. Returns errset's outcome.
; An error is printed in the CIW and written to logPort too.
procedure(gmIdLoadOne(path logPort)
  let((outcome text)
    if(logPort then
      let((poport)
        poport = logPort
        fprintf(logPort "\n----- %s -----\n" path)
        outcome = errset(load(path) t))
      unless(outcome
        text = gmIdLoaderErrorText()
        fprintf(logPort "\n%s\n" if(text then text else "*Error* (see the CIW)")))
    else
      outcome = errset(load(path) t))
    outcome
  )
)

; Everything happens in this one call, the file's last form: an error stops
; it under load() and loadi() alike (loadi goes on with the next form only).
procedure(gmIdLoad(scripts @optional (showForm t))
  let((files filename path outcome folder logPath logPort failed spectre)
    when((boundp('gmIdSpState) && gmIdSpState && gmIdSpState['active]) ||
         (boundp('gmIdGpState) && gmIdGpState && gmIdGpState['busy]) ||
         (boundp('gmIdBdState) && gmIdBdState && gmIdBdState['busy]) ||
         (boundp('gmIdMainState) && gmIdMainState && gmIdMainState['busy])
      error("gm/Id Toolbox: a run, bench build or plot is in progress; wait for it to finish (or gmIdStopRun()) before loading again.\n"))
    unless(stringp(scripts) && isDir(scripts)
      error("gm/Id Toolbox: the scripts folder %L cannot be read.\n" scripts))
    files = gmIdLoaderFiles()
    foreach(filename files
      path = strcat(scripts "/" filename)
      unless(isFile(path)
        gmIdLoaderState['status] = "MISSING_FILE"
        error("gm/Id Toolbox: %L is missing. Download the complete gm/Id Toolbox again.\n" path)))
    folder = gmIdLoadDirectory(scripts)
    gmIdLoaderState['scripts] = scripts
    gmIdLoaderState['folder] = folder
    gmIdLoaderState['status] = "LOADING"
    logPath = strcat(folder "/load.log")
    logPort = outfile(logPath)
    unwindProtect(
      progn(
        when(logPort fprintf(logPort "gm/Id Toolbox load log, %s\n" getCurrentTime()))
        foreach(filename files
          unless(failed
            path = strcat(scripts "/" filename)
            outcome = gmIdLoadOne(path logPort)
            unless(outcome failed = path))))
      when(logPort close(logPort)))
    when(failed
      gmIdLoaderState['status] = "LOAD_FAILED"
      gmIdLoaderState['failedFile] = failed
      error("gm/Id Toolbox: loading stopped at %L. The error is printed above%s.\n" failed
        if(logPort then sprintf(nil " and at the end of %s" logPath) else "")))
    gmIdLoaderState['status] = "READY"
    printf("gm/Id Toolbox %s READY. Folder %s (runs/, settings.txt, load.log).\n"
      gmIdToolboxRevision() folder)
    printf("gm/Id Toolbox: windows and user guide in the CIW menu gm/Id Toolbox; the guide also opens with each window's Help button or gmIdHelp().\n")
    spectre = errset(gmIdSpFindExecutable("spectre") nil)
    if(spectre && car(spectre) then
      printf("gm/Id Toolbox: Spectre found: %s\n" car(spectre))
    else
      printf("gm/Id Toolbox: WARNING: 'spectre' is not in Virtuoso's PATH. Type its absolute path in Advanced options > Spectre program.\n"))
    when(showForm && !(boundp('gmIdToolboxNoWindow) && gmIdToolboxNoWindow)
      gmIdMainShow())
    t
  )
)

gmIdLoad(gmIdLoadDirectory(get_filename(piport)))
