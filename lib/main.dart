import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const ProgressSnapApp());
}

class ProgressSnapApp extends StatelessWidget {
  const ProgressSnapApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Force dark UI (user asked no white background)
    const seed = Color(0xFF7C4DFF); // deep purple vibe
    final dark = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xFF0F1117),
        surfaceContainerHighest: const Color(0xFF161B22),
        surfaceContainer: const Color(0xFF121621),
        outlineVariant: const Color(0xFF2A3242),
      ),
      scaffoldBackgroundColor: const Color(0xFF0B0D12),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: const Color(0xFF101522),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF121827),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );

    return MaterialApp(
      title: "ProgressSnap",
      debugShowCheckedModeBanner: false,
      theme: dark,
      home: const HomePage(),
    );
  }
}

/* =========================
   MODELS
   ========================= */

enum ProjectCategory { sport, study, cleaning, weight, custom }

extension ProjectCategoryX on ProjectCategory {
  String get label => switch (this) {
    ProjectCategory.sport => "Sport",
    ProjectCategory.study => "O‘qish",
    ProjectCategory.cleaning => "Xona tozalash",
    ProjectCategory.weight => "Vazn",
    ProjectCategory.custom => "Boshqa",
  };

  String get key => toString().split('.').last;

  static ProjectCategory fromKey(String k) {
    for (final c in ProjectCategory.values) {
      if (c.key == k) return c;
    }
    return ProjectCategory.custom;
  }

  IconData get icon => switch (this) {
    ProjectCategory.sport => Icons.fitness_center,
    ProjectCategory.study => Icons.menu_book,
    ProjectCategory.cleaning => Icons.cleaning_services,
    ProjectCategory.weight => Icons.monitor_weight,
    ProjectCategory.custom => Icons.star,
  };
}

enum SnapTag { before, progress, after }

extension SnapTagX on SnapTag {
  String get label => switch (this) {
    SnapTag.before => "Before",
    SnapTag.progress => "Progress",
    SnapTag.after => "After",
  };

  String get key => toString().split('.').last;

  static SnapTag fromKey(String k) {
    for (final t in SnapTag.values) {
      if (t.key == k) return t;
    }
    return SnapTag.progress;
  }
}

class SnapItem {
  final String id;
  final String imagePath; // local file path
  DateTime date;
  SnapTag tag;
  String note;

  SnapItem({
    required this.id,
    required this.imagePath,
    required this.date,
    required this.tag,
    required this.note,
  });

  Map<String, dynamic> toJson() => {
    "id": id,
    "imagePath": imagePath,
    "date": date.toIso8601String(),
    "tag": tag.key,
    "note": note,
  };

  static SnapItem fromJson(Map<String, dynamic> j) => SnapItem(
    id: j["id"] ?? _uid(),
    imagePath: j["imagePath"] ?? "",
    date: DateTime.tryParse(j["date"] ?? "") ?? DateTime.now(),
    tag: SnapTagX.fromKey(j["tag"] ?? "progress"),
    note: j["note"] ?? "",
  );
}

class Project {
  final String id;
  String name;
  ProjectCategory category;
  DateTime createdAt;
  bool pinned; // NEW: favorite/pin
  List<SnapItem> snaps;

  Project({
    required this.id,
    required this.name,
    required this.category,
    required this.createdAt,
    required this.snaps,
    required this.pinned,
  });

  Map<String, dynamic> toJson() => {
    "id": id,
    "name": name,
    "category": category.key,
    "createdAt": createdAt.toIso8601String(),
    "pinned": pinned,
    "snaps": snaps.map((e) => e.toJson()).toList(),
  };

  static Project fromJson(Map<String, dynamic> j) => Project(
    id: j["id"] ?? _uid(),
    name: j["name"] ?? "Project",
    category: ProjectCategoryX.fromKey(j["category"] ?? "custom"),
    createdAt: DateTime.tryParse(j["createdAt"] ?? "") ?? DateTime.now(),
    pinned: (j["pinned"] as bool?) ?? false,
    snaps: (j["snaps"] as List? ?? []).map((e) => SnapItem.fromJson(e)).toList(),
  );

