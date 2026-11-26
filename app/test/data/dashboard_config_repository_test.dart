import 'dart:convert';
import 'dart:io';

import 'package:claude_flow/data/config_mutations.dart';
import 'package:claude_flow/data/dashboard_config_repository.dart';
import 'package:claude_flow/engine/engine_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FileDashboardConfigRepository', () {
    late Directory tmp;
    late File file;
    late FileDashboardConfigRepository repo;

    Map<String, dynamic> read() => jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('dashboard_config_');
      file = File('${tmp.path}/.dashboard.json');
      repo = FileDashboardConfigRepository(file.path);
    });

    tearDown(() => tmp.deleteSync(recursive: true));

    test('keeps original keys, values and order; new keys go last; 2-space indent; no .tmp left', () async {
      file.writeAsStringSync(
        jsonEncode({
          'zeta': {'nested': true},
          'cwds': {'a': '/x/a'},
          'paletteSkills': ['plan', 'fix'],
          'engineDir': '/e',
          'unknown': [1, 2],
        }),
      );

      await repo.update(createOrg('rivet', ['/dev/rivet']));

      final out = read();
      expect(out.keys, ['zeta', 'cwds', 'paletteSkills', 'engineDir', 'unknown', 'orgs', 'lastOrg']);
      expect(out['zeta'], {'nested': true});
      expect(out['cwds'], {'a': '/x/a'});
      expect(out['paletteSkills'], ['plan', 'fix']);
      expect(out['engineDir'], '/e');
      expect(out['unknown'], [1, 2]);
      expect(out['orgs'], [
        {
          'name': 'rivet',
          'roots': ['/dev/rivet'],
        },
      ]);
      expect(out['lastOrg'], 'rivet');
      expect(file.readAsStringSync(), startsWith('{\n  "zeta": {\n    "nested": true\n  },'));
      expect(File('${file.path}.tmp').existsSync(), isFalse);
    });

    test('creates the file when it does not exist', () async {
      await repo.update(createOrg('rivet', ['/dev/rivet']));

      expect(read()['lastOrg'], 'rivet');
    });

    test('re-reads the disk: a cwds change made after the app last read survives', () async {
      file.writeAsStringSync(
        jsonEncode({
          'cwds': {'a': '/x/a'},
          'orgs': [
            {
              'name': 'rivet',
              'roots': ['/dev/rivet'],
            },
          ],
        }),
      );
      await repo.update(setLastOrg('rivet'));

      final external = read();
      (external['cwds'] as Map<String, dynamic>)['b'] = '/x/b';
      file.writeAsStringSync(jsonEncode(external));
      await repo.update(hideProject('a'));

      final out = read();
      expect(out['cwds'], {'a': '/x/a', 'b': '/x/b'});
      expect(out['hidden'], ['a']);
      expect(out['lastOrg'], 'rivet');
    });

    test('invalid JSON on disk: throws and leaves the bytes untouched', () async {
      const broken = '{"cwds": {"a": "/x/a"},, ';
      file.writeAsStringSync(broken);
      final before = file.readAsBytesSync();

      await expectLater(
        repo.update(createOrg('rivet', ['/dev/rivet'])),
        throwsA(isA<ConfigWriteException>().having((e) => e.message, 'message', kInvalidDashboardConfig)),
      );

      expect(file.readAsBytesSync(), before);
      expect(File('${file.path}.tmp').existsSync(), isFalse);
    });

    test('a rejected mutation surfaces as ConfigWriteException and writes nothing', () async {
      file.writeAsStringSync('{"cwds":{}}');

      await expectLater(repo.update(createOrg('Sem org', ['/dev/x'])), throwsA(isA<ConfigWriteException>()));

      expect(file.readAsStringSync(), '{"cwds":{}}');
    });

    test('a mutation that changes nothing does not write', () async {
      const compact = '{"hidden":["a"],"cwds":{}}';
      file.writeAsStringSync(compact);
      final stamp = DateTime(2020);
      file.setLastModifiedSync(stamp);

      await repo.update(hideProject('a'));

      expect(file.readAsStringSync(), compact);
      expect(file.lastModifiedSync(), stamp);
    });

    test('two concurrent writes are serialized without a lost update', () async {
      file.writeAsStringSync(
        jsonEncode({
          'orgs': [
            {
              'name': 'rivet',
              'roots': ['/dev/rivet'],
            },
          ],
        }),
      );

      await Future.wait([repo.update(hideProject('a')), repo.update(setLastOrg('rivet'))]);

      final out = read();
      expect(out['hidden'], ['a']);
      expect(out['lastOrg'], 'rivet');
    });

    test('fromMap keeps the first of orgs with the same name', () {
      final config = DashboardConfig.fromMap({
        'orgs': [
          {
            'name': 'rivet',
            'roots': ['/first'],
          },
          {
            'name': 'abm',
            'roots': ['/abm'],
          },
          {
            'name': 'rivet',
            'roots': ['/second'],
          },
        ],
      });

      expect([for (final o in config.orgs) o.name], ['rivet', 'abm']);
      expect(config.orgs.first.roots, ['/first']);
    });

    test('saveOrgs keeps the raw entry of the first duplicate', () async {
      file.writeAsStringSync(
        jsonEncode({
          'orgs': [
            {'name': 'rivet', 'extra': 'first'},
            {'name': 'rivet', 'extra': 'second'},
          ],
        }),
      );

      await repo.update(
        saveOrgs([
          const OrgConfig(name: 'rivet', roots: ['/dev/rivet']),
        ]),
      );

      final orgs = read()['orgs'] as List;
      expect(orgs, hasLength(1));
      expect((orgs.single as Map)['extra'], 'first');
    });

    test('a failed write does not block the next one', () async {
      file.writeAsStringSync('{}');

      await expectLater(repo.update(setLastOrg('nope')), throwsA(isA<ConfigWriteException>()));
      await repo.update(hideProject('a'));

      expect(read()['hidden'], ['a']);
    });
  });
}
