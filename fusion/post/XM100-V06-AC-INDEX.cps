// WM-100 V06-ATC. Axis angles are in radians in the simulation interface.
// Does not correct TCP linking sweeps; validate the complete CAM program and actual tool/fixture separately.
 
description = "WM-100 · V06.3.1-1223 · ATC · A/C 分度";
vendor = "Autodesk";
vendorUrl = "http://www.autodesk.com";
legal = "Copyright (C) 2012-2025 by Autodesk, Inc.";
certificationLevel = 2;
minimumRevision = 45917;

longDescription = "毫米制三轴与 3+2 分度。常规 NC 在每次 M06 后输出同刀号 M654。刀库和对刀回放仅在机床仿真中启用。外部仿真包默认关闭。";

extension = "nc";
setCodePage("utf-8"); // 将 ascii 改为 utf-8 以支持中文字符输出

capabilities = CAPABILITY_MILLING | CAPABILITY_MACHINE_SIMULATION;
tolerance = spatial(0.002, MM);

minimumChordLength = spatial(0.25, MM);
minimumCircularRadius = spatial(0.01, MM);
maximumCircularRadius = spatial(1000, MM);
minimumCircularSweep = toRad(0.01);
maximumCircularSweep = toRad(180);
allowHelicalMoves = true;
allowedCircularPlanes = undefined; // allow any circular motion
allowFeedPerRevolutionDrilling = true;
highFeedrate = (unit == MM) ? 5000 : 200;

// user-defined properties
properties = {
  wm100InitialSpindle: {
    title      : "仿真开始时的主轴装刀",
    description: "按实际起点回放首刀。未知时警告并只回放首刀对刀。已装其他刀时还刀段只核对机床运动，Fusion 无法绑定工序外的旧刀实体。不会省略 NC 的 M06 或 M654。",
    group      : "preferences",
    scope      : "machine",
    type       : "enum",
    values     : [
      {title:"未知（首刀换刀未验证）", id:"unknown"},
      {title:"已装程序首刀", id:"first"},
      {title:"空主轴", id:"empty"},
      {title:"已装 T1", id:"T1"}, {title:"已装 T2", id:"T2"},
      {title:"已装 T3", id:"T3"}, {title:"已装 T4", id:"T4"},
      {title:"已装 T5", id:"T5"}, {title:"已装 T6", id:"T6"}
    ],
    value      : "unknown"
  },
  wm100ExportSimulationPackage: {
    title      : "导出外部仿真包",
    description: "仅在正常出码时，另存本次首道工序开始前的毛坯、可用的零件和夹具 STL，以及刀具和工序清单。每次生成新目录，不启动外部软件。",
    group      : "preferences",
    type       : "boolean",
    value      : false,
    scope      : "post"
  },
  wm100ProbeReferenceGaugeMm: {
    title      : "WM-100 回放基准刀总成量规长度 (mm)",
    description: "Spindle gauge line to tip for the T1 assembly used to record the probe replay. The default uses the magnitude of the measured controller offset.",
    group      : "preferences",
    type       : "number",
    value      : 60.739476,
    scope      : "post"
  },
  preloadTool: {
    title      : "Preload tool",
    description: "Preloads the next tool at a tool change (if any).",
    group      : "preferences",
    type       : "boolean",
    value      : false,
    scope      : "post"
  },
  outsideStockRewindDistance: {
    title      : "Rewind distance when already above stock",
    description: "Simulation candidate: distance along the tool axis when the rewind point is already above the expanded stock. Verify the complete rewind with the actual machine and fixture.",
    group      : "multiAxis",
    type       : "string",
    kind       : "spatial",
    value      : "3mm",
    scope      : "post"
  },
  safeRetractDistance: {
    title      : "Safe retract distance for rewinds",
    description: "Specifies the distance to add to retract distance when rewinding rotary axes.",
    group      : "multiAxis",
    type       : "string",
    value      : "0in",
    scope      : "post",
    kind       : "spatial"
  },
  useABCPrepositioning: {
    title      : "Preposition rotaries",
    description: "Enable to preposition rotary axes prior to G68.2 blocks.",
    group      : "multiAxis",
    scope      : ["machine", "post"],
    type       : "boolean",
    value      : false
  },
  useTiltedWorkplane: {
    title      : "Use G68.2",
    description: "Enable to output G68.2 blocks for 3+2 operations, disable to output rotary angles.",
    group      : "multiAxis",
    scope      : ["machine", "post"],
    type       : "boolean",
    value      : true
  },
  useTCP: {
    title      : "Use TCP programming",
    description: "The control supports Tool Center Point programming for multi-axis operations.",
    group      : "multiAxis",
    scope      : ["machine", "post"],
    type       : "boolean",
    value      : true
  },
  showSequenceNumbers: {
    title      : "Use sequence numbers",
    description: "'Yes' outputs sequence numbers on each block, 'Only on tool change' outputs sequence numbers on tool change blocks only, and 'No' disables the output of sequence numbers.",
    group      : "formats",
    type       : "enum",
    values     : [
      {title:"Yes", id:"true"},
      {title:"No", id:"false"},
      {title:"Only on tool change", id:"toolChange"}
    ],
    value: "true",
    scope: "post"
  },
  sequenceNumberStart: {
    title      : "Start sequence number",
    description: "The number at which to start the sequence numbers.",
    group      : "formats",
    type       : "integer",
    value      : 1,
    scope      : "post"
  },
  sequenceNumberIncrement: {
    title      : "Sequence number increment",
    description: "The amount by which the sequence number is incremented by in each block.",
    group      : "formats",
    type       : "integer",
    value      : 1,
    scope      : "post"
  },
  optionalStop: {
    title      : "Optional stop",
    description: "Outputs optional stop code during when necessary in the code.",
    group      : "preferences",
    type       : "boolean",
    value      : false,
    scope      : "post"
  },
  separateWordsWithSpace: {
    title      : "Separate words with space",
    description: "Adds spaces between words if 'yes' is selected.",
    group      : "formats",
    type       : "boolean",
    value      : true,
    scope      : "post"
  },
  showNotes: {
    title      : "Show notes",
    description: "Writes setup and operation notes as comments in the output code.",
    group      : "formats",
    type       : "boolean",
    value      : true,
    scope      : "post"
  },
  safePositionMethod: {
    title      : "Safe Retracts",
    description: "G28 退至机床 Z+8，再回 XY 参考点并归零 A/C。G53 工序间仅退机床 Z+8。间隙高度依赖工序自行退刀。结束时 G53 通过机床坐标回 XY 零位，其余方式使用 G28。",
    group      : "homePositions",
    type       : "enum",
    values     : [
      {title:"G28", id:"G28"},
      {title:"G53", id:"G53"},
      {title:"Clearance Height", id:"clearanceHeight"}
    ],
    value: "G28",
    scope: ["machine", "post"]
  }
};

// wcs definiton
wcsDefinitions = {
  useZeroOffset: false, // set to 'true' to allow for workoffset 0, 'false' treats 0 as 1
  wcs          : [
    {name:"Standard", format:"G", range:[54, 59]}, // standard WCS, output as G54-G59
    {name:"Extended", format:"G59.#", range:[1, 64]} // extended WCS, output as G59.7, etc.
    // {name:"Extended", format:"G54 P#", range:[1, 64]} // extended WCS, output as G54 P7, etc.
  ]
};

var gFormat = createFormat({prefix:"G", decimals:1, minDigitsLeft:2});
var mFormat = createFormat({prefix:"M", decimals:1, minDigitsLeft:2});
var hFormat = createFormat({prefix:"H", decimals:1, minDigitsLeft:2});
var diameterOffsetFormat = createFormat({prefix:"D", decimals:1, minDigitsLeft:2});

var xyzFormat = createFormat({decimals:4});
var abcFormat = createFormat({decimals:3, type:FORMAT_REAL, scale:DEG});
var fpmFormat = createFormat({decimals:(unit == MM ? 1 : 2)});
var fprFormat = createFormat({type:FORMAT_REAL, decimals:(unit == MM ? 3 : 4), minimum:(unit == MM ? 0.001 : 0.0001)});
var feedFormat = fpmFormat;
var inverseTimeFormat = createFormat({decimals:3, type:FORMAT_REAL});
var toolFormat = createFormat({decimals:0});
var rpmFormat = createFormat({decimals:0});
// WM-100: G04 X takes seconds, G82 P takes integer milliseconds. Keep G84 separate.
// X is a time word here and must not update the modal position in xOutput.
var g04Seconds = createFormat({prefix:"X", decimals:3, minDigitsRight:1, type:FORMAT_REAL});
var g82Milliseconds = createFormat({prefix:"P", decimals:0, scale:1000});
var secFormat = createFormat({decimals:3, type:FORMAT_REAL}); // seconds - range 0.001-1000
var taperFormat = createFormat({decimals:1, scale:DEG});

var xOutput = createOutputVariable({onchange:function() {state.retractedX = false;}, prefix:"X"}, xyzFormat);
var yOutput = createOutputVariable({onchange:function() {state.retractedY = false;}, prefix:"Y"}, xyzFormat);
var zOutput = createOutputVariable({onchange:function() {state.retractedZ = false;}, prefix:"Z"}, xyzFormat);
var aOutput = createOutputVariable({prefix:"A"}, abcFormat);
var bOutput = createOutputVariable({prefix:"B"}, abcFormat);
var cOutput = createOutputVariable({prefix:"C"}, abcFormat);
var feedOutput = createOutputVariable({prefix:"F"}, feedFormat);

var inverseTimeOutput = createOutputVariable({prefix:"F", control:CONTROL_FORCE}, inverseTimeFormat);
var sOutput = createOutputVariable({prefix:"S", control:CONTROL_FORCE}, rpmFormat);

// circular output
var iOutput = createOutputVariable({prefix:"I", control:CONTROL_NONZERO}, xyzFormat);
var jOutput = createOutputVariable({prefix:"J", control:CONTROL_NONZERO}, xyzFormat);
var kOutput = createOutputVariable({prefix:"K", control:CONTROL_NONZERO}, xyzFormat);

var gMotionModal = createOutputVariable({onchange:function() {if (skipBlocks) {forceModals(gMotionModal);}}}, gFormat); // modal group 1 // G0-G3, ...
var gPlaneModal  = createOutputVariable({onchange:function() {if (skipBlocks) {forceModals(gPlaneModal);} forceModals(gMotionModal);}}, gFormat); // modal group 2 // G17-19
var gAbsIncModal = createOutputVariable({onchange:function() {if (skipBlocks) {forceModals(gAbsIncModal);}}}, gFormat); // modal group 3 // G90-91
var gFeedModeModal = createOutputVariable({}, gFormat); // modal group 5 // G93-95
var gUnitModal = createOutputVariable({}, gFormat); // modal group 6 // G20-21
var gCycleModal = createOutputVariable({}, gFormat); // modal group 9 // G81, ...
var gRetractModal = createOutputVariable({}, gFormat); // modal group 10 // G98-99
var fourthAxisClamp = createOutputVariable({}, mFormat);
var fifthAxisClamp = createOutputVariable({}, mFormat);

// fixed settings
var settings = {
  coolant: {
    // samples:
    // {id: COOLANT_THROUGH_TOOL, on: 88, off: 89}
    // {id: COOLANT_THROUGH_TOOL, on: [8, 88], off: [9, 89]}
    // {id: COOLANT_THROUGH_TOOL, on: "M88 P3 (myComment)", off: "M89"}
 coolants: [
      {id:COOLANT_FLOOD, on:7, off:9},                       // 常规切削液 (开M08，关M09)
      {id:COOLANT_AIR, on:7, off:9},                         // 空气/风冷 (开M07，关只需M09)
      {id:COOLANT_MIST, on:7, off:9},                        // 喷雾/外设 (开M07+M251，关M252+M09)
      {id:COOLANT_THROUGH_TOOL, on:7, off:9},
      {id:COOLANT_AIR_THROUGH_TOOL, on:7, off:9},
      {id:COOLANT_SUCTION, on:7, off:9},
      {id:COOLANT_FLOOD_MIST, on:7, off:9},                  // 液+雾 (开M08+M07+M251，关M252+M09)
      {id:COOLANT_FLOOD_THROUGH_TOOL, on:7, off:9},
      {id:COOLANT_OFF, off:9}                                // 默认兜底关闭(安全指令仅M09)
    ],
    singleLineCoolant: false, // specifies to output multiple coolant codes in one line rather than in separate lines
  },
  retract: {
    cancelRotationOnRetracting: false, // specifies that rotations (G68) need to be canceled prior to retracting
    methodXY                  : undefined, // special condition, overwrite retract behavior per axis
    methodZ                   : undefined, // special condition, overwrite retract behavior per axis
    useZeroValues             : ["G28", "G30"], // enter property value id(s) for using "0" value instead of machineConfiguration axes home position values (ie G30 Z0)
    homeXY                    : {onIndexing:false, onToolChange:false, onProgramEnd:{axes:[X, Y]}} // Specifies when the machine should be homed in X/Y. Sample: onIndexing:{axes:[X, Y], singleLine:false}
  },
  machineAngles: { // refer to https://cam.autodesk.com/posts/reference/classMachineConfiguration.html#a14bcc7550639c482492b4ad05b1580c8
    controllingAxis: ABC,
    type           : PREFER_PREFERENCE,
    options        : ENABLE_ALL
  },
  workPlaneMethod: {
    useTiltedWorkplane    : true, // specifies that tilted workplanes should be used (ie. G68.2, G254, PLANE SPATIAL, CYCLE800), can be overwritten by property
    eulerConvention       : EULER_ZXZ_R, // specifies the euler convention (ie EULER_XYZ_R), set to undefined to use machine angles for TWP commands ('undefined' requires machine configuration)
    eulerCalculationMethod: "standard", // ('standard' / 'machine') 'machine' adjusts euler angles to match the machines ABC orientation, machine configuration required
    cancelTiltFirst       : true, // WM-100 rejects work offset selection while G68.2 is active (NC20022)
    forceMultiAxisIndexing: false, // force multi-axis indexing for 3D programs
    optimizeType          : OPTIMIZE_AXIS // can be set to OPTIMIZE_NONE, OPTIMIZE_BOTH, OPTIMIZE_TABLES, OPTIMIZE_HEADS, OPTIMIZE_AXIS. 'undefined' uses legacy rotations
  },
  comments: {
    permittedCommentChars: undefined, // 直接改为 undefined，允许输出任何字符（包括中文）
    prefix               : "(", // specifies the prefix for the comment
    suffix               : ")", // specifies the suffix for the comment
    outputFormat         : "ignoreCase", // can be set to "upperCase", "lowerCase" and "ignoreCase". Set to "ignoreCase" to write comments without upper/lower case formatting
    maximumLineLength    : 120 // the maximum number of characters allowed in a line, set to 0 to disable comment output
  },
  maximumSequenceNumber    : undefined, // the maximum sequence number (Nxxx), use 'undefined' for unlimited
  maximumSpindleRPM        : 18000, // specifies the maximum allowed tool spindle RPM
  maximumToolNumber        : 9999, // specifies the maximum allowed tool number
  maximumToolLengthOffset  : 9999, // specifies the maximum allowed tool length offset number
  maximumToolDiameterOffset: 9999 // specifies the maximum allowed tool diameter offset number
};

// collected state
var firstNote = true; // handles output of notes from multiple setups
var simulationToolChangeDone = false; // <--- 新增：换刀仿真标记位

/**
  Defines a hardcoded machine configuration
*/
function defineMachine() {
  if (!receivedMachineConfiguration) { // CAM provided machine configuration takes precedence
  // if (true) { // hardcoded machine configuration takes precedence
    // define machine kinematics
    var useTCP = getProperty("useTCP");

    var aAxis = createAxis({coordinate:X, table:true, axis:[1, 0, 0], offset:[0, 0, 0], range:[-28, 110], cyclic:false, preference:-1, tcp:useTCP});
    var cAxis = createAxis({coordinate:Z, table:true, axis:[0, 0, 1], offset:[0, 0, 0], cyclic:true, reset:3, tcp:useTCP});
    machineConfiguration = new MachineConfiguration(aAxis, cAxis);

    // multiaxis settings
    if (machineConfiguration.isHeadConfiguration()) {
      machineConfiguration.setVirtualTooltip(false); // translate the pivot point to the virtual tool tip for nonTCP rotary heads
    }

    // retract / reconfigure
    var performRewinds = true; // set to true to enable the retract/reconfigure logic
    if (performRewinds) {
      machineConfiguration.enableMachineRewinds(); // enables the retract/reconfigure logic
      safeRetractDistance = (unit == IN) ? 1 : 25; // additional distance to retract out of stock, can be overridden with a property
      safeRetractFeed = (unit == IN) ? 20 : 500; // retract feed rate
      safePlungeFeed = (unit == IN) ? 10 : 250; // plunge feed rate
      machineConfiguration.setSafeRetractDistance(safeRetractDistance);
      machineConfiguration.setSafeRetractFeedrate(safeRetractFeed);
      machineConfiguration.setSafePlungeFeedrate(safePlungeFeed);
      var stockExpansion = new Vector(toPreciseUnit(0.1, IN), toPreciseUnit(0.1, IN), toPreciseUnit(0.1, IN)); // expand stock XYZ values
      machineConfiguration.setRewindStockExpansion(stockExpansion);
    }

    // multi-axis feedrates
    if (machineConfiguration.isMultiAxisConfiguration()) {
      machineConfiguration.setMultiAxisFeedrate(
        useTCP ? FEED_FPM : getProperty("useDPMFeeds") ? FEED_DPM : FEED_INVERSE_TIME,
        9999.99, // maximum output value for inverse time feed rates
        getProperty("useDPMFeeds") ? DPM_COMBINATION : INVERSE_MINUTES, // INVERSE_MINUTES/INVERSE_SECONDS or DPM_COMBINATION/DPM_STANDARD
        0.5, // tolerance to determine when the DPM feed has changed
        1.0 // ratio of rotary accuracy to linear accuracy for DPM calculations
      );
    }

    /* home positions */
    // machineConfiguration.setHomePositionX(toPreciseUnit(0, IN));
    // machineConfiguration.setHomePositionY(toPreciseUnit(0, IN));
    // machineConfiguration.setRetractPlane(toPreciseUnit(0, IN));

    // define the machine configuration
    setMachineConfiguration(machineConfiguration); // inform post kernel of hardcoded machine configuration
    if (receivedMachineConfiguration) {
      warning(localize("The provided CAM machine configuration is overwritten by the postprocessor."));
      receivedMachineConfiguration = false; // CAM provided machine configuration is overwritten
    }
  }
}
// End of machine configuration logic

// At A0/C0 the V06 table attachment is X=-Y and Z=+Z in machine coordinates.
// The simulation kernel positions the workpiece using that attachment already.
var wm100WorkToMachine = new Matrix(
  new Vector(0, -1, 0), // work X in machine coordinates
  new Vector(1, 0, 0),  // work Y in machine coordinates
  new Vector(0, 0, 1)   // work Z in machine coordinates
);
var wm100ReplayEnabled = false;
var wm100InitialTool; // undefined until the first call, 0 for an empty spindle
var wm100FeedMode = 94; // last commanded mode, independent of forced modal resets
var wm100ProgramStarted = false;
var wm100PendingStartActions = [];
var wm100SectionActive = false;
var wm100LastScheduledTool;
var wm100PendingToolMeasurements = [];

// Fusion reads geometry requests before applying the NC Program property values.
// Only retain files on explicit opt-in, outside machine simulation. Do not
// transform the native meshes: XrizoHubCheck's stock loader expects setup WCS.
this.exportStock = true;
this.exportPart = true;
this.exportFixture = true;
var wm100Package;

function wm100StartPackage() {
  if (getSimulationStreamPath() || getProperty("wm100ExportSimulationPackage") !== true) {
    return;
  }
  wm100Package = {sources:{}, complete:false, data:{
    schema:"wm100.simulation/1", engine:getVersion(), machine:machineConfiguration.getModel(),
    units:"mm", frame:"Fusion setup WCS", stock_at:"start of first posted operation",
    operations:[], tools:[], issues:[]
  }};
  registerTerminationHandler(wm100FinishPackage);
}

function wm100SkipPackage(reason) {
  wm100Package = undefined;
  warning("WM-100 未导出外部仿真包。" + reason);
}

function wm100Bounds(box) {
  function point(v) {return [v.x, v.y, v.z];}
  return [point(box.lower), point(box.upper)];
}

// Retain changes in diameter at zero height. A single shaftDiameter is not
// necessarily the Fusion Tool Library SFDM for a multi-section shaft.
function wm100ProfileSections(profile) {
  var result = [];
  if (profile) {
    for (var i = 0; i < profile.getNumberOfSections(); ++i) {
      result.push({diameter_mm:profile.getDiameter(i), height_mm:profile.getLength(i)});
    }
  }
  return result;
}

function wm100CollectSection(s) {
  try {
    var p = wm100Package, data = p.data;
    var first = data.operations.length == 0;
    if (first) {
      data.setup = s.getJobId();
      data.work_offset = s.workOffset;
      data.stock_type = getGlobalParameter("stock-type", "");
      var box = wm100Bounds(getWorkpiece());
      data.stock_mm = [];
      for (var axis = 0; axis < 3; ++axis) {
        var span = box[1][axis] - box[0][axis];
        if (!isFinite(span) || span <= 0) {
          wm100SkipPackage("初始毛坯的边界无效。");
          return;
        }
        data.stock_mm.push(span);
      }
      p.initialBounds = box;
    } else if (data.setup != s.getJobId() || data.work_offset != s.workOffset) {
      wm100SkipPackage("一次只支持一个设置和工件坐标系。");
      return;
    }
    var kinds = ["stock", "part", "fixture"];
    for (var i = 0; i < kinds.length; ++i) {
      var kind = kinds[i];
      var path = getGlobalParameter("autodeskcam:" + kind + "-path", "");
      if (first) {
        if (path && !FileSystem.isFile(path)) {
          wm100SkipPackage("无法读取 Fusion 提供的 " + kind + " 文件。");
          return;
        }
        p.sources[kind] = path;
      } else if (p.sources[kind] != path) {
        wm100SkipPackage("工序间的几何来源发生变化，请分开输出。");
        return;
      }
    }
    if (!p.sources.stock) {
      wm100SkipPackage("Fusion 未提供工序起始毛坯，未用外接方块替代。");
      return;
    }

    var t = s.getTool();
    var tool = {
      number:t.number, H:t.lengthOffset, D:t.diameterOffset,
      type:s.getParameter("operation:tool_type", getToolTypeName(t.type)),
      diameter_mm:t.diameter, flute_count:t.numberOfFlutes, flute_mm:t.getFluteLength(),
      overall_mm:t.overallLength, stickout_mm:t.bodyLength, gauge_mm:t.getAssemblyGaugeLength(),
      cps_shaft_diameter_mm:t.shaftDiameter, shoulder_diameter_mm:s.getParameter("operation:tool_shoulderDiameter", null),
      shoulder_mm:t.shoulderLength, taper_deg:t.taperAngle * DEG, corner_mm:t.cornerRadius,
      tip_diameter_mm:t.tipDiameter, tip_length_mm:s.getParameter("operation:tool_tipLength", null),
      tip_offset_mm:s.getParameter("operation:tool_tipOffset", null),
      shaft_sections:wm100ProfileSections(t.shaft), holder_sections:wm100ProfileSections(t.holder),
      holder_mm:t.getHolderLength(), cutter_svg_path:t.getCutterProfileAsSVGPath(),
      holder_svg_path:t.getHolderLength() > 0 ? t.getHolderProfileAsSVGPath() : null
    };
    var signature = JSON.stringify(tool), sameNumber = false;
    for (i = 0; i < data.tools.length; ++i) {
      if (JSON.stringify(data.tools[i]) == signature) {
        break;
      }
      sameNumber = sameNumber || data.tools[i].number == t.number;
    }
    if (i == data.tools.length) {
      data.tools.push(tool);
      if (tool.shaft_sections.length) {
        data.issues.push("CHECK_PROFILED_SHAFT_T" + t.number);
      }
      if (sameNumber) {
        data.issues.push("VARIANT_T" + t.number);
      }
    }
    data.operations.push({id:s.getParameter("autodeskcam:operation-id", null),
      name:s.getParameter("operation-comment", ""), section:s.getId(), tool_index:i,
      number:t.number, optional:s.isOptional()});
  } catch (e) {
    wm100SkipPackage("无法读取工序或刀具信息。");
  }
}