  SnapItem? get firstBefore {
    final list = snaps.where((s) => s.tag == SnapTag.before).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return list.isEmpty ? null : list.first;
  }

  SnapItem? get lastAfter {
    final list = snaps.where((s) => s.tag == SnapTag.after).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return list.isEmpty ? null : list.last;
  }

  int get beforeCount => snaps.where((s) => s.tag == SnapTag.before).length;
  int get afterCount => snaps.where((s) => s.tag == SnapTag.after).length;
  int get progressCount => snaps.where((s) => s.tag == SnapTag.progress).length;

  SnapItem? get lastSnap {
    if (snaps.isEmpty) return null;
    final list = [...snaps]..sort((a, b) => b.date.compareTo(a.date));
    return list.first;
  }
}

/* =========================
   STORAGE (Offline JSON)
   ========================= */

class AppStore {
  static const _prefsKey = "progresssnap_projects_json";

  static Future<List<Project>> loadProjects() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      final list = (decoded as List).cast<Map<String, dynamic>>();
      return list.map(Project.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveProjects(List<Project> projects) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(projects.map((p) => p.toJson()).toList());
    await prefs.setString(_prefsKey, raw);
  }

  static Future<Directory> _appImagesDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final imgDir = Directory("${dir.path}/progresssnap_images");
    if (!await imgDir.exists()) {
      await imgDir.create(recursive: true);
    }
    return imgDir;
  }

  static Future<String> importImageToApp(XFile picked) async {
    final imgDir = await _appImagesDir();
    final ext = picked.path.split('.').last.toLowerCase();
    final safeExt = (ext.isEmpty || ext.length > 5) ? "jpg" : ext;
    final filename =
        "snap_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(999999)}.$safeExt";
    final newPath = "${imgDir.path}/$filename";
    await File(picked.path).copy(newPath);
    return newPath;
  }

  static Future<void> deleteImageIfExists(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/* =========================
   HOME
   ========================= */

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Project> projects = [];
  bool loading = true;

  String q = "";
  ProjectCategory? filterCat;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await AppStore.loadProjects();

    // Sort pinned first, then newest
    p.sort((a, b) {
      if (a.pinned != b.pinned) return b.pinned ? 1 : -1;
      return b.createdAt.compareTo(a.createdAt);
    });

    setState(() {
      projects = p;
      loading = false;
    });
  }

  Future<void> _save() async {
    await AppStore.saveProjects(projects);
  }

  List<Project> get visible {
    var list = [...projects];

    if (filterCat != null) {
      list = list.where((p) => p.category == filterCat).toList();
    }

    final t = q.trim().toLowerCase();
    if (t.isNotEmpty) {
      list = list.where((p) => p.name.toLowerCase().contains(t)).toList();
    }

    // Keep pinned sorting
    list.sort((a, b) {
      if (a.pinned != b.pinned) return b.pinned ? 1 : -1;
      return b.createdAt.compareTo(a.createdAt);
    });

    return list;
  }

  void _openProject(Project p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProjectDetailPage(projectId: p.id)),
    );
    await _load();
  }

  Future<void> _createProject() async {
    final res = await showModalBottomSheet<_CreateProjectResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const CreateProjectSheet(),
    );

    if (res == null) return;

    final p = Project(
      id: _uid(),
      name: res.name,
      category: res.category,
      createdAt: DateTime.now(),
      snaps: [],
      pinned: false,
    );

    setState(() => projects = [p, ...projects]);
    await _save();
    if (!mounted) return;
    _openProject(p);
  }

  Future<void> _deleteProject(Project p) async {
    final ok = await _confirm(
      context,
      title: "O‘chirish?",
      message: "\"${p.name}\" project o‘chiriladi. Rasmlar ham o‘chadi.",
      okText: "O‘chirish",
    );
    if (!ok) return;

    for (final s in p.snaps) {
      await AppStore.deleteImageIfExists(s.imagePath);
    }

    setState(() => projects.removeWhere((x) => x.id == p.id));
    await _save();
  }

  Future<void> _editProject(Project p) async {
    final res = await showModalBottomSheet<_CreateProjectResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CreateProjectSheet(
        initialName: p.name,
        initialCategory: p.category,
        title: "Edit project",
        okText: "Saqlash",
      ),
    );
    if (res == null) return;

    setState(() {
      p.name = res.name;
      p.category = res.category;
    });
    await _save();
  }

  Future<void> _togglePinned(Project p) async {
    setState(() => p.pinned = !p.pinned);
    await _save();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text("ProgressSnap"),
        actions: [
          IconButton(
            tooltip: "Yaratish",
            onPressed: _createProject,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
        children: [
          // Search + filter
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                TextField(
                  onChanged: (v) => setState(() => q = v),
                  decoration: InputDecoration(
                    labelText: "Search project",
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: q.trim().isEmpty
                        ? null
                        : IconButton(
                      tooltip: "Clear",
                      onPressed: () => setState(() => q = ""),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip(
                        context,
                        selected: filterCat == null,
                        label: "All",
                        icon: Icons.apps,
                        onTap: () => setState(() => filterCat = null),
                      ),
                      const SizedBox(width: 8),
                      ...ProjectCategory.values.map((c) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _filterChip(
                            context,
                            selected: filterCat == c,
                            label: c.label,
                            icon: c.icon,
                            onTap: () => setState(() => filterCat = c),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? _EmptyState(onCreate: _createProject)
                : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: visible.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final p = visible[i];
                final before = p.firstBefore;
                final after = p.lastAfter;
                final last = p.lastSnap;

                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _openProject(p),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: cs.primaryContainer.withOpacity(0.65),
                            child: Icon(p.category.icon, color: cs.onPrimaryContainer),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800, fontSize: 16),
                                      ),
                                    ),
                                    if (p.pinned)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 8),
                                        child: Icon(Icons.push_pin,
                                            size: 16, color: cs.primary),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _pill(p.category.label, cs),
                                    _pill("${p.snaps.length} snap", cs),
                                    _pill("B:${p.beforeCount}  P:${p.progressCount}  A:${p.afterCount}",
                                        cs),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  last == null
                                      ? "Hali snap yo‘q"
                                      : "Oxirgi snap: ${_fmtDateTime(last.date)}",
                                  style: TextStyle(color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (before != null || after != null)
                            SizedBox(
                              width: 78,
                              height: 52,
                              child: Row(
                                children: [
                                  Expanded(child: _thumb(before?.imagePath, cs)),
                                  const SizedBox(width: 6),
                                  Expanded(child: _thumb(after?.imagePath, cs)),
                                ],
                              ),
                            ),
                          PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == "pin") _togglePinned(p);
                              if (v == "edit") _editProject(p);
                              if (v == "delete") _deleteProject(p);
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: "pin",
                                child: Text(p.pinned ? "Unpin" : "Pin"),
                              ),
                              const PopupMenuItem(value: "edit", child: Text("Edit")),
                              const PopupMenuItem(value: "delete", child: Text("O‘chirish")),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createProject,
        icon: const Icon(Icons.add),
        label: const Text("New project"),
      ),
    );
  }

  Widget _thumb(String? path, ColorScheme cs) {
    if (path == null || path.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Icon(Icons.image_not_supported_outlined, color: cs.onSurfaceVariant, size: 18),
      );
    }
    final f = File(path);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.file(f, fit: BoxFit.cover),
    );
  }

  Widget _pill(String t, ColorScheme cs) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: cs.surfaceContainerHighest.withOpacity(0.65),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: cs.outlineVariant),
    ),
    child: Text(t, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
  );

  Widget _filterChip(
      BuildContext context, {
        required bool selected,
        required String label,
        required IconData icon,
        required VoidCallback onTap,
      }) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: selected ? cs.primaryContainer.withOpacity(0.55) : cs.surfaceContainerHighest,
          border: Border.all(color: selected ? cs.primary.withOpacity(0.45) : cs.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: selected ? cs.primary : cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onCreate;

  const _EmptyState({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.compare_rounded, size: 64, color: cs.primary),
            const SizedBox(height: 12),
            const Text(
              "Before / After bilan progressni rasmda ko‘rsat!",
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              "Sport, vazn, o‘qish, tozalash — hammasi uchun project ochib snap qo‘sh.",
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: const Text("Birinchi projectni yaratish"),
            ),
          ],
        ),
      ),
    );
  }
}

