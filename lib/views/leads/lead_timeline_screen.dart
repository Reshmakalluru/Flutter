import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../Controller/leads_controller.dart';
import '../../models/model_leadDetails.dart';
import '../../models/model_leadsource.dart';
import '../../models/model_LeadStatus.dart';
import '../../models/model_customColumn.dart';
import 'package:leads_manager/utils/snapPeNetworks.dart';


extension SafeFirstWhere<E> on List<E> {
  E? safeFirstWhere(bool Function(E element) test) {
    for (final e in this) {
      try {
        if (test(e)) return e;
      } catch (_) {}
    }
    return null;
  }
}


class LeadTimelineScreen extends StatefulWidget {
  final int leadId;
  final List<CustomColumn>? customColumns;

  const LeadTimelineScreen({
    super.key,
    required this.leadId,
    this.customColumns,
  });

  @override
  State<LeadTimelineScreen> createState() => _LeadTimelineScreenState();
}

class _LeadTimelineScreenState extends State<LeadTimelineScreen> {
  List<Map<String, dynamic>> _events = [];
  bool loading = true;

  List<AllLeadsStatus> _statusMasters = [];
  List<LeadSource> _sourceMasters = [];
  List<CustomColumn> _customDefs = [];
  static const List<String> ignoreKeys = [
    "lastModifiedTime",
    "lastModifiedBy",
  ];

  final LeadController leadController = Get.find<LeadController>();

  final Color fromColor = Colors.grey.shade700;
  final Color toColor = Colors.green.shade700;

  static const Map<String, String> topLevelLabels = {
    "assignedTo": "Assigned To Updated",
    "statusId": "Status Updated",
    "sourceId": "Source Updated",
    "priorityId": "Priority Updated",
    "customerName": "Lead Name Updated",
    "potentialDealValue": "Potential Deal Value Updated",
  };

  static const List<String> keysToDetect = [
    "assignedTo",
    "assignedBy",
    "statusId",
    "sourceId",
    "priorityId",
    "customerName",
    "potentialDealValue"
  ];

  @override
  void initState() {
    super.initState();
    _loadMastersThenTimeline();
  }

  Future<void> _loadMastersThenTimeline() async {
    setState(() => loading = true);

    try {
      final results = await Future.wait([
        getAllLeadsStatus(),
        fetchLeadSources(),
        fetchCustomColumns(widget.leadId, false),
      ]);

      // STATUS MASTERS
      _statusMasters = (results[0] as List)
          .map((e) {
        if (e is AllLeadsStatus) return e;
        if (e is Map)
          return AllLeadsStatus.fromJson(Map<String, dynamic>.from(e));
        return null;
      })
          .whereType<AllLeadsStatus>()
          .toList();

      // SOURCE MASTERS
      _sourceMasters = (results[1] as List).map((e) {
        if (e is LeadSource) return e;
        return LeadSource.fromJson(Map<String, dynamic>.from(e));
      }).toList();

      // CUSTOM COLUMN DEFINITIONS
      _customDefs = (results[2] as List<CustomColumn>);

      // Load Timeline
      await loadTimeline();
    } catch (e, st) {
      debugPrint("MASTER LOAD ERROR: $e\n$st");
      setState(() {
        loading = false;
        _events = [];
      });
    }
  }

  Future<void> loadTimeline() async {
    try {
      final raw = await SnapPeNetworks().getLeadEvents(widget.leadId);
      final list = _normalizeEvents(raw);

      list.sort((a, b) {
        final at = DateTime
            .tryParse(a["createdOn"] ?? "")
            ?.millisecondsSinceEpoch ?? 0;
        final bt = DateTime
            .tryParse(b["createdOn"] ?? "")
            ?.millisecondsSinceEpoch ?? 0;
        return bt.compareTo(at);
      });

      setState(() {
        _events = list;
        loading = false;
      });
    } catch (e) {
      debugPrint("TIMELINE ERROR: $e");
      setState(() => loading = false);
    }
  }