function wm100CRC32(bytes) {
  var table = [], crc = -1;
  for (var i = 0; i < 256; ++i) {
    var x = i;
    for (var k = 0; k < 8; ++k) {
      x = (x & 1) ? ((x >>> 1) ^ 0xEDB88320) : (x >>> 1);
    }
    table[i] = x;
  }
  for (i = 0; i < bytes.length; ++i) {
    crc = table[(crc ^ bytes.charCodeAt(i)) & 255] ^ (crc >>> 8);
  }
  return ("00000000" + ((crc ^ -1) >>> 0).toString(16)).slice(-8);
}

function wm100MeshInfo(kind, src) {
  var bytes = BinaryFile.loadBinary(src);
  // Check binary STL length before passing anything to the native mesh reader.
  var count = bytes.charCodeAt(80) | (bytes.charCodeAt(81) << 8) |
    (bytes.charCodeAt(82) << 16) | (bytes.charCodeAt(83) << 24);
  if (count <= 0 || 84 + 50 * count != bytes.length || bytes.length != FileSystem.getFileSize(src)) {
    throw new Error("STL size");
  }
  var mesh = Mesh.loadMesh(src, "application/sla");
  if (!mesh || mesh.getNumberOfFacets() != count) {
    throw new Error("STL facets");
  }
  var bounds = wm100Bounds(mesh.getBoundingBox());
  for (var i = 0; i < 3; ++i) {
    if (!isFinite(bounds[0][i]) || !isFinite(bounds[1][i]) || bounds[1][i] < bounds[0][i]) {
      throw new Error("STL bounds");
    }
  }
  return {file:kind + ".stl", bytes:bytes.length, crc32:wm100CRC32(bytes), triangles:count, bounds_mm:bounds};
}

function wm100FinishPackage() {
  var p = wm100Package;
  if (!p || !p.complete || getSimulationStreamPath()) {
    return;
  }
  var stage = "NC";
  try {
    var data = p.data, path = getOutputPath();
    if (!path || !FileSystem.isFile(path) || !data.operations.length ||
        data.operations.length != getNumberOfSections()) {
      wm100SkipPackage("没有完整的 NC 或工序清单。");
      return;
    }
    var raw = BinaryFile.loadBinary(path);
    if (!/(\r?\n)%\s*$/.test(raw)) {
      wm100SkipPackage("NC 未完整结束。");
      return;
    }
    data.nc = {file:FileSystem.getFilename(path), bytes:raw.length, crc32:wm100CRC32(raw)};
    // Validate every provided file before creating the output folder.
    var kinds = ["stock", "part", "fixture"];
    for (var i = 0; i < kinds.length; ++i) {
      stage = kinds[i];
      var src = p.sources[stage];
      data[stage + "_mesh"] = src ? wm100MeshInfo(stage, src) : null;
      if (!src) {
        data.issues.push("NOT_SUPPLIED_" + stage.toUpperCase());
      }
    }
    data.stock_mesh.initial_bounds_mm = p.initialBounds;
    data.stock_mesh.source = "Fusion post, first selected operation";
    data.fixture_layout = data.fixture_mesh ? "merged" : "unknown";
    // Same NC bytes can have different upstream stock. Never reuse an older directory.
    stage = "输出目录";
    var base = path + ".wm100-" + data.nc.crc32, folder = base;
    for (var n = 2; FileSystem.isFolder(folder) || FileSystem.isFile(folder); ++n) {
      folder = base + "-" + n;
    }
    FileSystem.makeFolder(folder);
    for (i = 0; i < kinds.length; ++i) {
      stage = kinds[i];
      var info = data[stage + "_mesh"];
      if (info) {
        var dst = FileSystem.getCombinedPath(folder, info.file);
        FileSystem.copyFile(p.sources[stage], dst);
        if (FileSystem.getFileSize(dst) != info.bytes || wm100CRC32(BinaryFile.loadBinary(dst)) != info.crc32) {
          throw new Error("STL changed during copy");
        }
      }
    }
    stage = "manifest.json";
    // Only the final manifest marks a completed package. Never publish one on error.
    var dest = FileSystem.getCombinedPath(folder, stage);
    var file = new TextFile(dest + ".partial", true, "utf-8");
    file.writeln(JSON.stringify(data, null, 2));
    file.close();
    FileSystem.moveFile(dest + ".partial", dest);
    if (data.issues.length) {
      var messages = data.issues.map(function(code) {
        return code.replace("CHECK_PROFILED_SHAFT_", "核对分段刀杆 ")
          .replace("VARIANT_", "同刀号的刀具数据有差异 ")
          .replace("NOT_SUPPLIED_FIXTURE", "未提供夹具").replace("NOT_SUPPLIED_PART", "未提供零件");
      });
      warning("WM-100 外部仿真包提示，" + messages.join("，") + "。");
    }
  } catch (e) {
    wm100SkipPackage("写入或核对 " + stage + " 失败。没有 manifest.json 的目录不可使用。");
  }
}

var wm100ATC1215 = "WM-100-FusionSim-ATC-V06-1215";
var wm100ATC1214 = "WM-100-FusionSim-V06-ATC";

function onOpen() {
  validate(unit == MM, "WM-100 V06 requires millimeter output. Select millimeters for this NC program.");

  wm100StartPackage();

  // convert unit-based properties
  if (typeof parseSpatialProperties == "function") {
    parseSpatialProperties();
  }

  // define and enable machine configuration
  receivedMachineConfiguration = machineConfiguration.isReceived();
  validate(receivedMachineConfiguration && (machineConfiguration.getModel() == "WM-100-FusionSim-V06" ||
    machineConfiguration.getModel() == wm100ATC1214 || machineConfiguration.getModel() == wm100ATC1215) &&
    !machineConfiguration.isHeadConfiguration() && machineConfiguration.isMachineCoordinate(X) &&
    !machineConfiguration.isMachineCoordinate(Y) && machineConfiguration.isMachineCoordinate(Z),
    "Select the WM-100 V06 A/C table definition with attachment X along machine -Y.");
  activateMachine();
  validate(settings.workPlaneMethod.useTiltedWorkplane && settings.workPlaneMethod.eulerConvention != undefined &&
    settings.workPlaneMethod.eulerCalculationMethod == "standard",
    "The V06 attachment correction requires the standard G68.2 tilted workplane.");
  for (var i = 0; i < getNumberOfSections(); ++i) {
    validate(!getSection(i).isMultiAxis(), "The V06 attachment correction is for indexed milling.");
  }

  if (!getProperty("separateWordsWithSpace")) {
    setWordSeparator("");
  }
}

function startWM100Program() {
  if (wm100ProgramStarted) {
    return;
  }
  if (getSimulationStreamPath() && machineConfiguration.getModel() == wm100ATC1215) {
    // Both the original and corrected 1215 definitions use the same model key.
    // The revision marker prevents accidental playback with the old hinge and travel limits.
    validate((machineConfiguration.getDescription() || "").indexOf("ATC R1") >= 0,
      "WM-100 1215 simulation requires the ATC R1 machine definition (lid hinge and travel limits).");
  }
  wm100ProgramStarted = true;
  wm100ReplayEnabled = getSimulationStreamPath() !== "" && prepareWM100ToolReplay();
  writeln("%");
  writeComment(programName);
  writeComment(programComment);
  if (wm100ReplayEnabled) {
    writeComment("SIMULATION ONLY - WM-100 tool change and tool setting replay");
  }

  writeProgramHeader();

  // output setup notes
  if (getProperty("showNotes")) {
    writeSetupNotes();
  }

  // absolute coordinates and feed per min
  writeBlock(gAbsIncModal.format(90), gFeedModeModal.format(94), gUnitModal.format(21), gCycleModal.format(80),
    gPlaneModal.format(17), toolLengthCompOutput.format(49));
  // WM-100 can retain G68.2 across M30 and program loading. Clear it before any motion.
  gRotationModal.reset();
  writeBlock(gRotationModal.format(69));
  validateCommonParameters();
  if (wm100ReplayEnabled) {
    writeComment("REPLAY INITIAL " + getProperty("wm100InitialSpindle", "unknown"));
  }
  wm100PendingStartActions.forEach(function(action) { action(); });
  wm100PendingStartActions = [];
}

function afterWM100ProgramStart(action) {
  if (wm100ProgramStarted) {
    action();
  } else {
    wm100PendingStartActions.push(action);
  }
}

function onManualNC(command, value) {
  var action = command === COMMAND_ACTION ? String(value).trim().toUpperCase() : "";
  if (action === "模拟对刀" || action === "PROBE" || action === "WM100_TOOL_REPLAY") {
    // Accept the replay action saved in older setups. Fusion now selects replay.
    return;
  }
  afterWM100ProgramStart(function() { expandManualNC(command, value); });
}

function onParameter(name, value) {
  if (name == "job-notes") {
    afterWM100ProgramStart(function() {
      if (!firstNote) {
        writeNotes(value, true);
      }
      firstNote = false;
    });
  }
}

function writeNotes(text, asComment) {
  if (text) {
    var lines = String(text).split("\n");
    var r2 = new RegExp("[\\s]+$", "g");
    for (line in lines) {
      var comment = lines[line].replace(r2, "");
      if (comment) {
        if (asComment) {
          onComment(comment);
        } else {
          writeln(comment);
        }
      }
    }
  }
}

function formatFeedMode(mode) {
  var fMode = (mode == FEED_PER_REVOLUTION) ? 95 : 94;
  if (fMode) {
    if (mode == FEED_PER_REVOLUTION) {
      feedFormat = fprFormat;
    } else {
      feedFormat = fpmFormat;
    }
    feedOutput = createVariable({prefix:"F"}, feedFormat);
  }
  return gFeedModeModal.format(fMode);
}

function setWM100FeedMode(mode) {
  var next = mode == FEED_PER_REVOLUTION ? 95 : 94;
  var code = formatFeedMode(mode);
  if (next != wm100FeedMode) {
    writeBlock(code || gFormat.format(next));
    wm100FeedMode = next;
  }
}

function onSection() {
  startWM100Program();
  wm100SectionActive = true;
  if (wm100Package) {
    wm100CollectSection(currentSection);
  }
  var forceSectionRestart = optionalSection && !currentSection.isOptional();
  optionalSection = currentSection.isOptional();
  var insertToolCall = isToolChangeNeeded("number")|| forceSectionRestart;
  validate(!tool.breakControl, "V06-BREAK 尚不支持断刀检查，测量刀长不能替代断刀判定。");
  if (insertToolCall) {
    setWM100FeedMode(FEED_PER_MINUTE);
  }
  var newWorkOffset = isNewWorkOffset() || forceSectionRestart;
  var newWorkPlane = isNewWorkPlane() || forceSectionRestart;
  if (wm100ReplayEnabled && isFirstSection() && insertToolCall &&
      (wm100InitialTool === undefined || wm100InitialTool == tool.number)) {
    // Bind a preloaded first tool before the shared initial retract.
    machineSimulation({mode:TOOLCHANGE});
    simulationToolChangeDone = true;
  }
  if (insertToolCall || newWorkOffset || newWorkPlane || state.tcpIsActive) {

    // stop spindle before retract during tool change
    if (insertToolCall && !isFirstSection()) {
      onCommand(COMMAND_STOP_SPINDLE);
    }
    if (!isFirstSection()) {
      cancelWorkPlane(true);
    }
    writeRetract(Z);
  }else{
    writeBlock(toolLengthCompOutput.format(49));
  }
 

  writeln("");
  writeComment(getParameter("operation-comment", ""));

  // output section notes
  if (getProperty("showNotes")) {
    writeSectionNotes();
  }
  writeToolCall(tool, insertToolCall);

  setWM100FeedMode(currentSection.feedMode);
  startSpindle(tool, insertToolCall);

  // set wcs
  var wcsIsRequired = true;
  if (insertToolCall) {
    currentWorkOffset = undefined; // force work offset when changing tool
  }
  writeWCS(currentSection, wcsIsRequired);
  forceXYZ();

  var abc = defineWorkPlane(currentSection, true);

  if (currentSection.isMultiAxis() && tcp.isSupportedByOperation) {
    stageTCPEntryAtPark(abc);
  }

  setCoolant(tool.coolant); // writes the required coolant codes

  // prepositioning
  var initialPosition = getFramePosition(currentSection.getInitialPosition());
  var isRequired = insertToolCall || state.retractedZ || !state.lengthCompensationActive  || (!isFirstSection() && getPreviousSection().isMultiAxis());
  writeInitialPositioning(initialPosition, isRequired);
}

/** Candidate: orient the table with TCP off at the existing rewind park.
 * Requires verification with actual stock, fixture, tool and home positions.
 * This removes the startup rotary/TCP sweep, not all rotary motion in the job.
 */
function stageTCPEntryAtPark(abc) {
  if (!currentSection.isOptimizedForMachine() || !machineConfiguration.isMultiAxisConfiguration() ||
      machineConfiguration.isHeadConfiguration() || Math.abs(abc.y) > 1e-9) {
    error("Staged TCP entry requires the verified XM100 table A/C configuration.");
    return;
  }
  if (!isFirstSection() && !state.retractedZ) {
    error("Staged TCP entry requires a completed section retract before parking.");
    return;
  }
  writeComment("VALIDATION: TCP off, park, orient A/C, then full XYZ entry.");
  onMoveToSafeRetractPosition();
  forceABC();
  forceModals(gAbsIncModal, gMotionModal);
  writeBlock(gAbsIncModal.format(90), gFormat.format(53), gMotionModal.format(0),
    aOutput.format(abc.x), cOutput.format(abc.z));
  setCurrentABC(abc);
  setCurrentDirection(abc);
  machineSimulation({a:abc.x, c:abc.z, coordinates:MACHINE});
  forceXYZ();
}

function onDwell(seconds) {
  var maxValue = 99999.999;
  if (seconds > maxValue) {
    warning(subst(localize("Dwelling time of '%1' exceeds the maximum value of '%2' in operation '%3'"), seconds, maxValue, getParameter("operation-comment", "")));
  }
  seconds = clamp(0.001, seconds, 99999.999);
  var feedMode = gFeedModeModal.getCurrent();
  writeBlock(gFeedModeModal.format(94), gFormat.format(4), g04Seconds.format(seconds));
  writeBlock(gFeedModeModal.format(feedMode));
}

function onSpindleSpeed(spindleSpeed) {
  writeBlock(sOutput.format(spindleSpeed));
}

function onCycle() {
  writeBlock(gPlaneModal.format(17));
}

function getCommonCycle(x, y, z, r) {
  forceXYZ();
  return [xOutput.format(x), yOutput.format(y),
    zOutput.format(z),
    "R" + xyzFormat.format(r)];
}

function onCyclePoint(x, y, z) {
  if (isInspectionOperation()) {
    if (typeof inspectionCycleInspect == "function") {
      inspectionCycleInspect(cycle, x, y, z);
      return;
    } else {
      cycleNotSupported();
    }
  } else if (isProbeOperation()) {
    if (typeof writeProbeCycle == "function") {
      writeProbeCycle(cycle, x, y, z);
    } else {
      cycleNotSupported();
    }
  } else {
    writeDrillCycle(cycle, x, y, z);
  }
}

// The WM-100 fixed-Q G83 cannot express decreasing pecks or a bottom dwell.
// Let Fusion expand each point before the first-hole positioning logic. This
// also lets the engine manage cycleExpanded and suppress the matching G80.
function wm100ExpandDeepDrilling(c) {
  var q = c.incrementalDepth;
  var reduction = c.incrementalDepthReduction === undefined ? 0 : c.incrementalDepthReduction;
  var dwell = c.dwell === undefined ? 0 : c.dwell;
  validate(isFinite(q) && q > 0 && xyzFormat.getResultingValue(q) > 0,
    "WM-100 深孔钻削的首啄深度须大于零且能用四位小数表示。");
  validate(isFinite(reduction) && reduction >= 0, "WM-100 深孔钻削的递减量无效。");
  if (reduction > 0) {
    var minQ = c.minimumIncrementalDepth;
    validate(isFinite(minQ) && minQ > 0 && xyzFormat.getResultingValue(minQ) > 0 && minQ <= q,
      "WM-100 递减啄钻需要可输出的正最小啄深，且不能超过首啄深度。");
  }
  validate(isFinite(dwell) && (dwell === 0 || (dwell >= 0.001 && dwell <= 99999.999)),
    "WM-100 孔底停留须为 0 或 0.001 到 99999.999 秒。");
  return reduction > 0 || dwell > 0;
}

function writeDrillCycle(cycle, x, y, z) {
  if ((cycleType == "deep-drilling" && wm100ExpandDeepDrilling(cycle)) ||
      !isSameDirection(machineConfiguration.getSpindleAxis(), getForwardDirection(currentSection))) {
    expandCyclePoint(x, y, z);
    return;
  }
  if (isFirstCyclePoint()) {
    repositionToCycleClearance(cycle, x, y, z);

    var F = cycle.feedrate;
    var P = !cycle.dwell ? 0 : clamp(0.001, cycle.dwell, 99999.999); // in seconds

    switch (cycleType) {
    case "drilling":
    case "counter-boring":
      writeBlock(
        gRetractModal.format(98), gAbsIncModal.format(90), gCycleModal.format(P > 0 ? 82 : 81),
        getCommonCycle(x, y, z, cycle.retract),
        conditional(P > 0, g82Milliseconds.format(P)),
        feedOutput.format(F)
      );
      break;
    case "chip-breaking":
      expandCyclePoint(x, y, z);
      error(localize("chip-breaking is not supported"));
      break;
    case "deep-drilling":
        writeBlock(
          gRetractModal.format(98), gAbsIncModal.format(90), gCycleModal.format(83),
          getCommonCycle(x, y, z, cycle.retract),
          "Q" + xyzFormat.format(cycle.incrementalDepth),
          feedOutput.format(F)
        );
      break;
    case "left-tapping":
    case "right-tapping":
      expandCyclePoint(x, y, z);
      error(localize("left/right-tapping is not supported"));
      break
    case "tapping":
      writeBlock(
        gRetractModal.format(98), gAbsIncModal.format(90), gCycleModal.format(84),
        getCommonCycle(x, y, z, cycle.retract),
        conditional(P > 0, "P"+secFormat.format(P)),
        feedOutput.format(F)
      );
      break;
    case "fine-boring": // not supported
      expandCyclePoint(x, y, z);
      error(localize("fine-boring is not supported"));
      break;
    case "back-boring": 
      expandCyclePoint(x, y, z);
      error(localize("back-boring is not supported"));
      break;
    case "reaming":
      expandCyclePoint(x, y, z);
      error(localize("reaming is not supported"));
      break;
    case "stop-boring":
      expandCyclePoint(x, y, z);
      error(localize("stop-boring is not supported"));
      break;
    case "manual-boring":
      expandCyclePoint(x, y, z);
      error(localize("manual-boring is not supported"));
      break;
    case "boring":
      expandCyclePoint(x, y, z);
      error(localize("boring is not supported"));
      break;
    default:
      expandCyclePoint(x, y, z);
    }
  } else {
    if (cycleExpanded) {
      expandCyclePoint(x, y, z);
    } else {
      if (!xyzFormat.areDifferent(x, xOutput.getCurrent()) &&
          !xyzFormat.areDifferent(y, yOutput.getCurrent()) &&
          !xyzFormat.areDifferent(z, zOutput.getCurrent())) {
        switch (gPlaneModal.getCurrent()) {
        case 17: // XY
          xOutput.reset(); // at least one axis is required
          break;
        case 18: // ZX
          zOutput.reset(); // at least one axis is required
          break;
        case 19: // YZ
          yOutput.reset(); // at least one axis is required
          break;
        }
      }
      writeBlock(xOutput.format(x), yOutput.format(y), zOutput.format(z));
    }
  }
}

function onCycleEnd() {
  if (!cycleExpanded) {
    writeBlock(gCycleModal.format(80));
    writeBlock("G90 G00")
    zOutput.reset();
  }
}

var mapCommand = {
  COMMAND_END                     : 2,
  COMMAND_SPINDLE_CLOCKWISE       : 3,
  COMMAND_SPINDLE_COUNTERCLOCKWISE: 4,
  COMMAND_STOP_SPINDLE            : 5,
  COMMAND_ORIENTATE_SPINDLE       : 19
};

function onCommand(command) {
  switch (command) {
  case COMMAND_COOLANT_OFF:
    setCoolant(COOLANT_OFF);
    return;
  case COMMAND_COOLANT_ON:
    setCoolant(tool.coolant);
    return;
  case COMMAND_STOP:
    writeBlock(mFormat.format(0));
    forceSpindleSpeed = true;
    forceCoolant = true;
    return;
  case COMMAND_OPTIONAL_STOP:
    writeBlock(mFormat.format(1));
    forceSpindleSpeed = true;
    forceCoolant = true;
    return;
  case COMMAND_START_SPINDLE:
    forceSpindleSpeed = false;
    writeBlock(sOutput.format(spindleSpeed), mFormat.format(tool.clockwise ? 3 : 4));
    return;
  case COMMAND_STOP_SPINDLE:
    writeBlock(mFormat.format(5));
    return;
 case COMMAND_LOAD_TOOL:
    // 1. 获取完整的刀具参数字符串并拆分
    var fullInfo = getCompactToolInfo(tool); 
    var infoArray = fullInfo.split("  ");
    var cnType = infoArray[0]; 

    var toolDesc, paramStr;

    // 2. 智能排版逻辑
    if (tool.description) {
      toolDesc = tool.description;
      paramStr = fullInfo;
    } else {
      toolDesc = cnType;
      infoArray.shift(); 
      paramStr = infoArray.join("  "); 
    }

    // 强制过滤圆括号，避免 CNC 读取报错
    toolDesc = toolDesc.replace(/\(/g, "[").replace(/\)/g, "]");
    
    var formatNum = tool.number < 10 ? "0" + tool.number : tool.number;
    var tNoStr = "T" + formatNum;

    // The first startup request is satisfied by the mandatory measurement after M06.
    // Further explicit requests remain separate on both outputs.
    writeWM100MeasuredTool(tool.number, true, wm100PendingToolMeasurements[0]);
    for (var i = 1; i < wm100PendingToolMeasurements.length; ++i) {
      writeWM100MeasuredTool(tool.number, false, wm100PendingToolMeasurements[i]);
    }
    wm100PendingToolMeasurements = [];
    writeWM100ToolActionPark();
    
    // 3. 输出排版后的注释
    writeComment("--- 换刀: " + tNoStr + " [" + toolDesc + "] ---");
    writeComment("参数: " + paramStr);
    
    if (tool.comment) {
      var tCommentSafe = tool.comment.replace(/\(/g, "[").replace(/\)/g, "]");
      writeComment("备注: " + tCommentSafe); 
    }
    
    var preloadTool = getNextTool(tool.number != getFirstTool().number);
    if (getProperty("preloadTool") && preloadTool) {
      writeBlock("T" + toolFormat.format(preloadTool.number));
    }
    return;
  case COMMAND_LOCK_MULTI_AXIS:
    if (machineConfiguration.isMultiAxisConfiguration()) {
      // writeBlock(fourthAxisClamp.format(25));
      // lock 4th axis
      if (machineConfiguration.getNumberOfAxes() > 4) {
        // writeBlock(fifthAxisClamp.format(35));
        // lock 5th axis
      }
    }
    return;
  case COMMAND_UNLOCK_MULTI_AXIS:
    if (machineConfiguration.isMultiAxisConfiguration()) {
      // writeBlock(fourthAxisClamp.format(26));
      // unlock 4th axis
      if (machineConfiguration.getNumberOfAxes() > 4) {
        // writeBlock(fifthAxisClamp.format(36));
        // unlock 5th axis
      }
    }
    return;
  case COMMAND_START_CHIP_TRANSPORT:
    return;
  case COMMAND_STOP_CHIP_TRANSPORT:
    return;
  case COMMAND_BREAK_CONTROL:
    error("V06-BREAK 尚不支持断刀检查。请移除该请求或使用有独立判定的检查流程。");
    return;
  case COMMAND_TOOL_MEASURE:
    requestWM100ToolMeasurement();
    return;
  case COMMAND_PROBE_ON:
    return;
  case COMMAND_PROBE_OFF:
    return;
  }

  var stringId = getCommandStringId(command);
  var mcode = mapCommand[stringId];
  if (mcode != undefined) {
    writeBlock(mFormat.format(mcode));
  } else {
    onUnsupportedCommand(command);
  }
}

