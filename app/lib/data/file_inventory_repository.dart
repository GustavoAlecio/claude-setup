import 'dart:developer';
import 'dart:io';

import 'inventory_models.dart';
import 'inventory_parser.dart';
import 'inventory_repository.dart';
import 'models.dart';
import 'orgs.dart';
import 'read_capped.dart';

const _gitmodulesLimit = 256 * 1024;

class FileInventoryRepository implements InventoryRepository {
  FileInventoryRepository(String claudeHome) : claudeHome = normalizePath(claudeHome);

  final String claudeHome;

  @override
  Future<Inventory> loadInventory() async {
    final workflows = await _workflows('$claudeHome/workflows');
    final ladderFile = '$claudeHome/workflows/smart-implement.js';
    final ladderSource = await _read(ladderFile);
    return Inventory(
      claudeHome: claudeHome,
      skills: await _skills(),
      agents: await _agents(),
      workflows: workflows,
      stacks: await _stacks(),
      ladder: ladderSource.text == null
          ? Ladder(error: 'não foi possível ler smart-implement.js: ${ladderSource.error}')
          : parseLadder(ladderSource.text!),
    );
  }

  @override
  Future<ProjectInventory> loadProject(Project project) async {
    final stack = (await _stacks()).where((s) => s.name == project.stack).firstOrNull;
    final rulesDir = stack?.rulesDir ?? const StackInfo(name: '').rulesDir;
    final adrDir = stack?.adrDir ?? const StackInfo(name: '').adrDir;
    final path = project.path;

    final stateDir = '$claudeHome/projects/${project.name}';
    final lessons = await _read('$stateDir/lessons.md');
    final routing = await _read('$stateDir/routing.json');
    final modules = path == null ? null : await readCapped('${normalizePath(path)}/.gitmodules', _gitmodulesLimit);
    final workflows = path == null
        ? const <WorkflowEntry>[]
        : await _workflows('${normalizePath(path)}/.claude/workflows');
    final implement = workflows.where((w) => w.meta.name == 'smart-implement').firstOrNull;
    final ladderSource = implement == null ? null : await _read(implement.path);
    return ProjectInventory(
      workflows: workflows,
      ladder: switch (ladderSource) {
        null => null,
        (text: final text?, error: _, missing: _) => parseLadder(text),
        (text: null, :final error, missing: _) => Ladder(
          error: 'não foi possível ler ${_basename(implement!.path)}: $error',
        ),
      },
      adrSubmodule: modules?.text == null ? null : adrSubmoduleFor(adrDir, parseGitmodules(modules!.text!)),
      rules: path == null ? const [] : await _rules('${normalizePath(path)}/$rulesDir'),
      adrs: path == null ? const [] : sortAdrs(await _adrs('${normalizePath(path)}/$adrDir')),
      lessons: lessons.text == null ? const [] : parseLessons(lessons.text!),
      routing: routing.text != null
          ? parseRouting(routing.text!)
          : routing.missing
          ? const Routing()
          : Routing(error: 'não foi possível ler routing.json: ${routing.error}'),
    );
  }

  @override
  Future<({AdrEntry entry, String body})?> loadAdr(Project project, String id) async {
    final path = project.path;
    if (path == null) return null;
    final stack = (await _stacks()).where((s) => s.name == project.stack).firstOrNull;
    final adrDir = '${normalizePath(path)}/${stack?.adrDir ?? const StackInfo(name: '').adrDir}';
    for (final (entry, raw) in await _adrFiles(adrDir)) {
      if (entry.id == id) return (entry: entry, body: raw == null ? '' : adrBody(raw));
    }
    return null;
  }

  Future<List<InventoryItem>> _skills() async {
    final out = <InventoryItem>[];
    for (final dir in await _entries('$claudeHome/skills')) {
      final name = _basename(dir);
      if (!await FileSystemEntity.isDirectory(dir)) continue;
      final file = '$dir/SKILL.md';
      if (!await File(file).exists()) continue;
      out.add(await _item(file, name));
    }
    return out;
  }