  List<Map<String, dynamic>> _normalizeEvents(dynamic raw) {
    try {
      if (raw == null) return [];

      if (raw is List) {
        return raw
            .map((e) =>
        e is Map
            ? Map<String, dynamic>.from(e)
            : Map<String, dynamic>.from(jsonDecode(e)))
            .toList();
      }

      if (raw is String) return _normalizeEvents(jsonDecode(raw));

      if (raw is Map && raw.containsKey("leadEvents")) {
        return _normalizeEvents(raw["leadEvents"]);
      }
    } catch (_) {}

    return [];
  }

  dynamic _parseMaybeJson(dynamic v) {
    if (v == null) return null;
    if (v is Map || v is List) return v;

    if (v is String) {
      final s = v.trim();
      if ((s.startsWith("{") && s.endsWith("}")) ||
          (s.startsWith("[") && s.endsWith("]"))) {
        try {
          return jsonDecode(s);
        } catch (_) {}
      }
      return s;
    }

    return v;
  }

  dynamic _extractKey(dynamic obj, String key) {
    if (obj is Map && obj.containsKey(key)) return obj[key];
    return null;
  }

  String _safeJson(dynamic v) {
    try {
      if (v == null) return "null";
      if (v is String) return v;
      return jsonEncode(v);
    } catch (_) {
      return v.toString();
    }
  }

  Map<String, Map<String, dynamic>> detectChanges(Map<String, dynamic> event) {
    final from = _parseMaybeJson(event["from"]) ?? {};
    final to = _parseMaybeJson(event["to"]) ?? {};

    final changes = <String, Map<String, dynamic>>{};

    final allKeys = <String>{
      ...(from is Map ? from.keys : []),
      ...(to is Map ? to.keys : []),
    };

    for (final key in allKeys) {
      if (ignoreKeys.contains(key)) continue;

      final fv = (from is Map) ? from[key] : null;
      final tv = (to is Map) ? to[key] : null;

      if (_safeJson(fv) == _safeJson(tv)) continue;

      String? systemLabel = topLevelLabels[key];

      if (key.toLowerCase().contains("customcolumn")) {
        changes[key] = {
          "label": resolveCustomColumnLabel(key),
          "from": fv,
          "to": tv,
        };
      } else if (systemLabel != null) {
        changes[key] = {
          "label": systemLabel,
          "from": fv,
          "to": tv,
        };
      } else {
        // normal fields like country, fullAddress, pincode
        changes[key] = {
          "label": _friendlyKeyLabel(key),
          "from": fv,
          "to": tv,
        };
      }
    }

    return changes;
  }

  String resolveCustomColumnLabel(String key) {
    final number = key.replaceAll(RegExp(r'[^0-9]'), '');

    for (final c in widget.customColumns ?? []) {
      final colNum = c.columnName?.replaceAll(RegExp(r'[^0-9]'), '');
      if (number == colNum) return c.displayName ?? key;
    }
    return key;
  }

  String formatDateSafe(dynamic v) {
    if (v == null) return "-";

    try {
      final dt = DateTime.parse(v.toString()).toLocal();
      return DateFormat("dd MMM yyyy, h:mm a").format(dt);
    } catch (_) {
      return v.toString();
    }
  }

  String updatedByFor(Map<String, dynamic> e) {
    final by = e["lastModifiedBy"] ?? e["modifiedBy"] ?? e["createdBy"];
    if (by == null) return "-";

    if (by is Map) {
      final fn = by["firstName"]?.toString() ?? "";
      final ln = by["lastName"]?.toString() ?? "";
      if (fn.isNotEmpty || ln.isNotEmpty) return "$fn $ln".trim();
      return by["userName"]?.toString() ?? "-";
    }

    return by.toString();
  }