function onSectionEnd() {
  simulationToolChangeDone = false; // <--- 新增：重置标记位，确保下一工序换刀正常
  writeBlock(gPlaneModal.format(17));
  if (!isLastSection()) {
    if (getNextSection().getTool().coolant != tool.coolant) {
      setCoolant(COOLANT_OFF);
    }
    if (tool.breakControl && isToolChangeNeeded(getNextSection(), getProperty("toolAsName") ? "description" : "number")) {
      onCommand(COMMAND_BREAK_CONTROL);
    }
  }
  forceAny();
  wm100LastScheduledTool = tool.manualToolChange ? null : tool.number;
  wm100SectionActive = false;
}

// Start of onRewindMachine logic
/** Simulation candidate for this XM100 horizontal A/C configuration.
    Original production post is retained separately. */
function onRewindMachineEntry(_a, _b, _c) {
  if (currentSection.getOptimizedTCPMode() != 0 || !tcp.isSupportedByOperation) {
    error("XM100 rewind candidate requires TCP tool-tip coordinates.");
    return true;
  }
  var point = getCurrentPosition();
  var original = new Vector(point.x, point.y, point.z);
  var direction = machineConfiguration.getDirection(getCurrentDirection());
  var stock = getWorkpiece();
  var expansion = machineConfiguration.getRewindStockExpansion();
  if (stock.getRayIntersection(original, direction, expansion) !== null) {
    return false; // retain the kernel's stock-exit calculation
  }
  if (original.z <= stock.upper.z + expansion.z || direction.z <= 0) {
    error("XM100 rewind candidate only supports the verified above-stock fallback.");
    return true;
  }
  var distance = getProperty("outsideStockRewindDistance");
  if (!(distance > 0)) {
    error("Above-stock rewind distance must be positive.");
    return true;
  }
  var target = Vector.sum(original, Vector.product(direction, distance));
  writeComment("REWIND: Configured above-stock retract; simulation candidate.");
  invokeOnLinear(target.x, target.y, target.z, safeRetractFeed);
  onMoveToSafeRetractPosition();
  onRotateAxes(target.x, target.y, target.z, _a, _b, _c);
  onReturnFromSafeRetractPosition(target.x, target.y, target.z);
  invokeOnLinear(original.x, original.y, original.z, safePlungeFeed);
  return true;
}

/** Called only after the tool has cleared the stock. */
function onMoveToSafeRetractPosition() {
  writeBlock(toolLengthCompOutput.format(49));
  forceModals(gMotionModal, gAbsIncModal);
  writeBlock(gAbsIncModal.format(90), gFormat.format(53), gMotionModal.format(0), "Z8.0");
  state.retractedZ = true;
  machineSimulation({z:8, coordinates:MACHINE});
  writeBlock(gFormat.format(28), gAbsIncModal.format(91), "X0", "Y0");
  state.retractedX = true;
  state.retractedY = true;
  machineSimulation({x:0, y:0, coordinates:MACHINE});
  writeBlock("M94");
  forceModals(gMotionModal);
  writeBlock(gAbsIncModal.format(90), gFormat.format(53), gMotionModal.format(0), "A0.0", "C0.0");
  setCurrentABC(new Vector(0, 0, 0));
  machineSimulation({a:0, c:0, coordinates:MACHINE});
  forceABC();
  forceXYZ();
}

function onRotateAxes(_x, _y, _z, _a, _b, _c) {
  xOutput.disable();
  yOutput.disable();
  zOutput.disable();
  onRapid5D(_x, _y, _z, _a, _b, _c);
  setCurrentABC(new Vector(_a, _b, _c));
  machineSimulation({a:_a, b:_b, c:_c, coordinates:MACHINE});
  xOutput.enable();
  yOutput.enable();
  zOutput.enable();
}

function onReturnFromSafeRetractPosition(_x, _y, _z) {
  if (!state.lengthCompensationActive) {
    writeBlock(getOffsetCode(), hFormat.format(tool.lengthOffset));
  }
  // All three coordinates are required for the first move after TCP is enabled.
  // A separated XY move can drive physical Z outside travel on this tilted table.
  forceXYZ();
  zOutput.enable();
  if (highFeedMapping != HIGH_FEED_NO_MAPPING) {
    invokeOnLinear(_x, _y, _z, highFeedrate);
  } else {
    invokeOnRapid(_x, _y, _z);
  }
}
// End of onRewindMachine logic

function onClose() {
  startWM100Program();
  validate(wm100PendingToolMeasurements.length == 0, "V06-PROBE 缺少首刀自动换刀，无法安排对刀。");
  optionalSection = false;
  setWM100FeedMode(FEED_PER_MINUTE);
  writeln("");
  
  // 先触发关闭冷却指令 (会根据上面的设定，先输出 M252 关闭外设，再输出 M09 关气/液)
  onCommand(COMMAND_COOLANT_OFF);
  // 然后再停止主轴 (M05)
  onCommand(COMMAND_STOP_SPINDLE);
  
  cancelWorkPlane(true);
  writeBlock("G90 G53 G00 Z8.0");
  machineSimulation({z:8, coordinates:MACHINE, feed:0});
  writeBlock(getProperty("safePositionMethod") == "G53" ? "G90 G53 G00 X0 Y0" : "G28 G91 X0 Y0");
  machineSimulation({x:0, y:0, coordinates:MACHINE, feed:0});
  writeBlock("M94");
  writeBlock("G90 G53 G00 A0.0 C0.0");
  machineSimulation({a:0, c:0, coordinates:MACHINE, feed:0});
  writeBlock("G90 G53 G00 A90.0");
  machineSimulation({a:Math.PI/2, coordinates:MACHINE, feed:0});
  //disableLengthCompensation(true);
  forceWorkPlane();
  //setWorkPlane(new Vector(0, 0, 0)); // reset working plane
  writeBlock(mFormat.format(30));
  // stop program, spindle stop, coolant off
  writeln("%");
  if (wm100ReplayPath) {
    closeRedirection();
    if (FileSystem.isFile(wm100ReplayPath)) {
      FileSystem.remove(wm100ReplayPath);
    }
    FileSystem.moveFile(wm100ReplayPath + ".partial", wm100ReplayPath);
  }
  if (wm100Package) {
    wm100Package.complete = true;
  }
}

// >>>>> INCLUDED FROM include_files/commonFunctions.cpi
// internal variables, do not change
var receivedMachineConfiguration;
var tcp = {isSupportedByControl:getSetting("supportsTCP", true), isSupportedByMachine:false, isSupportedByOperation:false};
var state = {
  retractedX              : false, // specifies that the machine has been retracted in X
  retractedY              : false, // specifies that the machine has been retracted in Y
  retractedZ              : false, // specifies that the machine has been retracted in Z
  tcpIsActive             : false, // specifies that TCP is currently active
  twpIsActive             : false, // specifies that TWP is currently active
  lengthCompensationActive: !getSetting("outputToolLengthCompensation", true), // specifies that tool length compensation is active
  mainState               : true ,// specifies the current context of the state (true = main, false = optional)
  toolChangeSimulated: false 
};
var validateLengthCompensation = getSetting("outputToolLengthCompensation", true); // disable validation when outputToolLengthCompensation is disabled

var multiAxisFeedrate;
var sequenceNumber;
var optionalSection = false;
var currentWorkOffset;
var forceSpindleSpeed = false;
var operationNeedsSafeStart = false; // used to convert blocks to optional for safeStartAllOperations

function activateMachine() {
  // disable unsupported rotary axes output
  if (!machineConfiguration.isMachineCoordinate(0) && (typeof aOutput != "undefined")) {
    aOutput.disable();
  }
  if (!machineConfiguration.isMachineCoordinate(1) && (typeof bOutput != "undefined")) {
    bOutput.disable();
  }
  if (!machineConfiguration.isMachineCoordinate(2) && (typeof cOutput != "undefined")) {
    cOutput.disable();
  }

  // setup usage of useTiltedWorkplane
  settings.workPlaneMethod.useTiltedWorkplane = getProperty("useTiltedWorkplane") != undefined ? getProperty("useTiltedWorkplane") :
    getSetting("workPlaneMethod.useTiltedWorkplane", false);
  settings.workPlaneMethod.useABCPrepositioning = getSetting("workPlaneMethod.useABCPrepositioning", true);

  if (!machineConfiguration.isMultiAxisConfiguration()) {
    return; // don't need to modify any settings for 3-axis machines
  }

  // identify if any of the rotary axes has TCP enabled
  var axes = [machineConfiguration.getAxisU(), machineConfiguration.getAxisV(), machineConfiguration.getAxisW()];
  tcp.isSupportedByMachine = axes.some(function(axis) {return axis.isEnabled() && axis.isTCPEnabled();}); // true if TCP is enabled on any rotary axis

  // save multi-axis feedrate settings from machine configuration
  var mode = machineConfiguration.getMultiAxisFeedrateMode();
  var type = mode == FEED_INVERSE_TIME ? machineConfiguration.getMultiAxisFeedrateInverseTimeUnits() :
    (mode == FEED_DPM ? machineConfiguration.getMultiAxisFeedrateDPMType() : DPM_STANDARD);
  multiAxisFeedrate = {
    mode     : mode,
    maximum  : machineConfiguration.getMultiAxisFeedrateMaximum(),
    type     : type,
    tolerance: mode == FEED_DPM ? machineConfiguration.getMultiAxisFeedrateOutputTolerance() : 0,
    bpwRatio : mode == FEED_DPM ? machineConfiguration.getMultiAxisFeedrateBpwRatio() : 1
  };

  // setup of retract/reconfigure  TAG: Only needed until post kernel supports these machine config settings
  if (receivedMachineConfiguration && machineConfiguration.performRewinds()) {
    safeRetractDistance = machineConfiguration.getSafeRetractDistance();
    safePlungeFeed = machineConfiguration.getSafePlungeFeedrate();
    safeRetractFeed = machineConfiguration.getSafeRetractFeedrate();
  }
  if (typeof safeRetractDistance == "number" && getProperty("safeRetractDistance") != undefined && getProperty("safeRetractDistance") != 0) {
    safeRetractDistance = getProperty("safeRetractDistance");
  }

  if (machineConfiguration.isHeadConfiguration() && getSetting("workPlaneMethod.compensateToolLength", false)) {
    for (var i = 0; i < getNumberOfSections(); ++i) {
      var section = getSection(i);
      if (section.isMultiAxis()) {
        machineConfiguration.setToolLength(getBodyLength(section.getTool())); // define the tool length for head adjustments
        section.optimizeMachineAnglesByMachine(machineConfiguration, OPTIMIZE_AXIS);
      }
    }
  } else {
    optimizeMachineAngles2(OPTIMIZE_AXIS);
  }
}

function getBodyLength(tool) {
  for (var i = 0; i < getNumberOfSections(); ++i) {
    var section = getSection(i);
    if (tool.number == section.getTool().number) {
      if (section.hasParameter("operation:tool_assemblyGaugeLength")) { // For Fusion
        return tool.bodyLength + tool.holderLength;
      } else  { // Legacy products
        return section.getParameter("operation:tool_overallLength", tool.bodyLength + tool.holderLength);
      }
    }
  }
  return tool.bodyLength + tool.holderLength;
}

function getFeed(f) {
  if (getProperty("useG95")) {
    return feedOutput.format(f / spindleSpeed); // use feed value
  }
  if (typeof activeMovements != "undefined" && activeMovements) {
    var feedContext = activeMovements[movement];
    if (feedContext != undefined) {
      if (!feedFormat.areDifferent(feedContext.feed, f)) {
        if (feedContext.id == currentFeedId) {
          return ""; // nothing has changed
        }
        forceFeed();
        currentFeedId = feedContext.id;
        return settings.parametricFeeds.feedOutputVariable + (settings.parametricFeeds.firstFeedParameter + feedContext.id);
      }
    }
    currentFeedId = undefined; // force parametric feed next time
  }
  return feedOutput.format(f); // use feed value
}

function validateCommonParameters() {
  validateToolData();
  for (var i = 0; i < getNumberOfSections(); ++i) {
    var section = getSection(i);
    if (getSection(0).workOffset == 0 && section.workOffset > 0) {
      if (!(typeof wcsDefinitions != "undefined" && wcsDefinitions.useZeroOffset)) {
        error(localize("Using multiple work offsets is not possible if the initial work offset is 0."));
      }
    }
    if (section.isMultiAxis()) {
      if (!section.isOptimizedForMachine() &&
        (!getSetting("workPlaneMethod.useTiltedWorkplane", false) || !getSetting("supportsToolVectorOutput", false))) {
        error(localize("This postprocessor requires a machine configuration for 5-axis simultaneous toolpath."));
      }
      if (machineConfiguration.getMultiAxisFeedrateMode() == FEED_INVERSE_TIME && !getSetting("supportsInverseTimeFeed", true)) {
        error(localize("This postprocessor does not support inverse time feedrates."));
      }
      if (getSetting("supportsToolVectorOutput", false) && !tcp.isSupportedByControl) {
        error(localize("Incompatible postprocessor settings detected." + EOL +
        "Setting 'supportsToolVectorOutput' requires setting 'supportsTCP' to be enabled as well."));
      }
    }
  }
  if (!tcp.isSupportedByControl && tcp.isSupportedByMachine) {
    error(localize("The machine configuration has TCP enabled which is not supported by this postprocessor."));
  }
  if (getProperty("safePositionMethod") == "clearanceHeight") {
    var msg = "-Attention- Property 'Safe Retracts' is set to 'Clearance Height'." + EOL +
      "Ensure the clearance height will clear the part and or fixtures." + EOL +
      "Raise the Z-axis to a safe height before starting the program.";
    warning(msg);
    writeComment(msg);
  }
}

function validateToolData() {
  var _default = 99999;
  var _maximumSpindleRPM = machineConfiguration.getMaximumSpindleSpeed() > 0 ? machineConfiguration.getMaximumSpindleSpeed() :
    settings.maximumSpindleRPM == undefined ? _default : settings.maximumSpindleRPM;
  var _maximumToolNumber = machineConfiguration.isReceived() && machineConfiguration.getNumberOfTools() > 0 ? machineConfiguration.getNumberOfTools() :
    settings.maximumToolNumber == undefined ? _default : settings.maximumToolNumber;
  var _maximumToolLengthOffset = settings.maximumToolLengthOffset == undefined ? _default : settings.maximumToolLengthOffset;
  var _maximumToolDiameterOffset = settings.maximumToolDiameterOffset == undefined ? _default : settings.maximumToolDiameterOffset;

  var header = ["Detected maximum values are out of range.", "Maximum values:"];
  var warnings = {
    toolNumber    : {msg:"Tool number value exceeds the maximum value for tool: " + EOL, max:" Tool number: " + _maximumToolNumber, values:[]},
    lengthOffset  : {msg:"Tool length offset value exceeds the maximum value for tool: " + EOL, max:" Tool length offset: " + _maximumToolLengthOffset, values:[]},
    diameterOffset: {msg:"Tool diameter offset value exceeds the maximum value for tool: " + EOL, max:" Tool diameter offset: " + _maximumToolDiameterOffset, values:[]},
    spindleSpeed  : {msg:"Spindle speed exceeds the maximum value for operation: " + EOL, max:" Spindle speed: " + _maximumSpindleRPM, values:[]}
  };

  var toolIds = [];
  for (var i = 0; i < getNumberOfSections(); ++i) {
    var section = getSection(i);
    if (toolIds.indexOf(section.getTool().getToolId()) === -1) { // loops only through sections which have a different tool ID
      var toolNumber = section.getTool().number;
      var lengthOffset = section.getTool().lengthOffset;
      var diameterOffset = section.getTool().diameterOffset;
      var comment = section.getParameter("operation-comment", "");

      if (toolNumber > _maximumToolNumber && !getProperty("toolAsName")) {
        warnings.toolNumber.values.push(SP + toolNumber + EOL);
      }
      if (lengthOffset > _maximumToolLengthOffset) {
        warnings.lengthOffset.values.push(SP + "Tool " + toolNumber + " (" + comment + "," + " Length offset: " + lengthOffset + ")" + EOL);
      }
      if (diameterOffset > _maximumToolDiameterOffset) {
        warnings.diameterOffset.values.push(SP + "Tool " + toolNumber + " (" + comment + "," + " Diameter offset: " + diameterOffset + ")" + EOL);
      }
      toolIds.push(section.getTool().getToolId());
    }
    // loop through all sections regardless of tool id for idenitfying spindle speeds

    // identify if movement ramp is used in current toolpath, use ramp spindle speed for comparisons
    var ramp = section.getMovements() & ((1 << MOVEMENT_RAMP) | (1 << MOVEMENT_RAMP_ZIG_ZAG) | (1 << MOVEMENT_RAMP_PROFILE) | (1 << MOVEMENT_RAMP_HELIX));
    var _sectionSpindleSpeed = Math.max(section.getTool().spindleRPM, ramp ? section.getTool().rampingSpindleRPM : 0, 0);
    if (_sectionSpindleSpeed > _maximumSpindleRPM) {
      warnings.spindleSpeed.values.push(SP + section.getParameter("operation-comment", "") + " (" + _sectionSpindleSpeed + " RPM" + ")" + EOL);
    }
  }

  // sort lists by tool number
  warnings.toolNumber.values.sort(function(a, b) {return a - b;});
  warnings.lengthOffset.values.sort(function(a, b) {return a.localeCompare(b);});
  warnings.diameterOffset.values.sort(function(a, b) {return a.localeCompare(b);});

  var warningMessages = [];
  for (var key in warnings) {
    if (warnings[key].values != "") {
      header.push(warnings[key].max); // add affected max values to the header
      warningMessages.push(warnings[key].msg + warnings[key].values.join(""));
    }
  }
  if (warningMessages.length != 0) {
    warningMessages.unshift(header.join(EOL) + EOL);
    warning(warningMessages.join(EOL));
  }
}

function forceFeed() {
  currentFeedId = undefined;
  feedOutput.reset();
}

/** Force output of X, Y, and Z. */
function forceXYZ() {
  xOutput.reset();
  yOutput.reset();
  zOutput.reset();
}

/** Force output of A, B, and C. */
function forceABC() {
  aOutput.reset();
  bOutput.reset();
  cOutput.reset();
}

/** Force output of X, Y, Z, A, B, C, and F on next output. */
function forceAny() {
  forceXYZ();
  forceABC();
  forceFeed();
}

/**
  Writes the specified block.
*/
function writeBlock() {
  var text = formatWords(arguments);
  if (!text) {
    return;
  }
  var prefix = getSetting("sequenceNumberPrefix", "N");
  var suffix = getSetting("writeBlockSuffix", "");
  if ((optionalSection || skipBlocks) && !getSetting("supportsOptionalBlocks", true)) {
    error(localize("Optional blocks are not supported by this post."));
  }
  if (getProperty("showSequenceNumbers") == "true") {
    if (sequenceNumber == undefined || sequenceNumber >= settings.maximumSequenceNumber) {
      sequenceNumber = getProperty("sequenceNumberStart");
    }
    if (optionalSection || skipBlocks) {
      writeWords2("/", prefix + sequenceNumber, text + suffix);
    } else {
      writeWords2(prefix + sequenceNumber, text + suffix);
    }
    sequenceNumber += getProperty("sequenceNumberIncrement");
  } else {
    if (optionalSection || skipBlocks) {
      writeWords2("/", text + suffix);
    } else {
      writeWords(text + suffix);
    }
  }
}

validate(settings.comments, "Setting 'comments' is required but not defined.");
function formatComment(text) {
  var prefix = settings.comments.prefix;
  var suffix = settings.comments.suffix;
  var _permittedCommentChars = settings.comments.permittedCommentChars == undefined ? "" : settings.comments.permittedCommentChars;
  
  switch (settings.comments.outputFormat) {
  case "upperCase":
    text = text.toUpperCase();
    _permittedCommentChars = _permittedCommentChars.toUpperCase();
    break;
  case "lowerCase":
    text = text.toLowerCase();
    _permittedCommentChars = _permittedCommentChars.toLowerCase();
    break;
  case "ignoreCase":
    _permittedCommentChars = _permittedCommentChars.toUpperCase() + _permittedCommentChars.toLowerCase();
    break;
  default:
    error(localize("Unsupported option specified for setting 'comments.outputFormat'."));
  }
  
  if (_permittedCommentChars != "") {
    text = filterText(String(text), _permittedCommentChars);
  }
  
  // ==========================================
  // 【全局核心拦截】：彻底断绝任何括号嵌套报警的可能
  // 将文本内部本身带有的 ( 和 ) 全部强制替换为 [ 和 ]
  text = String(text).replace(/\(/g, "[").replace(/\)/g, "]");
  // ==========================================
  
  text = String(text).substring(0, settings.comments.maximumLineLength - prefix.length - suffix.length);
  return text != "" ? prefix + text + suffix : "";
}

/**
  Output a comment.
*/
function writeComment(text) {
  if (!text) {
    return;
  }
  var comments = String(text).split(/\r\n|\r|\n/);
  for (comment in comments) {
    var _comment = formatComment(comments[comment]);
    if (_comment) {
      if (getSetting("comments.showSequenceNumbers", false)) {
        writeBlock(_comment);
      } else {
        writeln(_comment);
      }
    }
  }
}

function onComment(text) {
  afterWM100ProgramStart(function() { writeComment(text); });
}

/**
  Writes the specified block - used for tool changes only.
*/
function writeToolBlock() {
  var show = getProperty("showSequenceNumbers");
  setProperty("showSequenceNumbers", (show == "true" || show == "toolChange") ? "true" : "false");
  writeBlock(arguments);
  if (!simulationToolChangeDone) {
        machineSimulation({mode:TOOLCHANGE});
        simulationToolChangeDone = true; // 标记已执行，防止重复触发
    }
  setProperty("showSequenceNumbers", show);
}

var skipBlocks = false;
var initialState = JSON.parse(JSON.stringify(state)); // save initial state
var optionalState = JSON.parse(JSON.stringify(state));
var saveCurrentSectionId = undefined;
function writeStartBlocks(isRequired, code) {
  var saveSkipBlocks = skipBlocks;
  var saveMainState = state; // save main state

  if (!isRequired) {
    if (!getProperty("safeStartAllOperations", false)) {
      return; // when safeStartAllOperations is disabled, dont output code and return
    }
    if (saveCurrentSectionId != getCurrentSectionId()) {
      saveCurrentSectionId = getCurrentSectionId();
      forceModals(); // force all modal variables when entering a new section
      optionalState = Object.create(initialState); // reset optionalState to initialState when entering a new section
    }
    skipBlocks = true; // if values are not required, but safeStartAllOperations is enabled - write following blocks as optional
    state = optionalState; // set state to optionalState if skipBlocks is true
    state.mainState = false;
  }
  code(); // writes out the code which is passed to this function as an argument

  state = saveMainState; // restore main state
  skipBlocks = saveSkipBlocks; // restore skipBlocks value
}

