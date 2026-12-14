; gmIdDevices.il -- gm/Id Toolbox 2.0.0: devices and bench cells
; Copyright (c) 2026 Samarth Walse. All rights reserved.
; https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso
;
; Loaded by gmIdToolbox.il after gmIdModels.il. Everything that touches the
; PDK's device cells and the bench schematic:
;   1. Bench schematic: places the NMOS and PMOS instances, both
;      diode-connected, with their current sources, VDD/ground rails and
;      wires, and checks every connection (designer-style drawing)
;   2. Device sizing: reads each MOS cell's CDF and sets W, L and the other
;      sizing parameters through the PDK's own callbacks (tsmcN65 style) or
;      directly by model, W and L (any other PDK); gmIdDeviceReport()
;   3. Bench cells per W/L: one bench cell for each W/L pair of a run
;   4. Netlist reading: the expected device statements of the deck
; Standard C-style SKILL; developed and tested on Virtuoso IC25.1.

; ===========================================================================
; 1. Bench schematic
; ===========================================================================

procedure(gmIdBcMaster(libName cellName)
  let((master)
    unless(ddGetObj(libName cellName "symbol")
      error("gmId connectivity: missing symbol %s/%s.\n" libName cellName))
    master = dbOpenCellViewByType(libName cellName "symbol" "" "r")
    unless(master
      error("gmId connectivity: cannot open symbol %s/%s.\n" libName cellName))
    master
  )
)

procedure(gmIdBcInstance(cv master name origin @optional (orient "R0"))
  let((inst)
    inst = dbCreateInst(cv master name origin orient)
    unless(inst
      error("gmId connectivity: dbCreateInst failed for %s.\n" name))
    inst
  )
)

; Only analogLib source parameters are written in this stage.
; A CEL numeric literal is stored as a string when the CDF requires a string.
procedure(gmIdBcSourceValue(inst paramName numericValue)
  let((cdfData param value prop)
    cdfData = cdfGetInstCDF(inst)
    unless(cdfData
      error("gmId connectivity: missing source CDF on %s.\n" inst~>name))
    param = cdfFindParamByName(cdfData paramName)
    unless(param
      error("gmId connectivity: source %s has no CDF parameter %s.\n"
        inst~>name paramName))
    unless(param->paramType == "string"
      error("gmId connectivity: %s.%s expected string CDF, found %L.\n"
        inst~>name paramName param->paramType))
    when(param->callback && param->callback != ""
      error("gmId connectivity: unexpected source callback on %s.%s.\n"
        inst~>name paramName))
    value = sprintf(nil "%.12g" numericValue)
    prop = dbReplaceProp(inst paramName "string" value)
    unless(prop && prop~>value == value
      error("gmId connectivity: failed to store source %s.%s.\n"
        inst~>name paramName))
    printf("  SOURCE %s.%s=%s\n" inst~>name paramName value)
    t
  )
)

; Use the actual symbol pin figure and instance transform, never hard-coded
; symbol pin coordinates. This first stage supports one rectangular figure
; per terminal, as the nch_25/pch_25 and analogLib symbols have them.
procedure(gmIdBcPinPoint(inst termName)
  let((term pin figures fig)
    term = dbFindTermByName(inst~>master gmIdBcTermName(inst~>libName inst~>cellName termName))
    unless(term && length(term~>pins) == 1
      error("gmId connectivity: %s.%s requires exactly one symbol pin.\n"
        inst~>name termName))
    pin = car(term~>pins)
    figures = pin~>figs
    unless(figures
      when(pin~>fig figures = list(pin~>fig)))
    unless(length(figures) == 1
      error("gmId connectivity: %s.%s requires exactly one pin figure.\n"
        inst~>name termName))
    fig = car(figures)
    unless(fig~>objType == "rect" && fig~>bBox
      error("gmId connectivity: unsupported pin geometry on %s.%s.\n"
        inst~>name termName))
    dbTransformPoint(centerBox(fig~>bBox) inst~>transform)
  )
)

procedure(gmIdBcWire(cv inst termName netName delta)
  let((startPoint endPoint wire label justification)
    startPoint = gmIdBcPinPoint(inst termName)
    endPoint = list(xCoord(startPoint) + xCoord(delta)
                    yCoord(startPoint) + yCoord(delta))
    unless((xCoord(delta) == 0.0) != (yCoord(delta) == 0.0)
      error("gmId connectivity: require a nonzero orthogonal stub.\n"))
    wire = schCreateWire(cv "draw" "direct" list(startPoint endPoint)
                        0.0625 0.0625 0.0)
    unless(wire && length(wire) == 1
      error("gmId connectivity: wire creation failed for %s.%s.\n"
        inst~>name termName))
    ; Left-facing text ends at its stub rather than crossing back over the
    ; transistor. Labels below a transistor extend downward from their stubs.
    justification = if(xCoord(delta) < 0.0 then "lowerRight" else
                       if(yCoord(delta) < 0.0 then "upperLeft" else "lowerLeft"))
    label = schCreateWireLabel(cv car(wire) endPoint netName
                              justification "R0" "stick" 0.075 nil)
    unless(label
      error("gmId connectivity: label creation failed for %s.%s.\n"
        inst~>name termName))
    t
  )
)

procedure(gmIdBcAssertConnections(cv instances rows)
  let((row inst instTerm found actualName count expectedNames actualNames obj)
    count = 0
    foreach(row rows
      inst = instances[car(row)]
      found = nil
      foreach(instTerm inst~>instTerms
        when(instTerm~>term~>name == gmIdBcTermName(inst~>libName inst~>cellName cadr(row))
          when(found
            error("gmId connectivity: duplicate extracted terminal %s.%s.\n"
              car(row) cadr(row)))
          found = instTerm
        )
      )
      actualName = nil
      when(found && found~>net actualName = found~>net~>name)
      unless(actualName == caddr(row)
        error("gmId connectivity: %s.%s expected net %s, found %L.\n"
          car(row) cadr(row) caddr(row) actualName))
      printf("  CONNECT %s.%s -> %s OK\n" car(row) cadr(row) actualName)
      count = count + 1
    )
    unless(length(cv~>instances) == 8
      error("gmId connectivity: expected 8 instances, found %d.\n"
        length(cv~>instances)))
    actualName = 0
    foreach(obj cv~>instances
      actualName = actualName + length(obj~>instTerms))
    unless(actualName == count && count == 19
      error("gmId connectivity: expected 19 extracted terminals, found %d.\n"
        actualName))
    expectedNames = list("gnd!" "vdd" "drain_gate_nmos" "drain_gate_pmos"
                         "vbs_nmos_net" "vbs_pmos_net")
    actualNames = cv~>nets~>name
    unless(equal(sort(actualNames 'alphalessp) sort(expectedNames 'alphalessp))
      error("gmId connectivity: unexpected extracted net set %L.\n" actualNames))
    printf("  INSTANCES=8 TERMINAL_CONNECTIONS=19 NETS=6\n")
    t
  )
)

procedure(gmIdBcPrintDefaultGeometry(inst)
  let((cdfData param name)
    cdfData = cdfGetInstCDF(inst)
    unless(cdfData
      error("gmId connectivity: missing device CDF on %s.\n" inst~>name))
    printf("  DEFAULT_GEOMETRY %s" inst~>name)
    ; The geometry parameters this device has, of any PDK (tsmcN65:
    ; w wf l nf fingers simM; GPDK: w fw l fingers m simM; RF: wr lr nr)
    foreach(name list("w" "W" "wf" "fw" "wr" "l" "L" "lr" "nf" "nr" "ng" "fingers" "m" "simM")
      param = cdfFindParamByName(cdfData name)
      when(param printf(" %s=%L" name param->value))
    )
    printf("\n")
    t
  )
)