/* =========================
   CREATE / EDIT PROJECT SHEET
   ========================= */

class _CreateProjectResult {
  final String name;
  final ProjectCategory category;
  _CreateProjectResult(this.name, this.category);
}

class CreateProjectSheet extends StatefulWidget {
  final String? initialName;
  final ProjectCategory? initialCategory;
  final String title;
  final String okText;

  const CreateProjectSheet({
    super.key,
    this.initialName,
    this.initialCategory,
    this.title = "New project",
    this.okText = "Yaratish",
  });

  @override
  State<CreateProjectSheet> createState() => _CreateProjectSheetState();
}

class _CreateProjectSheetState extends State<CreateProjectSheet> {
  late final TextEditingController c;
  late ProjectCategory cat;

  @override
  void initState() {
    super.initState();
    c = TextEditingController(text: widget.initialName ?? "");
    cat = widget.initialCategory ?? ProjectCategory.sport;
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: 16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            decoration: const InputDecoration(
              labelText: "Project nomi",
              hintText: "Masalan: Vazn - Fevral",
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text("Kategoriya", style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ProjectCategory.values.map((e) {
              final selected = e == cat;
              return ChoiceChip(
                selected: selected,
                label: Text(e.label),
                avatar: Icon(e.icon, size: 18),
                onSelected: (_) => setState(() => cat = e),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Bekor"),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    final name = c.text.trim().isEmpty ? "My Project" : c.text.trim();
                    Navigator.pop(context, _CreateProjectResult(name, cat));
                  },
                  child: Text(widget.okText),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/* =========================
   PROJECT DETAIL
   ========================= */

enum SnapFilter { all, before, progress, after }

class ProjectDetailPage extends StatefulWidget {
  final String projectId;
  const ProjectDetailPage({super.key, required this.projectId});

  @override
  State<ProjectDetailPage> createState() => _ProjectDetailPageState();
}

class _ProjectDetailPageState extends State<ProjectDetailPage> {
  Project? project;
  List<Project> all = [];
  bool loading = true;

  SnapFilter snapFilter = SnapFilter.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await AppStore.loadProjects();
    final current = p.firstWhere(
          (x) => x.id == widget.projectId,
      orElse: () => Project(
        id: "",
        name: "",
        category: ProjectCategory.custom,
        createdAt: DateTime.now(),
        snaps: [],
        pinned: false,
      ),
    );
    setState(() {
      all = p;
      project = current.id.isEmpty ? null : current;
      loading = false;
    });
  }

  Future<void> _saveBack() async {
    if (project == null) return;
    final idx = all.indexWhere((x) => x.id == project!.id);
    if (idx >= 0) {
      all[idx] = project!;
      await AppStore.saveProjects(all);
    }
  }

  List<SnapItem> get visibleSnaps {
    if (project == null) return [];
    final snaps = [...project!.snaps]..sort((a, b) => b.date.compareTo(a.date));
    return switch (snapFilter) {
      SnapFilter.all => snaps,
      SnapFilter.before => snaps.where((s) => s.tag == SnapTag.before).toList(),
      SnapFilter.progress => snaps.where((s) => s.tag == SnapTag.progress).toList(),
      SnapFilter.after => snaps.where((s) => s.tag == SnapTag.after).toList(),
    };
  }

  Future<void> _addSnap() async {
    if (project == null) return;
    final res = await Navigator.push<_AddSnapResult>(
      context,
      MaterialPageRoute(builder: (_) => AddSnapPage(projectName: project!.name)),
    );
    if (res == null) return;

    final snap = SnapItem(
      id: _uid(),
      imagePath: res.imagePath,
      date: res.date ?? DateTime.now(),
      tag: res.tag,
      note: res.note,
    );

    setState(() {
      project!.snaps.add(snap);
      project!.snaps.sort((a, b) => b.date.compareTo(a.date));
    });

    await _saveBack();
  }

  Future<void> _deleteSnap(SnapItem s) async {
    final ok = await _confirm(
      context,
      title: "O‘chirish?",
      message: "Bu snap o‘chiriladi.",
      okText: "O‘chirish",
    );
    if (!ok) return;

    setState(() => project!.snaps.removeWhere((x) => x.id == s.id));
    await _saveBack();
    await AppStore.deleteImageIfExists(s.imagePath);
  }

  Future<void> _editSnap(SnapItem s) async {
    final res = await showModalBottomSheet<_EditSnapResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => EditSnapSheet(initial: s),
    );
    if (res == null) return;

    setState(() {
      s.tag = res.tag;
      s.note = res.note;
      s.date = res.date;
      project!.snaps.sort((a, b) => b.date.compareTo(a.date));
    });
    await _saveBack();
  }

  void _openCompare() async {
    if (project == null) return;
    if (project!.snaps.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Compare uchun kamida 2 ta rasm kerak.")),
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ComparePage(project: project!)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(project?.name ?? "Project"),
        actions: [
          IconButton(
            tooltip: "Compare",
            onPressed: _openCompare,
            icon: const Icon(Icons.compare),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : project == null
          ? const Center(child: Text("Project topilmadi"))
          : Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Container(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: cs.outlineVariant),
              ),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: cs.primaryContainer.withOpacity(0.65),
                    child: Icon(project!.category.icon, color: cs.onPrimaryContainer),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(project!.category.label,
                            style: TextStyle(color: cs.onSurfaceVariant)),
                        Text("Boshlangan: ${_fmtDate(project!.createdAt)}",
                            style: TextStyle(color: cs.onSurfaceVariant)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _statPill("Snaps: ${project!.snaps.length}", cs),
                            _statPill("Before: ${project!.beforeCount}", cs),
                            _statPill("Progress: ${project!.progressCount}", cs),
                            _statPill("After: ${project!.afterCount}", cs),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _addSnap,
                    icon: const Icon(Icons.add_a_photo),
                    label: const Text("Add"),
                  ),
                ],
              ),
            ),
          ),

          // Snap filter
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<SnapFilter>(
              segments: const [
                ButtonSegment(value: SnapFilter.all, label: Text("All")),
                ButtonSegment(value: SnapFilter.before, label: Text("Before")),
                ButtonSegment(value: SnapFilter.progress, label: Text("Progress")),
                ButtonSegment(value: SnapFilter.after, label: Text("After")),
              ],
              selected: {snapFilter},
              onSelectionChanged: (s) => setState(() => snapFilter = s.first),
            ),
          ),

          Expanded(
            child: visibleSnaps.isEmpty
                ? Center(
              child: Text(
                "Bu filterda snap yo‘q.\nPastdagi tugma bilan qo‘sh.",
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            )
                : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: visibleSnaps.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final s = visibleSnaps[i];
                return Container(
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FullImagePage(
                            path: s.imagePath,
                            title: "${s.tag.label} • ${_fmtDateTime(s.date)}",
                          ),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.file(
                              File(s.imagePath),
                              width: 92,
                              height: 92,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _tagChip(s.tag, cs),
                                    const SizedBox(width: 8),
                                  ],
                                ),
                                if (s.note.trim().isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(s.note,
                                      maxLines: 2, overflow: TextOverflow.ellipsis),
                                ] else ...[
                                  const SizedBox(height: 8),
                                  Text("Note yo‘q",
                                      style: TextStyle(color: cs.onSurfaceVariant)),
                                ],
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == "edit") _editSnap(s);
                              if (v == "delete") _deleteSnap(s);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: "edit", child: Text("Edit")),
                              PopupMenuItem(value: "delete", child: Text("O‘chirish")),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addSnap,
        icon: const Icon(Icons.add_a_photo),
        label: const Text("Add snap"),
      ),
    );
  }

  Widget _tagChip(SnapTag tag, ColorScheme cs) {
    final bg = switch (tag) {
      SnapTag.before => cs.tertiaryContainer.withOpacity(0.55),
      SnapTag.progress => cs.secondaryContainer.withOpacity(0.55),
      SnapTag.after => cs.primaryContainer.withOpacity(0.55),
    };
    final fg = switch (tag) {
      SnapTag.before => cs.onTertiaryContainer,
      SnapTag.progress => cs.onSecondaryContainer,
      SnapTag.after => cs.onPrimaryContainer,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Text(tag.label, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }

  Widget _statPill(String t, ColorScheme cs) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: cs.surfaceContainerHighest.withOpacity(0.65),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: cs.outlineVariant),
    ),
    child: Text(t, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
  );
}