  String shortPreviewFor(Map<String, dynamic> event) {
    final changes = detectChanges(event);

    if (changes.isEmpty) return updatedByFor(event);

    // ONE CHANGE ONLY
    if (changes.length == 1) {
      final key = changes.keys.first;
      final toVal = changes[key]!["to"];

      switch (key) {
        case "assignedTo":
          return resolveUserName(toVal);
        case "statusId":
          return resolveStatusName(toVal);
        case "sourceId":
          return resolveSourceName(toVal);
        case "priorityId":
          return resolvePriorityName(toVal);
        case "potentialDealValue":
          return "₹${toVal.toString()}";

        default:
        // CUSTOM COLUMN
          if (key.contains("customColumn")) {
            final label = resolveCustomColumnLabel(key);
            final text = (toVal == null || toVal
                .toString()
                .trim()
                .isEmpty)
                ? "-"
                : (toVal.toString().contains("T")
                ? formatDateSafe(toVal)
                : toVal.toString());
            return "$label: $text";
          }

          return toVal?.toString() ?? "-";
      }
    }

    // MULTIPLE CHANGES
    return changes.keys.map((k) {
      return topLevelLabels[k] ?? resolveCustomColumnLabel(k);
    }).join(", ");
  }

  IconData _iconForEvent(Map<String, dynamic> event) {
    final ch = detectChanges(event);

    if (ch.containsKey("statusId")) return Icons.flag;
    if (ch.containsKey("assignedTo")) return Icons.person;
    if (ch.containsKey("sourceId")) return Icons.source;
    if (ch.containsKey("priorityId")) return Icons.trending_up;

    if (ch.keys.any((k) => k.contains("customColumn"))) {
      return Icons.edit_note;
    }

    if (ch.length > 1) return Icons.auto_fix_high;

    return Icons.update;
  }

  Color _iconColorForEvent(Map<String, dynamic> event) {
    final ch = detectChanges(event);

    if (ch.containsKey("statusId")) return Colors.blue;
    if (ch.containsKey("assignedTo")) return Colors.orange;
    if (ch.containsKey("sourceId")) return Colors.green;
    if (ch.containsKey("priorityId")) return Colors.redAccent;

    if (ch.keys.any((k) => k.contains("customColumn"))) return Colors.purple;

    if (ch.length > 1) return Colors.teal;

    return Colors.grey;
  }