  Future<List<InventoryItem>> _agents() async {
    final out = <InventoryItem>[];
    for (final file in await _files('$claudeHome/agents', '.md')) {
      out.add(await _item(file, _basename(file).replaceFirst(RegExp(r'\.md$'), '')));
    }
    return out;
  }

  Future<InventoryItem> _item(String file, String fallbackName) async {
    final read = await _read(file);
    if (read.text == null) {
      return InventoryItem(name: fallbackName, path: file, error: _unreadable(file, read.error));
    }
    return parseInventoryItem(read.text!, path: file, fallbackName: fallbackName);
  }

  Future<List<WorkflowEntry>> _workflows(String dir) async {
    final out = <WorkflowEntry>[];
    for (final file in await _files(dir, '.js')) {
      final name = _basename(file).replaceFirst(RegExp(r'\.js$'), '');
      final read = await _read(file);
      out.add(
        WorkflowEntry(
          path: file,
          meta: read.text == null
              ? WorkflowMeta(name: name, error: _unreadable(file, read.error))
              : parseWorkflowMeta(read.text!, fallbackName: name),
        ),
      );
    }
    return out;
  }

  Future<List<StackInfo>> _stacks() async {
    final out = <StackInfo>[];
    for (final file in await _files('$claudeHome/smart-flow/stacks', '.json')) {
      final read = await _read(file);
      if (read.text == null) continue;
      final stack = parseStack(read.text!, fallbackName: _basename(file).replaceFirst(RegExp(r'\.json$'), ''));
      if (stack == null) {
        log('invalid stack $file', name: 'file_inventory_repository');
      } else {
        out.add(stack);
      }
    }
    return out;
  }

  Future<List<RuleEntry>> _rules(String dir) async {
    final out = <RuleEntry>[];
    for (final file in await _files(dir, '.md')) {
      final read = await _read(file);
      out.add(
        read.text == null
            ? RuleEntry(
                name: _basename(file).replaceFirst(RegExp(r'\.md$'), ''),
                path: file,
                error: _unreadable(file, read.error),
              )
            : parseRuleSummary(read.text!, path: file),
      );
    }
    return out;
  }

  Future<List<AdrEntry>> _adrs(String dir) async => [for (final (entry, _) in await _adrFiles(dir)) entry];

  /// Entries in file-name order, duplicates already marked; the raw text is `null` when unreadable.
  Future<List<(AdrEntry, String?)>> _adrFiles(String dir) async {
    final entries = <AdrEntry>[];
    final raws = <String?>[];
    for (final file in await _files(dir, '.md')) {
      if (!RegExp(r'^[0-9]').hasMatch(_basename(file))) continue;
      final read = await _read(file);
      raws.add(read.text);
      entries.add(
        read.text == null
            ? parseAdr('', path: file).withError(_unreadable(file, read.error))
            : parseAdr(read.text!, path: file),
      );
    }
    final marked = markDuplicateAdrs(entries);
    return [for (var i = 0; i < marked.length; i++) (marked[i], raws[i])];
  }

  /// Sorted direct children; empty when [dir] is missing or unreadable.
  Future<List<String>> _entries(String dir) async {
    try {
      final out = [for (final e in await Directory(dir).list().toList()) e.path]..sort();
      return out;
    } on FileSystemException {
      return const [];
    }
  }

  Future<List<String>> _files(String dir, String ext) async {
    final out = <String>[];
    for (final path in await _entries(dir)) {
      if (path.endsWith(ext) && await FileSystemEntity.isFile(path)) out.add(path);
    }
    return out;
  }

  Future<({String? text, String? error, bool missing})> _read(String path) async {
    try {
      return (text: await File(path).readAsString(), error: null, missing: false);
    } on PathNotFoundException {
      return (text: null, error: 'arquivo ausente', missing: true);
    } on FileSystemException catch (e) {
      return (text: null, error: e.osError?.message ?? e.message, missing: false);
    } on FormatException catch (e) {
      return (text: null, error: e.message, missing: false);
    }
  }

  static String _basename(String path) => path.split('/').last;

  static String _unreadable(String path, String? reason) => 'não foi possível ler ${_basename(path)}: $reason';
}