/* =========================
   EDIT SNAP SHEET
   ========================= */

class _EditSnapResult {
  final SnapTag tag;
  final String note;
  final DateTime date;
  _EditSnapResult({required this.tag, required this.note, required this.date});
}

class EditSnapSheet extends StatefulWidget {
  final SnapItem initial;
  const EditSnapSheet({super.key, required this.initial});

  @override
  State<EditSnapSheet> createState() => _EditSnapSheetState();
}

class _EditSnapSheetState extends State<EditSnapSheet> {
  late SnapTag tag;
  late TextEditingController noteC;
  late DateTime date;

  @override
  void initState() {
    super.initState();
    tag = widget.initial.tag;
    noteC = TextEditingController(text: widget.initial.note);
    date = widget.initial.date;
  }

  @override
  void dispose() {
    noteC.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final res = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (res == null) return;

    // keep time same, update date
    setState(() {
      date = DateTime(res.year, res.month, res.day, date.hour, date.minute);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: 16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("Edit snap", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text("Tag", style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: SnapTag.values.map((t) {
              return ChoiceChip(
                selected: t == tag,
                label: Text(t.label),
                onSelected: (_) => setState(() => tag = t),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: noteC,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: "Note",
              hintText: "Masalan: 30 min yugurdim",
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: cs.surfaceContainerHighest.withOpacity(0.65),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Row(
              children: [
                const Icon(Icons.event, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text("Sana: ${_fmtDateTime(date)}")),
                TextButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.edit_calendar),
                  label: const Text("Change"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Bekor"),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(
                      context,
                      _EditSnapResult(tag: tag, note: noteC.text.trim(), date: date),
                    );
                  },
                  child: const Text("Saqlash"),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/* =========================
   ADD SNAP
   ========================= */

class _AddSnapResult {
  final String imagePath; // already imported into app folder
  final SnapTag tag;
  final String note;
  final DateTime? date;
  _AddSnapResult(this.imagePath, this.tag, this.note, {this.date});
}

class AddSnapPage extends StatefulWidget {
  final String projectName;
  const AddSnapPage({super.key, required this.projectName});

  @override
  State<AddSnapPage> createState() => _AddSnapPageState();
}

class _AddSnapPageState extends State<AddSnapPage> {
  final ImagePicker picker = ImagePicker();
  String? imagePath;
  SnapTag tag = SnapTag.progress;
  final TextEditingController noteC = TextEditingController();
  bool importing = false;

  DateTime date = DateTime.now();

  @override
  void dispose() {
    noteC.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      setState(() => importing = true);
      final x = await picker.pickImage(source: source, imageQuality: 92);
      if (x == null) {
        setState(() => importing = false);
        return;
      }
      final imported = await AppStore.importImageToApp(x);
      setState(() {
        imagePath = imported;
        importing = false;
      });
    } catch (e) {
      setState(() => importing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Xatolik: $e")));
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final res = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (res == null) return;
    setState(() {
      date = DateTime(res.year, res.month, res.day, date.hour, date.minute);
    });
  }

  void _done() {
    if (imagePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Avval rasm tanla.")));
      return;
    }
    Navigator.pop(context, _AddSnapResult(imagePath!, tag, noteC.text.trim(), date: date));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Add snap"),
        actions: [
          TextButton(
            onPressed: importing ? null : _done,
            child: const Text("Save"),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.projectName, style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 10),
          Container(
            height: 240,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: cs.outlineVariant),
              color: cs.surfaceContainerHighest.withOpacity(0.55),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: imagePath == null
                  ? Center(
                child: importing
                    ? const CircularProgressIndicator()
                    : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_photo_alternate_outlined,
                        size: 44, color: cs.onSurfaceVariant),
                    const SizedBox(height: 8),
                    Text("Rasm tanla", style: TextStyle(color: cs.onSurfaceVariant)),
                  ],
                ),
              )
                  : Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(File(imagePath!), fit: BoxFit.cover),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: IconButton.filledTonal(
                      onPressed: importing ? null : () => setState(() => imagePath = null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: importing ? null : () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo),
                  label: const Text("Galereya"),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: importing ? null : () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text("Kamera"),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text("Tag", style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: SnapTag.values.map((t) {
              return ChoiceChip(
                selected: t == tag,
                label: Text(t.label),
                onSelected: (_) => setState(() => tag = t),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: noteC,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: "Note (ixtiyoriy)",
              hintText: "Masalan: Bugun 30 min yugurdim",
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: cs.surfaceContainerHighest.withOpacity(0.65),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text("Sana: ${_fmtDateTime(date)}")),
                TextButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.edit_calendar),
                  label: const Text("Change"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: importing ? null : _done,
            icon: const Icon(Icons.save),
            label: const Text("Save snap"),
          ),
        ],
      ),
    );
  }
}

/* =========================
   COMPARE PAGE
   ========================= */

enum CompareMode { side, slider, overlay }

class ComparePage extends StatefulWidget {
  final Project project;
  const ComparePage({super.key, required this.project});

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  CompareMode mode = CompareMode.slider;
  SnapItem? left; // before
  SnapItem? right; // after
  double sliderPos = 0.5;
  double overlayOpacity = 0.5;

  @override
  void initState() {
    super.initState();

    final snaps = [...widget.project.snaps]..sort((a, b) => a.date.compareTo(b.date));
    left = widget.project.firstBefore ?? (snaps.isNotEmpty ? snaps.first : null);
    right = widget.project.lastAfter ?? (snaps.isNotEmpty ? snaps.last : null);

    if (left?.id == right?.id && snaps.length >= 2) {
      left = snaps.first;
      right = snaps.last;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final snaps = [...widget.project.snaps]..sort((a, b) => a.date.compareTo(b.date));

    if (left == null || right == null) {
      return Scaffold(
        appBar: AppBar(title: const Text("Compare")),
        body: const Center(child: Text("Compare uchun rasm yetarli emas")),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text("Compare")),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: _snapPicker("Chap (Oldin)", left!, snaps, (s) => setState(() => left = s))),
                    const SizedBox(width: 10),
                    Expanded(child: _snapPicker("O‘ng (Keyin)", right!, snaps, (s) => setState(() => right = s))),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<CompareMode>(
                  segments: const [
                    ButtonSegment(value: CompareMode.side, label: Text("Side"), icon: Icon(Icons.view_week)),
                    ButtonSegment(value: CompareMode.slider, label: Text("Slider"), icon: Icon(Icons.tune)),
                    ButtonSegment(value: CompareMode.overlay, label: Text("Overlay"), icon: Icon(Icons.layers)),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => setState(() => mode = s.first),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: _compareBody(),
              ),
            ),
          ),
          if (mode == CompareMode.slider)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Row(
                children: [
                  const Icon(Icons.arrow_left),
                  Expanded(
                    child: Slider(
                      value: sliderPos,
                      onChanged: (v) => setState(() => sliderPos = v.clamp(0.0, 1.0)),
                    ),
                  ),
                  const Icon(Icons.arrow_right),
                ],
              ),
            ),
          if (mode == CompareMode.overlay)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Row(
                children: [
                  const Icon(Icons.opacity),
                  Expanded(
                    child: Slider(
                      value: overlayOpacity,
                      onChanged: (v) => setState(() => overlayOpacity = v.clamp(0.0, 1.0)),
                    ),
                  ),
                  Text("${(overlayOpacity * 100).round()}%"),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _compareBody() {
    final lFile = File(left!.imagePath);
    final rFile = File(right!.imagePath);

    switch (mode) {
      case CompareMode.side:
        return Row(
          children: [
            Expanded(child: _labeledImage(lFile, "Before", left!.date)),
            Container(width: 1, color: Theme.of(context).colorScheme.outlineVariant),
            Expanded(child: _labeledImage(rFile, "After", right!.date)),
          ],
        );

      case CompareMode.slider:
        return LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            final cut = (w * sliderPos).clamp(0.0, w);

            return GestureDetector(
              onPanUpdate: (d) {
                final local = d.localPosition.dx;
                setState(() => sliderPos = (local / w).clamp(0.0, 1.0));
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(rFile, fit: BoxFit.cover),
                  ClipRect(
                    clipper: _WidthClipper(cut),
                    child: Image.file(lFile, fit: BoxFit.cover),
                  ),
                  Positioned(
                    left: cut - 1,
                    top: 0,
                    bottom: 0,
                    child: Container(width: 2, color: Colors.white.withOpacity(0.9)),
                  ),
                  Positioned(left: 12, top: 12, child: _badge("Before", left!.date)),
                  Positioned(right: 12, top: 12, child: _badge("After", right!.date)),
                ],
              ),
            );
          },
        );

      case CompareMode.overlay:
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.file(rFile, fit: BoxFit.cover),
            Opacity(opacity: overlayOpacity, child: Image.file(lFile, fit: BoxFit.cover)),
            Positioned(left: 12, top: 12, child: _badge("Before", left!.date)),
            Positioned(right: 12, top: 12, child: _badge("After", right!.date)),
          ],
        );
    }
  }

  Widget _labeledImage(File file, String label, DateTime date) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(file, fit: BoxFit.cover),
        Positioned(left: 10, top: 10, child: _badge(label, date)),
      ],
    );
  }

  Widget _badge(String label, DateTime date) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Text(
        "$label • ${_fmtDate(date)}",
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _snapPicker(String title, SnapItem current, List<SnapItem> all, ValueChanged<SnapItem> onPick) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        color: Theme.of(context).colorScheme.surface.withOpacity(0.8),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(current.imagePath),
              width: 46,
              height: 46,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
                Text(
                  "${current.tag.label} • ${_fmtDate(current.date)}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (id) {
              final s = all.firstWhere((x) => x.id == id);
              onPick(s);
            },
            itemBuilder: (_) => all
                .map((s) => PopupMenuItem(
              value: s.id,
              child: Text("${s.tag.label} • ${_fmtDate(s.date)}"),
            ))
                .toList(),
            icon: const Icon(Icons.arrow_drop_down),
          ),
        ],
      ),
    );
  }
}