var pendingRadiusCompensation = -1;
function onRadiusCompensation() {
  pendingRadiusCompensation = radiusCompensation;
  if (pendingRadiusCompensation >= 0 && !getSetting("supportsRadiusCompensation", true)) {
    error(localize("Radius compensation mode is not supported."));
    return;
  }
}

// The same Manual NC grammar applies to production output and machine replay.
// Inspect a second, comment-free view. Never reconstruct unrelated NC words.
function splitWM100PassThrough(text) {
  var lines = [];
  var input = String(text);
  var start = 0;
  var inComment = false;
  var inTail = false;
  for (var i = 0; i <= input.length; ++i) {
    var c = input.charAt(i);
    if (!c || c == "\r" || c == "\n" || (c == "," && !inComment && !inTail)) {
      validate(!inComment, "V06-MANUAL 手动 NC 的括号注释未闭合或跨行。");
      var line = input.substring(start, i);
      if (line.trim()) {
        lines.push(line);
      }
      inTail = false;
      start = i + 1;
    } else if (!inTail) {
      if (c == "(") {
        validate(!inComment, "V06-MANUAL 手动 NC 不支持嵌套括号注释。");
        inComment = true;
      } else if (c == ")") {
        validate(inComment, "V06-MANUAL 手动 NC 中有多余的右括号。");
        inComment = false;
      } else if (!inComment && c == ";") {
        inTail = true;
      }
    }
  }
  return lines;
}