  Widget colorfulIcon(IconData icon, Color iconColor) {
    return Container(
      padding: EdgeInsets.all(8),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: iconColor.withOpacity(0.15),
      ),
      child: Icon(
        icon,
        color: iconColor,
        size: 18,
      ),
    );
  }

  String resolveUserName(dynamic u) {
    final users = leadController.assignedTo.toList();

    if (u == null) return "-";

    if (u is Map) {
      if (u["firstName"] != null) {
        return "${u["firstName"]} ${u["lastName"] ?? ""}".trim();
      }
      final id = u["userId"] ?? u["id"];
      final match = users.safeFirstWhere((x) => x.id == id || x.userId == id);
      return match != null
          ? "${match.firstName} ${match.lastName}".trim()
          : id.toString();
    }

    if (u is int) {
      final match = users.safeFirstWhere((x) => x.id == u || x.userId == u);
      return match != null
          ? "${match.firstName} ${match.lastName}".trim()
          : u.toString();
    }

    if (u is String) return u;

    return u.toString();
  }

  String resolveAssignedBy(dynamic u) {
    if (u == null) return "-";

    if (u is Map) {
      final first = u["firstName"]?.toString() ?? "";
      final last = u["lastName"]?.toString() ?? "";
      final full = "$first $last".trim();
      if (full.isNotEmpty) return full;

      return u["userName"]?.toString() ?? "-";
    }

    return u.toString();
  }

  String resolveStatusName(dynamic v) {
    if (v == null) return "-";

    if (v is Map) {
      if (v["statusName"] != null) return v["statusName"];
      if (v["id"] != null) return resolveStatusName(v["id"]);
    }

    if (v is int) {
      final m = _statusMasters.safeFirstWhere((s) => s.id == v);
      return m?.statusName ?? v.toString();
    }

    return v.toString();
  }

  String resolveSourceName(dynamic v) {
    if (v == null) return "-";

    if (v is Map) {
      if (v["sourceName"] != null) return v["sourceName"];
      if (v["id"] != null) return resolveSourceName(v["id"]);
    }

    if (v is int) {
      final m = _sourceMasters.safeFirstWhere((s) => s.id == v);
      return m?.sourceName ?? v.toString();
    }

    return v.toString();
  }

  String resolvePriorityName(dynamic v) {
    if (v == null) return "-";

    if (v is Map && v["name"] != null) return v["name"].toString();

    return v.toString();
  }

  String headerForEvent(Map<String, dynamic> event) {
    final ch = detectChanges(event);

    if (ch.isEmpty) {
      final et = event["eventType"];
      if (et is Map && et["name"] != null)
        return _friendlyEventName(et["name"]);
      if (et is String) return _friendlyEventName(et);
      return "Lead Updated";
    }

    if (ch.length == 1) {
      final key = ch.keys.first;
      if (topLevelLabels.containsKey(key)) return topLevelLabels[key]!;
      if (key.contains("customColumn")) return "Custom Column Updated";
    }

    return "Lead Updated";
  }

  String _friendlyEventName(String raw) {
    return raw
        .replaceAll("_", " ")
        .split(" ")
        .map((w) =>
    w.isNotEmpty
        ? "${w[0].toUpperCase()}${w.substring(1)}"
        : "")
        .join(" ");
  }

  String _friendlyKeyLabel(String key) {
    if (key.isEmpty) return key;

    // Convert camelCase → camel Case
    String spaced = key.replaceAllMapped(
      RegExp(r'([a-z0-9])([A-Z])'),
          (m) => '${m.group(1)} ${m.group(2)}',
    );

    // Replace underscores
    spaced = spaced.replaceAll("_", " ");

    // Capitalize words
    return spaced.split(" ").map((w) {
      if (w.isEmpty) return "";
      return "${w[0].toUpperCase()}${w.substring(1)}";
    }).join(" ");
  }

  String _prettySingleLine(dynamic v) {
    if (v == null) return "-";
    final s = v.toString().trim();
    if (s.isEmpty) return "-";
    return s.contains("T") ? formatDateSafe(s) : s;
  }

  void _showDetailsDialog(BuildContext ctx, Map<String, dynamic> event) {
    final changes = detectChanges(event);

    final createdOnRaw =
        event["createdOn"]?.toString() ?? event["lastModifiedOn"]?.toString();
    final createdPretty = formatDateSafe(createdOnRaw);

    showDialog(
      context: ctx,
      builder: (_) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          insetPadding: EdgeInsets.symmetric(horizontal: 24),
          child: Container(
            width: 450,
            height: 800,
            padding: EdgeInsets.all(16),
            child: Column(
              children: [
                // ---------------- HEADER ----------------
                Row(
                  children: [
                    Icon(Icons.info_outline, size: 20, color: Colors.blueGrey),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        headerForEvent(event),
                        style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),

                // ⭐ Added modified time exactly like before
                SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    createdPretty,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ),

                SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    "Changed by: ${updatedByFor(event)}",
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                  ),
                ),

                SizedBox(height: 12),
                Divider(height: 1),

                // ---------------- SCROLLABLE CONTENT ----------------
                Expanded(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: changes.isEmpty
                          ? Text("No changes detected",
                          style: TextStyle(fontSize: 13))
                          : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: changes.entries.map((ch) {
                          final key = ch.key;
                          final from = ch.value["from"];
                          final toVal = ch.value["to"];

                          String label = ch.value["label"] ??
                              topLevelLabels[key] ??
                              resolveCustomColumnLabel(key);

                          String fromDisplay = "-";
                          String toDisplay = "-";

                          // ---------- MAP FIELD -> FRIENDLY NAMES ----------
                          if (key == "statusId") {
                            fromDisplay = resolveStatusName(from);
                            toDisplay = resolveStatusName(toVal);
                          } else if (key == "sourceId") {
                            fromDisplay = resolveSourceName(from);
                            toDisplay = resolveSourceName(toVal);
                          } else if (key == "priorityId") {
                            fromDisplay = resolvePriorityName(from);
                            toDisplay = resolvePriorityName(toVal);
                          } else if (key == "assignedTo") {
                            fromDisplay = resolveUserName(from);
                            toDisplay = resolveUserName(toVal);
                          } else if (key.contains("custom")) {
                            label = resolveCustomColumnLabel(key);
                            fromDisplay = _prettyValue(from);
                            toDisplay = _prettyValue(toVal);
                          } else if (key == "assignedBy") {
                            fromDisplay = resolveAssignedBy(from);
                            toDisplay = resolveAssignedBy(toVal);
                          } else {
                            fromDisplay = _prettyValue(from);
                            toDisplay = _prettyValue(toVal);
                          }

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label,
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14)),
                                SizedBox(height: 6),

                                // ---------------- FULL WIDTH BLOCK ----------------
                                Container(
                                  width: double.infinity,
                                  padding: EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Text("FROM",
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600)),
                                      SizedBox(height: 4),
                                      Text(fromDisplay,
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: Colors.grey.shade700)),

                                      SizedBox(height: 10),

                                      Text("TO",
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600)),
                                      SizedBox(height: 4),
                                      Text(
                                        toDisplay,
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: Colors.green.shade700,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),

                // ---------------- FOOTER CLOSE BUTTON ----------------
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text("Close"),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _prettyValue(dynamic v) {
    if (v == null) return "-";
    final s = v.toString().trim();
    if (s.isEmpty) return "-";
    return s.contains("T") ? formatDateSafe(s) : s;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Timeline"),
        backgroundColor: Colors.blue,
        actions: [
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: () => _loadMastersThenTimeline(),
          )
        ],
      ),
      body: loading
          ? Center(child: CircularProgressIndicator())
          : _events.isEmpty
          ? Center(child: Text("No timeline events"))
          : ListView.builder(
        padding: EdgeInsets.all(16),
        itemCount: _events.length,
        itemBuilder: (context, index) {
          final e = _events[index];

          DateTime dt;
          try {
            dt = DateTime.parse(e["createdOn"] ?? "").toLocal();
          } catch (_) {
            dt = DateTime.now();
          }

          final header = headerForEvent(e);
          final preview = shortPreviewFor(e);
          final timeText = formatDateSafe(e["createdOn"]);
          final updatedBy = updatedByFor(e);

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // -----------------------
              // LEFT DATE COLUMN
              // -----------------------
              SizedBox(
                width: 60,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      DateFormat("MMM").format(dt),
                      style: TextStyle(
                          fontSize: 11, color: Colors.grey.shade600),
                    ),
                    SizedBox(height: 6),
                    Container(
                      padding: EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        DateFormat("dd").format(dt),
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),

              // -----------------------
              // TIMELINE LINE + ICON
              // -----------------------
              Container(
                margin: EdgeInsets.only(left: 10, right: 12, top: 4),
                child: Column(
                  children: [
                    Container(
                        width: 2, height: 18, color: Colors.blue.shade100),
                    SizedBox(height: 4),
                    colorfulIcon(_iconForEvent(e), _iconColorForEvent(e)),
                    SizedBox(height: 4),
                    Container(
                        width: 2, height: 60, color: Colors.blue.shade100),
                  ],
                ),
              ),

              Expanded(
                child: Container(
                  padding: EdgeInsets.all(12),
                  margin: EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black12,
                          blurRadius: 6,
                          offset: Offset(0, 2))
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header + Preview
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              header,
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              preview,
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade600),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 8),

                      // Updated by + Time
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              "By $updatedBy",
                              style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade800),
                            ),
                          ),
                          Text(
                            timeText,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade500),
                          ),
                        ],
                      ),

                      SizedBox(height: 8),

                      Builder(
                        builder: (_) {
                          final ch = detectChanges(e);

                          if (ch.isEmpty) return SizedBox.shrink();
                          if (ch.length > 1) {
                            return Text(
                              "Top changes: ${ch.keys.map((key) {
                                return topLevelLabels[key] ??
                                    resolveCustomColumnLabel(key);
                              }).join(', ')}",
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade700),
                            );
                          }

                          return SizedBox.shrink();
                        },
                      ),

                      Builder(
                        builder: (_) {
                          final header = headerForEvent(e);

                          final hideDetails =
                              header == "Lead Created" ||
                                  header == "Lead Note Added" ||
                                  header == "Lead Status Updated";

                          if (hideDetails) return SizedBox.shrink();

                          return Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => _showDetailsDialog(context, e),
                              child: Text("Show details"),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

