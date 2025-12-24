import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:intl/intl.dart';
import 'package:leads_manager/helper/SharedPrefsHelper.dart';
import '../../domainvariables.dart';
import '../../helper/networkHelper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:persistent_bottom_nav_bar/persistent_bottom_nav_bar.dart';

import '../../main.dart';
import '../../models/model_lead.dart';
import '../leads/leadDetails/leadDetails.dart';
import '../leads/leadsScreen.dart';


class AdvancedDashboard extends StatefulWidget {
  final PersistentTabController tabController;

  const AdvancedDashboard({
    Key? key,
    required this.tabController,
  }) : super(key: key);

  @override
  State<AdvancedDashboard> createState() => _AdvancedDashboardState();
}

class _AdvancedDashboardState extends State<AdvancedDashboard> {
  bool isTaskMode = true;
  bool isLoading = false;
  static const double _userOverlayExtraWidth = 80;
  String selectedPeriod = "This Month";
  String followupPeriod = "Today";

  bool showOnlyNonZeroCards = false;
  static const Color kCornflowerBlue = Color(0xFF6495ED);

  List<Map<String, dynamic>> statusCards = [];
  List<dynamic> followups = [];

  final LayerLink _userLayerLink = LayerLink();
  OverlayEntry? _userOverlay;

  List<String> allTaskStatuses = [];
  List<String> allLeadStatuses = [];
  List<String> selectedStatuses = [];

  String clientGroupId = "";
  String userId = "";
  String token = "";

  DateTime? customStart;
  DateTime? customEnd;

  bool isAdmin = false;

  String loggedInUserId = "";
  String? selectedUserName;
  final GlobalKey _userDropdownKey = GlobalKey();
  String? selectedUserId;
  bool isAllUsers = false;
  List<Map<String, String>> usersList = [];

  DateTime? followupCustomStart;
  DateTime? followupCustomEnd;
  DateTime? summaryStartDate;
  DateTime? summaryEndDate;

  final List<List<Color>> gradients = const [
    [Color(0xFF8E2DE2), Color(0xFF4A00E0)],
    [Color(0xFF11998E), Color(0xFF38EF7D)],
    [Color(0xFFFF512F), Color(0xFFF09819)],
    [Color(0xFFFC5C7D), Color(0xFF6A82FB)],
    [Color(0xFF36D1DC), Color(0xFF5B86E5)],
  ];

  @override
  void initState() {
    super.initState();
    initDashboard();
  }

  Future<void> initDashboard() async {
    clientGroupId = SharedPrefsHelper().getClientId() ?? "";
    token = await SharedPrefsHelper().getToken() ?? "";

    loggedInUserId = SharedPrefsHelper().getMerchantUserId() ?? "";
    selectedUserId = loggedInUserId;
    selectedUserName = SharedPrefsHelper().getUserName() ?? "User";
    isAllUsers = false;
    final roleId = SharedPrefsHelper().getLoggedInRoleId();
    isAdmin = roleId == 4;

    debugPrint("🔐 roleId=$roleId | isAdmin=$isAdmin");

    if (isAdmin) {
      await loadUsers();
    }

    await loadTaskStatusMaster();
    await loadLeadStatusMaster();
    await applyPeriod(selectedPeriod);
  }

  Future<void> applyPeriod(String period) async {
    setState(() {
      selectedPeriod = period;
      isLoading = true;
    });

    DateTime now = DateTime.now();
    late DateTime start;
    late DateTime end;

    switch (period) {
      case "Today":
        start = DateTime(now.year, now.month, now.day, 0, 0, 0);
        end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
        break;

      case "This Week":
        start = DateTime(now.year, now.month, now.day)
            .subtract(Duration(days: now.weekday - 1));
        end = now;
        break;

      case "This Month":
        start = DateTime(now.year, now.month, 1, 0, 0, 0);
        end = now;
        break;

      case "This Year":
        start = DateTime(now.year, 1, 1, 0, 0, 0);
        end = now; // ✅ FIXED
        break;

      case "Custom":
        if (customStart == null || customEnd == null) {
          // fallback to Today
          start = DateTime(now.year, now.month, now.day, 0, 0, 0);
          end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
        } else {
          start = DateTime(
            customStart!.year,
            customStart!.month,
            customStart!.day,
            0, 0, 0,
          );
          end = DateTime(
            customEnd!.year,
            customEnd!.month,
            customEnd!.day,
            23, 59, 59,
          );
        }
        break;

      default:
        start = now;
        end = now;
    }

    summaryStartDate = start;
    summaryEndDate = end;

    await loadSummary(start, end);
    await loadFollowups();

    setState(() => isLoading = false);
  }

