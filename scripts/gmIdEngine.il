; gmIdEngine.il -- gm/Id Toolbox 2.0.0: the simulation engine
; Copyright (c) 2026 Samarth Walse. All rights reserved.
; https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso
;
; Loaded by gmIdToolbox.il after gmIdDevices.il. Runs Spectre directly (no
; ADE, no maestro) on the bench cells gmIdDevices.il builds, and reads,
; checks and keeps the results. Sections:
;   1. Sweep checks: the netlist and the input deck of a job, PSF access
;   2. Quantities: the X/Y metrics (gm/Id, gm/gds, ...) of one device
;   3. Vector engine: the current grid and the DR waveforms of a result
;   4. Backend: runs (batches of W/L jobs), the Spectre jobs and their
;      timers, result files and manifests, the CIW commands gmIdRunStatus(),
;      gmIdStopRun(), gmIdAbortRun(), gmIdResumeRun(), gmIdLoadRun(),
;      gmIdReloadResults(), gmIdDeleteRun(), gmIdListResults(),
;      gmIdPlotResult(), gmIdExportCsv(), gmIdGoldenCheck(), gmIdFindSpectre()
; Standard C-style SKILL; developed and tested on Virtuoso IC25.1.

; ===========================================================================
; 1. Sweep checks
; ===========================================================================

procedure(gmIdSwSourceKey(lcv)
  unless(listp(lcv) && length(lcv) == 3 && stringp(car(lcv)) &&
         stringp(cadr(lcv)) && caddr(lcv) == "schematic"
    error("gmId sweep: expected a source (library cell schematic) LCV, found %L.\n" lcv))
  sprintf(nil "%s/%s/%s" car(lcv) cadr(lcv) caddr(lcv))
)

procedure(gmIdSwReal(value context)
  unless(numberp(value) && value == value && abs(value) < 1.0e100
    error("gmId sweep: missing/nonfinite real value for %s: %L.\n" context value))
  value
)

procedure(gmIdSwNear(actual expected relative absolute)
  abs(actual - expected) <= absolute + relative * abs(expected)
)