; A MOS pair the geometry adapter can size, of any PDK: two
; cells of one library that each have a way of being sized (the tsmcN65 PDK
; callbacks, or the generic model, W and L: gmIdGeoPairModes, with the
; configuration's Device parameters). Validate has already checked each cell
; in full (gmIdGeoUnsupported); the stages only confirm that the
; configuration names such a pair.
procedure(gmIdBcFamilyP(cfg)
  stringp(cfg['deviceLibrary]) && stringp(cfg['nmosCell]) && stringp(cfg['pmosCell]) &&
    cfg['nmosCell] != "" && cfg['pmosCell] != "" && cfg['nmosCell] != cfg['pmosCell] &&
    gmIdGeoPairModes(cfg['deviceLibrary] cfg['nmosCell] cfg['pmosCell] cfg['deviceParams]) != nil
)

; The name on its symbol of a bench terminal: for a MOS cell the
; geometry adapter maps the roles D G S B to the cell's own names (d,
; drain ...); every other name (PLUS, MINUS, gnd!) is returned as it is.
procedure(gmIdBcTermName(libName cellName termName)
  gmIdGeoTermName(libName cellName termName)
)

; A fresh CIW may have autoloadable schematic functions with getd() == nil.
; isCallable() checks both defined and registered-autoload functions without
; opening a window, loading private contexts, or editing an existing design.
procedure(gmIdBcRequireSchematicApis()
  let((functionName)
    foreach(functionName list('schCreateWire 'schCreateWireLabel 'schCheck)
      unless(isCallable(functionName)
        error("gmId connectivity: %L is not callable in this session. Open an existing schematic in the Schematic Editor, then retry with a fresh run name.\n"
          functionName)))
    t
  )
)

; ---------------------------------------------------------------------------
; Drawing 1.1: designer style
; ---------------------------------------------------------------------------

procedure(gmIdBcDrawingRevision()
  "1.2"
)

; "designer" (default) or "compact"; older configurations have no key.
procedure(gmIdBcStyle(cfg)
  let((style)
    style = cfg['schematicStyle]
    cond(
      (null(style) "designer")
      (member(style list("designer" "compact")) style)
      (t error("gmId schematic: unknown schematic style %L; use \"designer\" or \"compact\".\n" style)))
  )
)

procedure(gmIdBcAdd(a b)
  list(xCoord(a) + xCoord(b) yCoord(a) + yCoord(b))
)

procedure(gmIdBcSub(a b)
  list(xCoord(a) - xCoord(b) yCoord(a) - yCoord(b))
)

; Round to database units so that shared end points are bit-identical.
procedure(gmIdBcSnapPoint(point dbu)
  list(round(xCoord(point) * dbu) / dbu round(yCoord(point) * dbu) / dbu)
)

procedure(gmIdBcGridUp(value step)
  step * ceiling(value / step - 1.0e-6)
)

procedure(gmIdBcGridDown(value step)
  step * floor(value / step + 1.0e-6)
)

procedure(gmIdBcSamePoint(a b)
  abs(xCoord(a) - xCoord(b)) < 1.0e-6 && abs(yCoord(a) - yCoord(b)) < 1.0e-6
)

; t when point lies on the closed axis-parallel segment a-b.
procedure(gmIdBcOnSegment(point a b)
  xCoord(point) >= min(xCoord(a) xCoord(b)) - 1.0e-6 &&
  xCoord(point) <= max(xCoord(a) xCoord(b)) + 1.0e-6 &&
  yCoord(point) >= min(yCoord(a) yCoord(b)) - 1.0e-6 &&
  yCoord(point) <= max(yCoord(a) yCoord(b)) + 1.0e-6
)

; Common part of two axis-parallel segments (net a b ...): nil, or the box
; ((x0 y0) (x1 y1)) they share (a single point when x0 = x1 and y0 = y1).
procedure(gmIdBcMeet(s1 s2)
  let((a1 b1 a2 b2 x0 x1 y0 y1)
    a1 = cadr(s1)
    b1 = caddr(s1)
    a2 = cadr(s2)
    b2 = caddr(s2)
    x0 = max(min(xCoord(a1) xCoord(b1)) min(xCoord(a2) xCoord(b2)))
    x1 = min(max(xCoord(a1) xCoord(b1)) max(xCoord(a2) xCoord(b2)))
    y0 = max(min(yCoord(a1) yCoord(b1)) min(yCoord(a2) yCoord(b2)))
    y1 = min(max(yCoord(a1) yCoord(b1)) max(yCoord(a2) yCoord(b2)))
    when(x0 <= x1 + 1.0e-6 && y0 <= y1 + 1.0e-6
      list(list(x0 y0) list(x1 y1)))
  )
)

procedure(gmIdBcExpect(ok what)
  unless(ok
    error("gmId schematic: the designer drawing needs %s.\n" what))
  t
)

; Pin centre relative to the instance origin for one orientation, from the
; symbol's own pin figure (the same rule as gmIdBcPinPoint).
procedure(gmIdBcPinOffset(master termName orient)
  let((term pin figures fig)
    term = dbFindTermByName(master gmIdBcTermName(master~>libName master~>cellName termName))
    unless(term && length(term~>pins) == 1
      error("gmId schematic: %s/%s terminal %s needs exactly one symbol pin.\n"
        master~>libName master~>cellName termName))
    pin = car(term~>pins)
    figures = pin~>figs
    unless(figures
      when(pin~>fig figures = list(pin~>fig)))
    unless(length(figures) == 1
      error("gmId schematic: %s/%s terminal %s needs exactly one pin figure.\n"
        master~>libName master~>cellName termName))
    fig = car(figures)
    unless(fig~>objType == "rect" && fig~>bBox
      error("gmId schematic: unsupported pin figure on %s/%s terminal %s.\n"
        master~>libName master~>cellName termName))
    dbTransformPoint(centerBox(fig~>bBox) list(list(0.0 0.0) orient 1.0))
  )
)

; The drawing assumes the usual symbol shapes; anything else stops here,
; before a cellview is touched by wires.
procedure(gmIdBcDesignerCheckPins(off)
  let((eps)
    eps = 1.0e-6
    gmIdBcExpect(xCoord(off["nG"]) < xCoord(off["nD"]) - eps &&
                 xCoord(off["nG"]) < xCoord(off["nS"]) - eps &&
                 xCoord(off["nB"]) >= xCoord(off["nD"]) - eps &&
                 xCoord(off["nB"]) >= xCoord(off["nS"]) - eps
      "the NMOS gate pin on the left and the body pin on the right")
    gmIdBcExpect(yCoord(off["nD"]) > yCoord(off["nB"]) + eps &&
                 yCoord(off["nB"]) > yCoord(off["nS"]) + eps &&
                 yCoord(off["nG"]) < yCoord(off["nD"]) - eps
      "the NMOS drain pin on top and the source pin at the bottom")
    gmIdBcExpect(xCoord(off["pG"]) < xCoord(off["pD"]) - eps &&
                 xCoord(off["pG"]) < xCoord(off["pS"]) - eps &&
                 xCoord(off["pB"]) >= xCoord(off["pD"]) - eps &&
                 xCoord(off["pB"]) >= xCoord(off["pS"]) - eps
      "the PMOS gate pin on the left and the body pin on the right")
    gmIdBcExpect(yCoord(off["pS"]) > yCoord(off["pB"]) + eps &&
                 yCoord(off["pB"]) > yCoord(off["pD"]) + eps &&
                 yCoord(off["pG"]) > yCoord(off["pD"]) + eps
      "the PMOS source pin on top and the drain pin at the bottom")
    gmIdBcExpect(abs(xCoord(off["vP"]) - xCoord(off["vM"])) < eps &&
                 yCoord(off["vP"]) > yCoord(off["vM"]) + eps &&
                 abs(xCoord(off["iP"]) - xCoord(off["iM"])) < eps &&
                 yCoord(off["iP"]) > yCoord(off["iM"]) + eps
      "vdc and idc symbols with PLUS straight above MINUS")
    t
  )
)

; Instance origins and orientations, pin targets, rail and corner points;
; user units with M0 at (0, 0), snapped to database units.
procedure(gmIdBcDesignerPlan(masters dbu)
  let((off plan p o orient name key gnd idc vdc pmos nmos eps lead loop bodyRun
       drop gap rise xLn xLp xV0 xV1 xV2 xM1 yV yG yB1 wP wM)
    ; masters list order after cons: gnd, idc, vdc, PMOS, NMOS.
    gnd = car(masters)
    idc = nth(1 masters)
    vdc = nth(2 masters)
    pmos = nth(3 masters)
    nmos = nth(4 masters)
    eps = 1.0e-6
    off = makeTable('gmIdBcOffsets nil)
    foreach(name list("G" "D" "S" "B")
      off[strcat("n" name)] = gmIdBcPinOffset(nmos name "R0")
      off[strcat("p" name)] = gmIdBcPinOffset(pmos name "R0"))
    off["vP"] = gmIdBcPinOffset(vdc "PLUS" "R0")
    off["vM"] = gmIdBcPinOffset(vdc "MINUS" "R0")
    off["iP"] = gmIdBcPinOffset(idc "PLUS" "R0")
    off["iM"] = gmIdBcPinOffset(idc "MINUS" "R0")
    off["g"] = gmIdBcPinOffset(gnd "gnd!" "R0")
    gmIdBcDesignerCheckPins(off)
    orient = makeTable('gmIdBcOrients "R0")
    ; V2 hangs from the VDD rail: MINUS on top, PLUS below (mirrored vdc).
    foreach(name list("MX" "R180")
      when(orient["V2"] == "R0"
        wP = gmIdBcPinOffset(vdc "PLUS" name)
        wM = gmIdBcPinOffset(vdc "MINUS" name)
        when(abs(xCoord(wP) - xCoord(wM)) < eps && yCoord(wP) < yCoord(wM) - eps
          orient["V2"] = name
          off["wP"] = wP
          off["wM"] = wM)))
    gmIdBcExpect(orient["V2"] != "R0" "a vdc symbol that can be turned with MINUS on top")
    lead = 0.5      ; drain to junction, junction to current source
    loop = 1.0      ; gate loop width: room for the drain/gate net label
    bodyRun = 1.75  ; body wire length: room for the body net label
    drop = 0.375    ; body wire corner to the body source pin
    gap = 1.0       ; NMOS body source to the PMOS gate loop
    rise = 0.375    ; source pin to the VDD rail
    p = makeTable('gmIdBcPoints nil)
    o = makeTable('gmIdBcOrigins nil)
    ; NMOS column: VDD -> I0 -> drain junction -> diode-connected M0 -> ground.
    o["M0"] = list(0.0 0.0)
    foreach(name list("G" "D" "S" "B")
      p[strcat("M0." name)] = off[strcat("n" name)])
    p["Jn"] = list(xCoord(p["M0.D"]) yCoord(p["M0.D"]) + lead)
    p["I0.MINUS"] = list(xCoord(p["Jn"]) yCoord(p["Jn"]) + lead)
    o["I0"] = gmIdBcSub(p["I0.MINUS"] off["iM"])
    p["I0.PLUS"] = gmIdBcAdd(o["I0"] off["iP"])
    xLn = xCoord(p["M0.G"]) - loop
    xV0 = xCoord(p["M0.B"]) + bodyRun
    p["V0.PLUS"] = list(xV0 yCoord(p["M0.B"]) - drop)
    o["V0"] = gmIdBcSub(p["V0.PLUS"] off["vP"])
    p["V0.MINUS"] = gmIdBcAdd(o["V0"] off["vM"])
    yV = gmIdBcGridUp(yCoord(p["I0.PLUS"]) + rise 0.125)
    ; PMOS column: VDD -> diode-connected M1 -> drain junction -> I1 -> ground;
    ; V2 sits between the VDD rail and the PMOS body wire.
    yB1 = yV - rise - (yCoord(off["wM"]) - yCoord(off["wP"])) - drop
    xM1 = xV0 + gap + loop - xCoord(off["pG"])
    o["M1"] = list(xM1 yB1 - yCoord(off["pB"]))
    foreach(name list("G" "D" "S" "B")
      p[strcat("M1." name)] = gmIdBcAdd(o["M1"] off[strcat("p" name)]))
    p["Jp"] = list(xCoord(p["M1.D"]) yCoord(p["M1.D"]) - lead)
    p["I1.PLUS"] = list(xCoord(p["Jp"]) yCoord(p["Jp"]) - lead)
    o["I1"] = gmIdBcSub(p["I1.PLUS"] off["iP"])
    p["I1.MINUS"] = gmIdBcAdd(o["I1"] off["iM"])
    xLp = xCoord(p["M1.G"]) - loop
    xV2 = xCoord(p["M1.B"]) + bodyRun
    p["V2.PLUS"] = list(xV2 yCoord(p["M1.B"]) + drop)
    o["V2"] = gmIdBcSub(p["V2.PLUS"] off["wP"])
    p["V2.MINUS"] = gmIdBcAdd(o["V2"] off["wM"])
    ; Ground rail under every pin that ends on it.
    yG = gmIdBcGridDown(min(yCoord(p["M0.S"]) - lead
                            yCoord(p["V0.MINUS"]) - 0.25
                            yCoord(p["I1.MINUS"]) - 0.25) 0.125)
    ; V1 on the left, centred between the rails; GND1 under the rail's left end.
    xV1 = xLn - 1.0
    p["V1.PLUS"] = list(xV1 gmIdBcGridUp((yV + yG + yCoord(off["vP"]) - yCoord(off["vM"])) / 2.0 0.0625))
    o["V1"] = gmIdBcSub(p["V1.PLUS"] off["vP"])
    p["V1.MINUS"] = gmIdBcAdd(o["V1"] off["vM"])
    p["GND1.gnd!"] = list(xV1 yG - 0.25)
    o["GND1"] = gmIdBcSub(p["GND1.gnd!"] off["g"])
    ; Rail drop points, gate loops and body corners.
    p["Rv.V1"] = list(xV1 yV)
    p["Rv.I0"] = list(xCoord(p["I0.PLUS"]) yV)
    p["Rv.M1"] = list(xCoord(p["M1.S"]) yV)
    p["Rv.V2"] = list(xCoord(p["V2.MINUS"]) yV)
    p["Rg.V1"] = list(xV1 yG)
    p["Rg.M0"] = list(xCoord(p["M0.S"]) yG)
    p["Rg.V0"] = list(xCoord(p["V0.MINUS"]) yG)
    p["Rg.I1"] = list(xCoord(p["I1.MINUS"]) yG)
    p["Ln.top"] = list(xLn yCoord(p["Jn"]))
    p["Ln.gate"] = list(xLn yCoord(p["M0.G"]))
    p["Lp.bottom"] = list(xLp yCoord(p["Jp"]))
    p["Lp.gate"] = list(xLp yCoord(p["M1.G"]))
    p["Bn"] = list(xV0 yCoord(p["M0.B"]))
    p["Bp"] = list(xV2 yCoord(p["M1.B"]))
    gmIdBcExpect(yV - yCoord(p["M1.S"]) >= 0.25 - eps
      "room between the PMOS source pin and the VDD rail")
    gmIdBcExpect(yCoord(p["V1.PLUS"]) <= yV - 0.25 + eps &&
                 yCoord(p["V1.MINUS"]) >= yG + 0.25 - eps
      "room for V1 between the rails")
    foreach(key getq(o ?) o[key] = gmIdBcSnapPoint(o[key] dbu))
    foreach(key getq(p ?) p[key] = gmIdBcSnapPoint(p[key] dbu))
    plan = makeTable('gmIdBcPlan nil)
    plan['origins] = o
    plan['orients] = orient
    plan['points] = p
    plan['dbu] = dbu
    plan
  )
)

procedure(gmIdBcDesignerOrder()
  list("M0" "M1" "V1" "V0" "V2" "I0" "I1" "GND1")
)

procedure(gmIdBcDesignerMaster(masters name)
  ; masters list order after cons: gnd, idc, vdc, PMOS, NMOS.
  case(name
    ("M0" nth(4 masters))
    ("M1" nth(3 masters))
    (("V0" "V1" "V2") nth(2 masters))
    (("I0" "I1") nth(1 masters))
    (t car(masters)))
)

; Every wire is one straight segment (net from to) between plan points.
procedure(gmIdBcDesignerSegments()
  list(
    list("vdd" "V1.PLUS" "Rv.V1")
    list("vdd" "Rv.V1" "Rv.I0")
    list("vdd" "I0.PLUS" "Rv.I0")
    list("vdd" "Rv.I0" "Rv.M1")
    list("vdd" "M1.S" "Rv.M1")
    list("vdd" "Rv.M1" "Rv.V2")
    list("vdd" "V2.MINUS" "Rv.V2")
    list("gnd!" "V1.MINUS" "Rg.V1")
    list("gnd!" "Rg.V1" "GND1.gnd!")
    list("gnd!" "Rg.V1" "Rg.M0")
    list("gnd!" "M0.S" "Rg.M0")
    list("gnd!" "Rg.M0" "Rg.V0")
    list("gnd!" "V0.MINUS" "Rg.V0")
    list("gnd!" "Rg.V0" "Rg.I1")
    list("gnd!" "I1.MINUS" "Rg.I1")
    list("drain_gate_nmos" "M0.D" "Jn")
    list("drain_gate_nmos" "Jn" "I0.MINUS")
    list("drain_gate_nmos" "Jn" "Ln.top")
    list("drain_gate_nmos" "Ln.top" "Ln.gate")
    list("drain_gate_nmos" "Ln.gate" "M0.G")
    list("drain_gate_pmos" "M1.D" "Jp")
    list("drain_gate_pmos" "Jp" "I1.PLUS")
    list("drain_gate_pmos" "Jp" "Lp.bottom")
    list("drain_gate_pmos" "Lp.bottom" "Lp.gate")
    list("drain_gate_pmos" "Lp.gate" "M1.G")
    list("vbs_nmos_net" "M0.B" "Bn")
    list("vbs_nmos_net" "Bn" "V0.PLUS")
    list("vbs_pmos_net" "M1.B" "Bp")
    list("vbs_pmos_net" "Bp" "V2.PLUS"))
)

; One label per net: (net from to anchorOffset justification); the anchor is
; the "from" point plus the offset, on the from-to wire.
procedure(gmIdBcDesignerLabels()
  list(
    list("vdd" "Rv.V1" "Rv.I0" list(0.125 0.0) "lowerLeft")
    list("gnd!" "Rg.V1" "Rg.M0" list(0.125 0.0) "lowerLeft")
    list("drain_gate_nmos" "Ln.top" "Jn" list(0.0625 0.0) "lowerLeft")
    list("drain_gate_pmos" "Lp.bottom" "Jp" list(0.0625 0.0) "lowerLeft")
    list("vbs_nmos_net" "Bn" "M0.B" list(-0.125 0.0) "lowerRight")
    list("vbs_pmos_net" "Bp" "M1.B" list(-0.125 0.0) "lowerRight"))
)

; Geometry check before drawing. segments: (net from to fromName toName);
; pins: (net point name). Wires of one net meet only at shared end points,
; wires of different nets never touch, each pin is the end of exactly one
; wire of its own net and lies on no other wire, and at most three wire
; ends meet at any point.
procedure(gmIdBcDesignerSelfCheck(segments pins)
  let((rest s1 s2 box point pin hits ends key)
    foreach(s1 segments
      gmIdBcExpect((abs(xCoord(cadr(s1)) - xCoord(caddr(s1))) < 1.0e-6) !=
                   (abs(yCoord(cadr(s1)) - yCoord(caddr(s1))) < 1.0e-6)
        sprintf(nil "a straight, non-zero %s wire from %s to %s" car(s1) cadddr(s1) nth(4 s1))))
    rest = segments
    while(rest
      s1 = car(rest)
      rest = cdr(rest)
      foreach(s2 rest
        box = gmIdBcMeet(s1 s2)
        when(box
          point = car(box)
          gmIdBcExpect(car(s1) == car(s2) && gmIdBcSamePoint(point cadr(box)) &&
                       (gmIdBcSamePoint(point cadr(s1)) || gmIdBcSamePoint(point caddr(s1))) &&
                       (gmIdBcSamePoint(point cadr(s2)) || gmIdBcSamePoint(point caddr(s2)))
            sprintf(nil "the %s wire %s-%s and the %s wire %s-%s to meet only at a shared end point"
              car(s1) cadddr(s1) nth(4 s1) car(s2) cadddr(s2) nth(4 s2))))))
    foreach(pin pins
      hits = 0
      foreach(s1 segments
        when(gmIdBcOnSegment(cadr(pin) cadr(s1) caddr(s1))
          gmIdBcExpect(car(s1) == car(pin) &&
                       (gmIdBcSamePoint(cadr(pin) cadr(s1)) || gmIdBcSamePoint(cadr(pin) caddr(s1)))
            sprintf(nil "pin %s to touch only the end of a %s wire" caddr(pin) car(pin)))
          hits = hits + 1))
      gmIdBcExpect(hits == 1 sprintf(nil "exactly one wire at pin %s" caddr(pin))))
    ends = makeTable('gmIdBcEnds 0)
    foreach(s1 segments
      foreach(point list(cadr(s1) caddr(s1))
        key = sprintf(nil "%.6f %.6f" xCoord(point) yCoord(point))
        ends[key] = ends[key] + 1
        gmIdBcExpect(ends[key] <= 3 sprintf(nil "at most three wire ends at %s" key))))
    t
  )
)

; The drawing's own checks, run on the plan alone before anything is placed
; : every planned pin touched by exactly one wire end, no crossings,
; no T-junctions, at most three wire ends at a point, all on the grid.
procedure(gmIdBcDesignerPrecheck(plan rows)
  let((p row key pins seg a b segments)
    p = plan['points]
    foreach(row rows
      key = strcat(car(row) "." cadr(row))
      unless(p[key] error("gmId schematic: internal error, no planned point for pin %s.\n" key))
      pins = cons(list(caddr(row) p[key] key) pins))
    foreach(seg gmIdBcDesignerSegments()
      a = p[cadr(seg)]
      b = p[caddr(seg)]
      unless(a && b
        error("gmId schematic: internal error, unknown point in %L.\n" seg))
      segments = cons(list(car(seg) a b cadr(seg) caddr(seg)) segments))
    segments = reverse(segments)
    gmIdBcDesignerSelfCheck(segments pins)
    foreach(seg segments
      foreach(a list(cadr(seg) caddr(seg))
        gmIdBcExpect(gmIdBcOnGrid(xCoord(a)) && gmIdBcOnGrid(yCoord(a))
          sprintf(nil "pins and corners on the 0.0625 schematic grid (%s wire at %L)" car(seg) a))))
    t
  )
)

procedure(gmIdBcSegment(cv a b)
  let((wire)
    wire = schCreateWire(cv "draw" "direct" list(a b) 0.0625 0.0625 0.0)
    unless(wire && length(wire) == 1
      error("gmId schematic: wire creation failed for %L -> %L.\n" a b))
    car(wire)
  )
)

; Check the placed pins against the plan, check the geometry, then draw the
; wires and one label per net.
procedure(gmIdBcDesignerDraw(cv plan instances rows)
  let((p dbu row key actual pins seg a b segments wires wire label anchor count)
    p = plan['points]
    dbu = plan['dbu]
    pins = nil
    foreach(row rows
      key = strcat(car(row) "." cadr(row))
      actual = gmIdBcSnapPoint(gmIdBcPinPoint(instances[car(row)] cadr(row)) dbu)
      unless(p[key] && gmIdBcSamePoint(actual p[key])
        error("gmId schematic: pin %s is at %L but the plan expects %L; please report this (the placed symbol and its pin figure disagree).\n"
          key actual p[key]))
      pins = cons(list(caddr(row) actual key) pins))
    segments = nil
    foreach(seg gmIdBcDesignerSegments()
      a = p[cadr(seg)]
      b = p[caddr(seg)]
      unless(a && b
        error("gmId schematic: internal error, unknown point in %L.\n" seg))
      segments = cons(list(car(seg) a b cadr(seg) caddr(seg)) segments))
    segments = reverse(segments)
    gmIdBcDesignerSelfCheck(segments pins)
    ; schCreateWire snaps every point to its 0.0625 spacing arguments.
    foreach(seg segments
      foreach(a list(cadr(seg) caddr(seg))
        gmIdBcExpect(gmIdBcOnGrid(xCoord(a)) && gmIdBcOnGrid(yCoord(a))
          sprintf(nil "pins and corners on the 0.0625 schematic grid (%s wire at %L)" car(seg) a))))
    wires = makeTable('gmIdBcWires nil)
    foreach(seg segments
      wire = gmIdBcSegment(cv cadr(seg) caddr(seg))
      wires[strcat(cadddr(seg) "|" nth(4 seg))] = wire
      wires[strcat(nth(4 seg) "|" cadddr(seg))] = wire)
    count = 0
    foreach(label gmIdBcDesignerLabels()
      wire = wires[strcat(cadr(label) "|" caddr(label))]
      anchor = gmIdBcSnapPoint(gmIdBcAdd(p[cadr(label)] cadddr(label)) dbu)
      unless(wire && gmIdBcOnSegment(anchor p[cadr(label)] p[caddr(label)])
        error("gmId schematic: internal error placing the %s label.\n" car(label)))
      unless(schCreateWireLabel(cv wire anchor car(label) nth(4 label) "R0" "stick" 0.075 nil)
        error("gmId schematic: label creation failed for net %s.\n" car(label)))
      count = count + 1)
    plan['dots] = gmIdBcDesignerDots(cv segments)
    printf("  DESIGNER_DRAWING wires=%d labels=%d solder_dots=%d V2_ORIENT=%s; straight wires joined only at shared end points\n"
      length(segments) count length(plan['dots]) plan['orients]["V2"])
    t
  )
)

procedure(gmIdBcOnGrid(value)
  abs(value / 0.0625 - round(value / 0.0625)) < 1.0e-6
)

; Solder dots where three wire ends meet (cosmetic: the wires are connected
; by their shared end points either way). Returns the dot shapes created.
procedure(gmIdBcDesignerDots(cv segments)
  let((ends seg point key points dot dots)
    ends = makeTable('gmIdBcDotEnds 0)
    points = nil
    foreach(seg segments
      foreach(point list(cadr(seg) caddr(seg))
        key = sprintf(nil "%.6f %.6f" xCoord(point) yCoord(point))
        ends[key] = ends[key] + 1
        when(ends[key] == 3 points = cons(point points))))
    dots = nil
    when(isCallable('schSolder)
      foreach(point reverse(points)
        dot = car(errset(schSolder(cv point) nil))
        when(dot dots = cons(dot dots))))
    dots
  )
)

; If the dots themselves upset the schematic checker, drop them and re-check:
; the drawing is still valid without them.
procedure(gmIdBcDropDotsIfMarked(cv plan)
  let((dot)
    when(plan && plan['dots] && cv~>markers
      printf("  NOTE: the schematic check marked the drawing; removing the %d solder dot(s) and checking again.\n"
        length(plan['dots]))
      foreach(dot plan['dots] dbDeleteObject(dot))
      plan['dots] = nil
      schCheck(cv))
    t
  )
)

procedure(gmIdBcRun(cfg cellName @optional deviceSetupProc)
  let((libName cv masters master instances rows row committed owned target style dbu
       plan name outcome)
    libName = car(cfg['targetLCV])
    target = list(libName cellName "schematic")
    unless(ddGetObj(libName)
      error("gmId connectivity: design library %s is not visible.\n" libName))
    unless(pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*$" cellName)
      error("gmId connectivity: invalid destination cell name.\n"))
    when(ddGetObj(libName cellName)
      error("gmId connectivity: destination cell %s/%s exists. Pass a NEW cell name.\n"
        libName cellName))
    unless(gmIdBcFamilyP(cfg)
      error("gmId connectivity: this stage needs a MOS pair the geometry adapter can size (Validate says why not).\n"))
    unless(cfg['biasMode] == 'diodeConnected
      error("gmId connectivity: this stage requires diode-connected bias.\n"))
    style = gmIdBcStyle(cfg)
    gmIdBcRequireSchematicApis()
    printf("\n========== GMID CONNECTIVITY BUILD BEGIN ==========\n")
    printf("  BUILDER_REVISION=0.3 PATCH=0.3p2 DRAWING=%s TARGET_LCV=%L\n"
      gmIdBcDrawingRevision() target)
    if(style == "compact" then
      printf("  DRAWING_STYLE=COMPACT_V3 WIRE_LABEL_HEIGHT=0.075\n")
    else
      printf("  DRAWING_STYLE=DESIGNER (VDD and ground rails, straight wires, one label per net) WIRE_LABEL_HEIGHT=0.075\n"))
    if(deviceSetupProc then
      printf("  STAGE=FIRST_PAIR_GEOMETRY_AND_CONNECTIVITY\n")
      printf("  REQUESTED_GEOMETRY_FIRST_PAIR=%L (meters)\n" car(cfg['geometryPairs]))
    else
      printf("  STAGE=CONNECTIVITY_ONLY; MOS geometry remains at PDK defaults.\n")
      printf("  REQUESTED_GEOMETRY_FIRST_PAIR=%L (not applied in this stage)\n"
        car(cfg['geometryPairs])))
    instances = makeTable('gmIdBcInstances nil)
    rows = list(
      list("V1" "PLUS"  "vdd"             list(0.5 0.0))
      list("V1" "MINUS" "gnd!"            list(0.5 0.0))
      list("GND1" "gnd!" "gnd!"           list(0.5 0.0))
      list("I0" "PLUS"  "vdd"             list(0.5 0.0))
      list("I0" "MINUS" "drain_gate_nmos" list(0.5 0.0))
      list("M0" "D" "drain_gate_nmos"     list(0.0 0.5))
      list("M0" "G" "drain_gate_nmos"     list(-0.5 0.0))
      list("M0" "S" "gnd!"                list(0.0 -0.5))
      list("M0" "B" "vbs_nmos_net"        list(0.875 0.0))
      list("V0" "PLUS"  "vbs_nmos_net"    list(0.5 0.0))
      list("V0" "MINUS" "gnd!"            list(0.5 0.0))
      list("M1" "D" "drain_gate_pmos"     list(0.0 -0.5))
      list("M1" "G" "drain_gate_pmos"     list(-0.5 0.0))
      list("M1" "S" "vdd"                 list(0.0 0.5))
      list("M1" "B" "vbs_pmos_net"        list(0.875 0.0))
      list("I1" "PLUS"  "drain_gate_pmos" list(0.5 0.0))
      list("I1" "MINUS" "gnd!"            list(0.5 0.0))
      list("V2" "PLUS"  "vbs_pmos_net"    list(0.5 0.0))
      list("V2" "MINUS" "vdd"             list(0.5 0.0)))
    unwindProtect(
      progn(
        ; Hold each read-only master handle until placement/checking has ended.
        master = gmIdBcMaster(cfg['deviceLibrary] cfg['nmosCell])
        masters = cons(master masters)
        master = gmIdBcMaster(cfg['deviceLibrary] cfg['pmosCell])
        masters = cons(master masters)
        master = gmIdBcMaster("analogLib" "vdc")
        masters = cons(master masters)
        master = gmIdBcMaster("analogLib" "idc")
        masters = cons(master masters)
        master = gmIdBcMaster("analogLib" "gnd")
        masters = cons(master masters)
        ; Recheck after opening masters. Never use destructive write mode.
        when(ddGetObj(libName cellName)
          error("gmId connectivity: destination cell appeared; choose a new name.\n"))
        cv = dbOpenCellViewByType(libName cellName "schematic" "schematic" "a")
        unless(cv
          error("gmId connectivity: cannot create destination (check writability/lock).\n"))
        unless(cv~>mode == "a" && null(cv~>instances) && null(cv~>shapes) &&
               null(cv~>nets) && null(cv~>terminals)
          error("gmId connectivity: destination is not an empty writable schematic.\n"))
        owned = t
        unless(style == "compact"
          ; Designer drawing: positions follow from the symbols' pin figures.
          ; Symbols that do not fit it get the compact drawing (same circuit).
          dbu = cv~>DBUPerUU
          unless(numberp(dbu) && dbu > 0 dbu = 160.0)
          outcome = errset(
            progn(
              plan = gmIdBcDesignerPlan(masters float(dbu))
              gmIdBcDesignerPrecheck(plan rows)
              plan)
            t)
          unless(outcome && car(outcome)
            plan = nil
            style = "compact"
            printf("  NOTE=DESIGNER_DRAWING_DOES_NOT_FIT these symbols (message above); drawn in the compact style instead: labelled stubs, same instances, connections and netlist.\n")
            printf("  DRAWING_STYLE=COMPACT_V3 (automatic fallback)\n")))
        if(style == "compact" then
          ; masters list order after cons: gnd, idc, vdc, PMOS, NMOS.
          instances["M0"] = gmIdBcInstance(cv nth(4 masters) "M0" list(0.0 0.0))
          instances["M1"] = gmIdBcInstance(cv nth(3 masters) "M1" list(4.0 0.0))
          instances["V1"] = gmIdBcInstance(cv nth(2 masters) "V1" list(-2.25 1.5))
          ; Offset V0 vertically so its long body-net label does not share
          ; the NMOS gate label's baseline.
          instances["V0"] = gmIdBcInstance(cv nth(2 masters) "V0" list(-2.25 -0.25))
          instances["V2"] = gmIdBcInstance(cv nth(2 masters) "V2" list(4.0 1.5))
          instances["I0"] = gmIdBcInstance(cv nth(1 masters) "I0" list(0.0 1.5))
          instances["I1"] = gmIdBcInstance(cv nth(1 masters) "I1" list(4.0 -1.5))
          instances["GND1"] = gmIdBcInstance(cv car(masters) "GND1" list(-2.25 -1.5))
        else
          foreach(name gmIdBcDesignerOrder()
            instances[name] = gmIdBcInstance(cv gmIdBcDesignerMaster(masters name) name
              plan['origins][name] plan['orients][name])))
        gmIdBcSourceValue(instances["V1"] "vdc" cfg['vdd])
        gmIdBcSourceValue(instances["V0"] "vdc" cfg['vbsN])
        gmIdBcSourceValue(instances["V2"] "vdc" cfg['vbsP])
        gmIdBcSourceValue(instances["I0"] "idc" cfg['sweepStart])
        gmIdBcSourceValue(instances["I1"] "idc" cfg['sweepStart])
        gmIdBcPrintDefaultGeometry(instances["M0"])
        gmIdBcPrintDefaultGeometry(instances["M1"])
        if(style == "compact" then
          foreach(row rows
            gmIdBcWire(cv instances[car(row)] cadr(row) caddr(row) cadddr(row)))
        else
          gmIdBcDesignerDraw(cv plan instances rows))
        ; The extractor materializes instTerms before we inspect their nets.
        schCheck(cv)
        when(deviceSetupProc
          unless(funcall(deviceSetupProc instances["M0"] cfg)
            error("gmId geometry: device setup failed for M0.\n"))
          unless(funcall(deviceSetupProc instances["M1"] cfg)
            error("gmId geometry: device setup failed for M1.\n"))
          schCheck(cv))
        gmIdBcDropDotsIfMarked(cv plan)
        gmIdBcAssertConnections(cv instances rows)
        printf("  SCHEMATIC_MARKERS=%d\n" length(cv~>markers))
        when(cv~>markers
          error("gmId connectivity: schematic checker created markers; refusing to save.\n"))
        unless(dbSave(cv)
          error("gmId connectivity: dbSave failed.\n"))
        committed = t
        if(deviceSetupProc then
          printf("  RESULT=GEOMETRY_AND_CONNECTIVITY_PASS; saved %L\n" target)
          printf("  NEXT=Spectre netlist verification of the first geometry pair.\n")
        else
          printf("  RESULT=CONNECTIVITY_PASS; saved %L\n" target)
          printf("  NEXT=PDK geometry/callback adapter, then netlist verification.\n"))
        printf("========== GMID CONNECTIVITY BUILD END ==========\n\n")
        target
      )
      progn(
        when(cv
          if(owned && !committed then
            dbPurge(cv)
          else
            dbClose(cv)))
        foreach(master masters dbClose(master))
        unless(committed
          if(deviceSetupProc then
            printf("  RESULT=GEOMETRY_AND_CONNECTIVITY_FAILED; no successful save.\n")
          else
            printf("  RESULT=CONNECTIVITY_FAILED; no successful save.\n"))
          printf("  If a destination cell remains, retry with a NEW cell name.\n")
          printf("========== GMID CONNECTIVITY BUILD END ==========\n\n"))
      )
    )
  )
)

; ===========================================================================
; 2. Device sizing
; ===========================================================================

; Value lists (including choices and simulator DPLs) are copied recursively;
; references to DD/database identifiers remain identifiers.
procedure(gmIdGeoCopyValue(value)
  if(listp(value) && value then
    cons(gmIdGeoCopyValue(car(value)) gmIdGeoCopyValue(cdr(value)))
  else
    value)
)

; Build a unique schema from the installed CDF, preserving PDK-specific slots.
; The constructed expression is a defstruct declaration, never user text.
procedure(gmIdGeoSchema(source structName extraFields)
  let((seen field)
    seen = makeTable('gmIdGeoSchemaFields nil)
    foreach(field getq(source ?) seen[field] = t)
    foreach(field extraFields seen[field] = t)
    eval(cons('defstruct cons(structName getq(seen ?))))
    t
  )
)

unless(getd('make_gmIdGeoFormField)
  defstruct(gmIdGeoFormField value defValue lastValue editable enabled invisible))

; One mirror structure per cell. Its slots are the cell's parameter
; names, and two tsmcN65 MOS cells need not have exactly the same ones.
procedure(gmIdGeoMirrorStruct(inst)
  stringToSymbol(sprintf(nil "gmIdGeoCdfMirror_%s_%s"
    buildString(parseString(inst~>libName "-.+ ") "_")
    buildString(parseString(inst~>cellName "-.+ ") "_")))
)

procedure(gmIdGeoMirror(inst)
  let((source mirror nativeParam mirrorParam field fields names pair formField
       structName maker paramStruct paramMaker paramFields)
    source = cdfGetInstCDF(inst)
    unless(source && source->parameters
      error("gmId geometry: no instance CDF on %s.\n" inst~>name))
    ; The callers check the form initializer (gmIdGeoTsmcSetup, PAS)
    foreach(nativeParam source->parameters
      names = cons(concat(nativeParam->name) names))
    fields = append(names list('libraryName 'cellName 'viewName 'instanceName))
    structName = gmIdGeoMirrorStruct(inst)
    maker = concat("make_" structName)
    unless(getd(maker)
      gmIdGeoSchema(source structName fields))
    ; One parameter structure per cell too, with every attribute any of
    ; its parameters has (a GPDK cell sized after a tsmcN65 cell in the same
    ; session may have attributes the tsmcN65 parameters had not)
    paramStruct = stringToSymbol(sprintf(nil "gmIdGeoParamMirror_%s_%s"
      buildString(parseString(inst~>libName "-.+ ") "_")
      buildString(parseString(inst~>cellName "-.+ ") "_")))
    paramMaker = concat("make_" paramStruct)
    unless(getd(paramMaker)
      foreach(nativeParam source->parameters
        paramFields = append(paramFields getq(nativeParam ?)))
      gmIdGeoSchema(car(source->parameters) paramStruct paramFields))
    mirror = funcall(maker)
    foreach(field getq(source ?)
      putprop(mirror gmIdGeoCopyValue(get(source field)) field))
    mirror->id = ddGetObj(inst~>libName inst~>cellName)
    mirror->type = "cellData"
    mirror->parameters = nil
    foreach(nativeParam source->parameters
      mirrorParam = funcall(paramMaker)
      foreach(field getq(nativeParam ?)
        putprop(mirrorParam gmIdGeoCopyValue(get(nativeParam field)) field))
      mirror->parameters = cons(mirrorParam mirror->parameters)
      putprop(mirror mirrorParam concat(nativeParam->name)))
    mirror->parameters = reverse(mirror->parameters)
    foreach(pair list(list('libraryName inst~>libName)
                      list('cellName inst~>cellName)
                      list('viewName inst~>viewName)
                      list('instanceName inst~>name))
      formField = make_gmIdGeoFormField(?value cadr(pair) ?defValue cadr(pair)
                    ?lastValue cadr(pair) ?editable t ?enabled t ?invisible nil)
      putprop(mirror formField car(pair)))
    mirror
  )
)

procedure(gmIdGeoParam(cdfData name)
  let((param)
    param = get(cdfData concat(name))
    unless(param && param->name == name
      error("gmId geometry: missing mirrored parameter %s.\n" name))
    param
  )
)

procedure(gmIdGeoLiteralP(value)
  numberp(value) || (stringp(value) && pcreMatchp(
    "^[+-]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)(?:[eE][+-]?[0-9]+)?(?:[fpnumkKMGT]|meg)?$"
    value))
)

; Parse only numerical literals; never evaluate CEL expressions in SKILL.
procedure(gmIdGeoNumber(value context)
  let((parsed)
    if(numberp(value) then
      parsed = value
    else
      unless(gmIdGeoLiteralP(value)
        error("gmId geometry: %s requires a numeric literal, found %L.\n" context value))
      parsed = cdfParseFloatString(value))
    unless(numberp(parsed)
      error("gmId geometry: cannot parse %s=%L.\n" context value))
    parsed
  )
)

procedure(gmIdGeoCloseNumber(actual expected)
  abs(actual - expected) <= max(1.0e-30 abs(expected) * 1.0e-6)
)

procedure(gmIdGeoExpect(cdfData name expected)
  let((actual)
    actual = gmIdGeoNumber(gmIdGeoParam(cdfData name)->value name)
    unless(gmIdGeoCloseNumber(actual expected)
      error("gmId geometry: %s expected %.12g, obtained %.12g; PDK may have adjusted/rejected the request.\n"
        name expected actual))
    t
  )
)

; ---------------------------------------------------------------------------
; Revision 0.5: simInfo, CDF values and SI text (every device)
; ---------------------------------------------------------------------------

; A simInfo name (a symbol in Virtuoso; a string in some PDKs) as a string.
procedure(gmIdGeoName(value)
  cond(
    (stringp(value) value)
    (value && symbolp(value) strcat(value))
    (t nil))
)

procedure(gmIdGeoNames(values)
  let((names value)
    foreach(value values names = cons(gmIdGeoName(value) names))
    reverse(names)
  )
)

; The value of key (a string) in a disembodied property list, or nil.
procedure(gmIdGeoDpl(dpl key)
  let((tail found value)
    when(listp(dpl) && dpl && null(car(dpl))
      tail = cdr(dpl)
      while(tail && !found
        when(gmIdGeoName(car(tail)) == key
          found = t
          value = cadr(tail))
        tail = cddr(tail)))
    value
  )
)

; The cell's Spectre simInfo (a disembodied property list), or nil.
procedure(gmIdGeoSpectreInfo(cdfData)
  let((simInfo outcome info)
    simInfo = when(cdfData cdfData->simInfo)
    outcome = when(simInfo errset(simInfo->spectre nil))
    info = when(outcome car(outcome))
    when(listp(info) && info && null(car(info)) info)
  )
)

; The CDF parameter an instance parameter is netlisted from: the one
; propMapping (nil w simW ...) names, else the parameter of the same name.
procedure(gmIdGeoMappedName(mapping name)
  let((source)
    source = gmIdGeoName(gmIdGeoDpl(mapping name))
    if(source then source else name)
  )
)

; A number, or a product of numbers and iPar("name") terms.
procedure(gmIdGeoProductPattern()
  let((term)
    term = "(?:[+-]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)(?:[eE][+-]?[0-9]+)?(?:[fpnumkKMGT]|meg)?|iPar[(]\"[A-Za-z_][A-Za-z0-9_]*\"[)])"
    strcat("^[ \t]*" term "(?:[ \t]*[*][ \t]*" term ")*[ \t]*$")
  )
)

; The value a CDF parameter is netlisted with: a number, or nil when it is
; blank (then it is not netlisted). Numbers and products of numbers and
; iPar("name") terms (gpdk180: simM = iPar("m")*iPar("fingers")) are
; evaluated here, never as SKILL; anything else is refused.
procedure(gmIdGeoValueOf(cdfData name depth context)
  let((param value)
    param = cdfFindParamByName(cdfData name)
    unless(param
      error("gmId geometry: %s refers to %s, which the CDF does not have.\n" context name))
    value = param->value
    ; a cell CDF's parameter may have no value of its own: its default
    when(null(value) && param->paramType != "boolean"
      value = param->defValue)
    cond(
      (numberp(value) 1.0 * value)
      (null(value) nil)
      (!stringp(value)
        error("gmId geometry: %s=%L is not a number.\n" context value))
      (!pcreMatchp("[^ \t]" value) nil)
      (gmIdGeoLiteralP(value) gmIdGeoNumber(value context))
      (t gmIdGeoProductValue(cdfData value depth context)))
  )
)

procedure(gmIdGeoProductValue(cdfData text depth context)
  let((product factor token name inner)
    unless(pcreMatchp(gmIdGeoProductPattern() text)
      error("gmId geometry: %s=%L is an expression the Toolbox does not evaluate (only numbers and iPar(\"name\") products).\n"
        context text))
    when(depth > 3
      error("gmId geometry: %s: %L nests too deeply.\n" context text))
    product = 1.0
    foreach(factor parseString(text "*")
      token = buildString(parseString(factor " \t") "")
      if(gmIdGeoLiteralP(token) then
        product = product * gmIdGeoNumber(token context)
      else
        name = cadr(parseString(token "\""))
        inner = gmIdGeoValueOf(cdfData name depth + 1
                  sprintf(nil "%s, iPar(\"%s\")" context name))
        unless(numberp(inner)
          error("gmId geometry: %s: iPar(\"%s\") is blank.\n" context name))
        product = product * inner))
    product
  )
)

; The Spectre instance parameters ADE's netlister writes for an instance (or
; for a cell's defaults): each name of the simInfo's instParameters, from the
; CDF parameter propMapping names; blank ones are not written.
; list(list(name number) ...), in simInfo order.
procedure(gmIdGeoNetlistParams(cdfData context)
  let((info mapping entry name source rows value)
    info = gmIdGeoSpectreInfo(cdfData)
    unless(info error("gmId geometry: %s has no Spectre simInfo.\n" context))
    mapping = gmIdGeoDpl(info "propMapping")
    foreach(entry gmIdGeoDpl(info "instParameters")
      name = gmIdGeoName(entry)
      source = gmIdGeoMappedName(mapping name)
      when(name && cdfFindParamByName(cdfData source)
        value = gmIdGeoValueOf(cdfData source 0 sprintf(nil "%s %s" context source))
        when(numberp(value) rows = cons(list(name value) rows))))
    reverse(rows)
  )
)

; The model a cell netlists: the default of its CDF model parameter (an
; identifier), or nil.
procedure(gmIdGeoModelDefault(cdfData)
  let((param value)
    param = when(cdfData cdfFindParamByName(cdfData "model"))
    value = when(param param->defValue)
    when(stringp(value) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*$" value) value)
  )
)

procedure(gmIdGeoCdfValue(cdfData name)
  let((param)
    param = cdfFindParamByName(cdfData name)
    unless(param error("gmId netlist: missing CDF parameter %s.\n" name))
    param->value
  )
)

; A length as a designer types it in a Properties form (5u, 280n, 1.5u):
; PAS callbacks get the same text.
procedure(gmIdGeoSiText(value)
  let((x scale suffix row)
    x = abs(1.0 * value)
    scale = 1.0
    suffix = ""
    when(x > 0.0 && x < 1.0
      foreach(row list(list(1.0e-3 "m") list(1.0e-6 "u") list(1.0e-9 "n")
                       list(1.0e-12 "p") list(1.0e-15 "f"))
        when(suffix == "" && x >= car(row) * (1.0 - 1.0e-9)
          scale = car(row)
          suffix = cadr(row))))
    sprintf(nil "%.12g%s" 1.0 * value / scale suffix)
  )
)

; ---------------------------------------------------------------------------
; Revision 0.6: the PDK adapter (tsmcN65 only) and channel names
; ---------------------------------------------------------------------------

; The PDK adapter a cell's CDF calls for: "tsmc" or nil (0.6: the Cadence
; GPDK one of 0.5 is gone; those cells are generic).
procedure(gmIdGeoFamily(cdfData)
  cond(
    (!cdfData nil)
    (cdfData->formInitProc == "tsmcCdfFormInitCB" && null(cdfData->doneProc) "tsmc")
    (t nil))
)

procedure(gmIdGeoPmosNameP(cell)
  stringp(cell) && pcreMatchp("^(pch|pmos)" cell)
)

; The channel type a cell's name states: "n" (a word nch, nmos or nfet:
; nch_lvt, nmos1v, nmos_rf, nfet_01v8, sg13_lv_nmos), "p" (pch, pmos, pfet),
; or nil when the name does not say (ne, pe, N_12_HSL ...). Only a name that
; states the other type is refused; the first simulated W/L checks the rest.
procedure(gmIdGeoChannel(cell)
  let((name n p)
    name = if(stringp(cell) then lowerCase(cell) else "")
    n = pcreMatchp("(^|[^a-z])(nch|nmos|nfet)" name)
    p = pcreMatchp("(^|[^a-z])(pch|pmos|pfet)" name)
    cond(
      (n && !p "n")
      (p && !n "p")
      (t nil)))
)

; ---------------------------------------------------------------------------
; The tsmcN65 MOS family (revision 0.4, widened in 0.5)
; ---------------------------------------------------------------------------
; nch_25/pch_25 and the cells like them. Their CDF contract: form
; initializer tsmcCdfFormInitCB, no done procedure, the parameters of
; gmIdGeoContractParams(), and one callback function per cell, called as
; "<function>( '<parameter> )" (each cell its own function). Every tsmcN65
; MOS cell with that contract is sized the same way; its function is read from
; its own CDF. Its model is its CDF model parameter's default, which may
; differ from the cell name (nch_25_dnw_mac: nch_25_mac).

procedure(gmIdGeoContractParams()
  list("w" "wf" "l" "fingers" "nf" "simM" "totalM" "calcDiff" "calcParam"
       "model" "sd" "ad" "as" "pd" "ps" "nrd" "nrs" "sa" "sb" "sca" "scb" "scc")
)

; The parameters gmIdGeoTsmcSetup edits, each through the cell's callback.
procedure(gmIdGeoEditedParams()
  list("calcDiff" "calcParam" "fingers" "simM" "l" "w")
)

; The cell's callback function, from its parameter w: "<fn>( 'w )" -> "fn".
procedure(gmIdGeoCallbackName(cdfData)
  let((param text name)
    param = when(cdfData cdfFindParamByName(cdfData "w"))
    text = when(param param->callback)
    when(stringp(text) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*[(] 'w [)]$" text)
      name = car(parseString(text "("))
      when(sprintf(nil "%s( 'w )" name) == text name))
  )
)

; The 16 instance parameters the deck writes for a tsmcN65 MOS device,
; verified on nch_25: (netlist name, CDF parameter).
procedure(gmIdGeoTsmcNetlistMap()
  list(list("l" "l") list("w" "wf") list("nf" "fingers") list("m" "simM")
       list("sd" "sd") list("ad" "ad") list("as" "as") list("pd" "pd")
       list("ps" "ps") list("nrd" "nrd") list("nrs" "nrs") list("sa" "sa")
       list("sb" "sb") list("sca" "sca") list("scb" "scb") list("scc" "scc"))
)

; Why a tsmcN65 MOS cell other than nch_25/pch_25 would not be netlisted
; as they are, or nil. It is, when its Spectre simInfo equals the reference
; cell's (nch_25; pch_25 for a p-channel cell), or when it netlists each of
; the 16 parameters from the same CDF parameter, its model as the only other
; parameter, and no other instance parameter with a value.
procedure(gmIdGeoTsmcNetlistProblem(lib cell cdfData)
  let((reference referenceObj info refInfo names mapping others row name source
       outcome problem)
    reference = if(gmIdGeoPmosNameP(cell) then "pch_25" else "nch_25")
    info = gmIdGeoSpectreInfo(cdfData)
    referenceObj = when(cell != reference ddGetObj(lib reference))
    refInfo = when(referenceObj gmIdGeoSpectreInfo(cdfGetCellCDF(referenceObj)))
    cond(
      (cell == reference nil)
      (!info sprintf(nil "%s/%s has no Spectre simInfo" lib cell))
      (refInfo && equal(info refInfo) nil)
      (t
        names = gmIdGeoNames(gmIdGeoDpl(info "instParameters"))
        mapping = gmIdGeoDpl(info "propMapping")
        others = gmIdGeoNames(gmIdGeoDpl(info "otherParameters"))
        unless(equal(others list("model"))
          problem = sprintf(nil "%s/%s is netlisted with the other parameters %L, not (model) as %s"
            lib cell others reference))
        foreach(row gmIdGeoTsmcNetlistMap()
          name = car(row)
          unless(problem || (member(name names) && gmIdGeoMappedName(mapping name) == cadr(row))
            problem = sprintf(nil "%s/%s is netlisted differently from %s: its Spectre instance parameter %s %s"
              lib cell reference name
              if(member(name names) then
                sprintf(nil "comes from %s, not %s" gmIdGeoMappedName(mapping name) cadr(row))
              else
                "is missing"))))
        foreach(name names
          unless(problem || assoc(name gmIdGeoTsmcNetlistMap())
            source = gmIdGeoMappedName(mapping name)
            when(cdfFindParamByName(cdfData source)
              outcome = errset(gmIdGeoValueOf(cdfData source 0 sprintf(nil "%s/%s %s" lib cell source)) nil)
              unless(outcome && null(car(outcome))
                problem = sprintf(nil "%s/%s also netlists the instance parameter %s (%s=%L), which the Toolbox's deck does not write"
                  lib cell name source cdfFindParamByName(cdfData source)->defValue)))))
        problem))
  )
)

; Why lib/cell cannot be sized as a tsmcN65 MOS device, or nil.
procedure(gmIdGeoTsmcProblem(lib cell cdfData)
  let((name param callbackName problem)
    foreach(name gmIdGeoContractParams()
      unless(problem || cdfFindParamByName(cdfData name)
        problem = sprintf(nil "%s/%s has no parameter %s, so it is not a MOS device like nch_25"
          lib cell name)))
    unless(problem || gmIdGeoModelDefault(cdfData)
      problem = sprintf(nil "%s/%s: its model parameter is %L, not a model name"
        lib cell cdfFindParamByName(cdfData "model")->defValue))
    unless(problem
      callbackName = gmIdGeoCallbackName(cdfData)
      unless(callbackName
        problem = sprintf(nil "%s/%s: the callback of its parameter w is %L, not <function>( 'w )"
          lib cell cdfFindParamByName(cdfData "w")->callback)))
    foreach(name gmIdGeoEditedParams()
      unless(problem
        param = cdfFindParamByName(cdfData name)
        unless(param->callback == sprintf(nil "%s( '%s )" callbackName name)
          problem = sprintf(nil "%s/%s: the callback of its parameter %s is %L, not %s( '%s )"
            lib cell name param->callback callbackName name))))
    unless(problem problem = gmIdGeoTsmcNetlistProblem(lib cell cdfData))
    problem
  )
)

; ---------------------------------------------------------------------------
; Revision 0.6: terminals of any MOS cell
; ---------------------------------------------------------------------------

unless(boundp('gmIdGeoState) && gmIdGeoState
  gmIdGeoState = makeTable('gmIdGeoState nil))

; The bench role of a MOS terminal name: "D" "G" "S" "B", or nil.
procedure(gmIdGeoTermRole(name)
  let((text)
    text = if(stringp(name) then lowerCase(name) else "")
    cond(
      (member(text list("d" "drain")) "D")
      (member(text list("g" "gate")) "G")
      (member(text list("s" "source")) "S")
      (member(text list("b" "bulk" "body" "sub" "substrate")) "B")
      (t nil)))
)

; The symbol terminal (of names) whose name is name in any letter case, or nil.
procedure(gmIdGeoSymbolTerm(names name)
  let((found term)
    foreach(term names
      when(!found && stringp(name) && lowerCase(term) == lowerCase(name)
        found = term))
    found)
)

; t when no string occurs twice in items.
procedure(gmIdGeoDistinct(items)
  let((seen item ok)
    ok = t
    foreach(item items
      when(member(item seen) ok = nil)
      seen = cons(item seen))
    ok)
)

; The role whose terminal (in termMap) is name in any letter case, or nil.
procedure(gmIdGeoRoleOf(termMap name)
  let((found role)
    foreach(role list("D" "G" "S" "B")
      when(!found && stringp(name) && lowerCase(termMap[role]) == lowerCase(name)
        found = role))
    found)
)

; A MOS cell's terminals for the bench, read from its symbol and its Spectre
; simInfo: a table with "D" "G" "S" "B" -> terminal name, 'order (the roles
; in the order the cell is netlisted: its termOrder, else D G S B) and 'how
; ("names" or "termOrder"); or a string, the reason the cell does not fit.
procedure(gmIdGeoReadTermMap(lib cell cdfData)
  let((master names name role termMap info orderNames order roles i term problem)
    unless(cdfData
      cdfData = when(ddGetObj(lib cell) cdfGetCellCDF(ddGetObj(lib cell))))
    master = when(ddGetObj(lib cell "symbol") dbOpenCellViewByType(lib cell "symbol" "" "r"))
    when(master
      names = sort(master~>terminals~>name 'alphalessp)
      dbClose(master))
    info = when(cdfData gmIdGeoSpectreInfo(cdfData))
    orderNames = when(info gmIdGeoNames(gmIdGeoDpl(info "termOrder")))
    roles = list("D" "G" "S" "B")
    termMap = makeTable('gmIdGeoTermMap nil)
    cond(
      (!master
        problem = sprintf(nil "%s/%s: its symbol cannot be opened" lib cell))
      (length(names) != 4
        problem = sprintf(nil "%s/%s has %d terminals (%s); the bench connects four: drain, gate, source and bulk"
          lib cell length(names) buildString(names " ")))
      (t
        foreach(name names
          role = gmIdGeoTermRole(name)
          when(role && !termMap[role] termMap[role] = name))
        if(termMap["D"] && termMap["G"] && termMap["S"] && termMap["B"] then
          termMap['how] = "names"
        else
          ; the names do not tell: drain, gate, source and bulk in termOrder
          termMap = makeTable('gmIdGeoTermMap nil)
          when(length(orderNames) == 4
            i = 0
            foreach(name orderNames
              term = gmIdGeoSymbolTerm(names name)
              when(term termMap[nth(i roles)] = term)
              i = i + 1))
          if(termMap["D"] && termMap["G"] && termMap["S"] && termMap["B"] &&
             gmIdGeoDistinct(list(termMap["D"] termMap["G"] termMap["S"] termMap["B"])) then
            termMap['how] = "termOrder"
          else
            problem = sprintf(nil "%s/%s: its terminals %s are not named drain, gate, source and bulk (D G S B ...), and its Spectre termOrder %L does not order them"
              lib cell buildString(names " ") orderNames)))
        unless(problem
          if(orderNames then
            foreach(name orderNames
              role = gmIdGeoRoleOf(termMap name)
              order = cons(if(role then role else "?") order))
            order = reverse(order)
            unless(length(order) == 4 && !member("?" order) && gmIdGeoDistinct(order)
              problem = sprintf(nil "%s/%s is netlisted with the terminals %L, but its symbol has %s"
                lib cell orderNames buildString(names " ")))
            termMap['order] = order
          else
            termMap['order] = roles))))
    if(problem then problem else termMap)
  )
)

; The terminal map of lib/cell (gmIdGeoReadTermMap), kept until the next
; Validate (gmIdGeoTermsForget), so that the bench builder does not reopen a
; symbol it holds open.
procedure(gmIdGeoTermMap(lib cell @optional cdfData)
  let((key termMap)
    unless(gmIdGeoState['termMaps]
      gmIdGeoState['termMaps] = makeTable('gmIdGeoTermMaps nil))
    key = sprintf(nil "%s/%s" lib cell)
    termMap = gmIdGeoState['termMaps][key]
    unless(termMap
      termMap = gmIdGeoReadTermMap(lib cell cdfData)
      gmIdGeoState['termMaps][key] = termMap)
    termMap
  )
)

procedure(gmIdGeoTermsForget()
  gmIdGeoState['termMaps] = makeTable('gmIdGeoTermMaps nil)
  t
)

; The terminal of lib/cell that has a bench role ("D" "G" "S" "B"): known
; for the MOS cells whose map is kept; the role itself for any other cell
; (analogLib sources and ground: PLUS, MINUS, gnd!).
procedure(gmIdGeoTermName(lib cell role)
  let((termMap name)
    termMap = when(member(role list("D" "G" "S" "B")) && gmIdGeoState['termMaps]
            gmIdGeoState['termMaps][sprintf(nil "%s/%s" lib cell)])
    name = when(termMap && !stringp(termMap) termMap[role])
    if(name then name else role)
  )
)

; The nodes of a MOS device's deck statement: the nets of roleNets
; (((role net) ...)) in the order the cell is netlisted.
procedure(gmIdGeoDeckNodes(lib cell roleNets)
  let((termMap role net nodes)
    termMap = gmIdGeoTermMap(lib cell)
    when(stringp(termMap) error("gmId geometry: %s.\n" termMap))
    foreach(role termMap['order]
      net = cadr(assoc(role roleNets))
      unless(net error("gmId geometry: no bench net for the %s terminal of %s/%s.\n" role lib cell))
      nodes = cons(net nodes))
    reverse(nodes)
  )
)

; ---------------------------------------------------------------------------
; Revision 0.6: the generic deck statement (model, W and L)
; ---------------------------------------------------------------------------

; The model (or subcircuit) a cell netlists: its CDF model parameter's
; default, else its Spectre simInfo componentName (not a Spectre primitive
; such as bsim4); a plain name, or nil.
procedure(gmIdGeoGenericModel(cdfData)
  let((value info)
    value = gmIdGeoModelDefault(cdfData)
    unless(value
      info = gmIdGeoSpectreInfo(cdfData)
      value = when(info gmIdGeoName(gmIdGeoDpl(info "componentName")))
      unless(stringp(value) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*$" value) &&
             !pcreMatchp("^(bsim|psp|hisim|ekv|b3soi|b4soi|mos[0-9]|mos$|mosfet$|subckt$|subcircuit$)"
                lowerCase(value))
        value = nil))
    value
  )
)

; The first of names whose lower case is a candidate (candidates in order).
procedure(gmIdGeoPickName(names candidates)
  let((found candidate name)
    foreach(candidate candidates
      foreach(name names
        when(!found && stringp(name) && lowerCase(name) == candidate
          found = name)))
    found
  )
)

; The prompt (lower case) of the CDF parameter an instance parameter is
; netlisted from, or "".
procedure(gmIdGeoPromptOf(cdfData mapping name)
  let((param)
    param = cdfFindParamByName(cdfData gmIdGeoMappedName(mapping name))
    unless(param param = cdfFindParamByName(cdfData name))
    if(param && stringp(param->prompt) then lowerCase(param->prompt) else "")
  )
)

; The instance parameters whose prompts match include and not exclude.
procedure(gmIdGeoPromptNames(cdfData mapping names include exclude)
  let((found name prompt)
    foreach(name names
      prompt = gmIdGeoPromptOf(cdfData mapping name)
      when(pcreMatchp(include prompt) && !pcreMatchp(exclude prompt)
        found = cons(name found)))
    reverse(found)
  )
)

; The names a cell netlists its width, length and finger count with (its
; Spectre simInfo instParameters): a table with 'width 'length 'fingers
; (nil when there is none), 'names (every instance parameter), 'mapping
; (propMapping) and 'how ("names", or "prompts" when the CDF prompts told).
; The usual names first: w, l (wr, lr: TSMC RF devices); nf, nr, ng, nfing,
; fingers. Else the one instance parameter whose CDF prompt says width
; (length, finger). nfin (FinFET fins) is not a finger count.
procedure(gmIdGeoGenericNames(cdfData)
  let((result info mapping names found)
    result = makeTable('gmIdGeoGenericNames nil)
    info = gmIdGeoSpectreInfo(cdfData)
    mapping = when(info gmIdGeoDpl(info "propMapping"))
    names = when(info gmIdGeoNames(gmIdGeoDpl(info "instParameters")))
    result['names] = names
    result['mapping] = mapping
    result['how] = "names"
    result['width] = gmIdGeoPickName(names list("w" "wr"))
    result['length] = gmIdGeoPickName(names list("l" "lr"))
    result['fingers] = gmIdGeoPickName(names list("nf" "nr" "ng" "nfing" "fingers"))
    unless(result['width]
      found = gmIdGeoPromptNames(cdfData mapping names "width"
                "length|ratio|threshold|space|spacing")
      when(length(found) == 1
        result['width] = car(found)
        result['how] = "prompts"))
    unless(result['length]
      found = gmIdGeoPromptNames(cdfData mapping names "length"
                "width|diffusion|drain|source|extension|space|spacing|distance|overlap|lod")
      when(length(found) == 1
        result['length] = car(found)
        result['how] = "prompts"))
    unless(result['fingers]
      found = gmIdGeoPromptNames(cdfData mapping names "finger"
                "width|length|space|spacing|multipl")
      when(length(found) == 1 result['fingers] = car(found)))
    result
  )
)

; "w, l and nf=1" for the generic statement of names.
procedure(gmIdGeoNamesText(names)
  if(names['fingers] then
    sprintf(nil "%s, %s and %s=1" names['width] names['length] names['fingers])
  else
    sprintf(nil "%s and %s" names['width] names['length]))
)

; The default of the CDF parameter an instance parameter is netlisted from,
; in SI units; nil when it is not a number the Toolbox evaluates.
procedure(gmIdGeoNetlistDefault(cdfData mapping name)
  let((source outcome)
    source = gmIdGeoMappedName(mapping name)
    unless(cdfFindParamByName(cdfData source) source = nil)
    outcome = when(source errset(gmIdGeoValueOf(cdfData source 0 source) nil))
    when(outcome && numberp(car(outcome)) car(outcome))
  )
)

; Why lib/cell cannot be characterized the generic way, or nil: it needs a
; Spectre simInfo, a model name, and a width and a length it netlists in
; meters (a default above 1 mm means another unit, such as microns).
procedure(gmIdGeoGenericProblem(lib cell cdfData)
  let((info model names param name value odd)
    info = gmIdGeoSpectreInfo(cdfData)
    model = gmIdGeoGenericModel(cdfData)
    names = when(info gmIdGeoGenericNames(cdfData))
    param = cdfFindParamByName(cdfData "model")
    cond(
      (!info
        sprintf(nil "%s/%s has no Spectre simInfo, so Spectre cannot simulate it (in ADE either)"
          lib cell))
      (!model
        sprintf(nil "%s/%s: the Toolbox cannot tell which model it netlists (its CDF model parameter is %L, its Spectre componentName %L)"
          lib cell when(param param->defValue) gmIdGeoDpl(info "componentName")))
      ((!names['width] || !names['length])
        sprintf(nil "%s/%s: none of its Spectre instance parameters %L is recognizably its %s"
          lib cell names['names]
          cond(
            ((!names['width] && !names['length]) "width and length")
            (!names['width] "width")
            (t "length"))))
      (t
        foreach(name list(names['width] names['length])
          value = gmIdGeoNetlistDefault(cdfData names['mapping] name)
          when(!odd && numberp(value) && value > 1.0e-3
            odd = sprintf(nil "%s/%s: its %s defaults to %g, so it is not given in meters (microns?); the Toolbox writes meters"
                    lib cell name value)))
        odd))
  )
)

; ---------------------------------------------------------------------------
; Revision 0.6: how each cell is sized, and the checks of a pair (Validate)
; ---------------------------------------------------------------------------

; "callbacks" (the tsmcN65 contract), "generic", or nil when the Toolbox
; cannot use lib/cell. deviceParams "generic" (Device parameters: Model, W and
; L only) makes every usable cell generic; anything else is automatic.
procedure(gmIdGeoCellMode(lib cell @optional deviceParams)
  let((cellObj cdfData termMap)
    cellObj = when(stringp(lib) && stringp(cell) && lib != "" && cell != ""
                ddGetObj(lib cell))
    cdfData = when(cellObj && ddGetObj(lib cell "symbol") cdfGetCellCDF(cellObj))
    termMap = when(cdfData gmIdGeoTermMap(lib cell cdfData))
    cond(
      ((!cdfData || !termMap || stringp(termMap)) nil)
      ((deviceParams != "generic" && gmIdGeoFamily(cdfData) == "tsmc" &&
        !gmIdGeoTsmcProblem(lib cell cdfData))
        "callbacks")
      (gmIdGeoGenericProblem(lib cell cdfData) nil)
      (t "generic"))
  )
)

procedure(gmIdGeoModeText(mode)
  cond(
    (mode == "callbacks" "PDK callbacks (every instance parameter, as ADE netlists it)")
    (mode == "generic" "model, W and L only")
    (t "none"))
)

; list(NMOS mode, PMOS mode), or nil when either cell cannot be used.
procedure(gmIdGeoPairModes(lib nCell pCell @optional deviceParams)
  let((nMode pMode)
    nMode = gmIdGeoCellMode(lib nCell deviceParams)
    pMode = when(nMode gmIdGeoCellMode(lib pCell deviceParams))
    when(pMode list(nMode pMode))
  )
)

; Why lib/cell cannot be characterized, or nil. Read-only: the cell's CDF,
; simInfo and symbol terminals.
procedure(gmIdGeoCellProblem(lib cell @optional deviceParams)
  let((cellObj cdfData termMap)
    cellObj = ddGetObj(lib cell)
    cdfData = when(cellObj && ddGetObj(lib cell "symbol") cdfGetCellCDF(cellObj))
    termMap = when(cdfData gmIdGeoTermMap(lib cell cdfData))
    cond(
      (!cellObj sprintf(nil "%s/%s does not exist" lib cell))
      (!cdfData sprintf(nil "%s/%s has no symbol or no CDF" lib cell))
      (stringp(termMap) termMap)
      (gmIdGeoCellMode(lib cell deviceParams) nil)
      (t gmIdGeoGenericProblem(lib cell cdfData)))
  )
)

; Why the Toolbox cannot characterize this device pair, as one sentence, or
; nil when it can. Read-only; used by Validate before anything is created.
; Any MOS cell of any PDK (gmIdGeoCellMode); a cell is refused for its
; name only when the name states the other channel type.
procedure(gmIdGeoUnsupported(lib nCell pCell @optional deviceParams)
  let((problem)
    gmIdGeoTermsForget()
    cond(
      ((!stringp(lib) || lib == "") "choose the device library first")
      (!ddGetObj(lib)
        sprintf(nil "the device library %L is not defined in this session" lib))
      ((!stringp(nCell) || nCell == "" || !ddGetObj(lib nCell))
        sprintf(nil "choose the NMOS cell: %L is not a cell of %s" nCell lib))
      ((!stringp(pCell) || pCell == "" || !ddGetObj(lib pCell))
        sprintf(nil "choose the PMOS cell: %L is not a cell of %s" pCell lib))
      (nCell == pCell
        sprintf(nil "the NMOS and PMOS cells are both %s; choose an n-channel and a p-channel cell"
          nCell))
      (gmIdGeoChannel(nCell) == "p"
        sprintf(nil "the NMOS cell %s is named as a p-channel device; choose an n-channel cell (nch..., nmos..., nfet...)"
          nCell))
      (gmIdGeoChannel(pCell) == "n"
        sprintf(nil "the PMOS cell %s is named as an n-channel device; choose a p-channel cell (pch..., pmos..., pfet...)"
          pCell))
      (t
        problem = gmIdGeoCellProblem(lib nCell deviceParams)
        unless(problem problem = gmIdGeoCellProblem(lib pCell deviceParams))
        when(problem
          strcat(problem sprintf(nil ". Type gmIdDeviceReport(\"%s\" \"%s\" \"%s\") in the CIW: its file shows what the Toolbox reads in these cells (attach it to an issue to ask for support)"
            lib nCell pCell)))))
  )
)

; What Validate prints about a usable pair: for each generic cell its model
; and deck parameters, and for each cell whose name does not state its
; channel type, that the first W/L checks it. A list of strings.
procedure(gmIdGeoDeviceNotes(lib nCell pCell @optional deviceParams)
  let((notes row cell cdfData)
    foreach(row list(list(nCell "NMOS") list(pCell "PMOS"))
      cell = car(row)
      when(gmIdGeoCellMode(lib cell deviceParams) == "generic"
        cdfData = cdfGetCellCDF(ddGetObj(lib cell))
        notes = cons(sprintf(nil "%s %s/%s: generic device parameters, model %s with %s. No PDK callbacks: diffusion areas/perimeters, stress (sa/sb) and well proximity (sca/scb/scc) keep the model's defaults"
                       cadr(row) lib cell gmIdGeoGenericModel(cdfData)
                       gmIdGeoNamesText(gmIdGeoGenericNames(cdfData)))
                 notes))
      unless(gmIdGeoChannel(cell)
        notes = cons(sprintf(nil "%s %s/%s: its name does not say n- or p-channel; the first simulated W/L checks it (signs of Id and Vgs)"
                       cadr(row) lib cell)
                 notes)))
    reverse(notes)
  )
)

; The PDK functions the tsmcN65 way calls for a cell (names).
procedure(gmIdGeoFamilyFunctions(cdfData)
  let((name)
    if(gmIdGeoFamily(cdfData) == "tsmc" then
      name = gmIdGeoCallbackName(cdfData)
      list("tsmcCdfFormInitCB" if(name then name else "the tsmcN65 callback"))
    else
      nil)
  )
)

; PDK functions the cells' sizing calls that are not loaded in this session
; yet (names; nil when all are). Only "callbacks" cells call any; they load
; with the PDK's SKILL, normally when a device's CDF is first used (an Edit
; Properties form, Create Instance).
procedure(gmIdGeoMissingCallbacks(lib cells @optional deviceParams)
  let((missing cell name)
    foreach(cell cells
      when(gmIdGeoCellMode(lib cell deviceParams) == "callbacks"
        foreach(name gmIdGeoFamilyFunctions(cdfGetCellCDF(ddGetObj(lib cell)))
          unless(getd(concat(name)) || member(name missing)
            missing = cons(name missing)))))
    reverse(missing)
  )
)

; ---------------------------------------------------------------------------
; gmIdDeviceReport: what the Toolbox sees in a PDK's MOS cells
; ---------------------------------------------------------------------------
; Read-only. For the device library and NMOS/PMOS cells chosen in the
; Characterization window (or given as arguments) it writes
; <toolbox>/device_report_<library>.txt: for each cell the
; symbol's terminals and pin boxes, how the Toolbox would size it and with
; which terminals and deck parameters, the complete cell CDF (every parameter
; with its type, default, prompt, units, flags and callback expression; the
; form initializer and done procedure) and the Spectre simInfo; then the
; session's default model files and the model discovery for corner tt, and
;  the corners of the library's model files. It changes nothing: no
; cellview, no CDF edit, no callback, no simulation.

procedure(gmIdGeoReportCell(lib cell role @optional deviceParams)
  let((cellObj master term pin fig figs cdfData param simInfo outcome mode
       termMap names)
    printf("\n== %s cell %s/%s\n" role lib cell)
    cellObj = ddGetObj(lib cell)
    unless(cellObj error("gmId report: %s/%s is not visible.\n" lib cell))
    if(ddGetObj(lib cell "symbol") then
      master = dbOpenCellViewByType(lib cell "symbol" "" "r")
      when(master
        unwindProtect(
          progn(
            printf("SYMBOL_BBOX %L\n" master~>bBox)
            foreach(term master~>terminals
              foreach(pin term~>pins
                figs = pin~>figs
                unless(figs
                  fig = pin~>fig
                  when(fig figs = list(fig)))
                foreach(fig figs
                  printf("TERMINAL %s direction=%L pin_bbox=%L\n"
                    term~>name term~>direction fig~>bBox)))))
          dbClose(master)))
    else
      printf("SYMBOL none\n"))
    cdfData = cdfGetCellCDF(cellObj)
    unless(cdfData error("gmId report: %s/%s has no CDF.\n" lib cell))
    printf("CDF formInitProc=%L doneProc=%L\n" cdfData->formInitProc cdfData->doneProc)
    ; How the Toolbox sizes this cell, and why not if it cannot
    mode = gmIdGeoCellMode(lib cell deviceParams)
    printf("DEVICE_PARAMETERS %s (%s) PROBLEM %L\n" if(mode then mode else "none")
      gmIdGeoModeText(mode) gmIdGeoCellProblem(lib cell deviceParams))
    printf("CHANNEL_FROM_NAME %L\n" gmIdGeoChannel(cell))
    termMap = gmIdGeoTermMap(lib cell cdfData)
    if(stringp(termMap) then
      printf("TERMINAL_ROLES %L\n" termMap)
    else
      printf("TERMINAL_ROLES D=%s G=%s S=%s B=%s (by %s) DECK_ORDER %L\n"
        termMap["D"] termMap["G"] termMap["S"] termMap["B"] termMap['how] termMap['order]))
    names = gmIdGeoGenericNames(cdfData)
    printf("GENERIC_STATEMENT model=%L width=%L length=%L fingers=%L (by %s) INSTANCE_PARAMETERS %L\n"
      gmIdGeoGenericModel(cdfData) names['width] names['length] names['fingers]
      names['how] names['names])
    foreach(param cdfData->parameters
      printf("PARAM %s type=%L default=%L prompt=%L units=%L parseAsNumber=%L parseAsCEL=%L storeDefault=%L callback=%L choices=%L display=%L editable=%L\n"
        param->name param->paramType param->defValue param->prompt param->units
        param->parseAsNumber param->parseAsCEL param->storeDefault param->callback
        param->choices param->display param->editable))
    simInfo = cdfData->simInfo
    printf("SIMINFO_SPECTRE %L\n" when(simInfo simInfo->spectre))
    ; The instance parameters ADE would netlist at the defaults
    outcome = errset(gmIdGeoNetlistParams(cdfData sprintf(nil "%s/%s" lib cell)) t)
    printf("DECK_PARAMETERS_AT_DEFAULTS %L\n" if(outcome then car(outcome) else "failed, see above"))
    t
  )
)

procedure(gmIdGeoReportModels(lib nCell pCell)
  let((cfg outcome)
    cfg = makeTable('gmIdReportConfig nil)
    cfg['deviceLibrary] = lib
    cfg['nmosCell] = nCell
    cfg['pmosCell] = pCell
    printf("\n== Model files: the session's Spectre defaults and the discovery for corner tt\n")
    ; The full lists (discovery 0.9 prints them compactly at Validate)
    outcome = errset(gmIdMdDiscover(cfg "tt" t) t)
    ; The corners the Characterization window's Corner list offers (read again),
    ; also when the discovery failed
    when(isCallable('gmIdModelCorners)
      printf("\n== Corners of the library's model files (the Characterization window's Corner list)\n")
      gmIdModelCorners(lib t))
    unless(outcome error("gmId report: the model discovery failed (see above).\n"))
    t
  )
)

procedure(gmIdDeviceReport(@optional lib nCell pCell)
  let((path port row libObj deviceParams modes)
    when(!lib && boundp('gmIdMainForm) && gmIdMainForm
      lib = gmIdMainForm->pdkLibrary->value
      nCell = gmIdMainForm->nmosCell->value
      pCell = gmIdMainForm->pmosCell->value)
    deviceParams = when(isCallable('gmIdMainDeviceParams) gmIdMainDeviceParams())
    libObj = when(stringp(lib) && lib != "" ddGetObj(lib))
    unless(libObj && stringp(nCell) && stringp(pCell)
      error("gmId report: choose the device library and its NMOS and PMOS cells in the Characterization window first, or type gmIdDeviceReport(\"library\" \"NMOS cell\" \"PMOS cell\").\n"))
    path = sprintf(nil "%s/device_report_%s.txt" gmIdToolboxFolder() lib)
    port = outfile(path)
    unless(port error("gmId report: cannot write %L.\n" path))
    unwindProtect(
      let((poport)
        poport = port
        printf("gm/Id Toolbox device report, %s, Toolbox %s\n" getCurrentTime()
          gmIdToolboxRevision())
        printf("VIRTUOSO %L\n" when(isCallable('getVersion) getVersion()))
        printf("LIBRARY %s readPath=%L NMOS=%s PMOS=%s\n" lib libObj~>readPath nCell pCell)
        printf("TOOLBOX_SUPPORT %L\n" gmIdGeoUnsupported(lib nCell pCell deviceParams))
        modes = gmIdGeoPairModes(lib nCell pCell deviceParams)
        printf("DEVICE_PARAMETERS %s NMOS=%s PMOS=%s\n"
          if(deviceParams == "generic" then "Model, W and L only" else "Automatic")
          if(modes then car(modes) else gmIdGeoCellMode(lib nCell deviceParams))
          if(modes then cadr(modes) else gmIdGeoCellMode(lib pCell deviceParams)))
        foreach(row list(list(nCell "NMOS") list(pCell "PMOS"))
          unless(errset(gmIdGeoReportCell(lib car(row) cadr(row) deviceParams) t)
            printf("CELL_REPORT_FAILED %s (see the error above or in the CIW)\n" car(row))))
        unless(errset(gmIdGeoReportModels(lib nCell pCell) t)
          printf("MODEL_REPORT_FAILED (see the error above or in the CIW)\n"))
        printf("\nEND OF REPORT\n"))
      close(port))
    printf("gmId: device report for %s (%s, %s) written to %s. Attach it to an issue on the Toolbox's GitHub page to ask for support with these cells.\n"
      lib nCell pCell path)
    path
  )
)

; cdfgData/cdfgForm are bound dynamically by gmIdGeoSetup (standard .il).
; Invoke the known PDK function with the observed parameter symbol.
; No arbitrary callback string is evaluated.
procedure(gmIdGeoEdit(cdfData callbackName name value)
  let((param expected result)
    param = gmIdGeoParam(cdfData name)
    expected = sprintf(nil "%s( '%s )" callbackName name)
    unless(param->callback == expected
      error("gmId geometry: %s callback differs from inspected expression: %L.\n"
        name param->callback))
    if(member(name list("calcDiff" "calcParam")) then
      unless(param->paramType == "boolean" && (value == t || null(value))
        error("gmId geometry: expected boolean field %s.\n" name))
    else
      unless(param->paramType == "string" && stringp(value)
        error("gmId geometry: expected string field %s.\n" name)))
    param->value = value
    printf("  EDIT %s=%L; invoking %s\n" name value callbackName)
    result = errset(funcall(concat(callbackName) concat(name)) t)
    ; A normal nil callback return is allowed; an errset error is not.
    unless(result
      error("gmId geometry: PDK callback failed while editing %s.\n" name))
    t
  )
)

; Raw DB boolean properties can expose "TRUE"/"FALSE"; native CDF uses t/nil.
; Accept these exact representations only; a string "FALSE" is not SKILL false
; when used directly as an if condition, so do not normalize by truthiness.
procedure(gmIdGeoBoolean(value context)
  cond(
    ((value == t || equal(value "TRUE")) t)
    ((null(value) || equal(value "FALSE")) nil)
    (t error("gmId geometry: %s has unsupported boolean representation %L.\n"
      context value)))
)

procedure(gmIdGeoValuesMatch(actual expected valueType context)
  if(valueType == "boolean" then
    equal(gmIdGeoBoolean(actual context) gmIdGeoBoolean(expected context))
  else
    equal(actual expected))
)

; Effective CDF can express a literal differently from a stored property or
; callback result (for example 280n, 0.28u, or 2.8e-7). Treat those as equal
; only for numeric CDF fields and only if BOTH values are literal numbers.
; Expressions such as iPar("simM") and nonnumeric strings stay exact checks.
procedure(gmIdGeoCdfParamMatches(actualParam expectedParam context)
  let((actual expected matches)
    if(actualParam->paramType != expectedParam->paramType then
      nil
    else
      actual = actualParam->value
      expected = expectedParam->value
      if(expectedParam->paramType == "string" &&
         actualParam->parseAsNumber && expectedParam->parseAsNumber &&
         gmIdGeoLiteralP(actual) && gmIdGeoLiteralP(expected) then
        matches = gmIdGeoCloseNumber(gmIdGeoNumber(actual context)
                                    gmIdGeoNumber(expected context))
        when(matches && !equal(actual expected)
          printf("  NUMERIC_CDF_MATCH %s expected=%L actual=%L OK\n"
            context expected actual))
        matches
      else
        gmIdGeoValuesMatch(actual expected expectedParam->paramType context)))
  )
)

; Store a mirror's values on the instance: the mandatory ones and any that
; differ (0.5: the mandatory list is the caller's; the tsmcN65 one by default).
procedure(gmIdGeoPersist(inst source mirror @optional mandatory)
  let((param nativeParam propertyType name value prop count
       actualValue actualType context)
    count = 0
    unless(mandatory
      mandatory = list("w" "wf" "l" "nf" "fingers" "simM" "calcDiff"
                       "calcParam" "sd" "ad" "as" "pd" "ps" "nrd" "nrs"
                       "sa" "sb" "sca" "scb" "scc"))
    foreach(param mirror->parameters
      name = param->name
      nativeParam = cdfFindParamByName(source name)
      unless(nativeParam
        error("gmId geometry: callback introduced unsupported parameter %s.\n" name))
      value = param->value
      when(member(name mandatory) || !equal(value nativeParam->value)
        propertyType = case(param->paramType
          (("string" "cyclic" "radio") "string")
          ("boolean" "boolean")
          ("float" "float")
          ("int" "int")
          (t nil))
        unless(propertyType
          error("gmId geometry: unsupported CDF type %L on %s.\n"
            param->paramType name))
        when(propertyType == "string" && !stringp(value)
          error("gmId geometry: expected a string value for %s, found %L.\n" name value))
        when(propertyType == "boolean" && !(value == t || null(value))
          error("gmId geometry: expected a boolean value for %s.\n" name))
        when(propertyType == "float" && !numberp(value)
          error("gmId geometry: expected a numerical value for %s.\n" name))
        when(propertyType == "int" && !fixp(value)
          error("gmId geometry: expected an integer value for %s.\n" name))
        dbReplaceProp(inst name propertyType value)
        ; Check the property currently attached to the instance rather than
        ; depending on the writer's return value as a readback handle.
        prop = dbFindProp(inst name)
        actualValue = nil
        actualType = nil
        when(prop
          actualValue = prop~>value
          actualType = prop~>valueType)
        context = sprintf(nil "%s.%s" inst~>name name)
        unless(prop && actualType == propertyType &&
               gmIdGeoValuesMatch(actualValue value propertyType context)
          error("gmId geometry: failed to persist %s: expected type=%L value=%L; found property=%L type=%L value=%L.\n"
            context propertyType value if(prop then t else nil) actualType actualValue))
        when(propertyType == "boolean"
          printf("  BOOLEAN_STORE %s requested=%L stored=%L type=%L OK\n"
            context value actualValue actualType))
        count = count + 1))
    printf("  PERSISTED %s INSTANCE_PROPERTIES=%d\n" inst~>name count)
    t
  )
)

; The tsmcN65 MOS sizing (0.4; The model is the cell's CDF default).
procedure(gmIdGeoTsmcSetup(inst cfg)
  let((source cdfgData cdfgForm callbackName pair widthValue lengthValue result
       name value oldWidth oldDiff changedDiff fresh expectedParam actualParam
       expectedModel)
    source = cdfGetInstCDF(inst)
    unless(source error("gmId geometry: missing device CDF.\n"))
    unless(source->formInitProc == "tsmcCdfFormInitCB" && null(source->doneProc)
      error("gmId geometry: CDF init/done contract differs from the inspected PDK.\n"))
    pair = car(cfg['geometryPairs])
    widthValue = car(pair)
    lengthValue = cadr(pair)
    unless(numberp(widthValue) && widthValue > 0.0 &&
           numberp(lengthValue) && lengthValue > 0.0
      error("gmId geometry: invalid validated first pair.\n"))
    ; The cell's own callback function (one per cell)
    callbackName = gmIdGeoCallbackName(source)
    unless(callbackName && getd(concat(callbackName))
      error("gmId geometry: expected installed PDK callback is not loaded for %s.\n"
        inst~>name))
    expectedModel = gmIdGeoModelDefault(cdfGetCellCDF(ddGetObj(inst~>libName inst~>cellName)))
    printf("\n  GEOMETRY_DEVICE_BEGIN=%s REQUEST_W_L=%L\n" inst~>name pair)
    cdfgData = gmIdGeoMirror(inst)
    cdfgForm = cdfgData
    oldWidth = gmIdGeoNumber(gmIdGeoParam(cdfgData "w")->value "initial w")
    oldDiff = makeTable('gmIdGeoOldDiff nil)
    foreach(name list("ad" "as" "pd" "ps" "nrd" "nrs")
      oldDiff[name] = gmIdGeoNumber(gmIdGeoParam(cdfgData name)->value name))
    printf("  FORM_INIT=tsmcCdfFormInitCB\n")
    result = errset(funcall('tsmcCdfFormInitCB cdfgData) t)
    unless(result error("gmId geometry: PDK form initialization failed.\n"))
    ; Emulate successive property edits; width is last so diffusion values
    ; reflect the requested final dimensions rather than the 400n defaults.
    gmIdGeoEdit(cdfgData callbackName "calcDiff" t)
    gmIdGeoEdit(cdfgData callbackName "calcParam" t)
    gmIdGeoEdit(cdfgData callbackName "fingers" "1")
    gmIdGeoEdit(cdfgData callbackName "simM" "1")
    gmIdGeoEdit(cdfgData callbackName "l" sprintf(nil "%.12g" lengthValue))
    gmIdGeoEdit(cdfgData callbackName "w" sprintf(nil "%.12g" widthValue))
    gmIdGeoExpect(cdfgData "w" widthValue)
    gmIdGeoExpect(cdfgData "wf" widthValue)
    gmIdGeoExpect(cdfgData "l" lengthValue)
    foreach(name list("fingers" "nf" "simM" "totalM")
      gmIdGeoExpect(cdfgData name 1.0))
    unless(gmIdGeoParam(cdfgData "calcDiff")->value == t &&
           gmIdGeoParam(cdfgData "calcParam")->value == t
      error("gmId geometry: PDK disabled automatic derived-parameter calculation.\n"))
    unless(expectedModel && gmIdGeoParam(cdfgData "model")->value == expectedModel
      error("gmId geometry: model name changed unexpectedly.\n"))
    changedDiff = 0
    foreach(name list("ad" "as" "pd" "ps" "nrd" "nrs")
      value = gmIdGeoNumber(gmIdGeoParam(cdfgData name)->value name)
      unless(value > 0.0
        error("gmId geometry: derived %s is not positive: %L.\n" name value))
      unless(gmIdGeoCloseNumber(value oldDiff[name])
        changedDiff = changedDiff + 1))
    unless(gmIdGeoCloseNumber(widthValue oldWidth) || changedDiff > 0
      error("gmId geometry: changed width but all diffusion values stayed at defaults.\n"))
    foreach(name list("sd" "sa" "sb" "sca" "scb" "scc")
      unless(gmIdGeoNumber(gmIdGeoParam(cdfgData name)->value name) >= 0.0
        error("gmId geometry: negative derived value for %s.\n" name)))
    ; Validate mirror first. Then apply checked values only to this NEW view.
    printf("  GEOMETRY_PRECHECK_PASS=%s CHANGED_DIFFUSION_FIELDS=%d\n"
      inst~>name changedDiff)
    gmIdGeoPersist(inst source cdfgData)
    fresh = cdfGetInstCDF(inst)
    gmIdGeoExpect(fresh "w" widthValue)
    gmIdGeoExpect(fresh "wf" widthValue)
    gmIdGeoExpect(fresh "l" lengthValue)
    foreach(name list("fingers" "nf" "simM" "totalM")
      gmIdGeoExpect(fresh name 1.0))
    foreach(expectedParam cdfgData->parameters
      actualParam = cdfFindParamByName(fresh expectedParam->name)
      unless(actualParam
        error("gmId geometry: persisted CDF is missing %s.%s.\n"
          inst~>name expectedParam->name))
      unless(gmIdGeoCdfParamMatches(actualParam expectedParam
               sprintf(nil "%s.%s" inst~>name expectedParam->name))
        error("gmId geometry: persisted CDF differs for %s.%s: expected type=%L value=%L; actual type=%L value=%L.\n"
          inst~>name expectedParam->name expectedParam->paramType expectedParam->value
          actualParam->paramType actualParam->value)))
    printf("  GEOMETRY %s w=%L wf=%L l=%L fingers=%L nf=%L simM=%L\n"
      inst~>name gmIdGeoParam(cdfgData "w")->value
      gmIdGeoParam(cdfgData "wf")->value gmIdGeoParam(cdfgData "l")->value
      gmIdGeoParam(cdfgData "fingers")->value gmIdGeoParam(cdfgData "nf")->value
      gmIdGeoParam(cdfgData "simM")->value)
    foreach(name list("ad" "as" "pd" "ps" "nrd" "nrs")
      printf("  DERIVED %s.%s=%L\n" inst~>name name gmIdGeoParam(cdfgData name)->value))
    printf("  GEOMETRY_DEVICE_PASS=%s CHANGED_DIFFUSION_FIELDS=%d\n\n"
      inst~>name changedDiff)
    t
  )
)

; ---------------------------------------------------------------------------
; Revision 0.6: the generic way (any PDK): no callbacks
; ---------------------------------------------------------------------------
; The deck statement depends on W, L and the cell's CDF alone. The bench
; instance gets the same size as plain instance properties, so that the
; schematic shows it; a property is written only over a numeric literal
; (never over an expression such as gpdk180's simM = iPar("m")*iPar("fingers")),
; and one that cannot be written is left as it is, with a note.

; (CDF parameter, number, "length" or "count"): what the generic way sets
; on a bench instance, for the parameters its cell has.
procedure(gmIdGeoGenericProps(widthValue lengthValue)
  list(
    list("w" widthValue "length") list("W" widthValue "length")
    list("fw" widthValue "length") list("wf" widthValue "length")
    list("wr" widthValue "length")
    list("l" lengthValue "length") list("L" lengthValue "length")
    list("lr" lengthValue "length")
    list("fingers" 1 "count") list("nf" 1 "count") list("nr" 1 "count")
    list("ng" 1 "count") list("m" 1 "count") list("simM" 1 "count")
    list("totalM" 1 "count"))
)

; Store one instance property the CDF's way (a string parameter gets text
; such as 5u or 1, a float or int parameter a number), only over a numeric
; literal. t when stored and read back.
procedure(gmIdGeoGenericStore(inst cdfData name number kind)
  let((param current ptype value prop)
    param = cdfFindParamByName(cdfData name)
    current = when(param param->value)
    ptype = when(param param->paramType)
    value = cond(
      ((ptype == "string" && gmIdGeoLiteralP(current))
        if(kind == "length" then gmIdGeoSiText(number) else sprintf(nil "%d" number)))
      ((ptype == "float" && numberp(current)) 1.0 * number)
      ((ptype == "int" && fixp(current) && kind == "count") number)
      (t nil))
    when(value
      dbReplaceProp(inst name ptype value)
      prop = dbFindProp(inst name)
      when(prop && equal(prop~>value value) t))
  )
)

; "w=5e-06 l=2.8e-07 nf=1"
procedure(gmIdGeoParamsText(params)
  let((row parts)
    foreach(row params
      parts = cons(sprintf(nil "%s=%.12g" car(row) cadr(row)) parts))
    buildString(reverse(parts) " ")
  )
)

; The generic deck statement: list(model parameters), the parameters
; ((width W) (length L)) and (fingers 1) when the cell netlists a finger
; count, under the cell's own instance-parameter names.
procedure(gmIdGeoGenericCellStatement(lib cell widthValue lengthValue)
  let((cellObj cellData model names params)
    cellObj = ddGetObj(lib cell)
    cellData = when(cellObj cdfGetCellCDF(cellObj))
    unless(cellData error("gmId geometry: %s/%s has no CDF.\n" lib cell))
    model = gmIdGeoGenericModel(cellData)
    unless(model
      error("gmId geometry: the model of %s/%s is not known.\n" lib cell))
    names = gmIdGeoGenericNames(cellData)
    unless(names['width] && names['length]
      error("gmId geometry: %s/%s netlists no recognizable width and length.\n" lib cell))
    params = list(list(names['width] 1.0 * widthValue) list(names['length] 1.0 * lengthValue))
    when(names['fingers]
      params = append(params list(list(names['fingers] 1.0))))
    list(model params)
  )
)

; The same for a bench instance.
procedure(gmIdGeoGenericStatement(inst widthValue lengthValue)
  gmIdGeoGenericCellStatement(inst~>libName inst~>cellName widthValue lengthValue)
)

; Size a bench instance the generic way (see the header of this section).
procedure(gmIdGeoGenericSetup(inst cfg)
  let((cdfData pair widthValue lengthValue statement row outcome stored skipped rows names
       name)
    cdfData = cdfGetInstCDF(inst)
    unless(cdfData error("gmId geometry: no instance CDF on %s.\n" inst~>name))
    pair = car(cfg['geometryPairs])
    widthValue = car(pair)
    lengthValue = cadr(pair)
    unless(numberp(widthValue) && widthValue > 0.0 &&
           numberp(lengthValue) && lengthValue > 0.0
      error("gmId geometry: invalid validated first pair.\n"))
    printf("\n  GEOMETRY_DEVICE_BEGIN=%s REQUEST_W_L=%L DEVICE_PARAMETERS=GENERIC (model, W and L; no PDK callbacks)\n"
      inst~>name pair)
    statement = gmIdGeoGenericStatement(inst widthValue lengthValue)
    ; the usual names, and the CDF parameters the deck's names come from
    ; (W, L, NF; wr, lr, nr ...)
    rows = gmIdGeoGenericProps(widthValue lengthValue)
    names = gmIdGeoGenericNames(cdfGetCellCDF(ddGetObj(inst~>libName inst~>cellName)))
    foreach(row list(list('width widthValue "length") list('length lengthValue "length")
                     list('fingers 1 "count"))
      name = when(names[car(row)] gmIdGeoMappedName(names['mapping] names[car(row)]))
      when(name && !assoc(name rows)
        rows = append(rows list(list(name cadr(row) caddr(row))))))
    foreach(row rows
      when(cdfFindParamByName(cdfData car(row))
        outcome = errset(gmIdGeoGenericStore(inst cdfData car(row) cadr(row) caddr(row)) nil)
        if(outcome && car(outcome) then
          stored = cons(car(row) stored)
        else
          skipped = cons(car(row) skipped))))
    printf("  INSTANCE_PROPERTIES %s: %s%s\n" inst~>name
      if(stored then buildString(reverse(stored) " ") else "none")
      if(skipped then
        sprintf(nil "; left as they were (expressions or other types): %s" buildString(reverse(skipped) " "))
      else ""))
    printf("  DECK %s %s %s\n" inst~>name car(statement) gmIdGeoParamsText(cadr(statement)))
    printf("  NOTE: no other instance parameter is written for %s: diffusion areas/perimeters, stress (sa/sb), well proximity (sca/scb/scc) and the like take the model's defaults.\n"
      inst~>name)
    printf("  GEOMETRY_DEVICE_PASS=%s DEVICE_PARAMETERS=GENERIC\n\n" inst~>name)
    t
  )
)

; ---------------------------------------------------------------------------
; Both ways: the device setup of the bench builder, and the deck statement
; ---------------------------------------------------------------------------

; The device setup gmIdBcRun calls for M0 and M1, by the cell's mode.
procedure(gmIdGeoSetup(inst cfg)
  let((mode)
    mode = gmIdGeoCellMode(inst~>libName inst~>cellName cfg['deviceParams])
    cond(
      (mode == "callbacks" gmIdGeoTsmcSetup(inst cfg))
      (mode == "generic" gmIdGeoGenericSetup(inst cfg))
      (t error("gmId geometry: %s/%s cannot be sized: %s.\n" inst~>libName inst~>cellName
           gmIdGeoCellProblem(inst~>libName inst~>cellName cfg['deviceParams]))))
  )
)

; The deck statement of a sized MOS instance read back from the saved bench
; (gmIdNlExpected): list(model parameters). tsmcN65 way: after its checks,
; the 16 parameters as the callbacks left them; generic way: model, W, L.
procedure(gmIdGeoStatement(inst cdfData widthValue lengthValue @optional deviceParams)
  let((mode model modelParam params row name)
    mode = gmIdGeoCellMode(inst~>libName inst~>cellName deviceParams)
    cond(
      (mode == "callbacks"
        model = gmIdGeoModelDefault(cdfGetCellCDF(ddGetObj(inst~>libName inst~>cellName)))
        modelParam = cdfFindParamByName(cdfData "model")
        unless(model && modelParam && modelParam->value == model
          error("gmId netlist: unexpected CDF model on %s: %L (the cell's is %L).\n"
            inst~>name when(modelParam modelParam->value) model))
        gmIdGeoExpect(cdfData "w" widthValue)
        gmIdGeoExpect(cdfData "wf" widthValue)
        gmIdGeoExpect(cdfData "l" lengthValue)
        foreach(name list("nf" "fingers" "simM" "totalM")
          gmIdGeoExpect(cdfData name 1.0))
        foreach(row gmIdGeoTsmcNetlistMap()
          params = cons(list(car(row)
                     gmIdGeoNumber(gmIdGeoCdfValue(cdfData cadr(row)) cadr(row)))
                     params))
        list(model reverse(params)))
      (mode == "generic"
        gmIdGeoGenericStatement(inst widthValue lengthValue))
      (t
        error("gmId netlist: %s/%s cannot be used: %s.\n" inst~>libName inst~>cellName
          gmIdGeoCellProblem(inst~>libName inst~>cellName deviceParams))))
  )
)

; ===========================================================================
; 3. Bench cells per W/L
; ===========================================================================

unless(boundp('gmIdGpState)
  gmIdGpState = makeTable('gmIdGpState nil))
unless(gmIdGpState['byLCV]
  gmIdGpState['byLCV] = makeTable('gmIdGeometryBuilds nil))

procedure(gmIdGpBaseConfig()
  let((cfg)
    unless(boundp('gmIdUiState) && gmIdUiState['config]
      error("gmId geometry pairs: Validate the configuration form first.\n"))
    cfg = gmIdUiState['config]
    unless(listp(cfg['geometryPairs]) && cfg['geometryPairs]
      error("gmId geometry pairs: validated geometry list is missing.\n"))
    cfg
  )
)

procedure(gmIdGpConfig(pairIndex cellName @optional frozenConfig)
  let((base cfg key pair widthValue lengthValue libName)
    base = if(frozenConfig then frozenConfig else gmIdGpBaseConfig())
    unless(base && listp(base['geometryPairs]) && base['geometryPairs]
      error("gmId geometry pairs: configuration snapshot has no geometry list.\n"))
    unless(fixp(pairIndex) && pairIndex >= 1 && pairIndex <= length(base['geometryPairs])
      error("gmId geometry pairs: index must be an integer in 1..%d; found %L.\n"
        length(base['geometryPairs]) pairIndex))
    unless(gmIdBcFamilyP(base) && base['biasMode] == 'diodeConnected
      error("gmId geometry pairs: this callback adapter requires a diode-connected MOS pair it supports.\n"))
    when(gmIdGeoMissingCallbacks(base['deviceLibrary] list(base['nmosCell] base['pmosCell])
           base['deviceParams])
      error("gmId geometry pairs: installed PDK initializer/callback functions are not loaded.\n"))
    pair = nth(pairIndex - 1 base['geometryPairs])
    unless(listp(pair) && length(pair) == 2
      error("gmId geometry pairs: malformed W/L entry at index %d.\n" pairIndex))
    widthValue = car(pair)
    lengthValue = cadr(pair)
    unless(numberp(widthValue) && widthValue == widthValue &&
           widthValue > 0.0 && widthValue < 1.0e100 &&
           numberp(lengthValue) && lengthValue == lengthValue &&
           lengthValue > 0.0 && lengthValue < 1.0e100
      error("gmId geometry pairs: W/L must be finite positive SI numbers.\n"))
    unless(stringp(cellName) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*$" cellName)
      error("gmId geometry pairs: supply a NEW alphanumeric cell name.\n"))
    libName = car(base['targetLCV])
    unless(ddGetObj(libName)
      error("gmId geometry pairs: bench library %L is not visible.\n" libName))
    when(ddGetObj(libName cellName)
      error("gmId geometry pairs: destination %s/%s exists; choose a NEW cell name.\n"
        libName cellName))
    ; Copy the table and nested value lists. Do not assign the selected pair
    ; into the source config or edit its geometryPairs list in place.
    cfg = makeTable('gmIdSelectedGeometryConfig nil)
    foreach(key getq(base ?)
      cfg[key] = gmIdGeoCopyValue(base[key]))
    cfg['geometryPairs] = list(list(widthValue lengthValue))
    cfg['targetLCV] = list(libName cellName "schematic")
    cfg['maestroLCV] = list(libName cellName caddr(base['maestroLCV]))
    cfg['configuredPairCount] = length(base['geometryPairs])
    cfg
  )
)

procedure(gmIdGpRun(pairIndex cellName record @optional frozenConfig)
  let((cfg lcv expected key)
    cfg = gmIdGpConfig(pairIndex cellName frozenConfig)
    record['configurationSource] = if(frozenConfig then "CALLER_SNAPSHOT" else "VALIDATED_FORM")
    record['pairIndex] = pairIndex
    record['configuredPairCount] = cfg['configuredPairCount]
    record['config] = cfg
    record['geometry] = gmIdGeoCopyValue(car(cfg['geometryPairs]))
    record['schematicLCV] = gmIdGeoCopyValue(cfg['targetLCV])
    printf("\n========== GMID SELECTED GEOMETRY BUILD BEGIN ==========\n")
    printf("  GEOMETRY_FACTORY_REVISION=0.2 CONFIGURED_PAIR_INDEX=%d INDEX_BASE=1\n"
      pairIndex)
    printf("  CONFIGURATION_SOURCE=%s\n" record['configurationSource])
    printf("  SELECTED_W_L=%L TARGET_LCV=%L\n" record['geometry] record['schematicLCV])
    printf("  STAGE=ONE_SELECTED_PAIR; ONE_FINGER=t MULTIPLIER_ONE=t\n")
    printf("  SIMULATION_RUN_REQUESTED=nil NETLIST_GENERATION_REQUESTED=nil\n")
    record['status] = "BUILDING_SELECTED_PAIR"
    ; The established adapter reads the first pair of THIS private snapshot.
    ; The inner builder's FIRST_PAIR wording refers to this one-entry list.
    lcv = gmIdBcRun(cfg cellName 'gmIdGeoSetup)
    unless(lcv && equal(lcv cfg['targetLCV])
      error("gmId geometry pairs: builder did not return the selected target LCV.\n"))
    record['saved] = t
    record['status] = "CHECKING_SAVED_SCHEMATIC"
    expected = gmIdNlExpected(cfg cellName)
    unless(expected && length(getq(expected ?)) == 7
      error("gmId geometry pairs: saved readback did not produce seven checked instance records.\n"))
    record['expectedStatements] = expected
    record['savedReadbackVerified] = t
    record['status] = "SELECTED_GEOMETRY_PASS"
    key = sprintf(nil "%s/%s/%s" car(lcv) cadr(lcv) caddr(lcv))
    gmIdGpState['byLCV][key] = record
    gmIdGpState['lastBuild] = record
    printf("  RESULT=SELECTED_GEOMETRY_PASS PAIR_INDEX=%d W_L=%L SAVED_READBACK_VERIFIED=t\n"
      pairIndex record['geometry])
    printf("  CACHE=gmIdGpState['lastBuild]; NEXT=selected-pair circuit netlist and small sweep.\n")
    printf("========== GMID SELECTED GEOMETRY BUILD END ==========\n\n")
    lcv
  )
)

procedure(gmIdBuildGeometryPair(pairIndex cellName @optional frozenConfig)
  let((record outcome)
    if(gmIdGpState['busy] then
      printf("gmId geometry pairs: a build is already in progress.\n")
      nil
    else
      gmIdGpState['busy] = t
      record = makeTable('gmIdSelectedGeometryBuild nil)
      record['revision] = "0.2"
      record['status] = "PREFLIGHT"
      record['pairIndex] = pairIndex
      gmIdGpState['lastAttempt] = record
      outcome = errset(gmIdGpRun(pairIndex cellName record frozenConfig) t)
      gmIdGpState['busy] = nil
      if(outcome then
        car(outcome)
      else
        record['failedAt] = record['status]
        record['status] = "SELECTED_GEOMETRY_FAILED"
        printf("gmId geometry pairs: FAILED_AT=%L SAVED=%L. See CIW error above; any created destination is retained.\n"
          record['failedAt] record['saved])
        nil))
  )
)

; ===========================================================================
; 4. Netlist reading
; ===========================================================================

procedure(gmIdNlParameter(cdfData name)
  let((param)
    param = cdfFindParamByName(cdfData name)
    unless(param
      error("gmId netlist: missing CDF parameter %s.\n" name))
    gmIdGeoNumber(param->value name)
  )
)

; Collect only values and LCV strings. No DB/CDF handles escape this scope.
procedure(gmIdNlExpected(cfg cellName)
  let((cv instances inst specs spec expected record pair name cdfData
       params nodes row rows widthValue lengthValue lcv bias statement roleNets termMap)
    unless(stringp(cellName) && pcreMatchp("^[A-Za-z_][A-Za-z0-9_]*$" cellName)
      error("gmId netlist: invalid schematic cell name.\n"))
    lcv = list(car(cfg['targetLCV]) cellName "schematic")
    unless(ddGetObj(car(lcv) cadr(lcv) caddr(lcv))
      error("gmId netlist: saved schematic %L is not visible.\n" lcv))
    pair = car(cfg['geometryPairs])
    widthValue = car(pair)
    lengthValue = cadr(pair)
    ; The configured MOS cells, of any PDK; their model and
    ; instance parameters come from gmIdGeoStatement
    unless(gmIdBcFamilyP(cfg)
      error("gmId netlist: expected a MOS pair the geometry adapter supports.\n"))
    specs = list(
      list("M0" cfg['deviceLibrary] cfg['nmosCell] cfg['nmosCell]
        list(list("D" "drain_gate_nmos") list("G" "drain_gate_nmos")
             list("S" "gnd!") list("B" "vbs_nmos_net")))
      list("M1" cfg['deviceLibrary] cfg['pmosCell] cfg['pmosCell]
        list(list("D" "drain_gate_pmos") list("G" "drain_gate_pmos")
             list("S" "vdd") list("B" "vbs_pmos_net")))
      list("V1" "analogLib" "vdc" "vsource"
        list(list("PLUS" "vdd") list("MINUS" "gnd!")))
      list("V0" "analogLib" "vdc" "vsource"
        list(list("PLUS" "vbs_nmos_net") list("MINUS" "gnd!")))
      list("V2" "analogLib" "vdc" "vsource"
        list(list("PLUS" "vbs_pmos_net") list("MINUS" "vdd")))
      list("I0" "analogLib" "idc" "isource"
        list(list("PLUS" "vdd") list("MINUS" "drain_gate_nmos")))
      list("I1" "analogLib" "idc" "isource"
        list(list("PLUS" "drain_gate_pmos") list("MINUS" "gnd!"))))
    unwindProtect(
      progn(
        cv = dbOpenCellViewByType(car(lcv) cadr(lcv) caddr(lcv) "" "r")
        unless(cv error("gmId netlist: cannot open schematic read-only.\n"))
        instances = makeTable('gmIdNlInstances nil)
        foreach(inst cv~>instances instances[inst~>name] = inst)
        expected = makeTable('gmIdNlExpectedStatements nil)
        foreach(spec specs
          name = car(spec)
          inst = instances[name]
          unless(inst && inst~>libName == cadr(spec) && inst~>cellName == caddr(spec)
            error("gmId netlist: unexpected/missing master on %s.\n" name))
          record = makeTable('gmIdNlStatement nil)
          record['model] = nth(3 spec)
          nodes = nil
          foreach(row nth(4 spec)
            rows = cons(list(name car(row) cadr(row)) rows)
            nodes = cons(if(cadr(row) == "gnd!" then "0" else cadr(row)) nodes))
          record['nodes] = reverse(nodes)
          ; A MOS device's nodes in its cell's netlist order
          when(member(name list("M0" "M1"))
            roleNets = nil
            foreach(row nth(4 spec)
              roleNets = cons(list(car(row) if(cadr(row) == "gnd!" then "0" else cadr(row)))
                           roleNets))
            record['nodes] = gmIdGeoDeckNodes(cadr(spec) caddr(spec) reverse(roleNets))
            termMap = gmIdGeoTermMap(cadr(spec) caddr(spec))
            record['roles] = termMap['order])
          cdfData = cdfGetInstCDF(inst)
          unless(cdfData error("gmId netlist: missing instance CDF on %s.\n" name))
          params = nil
          if(member(name list("M0" "M1")) then
            ; Its model and instance parameters by the cell's mode
            ; (tsmcN65 PDK callbacks: the 16 verified on nch_25, model the
            ; cell's CDF default; generic: model, W and L)
            statement = gmIdGeoStatement(inst cdfData widthValue lengthValue
              cfg['deviceParams])
            record['model] = car(statement)
            params = reverse(cadr(statement))
          else
            bias = if(inst~>cellName == "vdc" then "vdc" else "idc")
            params = list(list("dc" gmIdNlParameter(cdfData bias)))
            gmIdGeoExpect(cdfData bias case(name
              ("V1" cfg['vdd]) ("V0" cfg['vbsN]) ("V2" cfg['vbsP])
              (("I0" "I1") cfg['sweepStart]))))
          record['parameters] = reverse(params)
          expected[name] = record)
        inst = instances["GND1"]
        unless(inst && inst~>libName == "analogLib" && inst~>cellName == "gnd"
          error("gmId netlist: missing analogLib ground instance GND1.\n"))
        rows = cons(list("GND1" "gnd!" "gnd!") rows)
        gmIdBcAssertConnections(cv instances reverse(rows))
        unless(null(cv~>markers)
          error("gmId netlist: schematic has check markers.\n"))
        printf("  SAVED_SCHEMATIC_PRECHECK_PASS=%L W_L=%L\n" lcv pair)
        expected
      )
      when(cv dbClose(cv))
    )
  )
)

; Called for every logical statement. DUT names inside subckts are ignored.
procedure(gmIdNlRecord(statement expected found depth)
  let((tokens name)
    tokens = parseString(statement " ()=\t\r\n")
    when(tokens
      name = car(tokens)
      cond(
        ((name == "subckt") depth = depth + 1)
        ((name == "ends")
          depth = depth - 1
          when(depth < 0 error("gmId netlist: unmatched ends statement.\n")))
        ((depth == 0 && expected[name])
          when(found[name]
            error("gmId netlist: duplicate top-level statement %s.\n" name))
          found[name] = list(tokens statement))))
    depth
  )
)

; Preserve logical statements; normalize whitespace, never evaluate netlist text.
procedure(gmIdNlRead(path expected)
  let((port line tokens word words comment flat pending continued found depth)
    found = makeTable('gmIdNlFoundStatements nil)
    depth = 0
    unwindProtect(
      progn(
        port = infile(path)
        unless(port error("gmId netlist: cannot read %L.\n" path))
        while(gets(line port)
          tokens = parseString(line " \t\r\n")
          words = nil
          comment = nil
          foreach(word tokens
            when(pcreMatchp("^//" word) comment = t)
            unless(comment words = cons(word words)))
          tokens = reverse(words)
          unless(tokens && (pcreMatchp("^//" car(tokens)) || car(tokens) == "*")
            when(tokens
              flat = buildString(tokens " ")
              if(car(tokens) == "+" then
                unless(pending error("gmId netlist: orphan '+' continuation.\n"))
                flat = buildString(cdr(tokens) " ")
                pending = strcat(pending " " flat)
              else
                if(continued then
                  pending = strcat(pending " " flat)
                else
                  when(pending depth = gmIdNlRecord(pending expected found depth))
                  pending = flat))
              continued = strlen(pending) > 0 &&
                substring(pending strlen(pending) 1) == "\\"
              when(continued
                pending = substring(pending 1 strlen(pending) - 1)))))
        when(continued error("gmId netlist: unterminated continuation at EOF.\n"))
        when(pending depth = gmIdNlRecord(pending expected found depth))
        unless(depth == 0 error("gmId netlist: unterminated subckt.\n"))
        found
      )
      when(port close(port))
    )
  )
)

procedure(gmIdNlInside(path root)
  stringp(path) && strlen(path) > strlen(root) &&
    substring(path 1 strlen(root) + 1) == strcat(root "/")
)

; Check existence before canonical symbolic-link resolution. A missing/cyclic
; entry returns nil; every simplifyFilename call is protected by errset.
procedure(gmIdNlResolvePath(path)
  let((probe full)
    when(stringp(path) && path != ""
      probe = errset(simplifyFilename(path t) nil)
      when(probe && stringp(car(probe))
        full = car(probe)
        probe = errset(isDir(full) || isFile(full) nil)
        when(probe && car(probe)
          probe = errset(simplifyFilename(full) nil)
          when(probe && stringp(car(probe)) && car(probe) != ""
            car(probe))
        )
      )
    )
  )
)