function checkWM100PassThrough(line) {
  var words = line.replace(/\([^()]*\)/g, " ").replace(/;.*/, "").trim().toUpperCase();
  var compact = words.replace(/\s/g, "");
  // Check both views so "M6(note)54" can't turn a separate M6 into M654.
  validate(!/M[+-]?0*6(?:\.0*)?(?![\d.])/.test(compact) &&
    !/M\s*[+-]?\s*(?:0\s*)*6(?:\.0*)?(?![\d.])/.test(words),
    "V06-MANUAL 禁止在手动 NC 中透传 M6/M06。请在下一道工序选择刀具，需要时使用 Fusion 的“强制换刀”。");
  validate(!/M[+-]?[#\[]/.test(compact),
    "V06-MANUAL 无法核对动态 M 指令。请使用明确的指令，换刀由 Fusion 工序安排。");
  // Pass-through bypasses the kernel motion/offset model. Only accept a known
  // non-motion block or a managed measurement. Check comments before folding spaces.
  if (!/M[+-]?0*654(?:\.0*)?(?![\d.])/.test(compact)) {
    validate(!compact || /^(?:N\d+)?(?:M0*(?:0|1|7|8|9|251|252)(?:\.0*)?)?$/.test(compact),
      "V06-MANUAL 未建模的手动 NC 会使机床仿真与出码不一致。仅支持注释、暂停、冷却和单独的 M654。请使用 Fusion 工序安排换刀和运动。");
    return {line:line};
  }
  var match = /^(?:N\s*\d+\s*)?(?:T\s*(\d+)\s*)?M\s*\+?0*654(?:\.0*)?(?:\s*T\s*(\d+))?$/.exec(words);
  validate(match && !(match[1] && match[2]),
    "V06-MANUAL 请将 M654 单独放在一行，最多指定一个刀号。");
  var scheduled = getWM100MeasurementTool();
  var requested = match[1] || match[2];
  validate(requested === undefined || Number(requested) == scheduled,
    "V06-MANUAL M654 指定了 T" + requested + "，当前计划刀具为 T" + scheduled + "。");
  return {line:line, measure:scheduled};
}

function onPassThrough(text) {
  // Check the entire entry before emitting its first block.
  var blocks = splitWM100PassThrough(text).map(checkWM100PassThrough);
  for (var i = 0; i < blocks.length; ++i) {
    if (blocks[i].measure !== undefined) {
      // Keep comments, including commas. The post owns the line number and explicit T word.
      var comments = blocks[i].line.match(/\([^()]*\)|;.*/g);
      requestWM100ToolMeasurement(blocks[i].measure, comments ? comments.join(" ") : "");
    } else {
      writeBlock(blocks[i].line);
    }
  }
}

function forceModals() {
  if (arguments.length == 0) { // reset all modal variables listed below
    if (typeof gMotionModal != "undefined") {
      gMotionModal.reset();
    }
    if (typeof gPlaneModal != "undefined") {
      gPlaneModal.reset();
    }
    if (typeof gAbsIncModal != "undefined") {
      gAbsIncModal.reset();
    }
    if (typeof gFeedModeModal != "undefined") {
      gFeedModeModal.reset();
    }
  } else {
    for (var i in arguments) {
      arguments[i].reset(); // only reset the modal variable passed to this function
    }
  }
}

/** Helper function to be able to use a default value for settings which do not exist. */
function getSetting(setting, defaultValue) {
  var result = defaultValue;
  var keys = setting.split(".");
  var obj = settings;
  for (var i in keys) {
    if (obj[keys[i]] != undefined) { // setting does exist
      result = obj[keys[i]];
      if (typeof [keys[i]] === "object") {
        obj = obj[keys[i]];
        continue;
      }
    } else { // setting does not exist, use default value
      if (defaultValue != undefined) {
        result = defaultValue;
      } else {
        error("Setting '" + keys[i] + "' has no default value and/or does not exist.");
        return undefined;
      }
    }
  }
  return result;
}

function getForwardDirection(_section) {
  var forward = undefined;
  var _optimizeType = settings.workPlaneMethod && settings.workPlaneMethod.optimizeType;
  if (_section.isMultiAxis()) {
    forward = _section.workPlane.forward;
  } else if (!getSetting("workPlaneMethod.useTiltedWorkplane", false) && machineConfiguration.isMultiAxisConfiguration()) {
    if (_optimizeType == undefined) {
      var saveRotation = getRotation();
      getWorkPlaneMachineABC(_section, true);
      forward = getRotation().forward;
      setRotation(saveRotation); // reset rotation
    } else {
      var abc = getWorkPlaneMachineABC(_section, false);
      var forceAdjustment = settings.workPlaneMethod.optimizeType == OPTIMIZE_TABLES || settings.workPlaneMethod.optimizeType == OPTIMIZE_BOTH;
      forward = machineConfiguration.getOptimizedDirection(_section.workPlane.forward, abc, false, forceAdjustment);
    }
  } else {
    forward = getRotation().forward;
  }
  return forward;
}

function getRetractParameters() {
  var _arguments = typeof arguments[0] === "object" ? arguments[0].axes : arguments;
  var singleLine = arguments[0].singleLine == undefined ? true : arguments[0].singleLine;
  var words = []; // store all retracted axes in an array
  var retractAxes = new Array(false, false, false);
  var method = getProperty("safePositionMethod", "undefined");
  if (method == "clearanceHeight") {
    if (!is3D()) {
      error(localize("Safe retract option 'Clearance Height' is only supported when all operations are along the setup Z-axis."));
    }
    return undefined;
  }
  validate(settings.retract, "Setting 'retract' is required but not defined.");
  validate(_arguments.length != 0, "No axis specified for getRetractParameters().");
  for (i in _arguments) {
    retractAxes[_arguments[i]] = true;
  }
  if ((retractAxes[0] || retractAxes[1]) && !state.retractedZ) { // retract Z first before moving to X/Y home
    error(localize("Retracting in X/Y is not possible without being retracted in Z."));
    return undefined;
  }
  // special conditions
  if (retractAxes[0] || retractAxes[1]) {
    method = getSetting("retract.methodXY", method);
  }
  if (retractAxes[2]) {
    method = getSetting("retract.methodZ", method);
  }
  // define home positions
  var useZeroValues = (settings.retract.useZeroValues && settings.retract.useZeroValues.indexOf(method) != -1);
  var _xHome = machineConfiguration.hasHomePositionX() && !useZeroValues ? machineConfiguration.getHomePositionX() : toPreciseUnit(0, MM);
  var _yHome = machineConfiguration.hasHomePositionY() && !useZeroValues ? machineConfiguration.getHomePositionY() : toPreciseUnit(0, MM);
  var _zHome = machineConfiguration.getRetractPlane() != 0 && !useZeroValues ? machineConfiguration.getRetractPlane() : toPreciseUnit(0, MM);
  for (var i = 0; i < _arguments.length; ++i) {
    switch (_arguments[i]) {
    case X:
      if (!state.retractedX) {
        words.push("X" + xyzFormat.format(_xHome));
        xOutput.reset();
        state.retractedX = true;
      }
      break;
    case Y:
      if (!state.retractedY) {
        words.push("Y" + xyzFormat.format(_yHome));
        yOutput.reset();
        state.retractedY = true;
      }
      break;
    case Z:
      if (!state.retractedZ) {
        words.push("Z" + xyzFormat.format(_zHome));
        zOutput.reset();
        state.retractedZ = true;
      }
      break;
    default:
      error(localize("Unsupported axis specified for getRetractParameters()."));
      return undefined;
    }
  }
  return {
    method     : method,
    retractAxes: retractAxes,
    words      : words,
    positions  : {
      x: retractAxes[0] ? _xHome : undefined,
      y: retractAxes[1] ? _yHome : undefined,
      z: retractAxes[2] ? _zHome : undefined},
    singleLine: singleLine};
}

/** Returns true when subprogram logic does exist into the post. */
function subprogramsAreSupported() {
  return typeof subprogramState != "undefined";
}

// Start of machine simulation connection move support
var debugSimulation = false; // enable to output debug information for connection move support in the NC program
var TCPON = "TCP ON";
var TCPOFF = "TCP OFF";
var TWPON = "TWP ON";
var TWPOFF = "TWP OFF";
var TOOLCHANGE = "TOOL CHANGE";
var RETRACTTOOLAXIS = "RETRACT TOOLAXIS";
var WORK = "WORK CS";
var MACHINE = "MACHINE CS";
var MIN = "MIN";
var MAX = "MAX";
var WARNING_NON_RANGE = [0, 1, 2];
var isTwpOn; // only used for debugging
var isTcpOn; // only used for debugging
/**
 * Helper function for connection moves in machine simulation.
 * @param {Object} parameters An object containing the desired options for machine simulation.
 * @note Available properties are:
 * @param {Number} x X axis position, alternatively use MIN or MAX to move to the axis limit
 * @param {Number} y Y axis position, alternatively use MIN or MAX to move to the axis limit
 * @param {Number} z Z axis position, alternatively use MIN or MAX to move to the axis limit
 * @param {Number} a A axis position (in radians)
 * @param {Number} b B axis position (in radians)
 * @param {Number} c C axis position (in radians)
 * @param {Number} feed desired feedrate, automatically set to high/current feedrate if not specified
 * @param {String} mode mode TCPON | TCPOFF | TWPON | TWPOFF | TOOLCHANGE | RETRACTTOOLAXIS
 * @param {String} coordinates WORK | MACHINE - if undefined, work coordinates will be used by default
 * @param {Number} eulerAngles the calculated Euler angles for the workplane
 * @example
  machineSimulation({a:abc.x, b:abc.y, c:abc.z, coordinates:MACHINE});
  machineSimulation({x:toPreciseUnit(200, MM), y:toPreciseUnit(200, MM), coordinates:MACHINE, mode:TOOLCHANGE});
*/
function machineSimulation(parameters) {
  if (revision < 50075 || skipBlocks) {
    return; // return when post kernel revision is lower than 50075 or when skipBlocks is enabled
  }
  getAxisLimit = function(axis, limit) {
    validate(limit == MIN || limit == MAX, subst(localize("Invalid argument \"%1\" passed to the machineSimulation function."), limit));
    var range = axis.getRange();
    if (range.isNonRange()) {
      var axisLetters = ["X", "Y", "Z"];
      var warningMessage = subst(localize("An attempt was made to move the \"%1\" axis to its MIN/MAX limits during machine simulation, but its range is set to \"unlimited\"." + EOL +
        "A limited range must be set for the \"%1\" axis in the machine definition, or these motions will not be shown in machine simulation."), axisLetters[axis.getCoordinate()]);
      warningOnce(warningMessage, WARNING_NON_RANGE[axis.getCoordinate()]);
      return undefined;
    }
    return limit == MIN ? range.minimum : range.maximum;
  };
  var x = (isNaN(parameters.x) && parameters.x) ? getAxisLimit(machineConfiguration.getAxisX(), parameters.x) : parameters.x;
  var y = (isNaN(parameters.y) && parameters.y) ? getAxisLimit(machineConfiguration.getAxisY(), parameters.y) : parameters.y;
  var z = (isNaN(parameters.z) && parameters.z) ? getAxisLimit(machineConfiguration.getAxisZ(), parameters.z) : parameters.z;
  var rotaryAxesErrorMessage = localize("Invalid argument for rotary axes passed to the machineSimulation function. Only numerical values are supported.");
  var a = (isNaN(parameters.a) && parameters.a) ? error(rotaryAxesErrorMessage) : parameters.a;
  var b = (isNaN(parameters.b) && parameters.b) ? error(rotaryAxesErrorMessage) : parameters.b;
  var c = (isNaN(parameters.c) && parameters.c) ? error(rotaryAxesErrorMessage) : parameters.c;
  var coordinates = parameters.coordinates;
  var eulerAngles = parameters.eulerAngles;
  var feed = parameters.feed;
  if (feed === undefined && typeof gMotionModal !== "undefined") {
    feed = gMotionModal.getCurrent() !== 0;
  }
  var mode  = parameters.mode;
  var performToolChange = mode == TOOLCHANGE;
  if (mode !== undefined && ![TCPON, TCPOFF, TWPON, TWPOFF, TOOLCHANGE, RETRACTTOOLAXIS].includes(mode)) {
    error(subst("Mode '%1' is not supported.", mode));
  }

  // mode takes precedence over TCP/TWP states
  var enableTCP = false;
  var enableTWP = false;
  if (mode === TCPON) {
    enableTCP = true;
  } else if (mode === TCPOFF) {
    enableTWP = typeof state !== "undefined" && state.twpIsActive;
  } else if (mode === TWPON) {
    enableTWP = true;
  } else if (mode === TWPOFF) {
    enableTCP = typeof state !== "undefined" && state.tcpIsActive;
  } else {
    enableTCP = typeof state !== "undefined" && state.tcpIsActive;
    enableTWP = typeof state !== "undefined" && state.twpIsActive;
  }
  var disableTCP = !enableTCP;
  var disableTWP = !enableTWP;
  // update TCP mode
  if (enableTCP) {
    simulation.setTWPModeOff();
    simulation.setTCPModeOn();
    isTwpOn = false;
    isTcpOn = true;
  }
  if (disableTCP) {
    simulation.setTCPModeOff();
    isTcpOn = false;
  }
  // update TWP mode
  if (enableTWP) {
    simulation.setTCPModeOff();
    if (settings.workPlaneMethod.eulerConvention == undefined) {
      simulation.setTWPModeAlignToCurrentPose();
    } else if (eulerAngles) {
      simulation.setTWPModeByEulerAngles(settings.workPlaneMethod.eulerConvention, eulerAngles.x, eulerAngles.y, eulerAngles.z);
    }
    isTwpOn = true;
    isTcpOn = false;
  }
  if (disableTWP) {
    simulation.setTWPModeOff();
    isTwpOn = false;
  }
  if (mode == RETRACTTOOLAXIS) {
    simulation.retractAlongToolAxisToLimit();
  }

  if (debugSimulation) {
    writeln("  DEBUG" + JSON.stringify(parameters));
    writeln("  DEBUG" + JSON.stringify({isTwpOn:isTwpOn, isTcpOn:isTcpOn, feed:feed}));
  }

  if (x !== undefined || y !== undefined || z !== undefined || a !== undefined || b !== undefined || c !== undefined) {
    if (x !== undefined) {simulation.setTargetX(x);}
    if (y !== undefined) {simulation.setTargetY(y);}
    if (z !== undefined) {simulation.setTargetZ(z);}
    if (a !== undefined) {simulation.setTargetA(a);}
    if (b !== undefined) {simulation.setTargetB(b);}
    if (c !== undefined) {simulation.setTargetC(c);}

    if (feed != undefined && feed) {
      simulation.setMotionToLinear();
      simulation.setFeedrate(typeof feed == "number" ? feed : feedOutput.getCurrent() == 0 ? highFeedrate : feedOutput.getCurrent());
    } else {
      simulation.setMotionToRapid();
    }

    if (coordinates != undefined && coordinates == MACHINE) {
      simulation.moveToTargetInMachineCoords();
    } else {
      simulation.moveToTargetInWorkCoords();
    }
  }
  if (performToolChange) {
    simulation.performToolChangeCycle();
    simulation.moveToTargetInMachineCoords();
  }
}
// <<<<< INCLUDED FROM include_files/commonFunctions.cpi
// >>>>> INCLUDED FROM include_files/defineWorkPlane.cpi
validate(settings.workPlaneMethod, "Setting 'workPlaneMethod' is required but not defined.");
function defineWorkPlane(_section, _setWorkPlane) {
  var abc = new Vector(0, 0, 0);
  if (settings.workPlaneMethod.forceMultiAxisIndexing || !is3D() || machineConfiguration.isMultiAxisConfiguration()) {
    if (isPolarModeActive()) {
      abc = getCurrentDirection();
    } else if (_section.isMultiAxis()) {
      forceWorkPlane();
      cancelTransformation();
      abc = _section.isOptimizedForMachine() ? _section.getInitialToolAxisABC() : _section.getGlobalInitialToolAxis();
    } else if (settings.workPlaneMethod.useTiltedWorkplane && settings.workPlaneMethod.eulerConvention != undefined) {
      if (settings.workPlaneMethod.eulerCalculationMethod == "machine" && machineConfiguration.isMultiAxisConfiguration()) {
        abc = machineConfiguration.getOrientation(getWorkPlaneMachineABC(_section, true)).getEuler2(settings.workPlaneMethod.eulerConvention);
      } else {
        abc = _section.workPlane.getEuler2(settings.workPlaneMethod.eulerConvention);
      }
    } else {
      abc = getWorkPlaneMachineABC(_section, true);
    }

    if (_setWorkPlane) {
      if (_section.isMultiAxis() || isPolarModeActive()) { // 4-5x simultaneous operations
        cancelWorkPlane();
        // if (_section.isOptimizedForMachine()) {
        if (false) {
          positionABC(abc, true);
        } else {
        setCurrentDirection(abc);
        }
      } else { // 3x and/or 3+2x operations
        setWorkPlane(abc);
      }
    }
  } else {
    var remaining = _section.workPlane;
    if (!isSameDirection(remaining.forward, new Vector(0, 0, 1))) {
      error(localize("Tool orientation is not supported."));
      return abc;
    }
    setRotation(remaining);
  }
  tcp.isSupportedByOperation = isTCPSupportedByOperation(_section);
  return abc;
}

function isTCPSupportedByOperation(_section) {
  var _tcp = _section.getOptimizedTCPMode() == OPTIMIZE_NONE;
  if (!_section.isMultiAxis() && (settings.workPlaneMethod.useTiltedWorkplane ||
    isSameDirection(machineConfiguration.getSpindleAxis(), getForwardDirection(_section)) ||
    settings.workPlaneMethod.optimizeType == OPTIMIZE_HEADS ||
    settings.workPlaneMethod.optimizeType == OPTIMIZE_TABLES ||
    settings.workPlaneMethod.optimizeType == OPTIMIZE_BOTH)) {
    _tcp = false;
  }
  return _tcp;
}
// <<<<< INCLUDED FROM include_files/defineWorkPlane.cpi
// >>>>> INCLUDED FROM include_files/getWorkPlaneMachineABC.cpi
validate(settings.machineAngles, "Setting 'machineAngles' is required but not defined.");
function getWorkPlaneMachineABC(_section, rotate) {
  var currentABC = isFirstSection() ? new Vector(0, 0, 0) : getCurrentABC();
  var machineWorkPlane = wm100WorkToMachine.multiply(_section.workPlane);
  // Solve the transformed plane directly in machine coordinates. The section still
  // describes the CAM plane in the original work coordinate system.
  var abc = machineConfiguration.getABCByPreference(machineWorkPlane, currentABC,
    settings.machineAngles.controllingAxis, settings.machineAngles.type, settings.machineAngles.options);
  if (!machineConfiguration.isABCSupported(abc) ||
      !isSameDirection(machineConfiguration.getDirection(abc), machineWorkPlane.forward)) {
    error(localize("Orientation not supported."));
  }
  if (rotate) {
    if (settings.workPlaneMethod.optimizeType == undefined || settings.workPlaneMethod.useTiltedWorkplane) { // legacy
      var useTCP = false;
      var R = machineConfiguration.getRemainingOrientation(abc, _section.workPlane);
      setRotation(useTCP ? _section.workPlane : R);
    } else {
      if (!_section.isOptimizedForMachine()) {
        machineConfiguration.setToolLength(getSetting("workPlaneMethod.compensateToolLength", false) ? getBodyLength(_section.getTool()) : 0); // define the tool length for head adjustments
        _section.optimize3DPositionsByMachine(machineConfiguration, abc, settings.workPlaneMethod.optimizeType);
      }
    }
  }
  return abc;
}
// <<<<< INCLUDED FROM include_files/getWorkPlaneMachineABC.cpi
// >>>>> INCLUDED FROM include_files/positionABC.cpi
function positionABC(abc, force) {
  if (!machineConfiguration.isMultiAxisConfiguration()) {
    error("Function 'positionABC' can only be used with multi-axis machine configurations.");
  }
  if (typeof unwindABC == "function") {
    unwindABC(abc);
  }
  if (force) {
    forceABC();
  }
  var a = aOutput.format(abc.x);
  var b = bOutput.format(abc.y);
  var c = cOutput.format(abc.z);
  if (a || b || c) {
    writeRetract(Z);
    if (getSetting("retract.homeXY.onIndexing", false)) {
      writeRetract(settings.retract.homeXY.onIndexing);
    }
    onCommand(COMMAND_UNLOCK_MULTI_AXIS);
    gMotionModal.reset();
    writeBlock(gMotionModal.format(0), a, b, c);
    setCurrentABC(abc); // required for machine simulation
    machineSimulation({a:abc.x, b:abc.y, c:abc.z, coordinates:MACHINE});
  }
}
// <<<<< INCLUDED FROM include_files/positionABC.cpi
// >>>>> INCLUDED FROM include_files/writeWCS.cpi
function writeWCS(section, wcsIsRequired) {
  if (section.workOffset != currentWorkOffset) {
    if (getSetting("workPlaneMethod.cancelTiltFirst", false) && wcsIsRequired) {
      cancelWorkPlane();
    }
    if (typeof forceWorkPlane == "function" && wcsIsRequired) {
      forceWorkPlane();
    }
    writeStartBlocks(wcsIsRequired, function () {
      writeBlock(section.wcs);
    });
    currentWorkOffset = section.workOffset;
  }
}
// <<<<< INCLUDED FROM include_files/writeWCS.cpi
// >>>>> INCLUDED FROM include_files/writeToolCall.cpi
function writeToolCall(tool, insertToolCall) {
  if (!isFirstSection()) {
    writeStartBlocks(!getProperty("safeStartAllOperations") && insertToolCall, function () {
      writeRetract(Z); // write optional Z retract before tool change if safeStartAllOperations is enabled
    });
  }
  writeStartBlocks(insertToolCall, function () {
    writeRetract(Z);
    if (getSetting("retract.homeXY.onToolChange", false)) {
      writeRetract(settings.retract.homeXY.onToolChange);
    }
    if (!isFirstSection() && insertToolCall) {
      if (typeof forceWorkPlane == "function") {
        forceWorkPlane();
      }
      onCommand(COMMAND_COOLANT_OFF); // turn off coolant on tool change
      if (typeof disableLengthCompensation == "function") {
        disableLengthCompensation(false);
      }
    }

    if (tool.manualToolChange) {
      onCommand(COMMAND_STOP);
      writeComment("MANUAL TOOL CHANGE TO T" + toolFormat.format(tool.number));
    } else {
      if (!isFirstSection() && getProperty("optionalStop") && insertToolCall) {
        onCommand(COMMAND_OPTIONAL_STOP);
      }
      onCommand(COMMAND_LOAD_TOOL);
    }
  });
  if (typeof forceModals == "function" && (insertToolCall || getProperty("safeStartAllOperations"))) {
    forceModals();
  }
}
// <<<<< INCLUDED FROM include_files/writeToolCall.cpi

var wm100ReplayPath;
var wm100ReplayTool;
var wm100ReplayProbe = {};
var wm100ReplayPark = 8.9;
var wm100ReplayPocketDepth = -58.1;
var wm100ReplaySetterX = 8.6;
var wm100ReplaySetterY = -184.5;
var wm100ReplaySetterA = 90;
// T1 and T5 were observed at -126.3 and -34.3. Other pockets use the inferred 23 mm pitch.
var wm100ReplayPocketX = [-126.3, -103.3, -80.3, -57.3, -34.3, -11.3];
var wm100ReplayFormat = createFormat({decimals:6});

function getWM100ProbeReplayPositions(gaugeLength, referenceGaugeLength) {
  // A longer assembly reaches the same setter position with the spindle higher.
  var delta = gaugeLength - referenceGaugeLength;
  return {approach:delta, coarse:-4.933 + delta, backoff:-2.393 + delta, fine:-4.448833 + delta};
}

function rejectWM100ToolReplay(reason) {
  error("V06-PROBE 无法完整回放换刀与对刀，已中止机床仿真。 " + reason);
  return false;
}

function prepareWM100ToolReplay() {
  if (getNumberOfSections() == 0) {
    return false;
  }
  if (getProperty("safeStartAllOperations", false)) {
    return rejectWM100ToolReplay("A fixed tool change sequence is required.");
  }

  var reference = getProperty("wm100ProbeReferenceGaugeMm");
  if (!isFinite(reference) || reference <= 0) {
    return rejectWM100ToolReplay("Set a positive WM-100 probe reference gauge length.");
  }
  var z = machineConfiguration.getAxisZ().getRange();
  var x = machineConfiguration.getAxisX().getRange();
  var y = machineConfiguration.getAxisY().getRange();
  var a = machineConfiguration.getAxisByCoordinate(0).getRange();
  var c = machineConfiguration.getAxisByCoordinate(2).getRange();
  var replayTravelOk = !z.isNonRange() && z.isWithin(wm100ReplayPark) && z.isWithin(wm100ReplayPocketDepth) &&
    !x.isNonRange() && x.isWithin(wm100ReplaySetterX) && x.isWithin(0) &&
    !y.isNonRange() && y.isWithin(wm100ReplaySetterY) && y.isWithin(0) &&
    !a.isNonRange() && a.isWithin(toRad(wm100ReplaySetterA)) && a.isWithin(0) &&
    (c.isNonRange() || c.isWithin(0));
  if (!replayTravelOk) {
    return rejectWM100ToolReplay("The replay home, park, or setter position is outside the configured travel.");
  }

  var probes = {};
  for (var i = 0; i < getNumberOfSections(); ++i) {
    var section = getSection(i);
    var sectionTool = section.getTool();
    var number = sectionTool.number;
    var label = "T" + number;
    if (section.isOptional()) {
      return rejectWM100ToolReplay("The program contains an optional operation.");
    }
    if (sectionTool.manualToolChange || Math.floor(number) != number || number < 1 || number > wm100ReplayPocketX.length) {
      return rejectWM100ToolReplay("An automatic magazine pocket is required for " + label + ".");
    }
    if (!x.isWithin(wm100ReplayPocketX[number - 1])) {
      return rejectWM100ToolReplay("The magazine pocket for " + label + " is outside X travel.");
    }
    // The post kernel can return the exposed cutter length alone when the holder is missing.
    if (!(sectionTool.getHolderLength() > 0)) {
      return rejectWM100ToolReplay("Define the Fusion holder for " + label + ".");
    }
    var gauge = sectionTool.getAssemblyGaugeLength();
    if (!isFinite(gauge) || gauge <= 0) {
      return rejectWM100ToolReplay("Missing Fusion assembly gauge length for " + label + ".");
    }
    var positions = getWM100ProbeReplayPositions(gauge, reference);
    if (!(z.isWithin(positions.coarse) && z.isWithin(positions.fine) && z.isWithin(positions.backoff) &&
      z.isWithin(positions.approach) && positions.approach < wm100ReplayPark)) {
      return rejectWM100ToolReplay("Probe replay for " + label + " exceeds Z travel or has no descent from the replay park.");
    }
    if (probes[number] && Math.abs(probes[number].gauge - gauge) >= 0.000001) {
      return rejectWM100ToolReplay("Conflicting assembly gauge lengths for " + label + ".");
    }
    positions.gauge = gauge;
    probes[number] = positions;
  }

  var initial = getProperty("wm100InitialSpindle", "unknown");
  var target = getSection(0).getTool().number;
  if (initial == "unknown") {
    warning("V06-START 主轴初始刀号未知。首刀仅回放对刀，未核验首次取还刀。请在机床后处理属性中指定实际装刀。");
  } else if (initial == "empty") {
    wm100InitialTool = 0;
  } else if (initial == "first") {
    wm100InitialTool = target;
  } else {
    validate(/^T[1-6]$/.test(initial), "V06-START 无效的主轴初始刀号。");
    wm100InitialTool = Number(initial.substring(1));
    validate(x.isWithin(wm100ReplayPocketX[wm100InitialTool - 1]), "V06-START 初始刀位超出 X 行程。");
    if (wm100InitialTool != target) {
      // A tool change binds the current CAM section. It cannot select an arbitrary old tool.
      warning("V06-START 初始 T" + wm100InitialTool + " 还刀仅核对机床运动，未绑定旧刀和刀柄实体。首次还刀的刀具碰撞未验证。");
    }
  }
  if (getProperty("safePositionMethod") != "G28") {
    warning("V06-PARK 换刀前按所选退刀策略仿真。控制器接手后的回零为估计，未实测该起点。");
  }
  wm100ReplayProbe = probes;
  wm100ReplayPath = FileSystem.replaceExtension(getOutputPath(), "SIM-ONLY.txt");
  writeln("%");
  writeComment("SIMULATION REPLAY SELECTED - SEE THE COMPANION SIM-ONLY.txt FILE");
  writeln("M30");
  writeln("%");
  redirectToFile(wm100ReplayPath + ".partial");
  return true;
}

function writeWM100ReplayMove(axis, target, feed) {
  gMotionModal.reset();
  writeBlock(gFormat.format(53), gMotionModal.format(feed ? 1 : 0), axis.toUpperCase() + wm100ReplayFormat.format(target),
    feed ? "F" + fpmFormat.format(feed) : "");
  var move = {coordinates:MACHINE, feed:feed || 0};
  move[axis] = axis == "a" || axis == "c" ? toRad(target) : target;
  machineSimulation(move);
}

function writeWM100ReplayPocket(number, incomingTool, openHere) {
  writeComment((incomingTool ? "REPLAY PICK UP T" : "REPLAY RETURN T") + number +
    (number == 1 || number == 5 ? "" : " - POCKET X ESTIMATED"));
  writeWM100ReplayMove("x", wm100ReplayPocketX[number - 1], 4500);
  if (openHere) {
    replayWM100Magazine(true);
  }
  writeWM100ReplayMove("z", -10, 4500);
  writeWM100ReplayMove("z", -20, 2500);
  writeWM100ReplayMove("z", wm100ReplayPocketDepth, 700);
  onDwell(incomingTool ? 5.43 : 5.47);
  if (incomingTool) {
    writeToolBlock("T" + toolFormat.format(number), mFormat.format(6));
  }
  writeWM100ReplayMove("z", -20, 700);
  writeWM100ReplayMove("z", wm100ReplayPark, 6000);
}

function writeWM100ToolActionPark() {
  writeBlock(gAbsIncModal.format(90), "G53 G00 Z8.0");
  machineSimulation({z:8, coordinates:MACHINE, feed:0});
}

// A measurement has a single scheduling point. Only its representation depends on the output.
// Never add a probe move to simulation without a corresponding M654 in the machine program.
function writeWM100MeasuredTool(number, loadTool, comments) {
  validate(number >= 1 && number <= wm100ReplayPocketX.length && Math.floor(number) == number,
    "V06-PROBE 无法安排 T" + number + " 的自动对刀，请检查刀位。");
  if (getSimulationStreamPath()) {
    validate(wm100ReplayEnabled && wm100ReplayProbe[number] && (loadTool || wm100ReplayTool == number),
      "V06-PROBE 无法确认 T" + number + " 的仿真对刀状态。");
    writeComment("REPLAY BEGIN " + (loadTool ? "M06 " : "") + "M654 T" + number);
    writeWM100ToolReplay(number);
    writeComment("REPLAY END T" + number);
  } else {
    var toolWord = "T" + toolFormat.format(number);
    if (loadTool) {
      writeToolBlock(toolWord, mFormat.format(6));
    }
    writeBlock(mFormat.format(654), toolWord, comments || "");
  }
}

function getWM100MeasurementTool() {
  validate(!wm100SectionActive && getNumberOfSections() > 0,
    "V06-MANUAL 请在有已知刀具的工序之间安排对刀。");
  if (wm100LastScheduledTool === undefined) {
    var first = getSection(0).getTool();
    validate(!first.manualToolChange, "V06-PROBE 手动装刀无法匹配首刀自动对刀。");
    return first.number;
  }
  validate(wm100LastScheduledTool !== null && !optionalSection,
    "V06-PROBE 无法确认手动装刀或可选工序后的在用刀具。");
  return wm100LastScheduledTool;
}

function requestWM100ToolMeasurement(requestedNumber, comments) {
  var number = getWM100MeasurementTool();
  validate(requestedNumber === undefined || requestedNumber == number,
    "V06-PROBE M654 指定了 T" + requestedNumber + "，当前计划刀具为 T" + number + "。");
  if (wm100LastScheduledTool === undefined) {
    wm100PendingToolMeasurements.push(comments || "");
    return;
  }

  // Share the NC withdrawal before entering the controller measurement cycle.
  validate(getProperty("safePositionMethod") != "clearanceHeight",
    "V06-PROBE 独立对刀需要机床坐标退刀。");
  onCommand(COMMAND_COOLANT_OFF);
  onCommand(COMMAND_STOP_SPINDLE);
  cancelWorkPlane(true);
  setWM100FeedMode(FEED_PER_MINUTE);
  writeRetract(Z);
  writeWM100MeasuredTool(number, false, comments);
  writeWM100ToolActionPark();
  forceSpindleSpeed = true;
  forceWorkPlane();
  forceAny();
}

// V06 刀库展开-UV驱动. Linear spans 0-9 and 9-20. Preserve every 1/8 step from 20 to 40.
// Columns: step, U mm, V relative to U mm, lid (-X), B, C, A/B, D/B (degrees).
// Positions use the saved folded model as zero. No cutting axes or NC words here.
var wm100MagazineFrames1214 = [
  [0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
  [9.0,-60.75,0.0,-55.0,0.0,0.0,0.0,0.0],
  [20.0,-135.0,0.0,-55.0,0.0,0.0,0.0,0.0],
  [20.125,-135.021811034,-0.533821324,-54.88125,-0.175993798,-0.429697783,1.25965426,0.917766365],
  [20.25,-135.043622068,-1.067642648,-54.7625,-0.370487789,-0.854572518,2.482510594,1.827375618],
  [20.375,-135.065433102,-1.601463972,-54.64375,-0.579967692,-1.274392458,3.67189274,2.728151402],
  [20.5,-135.087244136,-2.135285296,-54.525,-0.801650935,-1.689049531,4.830680775,3.619709959],
  [20.625,-135.10905517,-2.66910662,-54.40625,-1.033310738,-2.098519139,5.961383532,4.501868872],
  [20.75,-135.130866204,-3.202927945,-54.2875,-1.273147884,-2.502832966,7.066198309,5.374584786],
  [20.875,-135.152677238,-3.736749269,-54.16875,-1.519695961,-2.902060374,8.14705987,6.237910374],
  [21.0,-135.174488272,-4.270570593,-54.05,-1.771750419,-3.296295542,9.20568066,7.091964258],
  [21.125,-135.196299306,-4.804391917,-53.93125,-2.028314795,-3.685648518,10.243583864,7.936909798],
  [21.25,-135.21811034,-5.338213241,-53.8125,-2.288559504,-4.070238948,11.262130702,8.772940021],
  [21.375,-135.239921374,-5.872034565,-53.69375,-2.551789909,-4.450191682,12.262543055,9.600266853],
  [21.5,-135.261732408,-6.405855889,-53.575,-2.81742135,-4.825633676,13.245922315,10.419113398],
  [21.625,-135.283543442,-6.939677213,-53.45625,-3.08495943,-5.196691838,14.213265178,11.229708397],
  [21.75,-135.305354476,-7.473498537,-53.3375,-3.353984324,-5.563491523,15.165476924,12.032282255],
  [21.875,-135.32716551,-8.007319861,-53.21875,-3.624138184,-5.926155507,16.103382664,12.827064205],
  [22.0,-135.348976544,-8.541141185,-53.1,-3.895114968,-6.284803303,17.027736895,13.614280311],
  [22.125,-135.370787578,-9.074962509,-52.98125,-4.166652157,-6.63955072,17.939231664,14.394152067],
  [22.25,-135.392598612,-9.608783834,-52.8625,-4.438523976,-6.990509603,18.838503577,15.166895456],
  [22.375,-135.414409646,-10.142605158,-52.74375,-4.710535804,-7.337787697,19.726139836,15.932720334],
  [22.5,-135.43622068,-10.676426482,-52.625,-4.982519549,-7.681488606,20.602683469,16.691830053],
  [22.625,-135.458031714,-11.210247806,-52.50625,-5.254329796,-8.021711816,21.468637877,17.444421273],
  [22.75,-135.479842748,-11.74406913,-52.3875,-5.525840578,-8.358552762,22.3244708,18.190683892],
  [22.875,-135.501653782,-12.277890454,-52.26875,-5.796942664,-8.692102931,23.170617788,18.930801084],
  [23.0,-135.523464816,-12.811711778,-52.15,-6.067541276,-9.022449983,24.00748526,19.664949397],
  [23.125,-135.54527585,-13.345533102,-52.03125,-6.337554143,-9.349677883,24.835453195,20.3932989],
  [23.25,-135.567086884,-13.879354426,-51.9125,-6.606909848,-9.673867048,25.654877515,21.116013369],
  [23.375,-135.588897918,-14.41317575,-51.79375,-6.875546423,-9.995094486,26.466092202,21.833250488],
  [23.5,-135.610708952,-14.946997074,-51.675,-7.143410133,-10.31343395,27.269411182,22.54516207],
  [23.625,-135.632519986,-15.480818398,-51.55625,-7.41045444,-10.628956076,28.065130004,23.251894281],
  [23.75,-135.65433102,-16.014639723,-51.4375,-7.676639107,-10.941728526,28.853527351,23.953587869],
  [23.875,-135.676142054,-16.548461047,-51.31875,-7.941929418,-11.251816127,29.634866385,24.650378388],
  [24.0,-135.697953088,-17.082282371,-51.2,-8.206295507,-11.559281,30.409395968,25.342396428],
  [24.125,-135.719764122,-17.616103695,-51.08125,-8.469711774,-11.864182687,31.177351755,26.029767828],
  [24.25,-135.741575156,-18.149925019,-50.9625,-8.732156373,-12.166578273,31.93895719,26.712613891],
  [24.375,-135.76338619,-18.683746343,-50.84375,-8.993610766,-12.466522502,32.694424398,27.391051589],
  [24.5,-135.785197224,-19.217567667,-50.725,-9.254059333,-12.764067881,33.44395501,28.06519376],
  [24.625,-135.807008258,-19.751388991,-50.60625,-9.513489029,-13.05926479,34.187740896,28.735149297],
  [24.75,-135.828819292,-20.285210315,-50.4875,-9.771889083,-13.352161578,34.925964847,29.40102333],
  [24.875,-135.850630326,-20.819031639,-50.36875,-10.029250729,-13.642804655,35.658801192,30.062917398],
  [25.0,-135.87244136,-21.352852963,-50.25,-10.285566976,-13.93123858,36.386416363,30.720929616],
  [25.125,-135.894252394,-21.886674287,-50.13125,-10.540832398,-14.217506147,37.108969414,31.375154827],
  [25.25,-135.916063428,-22.420495612,-50.0125,-10.795042952,-14.501648458,37.826612498,32.02568476],
  [25.375,-135.937874462,-22.954316936,-49.89375,-11.04819581,-14.783705005,38.539491302,32.672608165],
  [25.5,-135.959685496,-23.48813826,-49.775,-11.300289221,-15.063713732,39.247745454,33.316010949],
  [25.625,-135.98149653,-24.021959584,-49.65625,-11.551322378,-15.341711106,39.951508893,33.95597631],
  [25.75,-136.003307564,-24.555780908,-49.5375,-11.801295302,-15.617732177,40.650910213,34.592584853],
  [25.875,-136.025118598,-25.089602232,-49.41875,-12.050208745,-15.891810638,41.346072983,35.225914708],
  [26.0,-136.046929632,-25.623423556,-49.3,-12.298064091,-16.163978882,42.037116039,35.856041643],
  [26.125,-136.068740666,-26.15724488,-49.18125,-12.54486328,-16.434268049,42.724153761,36.483039165],
  [26.25,-136.0905517,-26.691066204,-49.0625,-12.790608733,-16.70270808,43.407296327,37.10697862],
  [26.375,-136.112362734,-27.224887528,-48.94375,-13.035303285,-16.969327766,44.086649946,37.727929291],
  [26.5,-136.134173768,-27.758708852,-48.825,-13.278950126,-17.234154782,44.762317085,38.345958483],
  [26.625,-136.155984802,-28.292530176,-48.70625,-13.52155275,-17.497215742,45.434396669,38.961131615],
  [26.75,-136.177795836,-28.826351501,-48.5875,-13.763114907,-17.758536225,46.102984275,39.573512295],
  [26.875,-136.19960687,-29.360172825,-48.46875,-14.003640558,-18.018140823,46.768172315,40.183162401],
  [27.0,-136.221417904,-29.893994149,-48.35,-14.243133837,-18.276053168,47.4300502,40.790142155],
  [27.125,-136.243228938,-30.427815473,-48.23125,-14.48159902,-18.532295971,48.088704498,41.394510194],
  [27.25,-136.265039972,-30.961636797,-48.1125,-14.719040486,-18.786891047,48.744219086,41.996323633],
  [27.375,-136.286851006,-31.495458121,-47.99375,-14.955462697,-19.039859351,49.396675287,42.595638135],
  [27.5,-136.30866204,-32.029279445,-47.875,-15.190870165,-19.291220999,50.046151999,43.192507968],
  [27.625,-136.330473074,-32.563100769,-47.75625,-15.425267435,-19.5409953,50.692725822,43.786986064],
  [27.75,-136.352284108,-33.096922093,-47.6375,-15.658659059,-19.789200778,51.336471169,44.379124077],
  [27.875,-136.374095142,-33.630743417,-47.51875,-15.89104958,-20.035855193,51.977460384,44.968972434],
  [28.0,-136.395906176,-34.164564741,-47.4,-16.122443513,-20.280975568,52.615763837,45.556580386],
  [28.125,-136.41771721,-34.698386065,-47.28125,-16.352845329,-20.524578207,53.251450028,46.141996059],
  [28.25,-136.439528244,-35.23220739,-47.1625,-16.582259444,-20.766678712,53.884585677,46.7252665],
  [28.375,-136.461339278,-35.766028714,-47.04375,-16.8106902,-21.007292006,54.515235814,47.306437721],
  [28.5,-136.483150312,-36.299850038,-46.925,-17.038141861,-21.246432347,55.143463862,47.885554742],
  [28.625,-136.504961346,-36.833671362,-46.80625,-17.264618594,-21.484113347,55.769331715,48.462661635],
  [28.75,-136.52677238,-37.367492686,-46.6875,-17.490124464,-21.720347983,56.392899816,49.03780156],
  [28.875,-136.548583414,-37.90131401,-46.56875,-17.714663424,-21.955148614,57.01422723,49.611016807],
  [29.0,-136.570394448,-38.435135334,-46.45,-17.938239308,-22.188526997,57.633371707,50.182348831],
  [29.125,-136.592205482,-38.968956658,-46.33125,-18.160855819,-22.420494293,58.250389757,50.751838286],
  [29.25,-136.614016516,-39.502777982,-46.2125,-18.382516527,-22.651061084,58.865336704,51.319525064],
  [29.375,-136.63582755,-40.036599306,-46.09375,-18.603224859,-22.880237381,59.478266751,51.885448322],
  [29.5,-136.657638584,-40.57042063,-45.975,-18.822984096,-23.108032637,60.089233039,52.449646521],
  [29.625,-136.679449618,-41.104241954,-45.85625,-19.041797365,-23.334455753,60.698287696,53.01215745],
  [29.75,-136.701260652,-41.638063279,-45.7375,-19.259667635,-23.55951509,61.3054819,53.573018261],
  [29.875,-136.723071686,-42.171884603,-45.61875,-19.476597712,-23.783218472,61.910865921,54.132265496],
  [30.0,-136.74488272,-42.705705927,-45.5,-19.692590234,-24.0055732,62.514489177,54.689935117],
  [30.125,-136.766693754,-43.239527251,-45.38125,-19.90764767,-24.226586054,63.116400278,55.24606253],
  [30.25,-136.788504788,-43.773348575,-45.2625,-20.12177231,-24.4462633,63.716647078,55.800682617],
  [30.375,-136.810315822,-44.307169899,-45.14375,-20.334966269,-24.664610697,64.315276711,56.353829756],
  [30.5,-136.832126856,-44.840991223,-45.025,-20.547231477,-24.881633498,64.912335645,56.905537853],
  [30.625,-136.85393789,-45.374812547,-44.90625,-20.758569679,-25.097336462,65.507869717,57.455840363],
  [30.75,-136.875748924,-45.908633871,-44.7875,-20.968982431,-25.311723848,66.101924177,58.004770314],
  [30.875,-136.897559958,-46.442455195,-44.66875,-21.1784711,-25.524799425,66.69454373,58.552360333],
  [31.0,-136.919370992,-46.976276519,-44.55,-21.387036857,-25.736566475,67.285772573,59.09864267],
  [31.125,-136.941182026,-47.510097843,-44.43125,-21.594680675,-25.947027788,67.875654438,59.643649218],
  [31.25,-136.96299306,-48.043919168,-44.3125,-21.80140333,-26.156185675,68.464232625,60.187411541],
  [31.375,-136.984804094,-48.577740492,-44.19375,-22.007205395,-26.364041958,69.051550044,60.72996089],
  [31.5,-137.006615128,-49.111561816,-44.075,-22.212087241,-26.570597979,69.637649251,61.271328233],
  [31.625,-137.028426162,-49.64538314,-43.95625,-22.416049032,-26.775854596,70.222572483,61.81154427],
  [31.75,-137.050237196,-50.179204464,-43.8375,-22.619090724,-26.979812182,70.806361699,62.350639462],
  [31.875,-137.07204823,-50.713025788,-43.71875,-22.821212063,-27.182470629,71.389058612,62.888644046],
  [32.0,-137.093859264,-51.246847112,-43.6,-23.022412585,-27.383829344,71.970704729,63.425588063],
  [32.125,-137.115670298,-51.780668436,-43.48125,-23.222691611,-27.583887245,72.551341382,63.961501377],
  [32.25,-137.137481332,-52.31448976,-43.3625,-23.42204825,-27.782642764,73.131009773,64.496413696],
  [32.375,-137.159292366,-52.848311084,-43.24375,-23.620481391,-27.980093842,73.709751002,65.030354597],
  [32.5,-137.1811034,-53.382132408,-43.125,-23.81798971,-28.176237925,74.287606107,65.563353549],
  [32.625,-137.202914434,-53.915953732,-43.00625,-24.014571661,-28.371071963,74.864616105,66.095439931],
  [32.75,-137.224725468,-54.449775057,-42.8875,-24.210225481,-28.564592406,75.440822024,66.626643057],
  [32.875,-137.246536502,-54.983596381,-42.76875,-24.404949185,-28.756795198,76.016264942,67.156992202],
  [33.0,-137.268347536,-55.517417705,-42.65,-24.598740569,-28.947675774,76.590986031,67.686516623],
  [33.125,-137.29015857,-56.051239029,-42.53125,-24.791597207,-29.137229055,77.165026591,68.215245579],
  [33.25,-137.311969604,-56.585060353,-42.4125,-24.983516452,-29.325449444,77.738428093,68.743208366],
  [33.375,-137.333780638,-57.118881677,-42.29375,-25.174495437,-29.512330818,78.31123222,69.27043433],
  [33.5,-137.355591672,-57.652703001,-42.175,-25.364531075,-29.697866521,78.883480912,69.796952901],
  [33.625,-137.377402706,-58.186524325,-42.05625,-25.553620058,-29.882049364,79.455216406,70.322793616],
  [33.75,-137.39921374,-58.720345649,-41.9375,-25.741758862,-30.06487161,80.026481284,70.847986149],
  [33.875,-137.421024774,-59.254166973,-41.81875,-25.928943746,-30.246324973,80.597318522,71.372560334],
  [34.0,-137.442835808,-59.787988297,-41.7,-26.115170755,-30.426400607,81.167771534,71.8965462],
  [34.125,-137.464646842,-60.321809622,-41.58125,-26.300435726,-30.605089101,81.737884227,72.419973997],
  [34.25,-137.486457876,-60.855630946,-41.4625,-26.484734285,-30.78238047,82.307701053,72.94287423],
  [34.375,-137.50826891,-61.38945227,-41.34375,-26.668061858,-30.958264145,82.877267061,73.465277691],
  [34.5,-137.530079944,-61.923273594,-41.225,-26.850413673,-31.132728969,83.446627962,73.987215493],
  [34.625,-137.551890978,-62.457094918,-41.10625,-27.031784768,-31.305763182,84.01583018,74.508719106],
  [34.75,-137.573702012,-62.990916242,-40.9875,-27.212169994,-31.477354422,84.584920925,75.029820395],
  [34.875,-137.595513046,-63.524737566,-40.86875,-27.39156403,-31.647489703,85.153948253,75.550551658],
  [35.0,-137.61732408,-64.05855889,-40.75,-27.569961387,-31.81615542,85.722961142,76.070945671],
  [35.125,-137.639135114,-64.592380214,-40.63125,-27.747356424,-31.98333733,86.292009562,76.591035728],
  [35.25,-137.660946148,-65.126201538,-40.5125,-27.923743355,-32.149020547,86.861144557,77.110855689],
  [35.375,-137.682757182,-65.660022862,-40.39375,-28.099116273,-32.313189536,87.430418328,77.630440029],
  [35.5,-137.704568216,-66.193844186,-40.275,-28.273469157,-32.4758281,87.999884322,78.149823891],
  [35.625,-137.72637925,-66.727665511,-40.15625,-28.446795899,-32.636919375,88.569597327,78.66904314],
  [35.75,-137.748190284,-67.261486835,-40.0375,-28.619090324,-32.796445823,89.139613572,79.188134421],
  [35.875,-137.770001318,-67.795308159,-39.91875,-28.790346213,-32.954389222,89.709990835,79.707135226],
  [36.0,-137.791812352,-68.329129483,-39.8,-28.960557337,-33.110730667,90.280788559,80.226083955],
  [36.125,-137.813623386,-68.862950807,-39.68125,-29.129717482,-33.265450558,90.852067976,80.745019993],
  [36.25,-137.83543442,-69.396772131,-39.5625,-29.297820495,-33.418528599,91.423892235,81.263983783],
  [36.375,-137.857245454,-69.930593455,-39.44375,-29.464860318,-33.569943798,91.996326551,81.783016912],
  [36.5,-137.879056488,-70.464414779,-39.325,-29.630831041,-33.719674467,92.569438353,82.302162197],
  [36.625,-137.900867522,-70.998236103,-39.20625,-29.795726953,-33.867698219,93.143297452,82.821463784],
  [36.75,-137.922678556,-71.532057427,-39.0875,-29.959542604,-34.013991979,93.71797622,83.340967247],
  [36.875,-137.94448959,-72.065878751,-38.96875,-30.122272872,-34.158531989,94.293549779,83.860719704],
  [37.0,-137.966300624,-72.599700075,-38.85,-30.283913043,-34.301293818,94.870096216,84.380769936],
  [37.125,-137.988111658,-73.1335214,-38.73125,-30.4444589,-34.442252381,95.447696807,84.901168518],
  [37.25,-138.009922692,-73.667342724,-38.6125,-30.603906819,-34.581381956,96.026436266,85.421967966],
  [37.375,-138.031733726,-74.201164048,-38.49375,-30.762253885,-34.718656213,96.606403014,85.943222885],
  [37.5,-138.05354476,-74.734985372,-38.375,-30.91949802,-34.854048246,97.187689474,86.464990149],
  [37.625,-138.075355794,-75.268806696,-38.25625,-31.075638129,-34.987530613,97.770392396,86.987329079],
  [37.75,-138.097166828,-75.80262802,-38.1375,-31.23067426,-35.119075389,98.354613206,87.510301651],
  [37.875,-138.118977862,-76.336449344,-38.01875,-31.384607797,-35.248654226,98.940458397,88.03397272],
  [38.0,-138.140788896,-76.870270668,-37.9,-31.537441672,-35.376238424,99.528039959,88.558410266],
  [38.125,-138.16259993,-77.404091992,-37.78125,-31.689180603,-35.501799023,100.117475848,89.083685666],
  [38.25,-138.184410964,-77.937913316,-37.6625,-31.839831374,-35.625306906,100.708890508,89.609873997],
  [38.375,-138.206221998,-78.47173464,-37.54375,-31.989403147,-35.746732926,101.302415454,90.137054365],
  [38.5,-138.228033032,-79.005555964,-37.425,-32.137907825,-35.866048055,101.898189914,90.665310284],
  [38.625,-138.249844066,-79.539377289,-37.30625,-32.285360458,-35.983223559,102.496361543,91.194730084],
  [38.75,-138.2716551,-80.073198613,-37.1875,-32.431779721,-36.09823121,103.097087231,91.725407372],
  [38.875,-138.293466134,-80.607019937,-37.06875,-32.577188448,-36.211043528,103.700533996,92.257441556],
  [39.0,-138.315277168,-81.140841261,-36.95,-32.721614263,-36.321634079,104.306879995,92.79093842],
  [39.125,-138.337088202,-81.674662585,-36.83125,-32.865090291,-36.429977816,104.916315667,93.326010787],
  [39.25,-138.358899236,-82.208483909,-36.7125,-33.007655991,-36.536051488,105.529045013,93.862779256],
  [39.375,-138.38071027,-82.742305233,-36.59375,-33.149358119,-36.639834119,106.145287063,94.401373049],
  [39.5,-138.402521304,-83.276126557,-36.475,-33.290251842,-36.741307587,106.765277541,94.941930967],
  [39.625,-138.424332338,-83.809947881,-36.35625,-33.430402041,-36.840457289,107.389270767,95.484602494],
  [39.75,-138.446143372,-84.343769205,-36.2375,-33.569884834,-36.937272957,108.017541842,96.029549054],
  [39.875,-138.467954406,-84.877590529,-36.11875,-33.708789356,-37.031749605,108.650389175,96.576945467],
  [40.0,-138.48976544,-85.411411853,-36.0,-33.847219859,-37.123888678,109.288137399,97.126981636]
];

// 1215, 刀库运动分析. Absolute U, V relative to U, lid around -X,
// B, C, A relative to B and D relative to B. Only V at study step 40 is corrected to zero.
// The close path retraces the same samples. Short intervals at the lid transitions are intentional.
var wm100MagazineFrames = [
  [0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
  [3.0,-10.8,0.0,-10.0,0.0,0.0,0.0,0.0],
  [3.0014853477478027,-10.805347252,0.0,-20.0,0.0,0.0,0.0,0.0],
  [10.0,-36.0,0.0,-30.0,0.0,0.0,0.0,0.0],
  [19.99951171875,-71.998242187,0.0,-55.0,0.0,0.0,0.0,0.0],
  [20.0,-72.0,0.0,-55.0,0.0,0.0,0.0,0.0],
  [20.00022315979004,-72.000803375,0.0,-57.0,0.0,0.0,0.0,0.0],
  [30.0,-108.0,0.0,-57.0,0.0,0.0,0.0,0.0],
  [40.0,-144.0,0.0,-56.999998641,0.0,0.0,0.0,0.0],
  [40.15625,-144.0,-0.340544872,-56.890623662,-0.150648562,-0.27428953,0.810135008,0.625818453],
  [40.3125,-144.0,-0.681089744,-56.781248683,-0.306400361,-0.545609667,1.604104832,1.245721542],
  [40.46875,-144.0,-1.021634615,-56.671873705,-0.4665005,-0.814005824,2.382957648,1.859755422],
  [40.625,-144.0,-1.362179487,-56.562498726,-0.630309444,-1.079531673,3.147634986,2.467992368],
  [40.78125,-144.0,-1.702724359,-56.453123747,-0.79728249,-1.342246322,3.898985976,3.070523197],
  [40.9375,-144.0,-2.043269231,-56.343748768,-0.96695343,-1.602212252,4.637779318,3.667451633],
  [41.09375,-144.0,-2.383814103,-56.23437379,-1.138921447,-1.859493806,5.36471339,4.258890097],
  [41.25,-144.0,-2.724358974,-56.124998811,-1.312840529,-2.114156082,6.080424817,4.844956552],
  [41.40625,-144.0,-3.064903846,-56.015623832,-1.488410848,-2.366264126,6.785495774,5.425772143],
  [41.5625,-144.0,-3.405448718,-55.906248853,-1.665371698,-2.615882347,7.480460235,6.001459424],
  [41.71875,-144.0,-3.74599359,-55.796873875,-1.843495673,-2.863074098,8.165809346,6.572141035],
  [41.875,-144.0,-4.086538462,-55.687498896,-2.022583841,-3.107901379,8.841996067,7.137938718],
  [42.1875,-144.0,-4.767628205,-55.468748938,-2.382975899,-3.590702622,10.168526835,8.255360626],
  [42.5,-144.0,-5.448717949,-55.249998981,-2.745388312,-4.064748942,11.463052801,9.354658138],
  [42.8125,-144.0,-6.129807692,-55.031249023,-3.108917758,-4.530474484,12.728172707,10.436720354],
  [43.125,-144.0,-6.810897436,-54.812499066,-3.472855742,-4.988284527,13.966155429,11.502387788],
  [43.4375,-144.0,-7.491987179,-54.593749108,-3.836643644,-5.43855641,15.178996088,12.552451201],
  [43.75,-144.0,-8.173076923,-54.374999151,-4.199839337,-5.881641027,16.368460501,13.587652449],
  [44.0625,-144.0,-8.854166667,-54.156249193,-4.562092078,-6.31786456,17.536120794,14.608686478],
  [44.375,-144.0,-9.53525641,-53.937499236,-4.923123393,-6.747530291,18.683384219,15.616203893],
  [44.6875,-144.0,-10.216346154,-53.718749278,-5.282712378,-7.170920386,19.811516696,16.610813784],
  [45.0,-144.0,-10.897435897,-53.499999321,-5.640684276,-7.588297594,20.921662193,17.593086611],
  [45.3125,-144.0,-11.578525641,-53.281249363,-5.996901535,-7.999906841,22.014858833,18.56355702],
  [45.625,-144.0,-12.259615385,-53.062499405,-6.351256743,-8.405976695,23.092052354,19.522726541],
  [45.9375,-144.0,-12.940705128,-52.843749448,-6.703667008,-8.806720718,24.154107452,20.471066113],
  [46.25,-144.0,-13.621794872,-52.62499949,-7.054069458,-9.202338692,25.201817387,21.409018444],
  [46.5625,-144.0,-14.302884615,-52.406249533,-7.402417615,-9.593017741,26.235912178,22.337000186],
  [46.875,-144.0,-14.983974359,-52.187499575,-7.74867846,-9.978933342,27.257065625,23.255403932],
  [47.1875,-144.0,-15.665064103,-51.968749618,-8.092830039,-10.36025025,28.265901363,24.164600059],
  [47.5,-144.0,-16.346153846,-51.74999966,-8.434859507,-10.737123328,29.262998095,25.064938403],
  [47.8125,-144.0,-17.02724359,-51.531249703,-8.774761523,-11.109698307,30.248894155,25.956749799],
  [48.125,-144.0,-17.708333333,-51.312499745,-9.112536917,-11.478112475,31.224091487,26.840347489],
  [48.4375,-144.0,-18.389423077,-51.093749788,-9.448191604,-11.842495294,32.189059137,27.716028403],
  [48.75,-144.0,-19.070512821,-50.87499983,-9.781735661,-12.202968977,33.14423633,28.584074339],
  [49.0625,-144.0,-19.751602564,-50.656249873,-10.113182579,-12.559648995,34.090035181,29.444753038],
  [49.375,-144.0,-20.432692308,-50.437499915,-10.442548623,-12.912644552,35.026843113,30.29831917],
  [49.6875,-144.0,-21.113782051,-50.218749958,-10.769852305,-13.262059016,35.955024994,31.14501524],
  [50.0,-144.0,-21.794871795,-50.0,-11.095113942,-13.607990304,36.874925053,31.985072414],
  [50.00002670288086,-144.0,-21.794929993,-50.0,-11.095141648,-13.608019718,36.875003313,31.985143919],
  [50.31252586841583,-144.0,-22.476017918,-49.84375,-11.418381954,-13.950559467,37.786943761,32.818780036],
  [50.625025033950806,-144.0,-23.157105843,-49.6875,-11.73962484,-14.28979697,38.691235667,33.646208625],
  [50.93752419948578,-144.0,-23.838193768,-49.53125,-12.058894025,-14.625815837,39.588170936,34.467631183],
  [51.25002336502075,-144.0,-24.519281693,-49.375,-12.376213865,-14.958695498,40.478026715,35.283240577],
  [51.562522530555725,-144.0,-25.200369618,-49.21875,-12.691609162,-15.288511453,41.361066526,36.093221598],
  [51.8750216960907,-144.0,-25.881457543,-49.0625,-13.00510501,-15.615335509,42.237541291,36.897751467],
  [52.18752086162567,-144.0,-26.562545468,-48.90625,-13.316726665,-15.939235992,43.107690263,37.69700031],
  [52.500020027160645,-144.0,-27.243633393,-48.75,-13.626499432,-16.260277949,43.971741878,38.491131594],
  [53.12501835823059,-144.0,-28.605809242,-48.4375,-14.240599234,-16.894031157,45.682417268,40.064664464],
  [53.75001668930054,-144.0,-29.967985092,-48.125,-14.84760473,-17.517056535,47.371206467,41.619539369],
  [54.37501502037048,-144.0,-31.330160942,-47.8125,-15.447712555,-18.129773407,49.039618792,43.156862287],
  [55.00001335144043,-144.0,-32.692336792,-47.5,-16.0411144,-18.732563195,50.689050925,44.677665384],
  [55.625011682510376,-144.0,-34.054512641,-47.1875,-16.627996207,-19.325773025,52.320801491,46.182915338],
  [56.25001001358032,-144.0,-35.416688491,-46.875,-17.208537698,-19.909718846,53.936083636,47.673520676],
  [56.87500834465027,-144.0,-36.778864341,-46.5625,-17.782912157,-20.484688147,55.536035955,49.150338284],
  [57.500006675720215,-144.0,-38.141040191,-46.25,-18.351286407,-21.050942313,57.121732079,50.614179213],
  [58.12500500679016,-144.0,-39.50321604,-45.9375,-18.913820931,-21.608718694,58.694189155,52.0658139],
  [58.75000333786011,-144.0,-40.86539189,-45.625,-19.470670106,-22.158232413,60.254375419,53.505976894],
  [59.375001668930054,-144.0,-42.22756774,-45.3125,-20.021982536,-22.699677954,61.803217027,54.935371164],
  [60.0,-144.0,-43.58974359,-45.0,-20.567901459,-23.233230564,63.341604286,56.354672076],
  [60.59375,-144.0,-44.883814103,-44.7921875,-21.081656142,-23.732939458,64.794176493,57.694256118],
  [61.1875,-144.0,-46.177884615,-44.584375,-21.59078307,-24.225787655,66.238806876,59.025860307],
  [61.78125,-144.0,-47.471955128,-44.3765625,-22.095394213,-24.711882824,67.676195997,60.350011906],
  [62.375,-144.0,-48.766025641,-44.16875,-22.59559905,-25.191320317,69.107032032,61.667226527],
  [62.96875,-144.0,-50.060096154,-43.9609375,-23.09150518,-25.664183798,70.531994478,62.978010527],
  [63.5625,-144.0,-51.354166667,-43.753125,-23.583219007,-26.130545824,71.951757839,64.282863371],
  [64.15625,-144.0,-52.648237179,-43.5453125,-24.070846519,-26.590468382,73.36699533,65.582280005],
  [64.75,-144.0,-53.942307692,-43.3375,-24.55449417,-27.044003411,74.778382669,66.876753258],
  [65.34375,-144.0,-55.236378205,-43.1296875,-25.034269896,-27.49119331,76.18660201,68.166776322],
  [65.9375,-144.0,-56.530448718,-42.921875,-25.510284278,-27.932071455,77.592346097,69.452845336],
  [66.53125,-144.0,-57.824519231,-42.7140625,-25.98265191,-28.36666273,78.996322699,70.735462134],
  [67.125,-144.0,-59.118589744,-42.50625,-26.451492984,-28.794984116,80.399259428,72.015137193],
  [67.71875,-144.0,-60.412660256,-42.2984375,-26.916935169,-29.217045333,81.801909039,73.292392846],
  [68.3125,-144.0,-61.706730769,-42.090625,-27.379115838,-29.632849589,83.205055326,74.567766834],
  [68.90625,-144.0,-63.000801282,-41.8828125,-27.838184729,-30.042394465,84.60951977,75.841816264],
  [69.5,-144.0,-64.294871795,-41.675,-28.294307139,-30.445672984,86.016169122,77.115122108],
  [70.09375,-144.0,-65.588942308,-41.4671875,-28.747667793,-30.84267492,87.425924131,78.388294328],
  [70.6875,-144.0,-66.883012821,-41.259375,-29.198475555,-31.233388442,88.83976971,79.661977827],
  [71.28125,-144.0,-68.177083333,-41.0515625,-29.646969195,-31.617802171,90.258766896,80.936859398],
  [71.875,-144.0,-69.471153846,-40.84375,-30.093424514,-31.995907811,91.684067053,82.213675948],
  [72.46875,-144.0,-70.765224359,-40.6359375,-30.538163193,-32.367703512,93.116928912,83.493224322],
  [73.0625,-144.0,-72.059294872,-40.428125,-30.981563873,-32.733198214,94.558739245,84.776373175],
  [73.65625,-144.0,-73.353365385,-40.2203125,-31.424076152,-33.092417296,96.011038187,86.064077481],
  [74.25,-144.0,-74.647435897,-40.0125,-31.866238411,-33.445409976,97.47555063,87.357396455],
  [74.84375,-144.0,-75.94150641,-39.8046875,-32.308700748,-33.792259073,98.954225599,88.657516005],
  [75.4375,-144.0,-77.235576923,-39.596875,-32.752254802,-34.133094008,100.4492863,89.965777192],
  [76.03125,-144.0,-78.529647436,-39.3890625,-33.197873023,-34.468108287,101.963294637,91.283712874],
  [76.625,-144.0,-79.823717949,-39.18125,-33.646761061,-34.797583277,103.499235711,92.613095631],
  [77.21875,-144.0,-81.117788462,-38.9734375,-34.100428782,-35.121920979,105.060630453,93.956001574],
  [77.8125,-144.0,-82.411858974,-38.765625,-34.560788251,-35.441689901,106.651688798,95.314897049],
  [78.40625,-144.0,-83.705929487,-38.5578125,-35.030291735,-35.757690475,108.277522797,96.692759194],
  [78.703125,-144.0,-84.352964744,-38.45390625,-35.269433779,-35.914613789,109.105397151,97.389913673],
  [79.0,-144.0,-85.0,-38.35,-35.512130861,-36.07105042,109.944451068,98.093248084],
  [80.0,-144.0,-85.0,-38.0,-35.512130861,-36.07105042,109.944451068,98.093248084]
];

function replayWM100Magazine(opening) {
  var model = machineConfiguration.getModel();
  // The original V06 without the driven components still uses the recorded waits.
  if (model != wm100ATC1214 && model != wm100ATC1215) {
    onDwell(opening ? 4.34 : 4.26);
    return;
  }
  validate(wm100ReplayEnabled && wm100ReplayPath && getSimulationStreamPath(),
    "Magazine replay requires the Fusion machine simulation stream.");
  var frames = model == wm100ATC1215 ? wm100MagazineFrames : wm100MagazineFrames1214;
  var last = frames.length - 1;
  writeComment(opening ? "REPLAY MAGAZINE OPEN" : "REPLAY MAGAZINE CLOSE");
  // Do not repeat the initial pose, or the fully open pose already held during exchange.
  for (var i = 1; i <= last; ++i) {
    var p = frames[opening ? i : last - i];
    simulation.setMotionToLinear();
    simulation.setFeedrate(2200); // playback only, not a measured actuator speed
    simulation.setTargetByName("U", p[1]);
    simulation.setTargetByName("V", p[2]);
    simulation.setTargetByName("MagLid", toRad(p[3]));
    simulation.setTargetByName("MagB", toRad(p[4]));
    simulation.setTargetByName("MagC", toRad(p[5]));
    simulation.setTargetByName("MagA", toRad(p[6]));
    simulation.setTargetByName("MagD", toRad(p[7]));
    simulation.moveToTargetInMachineCoords();
  }
  writeComment(opening ? "REPLAY MAGAZINE OPENED" : "REPLAY MAGAZINE CLOSED");
}

function writeWM100ToolReplay(number) {
  var first = wm100ReplayTool === undefined;
  var previous = first ? wm100InitialTool : wm100ReplayTool;
  var change = previous !== undefined && previous != number;
  // Do not consume the real post's next absolute-mode word in the replay.
  forceModals(gFeedModeModal);
  writeBlock(gFormat.format(90), gFeedModeModal.format(94), gCycleModal.format(80));
  if (first && !change) {
    writeToolBlock("T" + toolFormat.format(number), mFormat.format(6));
  }
  // The NC retract is already in the stream. Only model motion inside M06/M654 here.
  writeWM100ReplayMove("z", wm100ReplayPark, first && !change ? 790 : 2000);
  if (getProperty("safePositionMethod") != "G28") {
    writeComment("REPLAY ESTIMATED CONTROLLER HOME");
    writeWM100ReplayMove("y", 0, 6000);
    writeWM100ReplayMove("x", 0, 6000);
    writeWM100ReplayMove("a", 0, 3000);
    writeWM100ReplayMove("c", 0, 3000);
  }
  if (change) {
    if (previous) {
      writeWM100ReplayPocket(previous, false, true);
    }
    writeWM100ReplayPocket(number, true, !previous);
    replayWM100Magazine(false);
  }

  var probe = wm100ReplayProbe[number];
  writeComment("REPLAY PROBE T" + number + " - GAUGE LENGTH " + wm100ReplayFormat.format(probe.gauge) + " MM");
  writeWM100ReplayMove("x", wm100ReplaySetterX, change ? 6000 : 4230);
  writeWM100ReplayMove("a", wm100ReplaySetterA, 3000);
  writeWM100ReplayMove("y", wm100ReplaySetterY, 6000);
  writeWM100ReplayMove("z", probe.approach, 1500);
  writeWM100ReplayMove("z", probe.coarse, 1000);
  writeWM100ReplayMove("z", probe.backoff, 2661);
  writeWM100ReplayMove("z", probe.fine, 50);
  writeWM100ReplayMove("z", wm100ReplayPark, 2000);
  writeWM100ReplayMove("a", 0, 3000);
  writeWM100ReplayMove("y", 0, 6000);
  writeWM100ReplayMove("x", 0, 1890);
  writeWM100ReplayMove("z", 0, 2000);
  wm100ReplayTool = number;
  setCurrentABC(new Vector(0, 0, 0));
  setCurrentDirection(new Vector(0, 0, 0));
  state.retractedX = state.retractedY = state.retractedZ = true;
  forceWorkPlane();
  forceAny();
}

// >>>>> INCLUDED FROM include_files/startSpindle.cpi

function startSpindle(tool, insertToolCall) {
  if (tool.type != TOOL_PROBE) {
    var spindleSpeedIsRequired = insertToolCall || forceSpindleSpeed || isFirstSection() ||
      rpmFormat.areDifferent(spindleSpeed, sOutput.getCurrent()) ||
      (tool.clockwise != getPreviousSection().getTool().clockwise);

    writeStartBlocks(spindleSpeedIsRequired, function () {
      if (spindleSpeedIsRequired || operationNeedsSafeStart) {
        onCommand(COMMAND_START_SPINDLE);
      }
    });
  }
}
// <<<<< INCLUDED FROM include_files/startSpindle.cpi
// >>>>> INCLUDED FROM include_files/coolant.cpi
var currentCoolantMode = COOLANT_OFF;
var coolantOff = undefined;
var isOptionalCoolant = false;
var forceCoolant = false;

function setCoolant(coolant) {
  var coolantCodes = getCoolantCodes(coolant);
  if (Array.isArray(coolantCodes)) {
    writeStartBlocks(!isOptionalCoolant, function () {
      if (settings.coolant.singleLineCoolant) {
        writeBlock(coolantCodes.join(getWordSeparator()));
      } else {
        for (var c in coolantCodes) {
          writeBlock(coolantCodes[c]);
        }
      }
    });
    return undefined;
  }
  return coolantCodes;
}

function getCoolantCodes(coolant, format) {
  if (!getProperty("useCoolant", true)) {
    return undefined; // coolant output is disabled by property if it exists
  }
  isOptionalCoolant = false;
  if (typeof operationNeedsSafeStart == "undefined") {
    operationNeedsSafeStart = false;
  }
  var multipleCoolantBlocks = new Array(); // create a formatted array to be passed into the outputted line
  var coolants = settings.coolant.coolants;
  if (!coolants) {
    error(localize("Coolants have not been defined."));
  }
  if (tool.type && tool.type == TOOL_PROBE) { // avoid coolant output for probing
    coolant = COOLANT_OFF;
  }
  if (coolant == currentCoolantMode) {
    if (operationNeedsSafeStart && coolant != COOLANT_OFF) {
      isOptionalCoolant = true;
    } else if (!forceCoolant || coolant == COOLANT_OFF) {
      return undefined; // coolant is already active
    }
  }
  if ((coolant != COOLANT_OFF) && (currentCoolantMode != COOLANT_OFF) && (coolantOff != undefined) && !forceCoolant && !isOptionalCoolant) {
    if (Array.isArray(coolantOff)) {
      for (var i in coolantOff) {
        multipleCoolantBlocks.push(coolantOff[i]);
      }
    } else {
      multipleCoolantBlocks.push(coolantOff);
    }
  }
  forceCoolant = false;

  var m;
  var coolantCodes = {};
  for (var c in coolants) { // find required coolant codes into the coolants array
    if (coolants[c].id == coolant) {
      coolantCodes.on = coolants[c].on;
      if (coolants[c].off != undefined) {
        coolantCodes.off = coolants[c].off;
        break;
      } else {
        for (var i in coolants) {
          if (coolants[i].id == COOLANT_OFF) {
            coolantCodes.off = coolants[i].off;
            break;
          }
        }
      }
    }
  }
  if (coolant == COOLANT_OFF) {
    m = !coolantOff ? coolantCodes.off : coolantOff; // use the default coolant off command when an 'off' value is not specified
  } else {
    coolantOff = coolantCodes.off;
    m = coolantCodes.on;
  }

  if (!m) {
    onUnsupportedCoolant(coolant);
    m = 9;
  } else {
    if (Array.isArray(m)) {
      for (var i in m) {
        multipleCoolantBlocks.push(m[i]);
      }
    } else {
      multipleCoolantBlocks.push(m);
    }
    currentCoolantMode = coolant;
    for (var i in multipleCoolantBlocks) {
      if (typeof multipleCoolantBlocks[i] == "number") {
        multipleCoolantBlocks[i] = mFormat.format(multipleCoolantBlocks[i]);
      }
    }
    if (format == undefined || format) {
      return multipleCoolantBlocks; // return the single formatted coolant value
    } else {
      return m; // return unformatted coolant value
    }
  }
  return undefined;
}
// <<<<< INCLUDED FROM include_files/coolant.cpi
// >>>>> INCLUDED FROM include_files/writeProgramHeader.cpi
properties.writeMachine = {
  title      : "Write machine",
  description: "Output the machine settings in the header of the program.",
  group      : "formats",
  type       : "boolean",
  value      : true,
  scope      : "post"
};
properties.writeTools = {
  title      : "Write tool list",
  description: "Output a tool list in the header of the program.",
  group      : "formats",
  type       : "boolean",
  value      : true,
  scope      : "post"
};
/**
 * 辅助函数：根据刀具特性，动态生成最关键的特定信息
 */
/**
 * 计算字符串的视觉宽度 (中文占2个字符宽度，英文占1个)
 */
function getVisualLength(str) {
  var len = 0;
  for (var i = 0; i < str.length; i++) {
    if (str.charCodeAt(i) > 255) {
      len += 2;
    } else {
      len += 1;
    }
  }
  return len;
}

/**
 * 按照视觉宽度智能补齐纯英文空格
 */
function padAscii(str, targetLength) {
  str = String(str != undefined ? str : "");
  var vLen = getVisualLength(str);
  var padding = "";
  if (vLen < targetLength) {
    for (var j = 0; j < targetLength - vLen; j++) {
      padding += " ";
    }
  }
  return str + padding;
}

/**
 * 去除多余的尾数0
 */
function cleanNumStr(formattedStr) {
  return String(Number(formattedStr));
}

/**
 * 提取刀具参数，使用全角空格强行修正中文宽度差异，保证后排绝对对齐
 */
/**
 * 提取刀具参数，使用全角空格强行修正中文宽度差异，保证后排绝对对齐
 */
function getAlignedToolInfo(tool, zMinStr) {
  var toolDia = cleanNumStr(xyzFormat.format(tool.diameter));
  var toolCR = cleanNumStr(xyzFormat.format(tool.cornerRadius));
  var toolFluteLen = cleanNumStr(xyzFormat.format(tool.fluteLength));
  var toolFlutes = tool.numberOfFlutes;
  
  var toolTypeStr = String(getToolTypeName(tool.type)).toLowerCase();
  var cnType = "常规铣刀";
  var isTaper = (tool.taperAngle > 0) && (tool.taperAngle < Math.PI);

  // --- 终极版 Fusion 360 中英文刀具全覆盖匹配 ---
  // 1. 特殊/成型铣削类
  if (toolTypeStr.indexOf("radius") != -1 || toolTypeStr.indexOf("round") != -1 || toolTypeStr.indexOf("倒圆") != -1 || toolTypeStr.indexOf("r角") != -1) cnType = "倒圆角刀";
  else if (toolTypeStr.indexOf("engrave") != -1 || toolTypeStr.indexOf("雕刻") != -1) cnType = "雕刻刀\u3000";
  else if (toolTypeStr.indexOf("thread") != -1 || toolTypeStr.indexOf("螺纹") != -1) cnType = "螺纹铣刀";
  else if (toolTypeStr.indexOf("slot") != -1 || toolTypeStr.indexOf("woodruff") != -1 || toolTypeStr.indexOf("t型") != -1 || toolTypeStr.indexOf("键槽") != -1) cnType = "键槽铣刀";
  else if (toolTypeStr.indexOf("dovetail") != -1 || toolTypeStr.indexOf("燕尾") != -1) cnType = "燕尾槽刀";
  else if (toolTypeStr.indexOf("lollipop") != -1 || toolTypeStr.indexOf("棒棒糖") != -1) cnType = "棒棒糖\u3000";
  else if (toolTypeStr.indexOf("form") != -1 || toolTypeStr.indexOf("成型") != -1) cnType = "成型铣刀";
  else if (toolTypeStr.indexOf("broach") != -1 || toolTypeStr.indexOf("拉") != -1) cnType = "拉刀\u3000\u3000";
  // 2. 常规铣削类
  else if (toolTypeStr.indexOf("flat") != -1 || toolTypeStr.indexOf("平") != -1) cnType = "平底铣刀";
  else if (toolTypeStr.indexOf("ball") != -1 || toolTypeStr.indexOf("球") != -1) cnType = "球头铣刀";
  else if (toolTypeStr.indexOf("bull") != -1 || toolTypeStr.indexOf("牛鼻") != -1 || toolTypeStr.indexOf("圆鼻") != -1) cnType = "牛鼻铣刀";
  else if (toolTypeStr.indexOf("face") != -1 || toolTypeStr.indexOf("面") != -1) cnType = "面铣刀\u3000";
  else if (toolTypeStr.indexOf("chamfer") != -1 || toolTypeStr.indexOf("倒角") != -1) cnType = "倒角刀\u3000";
  // 3. 孔加工类
  else if (toolTypeStr.indexOf("countersink") != -1 || toolTypeStr.indexOf("锪") != -1) cnType = "锪孔钻\u3000";
  else if (toolTypeStr.indexOf("counterbore") != -1 || toolTypeStr.indexOf("沉头") != -1) cnType = "沉头钻\u3000";
  else if (toolTypeStr.indexOf("spot") != -1 || toolTypeStr.indexOf("定心") != -1) cnType = "定心钻\u3000";
  else if (toolTypeStr.indexOf("center") != -1 || toolTypeStr.indexOf("中心") != -1) cnType = "中心钻\u3000";
  else if (toolTypeStr.indexOf("tap") != -1 || toolTypeStr.indexOf("丝锥") != -1 || toolTypeStr.indexOf("攻丝") != -1) cnType = "丝锥\u3000\u3000";
  else if (toolTypeStr.indexOf("reamer") != -1 || toolTypeStr.indexOf("铰") != -1) cnType = "铰刀\u3000\u3000";
  else if (toolTypeStr.indexOf("boring") != -1 || toolTypeStr.indexOf("镗") != -1) cnType = "镗刀\u3000\u3000";
  else if (toolTypeStr.indexOf("drill") != -1 || toolTypeStr.indexOf("钻") != -1) cnType = "钻头\u3000\u3000";
  // 4. 探头与兜底
  else if (toolTypeStr.indexOf("probe") != -1 || toolTypeStr.indexOf("测头") != -1 || toolTypeStr.indexOf("探头") != -1) cnType = "测头\u3000\u3000";
  else if (isTaper) cnType = "锥度刀\u3000";

  // 第一列：类型 (此时类型物理宽度被强制锁死为4个中文字符一致宽，加2个常规空格隔开)
  var colType = cnType + "  ";
  
  // 第二列：直径 (分配 10 个字符宽度)
  var colDia = padAscii("D=" + toolDia, 10);
  
  // 第三列：特定参数 (分配 14 个字符宽度，修正A为锥角)
  var strR = "";
  if (tool.cornerRadius > 0) {
    strR = (toolTypeStr.indexOf("ball") != -1) ? "球R=" + toolCR : "底R=" + toolCR;
  } else if (isTaper && (cnType.indexOf("倒角") != -1 || cnType.indexOf("锪") != -1 || cnType.indexOf("锥") != -1 || cnType.indexOf("雕刻") != -1 || cnType.indexOf("心钻") != -1)) {
    // 凡是带有锥角属性的特定刀具，均输出锥角参数
    var ang = cleanNumStr(taperFormat.format(tool.taperAngle));
    strR = "锥角=" + ang + "度";
  } else if (toolTypeStr.indexOf("probe") != -1) {
    strR = "严禁液冷";
  }
  var colR = padAscii(strR, 14);

  // 第四列：有效刃长 (分配 12 个字符宽度)
  var colLen = "";
  if (toolTypeStr.indexOf("probe") == -1 && toolTypeStr.indexOf("tap") == -1) {
    colLen = "刃长=" + toolFluteLen;
  }
  var colLenPad = padAscii(colLen, 12);

  // 第五列：刃数 (分配 6 个字符宽度)
  var colFlutes = "";
  if (toolTypeStr.indexOf("probe") == -1 && toolTypeStr.indexOf("tap") == -1) {
    colFlutes = toolFlutes + "刃";
  }
  var colFlutesPad = padAscii(colFlutes, 6);

  // 第六列：极限Z深 
  var colZ = zMinStr != null ? padAscii("Z-Min=" + zMinStr, 16) : "";

  return colType + colDia + colR + colLenPad + colFlutesPad + colZ;
}
/**
 * 获取紧凑的刀具信息（用于换刀处的单行备注）
 */
function getCompactToolInfo(tool) {
  var toolDia = cleanNumStr(xyzFormat.format(tool.diameter));
  var toolCR = cleanNumStr(xyzFormat.format(tool.cornerRadius));
  var toolFluteLen = cleanNumStr(xyzFormat.format(tool.fluteLength));
  var toolFlutes = tool.numberOfFlutes;
  
  var toolTypeStr = String(getToolTypeName(tool.type)).toLowerCase();
  var cnType = "常规铣刀";
  var isTaper = (tool.taperAngle > 0) && (tool.taperAngle < Math.PI);

  // --- 终极版 Fusion 360 中英文刀具全覆盖匹配 ---
  // 1. 特殊/成型铣削类
  if (toolTypeStr.indexOf("radius") != -1 || toolTypeStr.indexOf("round") != -1 || toolTypeStr.indexOf("倒圆") != -1 || toolTypeStr.indexOf("r角") != -1) cnType = "倒圆角刀";
  else if (toolTypeStr.indexOf("engrave") != -1 || toolTypeStr.indexOf("雕刻") != -1) cnType = "雕刻刀";
  else if (toolTypeStr.indexOf("thread") != -1 || toolTypeStr.indexOf("螺纹") != -1) cnType = "螺纹铣刀";
  else if (toolTypeStr.indexOf("slot") != -1 || toolTypeStr.indexOf("woodruff") != -1 || toolTypeStr.indexOf("t型") != -1 || toolTypeStr.indexOf("键槽") != -1) cnType = "键槽铣刀";
  else if (toolTypeStr.indexOf("dovetail") != -1 || toolTypeStr.indexOf("燕尾") != -1) cnType = "燕尾槽刀";
  else if (toolTypeStr.indexOf("lollipop") != -1 || toolTypeStr.indexOf("棒棒糖") != -1) cnType = "棒棒糖";
  else if (toolTypeStr.indexOf("form") != -1 || toolTypeStr.indexOf("成型") != -1) cnType = "成型铣刀";
  else if (toolTypeStr.indexOf("broach") != -1 || toolTypeStr.indexOf("拉") != -1) cnType = "拉刀";
  // 2. 常规铣削类
  else if (toolTypeStr.indexOf("flat") != -1 || toolTypeStr.indexOf("平") != -1) cnType = "平底铣刀";
  else if (toolTypeStr.indexOf("ball") != -1 || toolTypeStr.indexOf("球") != -1) cnType = "球头铣刀";
  else if (toolTypeStr.indexOf("bull") != -1 || toolTypeStr.indexOf("牛鼻") != -1 || toolTypeStr.indexOf("圆鼻") != -1) cnType = "牛鼻铣刀";
  else if (toolTypeStr.indexOf("face") != -1 || toolTypeStr.indexOf("面") != -1) cnType = "面铣刀";
  else if (toolTypeStr.indexOf("chamfer") != -1 || toolTypeStr.indexOf("倒角") != -1) cnType = "倒角刀";
  // 3. 孔加工类
  else if (toolTypeStr.indexOf("countersink") != -1 || toolTypeStr.indexOf("锪") != -1) cnType = "锪孔钻";
  else if (toolTypeStr.indexOf("counterbore") != -1 || toolTypeStr.indexOf("沉头") != -1) cnType = "沉头钻";
  else if (toolTypeStr.indexOf("spot") != -1 || toolTypeStr.indexOf("定心") != -1) cnType = "定心钻";
  else if (toolTypeStr.indexOf("center") != -1 || toolTypeStr.indexOf("中心") != -1) cnType = "中心钻";
  else if (toolTypeStr.indexOf("tap") != -1 || toolTypeStr.indexOf("丝锥") != -1 || toolTypeStr.indexOf("攻丝") != -1) cnType = "丝锥";
  else if (toolTypeStr.indexOf("reamer") != -1 || toolTypeStr.indexOf("铰") != -1) cnType = "铰刀";
  else if (toolTypeStr.indexOf("boring") != -1 || toolTypeStr.indexOf("镗") != -1) cnType = "镗刀";
  else if (toolTypeStr.indexOf("drill") != -1 || toolTypeStr.indexOf("钻") != -1) cnType = "钻头";
  // 4. 探头与兜底
  else if (toolTypeStr.indexOf("probe") != -1 || toolTypeStr.indexOf("测头") != -1 || toolTypeStr.indexOf("探头") != -1) cnType = "测头";
  else if (isTaper) cnType = "锥度刀";

  // 用数组收集存在的参数，剔除空缺项
  var info = [];
  info.push(cnType);
  info.push("D=" + toolDia);
  
  if (tool.cornerRadius > 0) {
    info.push((toolTypeStr.indexOf("ball") != -1) ? "球R=" + toolCR : "底R=" + toolCR);
  } else if (isTaper && (cnType == "倒角刀" || cnType == "锪孔钻" || cnType == "锥度刀" || cnType == "雕刻刀" || cnType == "定心钻" || cnType == "中心钻")) {
    info.push("锥角=" + cleanNumStr(taperFormat.format(tool.taperAngle)) + "度");
  } else if (toolTypeStr.indexOf("probe") != -1) {
    info.push("严禁液冷");
  }

  if (toolTypeStr.indexOf("probe") == -1 && toolTypeStr.indexOf("tap") == -1) {
    info.push("刃长=" + toolFluteLen);
    info.push(toolFlutes + "刃");
  }

  return info.join("  "); 
}

/**
 * 替换原有系统函数：输出程序头中文特定的机床与刀具总表
 */
/**
 * 输出程序头：保留表头、去小数且完美对齐
 */
/**
 * 输出程序头：保留表头、完美对齐、防嵌套括号报警
 */
function writeProgramHeader() {
  var vendor = machineConfiguration.getVendor();
  var model = machineConfiguration.getModel();
  var mDescription = machineConfiguration.getDescription();
  if (getProperty("writeMachine") && (vendor || model || mDescription)) {
    writeComment("=======================================================================");
    // 把机床描述可能自带的圆括号替换为方括号，避免嵌套
    var mDescSafe = mDescription ? " [" + mDescription.replace(/\(/g, "[").replace(/\)/g, "]") + "]" : "";
    writeComment("机床信息: " + (vendor ? vendor + " " : "") + (model ? model : "") + mDescSafe);
    writeComment("=======================================================================");
  }

  if (getProperty("writeTools")) {
    if (false) { 
      writeToolTable(TOOL_NUMBER_COL);
    } else {
      var zRanges = {};
      if (is3D()) {
        var numberOfSections = getNumberOfSections();
        for (var i = 0; i < numberOfSections; ++i) {
          var section = getSection(i);
          var zRange = section.getGlobalZRange();
          var tool = section.getTool();
          if (zRanges[tool.number]) {
            zRanges[tool.number].expandToRange(zRange);
          } else {
            zRanges[tool.number] = zRange;
          }
        }
      }
      var tools = getToolTable();
      if (tools.getNumberOfTools() > 0) {
        writeln("");
        writeComment("=======================================================================");
        writeComment("加工刀具清单:");
        
        var h0 = padAscii("刀号", 6);
        var h1 = "类型\u3000\u3000  "; 
        var h2 = padAscii("直径", 10);
        var h3 = padAscii("特定参数", 14);
        var h4 = padAscii("切削深度", 12);
        var h5 = padAscii("刃数", 6);
        var h6 = padAscii("极限深度", 16);
        writeComment(" " + h0 + h1 + h2 + h3 + h4 + h5 + h6);
        writeComment("-----------------------------------------------------------------------");
        
        for (var i = 0; i < tools.getNumberOfTools(); ++i) {
          var tool = tools.getTool(i);
          
          var formatNum = tool.number < 10 ? "0" + tool.number : tool.number;
          var tNo = padAscii("T" + formatNum, 6); 
          
          var zMinVal = zRanges[tool.number] ? zRanges[tool.number].getMinimum() : null;
          var zMinStr = zMinVal != null ? cleanNumStr(xyzFormat.format(zMinVal)) : "N/A";
          
          var alignedInfo = getAlignedToolInfo(tool, zMinStr);
          
          writeComment(" " + tNo + alignedInfo);
        }
        writeComment("=======================================================================");
        writeln("");
      }
    }
  }
}
// <<<<< INCLUDED FROM include_files/writeProgramHeader.cpi

// >>>>> INCLUDED FROM include_files/onRapid_fanuc.cpi
function onRapid(_x, _y, _z) {
  var x = xOutput.format(_x);
  var y = yOutput.format(_y);
  var z = zOutput.format(_z);
  if (x || y || z) {
    if (pendingRadiusCompensation >= 0) {
      error(localize("Radius compensation mode cannot be changed at rapid traversal."));
      return;
    }
    writeBlock(gMotionModal.format(0), x, y, z);
    forceFeed();
  }
}
// <<<<< INCLUDED FROM include_files/onRapid_fanuc.cpi
// >>>>> INCLUDED FROM include_files/onLinear_fanuc.cpi
function onLinear(_x, _y, _z, feed) {
  if (pendingRadiusCompensation >= 0) {
    xOutput.reset();
    yOutput.reset();
  }
  var x = xOutput.format(_x);
  var y = yOutput.format(_y);
  var z = zOutput.format(_z);
  var f = getFeed(feed);
  if (x || y || z) {
    if (pendingRadiusCompensation >= 0) {
      pendingRadiusCompensation = -1;
      var d = getSetting("outputToolDiameterOffset", true) ? diameterOffsetFormat.format(tool.diameterOffset) : "";
      writeBlock(gPlaneModal.format(17));
      switch (radiusCompensation) {
      case RADIUS_COMPENSATION_LEFT:
        writeBlock(gMotionModal.format(1), gFormat.format(41), x, y, z, d, f);
        break;
      case RADIUS_COMPENSATION_RIGHT:
        writeBlock(gMotionModal.format(1), gFormat.format(42), x, y, z, d, f);
        break;
      default:
        writeBlock(gMotionModal.format(1), gFormat.format(40), x, y, z, f);
      }
    } else {
      writeBlock(gMotionModal.format(1), x, y, z, f);
    }
  } else if (f) {
    if (getNextRecord().isMotion()) { // try not to output feed without motion
      forceFeed(); // force feed on next line
    } else {
      writeBlock(gMotionModal.format(1), f);
    }
  }
}
// <<<<< INCLUDED FROM include_files/onLinear_fanuc.cpi
// >>>>> INCLUDED FROM include_files/onRapid5D_fanuc.cpi
function onRapid5D(_x, _y, _z, _a, _b, _c) {
  if (pendingRadiusCompensation >= 0) {
    error(localize("Radius compensation mode cannot be changed at rapid traversal."));
    return;
  }
  if (!currentSection.isOptimizedForMachine()) {
    forceXYZ();
  }
  var x = xOutput.format(_x);
  var y = yOutput.format(_y);
  var z = zOutput.format(_z);
  var a = currentSection.isOptimizedForMachine() ? aOutput.format(_a) : toolVectorOutputI.format(_a);
  var b = currentSection.isOptimizedForMachine() ? bOutput.format(_b) : toolVectorOutputJ.format(_b);
  var c = currentSection.isOptimizedForMachine() ? cOutput.format(_c) : toolVectorOutputK.format(_c);

  if (x || y || z || a || b || c) {
    writeBlock(gMotionModal.format(0), x, y, z, a, b, c);
    forceFeed();
  }
}
// <<<<< INCLUDED FROM include_files/onRapid5D_fanuc.cpi
// >>>>> INCLUDED FROM include_files/onLinear5D_fanuc.cpi
function onLinear5D(_x, _y, _z, _a, _b, _c, feed, feedMode) {
  if (pendingRadiusCompensation >= 0) {
    error(localize("Radius compensation cannot be activated/deactivated for 5-axis move."));
    return;
  }
  if (!currentSection.isOptimizedForMachine()) {
    forceXYZ();
  }
  var x = xOutput.format(_x);
  var y = yOutput.format(_y);
  var z = zOutput.format(_z);
  var a = currentSection.isOptimizedForMachine() ? aOutput.format(_a) : toolVectorOutputI.format(_a);
  var b = currentSection.isOptimizedForMachine() ? bOutput.format(_b) : toolVectorOutputJ.format(_b);
  var c = currentSection.isOptimizedForMachine() ? cOutput.format(_c) : toolVectorOutputK.format(_c);
  if (feedMode == FEED_INVERSE_TIME) {
    forceFeed();
  }
  var f = feedMode == FEED_INVERSE_TIME ? inverseTimeOutput.format(feed) : getFeed(feed);
  var fMode = feedMode == FEED_INVERSE_TIME ? 93 : getProperty("useG95") ? 95 : 94;

  if (x || y || z || a || b || c) {
    writeBlock(gFeedModeModal.format(fMode), gMotionModal.format(1), x, y, z, a, b, c, f);
  } else if (f) {
    if (getNextRecord().isMotion()) { // try not to output feed without motion
      forceFeed(); // force feed on next line
    } else {
      writeBlock(gFeedModeModal.format(fMode), gMotionModal.format(1), f);
    }
  }
}
// <<<<< INCLUDED FROM include_files/onLinear5D_fanuc.cpi
// >>>>> INCLUDED FROM include_files/onCircular_fanuc.cpi
function onCircular(clockwise, cx, cy, cz, x, y, z, feed) {
  if (pendingRadiusCompensation >= 0) {
    error(localize("Radius compensation cannot be activated/deactivated for a circular move."));
    return;
  }

  var start = getCurrentPosition();

  if (isFullCircle()) {
    if (getProperty("useRadius") || isHelical()) { // radius mode does not support full arcs
      linearize(tolerance);
      return;
    }
    switch (getCircularPlane()) {
    case PLANE_XY:
      writeBlock(gPlaneModal.format(17), gMotionModal.format(clockwise ? 2 : 3), iOutput.format(cx - start.x), jOutput.format(cy - start.y), getFeed(feed));
      break;
    case PLANE_ZX:
      writeBlock(gPlaneModal.format(18), gMotionModal.format(clockwise ? 2 : 3), iOutput.format(cx - start.x), kOutput.format(cz - start.z), getFeed(feed));
      break;
    case PLANE_YZ:
      writeBlock(gPlaneModal.format(19), gMotionModal.format(clockwise ? 2 : 3), jOutput.format(cy - start.y), kOutput.format(cz - start.z), getFeed(feed));
      break;
    default:
      linearize(tolerance);
    }
  } else if (!getProperty("useRadius")) {
    switch (getCircularPlane()) {
    case PLANE_XY:
      writeBlock(gPlaneModal.format(17), gMotionModal.format(clockwise ? 2 : 3), xOutput.format(x), yOutput.format(y), zOutput.format(z), iOutput.format(cx - start.x), jOutput.format(cy - start.y), getFeed(feed));
      break;
    case PLANE_ZX:
      writeBlock(gPlaneModal.format(18), gMotionModal.format(clockwise ? 2 : 3), xOutput.format(x), yOutput.format(y), zOutput.format(z), iOutput.format(cx - start.x), kOutput.format(cz - start.z), getFeed(feed));
      break;
    case PLANE_YZ:
      writeBlock(gPlaneModal.format(19), gMotionModal.format(clockwise ? 2 : 3), xOutput.format(x), yOutput.format(y), zOutput.format(z), jOutput.format(cy - start.y), kOutput.format(cz - start.z), getFeed(feed));
      break;
    default:
      if (getProperty("allow3DArcs")) {
        // make sure maximumCircularSweep is well below 360deg
        // we could use G02.4 or G03.4 - direction is calculated
        var ip = getPositionU(0.5);
        writeBlock(gMotionModal.format(clockwise ? 2.4 : 3.4), xOutput.format(ip.x), yOutput.format(ip.y), zOutput.format(ip.z), getFeed(feed));
        writeBlock(xOutput.format(x), yOutput.format(y), zOutput.format(z));
      } else {
        linearize(tolerance);
      }
    }
  } else { // use radius mode
    var r = getCircularRadius();
    if (toDeg(getCircularSweep()) > (180 + 1e-9)) {
      r = -r; // allow up to <360 deg arcs
    }
    switch (getCircularPlane()) {
    case PLANE_XY:
      writeBlock(gPlaneModal.format(17), gMotionModal.format(clockwise ? 2 : 3), xOutput.format(x), yOutput.format(y), zOutput.format(z), "R" + rFormat.format(r), getFeed(feed));
      break;
    case PLANE_ZX:
      writeBlock(gPlaneModal.format(18), gMotionModal.format(clockwise ? 2 : 3), xOutput.format(x), yOutput.format(y), zOutput.format(z), "R" + rFormat.format(r), getFeed(feed));
      break;
    case PLANE_YZ:
      writeBlock(gPlaneModal.format(19), gMotionModal.format(clockwise ? 2 : 3), xOutput.format(x), yOutput.format(y), zOutput.format(z), "R" + rFormat.format(r), getFeed(feed));
      break;
    default:
      if (getProperty("allow3DArcs")) {
        // make sure maximumCircularSweep is well below 360deg
        // we could use G02.4 or G03.4 - direction is calculated
        var ip = getPositionU(0.5);
        writeBlock(gMotionModal.format(clockwise ? 2.4 : 3.4), xOutput.format(ip.x), yOutput.format(ip.y), zOutput.format(ip.z), getFeed(feed));
        writeBlock(xOutput.format(x), yOutput.format(y), zOutput.format(z));
      } else {
        linearize(tolerance);
      }
    }
  }
}
// <<<<< INCLUDED FROM include_files/onCircular_fanuc.cpi
// >>>>> INCLUDED FROM include_files/workPlaneFunctions_fanuc.cpi
var gRotationModal = createOutputVariable({current : 69,
  onchange: function () {
    state.twpIsActive = gRotationModal.getCurrent() != 69;
    if (typeof probeVariables != "undefined") {
      probeVariables.outputRotationCodes = probeVariables.probeAngleMethod == "G68";
    }
  }}, gFormat);

var currentWorkPlaneABC = undefined;
function forceWorkPlane() {
  currentWorkPlaneABC = undefined;
}

function cancelWCSRotation() {
  if (typeof gRotationModal != "undefined" && gRotationModal.getCurrent() == 68) {
    cancelWorkPlane(true);
  }
}

function cancelWorkPlane(force) {
  if (typeof gRotationModal != "undefined") {
    if (force) {
      gRotationModal.reset();
    }
    var command = gRotationModal.format(69);
    if (command) {
      writeBlock(toolLengthCompOutput.format(49));
      writeBlock(command); // cancel frame
      forceWorkPlane();
    }
  }
}

function setWorkPlane(abc) {
  if (!settings.workPlaneMethod.forceMultiAxisIndexing && is3D() && !machineConfiguration.isMultiAxisConfiguration()) {
    return; // ignore
  }
  var workplaneIsRequired = (currentWorkPlaneABC == undefined) ||
    abcFormat.areDifferent(abc.x, currentWorkPlaneABC.x) ||
    abcFormat.areDifferent(abc.y, currentWorkPlaneABC.y) ||
    abcFormat.areDifferent(abc.z, currentWorkPlaneABC.z);

  writeStartBlocks(workplaneIsRequired, function () {
    writeRetract(Z);
    if (getSetting("retract.homeXY.onIndexing", false)) {
      writeRetract(settings.retract.homeXY.onIndexing);
    }
    if (currentSection.getId() > 0 && (isTCPSupportedByOperation(getSection(currentSection.getId() - 1) || tcp.isSupportedByOperation)) && typeof disableLengthCompensation == "function") {
      disableLengthCompensation(); // cancel TCP
    }

    if (settings.workPlaneMethod.useTiltedWorkplane) {
      onCommand(COMMAND_UNLOCK_MULTI_AXIS);
      cancelWorkPlane();
      var machineABC = isSameDirection(currentSection.workPlane.forward, new Vector(0, 0, 1)) ?
        new Vector(0, 0, 0) : getWorkPlaneMachineABC(currentSection, false);
      setCurrentABC(machineABC);

      // G68.2 describes the indexed plane relative to the controller's XYZ axes at zero.
      // Fusion simulation already applies the fixture attachment. Give it the CAM Euler angles.
      var outputPlane = wm100WorkToMachine.multiply(currentSection.workPlane).getEuler2(settings.workPlaneMethod.eulerConvention);
      var outputOrigin = wm100WorkToMachine.multiply(currentSection.workOrigin);
      gRotationModal.reset();
      writeBlock(
        gRotationModal.format(68.2), "X" + xyzFormat.format(outputOrigin.x), "Y" + xyzFormat.format(outputOrigin.y), "Z" + xyzFormat.format(outputOrigin.z),
        "I" + abcFormat.format(outputPlane.x), "J" + abcFormat.format(outputPlane.y), "K" + abcFormat.format(outputPlane.z)
      );
      writeBlock(gFormat.format(53.1));
      machineSimulation({a:machineABC.x, b:machineABC.y, c:machineABC.z, coordinates:MACHINE, eulerAngles:abc});
    } else {
      positionABC(abc, true);
    }
    if (!currentSection.isMultiAxis()) {
      onCommand(COMMAND_LOCK_MULTI_AXIS);
    }
    currentWorkPlaneABC = abc;
  });
}
// <<<<< INCLUDED FROM include_files/workPlaneFunctions_fanuc.cpi
// >>>>> INCLUDED FROM include_files/writeRetract_fanuc.cpi
function writeRetract() {
  var retract = getRetractParameters.apply(this, arguments);
  if (retract && retract.words.length > 0) {
    if (typeof cancelWCSRotation == "function" && getSetting("retract.cancelRotationOnRetracting", false)) { // cancel rotation before retracting
      cancelWCSRotation();
    }
    if (typeof disableLengthCompensation == "function" && getSetting("allowCancelTCPBeforeRetracting", false) && state.tcpIsActive) {
      disableLengthCompensation(); // cancel TCP before retracting
    }
    for (var i in retract.words) {
      var words = retract.singleLine ? retract.words : retract.words[i];
   switch (retract.method) {
      case "G28":
        forceModals(gMotionModal, gAbsIncModal);
          // --- 新增：如果是包含Z轴的退刀，强制替换为 G53 模式 ---
          if (words.join("").indexOf("Z") != -1) {
            writeBlock("G90 G53 G00 Z8.0");
  machineSimulation({z:8, coordinates:MACHINE, feed:0});
          } else {
            writeBlock(gFormat.format(28), gAbsIncModal.format(91), words);
          }
          // ---------------------------------------------------
          writeBlock("G28 G91 X0 Y0");
  machineSimulation({x:0, y:0, coordinates:MACHINE, feed:0});
          writeBlock("M94");
          writeBlock("G90 G53 G00 A0.0 C0.0");
  machineSimulation({a:0, c:0, coordinates:MACHINE, feed:0});
        break;
      case "G30":
        forceModals(gMotionModal, gAbsIncModal);
        writeBlock(gFormat.format(30), gAbsIncModal.format(91), words);
        writeBlock(gAbsIncModal.format(90));
        break;
      case "G53":
        forceModals(gMotionModal);
        // --- 新增：拦截 Z 的值，强制改为 Z8.0 ---
        for (var j = 0; j < words.length; j++) {
          if (words[j].indexOf("Z") != -1) {
            words[j] = "Z8.0";
          }
        }
        // ---------------------------------------
        writeBlock(gAbsIncModal.format(90), gFormat.format(53), gMotionModal.format(0), words);
        break;
      default:
        if (typeof writeRetractCustom == "function") {
          writeRetractCustom(retract);
          return;
        } else {
          error(subst(localize("Unsupported safe position method '%1'"), retract.method));
        }
      }
      // G28's custom Z/XY/AC sequence was simulated block by block above.
      // Its requested retract.positions.z is zero, but its actual NC Z is eight.
      if (retract.method != "G28") {
        machineSimulation({
          x: retract.positions.x,
          y: retract.positions.y,
          z: retract.positions.z === undefined ? undefined : (retract.method == "G53" ? 8 : retract.positions.z),
          coordinates: MACHINE,
          feed: 0
        });
      }
      if (retract.singleLine) {
        break;
      }
    }
  }
}
// <<<<< INCLUDED FROM include_files/writeRetract_fanuc.cpi
// >>>>> INCLUDED FROM include_files/initialPositioning_fanuc.cpi
/**
 * Writes the initial positioning procedure for a section to get to the start position of the toolpath.
 * @param {Vector} position The initial position to move to
 * @param {boolean} isRequired true: Output full positioning, false: Output full positioning in optional state or output simple positioning only
 * @param {String} codes1 Allows to add additional code to the first positioning line
 * @param {String} codes2 Allows to add additional code to the second positioning line (if applicable)
 * @example
  var myVar1 = formatWords("T" + tool.number, currentSection.wcs);
  var myVar2 = getCoolantCodes(tool.coolant);
  writeInitialPositioning(initialPosition, isRequired, myVar1, myVar2);
*/
function writeInitialPositioning(position, isRequired, codes1, codes2) {
  var motionCode = {single:0, multi:0};
  switch (highFeedMapping) {
  case HIGH_FEED_MAP_ANY:
    motionCode = {single:1, multi:1}; // map all rapid traversals to high feed
    break;
  case HIGH_FEED_MAP_MULTI:
    motionCode = {single:0, multi:1}; // map rapid traversal along more than one axis to high feed
    break;
  }
  var feed = (highFeedMapping != HIGH_FEED_NO_MAPPING) ? getFeed(highFeedrate) : "";
  var hOffset = getSetting("outputToolLengthOffset", true) ? hFormat.format(tool.lengthOffset) : "";
  var additionalCodes = [formatWords(codes1), formatWords(codes2)];
  //machineSimulation({x:position.x, y:position.y});
  var modalCodes = formatWords(gAbsIncModal.format(90));

    forceModals(gMotionModal); 
    writeBlock(getOffsetCode(), hOffset, additionalCodes[1]); // omit Z-axis output is desired
    // Supply the complete destination immediately after TCP/TWP activation.
    // An XY-only block inherits the previous plane's Z on the XM100 control.
    writeBlock(modalCodes, gMotionModal.format(motionCode.multi), xOutput.format(position.x), yOutput.format(position.y), zOutput.format(position.z), feed);

  if (state.twpIsActive && !currentSection.isMultiAxis()) {
    // Represent this fixed-angle XYZ move in the base work coordinate system.
    // The native section uses this same global point. Restore TWP afterwards.
    var globalPosition = getGlobalPosition(currentSection.getInitialPosition());
    machineSimulation({x:globalPosition.x, y:globalPosition.y, z:globalPosition.z, mode:TCPON});
    machineSimulation({mode:TWPON, eulerAngles:currentWorkPlaneABC});
  } else {
    machineSimulation({x:position.x, y:position.y, z:position.z});
  }
  forceModals(gMotionModal);
  if (isRequired) {
    additionalCodes = []; // clear additionalCodes buffer
  }
  // writeStartBlocks(isRequired, function() {
  //   var modalCodes = formatWords(gAbsIncModal.format(90), gPlaneModal.format(17));
  //   if (typeof disableLengthCompensation == "function") {
  //     disableLengthCompensation(!isRequired); // cancel tool length compensation prior to enabling it, required when switching G43/G43.4 modes
  //   }

  //   multi axis prepositioning with TWP
  //   if (currentSection.isMultiAxis() && getSetting("workPlaneMethod.prepositionWithTWP", false) && getSetting("workPlaneMethod.useTiltedWorkplane", false) &&
  //     tcp.isSupportedByOperation && getCurrentDirection().isNonZero()) {
  //     var W = machineConfiguration.isMultiAxisConfiguration() ? machineConfiguration.getOrientation(getCurrentDirection()) :
  //       Matrix.getOrientationFromDirection(getCurrentDirection());
  //     var prePosition = W.getTransposed().multiply(position);
  //     var angles = W.getEuler2(settings.workPlaneMethod.eulerConvention);
  //     setWorkPlane(angles);
  //     writeBlock(modalCodes, gMotionModal.format(motionCode.multi), xOutput.format(prePosition.x), yOutput.format(prePosition.y), feed, additionalCodes[0]);
  //     machineSimulation({x:prePosition.x, y:prePosition.y});
  //     cancelWorkPlane();
  //     writeBlock(getOffsetCode(), hOffset, additionalCodes[1]); // omit Z-axis output is desired
  //     forceAny(); // required to output XYZ coordinates in the following line
  //   } else {
  //     if (machineConfiguration.isHeadConfiguration()) {
  //       writeBlock(modalCodes, gMotionModal.format(motionCode.multi), getOffsetCode(),
  //         xOutput.format(position.x), yOutput.format(position.y), zOutput.format(position.z),
  //         hOffset, feed, additionalCodes
  //       );
  //       machineSimulation({x:position.x, y:position.y, z:position.z});
  //     } else {
  //       
  //       
  //       machineSimulation(tcp.isSupportedByOperation ? {x:position.x, y:position.y, z:position.z} : {z:position.z});
  //     }
  //   }
  //   forceModals(gMotionModal);
  //   if (isRequired) {
  //     additionalCodes = []; // clear additionalCodes buffer
  //   }
  // ;

  // validate(!validateLengthCompensation || state.lengthCompensationActive, "Tool length compensation is not active."); // make sure that lenght compensation is enabled
  // if (!isRequired) { // simple positioning
  //   var modalCodes = formatWords(gAbsIncModal.format(90), gPlaneModal.format(17));
  //   forceXYZ();
  //   if (!state.retractedZ && xyzFormat.getResultingValue(getCurrentPosition().z) < xyzFormat.getResultingValue(position.z)) {
  //     writeBlock(modalCodes, gMotionModal.format(motionCode.single), zOutput.format(position.z), feed);
  //     machineSimulation({z:position.z});
  //   }
  //   writeBlock(modalCodes, gMotionModal.format(motionCode.multi), xOutput.format(position.x), yOutput.format(position.y), feed, additionalCodes);
  //   machineSimulation({x:position.x, y:position.y});
  // }
}

Matrix.getOrientationFromDirection = function (ijk) {
  var forward = ijk;
  var unitZ = new Vector(0, 0, 1);
  var W;
  if (Math.abs(Vector.dot(forward, unitZ)) < 0.5) {
    var imX = Vector.cross(forward, unitZ).getNormalized();
    W = new Matrix(imX, Vector.cross(forward, imX), forward);
  } else {
    var imX = Vector.cross(new Vector(0, 1, 0), forward).getNormalized();
    W = new Matrix(imX, Vector.cross(forward, imX), forward);
  }
  return W;
};
// <<<<< INCLUDED FROM include_files/initialPositioning_fanuc.cpi
// >>>>> INCLUDED FROM include_files/getOffsetCode_fanuc.cpi
var toolLengthCompOutput = createOutputVariable({control : CONTROL_FORCE,
  onchange: function() {
    state.tcpIsActive = toolLengthCompOutput.getCurrent() == 43.4 || toolLengthCompOutput.getCurrent() == 43.5;
    state.lengthCompensationActive = toolLengthCompOutput.getCurrent() != 49;
  }
}, gFormat);

function getOffsetCode() {
  if (!getSetting("outputToolLengthCompensation", true) && toolLengthCompOutput.isEnabled()) {
    state.lengthCompensationActive = true; // always assume that length compensation is active
    toolLengthCompOutput.disable();
  }
  var offsetCode = 43;
  if (tcp.isSupportedByOperation) {
    offsetCode = machineConfiguration.isMultiAxisConfiguration() ? 43.4 : 43.5;
  }
  return toolLengthCompOutput.format(offsetCode);
}
// <<<<< INCLUDED FROM include_files/getOffsetCode_fanuc.cpi
// >>>>> INCLUDED FROM include_files/disableLengthCompensation_fanuc.cpi
function disableLengthCompensation(force) {
  if (state.lengthCompensationActive || force) {
    if (force) {
      toolLengthCompOutput.reset();
    }
    if (!getSetting("allowCancelTCPBeforeRetracting", false)) {
      validate(state.retractedZ, "Cannot cancel tool length compensation if the machine is not fully retracted.");
    }
    writeBlock(toolLengthCompOutput.format(49));
  }
}
// <<<<< INCLUDED FROM include_files/disableLengthCompensation_fanuc.cpi
// >>>>> INCLUDED FROM include_files/parseSpatialProperties.cpi
function parseSpatialProperties() {
  for (property in properties) {
    if (properties[property].kind && properties[property].kind == "spatial") {
      if (properties[property].type != "string") {
        error(localize("Spatial unit properties must be defined with a type of \"string\"."));
      }
      if (properties[property].scope.indexOf("operation") != -1) {
        error(localize("Spatial properties with scope \"operation\" are currently not supported."));
      }
      var text = getProperty(property).toString().toUpperCase();
      var unitStr = text.replace(/[^A-Z]/g, "");
      var value = text.slice(0, text.length - 2);

      if (unitStr != "IN" && unitStr != "MM") {
        error(subst(localize("Unsupported unit \"%1\" entered for property \"%2\". Only 'IN' and 'MM' are supported."), unitStr, property));
      }
      if (value.indexOf(",") != -1) {
        error(subst(localize("Invalid decimal separator 'comma' entered for property \"%1\". Only 'point' is supported."), property));
      }
      properties[property].value = Number(value);
      if (isNaN(properties[property].value)) {
        error(subst(localize("Invalid numeric value of \"%1\" entered for property \"%2\"."), value, property));
      }
      setProperty(property, properties[property].value *= (unitStr == "IN" && unit == MM) ? 25.4 :
        ((unitStr == "MM" && unit == IN) ? 1 / 25.4 : 1)
      );
    }
  }
}
// <<<<< INCLUDED FROM include_files/parseSpatialProperties.cpi