  Future<void> loadUsers() async {
    final clientGroupName =
        await SharedPrefsHelper().getClientGroupName() ?? "";

    final url =
        "https://${Globals.DomainPointer}/snappe-services/rest/v1/merchants/"
        "$clientGroupName/users"
        "?isInternal=true&isSkip=true&isPrivilageRequired=false";

    final res = await NetworkHelper().request(
      RequestType.get,
      Uri.parse(url),
    );

    if (res == null || res.statusCode != 200) return;

    final decoded = jsonDecode(res.body);
    final List list = decoded["users"] ?? [];

    usersList = list
        .where((u) => u["isEnabled"] == true)
        .map<Map<String, String>>((u) => {
      "id": u["userId"].toString(),
      "name":
      "${u["firstName"] ?? ""} ${u["lastName"] ?? ""}".trim(),
    })
        .toList();

    setState(() {});
  }

  Future<void> pickCustomRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (range != null) {
      customStart = range.start;
      customEnd = range.end;
      applyPeriod("Custom");
    }
  }

  Future<void> loadSummary(DateTime start, DateTime end) async {
    final reportId = isTaskMode ? "9" : "12";

    final String url =
        "https://${Globals.DomainPointer}/dashboard-services/rest/v1/reports/"
        "$clientGroupId/$loggedInUserId/report/$reportId"
        "?start_time=${DateFormat("yyyy-MM-dd").format(start)}"
        "&end_time=${DateFormat("yyyy-MM-dd").format(end)}"
        "&basedOn=lastModifiedTime"
        "${isAllUsers ? "" : "&filters={\"assigned_to\":$selectedUserId}"}"
        "&token=$token";

    final res = await NetworkHelper().request(
      RequestType.get,
      Uri.parse(url),
      dissmissonTap: false,
    );

    final List result =
    res != null ? jsonDecode(res.body)["result"] ?? [] : [];

    /// Build count map from API response
    final Map<String, int> countMap = {};
    for (final e in result) {
      final status = e["status"]?.toString();
      if (status != null && status.isNotEmpty) {
        countMap[status] = e["count"] ?? 0;
      }
    }

    ///  Choose correct master list
    final List<String> masterStatuses =
    isTaskMode ? allTaskStatuses : allLeadStatuses;
    print("MASTER STATUSES USED: $masterStatuses");
    final List<Map<String, dynamic>> withData = [];
    final List<Map<String, dynamic>> withoutData = [];

    for (final status in masterStatuses) {
      final card = {
        "title": status,
        "count": countMap[status] ?? 0,
      };

      if ((card["count"] as int) > 0) {
        withData.add(card);
      } else {
        withoutData.add(card);
      }
    }
    withData.sort((a, b) => (b["count"] as int).compareTo(a["count"] as int));
    statusCards = [...withData, ...withoutData];
    print("🃏 FINAL STATUS CARDS: $statusCards");

    setState(() {});
  }

  Future<List<dynamic>> fetchDashboardLeads({required String status, required int page, int size = 20,}) async {
    final clientGroupName =
        await SharedPrefsHelper().getClientGroupName() ?? "";

    final int startSec =
        summaryStartDate!.millisecondsSinceEpoch ~/ 1000;
    final int endSec =
        summaryEndDate!.millisecondsSinceEpoch ~/ 1000;

    final url =
        "https://${Globals.DomainPointer}/snappe-services/rest/v1/merchants/"
        "$clientGroupName/filter-leads"
        "?page=$page"
        "&size=$size"
        "&isKanban=true"
        "&status=$status"
        "${isAllUsers ? "" : "&assignedTo=$selectedUserId"}"
        "&modifiedFrom=$startSec"
        "&modifiedTo=$endSec";

    final res = await NetworkHelper().request(
      RequestType.get,
      Uri.parse(url),
    );

    if (res != null && res.statusCode == 200) {
      return jsonDecode(res.body)["leadsSummary"] ?? [];
    }
    return [];
  }

  Future<List<dynamic>> fetchDashboardTasks({required String status, required int page, int size = 20,}) async {
    final clientGroupName =
        await SharedPrefsHelper().getClientGroupName() ?? "";

    final start = summaryStartDate!;
    final end = summaryEndDate!;

    final url =
        "https://${Globals.DomainPointer}/snappe-services/rest/v1/merchants/"
        "$clientGroupName/task-filter"
        "?status=$status"
        "${isAllUsers ? "" : "&assignedTo=$selectedUserId"}"
        "&endFrom=${start.millisecondsSinceEpoch ~/ 1000}"
        "&endTo=${end.millisecondsSinceEpoch ~/ 1000}"
        "&page=$page"
        "&size=$size";

    final res = await NetworkHelper().request(
      RequestType.get,
      Uri.parse(url),
    );

    if (res != null && res.statusCode == 200) {
      return jsonDecode(res.body)["tasks"] ?? [];
    }
    return [];
  }

  Future<void> loadTaskStatusMaster() async {
    try {
      String clientGroupName = await SharedPrefsHelper().getClientGroupName() ?? "";
      final url =
          "https://${Globals.DomainPointer}/snappe-services/rest/v1/merchants/"
          "$clientGroupName/task-status";

      print("🔹 Task status master URL → $url");

      final res = await NetworkHelper().request(
        RequestType.get,
        Uri.parse(url),
      );

      if (res == null || res.statusCode != 200) {
        print("❌ Task status master failed");
        allTaskStatuses = [];
        return;
      }

      final decoded = jsonDecode(res.body);

      // ✅ This API returns `tasks`
      final List list = decoded["tasks"] ?? [];

      allTaskStatuses = list
          .map((e) => e["name"]?.toString() ?? "")
          .where((e) => e.isNotEmpty)
          .toList();

      print("✅ TASK MASTER STATUSES → $allTaskStatuses");
    } catch (e, s) {
      print("❌ Task master exception: $e");
      print(s);
      allTaskStatuses = [];
    }
  }

  Future<void> loadLeadStatusMaster() async {
    try {
      String clientGroupName = await SharedPrefsHelper().getClientGroupName() ?? "";
      final url =
          "https://${Globals.DomainPointer}/snappe-services/rest/v1/merchants/"
          "$clientGroupName/lead-status";

      print("🔹 Lead status master URL → $url");

      final res = await NetworkHelper().request(
        RequestType.get,
        Uri.parse(url),
      );

      if (res == null || res.statusCode != 200) {
        print("❌ Lead status master failed");
        allLeadStatuses = [];
        return;
      }

      final decoded = jsonDecode(res.body);
      print("🔍 RESPONSE KEYS = ${decoded.keys}");

      final List list = decoded["allLeadsStatus"] ?? [];

      allLeadStatuses = list
          .map((e) => e["statusName"]?.toString() ?? "")
          .where((e) => e.isNotEmpty)
          .toList();

      print("✅ LEAD MASTER STATUSES → $allLeadStatuses");
    } catch (e, s) {
      print("❌ Lead master exception: $e");
      print(s);
      allLeadStatuses = [];
    }
  }

  Future<void> loadFollowups() async {
    DateTime now = DateTime.now();
    late DateTime start;
    late DateTime end;

    switch (followupPeriod) {
      case "Today":
        start = DateTime(now.year, now.month, now.day);
        end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
        break;

      case "This Week":
        final monday = DateTime(now.year, now.month, now.day)
            .subtract(Duration(days: now.weekday - 1));
        start = DateTime(monday.year, monday.month, monday.day);
        end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
        break;

      case "This Month":
        start = DateTime(now.year, now.month, 1);
        end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
        break;

      case "Custom":
        if (followupCustomStart == null || followupCustomEnd == null) return;
        start = DateTime(
          followupCustomStart!.year,
          followupCustomStart!.month,
          followupCustomStart!.day,
        );
        end = DateTime(
          followupCustomEnd!.year,
          followupCustomEnd!.month,
          followupCustomEnd!.day,
          23, 59, 59,
        );
        break;

      default:
        start = DateTime(now.year, now.month, now.day);
        end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
    }

    final startSec = start.millisecondsSinceEpoch ~/ 1000;
    final endSec   = end.millisecondsSinceEpoch ~/ 1000;

    final clientGroupName =
        await SharedPrefsHelper().getClientGroupName() ?? "";

    final url =
        "https://${Globals.DomainPointer}/snappe-services/rest/v1/merchants/"
        "$clientGroupName/task-filter"
        "?type=Followup"
        "${isAllUsers ? "" : "&assignedTo=$selectedUserId"}"
        "&endFrom=$startSec&endTo=$endSec&page=0&size=2000";

    print("🟢 FOLLOWUP URL → $url");

    final res =
    await NetworkHelper().request(RequestType.get, Uri.parse(url));

    print("🟢 FOLLOWUP RESPONSE → $res");
    setState(() {
      followups =
      followups =
      res != null && res.statusCode == 200
          ? jsonDecode(res.body)["tasks"] ?? []
          : [];
    });
  }

  String _formatEndDate(dynamic endTime) {
    DateTime dt;

    if (endTime is String) {
      dt = DateTime.parse(endTime);
    } else if (endTime is int && endTime < 10000000000) {
      dt = DateTime.fromMillisecondsSinceEpoch(endTime * 1000);
    } else if (endTime is int) {
      dt = DateTime.fromMillisecondsSinceEpoch(endTime);
    } else {
      return "";
    }

    final now = DateTime.now();
    final isToday =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;

    return isToday ? "Today" : DateFormat("dd MMM").format(dt);
  }

  Widget buildFiltersRow() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          /// STATUS
          Expanded(
            child: buildStatusFilter(),
          ),
          const SizedBox(width: 10),

          /// USER (admin only)
          if (isAdmin)
            Expanded(
              child: buildUserDropdown(),
            ),

          if (isAdmin) const SizedBox(width: 10),

          /// PERIOD
          Expanded(
            child: buildPeriodSelector(),
          ),
        ],
      ),
    );
  }

  Widget buildStatusFilter() {
    final badgeCount = selectedStatuses.length;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          debugPrint("STATUS FILTER TAPPED"); // ✅ will print now
          showStatusBottomSheet(
            isTaskMode ? allTaskStatuses : allLeadStatuses,
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 6,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.filter_alt_outlined, size: 14),
              const SizedBox(width: 8),

              /// TEXT
              Expanded(
                child: Text(
                  selectedStatuses.isEmpty
                      ? "Filter Status"
                      : selectedStatuses.join(", "),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12, // ✅ reduced
                  ),
                ),
              ),

              /// 🔴 BADGE (NO STACK, NO POSITIONED)
              if (badgeCount > 0)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    "$badgeCount",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildPeriodSelector() {
    return PopupMenuButton<String>(
      onSelected: (period) async => applyPeriod(period),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Colors.black12,
              blurRadius: 6,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.date_range, size: 14),
            const SizedBox(width: 6),

            /// TEXT — ellipsis handled
            Expanded(
              child: Text(
                selectedPeriod,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),

            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
      itemBuilder: (_) => const [
        PopupMenuItem(value: "Today", child: Text("Today")),
        PopupMenuItem(value: "This Week", child: Text("This Week")),
        PopupMenuItem(value: "This Month", child: Text("This Month")),
        PopupMenuItem(value: "This Year", child: Text("This Year")),
        PopupMenuItem(value: "Custom", child: Text("Custom")),
      ],
    );
  }

  Widget buildUserDropdown() {
    return CompositedTransformTarget(
      link: _userLayerLink,
      child: InkWell(
        key: _userDropdownKey, // ✅ IMPORTANT
        borderRadius: BorderRadius.circular(14),
        onTap: _toggleUserOverlay,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 6,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.person_outline, size: 14),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAllUsers ? "All Users" : (selectedUserName ?? "User"),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12, // ✅ reduced
                  ),
                ),
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleUserOverlay() {
    if (_userOverlay != null) {
      _removeUserOverlay();
    } else {
      _showUserOverlay();
    }
  }

  void _removeUserOverlay() {
    _userOverlay?.remove();
    _userOverlay = null;
  }

  void _showUserOverlay() {
    final RenderBox box =
    _userDropdownKey.currentContext!.findRenderObject() as RenderBox;
    final double buttonWidth = box.size.width;

    final double overlayWidth =
        buttonWidth + _userOverlayExtraWidth; // ✅ wider than button

    _userOverlay = OverlayEntry(
      builder: (context) {
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _removeUserOverlay,
          child: Stack(
            children: [
              CompositedTransformFollower(
                link: _userLayerLink,
                showWhenUnlinked: false,
                offset: const Offset(0, 48),
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(14),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: 320,
                      minWidth: overlayWidth, // ✅ wider
                      maxWidth: overlayWidth, // ✅ wider
                    ),
                    child: ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shrinkWrap: true,
                      children: [
                        _userTile(
                          title: "All Users",
                          active: isAllUsers,
                          onTap: () => _selectUser(null, "All Users"),
                        ),
                        const Divider(height: 1),
                        ...usersList.map(
                              (u) => _userTile(
                            title: u["name"]!,
                            active: selectedUserId == u["id"],
                            onTap: () =>
                                _selectUser(u["id"], u["name"]!),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    Overlay.of(context).insert(_userOverlay!);
  }

  Widget _userTile({
    required String title,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: active ? kCornflowerBlue : Colors.transparent,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? Colors.white : Colors.black87,
                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            if (active)
              const Icon(Icons.check, color: Colors.white, size: 16),
          ],
        ),
      ),
    );
  }

  void _selectUser(String? id, String name) async {
    _removeUserOverlay();

    setState(() {
      if (id == null) {
        isAllUsers = true;
        selectedUserId = null;
        selectedUserName = "All Users";
      } else {
        isAllUsers = false;
        selectedUserId = id;
        selectedUserName = name;
      }
    });

    await applyPeriod(selectedPeriod);
  }

  Widget buildTabs() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _tab("Tasks", isTaskMode, () {
            setState(() {
              isTaskMode = true;
              selectedStatuses.clear();
            });
            applyPeriod(selectedPeriod);
          }),
          const SizedBox(width: 30),
          _tab("Leads", !isTaskMode, () {
            setState(() {
              isTaskMode = false;
              selectedStatuses.clear();
            });
            applyPeriod(selectedPeriod);
          }),
        ],
      ),
    );
  }

  Widget _tab(String title, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: active ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(top: 4),
            height: 3,
            width: active ? 30 : 0,
            decoration: BoxDecoration(
              color: Colors.blue,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildStatusCards() {
    List<Map<String, dynamic>> filtered = selectedStatuses.isEmpty
        ? statusCards
        : statusCards
        .where((e) => selectedStatuses.contains(e["title"]))
        .toList();

    if (showOnlyNonZeroCards) {
      filtered = filtered.where((e) => (e["count"] ?? 0) > 0).toList();
    }

    if (filtered.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Chip(label: Text("No records found")),
      );
    }

    return SizedBox(
      height: 160,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: filtered.length,
        itemBuilder: (_, i) {
          final item = filtered[i];

          return GestureDetector(
            onTap: () {
              final status = item["title"];

              showDashboardResultsSheet(
                context: context,
                status: status,
              );
            },
            child: dashboardStatusCard(
              title: item["title"],
              count: item["count"],
              gradient: gradients[i % gradients.length],
            ),
          );
        },
      ),
    );
  }

  void showDashboardResultsSheet({
    required BuildContext context,
    required String status,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            maxChildSize: 0.95,
            builder: (context, scrollController) {
              return DashboardResultSheet(
                isTaskMode: isTaskMode,
                status: status,
                scrollController: scrollController, // 🔑 IMPORTANT
                fetchTasks: fetchDashboardTasks,
                fetchLeads: fetchDashboardLeads,
                taskCard: taskDashboardCard,
                leadCard: leadDashboardCard,
              );
            }
        );
      },
    );
  }

  void openFromDashboardItem({
    required bool isTask,
    required Map<String, dynamic> item,
  }) {
    if (isTask) {
      final taskId = item["id"]?.toString();
      if (taskId != null && taskId.isNotEmpty) {
        openTaskById(taskId); // existing method
      }
    } else {
      final leadId = item["id"];
      if (leadId != null) {
        Get.to(() => LeadDetails(
          lead: Lead(id: leadId),
          isNewLead: false,
        ));
      }
    }
  }

  String formatLeadTime(dynamic value) {
    if (value == null) return "";

    // API sends ISO string like 2025-09-10T05:44:04
    try {
      final dt = DateTime.parse(value.toString());
      return DateFormat("dd MMM yyyy, hh:mm a").format(dt);
    } catch (_) {
      return value.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [

          SliverAppBar(
            pinned: false,
            floating: false,
            snap: false,

            expandedHeight: 220,
            toolbarHeight: 0,
            collapsedHeight: 0,

            automaticallyImplyLeading: false,
            backgroundColor: Colors.transparent,

            flexibleSpace: LayoutBuilder(
              builder: (context, constraints) {
                final isCollapsed =
                    constraints.maxHeight <= 20; // now REALLY collapses

                final userName =
                    SharedPrefsHelper().getUserName() ?? "User";

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      "assets/images/advanced_dashboard_header.jpg",
                      fit: BoxFit.cover,
                    ),
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.black.withOpacity(0.6),
                            Colors.black.withOpacity(0.2),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 40, 16, 16),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "Hi $userName,",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (!isCollapsed)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text(
                                "Here’s an overview of your activities",
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          ///  DASHBOARD CONTENT
          SliverToBoxAdapter(
            child: Column(
              children: [
                buildFiltersRow(),
                buildTabs(),
                buildStatusCards(),
                const SizedBox(height: 20),
              ],
            ),
          ),

          /// 📌 FOLLOWUPS CARD
          SliverToBoxAdapter(
            child: buildFollowupsCard(),
          ),
        ],
      ),
    );
  }

  Widget buildFollowupsCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 14,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            /// HEADER
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  Text(
                    "Followups",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            /// PERIOD TABS
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: buildFollowupPeriodTabs(),
            ),

            const Divider(),

            /// LIST
            SizedBox(
              height: 420, // keeps card scrollable
              child: buildFollowupList(),
            ),
          ],
        ),
      ),
    );
  }

  void showStatusBottomSheet(List<String> statuses) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (context, setModalState) {
          final bool disableSelection = showOnlyNonZeroCards;
          final bool isSelectAllChecked =
              selectedStatuses.length == statuses.length && statuses.isNotEmpty;

          return Container(
            height: MediaQuery.of(context).size.height * 0.75,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              children: [
                /// ───── HEADER ─────
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  child: Column(
                    children: const [
                      SizedBox(
                        width: 40,
                        height: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                        ),
                      ),
                      SizedBox(height: 12),
                      Text(
                        "Status Filter",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),

                const Divider(height: 1),

                /// ───── CONTROLS CARD ─────
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        /// SELECT ALL
                        Row(
                          children: [
                            Checkbox(
                              value: isSelectAllChecked,
                              onChanged: disableSelection
                                  ? null
                                  : (checked) {
                                setModalState(() {
                                  if (checked == true) {
                                    selectedStatuses
                                      ..clear()
                                      ..addAll(statuses);
                                  } else {
                                    selectedStatuses.clear();
                                  }
                                });
                              },
                            ),
                            Text(
                              isSelectAllChecked
                                  ? "Unselect All"
                                  : "Select All",
                              style: TextStyle(
                                fontSize: 14,
                                color: disableSelection
                                    ? Colors.grey
                                    : Colors.black87,
                              ),
                            ),
                          ],
                        ),

                        /// ONLY WITH DATA
                        Row(
                          children: [
                            const Text(
                              "Only with data",
                              style: TextStyle(fontSize: 13),
                            ),
                            Switch(
                              value: showOnlyNonZeroCards,
                              onChanged: (v) {
                                setModalState(() {
                                  showOnlyNonZeroCards = v;
                                  if (v) selectedStatuses.clear();
                                });
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                /// ───── STATUS LIST ─────
                Expanded(
                  child: Opacity(
                    opacity: disableSelection ? 0.45 : 1,
                    child: AbsorbPointer(
                      absorbing: disableSelection,
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: statuses.length,
                        itemBuilder: (_, index) {
                          final status = statuses[index];

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border:
                              Border.all(color: Colors.grey.shade200),
                            ),
                            child: CheckboxListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              title: Text(
                                status,
                                style: const TextStyle(fontSize: 14),
                              ),
                              value: selectedStatuses.contains(status),
                              onChanged: (checked) {
                                setModalState(() {
                                  checked == true
                                      ? selectedStatuses.add(status)
                                      : selectedStatuses.remove(status);
                                });
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

                /// ───── BOTTOM ACTION BAR ─────
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 12,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      /// CLEAR
                      OutlinedButton(
                        onPressed: () {
                          setModalState(() {
                            selectedStatuses.clear();
                            showOnlyNonZeroCards = false;
                          });
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.red),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text("Clear"),
                      ),

                      const Spacer(),

                      /// APPLY
                      ElevatedButton(
                        onPressed: () {
                          setState(() {});
                          Navigator.pop(context);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kCornflowerBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 14,
                          ),

                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text("Apply"),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String formatCount(int count) {
    if (count >= 1000000) {
      return "${(count / 1000000).toStringAsFixed(1)}M";
    } else if (count >= 1000) {
      return "${(count / 1000).toStringAsFixed(1)}K";
    }
    return count.toString().padLeft(2, '0');
  }

  Widget leadDashboardCard(Map<String, dynamic> item) {
    final leadName = item["customerName"] ?? "Unnamed Lead";
    final mobile = item["mobileNumber"];
    final status = item["leadStatus"]?["statusName"] ?? "-";
    final assignedTo = item["assignedTo"]?["userName"];
    final createdOn = item["createdOn"];

    return InkWell(
      onTap: () => openFromDashboardItem(isTask: false, item: item),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            colors: [
              Colors.blue.shade50,
              Colors.blue.shade100.withOpacity(0.6),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.blue.withOpacity(0.15),
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              /// 🔵 NAME + MOBILE (PRIMARY)
              Text(
                mobile != null && mobile.toString().isNotEmpty
                    ? "$leadName • $mobile"
                    : leadName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.blue,
                ),
              ),

              const SizedBox(height: 10),

              /// STATUS
              _leadMetaText(status),

              /// ASSIGNED TO (not assignedBy)
              if (assignedTo != null && assignedTo.isNotEmpty)
                _leadMetaText(assignedTo),

              /// CREATED ON
              if (createdOn != null)
                _leadMetaText(formatLeadTime(createdOn)),
            ],
          ),
        ),
      ),
    );
  }

  Widget taskDashboardCard(Map<String, dynamic> item) {
    final taskName = item["name"] ?? "Task";
    final status = item["taskStatus"]?["name"];
    final assignedBy = item["assignedBy"]?["userName"];
    final endTime = item["endTime"];
    final bool overdue = _isOverdue(endTime);

    return InkWell(
      onTap: () => openFromDashboardItem(isTask: true, item: item),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: overdue ? Colors.red.shade50 : Colors.white,
          border: overdue
              ? Border(
            left: BorderSide(
              color: Colors.red.shade400,
              width: 4,
            ),
          )
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              /// 🔶 TASK NAME (PRIMARY)
              Text(
                taskName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.deepOrange,
                ),
              ),

              const SizedBox(height: 8),

              /// 🔹 STATUS
              if (status != null && status.isNotEmpty)
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _followupStatusColor(status),
                  ),
                ),
              /// 🔹 ASSIGNED BY
              if (assignedBy != null && assignedBy.isNotEmpty)
                _taskMetaText(assignedBy),

              /// 🔹 END TIME
              if (endTime != null)
                _taskMetaText(
                  DateFormat("dd MMM yyyy, hh:mm a")
                      .format(DateTime.parse(endTime)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _leadMetaText(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          color: Colors.black87,
        ),
      ),
    );
  }

  Widget _taskMetaText(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          color: Colors.black87,
        ),
      ),
    );
  }

  Widget dashboardStatusCard({
    required String title,
    required int count,
    required List<Color> gradient,
  }) {
    return Container(
      width: 180,
      height: 110,
      margin: const EdgeInsets.only(right: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: gradient.first.withOpacity(0.30),
            blurRadius: 14,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          ///SOFT GLOW CIRCLE
          Positioned(
            top: -30,
            right: -30,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.10),
              ),
            ),
          ),

          ///  DOT GRID
          Positioned(
            top: 6,
            left: 6,
            child: _dotGrid(),
          ),

          /// MAIN CONTENT (BALANCED CENTER)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ///  COUNT
                  Text(
                    formatCount(count),
                    style: const TextStyle(
                      fontSize: 56,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.0,
                    ),
                  ),

                  const SizedBox(height: 4),

                  /// LABEL
                  Text(
                    isTaskMode ? "Tasks" : "Leads",
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.8),
                      fontSize: 12,     // ⬇️ slightly smaller
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 6),

                  /// STATUS TITLE
                  Tooltip(
                    message: title,
                    waitDuration: const Duration(milliseconds: 500),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dotGrid() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        12,
            (_) => Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(
            12,
                (_) => Container(
              margin: const EdgeInsets.only(right: 1, bottom: 1),
              width: 1,
              height: 1,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildFollowupPeriodTabs() {
    const tabs = ["Today", "This Week", "This Month", "Custom"];

    return SizedBox(
      height: 44, // fixed height prevents layout jumps
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final t = tabs[index];
          final bool active = followupPeriod == t;

          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () async {
              setState(() => followupPeriod = t);

              if (t == "Custom") {
                final range = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );

                if (range != null) {
                  followupCustomStart = range.start;
                  followupCustomEnd = range.end;
                } else {
                  setState(() => followupPeriod = "Today");
                }
              }

              await loadFollowups();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: active ? kCornflowerBlue : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: kCornflowerBlue,
                  width: 1.3,
                ),
                boxShadow: active
                    ? [
                  BoxShadow(
                    color: kCornflowerBlue.withOpacity(0.35),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  )
                ]
                    : [],
              ),
              child: Center(
                child: Text(
                  t,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: active ? Colors.white : kCornflowerBlue,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget buildFollowupList() {
    final List<dynamic> localFollowups = List.from(followups);

    if (localFollowups.isEmpty) {
      return const Center(child: Text("No followups"));
    }

    return ListView.builder(
      itemCount: localFollowups.length,
      itemBuilder: (_, i) {
        if (i >= localFollowups.length) {
          return const SizedBox.shrink();
        }

        final f = localFollowups[i];

        final String? statusName = f["taskStatus"]?["name"];
        final bool isInProgress =
            statusName != null &&
                statusName.toLowerCase().replaceAll(" ", "") == "inprogress";

        final bool isOverdue =
            isInProgress && _isOverdue(f["endTime"]);

        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            final taskId = f["id"]?.toString();
            if (taskId != null && taskId.isNotEmpty) {
              openTaskById(taskId);
            }
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isOverdue ? Colors.red.shade50 : Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: isOverdue
                      ? Colors.red.withOpacity(0.12)
                      : Colors.black.withOpacity(0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                /// 🔵 STATUS INDICATOR
                Container(
                  width: 6,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _followupStatusColor(
                      f["taskStatus"]?["name"],
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),

                const SizedBox(width: 12),

                /// 📄 CONTENT
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      /// TASK NAME
                      Text(
                        f["name"] ?? "Followup",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      /// 👤 CUSTOMER / LEAD
                      if (f["customerName"] != null || f["customerMobileNumber"] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            [
                              f["customerName"],
                              f["customerMobileNumber"],
                            ].where((e) => e != null && e.toString().isNotEmpty).join(" • "),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.black54,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),

                      /// 🔹 STATUS (NEW – added above Assigned By)
                      if (f["taskStatus"]?["name"] != null)
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _followupStatusColor(f["taskStatus"]["name"]),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              f["taskStatus"]["name"],
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _followupStatusColor(f["taskStatus"]["name"]),
                              ),
                            ),
                          ],
                        ),

                      const SizedBox(height: 4),

                      /// ASSIGNED BY
                      if (f["assignedBy"]?["userName"] != null)
                        Row(
                          children: [
                            const Icon(
                              Icons.person_outline,
                              size: 14,
                              color: Colors.grey,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              f["assignedBy"]["userName"],
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                /// ⏰ TIME PILL
                if (f["endTime"] != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: kCornflowerBlue.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        /// DATE
                        Text(
                          _formatEndDate(f["endTime"]),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: kCornflowerBlue,
                          ),
                        ),

                        const SizedBox(height: 2),

                        /// TIME
                        Text(
                          DateFormat("hh:mm a")
                              .format(DateTime.parse(f["endTime"])),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: kCornflowerBlue,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class DashboardResultSheet extends StatefulWidget {
  final bool isTaskMode;
  final String status;
  final ScrollController scrollController;

  final Future<List<dynamic>> Function({
  required String status,
  required int page,
  int size,
  }) fetchTasks;

  final Future<List<dynamic>> Function({
  required String status,
  required int page,
  int size,
  }) fetchLeads;

  final Widget Function(Map<String, dynamic>) taskCard;
  final Widget Function(Map<String, dynamic>) leadCard;

  const DashboardResultSheet({
    super.key,
    required this.isTaskMode,
    required this.status,
    required this.scrollController,
    required this.fetchTasks,
    required this.fetchLeads,
    required this.taskCard,
    required this.leadCard,
  });

  @override
  State<DashboardResultSheet> createState() =>
      _DashboardResultSheetState();
}

Color _followupStatusColor(String? status) {
  switch (status?.toLowerCase()) {
    case "created":
      return Colors.grey;
    case "cancelled":
      return Colors.red;
    case "resolved":
    case "completed":
      return Colors.green;
    case "paused":
      return Colors.orange;
    default:
      return Colors.grey;
  }
}

bool _isOverdue(dynamic endTime) {
  if (endTime == null) return false;

  try {
    DateTime end;

    // CASE 1: ISO STRING
    if (endTime is String) {
      end = DateTime.parse(endTime);
    }

    // CASE 2: UNIX TIMESTAMP (seconds)
    else if (endTime is int && endTime < 10000000000) {
      end = DateTime.fromMillisecondsSinceEpoch(endTime * 1000);
    }

    // CASE 3: UNIX TIMESTAMP (milliseconds)
    else if (endTime is int) {
      end = DateTime.fromMillisecondsSinceEpoch(endTime);
    }

    else {
      return false;
    }

    return end.isBefore(DateTime.now());
  } catch (e) {
    debugPrint("❌ Overdue parse error → $endTime | $e");
    return false;
  }
}

class _DashboardResultSheetState extends State<DashboardResultSheet> {
  List<dynamic> items = [];
  int page = 0;
  final int pageSize = 20;

  bool isLoading = false;
  bool hasMore = true;

  @override
  void initState() {
    super.initState();
    loadMore();

    widget.scrollController.addListener(() {
      if (widget.scrollController.position.pixels >=
          widget.scrollController.position.maxScrollExtent - 200 &&
          !isLoading &&
          hasMore) {
        loadMore();
      }
    });
  }

  Future<void> loadMore() async {
    if (isLoading) return;

    setState(() => isLoading = true);
    print("📄 Loading page $page");

    final List<dynamic> newItems = widget.isTaskMode
        ? await widget.fetchTasks(
      status: widget.status,
      page: page,
      size: pageSize,
    )
        : await widget.fetchLeads(
      status: widget.status,
      page: page,
      size: pageSize,
    );

    setState(() {
      items.addAll(newItems);
      page++;
      isLoading = false;
      if (newItems.isEmpty) hasMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          /// HEADER
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "${widget.status} ${widget.isTaskMode ? "Tasks" : "Leads"}",
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                )
              ],
            ),
          ),

          const Divider(height: 1),

          Expanded(
            child: items.isEmpty && isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
              controller: widget.scrollController, // ⭐ USE THIS
              itemCount: items.length + (hasMore ? 1 : 0),
              itemBuilder: (_, index) {
                if (index == items.length) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                final item = items[index];
                return widget.isTaskMode
                    ? widget.taskCard(item)
                    : widget.leadCard(item);
              },
            ),
          ),
        ],
      ),
    );
  }
}