class _WidthClipper extends CustomClipper<Rect> {
  final double width;
  _WidthClipper(this.width);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, width, size.height);

  @override
  bool shouldReclip(covariant _WidthClipper oldClipper) => oldClipper.width != width;
}

/* =========================
   FULL IMAGE PAGE
   ========================= */

class FullImagePage extends StatelessWidget {
  final String path;
  final String title;
  const FullImagePage({super.key, required this.path, required this.title});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Container(
        color: cs.surface,
        alignment: Alignment.center,
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 4.0,
          child: Image.file(File(path)),
        ),
      ),
    );
  }
}

/* =========================
   HELPERS
   ========================= */

String _uid() {
  final r = Random();
  final t = DateTime.now().microsecondsSinceEpoch;
  return "$t-${r.nextInt(1 << 32)}";
}

String _two(int n) => n.toString().padLeft(2, "0");

String _fmtDate(DateTime d) => "${_two(d.day)}.${_two(d.month)}.${d.year}";

String _fmtDateTime(DateTime d) => "${_fmtDate(d)} ${_two(d.hour)}:${_two(d.minute)}";

Future<bool> _confirm(
    BuildContext context, {
      required String title,
      required String message,
      String okText = "OK",
    }) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text("Bekor")),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(okText)),
      ],
    ),
  );
  return res ?? false;
}