procedure(gmIdSwParameters(tokens offset context)
  let((tail params key)
    params = makeTable('gmIdSwStatementParams nil)
    tail = nthcdr(offset tokens)
    while(tail
      unless(cdr(tail)
        error("gmId sweep: unsupported parameter syntax on %s: %L.\n" context tail))
      key = car(tail)
      when(params[key]
        error("gmId sweep: duplicate parameter %s.%s.\n" context key))
      params[key] = cadr(tail)
      tail = cddr(tail))
    params
  )
)

procedure(gmIdSwSaveInclude(directory)
  let((path port name)
    path = strcat(directory "/gmId_sweep_save.scs")
    when(isFile(path) || isDir(path)
      error("gmId sweep: owned save file already exists.\n"))
    unwindProtect(
      progn(
        port = outfile(path)
        unless(port error("gmId sweep: cannot write owned Spectre save include.\n"))
        fprintf(port "// gmId first-pair sweep: selected operating-point waveforms\n")
        fprintf(port "simulator lang=spectre\n")
        foreach(name list("M0" "M1")
          fprintf(port "save %s:ids %s:gm %s:gds %s:cgg %s:vgs %s:vds %s:vbs %s:vth %s:vdsat\n"
            name name name name name name name name name))
        path
      )
      when(port close(port))
    )
  )
)

; Check all seven core statements. MOS/voltage-source values remain numeric;
; only the two current-source DC tokens must exactly equal the shared Idc.
procedure(gmIdSwCheckCircuit(path expected)
  let((found name record tokens n i nodes params row value)
    found = gmIdNlRead(path expected)
    foreach(name list("M0" "M1" "V1" "V0" "V2" "I0" "I1")
      unless(found[name] error("gmId sweep: missing circuit statement %s.\n" name))
      printf("  RAW %s\n" cadr(found[name]))
      tokens = car(found[name])
      record = expected[name]
      n = length(record['nodes])
      nodes = nil
      for(i 1 n nodes = cons(nth(i tokens) nodes))
      unless(equal(reverse(nodes) record['nodes]) &&
             nth(n + 1 tokens) == record['model]
        error("gmId sweep: circuit nodes/model changed on %s.\n" name))
      params = gmIdSwParameters(tokens n + 2 name)
      when(record['model] == "vsource" || record['model] == "isource"
        unless(params["type"] == "dc"
          error("gmId sweep: source %s is not type=dc.\n" name)))
      foreach(row record['parameters]
        value = params[car(row)]
        unless(value error("gmId sweep: missing netlist parameter %s.%s.\n" name car(row)))
        if(member(name list("I0" "I1")) then
          unless(value == "Idc"
            error("gmId sweep: %s.dc must equal Idc; actual=%L.\n" name value))
        else
          unless(gmIdGeoCloseNumber(gmIdGeoNumber(value name) cadr(row))
            error("gmId sweep: changed netlist value on %s.%s.\n" name car(row)))))
      printf("  SWEEP_CIRCUIT_STATEMENT_PASS=%s\n" name))
    printf("  RESULT=SWEEP_CIRCUIT_NETLIST_PASS; both currents share Idc.\n")
    path
  )
)

; Verify generated analysis, design-variable value, temperature and the owned
; save include before submitting. Fixed paths only; no directory recursion.
procedure(gmIdSwCheckInput(directory record)
  let((path candidate probe found tokens params key value port line quoted includeSeen)
    foreach(candidate list(strcat(directory "/netlist/input.scs")
                           strcat(directory "/input.scs"))
      unless(path
        candidate = gmIdNlResolvePath(candidate)
        when(candidate && isFile(candidate) && gmIdNlInside(candidate directory)
          path = candidate)))
    unless(path error("gmId sweep: composed input.scs not found in %L.\n" directory))
    probe = makeTable('gmIdSwInputStatements nil)
    probe["dc"] = t
    probe["parameters"] = t
    probe["simulatorOptions"] = t
    found = gmIdNlRead(path probe)
    unless(found["dc"] && found["parameters"] && found["simulatorOptions"]
      error("gmId sweep: composed input lacks dc/parameters/simulatorOptions.\n"))
    printf("  RAW_ANALYSIS %s\n" cadr(found["dc"]))
    tokens = car(found["dc"])
    unless(cadr(tokens) == "dc" error("gmId sweep: unexpected dc analysis type.\n"))
    params = gmIdSwParameters(tokens 2 "dc")
    unless(params["param"] == "Idc" && null(params["dev"]) && null(params["mod"])
      error("gmId sweep: generated dc must sweep design parameter Idc.\n"))
    foreach(key list("start" "stop" "step")
      value = gmIdGeoNumber(params[key] key)
      unless(gmIdGeoCloseNumber(value record[concat(key)])
        error("gmId sweep: generated dc.%s differs from bounded smoke range.\n" key)))
    params = gmIdSwParameters(car(found["parameters"]) 1 "parameters")
    unless(gmIdGeoCloseNumber(gmIdGeoNumber(params["Idc"] "Idc") record['start])
      error("gmId sweep: generated Idc initial value differs.\n"))
    params = gmIdSwParameters(car(found["simulatorOptions"]) 2 "simulatorOptions")
    unless(gmIdGeoCloseNumber(gmIdGeoNumber(params["temp"] "temperature") 27.0)
      error("gmId sweep: generated temperature must be 27 C.\n"))
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId sweep: cannot read composed input.scs.\n"))
        while(gets(line port)
          when(pcreMatchp("^[ \t]*include[ \t]" line)
            ; Split on double quotes only: preserve spaces and punctuation
            ; within the filename. Compare the actual include argument, not
            ; an occurrence elsewhere in a comment or a longer filename.
            quoted = parseString(line "\"")
            when(length(quoted) >= 2 && cadr(quoted) == record['saveInclude]
              includeSeen = t))))
      when(port close(port)))
    unless(includeSeen
      error("gmId sweep: generated input does not include the owned OP save file.\n"))
    printf("  SWEEP_INPUT_PASS=%L; 10 points, 27 C, explicit swept OP saves.\n" path)
    path
  )
)

procedure(gmIdSwTryWave(directory resultName signal)
  let((attempt data)
    attempt = errset(getData(signal ?result resultName ?resultsDir directory) nil)
    when(attempt
      data = car(attempt)
      when(data && drIsWaveform(data) &&
           drVectorLength(drGetWaveformYVec(data)) > 1
        data))
  )
)

procedure(gmIdSwDataContext(location)
  let((root child directories directory resultName prefix context m0 m1)
    root = gmIdNlResolvePath(location)
    unless(root && isDir(root)
      error("gmId sweep: owned RDB reported unreadable result directory %L.\n" location))
    child = gmIdNlResolvePath(strcat(root "/psf"))
    when(child && isDir(child) && gmIdNlInside(child root)
      directories = list(child))
    directories = append(directories list(root))
    foreach(directory directories
      foreach(resultName list("dc" "dc-dc")
        foreach(prefix list("" "/")
          unless(context
            m0 = gmIdSwTryWave(directory resultName strcat(prefix "M0:gm"))
            m1 = gmIdSwTryWave(directory resultName strcat(prefix "M1:gm"))
            when(m0 && m1
              context = makeTable('gmIdSwPsfContext nil)
              context['directory] = directory
              context['resultName] = resultName
              context['prefix] = prefix)))))
    unless(context
      error("gmId sweep: no swept gm waveforms for BOTH devices. Check Spectre log/save include; scalar dcOpInfo is not a sweep.\n"))
    context
  )
)

; ===========================================================================
; 2. Quantities
; ===========================================================================

procedure(gmIdXyMetric(device spec)
  let((field wave)
    if(caddr(spec) == 'derived then
      wave = device[cadddr(spec)]
    else
      field = device['fields][cadddr(spec)]
      when(field wave = field['waveform]))
    unless(wave && drIsWaveform(wave)
      error("gmId XY: missing leaf waveform for %L.%s.\n"
        device['instance] car(spec)))
    unless(drGetWaveformYVec(wave)->units == cadr(spec)
      error("gmId XY: unexpected cached metric units for %L.%s.\n"
        device['instance] car(spec)))
    wave
  )
)

; ===========================================================================
; 3. Vector engine
; ===========================================================================

; Sample i of the swept current. Linear grids: exactly start + i*step.
; Log grids: start * 10^(i/N); the deck lists these same doubles.
procedure(gmIdVeCurrent(record i)
  if(record['gridType] == "log" then
    record['start] * 10.0 ** (1.0 * i / record['pointsPerDecade])
  else
    record['start] + i * record['step])
)

procedure(gmIdVeCount(record)
  unless(fixp(record['pointCount]) && record['pointCount] >= 2 &&
         record['pointCount] <= 100000
    error("gmId vectors: require 2..100000 waveform samples.\n"))
  record['pointCount]
)

procedure(gmIdVeWave(xVec yVec name units)
  let((wave)
    xVec->name = "Idc"
    xVec->units = "A"
    yVec->name = name
    yVec->units = units
    wave = drCreateWaveform(xVec yVec)
    unless(wave error("gmId vectors: waveform construction failed for %s.\n" name))
    wave
  )
)

; At the first sample, a wrong current sign or size usually means a
; cell of the other channel type, or wrong model files. The hint, or "".
procedure(gmIdVeHint(record instance sample)
  let((cell channel)
    cell = if(instance == "M0" then record['nmosCell] else record['pmosCell])
    channel = if(instance == "M0" then "an n" else "a p")
    if(sample == 0 && stringp(cell) then
      sprintf(nil " (at the first sample: check that %s is %s-channel device, and the model files and section)"
        cell channel)
    else
      "")
  )
)

procedure(gmIdVeReject(record instance sample reason actual expected)
  let((failure)
    failure = makeTable('gmIdRejectedSweepSample nil)
    failure['instance] = instance
    failure['sample] = sample + 1
    failure['current] = gmIdVeCurrent(record sample)
    failure['reason] = reason
    failure['actual] = actual
    failure['expected] = expected
    record['sampleFailure] = failure
    error("gmId vectors: %s sample %d, Idc=%g A: %s; actual=%g expected=%g%s.\n"
      instance sample + 1 failure['current] reason actual expected
      if(member(reason list("current sign" "gm not positive" "gds not positive"
                            "cgg not positive" "drain-current magnitude"
                            "gate/drain voltage polarity"))
        then gmIdVeHint(record instance sample) else ""))
  )
)

procedure(gmIdSwField(context instance name units record)
  let((aliases alias signal source sx sy newX newY audit n i x y expected field
       xContext yContext)
    n = gmIdVeCount(record)
    aliases = if(name == "id" then list("ids" "id") else list(name))
    foreach(alias aliases
      unless(source
        signal = strcat(context['prefix] instance ":" alias)
        source = gmIdSwTryWave(context['directory] context['resultName] signal)))
    ; Say where to look when Spectre saved no such signal: a
    ; model that is a (non-inline) subcircuit keeps its transistor's
    ; operating point inside it; some models name a quantity differently
    unless(source
      error("gmId vectors: missing swept %s.%s: the results have no %s:%s. Either the device's model is a subcircuit that keeps its transistor inside (not an inline subcircuit), or the model has no operating-point value %s. To report it, attach this W/L's psf/spectre.out and the device report (gmIdDeviceReport) to an issue on the Toolbox's GitHub page.\n"
        instance name instance name name))
    sx = drGetWaveformXVec(source)
    sy = drGetWaveformYVec(source)
    unless(drVectorLength(sx) == n && drVectorLength(sy) == n
      error("gmId vectors: %s.%s requires %d X/Y samples; got %d/%d.\n"
        instance name n drVectorLength(sx) drVectorLength(sy)))
    newX = drCreateVec('double n)
    newY = drCreateVec('double n)
    audit = drCreateVec('double n)
    xContext = strcat(instance "." name ".X")
    yContext = strcat(instance "." name ".Y")
    for(i 0 n - 1
      x = gmIdSwReal(drGetElem(sx i) xContext)
      y = gmIdSwReal(drGetElem(sy i) yContext)
      expected = gmIdVeCurrent(record i)
      unless(gmIdSwNear(x expected 1.0e-8 1.0e-15)
        error("gmId vectors: grid mismatch at %s.%s[%d]: %g versus %g A.\n"
          instance name i x expected))
      drSetElem(newX i x)
      drSetElem(newY i y)
      drSetElem(audit i y))
    field = makeTable('gmIdVectorField nil)
    field['signal] = signal
    field['units] = units
    field['storage] = "INDEPENDENT_DR_AUDIT_V1"
    field['auditVector] = audit
    field['waveform] = gmIdVeWave(newX newY strcat(instance "." name) units)
    field
  )
)

procedure(gmIdSwDevice(context instance record polarity bodyBias)
  let((device fields vectors row name n i current id gm gds cgg vgs vds vbs
       idsAbs currentError maxError x a b c gmIds gains densities aboveVdd
       tolerance lostFrom lostVgs lostIds lostMax lost previousIds failure
       voltageTolerance invalidFrom invalidVgs)
    n = gmIdVeCount(record)
    device = makeTable('gmIdVectorDevice nil)
    device['instance] = instance
    fields = makeTable('gmIdVectorFields nil)
    vectors = makeTable('gmIdVectorValues nil)
    device['fields] = fields
    foreach(row list(list("id" "A") list("gm" "S") list("gds" "S")
                     list("cgg" "F") list("vgs" "V") list("vds" "V")
                     list("vbs" "V") list("vth" "V") list("vdsat" "V"))
      name = car(row)
      fields[name] = gmIdSwField(context instance name cadr(row) record)
      vectors[name] = drGetWaveformYVec(fields[name]['waveform]))
    x = drCreateVec('double n)
    gmIds = drCreateVec('double n)
    gains = drCreateVec('double n)
    densities = drCreateVec('double n)
    maxError = 0.0
    lostMax = 0.0
    for(i 0 n - 1
      current = gmIdVeCurrent(record i)
      id = drGetElem(vectors["id"] i)
      gm = drGetElem(vectors["gm"] i)
      gds = drGetElem(vectors["gds"] i)
      cgg = drGetElem(vectors["cgg"] i)
      vgs = drGetElem(vectors["vgs"] i)
      vds = drGetElem(vectors["vds"] i)
      vbs = drGetElem(vectors["vbs"] i)
      idsAbs = abs(id)
      failure = nil
      ; After the end of the valid data nothing more is checked
      unless(fixp(invalidFrom)
        ; Each positivity check on its own, with its value
        cond(
          (polarity * id <= 0.0 failure = list(i "current sign" id polarity * current))
          (gm <= 0.0 failure = list(i "gm not positive" gm 0.0))
          (gds <= 0.0 failure = list(i "gds not positive" gds 0.0))
          (cgg <= 0.0 failure = list(i "cgg not positive" cgg 0.0)))
        unless(failure
          currentError = abs(idsAbs - current)
          tolerance = 1.0e-11 + 0.01 * current
          cond(
            (currentError <= tolerance && !fixp(lostFrom)
              maxError = max(maxError currentError))
            (currentError > tolerance && idsAbs < current && i > 0 &&
             idsAbs >= 0.5 * current && idsAbs > previousIds
              ; Current lost to the gate or bulk at the top of the sweep
              unless(fixp(lostFrom)
                lostFrom = i
                lostVgs = vgs
                lostIds = idsAbs)
              lost = (current - idsAbs) / current
              when(lost > lostMax lostMax = lost))
            (currentError <= tolerance
              ; back within 1% after a deficit: that deficit was no lost current
              failure = list(lostFrom "drain-current magnitude" lostIds
                          gmIdVeCurrent(record lostFrom)))
            (t
              ; at the first sample, above Idc, ids falling, or half of Idc lost
              failure = list(i "drain-current magnitude" idsAbs current)))
          previousIds = idsAbs)
        ; Id times a model's series resistance (RF subcircuits) or gate
        ; current times its gate resistance separate the inner transistor's
        ; Vds from Vgs, and its bulk from the applied body bias
        voltageTolerance = if(i == 0 then 1.0e-3 else 1.0e-3 + 0.05 * abs(vgs))
        unless(failure || abs(vds - vgs) <= voltageTolerance
          failure = list(i "diode connection: Vds=Vgs" vds vgs))
        unless(failure || abs(vbs - bodyBias) <= voltageTolerance
          failure = list(i "body bias" vbs bodyBias))
        unless(failure || (polarity * vgs > 0.0 && polarity * vds > 0.0)
          failure = list(i "gate/drain voltage polarity" polarity * vgs 0.0))
        when(failure
          if(i > 0 && abs(vgs) > record['vdd] + 1.0e-3 then
            ; Beyond |Vgs| = VDD: the end of the valid data, not a failure
            invalidFrom = car(failure)
            invalidVgs = drGetElem(vectors["vgs"] invalidFrom)
            device['invalidFrom] = invalidFrom
            device['invalidCurrent] = gmIdVeCurrent(record invalidFrom)
            device['invalidReason] = cadr(failure)
            device['invalidActual] = caddr(failure)
            device['invalidExpected] = cadddr(failure)
            device['invalidVgs] = invalidVgs
            when(fixp(lostFrom) && lostFrom >= invalidFrom lostFrom = nil)
          else
            gmIdVeReject(record instance car(failure) cadr(failure) caddr(failure)
              cadddr(failure)))))
      when(abs(vgs) > record['vdd] + 1.0e-3 && !fixp(aboveVdd)
        aboveVdd = i)
      ; derived values of every sample (beyond the valid data too: raw data
      ; are never replaced), as long as they are finite
      unless(idsAbs > 0.0 && gds != 0.0
        gmIdVeReject(record instance i
          if(idsAbs > 0.0 then "gds exactly zero" else "drain current exactly zero")
          if(idsAbs > 0.0 then gds else id) 0.0))
      a = gmIdSwReal(gm / idsAbs "gm/abs(Id)")
      b = gmIdSwReal(gm / gds "gm/gds")
      c = gmIdSwReal(idsAbs / car(record['geometry]) "abs(Id)/W")
      drSetElem(x i current)
      drSetElem(gmIds i a)
      drSetElem(gains i b)
      drSetElem(densities i c))
    device['gmOverId] = gmIdVeWave(x gmIds strcat(instance ".gmOverId") "1/V")
    device['gmOverGds] = gmIdVeWave(x gains strcat(instance ".gmOverGds") "")
    device['idOverW] = gmIdVeWave(x densities strcat(instance ".idOverW") "A/m")
    device['maxCurrentError] = maxError
    device['vdd] = record['vdd]
    when(fixp(lostFrom)
      device['currentLostFrom] = lostFrom
      device['currentLostCurrent] = gmIdVeCurrent(record lostFrom)
      device['currentLostMax] = lostMax
      device['currentLostVgs] = lostVgs
      printf("  NOTE: %s channel current ids is below the forced Idc from Idc=%g A (sample %d of %d, Vgs=%g V, ids=%g A) on, by up to %.3g%%: at this bias part of Idc flows through the gate or bulk (gate tunnelling, impact ionization). Those samples are kept; gm/Id and Id/W use ids.\n"
        instance device['currentLostCurrent] lostFrom + 1 n lostVgs lostIds 100.0 * lostMax))
    when(fixp(aboveVdd)
      device['aboveVddFrom] = aboveVdd
      device['aboveVddCurrent] = gmIdVeCurrent(record aboveVdd)
      printf("  NOTE: %s |Vgs| exceeds VDD=%g V from Idc=%g A (sample %d of %d); those samples are kept.\n"
        instance record['vdd] device['aboveVddCurrent] aboveVdd + 1 n))
    when(fixp(invalidFrom)
      printf("  NOTE: %s leaves the model's valid range beyond |Vgs| = VDD=%g V: from Idc=%g A (sample %d of %d, Vgs=%g V) %s (actual=%g expected=%g). The samples stay in the data; the plots and the CSV export stop before them.\n"
        instance record['vdd] device['invalidCurrent] invalidFrom + 1 n invalidVgs
        device['invalidReason] device['invalidActual] device['invalidExpected]))
    printf("  VECTOR_DEVICE_PASS=%s POINTS=%d VALID=%d MAX_CURRENT_ERROR=%g A; signs and bias checks retained.\n"
      instance n if(fixp(invalidFrom) then invalidFrom else n) maxError)
    device
  )
)

procedure(gmIdSwCacheCheck(result)
  let((instance device row field wave x y audit tail n i actual expected
       vectors name derived id gm gds)
    n = gmIdVeCount(result)
    foreach(instance list('M0 'M1)
      device = result[instance]
      unless(device && device['fields] error("gmId vectors: missing device cache %L.\n" instance))
      vectors = makeTable('gmIdCheckedCacheVectors nil)
      foreach(row list(list("id" "A") list("gm" "S") list("gds" "S")
                       list("cgg" "F") list("vgs" "V") list("vds" "V")
                       list("vbs" "V") list("vth" "V") list("vdsat" "V"))
        name = car(row)
        field = device['fields][name]
        unless(field && drIsWaveform(field['waveform])
          error("gmId vectors: missing raw cache %L.%s.\n" instance name))
        wave = field['waveform]
        x = drGetWaveformXVec(wave)
        y = drGetWaveformYVec(wave)
        unless(drVectorLength(x) == n && drVectorLength(y) == n &&
               x->units == "A" && y->units == cadr(row) && field['units] == cadr(row)
          error("gmId vectors: cached raw count/units changed on %L.%s.\n" instance name))
        audit = nil
        tail = nil
        if(field['storage] == "INDEPENDENT_DR_AUDIT_V1" then
          audit = field['auditVector]
          unless(audit && drVectorLength(audit) == n && !eq(audit y)
            error("gmId vectors: independent raw audit missing on %L.%s.\n" instance name))
        else
          tail = field['values]
          unless(listp(tail) && length(tail) == n
            error("gmId vectors: legacy raw audit missing on %L.%s.\n" instance name)))
        for(i 0 n - 1
          actual = gmIdSwReal(drGetElem(y i) "cached raw Y")
          expected = if(audit then drGetElem(audit i) else car(tail))
          unless(actual == expected
            error("gmId vectors: raw audit differs on %L.%s[%d].\n" instance name i))
          unless(gmIdSwNear(drGetElem(x i) gmIdVeCurrent(result i) 1.0e-8 1.0e-15)
            error("gmId vectors: cached raw grid differs on %L.%s[%d].\n" instance name i))
          unless(audit tail = cdr(tail)))
        vectors[name] = y)
      foreach(row list(list('gmOverId "1/V") list('gmOverGds "") list('idOverW "A/m"))
        name = car(row)
        wave = device[name]
        unless(drIsWaveform(wave) error("gmId vectors: missing derived cache %L.%L.\n" instance name))
        x = drGetWaveformXVec(wave)
        y = drGetWaveformYVec(wave)
        unless(drVectorLength(x) == n && drVectorLength(y) == n &&
               x->units == "A" && y->units == cadr(row)
          error("gmId vectors: cached derived count/units changed on %L.%L.\n" instance name))
        for(i 0 n - 1
          id = abs(drGetElem(vectors["id"] i))
          gm = drGetElem(vectors["gm"] i)
          gds = drGetElem(vectors["gds"] i)
          ; Beyond the valid data (invalidFrom) only nonzero denominators
          unless(id > 0.0 && gds != 0.0 &&
                 ((fixp(device['invalidFrom]) && i >= device['invalidFrom]) ||
                  (gm > 0.0 && gds > 0.0))
            error("gmId vectors: cached denominator changed.\n"))
          expected = case(name
            (gmOverId gm / id) (gmOverGds gm / gds)
            (idOverW id / car(result['geometry])))
          actual = gmIdSwReal(drGetElem(y i) "cached derived Y")
          unless(gmIdSwNear(actual expected 1.0e-12 1.0e-15) &&
                 gmIdSwNear(drGetElem(x i) gmIdVeCurrent(result i) 1.0e-8 1.0e-15)
            error("gmId vectors: derived value/grid differs on %L.%L[%d].\n" instance name i)))))
    t
  )
)

procedure(gmIdXyPair(result deviceKey xSpec ySpec)
  let((device xMetric yMetric xSweep ySweep xData yData n i sx sy expected
       xv yv previous direction stepDirection nonmonotonic duplicates
       newX newY wave trace)
    n = gmIdVeCount(result)
    device = result[deviceKey]
    unless(device error("gmId XY: missing cached device %L.\n" deviceKey))
    xMetric = gmIdXyMetric(device xSpec)
    yMetric = gmIdXyMetric(device ySpec)
    xSweep = drGetWaveformXVec(xMetric)
    ySweep = drGetWaveformXVec(yMetric)
    xData = drGetWaveformYVec(xMetric)
    yData = drGetWaveformYVec(yMetric)
    unless(drVectorLength(xSweep) == n && drVectorLength(ySweep) == n &&
           drVectorLength(xData) == n && drVectorLength(yData) == n &&
           xSweep->units == "A" && ySweep->units == "A"
      error("gmId XY: incompatible counts/grid units on %L.\n" deviceKey))
    newX = drCreateVec('double n)
    newY = drCreateVec('double n)
    for(i 0 n - 1
      sx = gmIdSwReal(drGetElem(xSweep i) "X metric sweep")
      sy = gmIdSwReal(drGetElem(ySweep i) "Y metric sweep")
      expected = gmIdVeCurrent(result i)
      unless(gmIdSwNear(sx expected 1.0e-8 1.0e-15) &&
             gmIdSwNear(sy expected 1.0e-8 1.0e-15) && gmIdSwNear(sx sy 1.0e-8 1.0e-15)
        error("gmId XY: mismatched original grid on %L[%d].\n" deviceKey i))
      xv = gmIdSwReal(drGetElem(xData i) "selected X")
      yv = gmIdSwReal(drGetElem(yData i) "selected Y")
      when(i > 0
        if(xv == previous then duplicates = t
        else
          stepDirection = if(xv > previous then "INCREASING" else "DECREASING")
          if(direction then when(direction != stepDirection nonmonotonic = t)
          else direction = stepDirection)))
      previous = xv
      drSetElem(newX i xv)
      drSetElem(newY i yv))
    newX->name = car(xSpec)
    newX->units = cadr(xSpec)
    newY->name = car(ySpec)
    newY->units = cadr(ySpec)
    wave = drCreateWaveform(newX newY)
    unless(wave && drVectorLength(drGetWaveformXVec(wave)) == n &&
           drVectorLength(drGetWaveformYVec(wave)) == n &&
           drGetWaveformXVec(wave)->name == car(xSpec) &&
           drGetWaveformXVec(wave)->units == cadr(xSpec) &&
           drGetWaveformYVec(wave)->name == car(ySpec) &&
           drGetWaveformYVec(wave)->units == cadr(ySpec)
      error("gmId XY: constructed XY metadata/count differs on %L.\n" deviceKey))
    putpropq(wave "joined" plotStyle)
    for(i 0 n - 1
      unless(drGetElem(newX i) == drGetElem(xData i) &&
             drGetElem(newY i) == drGetElem(yData i)
        error("gmId XY: constructed pairing differs on %L[%d].\n" deviceKey i)))
    trace = makeTable('gmIdVectorXyTrace nil)
    trace['device] = deviceKey
    trace['waveform] = wave
    trace['sampleStorage] = "DR_VECTORS"
    trace['pointCount] = n
    trace['xOrder] = if(nonmonotonic then "NON_MONOTONIC" else
                       if(direction then direction else "CONSTANT"))
    trace['duplicateX] = duplicates
    printf("  XY_VECTOR_PASS=%L POINTS=%d X_ORDER=%s DUPLICATE_X=%L\n"
      deviceKey n trace['xOrder] duplicates)
    printf("    FIRST_PAIR X=%g Y=%g; LAST_PAIR X=%g Y=%g\n"
      drGetElem(newX 0) drGetElem(newY 0) drGetElem(newX n - 1) drGetElem(newY n - 1))
    trace
  )
)

; ===========================================================================
; 4. Backend
; ===========================================================================

unless(boundp('gmIdSpState) gmIdSpState = makeTable('gmIdSpectreBackend nil))
unless(gmIdSpState['results] gmIdSpState['results] = makeTable('gmIdSpResultBank nil))
unless(gmIdSpState['runs] gmIdSpState['runs] = makeTable('gmIdSpRunsByTag nil))

; ---------------------------------------------------------------------------
; Spectre run mode
; ---------------------------------------------------------------------------
procedure(gmIdSpModeChoices() list("Same as ADE" "APS" "Spectre X (CX)" "Spectre (classic)"))

; ADE's simulator mode: envGetVal("spectre.turboOpts" "uniMode") is "APS"
; (ADE's default), "Spectre X" or "Spectre". nil when it cannot be read.
procedure(gmIdSpAdeMode()
  let((registered outcome value)
    registered = !isCallable('envIsVal) ||
      car(errset(envIsVal("spectre.turboOpts" "uniMode") nil))
    when(registered
      outcome = errset(envGetVal("spectre.turboOpts" "uniMode") nil)
      value = when(outcome car(outcome)))
    when(stringp(value) && value != "" value)
  )
)

; Returns list(modeName flag source); flag is "" or one Spectre option.
procedure(gmIdSpResolveMode(choice)
  let((ade)
    cond(
      ((!choice || choice == "Same as ADE")
        ade = gmIdSpAdeMode()
        cond(
          ((ade == "APS") list("APS" "+aps" "same as ADE (uniMode APS)"))
          ((stringp(ade) && pcreMatchp("^Spectre X" ade))
            list("Spectre X (CX)" "+preset=cx" sprintf(nil "same as ADE (uniMode %s)" ade)))
          ((ade == "Spectre") list("Spectre (classic)" "" "same as ADE (uniMode Spectre)"))
          (ade list("APS" "+aps" sprintf(nil "ADE mode %L is not supported here; APS used" ade)))
          (t list("APS" "+aps" "ADE setting not readable; APS (ADE's default) used"))))
      ((choice == "APS") list("APS" "+aps" "chosen in the form"))
      ((choice == "Spectre X (CX)") list("Spectre X (CX)" "+preset=cx" "chosen in the form"))
      ((choice == "Spectre (classic)") list("Spectre (classic)" "" "chosen in the form"))
      (t error("gmId backend: unknown Spectre mode %L; use one of %L.\n" choice gmIdSpModeChoices())))
  )
)

procedure(gmIdSpFlagText(flag)
  if(stringp(flag) && flag != "" then strcat(" " flag) else "")
)

procedure(gmIdSpDependencies()
  unless(getd('gmIdBuildGeometryPair) && getd('gmIdModelPlanForConfig) &&
         isCallable('ipcBeginProcess) && isCallable('hiRegTimer)
    error("gmId backend: load the gm/Id Toolbox with gmIdToolbox.il (scripts folder) first.
"))
  t
)

; ---------------------------------------------------------------------------
; Small utilities
; ---------------------------------------------------------------------------

; Spectre/sweep numbers: enough digits to reproduce the exact double.
procedure(gmIdSpNum(value)
  sprintf(nil "%.16g" 1.0 * value)
)

; CDF-derived instance values: same precision the netlist checks accept.
procedure(gmIdSpParamText(value)
  sprintf(nil "%.12g" 1.0 * value)
)

; POSIX single-quote one literal argument; no user text becomes shell code.
procedure(gmIdSpShellQuote(value)
  let((quoted i character)
    unless(stringp(value) && value != "" && !pcreMatchp("[\r\n]" value)
      error("gmId backend: shell arguments must be nonempty single-line strings.\n"))
    quoted = "'"
    for(i 1 strlen(value)
      character = substring(value i 1)
      quoted = strcat(quoted if(character == "'" then "'\"'\"'" else character)))
    strcat(quoted "'")
  )
)

; Paths used on the ipcBeginProcess command line must not need quoting there.
procedure(gmIdSpSafePath(path context)
  unless(stringp(path) && pcreMatchp("^/[A-Za-z0-9_./+-]+$" path) && !pcreMatchp("[.][.]" path)
    error("gmId backend: %s must be an absolute path using only letters, digits and _ . / + - (no spaces): %L\n"
      context path))
  path
)

; Create every missing directory component of an absolute path.
procedure(gmIdSpMakeDirs(path)
  let((parts current part)
    gmIdSpSafePath(path "results folder")
    parts = parseString(path "/")
    current = ""
    foreach(part parts
      current = strcat(current "/" part)
      unless(isDir(current)
        when(isFile(current)
          error("gmId backend: %L exists as a file, not a folder.\n" current))
        unless(createDir(current)
          error("gmId backend: cannot create folder %L (check permissions/quota).\n" current))))
    isDir(path)
  )
)

; Default results folder: <toolbox>/runs.
procedure(gmIdSpDefaultRoot()
  strcat(gmIdToolboxFolder() "/runs")
)

; Two folder names for the same place (links resolved where they exist).
procedure(gmIdSpSameFolder(a b)
  let((ra rb)
    when(stringp(a) && stringp(b)
      ra = gmIdNlResolvePath(a)
      rb = gmIdNlResolvePath(b)
      unless(ra ra = a)
      unless(rb rb = b)
      ra == rb)
  )
)

; Results in memory that were read from `folder` point at their old place
; (CSV exports go beside the PSF data): forget them, so that they are read
; again from where they are now when they are needed.
procedure(gmIdSpForgetFolder(folder)
  let((prefix key result dropped)
    prefix = strcat(folder "/")
    dropped = 0
    foreach(key getq(gmIdSpState['results] ?)
      result = gmIdSpState['results][key]
      when(result && stringp(result['psfDirectory]) &&
           strlen(result['psfDirectory]) > strlen(prefix) &&
           substring(result['psfDirectory] 1 strlen(prefix)) == prefix
        remove(key gmIdSpState['results])
        dropped = dropped + 1))
    when(dropped > 0 gmIdSpState['lastResult] = nil)
    dropped
  )
)

; Return the canonical results folder, creating it when asked.
procedure(gmIdSpResolveRoot(root create)
  let((resolved)
    unless(stringp(root) && root != "" root = gmIdSpDefaultRoot())
    gmIdSpSafePath(root "results folder")
    when(create gmIdSpMakeDirs(root))
    resolved = gmIdNlResolvePath(root)
    when(resolved gmIdSpSafePath(resolved "resolved results folder"))
    resolved
  )
)

; W and L as the graphs show them: below
; 0.99 um in nm, otherwise in um, at most two decimals: "280 nm", "1.5 um".
; ASCII "um" (as the Python notebook): Virtuoso fonts and logs may lack the
; micro sign.
procedure(gmIdSpLength(value)
  if(value < 0.99e-6 then
    sprintf(nil "%g nm" round(value * 1.0e11) / 100.0)
  else
    sprintf(nil "%g um" round(value * 1.0e8) / 100.0))
)

; ---------------------------------------------------------------------------
; Runs, W/L folders, run configuration
; ---------------------------------------------------------------------------

; Folder-safe W/L token: 5e-6 -> "5u", 2.8e-7 -> "280n", 1.5e-6 -> "1p5u".
procedure(gmIdSpGeoToken(value)
  let((scaled suffix text)
    cond(
      (value >= 0.99e-3 scaled = value * 1.0e3 suffix = "m")
      (value >= 0.99e-6 scaled = value * 1.0e6 suffix = "u")
      (value >= 0.99e-9 scaled = value * 1.0e9 suffix = "n")
      (t scaled = value * 1.0e12 suffix = "p"))
    text = sprintf(nil "%g" round(scaled * 1.0e4) / 1.0e4)
    strcat(buildString(parseString(text ".") "p") suffix)
  )
)

; One W/L of a run: folder and result-key name, "W5u_L280n".
procedure(gmIdSpGeoName(geometry)
  sprintf(nil "W%s_L%s" gmIdSpGeoToken(car(geometry)) gmIdSpGeoToken(cadr(geometry)))
)

procedure(gmIdSpGeoText(geometry)
  sprintf(nil "W = %s, L = %s" gmIdSpLength(car(geometry)) gmIdSpLength(cadr(geometry)))
)

procedure(gmIdSpRunConfigPath(runDir)
  strcat(runDir "/gmId_run_config.txt")
)

; Sections the automatic plan keeps at another corner, as list(count
; corner) for the Plan line ("2 sections stay at tt"), or nil. Typed
; model files too (cfg['typedNote], gmIdSpTypedModels).
procedure(gmIdSpModelNote(cfg)
  let((report kept)
    if(cfg['modelFiles] then
      cfg['typedNote]
    else
      report = when(boundp('gmIdModelDiscoveryState) gmIdModelDiscoveryState['lastReport])
      kept = when(report && report['library] == cfg['deviceLibrary] report['kept])
      when(kept list(length(kept) report['cornerFrom])))
  )
)

; Run configuration (format 1, or format 2 with key/value lines): key ->
; tokens; repeated keys (model, geometry, pair, extended) -> lists of tokens.
procedure(gmIdSpReadRunConfig(runDir)
  let((path port line tokens info key repeated)
    path = gmIdSpRunConfigPath(runDir)
    unless(isFile(path)
      error("gmId backend: %L has no gmId_run_config.txt, so it is not a gm/Id run folder.\n" runDir))
    repeated = list("model" "geometry" "pair" "extended")
    info = makeTable('gmIdSpRunConfig nil)
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId backend: cannot read %L.\n" path))
        while(gets(line port)
          tokens = parseString(line " \t\r\n")
          when(tokens
            key = car(tokens)
            if(member(key repeated) then
              info[key] = cons(cdr(tokens) info[key])
            else
              info[key] = cdr(tokens))))
        t)
      when(port close(port)))
    unless(info["GMID_RUN_CONFIG"] && member(car(info["GMID_RUN_CONFIG"]) list("1" "2"))
      error("gmId backend: %L is not a gm/Id run configuration.\n" path))
    foreach(key repeated info[key] = reverse(info[key]))
    info
  )
)

procedure(gmIdSpConfigText(info key)
  if(info[key] then buildString(info[key] " ") else "")
)

procedure(gmIdSpConfigNumber(info key)
  if(stringp(car(info[key])) then atof(car(info[key])) else nil)
)

; "2.5 V" for a voltage key, "0.5 uA" for a current key, "?" if unknown.
procedure(gmIdSpSettingText(key value)
  cond(
    (!numberp(value) "?")
    (member(key list("vdd" "vbsN" "vbsP")) sprintf(nil "%g V" value))
    (t gmIdSpCurrentText(value)))
)

; The corner of the automatic model plan ("tt" when the window gave
; none), or nil when model files typed in the window replace the plan.
; Typed model files whose sections follow the Corner have it
; (cfg['typedCorner], set by gmIdSpPlan through gmIdSpTypedModels).
procedure(gmIdSpCorner(cfg)
  cond(
    (cfg['modelFiles] cfg['typedCorner])
    ((stringp(cfg['corner]) && cfg['corner] != "") cfg['corner])
    (t "tt"))
)

; The model files typed in the Characterization window for the window's Corner
; (gmIdMdTypedPlan: top_tt -> top_ss; a file without a section gets its
; section for the corner). Without a Corner they stay as typed. Sets
; cfg['typedCorner] (the corner, when a section follows it) and
; cfg['typedNote] (list(count corner) of sections kept as typed); returns
; the entries. An error says what does not fit.
procedure(gmIdSpTypedModels(cfg)
  let((corner identifiers roots outcome plan text row)
    corner = when(stringp(cfg['corner]) && cfg['corner] != "" cfg['corner])
    cfg['typedCorner] = nil
    cfg['typedNote] = nil
    if(!corner || !isCallable('gmIdMdTypedPlan) then
      gmIdGeoCopyValue(cfg['modelFiles])
    else
      identifiers = list(car(errset(gmIdMdModelId(cfg['deviceLibrary] cfg['nmosCell]) nil))
                         car(errset(gmIdMdModelId(cfg['deviceLibrary] cfg['pmosCell]) nil)))
      outcome = errset(gmIdMdRoots(cfg['deviceLibrary]) nil)
      roots = when(outcome caddr(car(outcome)))
      plan = gmIdMdTypedPlan(cfg['modelFiles] corner identifiers roots)
      cfg['typedCorner] = plan['corner]
      when(plan['kept] && plan['corner]
        cfg['typedNote] = list(length(plan['kept]) plan['keptFrom]))
      foreach(row plan['switched]
        text = cons(sprintf(nil "%s -> %s" cadr(row) caddr(row)) text))
      foreach(row plan['chosen]
        text = cons(sprintf(nil "%s (no section typed)" cadr(row)) text))
      printf("  MODEL_FILES_CORNER=%s%s\n"
        if(plan['corner] then plan['corner] else "NOT_USED (no typed section names a corner)")
        if(text then strcat(" SECTIONS: " buildString(reverse(text) ", ")) else ""))
      when(plan['note] printf("  MODEL_FILES_NOTE=%s\n" plan['note]))
      plan['entries])
  )
)

; Settings that fix a run's data. A run can only gain W/L with the same ones.
procedure(gmIdSpRunDifferences(info cfg spec entries)
  let((diffs row value saved wanted token corner cornerDiffers)
    foreach(row list(list("deviceLibrary" cfg['deviceLibrary] "device library")
                     list("nmosCell" cfg['nmosCell] "NMOS cell")
                     list("pmosCell" cfg['pmosCell] "PMOS cell")
                     list("targetLibrary" car(cfg['targetLCV]) "bench library"))
      value = gmIdSpConfigText(info car(row))
      unless(value == cadr(row)
        diffs = cons(sprintf(nil "%s %s (now %s)" caddr(row) value cadr(row)) diffs)))
    foreach(row list(list("vdd" cfg['vdd] "VDD")
                     list("vbsN" cfg['vbsN] "NMOS VBS")
                     list("vbsP" cfg['vbsP] "PMOS VBS")
                     list("start" spec['start] "Start")
                     list("stop" spec['stop] "Stop"))
      value = gmIdSpConfigNumber(info car(row))
      unless(numberp(value) && gmIdSwNear(value cadr(row) 1.0e-9 1.0e-18)
        diffs = cons(sprintf(nil "%s %s (now %s)" caddr(row)
          gmIdSpSettingText(car(row) value) gmIdSpSettingText(car(row) cadr(row))) diffs)))
    saved = if(info["grid"] then
              sprintf(nil "%s points/decade" cadr(info["grid"]))
            else
              gmIdSpSettingText("step" gmIdSpConfigNumber(info "step")))
    wanted = if(spec['gridType] == "log" then
               sprintf(nil "%d points/decade" spec['pointsPerDecade])
             else
               gmIdSpSettingText("step" spec['step]))
    unless(if(spec['gridType] == "log" then
             info["grid"] && car(info["grid"]) == "log" &&
             atoi(cadr(info["grid"])) == spec['pointsPerDecade]
           else
             !info["grid"] && numberp(gmIdSpConfigNumber(info "step")) &&
             gmIdSwNear(gmIdSpConfigNumber(info "step") spec['step] 1.0e-9 1.0e-18))
      diffs = cons(sprintf(nil "Step %s (now %s)" saved wanted) diffs))
    ; The corner of a run that records one (automatic model plan); its
    ; model sections differ too, so that is not said again
    corner = gmIdSpCorner(cfg)
    cornerDiffers = car(info["corner"]) && corner &&
      lowerCase(car(info["corner"])) != lowerCase(corner)
    when(cornerDiffers
      diffs = cons(sprintf(nil "corner %s (now %s)" car(info["corner"]) corner) diffs))
    saved = nil
    foreach(token info["model"] saved = cons(buildString(token " ") saved))
    wanted = nil
    foreach(row entries
      wanted = cons(if(cadr(row) then strcat(car(row) " " cadr(row)) else car(row)) wanted))
    unless(equal(saved wanted) || cornerDiffers
      diffs = cons("PDK model files or sections" diffs))
    reverse(diffs)
  )
)

; Every W/L folder of a run on disk: name -> list(status geometry folder).
; Folders of format-1 runs (p01, p02 ...) count by their W/L.
procedure(gmIdSpRunGeometries(runDir)
  let((found name folder manifest outcome info geometry key)
    found = makeTable('gmIdSpRunGeometries nil)
    when(isDir(runDir)
      foreach(name sort(getDirFiles(runDir) 'alphalessp)
        folder = strcat(runDir "/" name)
        manifest = strcat(folder "/gmId_result.txt")
        when(!member(name list("." "..")) && !pcreMatchp("_failed_[0-9]+$" name) &&
             isDir(folder) && isFile(manifest)
          outcome = errset(gmIdSpReadManifest(manifest) nil)
          info = when(outcome car(outcome))
          when(info && info["W"] && info["L"] && info["status"]
            geometry = list(atof(car(info["W"])) atof(car(info["L"])))
            key = gmIdSpGeoName(geometry)
            ; a PASS wins over another attempt of the same W/L
            unless(found[key] && car(found[key]) == "PASS"
              found[key] = list(car(info["status"]) geometry name))))))
    found
  )
)

; A missing target library is created (cds.lib of the working directory) and
; attached to the device library's technology, as Library Manager would.
procedure(gmIdSpEnsureLibrary(libName deviceLibrary)
  let((outcome techLib)
    unless(ddGetObj(libName)
      outcome = errset(ddCreateLib(libName) t)
      unless(outcome && car(outcome) && ddGetObj(libName)
        error("gmId backend: could not create library %L (is the cds.lib of the Virtuoso working directory writable?). Create it in Library Manager, then press Build and run again.\n"
          libName))
      techLib = car(errset(techGetTechLibName(ddGetObj(deviceLibrary)) nil))
      unless(stringp(techLib) && techLib != "" techLib = deviceLibrary)
      if(car(errset(techBindTechFile(ddGetObj(libName) techLib) nil)) then
        printf("gmId: created library %s, attached to technology library %s.\n" libName techLib)
      else
        printf("gmId: created library %s (not attached to %s's technology; schematics do not need it).\n"
          libName techLib)))
    ddGetObj(libName)
  )
)

procedure(gmIdSpDeleteCell(libName cellName what)
  let((obj)
    obj = ddGetObj(libName cellName)
    if(obj then
      if(car(errset(ddDeleteObj(obj) nil)) then
        t
      else
        printf("gmId: could not delete %s %s/%s; delete it in Library Manager.\n"
          what libName cellName)
        nil)
    else
      t)
  )
)

; An earlier attempt of a W/L keeps its folder under a new name.
procedure(gmIdSpSetAside(runDir name)
  let((path target index)
    path = strcat(runDir "/" name)
    when(isDir(path) || isFile(path)
      index = 1
      target = sprintf(nil "%s_failed_%d" path index)
      while((isDir(target) || isFile(target)) && index < 999
        index = index + 1
        target = sprintf(nil "%s_failed_%d" path index))
      unless(car(errset(renameFile(path target) nil))
        error("gmId backend: cannot move the earlier attempt %L aside.\n" path))
      printf("gmId run: the earlier attempt of %s is kept as %s.\n" name target))
    t
  )
)

; Runs in memory and on disk under the results folder, by name.
procedure(gmIdSpRunList(@optional rootFolder)
  let((root names name key result)
    root = car(errset(gmIdSpResolveRoot(rootFolder nil) nil))
    when(root && isDir(root)
      foreach(name getDirFiles(root)
        when(!pcreMatchp("^[.]" name) &&
             isFile(gmIdSpRunConfigPath(strcat(root "/" name)))
          names = cons(name names))))
    foreach(key getq(gmIdSpState['results] ?)
      result = gmIdSpState['results][key]
      when(result && stringp(result['runTag]) && !member(result['runTag] names)
        names = cons(result['runTag] names)))
    sort(names 'alphalessp)
  )
)

; Short lengths first, then narrow widths (the dashboard's length list).
procedure(gmIdSpByLength(a b)
  let((la lb)
    la = cadr(a['geometry])
    lb = cadr(b['geometry])
    if(abs(la - lb) > 1.0e-6 * max(la lb) then la < lb
      else car(a['geometry]) < car(b['geometry]))
  )
)

; Widths in increasing order, then lengths (the order of the CSV files).
procedure(gmIdSpByWidth(a b)
  let((wa wb)
    wa = car(a['geometry])
    wb = car(b['geometry])
    if(abs(wa - wb) > 1.0e-6 * max(wa wb) then wa < wb
      else cadr(a['geometry]) < cadr(b['geometry]))
  )
)

; Results of one run held in memory, shortest length first.
procedure(gmIdSpRunResults(tag)
  let((key result results)
    foreach(key getq(gmIdSpState['results] ?)
      result = gmIdSpState['results][key]
      when(result && result['runTag] == tag results = cons(result results)))
    sort(results 'gmIdSpByLength)
  )
)

; Bring every passed W/L of one run from disk into memory. Returns the
; number newly loaded.
procedure(gmIdLoadRun(tag @optional rootFolder)
  let((root counts)
    gmIdSpDependencies()
    root = gmIdSpResolveRoot(rootFolder nil)
    counts = makeTable('gmIdSpReloadCounts 0)
    when(root && isDir(strcat(root "/" tag))
      gmIdSpReloadRun(root tag counts))
    counts['loaded]
  )
)

; ---------------------------------------------------------------------------
; Deleting runs
; ---------------------------------------------------------------------------
; Results folders are often on NFS. A file that this Virtuoso session still
; holds open (Spectre data it has read) cannot be removed there: NFS keeps it
; as a hidden .nfsXXXX file until the session lets it go, and the folder
; that holds it cannot be removed either. A delete in place could stop half way, so such
; a run was left half deleted (its configuration gone, folders left).
; So the delete first MOVES the run folder into <results folder>/.gmId_trash/ (a
; rename works even with open files inside), so the run is gone at once and
; its name is free again; then it removes the moved folder. Whatever is
; still held open stays in .gmId_trash and is removed the next time a run is
; deleted or the plot dashboard is opened, at the latest after a restart.

procedure(gmIdSpTrashDir(root)
  strcat(root "/.gmId_trash")
)

; Regular files under `dir` (any depth up to 8): list(total nfsHeld).
procedure(gmIdSpCountFiles(dir @optional (depth 0))
  let((name path total held sub)
    total = 0
    held = 0
    when(isDir(dir) && depth <= 8
      foreach(name getDirFiles(dir)
        unless(member(name list("." ".."))
          path = strcat(dir "/" name)
          cond(
            (isDir(path)
              sub = gmIdSpCountFiles(path depth + 1)
              total = total + car(sub)
              held = held + cadr(sub))
            (t
              total = total + 1
              when(pcreMatchp("^[.]nfs" name) held = held + 1))))))
    list(total held)
  )
)

procedure(gmIdSpRemoveTree(path)
  let((command)
    gmIdSpSafePath(path "folder to delete")
    command = sprintf(nil "rm -rf -- %s" gmIdSpShellQuote(path))
    if(isCallable('sh) then sh(command) else system(command))
    !isDir(path) && !isFile(path)
  )
)

; Remove what earlier deletions left in .gmId_trash. Returns the number of
; entries still there.
procedure(gmIdSpEmptyTrash(@optional rootFolder)
  let((root trash name left)
    root = car(errset(gmIdSpResolveRoot(rootFolder nil) nil))
    left = 0
    when(root
      trash = gmIdSpTrashDir(root)
      when(isDir(trash)
        foreach(name getDirFiles(trash)
          unless(member(name list("." ".."))
            unless(car(errset(gmIdSpRemoveTree(strcat(trash "/" name)) nil))
              left = left + 1)))
        when(left == 0 errset(gmIdSpRemoveTree(trash) nil))))
    left
  )
)

; A folder that lost its run configuration in an interrupted delete: only W/L or
; pNN folders, csv exports, earlier attempts, the run summary and .nfs files.
procedure(gmIdSpRemnantP(runDir)
  let((name ok)
    ok = isDir(runDir) && !isFile(gmIdSpRunConfigPath(runDir))
    when(ok
      foreach(name getDirFiles(runDir)
        unless(member(name list("." ".."))
          unless(pcreMatchp("^[.]nfs" name) || name == "gmId_run_summary.txt" ||
                 (isDir(strcat(runDir "/" name)) &&
                  pcreMatchp("^(W[0-9A-Za-z]+_L[0-9A-Za-z]+|p[0-9]+|csv(_[0-9]+)?)(_failed_[0-9]+)?$" name))
            ok = nil))))
    ok
  )
)

; Move the run folder aside, then remove it. Returns list(leftoverFiles
; heldOpen trashPath); an error if the folder could not be taken away.
procedure(gmIdSpRemoveRunFolder(root runDir tag)
  let((trash target index counts)
    gmIdSpSafePath(runDir "run folder")
    trash = gmIdSpTrashDir(root)
    unless(isDir(trash) createDir(trash))
    index = 1
    target = sprintf(nil "%s/%s_%d" trash tag index)
    while((isDir(target) || isFile(target)) && index < 999
      index = index + 1
      target = sprintf(nil "%s/%s_%d" trash tag index))
    if(isDir(trash) && car(errset(renameFile(runDir target) nil)) && !isDir(runDir) then
      gmIdSpRemoveTree(target)
      counts = gmIdSpCountFiles(target)
      ; an empty .gmId_trash does not stay behind
      errset(gmIdSpEmptyTrash(root) nil)
      list(car(counts) cadr(counts) when(isDir(target) target))
    else
      ; could not move it (permissions?): remove it where it is
      gmIdSpRemoveTree(runDir)
      when(isDir(runDir) || isFile(runDir)
        counts = gmIdSpCountFiles(runDir)
        error("gmId delete: %L could not be removed: %d file(s) are left in it (%d held open by this Virtuoso session). Delete it in a terminal after closing Virtuoso: rm -rf %s\n"
          runDir car(counts) cadr(counts) gmIdSpShellQuote(runDir)))
      list(0 0 nil))
  )
)

; Delete a run: its results folder, its bench cell(s) and its results in
; memory. Only what the Toolbox made for this run is touched: the folder must
; be <results folder>/<run> with a gm/Id run configuration naming this run
; (or, after a delete that stopped half way, only W/L folders and the
; like, see gmIdSpRemnantP), and only cells named gmId_<run>, gmId_<run>_tmp
; or gmId_<run>_pNN in the run's target library are deleted.
procedure(gmIdDeleteRun(tag @optional rootFolder)
  let((root runDir info libName cells cell names key result removed count pattern
       remnant leftover folderText)
    gmIdSpDependencies()
    unless(stringp(tag) && pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" tag)
      error("gmId delete: %L is not a run name.\n" tag))
    when(gmIdSpState['active] && gmIdSpState['active]['tag] == tag
      error("gmId delete: run %s is running; stop it first.\n" tag))
    libName = ""
    root = gmIdSpResolveRoot(rootFolder nil)
    when(root errset(gmIdSpEmptyTrash(root) nil))
    runDir = when(root strcat(root "/" tag))
    pattern = sprintf(nil "^gmId_%s(_tmp|_p[0-9]+)?$" tag)
    names = list(strcat("gmId_" tag) strcat("gmId_" tag "_tmp"))
    when(runDir && isDir(runDir)
      if(isFile(gmIdSpRunConfigPath(runDir)) then
        info = gmIdSpReadRunConfig(runDir)
        unless(gmIdSpConfigText(info "runTag") == tag
          error("gmId delete: %L belongs to run %L, not %L; nothing was deleted.\n"
            runDir gmIdSpConfigText(info "runTag") tag))
        libName = gmIdSpConfigText(info "targetLibrary")
        when(info["bench"] names = cons(car(info["bench"]) names))
        foreach(key info["pair"]
          when(nth(3 key) names = cons(nth(3 key) names)))
      else
        remnant = gmIdSpRemnantP(runDir)
        unless(remnant
          error("gmId delete: %L has no gm/Id run configuration and holds other files; nothing was deleted.\n"
            runDir))))
    foreach(cell names
      when(stringp(cell) && pcreMatchp(pattern cell) && !member(cell cells)
        cells = cons(cell cells)))
    ; 1. results in memory (and their library and bench cells)
    count = 0
    foreach(key getq(gmIdSpState['results] ?)
      result = gmIdSpState['results][key]
      when(result && result['runTag] == tag
        count = count + 1
        when(libName == "" && listp(result['benchLCV]) && stringp(car(result['benchLCV]))
          libName = car(result['benchLCV]))
        when(listp(result['benchLCV]) && stringp(cadr(result['benchLCV])) &&
             pcreMatchp(pattern cadr(result['benchLCV])) && !member(cadr(result['benchLCV]) cells)
          cells = cons(cadr(result['benchLCV]) cells))))
    unless((runDir && isDir(runDir)) || count > 0
      error("gmId delete: no run %s in %L or in memory.\n" tag root))
    foreach(key getq(gmIdSpState['results] ?)
      result = gmIdSpState['results][key]
      when(result && result['runTag] == tag
        remove(key gmIdSpState['results])))
    when(gmIdSpState['runs][tag] remove(tag gmIdSpState['runs]))
    when(gmIdSpState['lastResult] && gmIdSpState['lastResult]['runTag] == tag
      gmIdSpState['lastResult] = nil)
    when(gmIdSpState['lastRun] && gmIdSpState['lastRun]['tag] == tag
      gmIdSpState['lastRun] = nil)
    ; let go of the run's waveforms before its files are removed
    when(isCallable('gc) errset(gc() nil))
    ; 2. cells in the target library
    foreach(cell reverse(cells)
      when(libName != "" && ddGetObj(libName cell)
        when(gmIdSpDeleteCell(libName cell "bench cell")
          removed = cons(strcat(libName "/" cell) removed))))
    ; 3. the run folder: moved aside at once, then removed
    when(runDir && isDir(runDir)
      leftover = gmIdSpRemoveRunFolder(root runDir tag))
    folderText = cond(
      (!leftover "")
      ((car(leftover) > 0)
        sprintf(nil "folder %s (%d file(s) still held open by this session are removed later), "
          runDir car(leftover)))
      (t sprintf(nil "folder %s, " runDir)))
    printf("gmId: deleted run %s: %s%d result(s) from memory%s.\n" tag folderText count
      if(removed then strcat(", cell(s) " buildString(reverse(removed) " ")) else ""))
    when(leftover && car(leftover) > 0
      printf("  NOTE: %d file(s) of the deleted run are still open in this Virtuoso session (on NFS they show as .nfs files). They wait in %s and are removed automatically when you delete another run or open the plot dashboard after restarting Virtuoso.\n"
        car(leftover) caddr(leftover)))
    t
  )
)

; Spectre executable lookup in Virtuoso's own PATH (the same PATH ADE uses).
procedure(gmIdSpExecutableP(path)
  isFile(path) && (!isCallable('isExecutable) || isExecutable(path))
)

procedure(gmIdSpFindExecutable(command)
  let((pathText dir candidate found)
    unless(stringp(command) && command != ""
      error("gmId backend: Spectre command is empty.\n"))
    cond(
      (pcreMatchp("^/" command)
        when(gmIdSpExecutableP(command) found = command))
      (pcreMatchp("^[A-Za-z_][A-Za-z0-9_.+-]*$" command)
        pathText = getShellEnvVar("PATH")
        when(stringp(pathText)
          foreach(dir parseString(pathText ":")
            unless(found
              candidate = strcat(dir "/" command)
              when(gmIdSpExecutableP(candidate) found = candidate)))))
      (t error("gmId backend: Spectre command must be a program name (spectre) or an absolute path.\n")))
    found
  )
)

procedure(gmIdFindSpectre(@optional (command "spectre"))
  let((found version)
    found = gmIdSpFindExecutable(command)
    if(found then
      version = gmIdSpSpectreVersion(found)
      printf("gmId: SPECTRE_EXECUTABLE=%L%s\n" found
        if(version then sprintf(nil " (%s)" version) else ""))
    else
      printf("gmId: Spectre %L was NOT found in Virtuoso's PATH. Start Virtuoso from a shell where 'which spectre' works, or type the absolute path in the form's Spectre field.\n" command))
    found
  )
)

; Spectre executables offered by the Characterization window's Spectre program list
; : "spectre" (the first spectre in Virtuoso's PATH), its absolute
; path, other installations beside it (for example .../SPECTRE231/... next to
; .../SPECTRE251/...) and $SPECTRE_HOME / $MMSIM_HOME / $MMSIMHOME if set.
; Any other absolute path (a site wrapper script, say) can be typed.
procedure(gmIdSpSpectreCandidates()
  let((items found real parts count index install rel parent name exe var home others i)
    items = list("spectre")
    found = car(errset(gmIdSpFindExecutable("spectre") nil))
    real = when(found gmIdNlResolvePath(found))
    foreach(exe list(found real)
      when(stringp(exe) && !member(exe items) items = append(items list(exe))))
    when(stringp(real)
      ; .../<install>/tools*/bin/spectre or .../<install>/bin/spectre
      parts = parseString(real "/")
      count = length(parts)
      when(count >= 4 && nth(count - 2 parts) == "bin"
        if(pcreMatchp("^tools" nth(count - 3 parts)) then
          index = count - 4
          rel = sprintf(nil "/%s/bin/spectre" nth(count - 3 parts))
        else
          index = count - 3
          rel = "/bin/spectre")
        when(index >= 1
          install = nth(index parts)
          parent = ""
          for(i 0 index - 1 parent = strcat(parent "/" nth(i parts)))
          when(isDir(parent) && (pcreMatchp("(?i)spectre|mmsim" parent) || pcreMatchp("(?i)spectre|mmsim" install))
            foreach(name getDirFiles(parent)
              unless(member(name list("." ".." install))
                exe = strcat(parent "/" name rel)
                when(length(others) < 12 && pcreMatchp("^/[A-Za-z0-9_./+-]+$" exe) && gmIdSpExecutableP(exe)
                  others = cons(exe others))))))))
    foreach(var list("SPECTRE_HOME" "MMSIM_HOME" "MMSIMHOME")
      home = getShellEnvVar(var)
      when(stringp(home) && home != ""
        foreach(rel list("/bin/spectre" "/tools/bin/spectre" "/tools.lnx86/bin/spectre")
          exe = strcat(home rel)
          when(gmIdSpExecutableP(exe) && !member(exe others) others = cons(exe others)))))
    ; newest installation names first
    foreach(exe reverse(sort(others 'alphalessp))
      unless(member(exe items) items = append(items list(exe))))
    items
  )
)

; Short words for a Spectre executable: "25.1.0.366.isr3 (SPECTRE251)", the
; version and the installation folder (the path itself if there is none).
procedure(gmIdSpSpectreLabel(path version)
  let((parts count install text)
    parts = parseString(path "/")
    count = length(parts)
    install = cond(
      ((count >= 4 && nth(count - 2 parts) == "bin" && pcreMatchp("^tools" nth(count - 3 parts)))
        nth(count - 4 parts))
      ((count >= 3 && nth(count - 2 parts) == "bin") nth(count - 3 parts))
      (t nil))
    text = if(stringp(version) then version else "(version unknown)")
    when(pcreMatchp("^sub-version ." text) text = substring(text 13))
    sprintf(nil "%s (%s)" text if(install then install else path))
  )
)

; What `<spectre> -W` prints (its sub-version), cached per executable; nil
; when it cannot be read within 30 s.
procedure(gmIdSpSpectreVersion(path)
  let((cache file command port line text)
    unless(gmIdSpState['spectreVersions]
      gmIdSpState['spectreVersions] = makeTable('gmIdSpSpectreVersions nil))
    cache = gmIdSpState['spectreVersions]
    unless(cache[path]
      cache[path] = "unknown"
      when(stringp(path) && gmIdSpExecutableP(path) && isCallable('makeTempFileName)
        file = makeTempFileName("/tmp/gmIdSpectreVersion")
        command = sprintf(nil "{ if command -v timeout >/dev/null 2>&1; then timeout 30 %s -W; else %s -W; fi; } </dev/null >%s 2>&1"
          gmIdSpShellQuote(path) gmIdSpShellQuote(path) gmIdSpShellQuote(file))
        errset(if(isCallable('sh) then sh(command) else system(command)) nil)
        when(isFile(file)
          port = infile(file)
          when(port
            while(!text && gets(line port)
              line = buildString(parseString(line " \t\r\n") " ")
              unless(line == "" text = line))
            close(port))
          errset(deleteFile(file) nil))
        when(text
          cache[path] = substring(text 1 min(70 strlen(text))))))
    if(cache[path] == "unknown" then nil else cache[path])
  )
)

; ---------------------------------------------------------------------------
; Model files typed in the Characterization window
; ---------------------------------------------------------------------------

; The Characterization window's Model files: blank for the automatic discovery, or
; entries "path [section]" separated by ";" (or new lines). A section may
; also be written section=name, and an entry copied from a deck (include
; "path" section=name) is understood. A path is absolute or starts with ~.
; Returns the model plan (list(path section) or list(path) each), nil when
; blank; an error names an entry that does not fit.
procedure(gmIdSpUserModels(text)
  let((entries entry words path section expanded)
    when(stringp(text)
      foreach(entry parseString(text ";\n")
        words = parseString(entry " \t\r")
        when(words && car(words) == "include" words = cdr(words))
        when(words
          path = buildString(parseString(car(words) "\"") "")
          section = cadr(words)
          ; Substring gives nil past the end ("section=" alone stays,
          ; and is then refused as a section name)
          when(stringp(section) && pcreMatchp("^section=." section)
            section = substring(section 9))
          unless(length(words) <= 2
            error("gmId app: Model files: %L is not \"path [section]\" (entries are separated by ;).\n"
              entry))
          when(pcreMatchp("^~" path)
            expanded = car(errset(simplifyFilename(path) nil))
            when(stringp(expanded) path = expanded))
          unless(pcreMatchp("^/" path)
            error("gmId app: Model files: give the absolute path of %L.\n" path))
          unless(isFile(path)
            error("gmId app: Model files: %L does not exist or is not a file.\n" path))
          when(section && !pcreMatchp("^[A-Za-z0-9_.+-]+$" section)
            error("gmId app: Model files: section %L of %s is not a section name.\n"
              section path))
          entries = cons(if(section then list(path section) else list(path)) entries))))
    reverse(entries)
  )
)

; Current grid. Linear: start, stop, step in A, the rules of the verified
; range driver. Log: perDecade points per decade, Idc = start*10^(k/N);
; stop must be on that grid (e.g. 0.5u..5m at 100/dec = 401 points).
procedure(gmIdSpSpec(startValue stopValue stepValue @optional perDecade)
  let((intervals count endpoint spec)
    gmIdSwReal(startValue "sweep start")
    gmIdSwReal(stopValue "sweep stop")
    unless(startValue > 0.0 && stopValue > startValue
      error("gmId backend: require 0 < start < stop.\n"))
    spec = makeTable('gmIdSpGridSpec nil)
    spec['start] = 1.0 * startValue
    if(perDecade then
      unless(fixp(perDecade) && perDecade >= 1 && perDecade <= 10000
        error("gmId backend: points per decade must be a whole number 1..10000, found %L.\n" perDecade))
      intervals = perDecade * log(1.0 * stopValue / startValue) / log(10.0)
      count = 1 + round(intervals)
      unless(abs(intervals - round(intervals)) <= 1.0e-6 * max(1.0 intervals)
        error("gmId backend: with %d/dec the stop current must be start*10^(k/%d); %g A is not on that grid (nearest: %g A).\n"
          perDecade perDecade stopValue startValue * 10.0 ** (1.0 * round(intervals) / perDecade)))
      unless(count >= 2 && count <= 100000
        error("gmId backend: %d sweep points requested; the native vector engine allows 2..100000 per W/L. Use fewer points per decade.\n" count))
      spec['gridType] = "log"
      spec['pointsPerDecade] = perDecade
      spec['pointCount] = count
      spec['stop] = gmIdVeCurrent(spec count - 1)
      spec['step] = nil
    else
      gmIdSwReal(stepValue "sweep step")
      unless(stepValue > 0.0 error("gmId backend: the step must be positive.\n"))
      intervals = 1.0 * (stopValue - startValue) / stepValue
      unless(intervals >= 1.0 - 1.0e-8 && intervals <= 99999.0 + 1.0e-8
        error("gmId backend: %.0f sweep points requested; the native vector engine allows 2..100000 per W/L. Increase the step, or choose Log (pts/decade).\n"
          intervals + 1.0))
      count = 1 + round(intervals)
      endpoint = startValue + (count - 1) * stepValue
      ; A stop current between grid points ends the sweep at the last
      ; grid point below it (start + N*step), as the plan line reports.
      unless(gmIdSwNear(stopValue endpoint 1.0e-10 1.0e-15)
        count = 1 + floor(intervals + 1.0e-9)
        endpoint = startValue + (count - 1) * stepValue
        spec['requestedStop] = 1.0 * stopValue)
      unless(count >= 2
        error("gmId backend: the step is larger than stop - start.\n"))
      spec['gridType] = "linear"
      spec['step] = 1.0 * stepValue
      spec['stop] = if(spec['requestedStop] then 1.0 * endpoint else 1.0 * stopValue)
      spec['pointCount] = count)
    spec
  )
)

; "0.5 uA", "50 uA", "5 mA", "10 nA".
procedure(gmIdSpCurrentText(value)
  cond(
    (abs(value) >= 1.0 sprintf(nil "%g A" value))
    (abs(value) >= 1.0e-3 sprintf(nil "%g mA" value * 1.0e3))
    (abs(value) >= 1.0e-7 sprintf(nil "%g uA" value * 1.0e6))
    (t sprintf(nil "%g nA" value * 1.0e9)))
)

; "0.5 uA..5 mA, log 100/decade (401 points)" or "..., step 10 nA (4951 points)".
procedure(gmIdSpSweepText(record)
  sprintf(nil "%s..%s, %s (%d points)" gmIdSpCurrentText(record['start])
    gmIdSpCurrentText(record['stop])
    if(record['gridType] == "log" then
      sprintf(nil "log %d/decade" record['pointsPerDecade])
    else
      sprintf(nil "step %s" gmIdSpCurrentText(record['step])))
    record['pointCount])
)

; Index of the sample at `current` (relative 1e-9), or nil.
procedure(gmIdSpGridIndex(record current)
  let((guess index)
    guess = if(record['gridType] == "log" then
              round(record['pointsPerDecade] * log(current / record['start]) / log(10.0))
            else
              round((current - record['start]) / record['step]))
    foreach(index list(guess - 1 guess guess + 1)
      when(!fixp(guess) || index < 0 || index >= record['pointCount] index = nil)
      when(index && gmIdSwNear(gmIdVeCurrent(record index) current 1.0e-9 1.0e-18)
        guess = list(index)))
    when(listp(guess) car(guess))
  )
)

; Append-only event log; a logging failure never blocks the run.
procedure(gmIdSpTrace(job event @optional detail)
  let((port outcome)
    when(job && job['eventLog]
      outcome = errset(unwindProtect(
        progn(
          port = outfile(job['eventLog] "a")
          unless(port error("gmId backend: cannot append event log.\n"))
          fprintf(port "TIME=%L EVENT=%s KEY=%L STATUS=%L DETAIL=%L\n"
            getCurrentTime() event job['resultKey] job['status] detail)
          t)
        when(port close(port))) nil)
      outcome && car(outcome))
  )
)

; The four wrappers below send printf output to a per-W/L log file so the CIW
; stays short (the same poport pattern the verified range driver used).
; Errors still reach the CIW through the caller's errset.
procedure(gmIdSpBuildLogged(job cfg)
  let((port lcv)
    unwindProtect(
      progn(
        port = outfile(job['detailLog] "a")
        unless(port error("gmId backend: cannot open log %L.\n" job['detailLog]))
        fprintf(port "gmId backend %s: bench build, run %s %s W_L=%L cell %s%s\n"
          gmIdToolboxRevision() job['runTag] job['folder] job['geometry] job['benchCell]
          if(job['scratch] then " (scratch: deleted after the read-back)" else ""))
        let((poport)
          poport = port
          lcv = gmIdBuildGeometryPair(job['pairIndex] job['benchCell] cfg))
        lcv)
      when(port close(port)))
  )
)

procedure(gmIdSpCheckDeckLogged(job)
  let((port)
    unwindProtect(
      progn(
        port = outfile(job['detailLog] "a")
        unless(port error("gmId backend: cannot open log %L.\n" job['detailLog]))
        let((poport)
          poport = port
          printf("\nDECK=%L\n" job['deckPath])
          gmIdSwCheckCircuit(job['deckPath] job['expected])
          if(job['gridType] == "log" then
            gmIdSpCheckLogInput(job)
          else
            gmIdSwCheckInput(job['geoDir] job)))
        t)
      when(port close(port)))
  )
)

; Log-grid counterpart of the verified gmIdSwCheckInput(): same statements and
; rules, with the dc sweep given as values=[...] instead of start/stop/step.
procedure(gmIdSpCheckLogInput(job)
  let((path probe found text parts words word values i value params port line quoted includeSeen)
    path = job['deckPath]
    probe = makeTable('gmIdSpLogInputStatements nil)
    probe["dc"] = t
    probe["parameters"] = t
    probe["simulatorOptions"] = t
    found = gmIdNlRead(path probe)
    unless(found["dc"] && found["parameters"] && found["simulatorOptions"]
      error("gmId backend: the deck lacks dc/parameters/simulatorOptions.\n"))
    text = cadr(found["dc"])
    unless(pcreMatchp("^dc dc param=Idc values=\\[[^]]+\\] oppoint=rawfile maxiters=150 maxsteps=10000 annotate=status$" text)
      error("gmId backend: unexpected log-sweep dc statement.\n"))
    parts = parseString(text "[]")
    unless(length(parts) == 3 error("gmId backend: the dc values list is malformed.\n"))
    words = parseString(cadr(parts) " \t")
    foreach(word words values = cons(gmIdGeoNumber(word "dc value") values))
    values = reverse(values)
    unless(length(values) == job['pointCount]
      error("gmId backend: the deck lists %d sweep values; %d expected.\n" length(values) job['pointCount]))
    i = 0
    foreach(value values
      unless(gmIdSwNear(value gmIdVeCurrent(job i) 1.0e-12 1.0e-30)
        error("gmId backend: deck sweep value %d is %g A; %g A expected.\n" i value gmIdVeCurrent(job i)))
      i = i + 1)
    params = gmIdSwParameters(car(found["parameters"]) 1 "parameters")
    unless(gmIdGeoCloseNumber(gmIdGeoNumber(params["Idc"] "Idc") job['start])
      error("gmId backend: generated Idc initial value differs.\n"))
    params = gmIdSwParameters(car(found["simulatorOptions"]) 2 "simulatorOptions")
    unless(gmIdGeoCloseNumber(gmIdGeoNumber(params["temp"] "temperature") 27.0)
      error("gmId backend: generated temperature must be 27 C.\n"))
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId backend: cannot read the deck.\n"))
        while(gets(line port)
          when(pcreMatchp("^[ \t]*include[ \t]" line)
            quoted = parseString(line "\"")
            when(length(quoted) >= 2 && cadr(quoted) == job['saveInclude]
              includeSeen = t))))
      when(port close(port)))
    unless(includeSeen
      error("gmId backend: the deck does not include the owned OP save file.\n"))
    printf("  SWEEP_INPUT_PASS=%L; %d log-spaced points (%d/decade), 27 C, explicit swept OP saves.\n"
      path job['pointCount] job['pointsPerDecade])
    path
  )
)

procedure(gmIdSpCollectLogged(job)
  let((port result)
    unwindProtect(
      progn(
        port = outfile(job['detailLog] "a")
        unless(port error("gmId backend: cannot open log %L.\n" job['detailLog]))
        let((poport)
          poport = port
          printf("\nCOLLECT PSF=%L POINTS=%d\n" job['psfDir] job['pointCount])
          result = gmIdSpCollect(job))
        result)
      when(port close(port)))
  )
)

procedure(gmIdSpReloadLogged(info pairDir)
  let((port result)
    unwindProtect(
      progn(
        port = outfile(strcat(pairDir "/gmId_reload.log") "a")
        unless(port error("gmId reload: cannot write a log in %L.\n" pairDir))
        let((poport)
          poport = port
          printf("\nRELOAD %s at %s\n" pairDir getCurrentTime())
          result = gmIdSpReloadOne(info pairDir))
        result)
      when(port close(port)))
  )
)

; ---------------------------------------------------------------------------
; Plotted quantities: names, formulas, signs and units
; ---------------------------------------------------------------------------
; The gm/Id method's quantities, from the columns of the CSV files (ID =
; abs(ids); VGS, VTH as Spectre reports them; GM, GDS, CGG positive), in this
; order and under these names:
;   gm/Id = GM/ID    gm/gds = GM/GDS    gm/cgg = GM/CGG    Id/W = ID/W
;   gm/W = GM/W      gds/Id = GDS/ID    Vov = VGS-VTH (NMOS), |VGS|-|VTH| (PMOS)
; The Toolbox uses the same names and formulas and adds units. gm/Id, gm/gds
; and Id/W remain the verified vector-engine waveforms ('gmOverId 'gmOverGds
; 'idOverW); the others are computed below from the raw OP vectors that the
; per-point checks and gmIdSwCacheCheck() have verified.

procedure(gmIdSpExtrasRevision() "1.0.3")

; Quantities computed here: (cache key, units). fT is an extra of the Toolbox.
procedure(gmIdSpExtraUnits()
  list(list('gmOverCgg "rad/s") list('gmOverW "S/m") list('gdsOverId "1/V")
       list('vov "V") list('ft "Hz") list('idMag "A"))
)

; One sample of quantity `name` from the raw OP values of one device.
; The per-point checks guarantee Id, gm, gds, cgg nonzero and W > 0.
procedure(gmIdSpExtraValue(name nmos width id gm gds cgg vgs vth)
  case(name
    (gmOverCgg gm / cgg)
    (gmOverW gm / width)
    (gdsOverId gds / abs(id))
    (vov if(nmos then vgs - vth else abs(vgs) - abs(vth)))
    (ft gm / (6.283185307179586 * cgg))
    (idMag abs(id))
    (t error("gmId backend: unknown derived quantity %L.\n" name)))
)

procedure(gmIdSpRawVector(device name)
  drGetWaveformYVec(device['fields][name]['waveform])
)

procedure(gmIdSpExtras(result)
  let((key device n i width nmos xs x row vectors id gm gds cgg vgs vth
       a b c d e f)
    n = result['pointCount]
    width = car(result['geometry])
    foreach(key list('M0 'M1)
      device = result[key]
      nmos = key == 'M0
      id = gmIdSpRawVector(device "id")
      gm = gmIdSpRawVector(device "gm")
      gds = gmIdSpRawVector(device "gds")
      cgg = gmIdSpRawVector(device "cgg")
      vgs = gmIdSpRawVector(device "vgs")
      vth = gmIdSpRawVector(device "vth")
      xs = drGetWaveformXVec(device['gmOverId])
      x = drCreateVec('double n)
      vectors = makeTable('gmIdSpExtraVectors nil)
      foreach(row gmIdSpExtraUnits() vectors[car(row)] = drCreateVec('double n))
      for(i 0 n - 1
        drSetElem(x i drGetElem(xs i))
        a = drGetElem(id i)
        b = drGetElem(gm i)
        c = drGetElem(gds i)
        d = drGetElem(cgg i)
        e = drGetElem(vgs i)
        f = drGetElem(vth i)
        foreach(row gmIdSpExtraUnits()
          drSetElem(vectors[car(row)] i
            gmIdSpExtraValue(car(row) nmos width a b c d e f))))
      foreach(row gmIdSpExtraUnits()
        device[car(row)] = gmIdVeWave(x vectors[car(row)]
          strcat(device['instance] "." car(row)) cadr(row))))
    result['extrasRevision] = gmIdSpExtrasRevision()
    t
  )
)

; Results collected by an earlier version in this session may lack the
; quantities (or have the old Vov); compute them before plotting.
procedure(gmIdSpEnsureExtras(result)
  let((ready key row)
    ready = result['extrasRevision] == gmIdSpExtrasRevision()
    foreach(key list('M0 'M1)
      foreach(row gmIdSpExtraUnits()
        unless(result[key] && drIsWaveform(result[key][car(row)]) ready = nil)))
    unless(ready gmIdSpExtras(result))
    t
  )
)

; Same standard as gmIdSwCacheCheck(): every derived sample equals the value
; recomputed from the verified raw vectors, on the original current grid.
; `names` limits the check to those quantities (the dashboard passes the ones
; it is about to draw); nil checks all of them.
procedure(gmIdSpExtrasCheck(result @optional (names nil))
  let((key device n i width nmos row name wave xVec yVec raw expected)
    n = result['pointCount]
    width = car(result['geometry])
    foreach(key list('M0 'M1)
      device = result[key]
      nmos = key == 'M0
      raw = makeTable('gmIdSpCheckedRaw nil)
      foreach(name list("id" "gm" "gds" "cgg" "vgs" "vth")
        raw[name] = gmIdSpRawVector(device name))
      foreach(row gmIdSpExtraUnits()
        name = car(row)
        when(!names || member(name names)
          wave = device[name]
          unless(wave && drIsWaveform(wave)
            error("gmId backend: %L lacks the derived quantity %L.\n" key name))
          xVec = drGetWaveformXVec(wave)
          yVec = drGetWaveformYVec(wave)
          unless(drVectorLength(xVec) == n && drVectorLength(yVec) == n &&
                 xVec->units == "A" && yVec->units == cadr(row)
            error("gmId backend: derived %L.%L has a wrong length or units.\n" key name))
          for(i 0 n - 1
            expected = gmIdSpExtraValue(name nmos width drGetElem(raw["id"] i)
              drGetElem(raw["gm"] i) drGetElem(raw["gds"] i) drGetElem(raw["cgg"] i)
              drGetElem(raw["vgs"] i) drGetElem(raw["vth"] i))
            unless(gmIdSwNear(drGetElem(yVec i) expected 1.0e-12 1.0e-30) &&
                   gmIdSwNear(drGetElem(xVec i) gmIdVeCurrent(result i) 1.0e-8 1.0e-15)
              error("gmId backend: derived %L.%L[%d] differs from its raw data.\n" key name i))))))
    t
  )
)

; Derived quantities of this module that an X/Y pair draws (for the check).
procedure(gmIdSpExtrasIn(specs)
  let((spec row names)
    foreach(spec specs
      foreach(row gmIdSpExtraUnits()
        when(caddr(spec) == 'derived && cadddr(spec) == car(row) && !member(car(row) names)
          names = cons(car(row) names))))
    names
  )
)

; Metric whitelist: key -> (name, cached units, kind, cache key, shown units).
; Element 2 must equal the cached waveform's units (gmIdXyMetric checks it);
; element 5 is what the axes and lists show: gm/gds is stored unitless and
; shown as V/V. Order of gmIdXyKeys(): the seven design quantities, then extras.
procedure(gmIdXySpec(key)
  unless(stringp(key)
    error("gmId XY: metric key must be a string, found %L.\n" key))
  case(key
    ("gmOverId"  list("gm/Id"  "1/V"   'derived 'gmOverId  "1/V"))
    ("gmOverGds" list("gm/gds" ""      'derived 'gmOverGds "V/V"))
    ("gmOverCgg" list("gm/cgg" "rad/s" 'derived 'gmOverCgg "rad/s"))
    ("idOverW"   list("Id/W"   "A/m"   'derived 'idOverW   "A/m"))
    ("gmOverW"   list("gm/W"   "S/m"   'derived 'gmOverW   "S/m"))
    ("gdsOverId" list("gds/Id" "1/V"   'derived 'gdsOverId "1/V"))
    ("vov"       list("Vov"    "V"     'derived 'vov       "V"))
    ("ft"        list("fT"     "Hz"    'derived 'ft        "Hz"))
    ("id"        list("Id"     "A"     'derived 'idMag     "A"))
    ("gm"        list("gm"     "S"     'raw "gm"           "S"))
    ("gds"       list("gds"    "S"     'raw "gds"          "S"))
    ("cgg"       list("cgg"    "F"     'raw "cgg"          "F"))
    ("vgs"       list("Vgs"    "V"     'raw "vgs"          "V"))
    ("vth"       list("Vth"    "V"     'raw "vth"          "V"))
    ("vds"       list("Vds"    "V"     'raw "vds"          "V"))
    ("vbs"       list("Vbs"    "V"     'raw "vbs"          "V"))
    ("vdsat"     list("Vdsat"  "V"     'raw "vdsat"        "V"))
    (t error("gmId XY: unsupported metric %L. Use one of: %s\n" key buildString(gmIdXyKeys() " ")))
  )
)

procedure(gmIdXyKeys()
  list("gmOverId" "gmOverGds" "gmOverCgg" "idOverW" "gmOverW" "gdsOverId" "vov"
       "ft" "id" "gm" "gds" "cgg" "vgs" "vth" "vds" "vbs" "vdsat")
)

procedure(gmIdXyUnits(spec)
  if(stringp(nth(4 spec)) then nth(4 spec) else cadr(spec))
)

; "gm/Id (1/V)": the quantity's name with its units.
procedure(gmIdXyLabel(spec)
  sprintf(nil "%s (%s)" car(spec) gmIdXyUnits(spec))
)

; ---------------------------------------------------------------------------
; Reference values (golden check)
; ---------------------------------------------------------------------------
; Optional. <toolbox>/golden_values.txt holds operating-point values from
; simulations you trust (for example ADE runs of the same devices); every
; W/L that matches one of its blocks is compared with them when it finishes
; (a GOLDEN_CHECK line in the CIW). The file is yours: it is not part of the
; Toolbox and .gitignore keeps it out of the repository, since such numbers
; come from a PDK's models. One item per line; "#" starts a comment; numbers
; may carry SPICE suffixes (5u, 280n):
;   devices <library> <NMOS cell> <PMOS cell>   applies to the blocks after it
;   bias <VDD> <NMOS VBS> <PMOS VBS>            volts; applies to the blocks after it
;   size <W> <L> [label ...]                    starts a block
;   <current> <nmos|pmos> <quantity> <value>    one reference value of the block
; current: the bias current of the sample in A (it must be on the run's
; grid); quantity: a name of gmIdPlotResult() (gm gds cgg vgs vth vdsat
; gmOverId gmOverGds ...). Without "devices" or "bias" a block matches any.

procedure(gmIdSpGoldenFile()
  strcat(gmIdToolboxFolder() "/golden_values.txt")
)

; A signed number with an optional SPICE suffix, or nil. Never evaluated.
procedure(gmIdSpGoldenNumber(token)
  when(stringp(token) &&
       pcreMatchp("^[+-]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)(?:[eE][+-]?[0-9]+)?(?:[fpnumkKMGT]|meg)?$" token)
    cdfParseFloatString(token))
)

; The blocks of the reference file: list(list(W L label checks conditions)
; ...), checks = list(list(current 'M0|'M1 quantity value) ...), conditions
; = list(library nmosCell pmosCell vdd vbsN vbsP) (nil = any). nil when there
; is no file. A line that cannot be read is reported once and skipped.
; The numbers of a list of words, or nil when one of them is not a number.
procedure(gmIdSpGoldenNumbers(words)
  let((values word value bad)
    foreach(word words
      value = gmIdSpGoldenNumber(word)
      if(numberp(value) then values = cons(value values) else bad = t))
    unless(bad reverse(values))
  )
)

procedure(gmIdSpGoldenTable()
  let((path port line text words number devices bias record records problems key
       numbers listed n)
    path = gmIdSpGoldenFile()
    when(isFile(path)
      number = 0
      unwindProtect(
        progn(
          port = infile(path)
          while(port && gets(line port)
            number = number + 1
            text = car(parseString(line "#\n\r"))
            words = if(stringp(text) && !pcreMatchp("^[ \t]*#" line) then parseString(text " \t") else nil)
            key = car(words)
            cond(
              (!key nil)
              ((key == "devices" && length(words) == 4)
                devices = cdr(words))
              ((key == "bias" && length(words) == 4 && (numbers = gmIdSpGoldenNumbers(cdr(words))))
                bias = numbers)
              ((key == "size" && length(words) >= 3 &&
                numberp(gmIdSpGoldenNumber(cadr(words))) && numberp(gmIdSpGoldenNumber(caddr(words))))
                when(record records = cons(record records))
                record = list(gmIdSpGoldenNumber(cadr(words)) gmIdSpGoldenNumber(caddr(words))
                  if(cdr(cdr(cdr(words))) then buildString(cdr(cdr(cdr(words))) " ")
                  else sprintf(nil "%s/%s" cadr(words) caddr(words)))
                  nil append(if(devices then devices else list(nil nil nil))
                             if(bias then bias else list(nil nil nil)))))
              ((record && length(words) == 4 && numberp(gmIdSpGoldenNumber(car(words))) &&
                member(lowerCase(cadr(words)) list("nmos" "pmos")) &&
                car(errset(gmIdXySpec(caddr(words)) nil)) &&
                numberp(gmIdSpGoldenNumber(cadddr(words))))
                record = list(car(record) cadr(record) caddr(record)
                  append(cadddr(record)
                    list(list(gmIdSpGoldenNumber(car(words))
                              if(lowerCase(cadr(words)) == "nmos" then 'M0 else 'M1)
                              caddr(words) gmIdSpGoldenNumber(cadddr(words)))))
                  nth(4 record)))
              (t problems = cons(number problems)))))
        when(port close(port)))
      when(record records = cons(record records))
      when(problems && gmIdSpState['goldenWarned] != path
        gmIdSpState['goldenWarned] = path
        foreach(n reverse(problems) listed = cons(sprintf(nil "%d" n) listed))
        printf("gmId: %s: line(s) %s not understood and skipped (user guide, section 9).\n"
          path buildString(reverse(listed) " "))))
    reverse(records)
  )
)

; Does a block's conditions fit a result? nil = any.
procedure(gmIdSpGoldenFits(result conditions)
  let((library nmos pmos vdd vbsN vbsP)
    library = nth(0 conditions)
    nmos = nth(1 conditions)
    pmos = nth(2 conditions)
    vdd = nth(3 conditions)
    vbsN = nth(4 conditions)
    vbsP = nth(5 conditions)
    (!library || result['deviceLibrary] == library) &&
      (!nmos || result['nmosCell] == nmos) && (!pmos || result['pmosCell] == pmos) &&
      (!vdd || gmIdSwNear(result['vdd] vdd 0.0 1.0e-9)) &&
      (!vbsN || gmIdSwNear(result['vbsN] vbsN 0.0 1.0e-9)) &&
      (!vbsP || gmIdSwNear(result['vbsP] vbsP 0.0 1.0e-9))
  )
)

; Returns a table: 'label 'compared 'maxDeviation 'verdict, or nil if no
; reference block applies to this result's devices, bias and W/L.
procedure(gmIdSpGoldenEvaluate(result)
  let((row record checks check device wave yVec index actual expected deviation
       maxDeviation compared report worst)
    foreach(row gmIdSpGoldenTable()
      when(!record && gmIdSwNear(car(result['geometry]) car(row) 1.0e-9 1.0e-15) &&
           gmIdSwNear(cadr(result['geometry]) cadr(row) 1.0e-9 1.0e-15) &&
           gmIdSpGoldenFits(result nth(4 row))
        record = row))
    when(record
      checks = cadddr(record)
      maxDeviation = 0.0
      compared = 0
      foreach(check checks
        ; the sample at the check's current, found on any grid
        index = gmIdSpGridIndex(result car(check))
        when(fixp(index)
          device = result[cadr(check)]
          wave = gmIdXyMetric(device gmIdXySpec(caddr(check)))
          yVec = drGetWaveformYVec(wave)
          actual = drGetElem(yVec index)
          expected = cadddr(check)
          deviation = abs(actual - expected) / max(abs(expected) 1.0e-30)
          when(deviation >= maxDeviation
            maxDeviation = deviation
            worst = sprintf(nil "%s %s at %s: actual=%g golden=%g"
              if(cadr(check) == 'M0 then "NMOS" else "PMOS") car(gmIdXySpec(caddr(check)))
              gmIdSpCurrentText(car(check)) actual expected))
          compared = compared + 1))
      report = makeTable('gmIdSpGoldenReport nil)
      report['label] = caddr(record)
      report['compared] = compared
      report['maxDeviation] = maxDeviation
      report['worst] = worst
      report['verdict] = cond(
        (compared == 0 "NOT_COMPARED")
        (maxDeviation <= 2.0e-3 "MATCH")
        (maxDeviation <= 2.0e-2 "CLOSE")
        (t "MISMATCH"))
      report)
  )
)

procedure(gmIdSpGoldenReport(result)
  let((report)
    report = gmIdSpGoldenEvaluate(result)
    result['golden] = report
    when(report
      printf("  GOLDEN_CHECK %s vs %s: %d values, max deviation %s -> %s\n"
        result['resultKey] report['label] report['compared]
        strcat(sprintf(nil "%.4f" 100.0 * report['maxDeviation]) " percent") report['verdict])
      unless(report['verdict] == "MATCH"
        printf("    worst value: %s\n" report['worst])
        when(result['spectreMode] == "Spectre (classic)"
          printf("    note: this result used classic Spectre. If the reference values came from APS or Spectre X (ADE's usual modes), the two differ by up to about 0.3 percent at high current density. Use Spectre mode \"Same as ADE\" or \"APS\" to match ADE.\n"))))
    report
  )
)

procedure(gmIdGoldenCheck(key)
  let((result report)
    result = gmIdSpState['results][key]
    unless(result error("gmId: no result %L in memory; see gmIdListResults().\n" key))
    report = gmIdSpGoldenReport(result)
    unless(report
      printf("gmId: no reference value applies to %L: %s %s.\n" key gmIdSpGoldenFile()
        if(isFile(gmIdSpGoldenFile()) then "has no block for its W/L, devices and bias" else "does not exist (user guide, section 9)")))
    when(report report['verdict])
  )
)

; ---------------------------------------------------------------------------
; Plan (read-only checks) and start
; ---------------------------------------------------------------------------

; cfg: validated settings table from the Characterization window (gmIdMainCollect).
; Returns a batch record of the W/L still to run; nothing is created on disk
; or in the library. An existing run must have the same settings.
procedure(gmIdSpPlan(cfg tag spectreCommand rootFolder)
  let((batch spec root runDir entries row index job jobs spectre mode existing info
       diffs onDisk name seen geometry total done libName libraryMissing problem missing
       modes)
    gmIdSpDependencies()
    when(gmIdSpState['active]
      error("gmId backend: a run is already active; wait for it or use gmIdStopRun().\n"))
    when(gmIdGpState['busy]
      error("gmId backend: a bench build is in progress; wait for it to finish.\n"))
    unless(stringp(tag) && strlen(tag) <= 40 && pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" tag)
      error("gmId backend: run name must start with a letter and use at most 40 letters, digits or underscores.\n"))
    ; Every MOS pair the geometry adapter can size, of any PDK
    problem = gmIdGeoUnsupported(cfg['deviceLibrary] cfg['nmosCell] cfg['pmosCell]
                cfg['deviceParams])
    when(problem error("gmId backend: %s.\n" problem))
    modes = gmIdGeoPairModes(cfg['deviceLibrary] cfg['nmosCell] cfg['pmosCell]
              cfg['deviceParams])
    unless(cfg['biasMode] == 'diodeConnected
      error("gmId backend: only the diode-connected bench is supported.\n"))
    libName = car(cfg['targetLCV])
    libraryMissing = !ddGetObj(libName)
    when(libraryMissing && !pcreMatchp("^[A-Za-z][A-Za-z0-9_]*$" libName)
      error("gmId backend: bench library %L does not exist, and a new library needs a name of letters, digits and underscores.\n"
        libName))
    spec = gmIdSpSpec(cfg['sweepStart] cfg['sweepStop] cfg['sweepStep] cfg['sweepPerDecade])
    root = gmIdSpResolveRoot(rootFolder nil)
    unless(root
      ; Folder does not exist yet: check the name now, create it at start.
      root = gmIdSpSafePath(if(stringp(rootFolder) && rootFolder != "" then rootFolder
                               else gmIdSpDefaultRoot()) "results folder"))
    runDir = strcat(root "/" tag)
    when(isFile(runDir)
      error("gmId backend: %L is a file; choose another run name.\n" runDir))
    existing = isDir(runDir)
    unless(existing || libraryMissing || !ddGetObj(libName strcat("gmId_" tag))
      error("gmId backend: %s/gmId_%s already exists but run folder %L does not; choose another run name.\n"
        libName tag runDir))
    ; Model plan first: it reads the PDK CDF, which normally makes Virtuoso
    ; load the PDK's own SKILL (the CDF callbacks used to size each bench).
    ; Model files typed in the Characterization window replace the discovery.
    if(cfg['modelFiles] then
      ; Their sections follow the Corner (top_tt -> top_ss)
      entries = gmIdSpTypedModels(cfg)
      printf("  MODEL_PLAN_STATUS=USER (the Characterization window's Advanced options, Model files) ENTRIES=%L\n" entries)
    else
      entries = gmIdModelPlanForConfig(cfg)
      ; The corner chosen in the Characterization window
      unless(entries
        error("gmId backend: no automatic PDK model plan for corner %s: the discovery block above lists the model files it found. Choose another Corner, or open Advanced options in the Characterization window and type the PDK's corner file in Model files, with its section or without one (the Corner then picks it), for example /path/to/models/spectre/toplevel.scs (entries separated by ;), then press Validate.\n"
          gmIdSpCorner(cfg))))
    foreach(row entries
      unless(isFile(car(row))
        error("gmId backend: model file is missing: %L.\n" car(row))))
    missing = gmIdGeoMissingCallbacks(cfg['deviceLibrary] list(cfg['nmosCell] cfg['pmosCell])
                cfg['deviceParams])
    when(missing
      error("gmId backend: the %s CDF callback functions are not loaded in this Virtuoso session yet (%s). Open the Edit Properties form of any %s instance once (or start Create Instance with %s/%s and cancel), then press Validate again. (Device parameters: Model, W and L only needs no callbacks.)\n"
        cfg['deviceLibrary] buildString(missing " ") cfg['nmosCell] cfg['deviceLibrary] cfg['nmosCell]))
    onDisk = makeTable('gmIdSpRunGeometries nil)
    ; An existing run keeps its settings. When the form's differ, the plan
    ; names the differences (batch['otherSettings]) and has no W/L to run:
    ; Validate shows them like "nothing to run", and gmIdSpStart refuses it.
    when(existing
      info = gmIdSpReadRunConfig(runDir)
      onDisk = gmIdSpRunGeometries(runDir)
      diffs = append(gmIdSpRunDifferences(info cfg spec entries)
                gmIdSpModeDifference(info modes onDisk)))
    ; Every W/L of the form once, in form order, except those already done.
    index = 0
    total = 0
    done = 0
    foreach(geometry if(diffs then nil else cfg['geometryPairs])
      index = index + 1
      name = gmIdSpGeoName(geometry)
      unless(member(name seen)
        seen = cons(name seen)
        total = total + 1
        if((onDisk[name] && car(onDisk[name]) == "PASS") ||
           gmIdSpState['results][strcat(tag "/" name)] then
          done = done + 1
        else
          job = makeTable('gmIdSpJob nil)
          ; position in the validated W/L list: the verified factory's input
          job['pairIndex] = index
          job['geometry] = gmIdGeoCopyValue(geometry)
          job['folder] = name
          job['resultKey] = strcat(tag "/" name)
          job['previous] = when(onDisk[name] car(onDisk[name]))
          job['status] = "PLANNED"
          jobs = cons(job jobs))))
    spectre = gmIdSpFindExecutable(spectreCommand)
    unless(spectre
      error("gmId backend: Spectre %L not found in Virtuoso's PATH. Start Virtuoso from a shell where 'which spectre' works, or give the absolute path.\n"
        spectreCommand))
    mode = gmIdSpResolveMode(cfg['spectreMode])
    batch = makeTable('gmIdSpBatch nil)
    batch['revision] = gmIdToolboxRevision()
    batch['tag] = tag
    batch['status] = "PLANNED"
    batch['frozenConfig] = cfg
    batch['jobs] = reverse(jobs)
    batch['spec] = spec
    batch['root] = root
    batch['rootRequested] = rootFolder
    batch['runDir] = runDir
    batch['existingRun] = existing
    batch['geometryTotal] = total
    batch['alreadyDone] = done
    batch['nothingToDo] = null(jobs)
    batch['otherSettings] = diffs
    batch['libraryMissing] = libraryMissing
    batch['benchCell] = strcat("gmId_" tag)
    batch['scratchCell] = strcat("gmId_" tag "_tmp")
    batch['modelEntries] = gmIdGeoCopyValue(entries)
    batch['modelSource] = if(cfg['modelFiles] then "user" else "automatic")
    ; The corner, and what the discovery says about it (sections kept
    ; at another corner); an older run gets its corner line when extended
    batch['corner] = gmIdSpCorner(cfg)
    batch['modelNote] = gmIdSpModelNote(cfg)
    batch['runHasCorner] = !existing || (info && info["corner"] && t)
    batch['deviceModes] = gmIdGeoCopyValue(modes)
    batch['runHasModes] = !existing || (info && info["deviceParameters"] && t)
    batch['spectre] = spectre
    batch['spectreVersion] = gmIdSpSpectreVersion(spectre)
    batch['spectreMode] = car(mode)
    batch['spectreFlag] = cadr(mode)
    batch['spectreModeSource] = caddr(mode)
    batch['completed] = 0
    batch['failed] = 0
    batch['timerSerial] = 0
    batch
  )
)

; Settings, bench cell and every W/L of a new run (format 2).
procedure(gmIdSpWriteRunConfig(batch)
  let((port cfg job row)
    cfg = batch['frozenConfig]
    unwindProtect(
      progn(
        port = outfile(gmIdSpRunConfigPath(batch['runDir]))
        unless(port error("gmId backend: cannot write the run configuration file.\n"))
        fprintf(port "GMID_RUN_CONFIG 2\ntoolbox %s\nrunTag %s\ncreated %s\n"
          gmIdToolboxRevision() batch['tag] getCurrentTime())
        fprintf(port "deviceLibrary %s\nnmosCell %s\npmosCell %s\ntargetLibrary %s\nbench %s\n"
          cfg['deviceLibrary] cfg['nmosCell] cfg['pmosCell] car(cfg['targetLCV]) batch['benchCell])
        fprintf(port "vdd %s\nvbsN %s\nvbsP %s\ntemperature 27\n"
          gmIdSpNum(cfg['vdd]) gmIdSpNum(cfg['vbsN]) gmIdSpNum(cfg['vbsP]))
        gmIdSpWriteGrid(port batch['spec])
        fprintf(port "spectre %s\nspectreMode %s\nspectreFlag %s\n" batch['spectre] batch['spectreMode]
          if(batch['spectreFlag] == "" then "none" else batch['spectreFlag]))
        when(batch['spectreVersion] fprintf(port "spectreVersion %s\n" batch['spectreVersion]))
        foreach(row batch['modelEntries]
          fprintf(port "model %s%s\n" car(row) if(cadr(row) then strcat(" " cadr(row)) else "")))
        ; How the NMOS and the PMOS are sized; where the models came from
        gmIdSpWriteModesLine(port batch)
        ; The process corner of the automatic model plan
        when(batch['corner] fprintf(port "corner %s\n" batch['corner]))
        foreach(job batch['jobs] gmIdSpWriteGeometryLine(port job))
        t)
      when(port close(port)))
  )
)

; "deviceParameters callbacks generic" (NMOS, PMOS) and "modelSource user".
procedure(gmIdSpWriteModesLine(port batch)
  when(batch['deviceModes]
    fprintf(port "deviceParameters %s %s\n" car(batch['deviceModes]) cadr(batch['deviceModes])))
  when(batch['modelSource]
    fprintf(port "modelSource %s\n" batch['modelSource]))
  t
)

; A run's W/L are sized one way, recorded in its configuration
; (deviceParameters); a run without that line sized its W/L through the
; tsmcN65 PDK callbacks, so it takes only W/L sized the same way, unless none
; of its W/L passed.
procedure(gmIdSpModeDifference(info modes onDisk)
  let((saved name passed)
    saved = info["deviceParameters"]
    foreach(name getq(onDisk ?)
      when(car(onDisk[name]) == "PASS" passed = t))
    cond(
      (!modes nil)
      (saved
        unless(car(saved) == car(modes) && cadr(saved) == cadr(modes)
          list(sprintf(nil "device parameters NMOS %s, PMOS %s (now %s, %s)"
            car(saved) cadr(saved) car(modes) cadr(modes)))))
      ((passed && (car(modes) != "callbacks" || cadr(modes) != "callbacks"))
        list(sprintf(nil "device parameters: its W/L were sized by the PDK callbacks (now NMOS %s, PMOS %s)"
          car(modes) cadr(modes))))
      (t nil))
  )
)

procedure(gmIdSpWriteGeometryLine(port job)
  fprintf(port "geometry %s %s %s\n" gmIdSpNum(car(job['geometry])) gmIdSpNum(cadr(job['geometry]))
    job['folder])
)

; A run that gains W/L: append, never rewrite.
procedure(gmIdSpAppendRunConfig(batch)
  let((port job)
    unwindProtect(
      progn(
        port = outfile(gmIdSpRunConfigPath(batch['runDir]) "a")
        unless(port error("gmId backend: cannot add to the run configuration file.\n"))
        fprintf(port "extended %s toolbox %s spectreMode %s spectre %s\n"
          getCurrentTime() gmIdToolboxRevision() batch['spectreMode] batch['spectre])
        ; An older run gets the device parameters line once
        unless(batch['runHasModes] gmIdSpWriteModesLine(port batch))
        ; And its corner line (its model sections are the same)
        when(batch['corner] && !batch['runHasCorner]
          fprintf(port "corner %s\n" batch['corner]))
        foreach(job batch['jobs] gmIdSpWriteGeometryLine(port job))
        t)
      when(port close(port)))
  )
)

; Make the planned batch active and start the queue.
procedure(gmIdSpStart(batch)
  let((root job)
    gmIdSpDependencies()
    when(gmIdSpState['active]
      error("gmId backend: a run is already active.\n"))
    unless(batch && batch['status] == "PLANNED"
      error("gmId backend: start requires a freshly planned run.\n"))
    when(batch['otherSettings]
      error("gmId backend: run %s already exists with other settings: %s. Use a new run name, or set them back to add W/L to %s.\n"
        batch['tag] buildString(batch['otherSettings] "; ") batch['tag]))
    when(batch['nothingToDo]
      error("gmId backend: run %s already has all %d W/L of the form; nothing to run. Add W/L, or use a new run name.\n"
        batch['tag] batch['geometryTotal]))
    root = gmIdSpResolveRoot(batch['root] t)
    unless(root error("gmId backend: cannot create the results folder %L.\n" batch['root]))
    batch['root] = root
    batch['runDir] = strcat(root "/" batch['tag])
    ; Library first: a failure here leaves no half-made run folder behind.
    gmIdSpEnsureLibrary(car(batch['frozenConfig]['targetLCV]) batch['frozenConfig]['deviceLibrary])
    if(batch['existingRun] then
      unless(isDir(batch['runDir])
        error("gmId backend: run folder %L disappeared; press Validate again.\n" batch['runDir]))
    else
      when(isDir(batch['runDir]) || isFile(batch['runDir])
        error("gmId backend: %L appeared after Validate; press Validate again.\n" batch['runDir]))
      unless(createDir(batch['runDir])
        error("gmId backend: cannot create %L.\n" batch['runDir])))
    batch['runDir] = gmIdSpSafePath(gmIdNlResolvePath(batch['runDir]) "run folder")
    foreach(job batch['jobs] gmIdSpSetAside(batch['runDir] job['folder]))
    if(batch['existingRun] then
      gmIdSpAppendRunConfig(batch)
    else
      gmIdSpWriteRunConfig(batch))
    ; The run's one bench cell exists: every new W/L uses the scratch cell.
    batch['benchReady] = when(ddGetObj(car(batch['frozenConfig]['targetLCV]) batch['benchCell]) t)
    batch['status] = "RUNNING"
    batch['started] = getCurrentTime()
    gmIdSpState['runs][batch['tag]] = batch
    gmIdSpState['active] = batch
    gmIdSpState['lastRun] = batch
    printf("\ngmId run %s: STARTED %d W/L%s, Idc %s, 27 C.\n"
      batch['tag] length(batch['jobs])
      if(batch['alreadyDone] > 0 then sprintf(nil " (added to %d already done)" batch['alreadyDone]) else "")
      gmIdSpSweepText(batch['spec]))
    printf("  RESULTS=%L\n  SPECTRE=%L%s MODEL_ENTRIES=%d %s\n  SPECTRE_MODE=%s (%s)\n"
      batch['runDir] batch['spectre]
      if(batch['spectreVersion] then sprintf(nil " (%s)" batch['spectreVersion]) else "")
      length(batch['modelEntries])
      cond(
        ((batch['modelSource] == "user" && batch['corner])
          sprintf(nil "MODEL_FILES=USER CORNER=%s" batch['corner]))
        (batch['corner] sprintf(nil "CORNER=%s" batch['corner]))
        (t "MODEL_FILES=USER"))
      batch['spectreMode] batch['spectreModeSource])
    gmIdSpSchedule(batch 1)
    batch['tag]
  )
)

; ---------------------------------------------------------------------------
; Queue: one timer at a time, serial-checked; the IPC exit callback re-arms it
; ---------------------------------------------------------------------------

procedure(gmIdSpSchedule(batch delay)
  let((serial outcome)
    when(eq(batch gmIdSpState['active])
      serial = batch['timerSerial] + 1
      batch['timerSerial] = serial
      outcome = errset(hiRegTimer(sprintf(nil "gmIdSpTick(%L %d)" batch['tag] serial) delay) t)
      if(outcome && car(outcome) then
        batch['timerPending] = t
      else
        batch['timerPending] = nil
        printf("gmId run %s: timer registration failed; run gmIdResumeRun() to continue.\n" batch['tag])))
    batch['timerPending]
  )
)

procedure(gmIdSpTick(tag serial)
  let((batch outcome)
    batch = gmIdSpState['active]
    when(batch && batch['tag] == tag && batch['timerSerial] == serial &&
         batch['timerPending] && !batch['tickBusy]
      batch['timerPending] = nil
      batch['tickBusy] = t
      outcome = errset(gmIdSpAdvance(batch) t)
      batch['tickBusy] = nil
      unless(outcome
        gmIdSpFinish(batch "RUN_FAILED"
          "Internal queue error (see the CIW error above). Finished W/L are saved on disk.")))
    t
  )
)

procedure(gmIdSpNextJob(batch)
  let((job found)
    foreach(job batch['jobs]
      when(!found && job['status] == "PLANNED" found = job))
    found
  )
)

procedure(gmIdSpAdvance(batch)
  let((job next)
    job = batch['currentJob]
    next = gmIdSpNextJob(batch)
    cond(
      (job && job['status] == "FINALIZE_PENDING"
        gmIdSpFinalize(batch job)
        gmIdSpSchedule(batch 2))
      (job
        ; Spectre is running: the IPC exit callback re-arms the queue.
        nil)
      (batch['stopRequested]
        if(batch['stopStatus] then
          gmIdSpFinish(batch batch['stopStatus] batch['stopReason])
        else
          gmIdSpFinish(batch "RUN_STOPPED" "Stopped on request; the remaining W/L were not started.")))
      (next
        batch['currentJob] = next
        gmIdSpStartJob(batch next)
        unless(batch['currentJob] gmIdSpSchedule(batch 2)))
      (t
        cond(
          (batch['failed] == 0
            gmIdSpFinish(batch "RUN_PASS" sprintf(nil "All %d W/L passed." batch['completed])))
          ; Only out-of-range W/L were left to go on with
          (batch['completed] == 0
            gmIdSpFinish(batch "RUN_FAILED"
              if(batch['outOfRange] == batch['failed] then
                "No W/L fits the size range of the device's model (Spectre CMI-2440): choose W/L inside the ranges printed above (MODEL_BINS) or in the PDK's documentation, then press Build and run again."
              else
                "No W/L passed. Fix the cause, then press Build and run again.")))
          (fixp(batch['outOfRange])
            gmIdSpFinish(batch "RUN_DONE_WITH_FAILURES"
              sprintf(nil "Some W/L failed (%d outside the size range of the device's model); the passed ones are saved. Remove the out-of-range W/L from the form; Build and run again retries the other failed ones."
                batch['outOfRange])))
          (t
            gmIdSpFinish(batch "RUN_DONE_WITH_FAILURES"
              "Some W/L failed; the passed ones are saved. Build and run again retries the failed ones.")))))
    t
  )
)

procedure(gmIdSpStartJob(batch job)
  let((outcome)
    job['status] = "PREPARING"
    printf("gmId run %s: %s (%d/%d): building bench and deck...\n"
      batch['tag] gmIdSpGeoText(job['geometry])
      batch['completed] + batch['failed] + 1 length(batch['jobs]))
    outcome = errset(progn(gmIdSpPrepare(batch job) gmIdSpLaunch(batch job)) t)
    unless(outcome
      gmIdSpJobFailed(batch job
        sprintf(nil "%s failed; see the CIW error above and %s" job['status]
          if(job['detailLog] then job['detailLog] else "the run folder"))))
    t
  )
)

procedure(gmIdSpJobFailed(batch job reason)
  job['failedAt] = job['status]
  job['status] = "FAILED"
  job['reason] = reason
  batch['failed] = batch['failed] + 1
  when(eq(batch['currentJob] job) batch['currentJob] = nil)
  gmIdSpTrace(job "FAILED" reason)
  errset(gmIdSpWriteManifest(job nil "FAILED") nil)
  printf("gmId run %s: %s FAILED at %s: %s\n" batch['tag] gmIdSpGeoText(job['geometry]) job['failedAt] reason)
  when(job['sampleFailure]
    printf("  REJECTED_SAMPLE device=%L sample=%L Idc=%g A reason=%L actual=%g expected=%g\n"
      job['sampleFailure]['instance] job['sampleFailure]['sample]
      job['sampleFailure]['current] job['sampleFailure]['reason]
      job['sampleFailure]['actual] job['sampleFailure]['expected]))
  ; A W/L outside the model's size range (CMI-2440) says nothing
  ; about the others: the run goes on.
  when(job['sizeOutOfRange]
    batch['outOfRange] = if(fixp(batch['outOfRange]) then batch['outOfRange] + 1 else 1)
    printf("gmId run %s: %s is outside the size range of the device's model%s.\n"
      batch['tag] gmIdSpGeoText(job['geometry])
      if(!batch['stopRequested] && gmIdSpNextJob(batch) then "; the run goes on with the next W/L" else "")))
  ; Nothing passed yet: the cause is probably common to every W/L. Stop early.
  when(batch['completed] == 0 && !batch['stopRequested] && !job['sizeOutOfRange]
    batch['stopRequested] = t
    batch['stopStatus] = "RUN_FAILED"
    batch['stopReason] = if(fixp(batch['outOfRange]) then
        sprintf(nil "%s failed and no W/L has passed yet, so the run stopped. Fix the cause, then press Build and run again."
          gmIdSpGeoText(job['geometry]))
      else
        sprintf(nil "The first attempted W/L (%s) failed, so the run stopped. Fix the cause, then press Build and run again."
          gmIdSpGeoText(job['geometry])))
    printf("gmId run %s: stopping because %s.\n" batch['tag]
      if(fixp(batch['outOfRange]) then "no W/L has passed yet" else "the first attempted W/L failed")))
  t
)

; ---------------------------------------------------------------------------
; Per-W/L preparation: bench, deck, checks, launch script
; ---------------------------------------------------------------------------

; T when both devices of the batch are sized the generic way.
procedure(gmIdSpGenericPair(batch)
  let((modes)
    modes = batch['deviceModes]
    modes && car(modes) == "generic" && cadr(modes) == "generic"
  )
)

; The seven deck statements of a W/L from the settings alone, for a
; pair of generic devices whose bench could not be built: the records
; gmIdNlExpected reads back from a saved bench (model, nodes in the cell's
; netlist order, parameters), with the sources at the configured values.
procedure(gmIdSpExpectedFromSettings(job cfg)
  let((expected row name cell statement record termMap)
    expected = makeTable('gmIdNlExpectedStatements nil)
    foreach(row list(
        list("M0" cfg['nmosCell] list(list("D" "drain_gate_nmos") list("G" "drain_gate_nmos")
                                      list("S" "0") list("B" "vbs_nmos_net")))
        list("M1" cfg['pmosCell] list(list("D" "drain_gate_pmos") list("G" "drain_gate_pmos")
                                      list("S" "vdd") list("B" "vbs_pmos_net"))))
      name = car(row)
      cell = cadr(row)
      unless(gmIdGeoCellMode(cfg['deviceLibrary] cell cfg['deviceParams]) == "generic"
        error("gmId backend: %s/%s is not a generic device; it needs its bench.\n"
          cfg['deviceLibrary] cell))
      statement = gmIdGeoGenericCellStatement(cfg['deviceLibrary] cell
                    car(job['geometry]) cadr(job['geometry]))
      termMap = gmIdGeoTermMap(cfg['deviceLibrary] cell)
      record = makeTable('gmIdNlStatement nil)
      record['model] = car(statement)
      record['nodes] = gmIdGeoDeckNodes(cfg['deviceLibrary] cell caddr(row))
      record['roles] = termMap['order]
      record['parameters] = cadr(statement)
      expected[name] = record)
    foreach(row list(
        list("V1" "vsource" list("vdd" "0") cfg['vdd])
        list("V0" "vsource" list("vbs_nmos_net" "0") cfg['vbsN])
        list("V2" "vsource" list("vbs_pmos_net" "vdd") cfg['vbsP])
        list("I0" "isource" list("vdd" "drain_gate_nmos") cfg['sweepStart])
        list("I1" "isource" list("drain_gate_pmos" "0") cfg['sweepStart]))
      record = makeTable('gmIdNlStatement nil)
      record['model] = cadr(row)
      record['nodes] = caddr(row)
      record['parameters] = list(list("dc" 1.0 * cadddr(row)))
      expected[car(row)] = record)
    expected
  )
)

procedure(gmIdSpPrepare(batch job)
  let((cfg lcv build geoDir libName built benchless)
    cfg = batch['frozenConfig]
    when(gmIdGpState['busy]
      error("gmId backend: another bench build is active.\n"))
    geoDir = strcat(batch['runDir] "/" job['folder])
    when(isDir(geoDir) || isFile(geoDir)
      error("gmId backend: folder %L already exists.\n" geoDir))
    unless(createDir(geoDir) error("gmId backend: cannot create %L.\n" geoDir))
    geoDir = gmIdSpSafePath(gmIdNlResolvePath(geoDir) "W/L folder")
    job['geoDir] = geoDir
    job['detailLog] = strcat(geoDir "/gmId_detail.log")
    job['eventLog] = strcat(geoDir "/gmId_events.log")
    job['processLog] = strcat(geoDir "/spectre_process.log")
    job['netlistDir] = strcat(geoDir "/netlist")
    job['psfDir] = strcat(geoDir "/psf")
    job['deckPath] = strcat(job['netlistDir] "/input.scs")
    job['spectreLog] = strcat(job['psfDir] "/spectre.out")
    job['launchScript] = strcat(geoDir "/launch_spectre.sh")
    job['runTag] = batch['tag]
    job['deviceLibrary] = cfg['deviceLibrary]
    job['nmosCell] = cfg['nmosCell]
    job['pmosCell] = cfg['pmosCell]
    job['vdd] = cfg['vdd]
    job['vbsN] = cfg['vbsN]
    job['vbsP] = cfg['vbsP]
    job['start] = batch['spec]['start]
    job['stop] = batch['spec]['stop]
    job['step] = batch['spec]['step]
    job['gridType] = batch['spec]['gridType]
    job['pointsPerDecade] = batch['spec]['pointsPerDecade]
    job['pointCount] = batch['spec]['pointCount]
    job['modelEntries] = batch['modelEntries]
    job['corner] = batch['corner]
    job['deviceModes] = batch['deviceModes]
    job['spectreMode] = batch['spectreMode]
    job['spectreFlag] = batch['spectreFlag]
    job['spectreVersion] = batch['spectreVersion]
    unless(createDir(job['netlistDir]) && createDir(job['psfDir])
      error("gmId backend: cannot create netlist/psf folders in %L.\n" geoDir))
    gmIdSpTrace(job "PREPARE_BEGIN" job['geometry])
    ; 1. Verified bench factory (CDF callbacks, saved read-back), logged to
    ;    file. The run's first W/L builds its one bench cell; every other W/L
    ;    uses a scratch cell that is deleted after the read-back.
    libName = car(cfg['targetLCV])
    job['scratch] = batch['benchReady]
    job['benchCell] = if(job['scratch] then batch['scratchCell] else batch['benchCell])
    when(job['scratch]
      gmIdSpDeleteCell(libName job['benchCell] "the scratch cell"))
    job['status] = "BUILDING_BENCH"
    unwindProtect(
      progn(
        lcv = gmIdSpBuildLogged(job cfg)
        cond(
          (lcv
            build = gmIdGpState['byLCV][gmIdSwSourceKey(lcv)]
            unless(build && build['status] == "SELECTED_GEOMETRY_PASS" &&
                   build['savedReadbackVerified] && build['expectedStatements] &&
                   build['pairIndex] == job['pairIndex] &&
                   equal(build['geometry] job['geometry])
              error("gmId backend: factory record for %s does not match the job.\n"
                gmIdSpGeoText(job['geometry])))
            built = t)
          ; Generic devices need no bench: their deck statements
          ; follow from the settings alone
          (gmIdSpGenericPair(batch)
            printf("gmId run %s: %s: NOTE the bench schematic could not be built (the error above; details in %s). Both devices are generic, so the deck is written from the settings without it.\n"
              batch['tag] gmIdSpGeoText(job['geometry]) job['detailLog])
            benchless = t)
          (t
            error("gmId backend: bench build for %s failed; details in %s\n"
              gmIdSpGeoText(job['geometry]) job['detailLog]))))
      ; A failed build leaves no half-made bench behind (its log has the cause).
      unless(built gmIdSpDeleteCell(libName job['benchCell] "the unfinished bench cell")))
    if(benchless then
      job['benchLCV] = nil
      job['expected] = gmIdSpExpectedFromSettings(job cfg)
      gmIdSpTrace(job "BENCHLESS_DECK" "generic devices: statements from the settings")
    else
      job['benchLCV] = list(libName batch['benchCell] "schematic")
      job['expected] = build['expectedStatements]
      if(job['scratch] then
        gmIdSpDeleteCell(libName job['benchCell] "the scratch cell")
      else
        batch['benchReady] = t)
      gmIdSpTrace(job "BENCH_PASS" lcv))
    ; 2-3. Deck, save include, and verified deck checks.
    job['status] = "WRITING_DECK"
    job['saveInclude] = gmIdSwSaveInclude(geoDir)
    gmIdSpWriteDeck(job)
    job['status] = "CHECKING_DECK"
    gmIdSpCheckDeckLogged(job)
    gmIdSpTrace(job "DECK_PASS" job['deckPath])
    ; 4. Launch script (all paths single-quoted inside the script).
    gmIdSpWriteScript(job batch['spectre])
    job['command] = strcat("/bin/sh " job['launchScript])
    t
  )
)

procedure(gmIdSpWriteDeck(job)
  let((port entry name record row value statement i)
    unwindProtect(
      progn(
        port = outfile(job['deckPath])
        unless(port error("gmId backend: cannot write %L.\n" job['deckPath]))
        fprintf(port "// gm/Id Toolbox %s: Spectre deck written by the Toolbox (no ADE/maestro)\n" gmIdToolboxRevision())
        if(job['benchLCV] then
          fprintf(port "// run %s %s W=%s L=%s bench %s/%s/%s%s\n" job['runTag] job['folder]
            gmIdSpNum(car(job['geometry])) gmIdSpNum(cadr(job['geometry]))
            car(job['benchLCV]) cadr(job['benchLCV]) caddr(job['benchLCV])
            if(job['scratch] then sprintf(nil " (statements from scratch cell %s, deleted)" job['benchCell]) else ""))
        else
          ; Generic devices, no bench (it could not be built)
          fprintf(port "// run %s %s W=%s L=%s no bench schematic: generic devices, statements from the settings\n"
            job['runTag] job['folder] gmIdSpNum(car(job['geometry])) gmIdSpNum(cadr(job['geometry]))))
        when(job['spectreMode]
          fprintf(port "// Spectre mode %s: run as  spectre input.scs%s\n" job['spectreMode]
            gmIdSpFlagText(job['spectreFlag])))
        fprintf(port "simulator lang=spectre\nglobal 0\n")
        fprintf(port "parameters Idc=%s\n" gmIdSpNum(job['start]))
        foreach(entry job['modelEntries]
          if(cadr(entry) then
            fprintf(port "include \"%s\" section=%s\n" car(entry) cadr(entry))
          else
            fprintf(port "include \"%s\"\n" car(entry))))
        foreach(name list("M0" "M1" "V1" "V0" "V2" "I0" "I1")
          record = job['expected][name]
          unless(record error("gmId backend: expected statement %s is missing.\n" name))
          statement = sprintf(nil "%s (%s) %s" name buildString(record['nodes] " ") record['model])
          foreach(row record['parameters]
            value = if(member(name list("I0" "I1")) then "Idc" else gmIdSpParamText(cadr(row)))
            statement = strcat(statement " " car(row) "=" value))
          when(member(name list("V1" "V0" "V2" "I0" "I1"))
            statement = strcat(statement " type=dc"))
          fprintf(port "%s\n" statement))
        fprintf(port "simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 scalem=1.0 scale=1.0 gmin=1e-12 rforce=1 maxnotes=5 maxwarns=5 digits=5 cols=80 pivrel=1e-3\n")
        if(job['gridType] == "log" then
          ; Explicit sweep values: exactly the grid the collector checks.
          fprintf(port "dc dc param=Idc values=[")
          for(i 0 job['pointCount] - 1
            fprintf(port "%s%s" if(i == 0 then "" else if(remainder(i 6) == 0 then " \\\n    " else " "))
              gmIdSpNum(gmIdVeCurrent(job i))))
          fprintf(port "] oppoint=rawfile maxiters=150 maxsteps=10000 annotate=status\n")
        else
          fprintf(port "dc dc param=Idc start=%s stop=%s step=%s oppoint=rawfile maxiters=150 maxsteps=10000 annotate=status\n"
            gmIdSpNum(job['start]) gmIdSpNum(job['stop]) gmIdSpNum(job['step])))
        fprintf(port "saveOptions options save=allpub\n")
        fprintf(port "include \"%s\"\n" job['saveInclude])
        t)
      when(port close(port)))
  )
)

procedure(gmIdSpWriteScript(job spectre)
  let((port)
    unwindProtect(
      progn(
        port = outfile(job['launchScript])
        unless(port error("gmId backend: cannot write %L.\n" job['launchScript]))
        fprintf(port "#!/bin/sh\n")
        fprintf(port "# gm/Id Toolbox: runs ONE Spectre DC sweep; written by Virtuoso.\n")
        fprintf(port "cd %s || exit 126\n" gmIdSpShellQuote(job['netlistDir]))
        fprintf(port "SPECTRE_EXE=%s\n" gmIdSpShellQuote(spectre))
        fprintf(port "if [ ! -x \"$SPECTRE_EXE\" ]; then\n")
        fprintf(port "  echo \"gmId: Spectre executable not found: $SPECTRE_EXE\" >&2\n")
        fprintf(port "  exit 127\nfi\n")
        fprintf(port "echo \"gmId: $SPECTRE_EXE input.scs%s (cwd $(pwd)); console in ../spectre_console.log\"\n"
          gmIdSpFlagText(job['spectreFlag]))
        ; Console output goes to a file so the IPC channel carries almost nothing.
        ; The mode flag (+aps, +preset=cx or none) comes from gmIdSpResolveMode only.
        fprintf(port "exec \"$SPECTRE_EXE\" input.scs +escchars +log ../psf/spectre.out -format psfbin -raw ../psf%s >../spectre_console.log 2>&1\n"
          gmIdSpFlagText(job['spectreFlag]))
        t)
      when(port close(port)))
  )
)

; ---------------------------------------------------------------------------
; Launch, IPC exit callback, finalize
; ---------------------------------------------------------------------------

procedure(gmIdSpLaunch(batch job)
  let((outcome event)
    job['status] = "RUNNING"
    job['launching] = t
    job['earlyCompletions] = nil
    gmIdSpTrace(job "LAUNCH_BEGIN" job['command])
    outcome = errset(ipcBeginProcess(job['command] "" nil nil 'gmIdSpFinished job['processLog]) t)
    when(outcome job['ipcId] = car(outcome))
    job['launching] = nil
    unless(job['ipcId]
      error("gmId backend: ipcBeginProcess did not start Spectre for %s.\n" job['folder]))
    gmIdSpTrace(job "LAUNCH_RETURN" job['ipcId])
    printf("gmId run %s: %s: Spectre started (%d points); log %s\n"
      batch['tag] gmIdSpGeoText(job['geometry]) job['pointCount] job['spectreLog])
    ; A very fast exit may arrive before ipcBeginProcess returned its handle.
    foreach(event reverse(job['earlyCompletions])
      when(eq(car(event) job['ipcId]) gmIdSpFinished(car(event) cadr(event))))
    job['earlyCompletions] = nil
    t
  )
)

procedure(gmIdSpFinished(childId exitStatus)
  let((batch job)
    batch = gmIdSpState['active]
    when(batch job = batch['currentJob])
    when(job
      if(job['launching] && !job['ipcId] then
        job['earlyCompletions] = cons(list(childId exitStatus) job['earlyCompletions])
      else
        when(eq(job['ipcId] childId) && job['status] == "RUNNING" && !job['completionReceived]
          job['completionReceived] = t
          job['exitStatus] = exitStatus
          job['status] = "FINALIZE_PENDING"
          gmIdSpTrace(job "PROCESS_EXIT" exitStatus)
          gmIdSpSchedule(batch 5))))
    t
  )
)

procedure(gmIdSpCollect(job)
  let((context result key pmosPolarity)
    pmosPolarity = -1.0
    context = gmIdSwDataContext(job['psfDir])
    result = makeTable('gmIdSpResult nil)
    foreach(key list('runTag 'folder 'geometry 'start 'stop 'step 'pointCount
                     'gridType 'pointsPerDecade
                     'vdd 'vbsN 'vbsP 'deviceLibrary 'nmosCell 'pmosCell 'benchLCV
                     'modelEntries 'resultKey 'spectreMode 'corner)
      result[key] = gmIdGeoCopyValue(job[key]))
    result['temperature] = 27.0
    result['psfDirectory] = context['directory]
    result['history] = job['resultKey]
    result['scope] = "DIRECT_SPECTRE_DIODE_CURRENT_SWEEP"
    result['backendRevision] = gmIdToolboxRevision()
    result['M0] = gmIdSwDevice(context "M0" job 1.0 job['vbsN])
    result['M1] = gmIdSwDevice(context "M1" job pmosPolarity job['vbsP])
    unless(gmIdSwCacheCheck(result)
      error("gmId backend: native waveform cache check failed.\n"))
    unless(errset(gmIdSpExtras(result) t)
      printf("  NOTE: gm/cgg, gm/W, gds/Id, Vov, fT not computed for %s yet (the dashboard retries); gm/Id, gm/gds, Id/W are unaffected.\n"
        job['resultKey]))
    result['simulationVerified] = t
    result['nativeVectorsMaterialized] = t
    result
  )
)

; "1.2 mA (NMOS), 0.4 mA (PMOS)": first current with |Vgs| > VDD, or nil.
procedure(gmIdSpVddNote(result)
  let((key device parts)
    foreach(key list('M0 'M1)
      device = result[key]
      when(device && fixp(device['aboveVddFrom])
        parts = cons(sprintf(nil "%s (%s)" gmIdSpCurrentText(device['aboveVddCurrent])
          if(key == 'M0 then "NMOS" else "PMOS")) parts)))
    when(parts buildString(reverse(parts) ", "))
  )
)

; "4.06 mA (NMOS, up to 3.1%)": the first current from which the
; channel current is below Idc (current through the gate or bulk at high
; bias, vector engine v0.3), and the largest share lost, or nil.
procedure(gmIdSpLostNote(result)
  let((key device parts)
    foreach(key list('M0 'M1)
      device = result[key]
      when(device && fixp(device['currentLostFrom])
        parts = cons(sprintf(nil "%s (%s, up to %.2g%%)"
          gmIdSpCurrentText(device['currentLostCurrent])
          if(key == 'M0 then "NMOS" else "PMOS")
          100.0 * device['currentLostMax]) parts)))
    when(parts buildString(reverse(parts) ", "))
  )
)

; "4.9 mA (PMOS: gm not positive)": where a device's valid data end
; beyond |Vgs| = VDD (vector engine v0.4), or nil.
procedure(gmIdSpInvalidNote(result)
  let((key device parts)
    foreach(key list('M0 'M1)
      device = result[key]
      when(device && fixp(device['invalidFrom])
        parts = cons(sprintf(nil "%s (%s: %s)" gmIdSpCurrentText(device['invalidCurrent])
          if(key == 'M0 then "NMOS" else "PMOS") device['invalidReason]) parts)))
    when(parts buildString(reverse(parts) ", "))
  )
)

; The number of valid samples of a device: all of them, or those
; before device['invalidFrom].
procedure(gmIdSpValidCount(result device)
  if(device && fixp(device['invalidFrom]) && device['invalidFrom] < result['pointCount] then
    device['invalidFrom]
  else
    result['pointCount])
)

procedure(gmIdSpSummaryLine(result key)
  let((device a b c n)
    device = result[key]
    a = drGetWaveformYVec(device['gmOverId])
    b = drGetWaveformYVec(device['gmOverGds])
    c = drGetWaveformYVec(device['idOverW])
    ; The ranges end at the last valid sample
    n = gmIdSpValidCount(result device) - 1
    sprintf(nil "%s gm/Id=%.4g..%.4g (1/V) gm/gds=%.4g..%.4g (V/V) Id/W=%.4g..%.4g (A/m)"
      if(key == 'M0 then "NMOS" else "PMOS")
      drGetElem(a 0) drGetElem(a n) drGetElem(b 0) drGetElem(b n)
      drGetElem(c 0) drGetElem(c n))
  )
)

; The ERROR (and FATAL) messages of a Spectre log, each with its
; continuation lines joined into one line (at most limit of them, each at
; most 400 characters); nil when the file has none or cannot be read.
procedure(gmIdSpSpectreErrors(path @optional (limit 3))
  let((port line words block blocks indented result text count)
    when(stringp(path) && isFile(path)
      unwindProtect(
        progn(
          port = infile(path)
          while(port && gets(line port)
            words = parseString(line " \t\r\n")
            indented = pcreMatchp("^[ \t]" line)
            cond(
              ((words && pcreMatchp("^(ERROR|FATAL)" car(words)))
                when(block blocks = cons(block blocks))
                block = buildString(words " "))
              ((block && words && indented &&
                !pcreMatchp("^(ERROR|FATAL|WARNING|Warning|Notice|Error|Info)" car(words)))
                block = strcat(block " " buildString(words " ")))
              (block
                blocks = cons(block blocks)
                block = nil)))
          when(block blocks = cons(block blocks))
          t)
        when(port close(port))))
    count = 0
    foreach(text reverse(blocks)
      when(count < limit
        count = count + 1
        result = cons(if(strlen(text) > 400 then strcat(substring(text 1 397) "...") else text)
                   result)))
    reverse(result)
  )
)

; What to do about a Spectre error message, or nil.
procedure(gmIdSpSpectreHint(text)
  cond(
    ; TsmcN65 nmos_rf/pmos_rf at 5u/280n
    (gmIdSpOutOfRangeP(text)
      "this W/L is outside the length/width range of every bin of the device's model. Such a device accepts only some sizes (RF devices: fixed finger widths and lengths); choose W/L inside its ranges (MODEL_BINS below, or the PDK's documentation)")
    (pcreMatchp("SFE-23|undefined model or subcircuit" text)
      "the model files do not define the device's model: check the model files and their section (the Characterization window's Corner, or Advanced options, Model files; blank = automatic discovery)")
    (pcreMatchp("[Cc]annot open|[Cc]ould not open|[Uu]nable to open|No such file" text)
      "a file could not be read: check the model file paths (the Characterization window's Advanced options, Model files)")
    (pcreMatchp("not a valid parameter|[Uu]nknown parameter|is not a parameter|[Ii]nvalid parameter|[Uu]nrecognized parameter" text)
      "the device's model does not take one of the deck's instance parameters: to report it, attach psf/spectre.out and the device report (gmIdDeviceReport) to an issue on the Toolbox's GitHub page")
    (pcreMatchp("[Nn]o DC solution|did not converge|[Cc]onvergence" text)
      "the DC sweep did not converge: check VDD, the body bias and the current range (Stop)")
    (pcreMatchp("[Ll]icense" text)
      "Spectre could not get a license: try again, or another Spectre mode")
    (t nil))
)

; A Spectre error saying that an instance's W/L fits no bin of its
; binned model (CMI-2440, "does not fit the given lmax-lmin ... range").
procedure(gmIdSpOutOfRangeP(text)
  stringp(text) && pcreMatchp("CMI-2440|does not fit the given lmax-lmin" text)
)

; From a CMI-2440 message, list(modelFile modelName): the file is the
; first quoted path, the model the last part of the group name, the word
; before "group" (`M0.nch_rf' -> nch_rf). nil when the message has neither.
procedure(gmIdSpBinSource(text)
  let((parts path group name word previous)
    parts = parseString(text "\"")
    path = when(length(parts) >= 2 cadr(parts))
    foreach(word parseString(text " \t")
      when(!group && previous && pcreMatchp("^group[.,;:]?$" word)
        group = buildString(parseString(previous "`'\"") ""))
      previous = word)
    when(stringp(group) && group != ""
      name = car(last(parseString(group "."))))
    when(stringp(path) && pcreMatchp("^/" path) && stringp(name) &&
         pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*$" name)
      list(path name))
  )
)

; The size limits of the bins of a binned model, read from a model
; file as text: one table per bin "model NAME.N ..." with the numeric
; lmin/lmax/wmin/wmax found on its line or its "+" continuation lines.
; Protected (encrypted) regions are skipped; at most 400000 lines are read;
; nothing is evaluated. nil when the file has no such bins.
; Stats (a table), when given, gets 'lines (read) and 'protectedLines.
procedure(gmIdSpReadBins(path name @optional stats)
  let((port line tokens first current bins lineCount protected key value
       binPattern protectPattern unprotectPattern i protectedCount)
    binPattern = pcreCompile(sprintf(nil "^%s[.][0-9]+$" lowerCase(name)))
    protectPattern = pcreCompile("(?i)(begin_protected|^[ \t]*protect([ \t]|$)|pragma[ \t]+protect[ \t]+begin)")
    unprotectPattern = pcreCompile("(?i)(end_protected|^[ \t]*unprotect([ \t]|$)|pragma[ \t]+protect[ \t]+end)")
    lineCount = 0
    protectedCount = 0
    when(isFile(path)
      unwindProtect(
        progn(
          port = infile(path)
          while(port && lineCount < 400000 && gets(line port)
            lineCount = lineCount + 1
            when(pcreExecute(protectPattern line) protected = t current = nil)
            when(protected protectedCount = protectedCount + 1)
            when(pcreExecute(unprotectPattern line) protected = nil)
            tokens = parseString(line " \t\r\n=()")
            first = car(tokens)
            unless(protected || !first || pcreMatchp("^(//|[*])" first)
              cond(
                (lowerCase(first) == "model"
                  current = nil
                  when(cadr(tokens) && pcreExecute(binPattern lowerCase(cadr(tokens)))
                    current = makeTable('gmIdSpModelBin nil)
                    bins = cons(current bins)))
                (pcreMatchp("^[+]" first)
                  tokens = parseString(line " \t\r\n=()+"))
                (t current = nil))
              when(current
                i = tokens
                while(i && cdr(i)
                  key = lowerCase(car(i))
                  value = cadr(i)
                  when(member(key list("lmin" "lmax" "wmin" "wmax")) && gmIdGeoLiteralP(value)
                    current[key] = cdfParseFloatString(value))
                  i = cdr(i)))))
          t)
        when(port close(port))))
    when(stats
      stats['lines] = lineCount
      stats['protectedLines] = protectedCount)
    reverse(bins)
  )
)

; "L 60n..120n; W 600n..1.2u, 1.2u..3u (12 bins of nmos_rf in
; models.scs)" for the model of a CMI-2440 message, or nil.
; When the file has no readable bins of that model (an encrypted model
; file: none printed), says so, with how much of it is encrypted.
procedure(gmIdSpModelBins(text)
  let((source bins bin lRanges wRanges range count seen key stats)
    source = gmIdSpBinSource(text)
    stats = makeTable('gmIdSpBinStats nil)
    bins = when(source && isFile(car(source))
             car(errset(gmIdSpReadBins(car(source) cadr(source) stats) nil)))
    foreach(bin bins
      ; distinct bins: a file may repeat them for each corner section
      key = when(numberp(bin["lmin"]) && numberp(bin["lmax"]) && numberp(bin["wmin"]) &&
                 numberp(bin["wmax"])
              sprintf(nil "%g %g %g %g" bin["lmin"] bin["lmax"] bin["wmin"] bin["wmax"]))
      when(key && !member(key seen)
        seen = cons(key seen)
        count = if(count then count + 1 else 1)
        range = sprintf(nil "%s..%s" gmIdGeoSiText(bin["lmin"]) gmIdGeoSiText(bin["lmax"]))
        unless(member(range lRanges) lRanges = cons(range lRanges))
        range = sprintf(nil "%s..%s" gmIdGeoSiText(bin["wmin"]) gmIdGeoSiText(bin["wmax"]))
        unless(member(range wRanges) wRanges = cons(range wRanges))))
    cond(
      (count
        sprintf(nil "L %s; W %s (in meters; %d %s of %s in %s). A W/L must lie inside the L and W ranges of one bin"
          buildString(reverse(lRanges) ", ") buildString(reverse(wRanges) ", ")
          count if(count == 1 then "bin" else "bins") cadr(source)
          car(last(parseString(car(source) "/")))))
      ((source && fixp(stats['lines]))
        sprintf(nil "no readable size limits in %s (%d lines read, %d of them encrypted): the PDK's documentation lists the sizes this device accepts"
          car(last(parseString(car(source) "/"))) stats['lines]
          if(fixp(stats['protectedLines]) then stats['protectedLines] else 0))))
  )
)

; The Spectre errors of a failed W/L in the CIW, each once, with a hint.
; Kept as job['spectreErrors]; the bins of a model that a W/L does
; not fit are printed once per run and model. Returns the first error.
procedure(gmIdSpShowSpectreErrors(batch job)
  let((errors text hint hints source bins key)
    errors = gmIdSpSpectreErrors(job['spectreLog])
    unless(errors
      errors = gmIdSpSpectreErrors(strcat(job['geoDir] "/spectre_console.log")))
    job['spectreErrors] = errors
    when(errors
      printf("gmId run %s: %s: Spectre reported:\n" batch['tag] gmIdSpGeoText(job['geometry]))
      foreach(text errors
        printf("  %s\n" text)
        hint = gmIdSpSpectreHint(text)
        when(hint && !member(hint hints)
          hints = cons(hint hints)
          printf("  HINT: %s.\n" hint))
        when(gmIdSpOutOfRangeP(text)
          source = gmIdSpBinSource(text)
          key = if(source then buildString(source "|") else "?")
          unless(batch['binsShown] batch['binsShown] = makeTable('gmIdSpBinsShown nil))
          unless(batch['binsShown][key]
            batch['binsShown][key] = t
            bins = car(errset(gmIdSpModelBins(text) nil))
            when(bins printf("  MODEL_BINS %s: %s.\n" cadr(source) bins))))))
    car(errors)
  )
)

; T when every Spectre error of a failed W/L is CMI-2440: its size
; fits no bin of the model, which says nothing about the other W/L.
procedure(gmIdSpOnlyOutOfRange(errors)
  let((text all)
    all = errors && t
    foreach(text errors unless(gmIdSpOutOfRangeP(text) all = nil))
    all
  )
)

procedure(gmIdSpFinalize(batch job)
  let((outcome result first)
    if(job['exitStatus] != 0 then
      first = car(errset(gmIdSpShowSpectreErrors(batch job) t))
      job['sizeOutOfRange] = gmIdSpOnlyOutOfRange(job['spectreErrors])
      gmIdSpJobFailed(batch job
        sprintf(nil "Spectre exited with status %L%s; read %s, then %s/spectre_console.log"
          job['exitStatus]
          if(stringp(first) then
            strcat(": " if(strlen(first) > 200 then strcat(substring(first 1 197) "...") else first))
          else "")
          job['spectreLog] job['geoDir]))
    else
      job['status] = "COLLECTING"
      gmIdSpTrace(job "COLLECT_BEGIN")
      outcome = errset(gmIdSpCollectLogged(job) t)
      result = when(outcome car(outcome))
      if(result then
        result['origin] = "SIMULATED"
        gmIdSpState['results][job['resultKey]] = result
        gmIdSpState['lastResult] = result
        job['result] = result
        job['status] = "PASS"
        batch['completed] = batch['completed] + 1
        batch['currentJob] = nil
        gmIdSpTrace(job "PASS")
        unless(errset(gmIdSpWriteManifest(job result "PASS") t)
          printf("  WARNING: manifest for %s could not be written; this result cannot be reloaded after a restart.\n"
            job['resultKey]))
        printf("gmId run %s: %s PASS (%d/%d done). %s\n" batch['tag] gmIdSpGeoText(job['geometry])
          batch['completed] + batch['failed] length(batch['jobs]) gmIdSpSummaryLine(result 'M0))
        printf("  %s\n" gmIdSpSummaryLine(result 'M1))
        when(gmIdSpVddNote(result)
          printf("  NOTE: |Vgs| exceeds VDD=%g V from Idc = %s; those samples are kept (the dashboard can stop curves there).\n"
            result['vdd] gmIdSpVddNote(result)))
        when(gmIdSpLostNote(result)
          printf("  NOTE: the channel current is below Idc from Idc = %s: at this bias part of Idc flows through the gate or bulk (gate tunnelling, impact ionization). Those samples are kept; gm/Id and Id/W use the channel current (gmId_detail.log has the details).\n"
            gmIdSpLostNote(result)))
        when(gmIdSpInvalidNote(result)
          printf("  NOTE: beyond |Vgs| = VDD the model leaves its valid range from Idc = %s. The W/L passes; its plots and CSV rows stop there (the values are in gmId_detail.log).\n"
            gmIdSpInvalidNote(result)))
        errset(gmIdSpGoldenReport(result) t)
      else
        gmIdSpJobFailed(batch job
          sprintf(nil "PSF collection/sample checks failed; see the CIW error above and %s" job['detailLog]))))
    t
  )
)

procedure(gmIdSpFinish(batch status reason)
  let((job port)
    batch['status] = status
    batch['reason] = reason
    batch['finished] = getCurrentTime()
    batch['timerPending] = nil
    batch['timerSerial] = batch['timerSerial] + 1
    when(eq(gmIdSpState['active] batch) gmIdSpState['active] = nil)
    errset(unwindProtect(
      progn(
        port = outfile(strcat(batch['runDir] "/gmId_run_summary.txt"))
        when(port
          fprintf(port "runTag %s\nstatus %s\nreason %s\nstarted %s\nfinished %s\n"
            batch['tag] status reason batch['started] batch['finished])
          foreach(job batch['jobs]
            fprintf(port "geometry %s %s %s\n" job['folder] job['status]
              if(job['reason] then job['reason] else "")))))
      when(port close(port))) nil)
    printf("\ngmId run %s: %s -- %d passed, %d failed, %d not run. %s\n" batch['tag] status
      batch['completed] batch['failed]
      length(batch['jobs]) - batch['completed] - batch['failed] reason)
    printf("  Results folder: %s\n  Plot: gm/Id Toolbox > Plot dashboard..., or gmIdShowDashboard()\n" batch['runDir])
    status
  )
)

; ---------------------------------------------------------------------------
; Manifests and reload after restart
; ---------------------------------------------------------------------------

; Grid lines of the run config and manifests ("grid log N" or linear);
; files without it describe a linear grid.
procedure(gmIdSpWriteGrid(port record)
  fprintf(port "start %s\nstop %s\n" gmIdSpNum(record['start]) gmIdSpNum(record['stop]))
  if(record['gridType] == "log" then
    fprintf(port "grid log %d\n" record['pointsPerDecade])
  else
    fprintf(port "step %s\n" gmIdSpNum(record['step])))
  fprintf(port "pointCount %d\n" record['pointCount])
  t
)

procedure(gmIdSpWriteManifest(job result status)
  let((port row path)
    unless(job['geoDir] error("gmId backend: job has no W/L folder yet.\n"))
    path = strcat(job['geoDir] "/gmId_result.txt")
    unwindProtect(
      progn(
        port = outfile(path)
        unless(port error("gmId backend: cannot write %L.\n" path))
        fprintf(port "GMID_RESULT_MANIFEST 1\ntoolbox %s\nstatus %s\n" gmIdToolboxRevision() status)
        fprintf(port "runTag %s\ngeometry %s\n" job['runTag] job['folder])
        fprintf(port "W %s\nL %s\n" gmIdSpNum(car(job['geometry])) gmIdSpNum(cadr(job['geometry])))
        when(job['deviceLibrary]
          fprintf(port "deviceLibrary %s\nnmosCell %s\npmosCell %s\n"
            job['deviceLibrary] job['nmosCell] job['pmosCell])
          fprintf(port "vdd %s\nvbsN %s\nvbsP %s\ntemperature 27\n"
            gmIdSpNum(job['vdd]) gmIdSpNum(job['vbsN]) gmIdSpNum(job['vbsP]))
          gmIdSpWriteGrid(port job))
        when(job['benchLCV]
          fprintf(port "benchLCV %s %s %s\n"
            car(job['benchLCV]) cadr(job['benchLCV]) caddr(job['benchLCV])))
        when(job['psfDir] fprintf(port "psfDirectory %s\n" job['psfDir]))
        when(job['spectreMode] fprintf(port "spectreMode %s\n" job['spectreMode]))
        when(job['spectreVersion] fprintf(port "spectreVersion %s\n" job['spectreVersion]))
        when(job['reason] fprintf(port "reason %s\n" job['reason]))
        foreach(row job['modelEntries]
          fprintf(port "model %s%s\n" car(row) if(cadr(row) then strcat(" " cadr(row)) else "")))
        when(job['deviceModes]
          fprintf(port "deviceParameters %s %s\n" car(job['deviceModes]) cadr(job['deviceModes])))
        ; The process corner (automatic model plan)
        when(job['corner] fprintf(port "corner %s\n" job['corner]))
        fprintf(port "created %s\n" getCurrentTime())
        t)
      when(port close(port)))
  )
)

; Parse "key value..." lines; numbers stay strings until converted below.
procedure(gmIdSpReadManifest(path)
  let((port line tokens info models)
    info = makeTable('gmIdSpManifest nil)
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId reload: cannot read %L.\n" path))
        while(gets(line port)
          tokens = parseString(line " \t\r\n")
          when(tokens
            if(car(tokens) == "model" then
              models = cons(cdr(tokens) models)
            else
              info[car(tokens)] = cdr(tokens))))
        t)
      when(port close(port)))
    unless(info["GMID_RESULT_MANIFEST"] && car(info["GMID_RESULT_MANIFEST"]) == "1"
      error("gmId reload: %L is not a version-1 gm/Id manifest.\n" path))
    info["model"] = reverse(models)
    info
  )
)

procedure(gmIdSpManifestNumber(info key)
  let((tokens value)
    tokens = info[key]
    unless(tokens && car(tokens) error("gmId reload: manifest field %s is missing.\n" key))
    value = atof(car(tokens))
    unless(numberp(value) error("gmId reload: manifest field %s is not numeric.\n" key))
    value
  )
)

procedure(gmIdSpManifestText(info key)
  let((tokens)
    tokens = info[key]
    unless(tokens && car(tokens) error("gmId reload: manifest field %s is missing.\n" key))
    car(tokens)
  )
)

; Re-collect one saved PASS result from its PSF folder.
procedure(gmIdSpReloadOne(info pairDir)
  let((job result psf row)
    job = makeTable('gmIdSpReloadJob nil)
    job['runTag] = gmIdSpManifestText(info "runTag")
    job['folder] = car(last(parseString(pairDir "/")))
    job['geometry] = list(gmIdSpManifestNumber(info "W") gmIdSpManifestNumber(info "L"))
    job['deviceLibrary] = gmIdSpManifestText(info "deviceLibrary")
    job['nmosCell] = gmIdSpManifestText(info "nmosCell")
    job['pmosCell] = gmIdSpManifestText(info "pmosCell")
    job['vdd] = gmIdSpManifestNumber(info "vdd")
    job['vbsN] = gmIdSpManifestNumber(info "vbsN")
    job['vbsP] = gmIdSpManifestNumber(info "vbsP")
    job['start] = gmIdSpManifestNumber(info "start")
    job['stop] = gmIdSpManifestNumber(info "stop")
    job['pointCount] = atoi(gmIdSpManifestText(info "pointCount"))
    if(info["grid"] && car(info["grid"]) == "log" then
      job['gridType] = "log"
      job['pointsPerDecade] = atoi(cadr(info["grid"]))
      unless(fixp(job['pointsPerDecade]) && job['pointsPerDecade] >= 1
        error("gmId reload: invalid grid line in %s.\n" job['runTag]))
    else
      job['gridType] = "linear"
      job['step] = gmIdSpManifestNumber(info "step"))
    job['benchLCV] = info["benchLCV"]
    ; A run without a spectreMode line was run with classic Spectre.
    job['spectreMode] = if(info["spectreMode"] then buildString(info["spectreMode"] " ")
                           else "Spectre (classic)")
    job['resultKey] = strcat(job['runTag] "/" job['folder])
    foreach(row info["model"] job['modelEntries] = cons(row job['modelEntries]))
    job['modelEntries] = reverse(job['modelEntries])
    ; The corner, when the manifest has one
    job['corner] = car(info["corner"])
    ; Prefer the PSF folder beside the manifest (folders may have moved).
    psf = strcat(pairDir "/psf")
    unless(isDir(psf) psf = gmIdSpManifestText(info "psfDirectory"))
    unless(isDir(psf) error("gmId reload: PSF folder missing for %s.\n" job['resultKey]))
    job['psfDir] = psf
    unless(fixp(job['pointCount]) && job['pointCount] >= 2
      error("gmId reload: invalid pointCount in %s.\n" job['resultKey]))
    result = gmIdSpCollect(job)
    result['origin] = "RELOADED"
    result
  )
)

; Reload the passed W/L of one run folder; counts: 'loaded 'present 'skipped 'failed.
procedure(gmIdSpReloadRun(root runName counts)
  let((runDir name folder manifest info outcome result key)
    runDir = strcat(root "/" runName)
    when(isDir(runDir)
      foreach(name sort(getDirFiles(runDir) 'alphalessp)
        folder = strcat(runDir "/" name)
        manifest = strcat(folder "/gmId_result.txt")
        when(!member(name list("." "..")) && !pcreMatchp("_failed_[0-9]+$" name) &&
             isDir(folder) && isFile(manifest)
          key = strcat(runName "/" name)
          outcome = errset(gmIdSpReadManifest(manifest) t)
          info = when(outcome car(outcome))
          cond(
            (!info counts['failed] = counts['failed] + 1)
            (!(info["status"] && car(info["status"]) == "PASS")
              counts['skipped] = counts['skipped] + 1)
            (gmIdSpState['results][key]
              counts['present] = counts['present] + 1)
            (t
              outcome = errset(gmIdSpReloadLogged(info folder) t)
              result = when(outcome car(outcome))
              if(result then
                gmIdSpState['results][result['resultKey]] = result
                gmIdSpState['lastResult] = result
                counts['loaded] = counts['loaded] + 1
              else
                counts['failed] = counts['failed] + 1
                printf("gmId reload: could not reload %s (see the CIW error above).\n" folder)))))))
    t
  )
)

procedure(gmIdReloadResults(@optional tag rootFolder)
  let((root runName counts)
    gmIdSpDependencies()
    when(gmIdSpState['active]
      error("gmId reload: wait for the active run to finish first.\n"))
    root = gmIdSpResolveRoot(rootFolder nil)
    unless(root && isDir(root)
      printf("gmId reload: results folder %L does not exist yet; nothing to reload.\n"
        if(rootFolder then rootFolder else gmIdSpDefaultRoot()))
      root = nil)
    counts = makeTable('gmIdSpReloadCounts 0)
    when(root
      foreach(runName if(tag then list(tag) else sort(getDirFiles(root) 'alphalessp))
        ; hidden folders (.gmId_trash) hold no runs
        unless(pcreMatchp("^[.]" runName)
          gmIdSpReloadRun(root runName counts))))
    printf("gmId reload: %d loaded, %d already in memory, %d not PASS (skipped), %d failed. Results folder %L.\n"
      counts['loaded] counts['present] counts['skipped] counts['failed] root)
    counts['loaded]
  )
)

; ---------------------------------------------------------------------------
; Status, stop, abort, resume, listing and quick plots
; ---------------------------------------------------------------------------

procedure(gmIdRunStatus(@optional tag)
  let((batch job)
    batch = if(tag then gmIdSpState['runs][tag]
               else if(gmIdSpState['active] then gmIdSpState['active] else gmIdSpState['lastRun]))
    if(batch then
      printf("gmId run %s: STATUS=%s PASSED=%d FAILED=%d W/L=%d POINTS=%d STOP_REQUESTED=%L\n"
        batch['tag] batch['status] batch['completed] batch['failed] length(batch['jobs])
        batch['spec]['pointCount] batch['stopRequested])
      printf("  RESULTS=%L\n  SPECTRE_MODE=%s\n" batch['runDir] batch['spectreMode])
      foreach(job batch['jobs]
        printf("  %-14s %s: %s%s\n" job['folder]
          gmIdSpGeoText(job['geometry]) job['status]
          if(job['reason] then strcat(" -- " job['reason]) else "")))
      when(batch['reason] printf("  %s\n" batch['reason]))
      batch['status]
    else
      printf("gmId: no run has been started in this Virtuoso session. Saved results: gmIdReloadResults().\n")
      nil)
  )
)

procedure(gmIdStopRun()
  let((batch)
    batch = gmIdSpState['active]
    if(batch then
      batch['stopRequested] = t
      printf("gmId run %s: stop requested; the current W/L finishes, no new one starts.\n" batch['tag])
      t
    else
      printf("gmId: no active run.\n")
      nil)
  )
)

procedure(gmIdAbortRun()
  let((batch job)
    batch = gmIdSpState['active]
    if(batch then
      batch['stopRequested] = t
      job = batch['currentJob]
      when(job && job['status] == "RUNNING" && job['ipcId]
        errset(ipcKillProcess(job['ipcId]) t)
        printf("gmId run %s: Spectre for %s was killed.\n" batch['tag] job['folder]))
      unless(batch['timerPending] || (job && job['status] == "RUNNING")
        gmIdSpSchedule(batch 2))
      t
    else
      printf("gmId: no active run.\n")
      nil)
  )
)

procedure(gmIdResumeRun()
  let((batch job)
    batch = gmIdSpState['active]
    job = when(batch batch['currentJob])
    cond(
      (!batch printf("gmId: no active run.\n") nil)
      (batch['timerPending] printf("gmId run %s: queue timer is already armed.\n" batch['tag]) t)
      ((job && job['status] == "RUNNING")
        printf("gmId run %s: Spectre is running for %s; the queue resumes when it exits.\n"
          batch['tag] job['folder]) t)
      (t gmIdSpSchedule(batch 1)))
  )
)

procedure(gmIdSpResultKeys()
  sort(getq(gmIdSpState['results] ?) 'alphalessp)
)

procedure(gmIdListResults()
  let((key result)
    foreach(key gmIdSpResultKeys()
      result = gmIdSpState['results][key]
      printf("  %-24s %s, %d pts %g..%g uA [%s]\n" key
        gmIdSpGeoText(result['geometry]) result['pointCount]
        result['start] * 1.0e6 result['stop] * 1.0e6 result['origin]))
    length(gmIdSpResultKeys())
  )
)

; Quick plot in a new graph window, drawn like the dashboard:
; device "Both" = PMOS | NMOS side by side, or "Both on one graph", "NMOS", "PMOS".
procedure(gmIdPlotResult(key @optional (xKey "gmOverId") (yKey "gmOverGds") (deviceChoice "Both"))
  let((result)
    result = gmIdSpState['results][key]
    unless(result error("gmId plot: no result %L in memory; see gmIdListResults().\n" key))
    unless(isCallable('gmIdBdQuickPlot)
      error("gmId plot: the plot dashboard module is not loaded; load gmIdToolbox.il.\n"))
    gmIdBdQuickPlot(result xKey yKey deviceChoice)
  )
)

; ---------------------------------------------------------------------------
; CSV export (the format of an OCEAN characterization script)
; ---------------------------------------------------------------------------
; nmos_LUT.csv and pmos_LUT.csv: header
; L,W,ID,VGS,GM,GDS,VTH,CGG, one row per sweep point, numbers in %g, SI units
; (m, A, V, S, F); ID = abs(ids), VGS/GM/GDS/VTH/CGG as Spectre reports them
; (VGS and VTH negative for the PMOS); MATLAB or Python scripts read them as
; they are. W/L: widths in increasing order, then lengths. Every export goes
; to a NEW folder <run>/csv, <run>/csv_02, ...: nothing is ever overwritten.

procedure(gmIdSpParentDir(path)
  let((parts)
    parts = reverse(cdr(reverse(parseString(path "/"))))
    if(parts then strcat("/" buildString(parts "/")) else "/")
  )
)

procedure(gmIdSpCsvFolder(runDir)
  let((path index)
    path = strcat(runDir "/csv")
    index = 2
    while((isDir(path) || isFile(path)) && index <= 99
      path = sprintf(nil "%s/csv_%02d" runDir index)
      index = index + 1)
    when(isDir(path) || isFile(path)
      error("gmId CSV: %s/csv .. csv_99 all exist; remove old exports first.\n" runDir))
    path
  )
)

; One file: every result's points for one device ('M0 NMOS, 'M1 PMOS).
procedure(gmIdSpCsvWrite(path results key)
  let((port result device id vgs gm gds vth cgg i n width lengthValue rows)
    rows = 0
    unwindProtect(
      progn(
        port = outfile(path)
        unless(port error("gmId CSV: cannot write %L.\n" path))
        fprintf(port "L,W,ID,VGS,GM,GDS,VTH,CGG\n")
        foreach(result results
          device = result[key]
          id = gmIdSpRawVector(device "id")
          vgs = gmIdSpRawVector(device "vgs")
          gm = gmIdSpRawVector(device "gm")
          gds = gmIdSpRawVector(device "gds")
          vth = gmIdSpRawVector(device "vth")
          cgg = gmIdSpRawVector(device "cgg")
          width = 1.0 * car(result['geometry])
          lengthValue = 1.0 * cadr(result['geometry])
          ; The device's valid samples (vector engine v0.4)
          n = gmIdSpValidCount(result device)
          for(i 0 n - 1
            fprintf(port "%g,%g,%g,%g,%g,%g,%g,%g\n" lengthValue width abs(drGetElem(id i))
              drGetElem(vgs i) drGetElem(gm i) drGetElem(gds i) drGetElem(vth i)
              drGetElem(cgg i)))
          rows = rows + n)
        t)
      when(port close(port)))
    rows
  )
)

procedure(gmIdExportCsv(@optional tag folder)
  let((bank key result results first runDir target rows pmosRows skipped)
    bank = gmIdSpState['results]
    unless(stringp(tag) && tag != ""
      unless(gmIdSpState['lastResult]
        error("gmId CSV: no result in memory; run, or select a run in the plot dashboard first.\n"))
      first = gmIdSpState['lastResult]
      tag = first['runTag])
    foreach(key gmIdSpResultKeys()
      result = bank[key]
      when(result && result['runTag] == tag && result['simulationVerified] &&
           result['nativeVectorsMaterialized]
        results = cons(result results)))
    unless(results
      error("gmId CSV: no result of run %L is in memory; select it in the plot dashboard (or gmIdLoadRun) first.\n" tag))
    results = sort(results 'gmIdSpByWidth)
    foreach(result results
      unless(gmIdSwCacheCheck(result)
        error("gmId CSV: %s failed its integrity check; nothing was written.\n" result['resultKey])))
    first = car(results)
    runDir = if(stringp(folder) && folder != "" then folder
               else gmIdSpParentDir(gmIdSpParentDir(first['psfDirectory])))
    target = gmIdSpCsvFolder(runDir)
    gmIdSpMakeDirs(target)
    rows = gmIdSpCsvWrite(strcat(target "/nmos_LUT.csv") results 'M0)
    pmosRows = gmIdSpCsvWrite(strcat(target "/pmos_LUT.csv") results 'M1)
    ; Rows beyond a device's valid data are left out
    if(rows == pmosRows then
      printf("gmId CSV: run %s, %d W/L: %d rows per device written to\n  %s/nmos_LUT.csv\n  %s/pmos_LUT.csv\n"
        tag length(results) rows target target)
    else
      printf("gmId CSV: run %s, %d W/L: %d NMOS and %d PMOS rows written to\n  %s/nmos_LUT.csv\n  %s/pmos_LUT.csv\n"
        tag length(results) rows pmosRows target target))
    skipped = 0 - rows - pmosRows
    foreach(result results skipped = skipped + 2 * result['pointCount])
    when(skipped > 0
      printf("  %d rows beyond |Vgs| = VDD where the model leaves its valid range are left out (the dashboard stops there too).\n"
        skipped))
    printf("  Columns L,W,ID,VGS,GM,GDS,VTH,CGG (SI units), one row per sweep point, for MATLAB or Python.\n")
    target
  )
)
