import 'dart:convert';

import 'package:claude_flow/data/config_mutations.dart';
import 'package:claude_flow/data/models.dart';
import 'package:claude_flow/data/orgs.dart';
import 'package:claude_flow/data/project_name.dart';
import 'package:claude_flow/data/session_models.dart';
import 'package:claude_flow/engine/engine_config.dart';
import 'package:flutter_test/flutter_test.dart';

const _orgs = [
  OrgConfig(name: 'rivet', roots: ['/Users/me/development/rivet']),
  OrgConfig(name: 'abm', roots: ['/Users/me/development/abm', '/Volumes/work/abm']),
];

String _identity(String p) => p;

SessionSummary _session(String project, int pending, {String? org, String? cwd, List<String> extra = const []}) =>
    SessionSummary(
      id: '$project-$org-$pending',
      project: project,
      command: '/x',
      title: '/x',
      status: SessionStatus.waitingPermission,
      createdAt: '',
      pendingPermissions: pending,
      org: org,
      cwd: cwd,
      additionalDirectories: extra,
    );

List<SessionSummary> _pending(Map<String, int> byProject) => [
  for (final e in byProject.entries) _session(e.key, e.value),
];

Map<String, dynamic> _raw() => {
  'engineDir': '/repo/engine',
  'cwds': {'alpha': '/src/alpha'},
  'unknown': {'keep': true},
  'orgs': [
    {
      'name': 'rivet',
      'roots': ['/dev/rivet'],
      'color': 'red',
    },
    {
      'name': 'abm',
      'roots': ['/dev/abm'],
    },
  ],
  'projects': [
    {'name': 'score', 'path': '/dev/rivet/score', 'org': 'rivet'},
    {'name': 'site', 'path': '/elsewhere/site', 'org': 'abm'},
  ],
  'hidden': ['old'],
  'lastOrg': 'rivet',
};

void main() {
  test('parentPath drops the last segment, ignoring trailing slashes', () {
    expect(parentPath('/dev/a/alpha'), '/dev/a');
    expect(parentPath('/dev/a/alpha/'), '/dev/a');
    expect(parentPath('/dev'), '/');
    expect(parentPath('/'), '/');
  });

  group('orgHome', () {
    const config = DashboardConfig(
      orgs: [
        OrgConfig(name: 'A', roots: ['/dev/a']),
        OrgConfig(name: 'B', roots: ['/dev/b']),
        OrgConfig(name: 'C'),
      ],
    );
    const projects = [Project(name: 'a', org: 'A'), Project(name: 'h', org: 'B', hidden: true)];

    test('first visible project, else the activities of an org with roots, else null', () {
      expect(orgHome('A', projects, config), '/p/a/flow');
      expect(orgHome('B', projects, config), '/o/B/sessions');
      expect(orgHome('C', projects, config), isNull);
      expect(orgHome(kNoOrg, projects, config), isNull);
    });

    test('org locations encode each segment', () {
      expect(orgSessionsLocation('ABM Soluções'), '/o/ABM%20Solu%C3%A7%C3%B5es/sessions');
      expect(orgSessionsLocation('A', session: 's 1'), '/o/A/sessions/s%201');
    });
  });

  group('backTarget', () {
    const config = DashboardConfig(lastOrg: 'B');
    const projects = [Project(name: 'a', org: 'A'), Project(name: 'b', org: 'B'), Project(name: 'none')];

    test('project of the current org, unknown project and non-project routes stay', () {
      expect(backTarget('/p/b/runs', config, projects), '/p/b/runs');
      expect(backTarget('/p/ghost', config, projects), '/p/ghost');
      expect(backTarget('/', config, projects), '/');
    });

    test('project of another org goes to the landing', () {
      expect(backTarget('/p/a/runs', config, projects), '/');
      expect(backTarget('/p/none/runs', config, projects), '/');
    });

    test('an org route stays in its org and goes to the landing from another', () {
      expect(backTarget('/o/B/sessions', config, projects), '/o/B/sessions');
      expect(backTarget('/o/A/sessions/s1', config, projects), '/');
    });

    test('without config or projects the target is kept', () {
      expect(backTarget('/p/a/runs', null, projects), '/p/a/runs');
      expect(backTarget('/p/a/runs', config, null), '/p/a/runs');
    });
  });

  group('gateBackTarget', () {
    const config = DashboardConfig(lastOrg: 'B');
    const projects = [Project(name: 'x', org: 'B'), Project(name: 'y', org: 'B'), Project(name: 'a', org: 'A')];

    test('goes back to the shell route the gate was opened from', () {
      expect(gateBackTarget('x', '/p/x/runs', config, projects), '/p/x/runs');
      expect(gateBackTarget('x', '/o/B/fila', config, projects), '/o/B/fila');
    });

    test('the landing or another project goes to the project Fluxo', () {
      expect(gateBackTarget('x', '/', config, projects), '/p/x/flow');
      expect(gateBackTarget('x', '/p/y/sessions', config, projects), '/p/x/flow');
      expect(gateBackTarget('x', '/p/a/runs', config, projects), '/p/x/flow');
    });
  });

  group('orgOf', () {
    test('explicit org wins over the path', () {
      expect(orgOf('/Users/me/development/rivet/score', explicit: 'abm', orgs: _orgs, canonical: _identity), 'abm');
      expect(orgOf(null, explicit: 'abm', orgs: _orgs, canonical: _identity), 'abm');
      expect(orgOf('/x', explicit: kNoOrg, orgs: _orgs, canonical: _identity), kNoOrg);
    });

    test('explicit org that no longer exists falls back to the root rule', () {
      expect(orgOf('/Users/me/development/rivet/score', explicit: 'gone', orgs: _orgs, canonical: _identity), 'rivet');
    });

    test('root is matched by segment, first org wins', () {
      expect(orgOf('/Users/me/development/rivet/score', orgs: _orgs, canonical: _identity), 'rivet');
      expect(orgOf('/Users/me/development/rivet/', orgs: _orgs, canonical: _identity), 'rivet');
      expect(orgOf('/Volumes/work/abm/a/b/c', orgs: _orgs, canonical: _identity), 'abm');
      expect(orgOf('/Users/me/development/rivetx/score', orgs: _orgs, canonical: _identity), kNoOrg);
      expect(orgOf('/Users/me/development', orgs: _orgs, canonical: _identity), kNoOrg);
    });

    test('symlinks are resolved through the injected canonical', () {
      final links = {
        '/Users/me/dev': '/Users/me/development',
        '/Users/me/dev/rivet/score': '/Users/me/development/rivet/score',
      };
      String canonical(String p) => links[p] ?? p;
      const orgs = [
        OrgConfig(name: 'rivet', roots: ['/Users/me/dev/rivet']),
      ];
      expect(orgOf('/Users/me/development/rivet/score', orgs: orgs, canonical: canonical), kNoOrg);
      expect(orgOf('/Users/me/dev/rivet/score', orgs: _orgs, canonical: canonical), 'rivet');
    });

    test('missing root or path compares literally, without trailing slash', () {
      const orgs = [
        OrgConfig(name: 'rivet', roots: ['/nope/rivet/']),
      ];
      expect(orgOf('/nope/rivet/score', orgs: orgs, canonical: _identity), 'rivet');
      expect(orgOf('/nope/rivet', orgs: orgs, canonical: _identity), 'rivet');
      expect(orgOf('/nope/rivetx', orgs: orgs, canonical: _identity), kNoOrg);
    });

    test('no path is Sem org', () {
      expect(orgOf(null, orgs: _orgs, canonical: _identity), kNoOrg);
      expect(orgOf('/x', orgs: const [], canonical: _identity), kNoOrg);
    });
  });

  group('resolvePath and annotateProjects', () {
    test('path precedence: registered, project_path, cwds, single scan candidate', () {
      expect(resolvePath(name: 'a', registeredPath: '/r', projectPath: '/p', cwds: {'a': '/c'}), '/r');
      expect(resolvePath(name: 'a', projectPath: '/p', cwds: {'a': '/c'}), '/p');
      expect(resolvePath(name: 'a', cwds: {'a': '/c'}), '/c');
      expect(
        resolvePath(
          name: 'a',
          scanIndex: {
            'a': [const ScanCandidate('/s/a', 1)],
          },
        ),
        '/s/a',
      );
      expect(resolvePath(name: 'a'), isNull);
    });

    test('scan candidates: the shallowest wins, a tie at the shallowest depth gives no path', () {
      expect(
        resolvePath(
          name: 'x',
          scanIndex: {
            'x': [const ScanCandidate('/root/docs/repos/x', 2), const ScanCandidate('/root/x', 0)],
          },
        ),
        '/root/x',
      );
      expect(
        resolvePath(
          name: 'x',
          scanIndex: {
            'x': [const ScanCandidate('/root/a/x', 1), const ScanCandidate('/root/b/x', 1)],
          },
        ),
        isNull,
      );
      expect(
        resolvePath(
          name: 'x',
          scanIndex: {
            'x': [
              const ScanCandidate('/root/a/x', 1),
              const ScanCandidate('/root/b/x', 1),
              const ScanCandidate('/root/c/d/x', 2),
            ],
          },
        ),
        isNull,
        reason: 'a deeper candidate never breaks a tie',
      );
    });

    test('union of workflow dirs and registered projects with org, hidden and registered', () {
      final config = DashboardConfig.fromMap(_raw());
      final projects = annotateProjects(
        const [Project(name: 'score', path: '/dev/rivet/score'), Project(name: 'old'), Project(name: 'loose')],
        config,
        canonical: _identity,
        scanIndex: {
          'loose': [const ScanCandidate('/dev/abm/loose', 0)],
        },
      );
      expect(projects.map((p) => p.name), ['score', 'old', 'loose', 'site']);
      expect(projects.map((p) => p.org), ['rivet', kNoOrg, 'abm', 'abm']);
      expect(projects.map((p) => p.hidden), [false, true, false, false]);
      expect(projects.map((p) => p.registered), [true, false, false, true]);
      expect(projects.map((p) => p.path), ['/dev/rivet/score', null, '/dev/abm/loose', '/elsewhere/site']);
      expect(projects.last.cycle, isNull);
    });

    test('cwds give a path and therefore an org', () {
      final config = DashboardConfig.fromMap(_raw());
      final p = annotateProjects(const [Project(name: 'alpha')], config, canonical: _identity).first;
      expect(p.path, '/src/alpha');
      expect(p.org, kNoOrg);
    });

    test('projectsInOrg excludes hidden; pendingInOrg counts unknown projects only in Sem org', () {
      const projects = [
        Project(name: 'a', org: 'rivet'),
        Project(name: 'b', org: 'rivet', hidden: true),
        Project(name: 'c', org: 'abm'),
      ];
      expect(projectsInOrg(projects, 'rivet').map((p) => p.name), ['a']);
      final pending = _pending({'a': 2, 'b': 5, 'c': 1, 'ghost': 7});
      expect(pendingInOrg(pending, projects, null, 'rivet'), 2);
      expect(pendingInOrg(pending, projects, null, 'abm'), 1);
      expect(pendingInOrg(pending, projects, null, kNoOrg), 7);
    });

    test('currentOrg follows the route project and falls back to lastOrg for unknown ones', () {
      const projects = [Project(name: 'a', org: 'rivet'), Project(name: 'c', org: 'abm')];
      const config = DashboardConfig(lastOrg: 'abm');
      expect(currentOrg('a', projects, config), 'rivet');
      expect(currentOrg('ghost', projects, config), 'abm');
      expect(currentOrg('ghost', projects, null), kNoOrg);
    });

    test('switchableOrgs lists configured orgs and Sem org only when something lives there', () {
      const config = DashboardConfig(
        orgs: [
          OrgConfig(name: 'rivet'),
          OrgConfig(name: 'abm'),
        ],
      );
      const projects = [Project(name: 'a', org: 'rivet'), Project(name: 'h', hidden: true)];
      expect(switchableOrgs(config, projects, const []), ['rivet', 'abm']);
      expect(switchableOrgs(config, projects, _pending({'ghost': 1})), ['rivet', 'abm', kNoOrg]);
      expect(switchableOrgs(config, [...projects, const Project(name: 'loose')], const []), ['rivet', 'abm', kNoOrg]);
    });
  });

  group('config mutations', () {
    List<String> keys(Map<String, dynamic> m) => m.keys.toList();

    test('createOrg appends, sets lastOrg, keeps keys and order, and leaves the input untouched', () {
      final raw = _raw();
      final before = jsonEncode(raw);
      final out = createOrg('pessoal', ['/dev/pessoal'])(raw);
      expect(jsonEncode(raw), before);
      expect(keys(out), keys(raw));
      expect((out['orgs'] as List).last, {
        'name': 'pessoal',
        'roots': ['/dev/pessoal'],
      });
      expect((out['orgs'] as List).first, {
        'name': 'rivet',
        'roots': ['/dev/rivet'],
        'color': 'red',
      });
      expect(out['lastOrg'], 'pessoal');
      expect(out['unknown'], {'keep': true});
    });

    test('createOrg on an empty file adds the new keys at the end', () {
      final out = createOrg('rivet', ['/dev/rivet'])({'engineDir': '/e'});
      expect(keys(out), ['engineDir', 'orgs', 'lastOrg']);
    });

    test('createOrg rejects Sem org, duplicates, empty names and overlapping roots', () {
      expect(() => createOrg(kNoOrg, ['/x'])(_raw()), throwsA(isA<ConfigValidationException>()));
      expect(() => createOrg('rivet', ['/x'])(_raw()), throwsA(isA<ConfigValidationException>()));
      expect(() => createOrg('  ', ['/x'])(_raw()), throwsA(isA<ConfigValidationException>()));
      expect(() => createOrg('sub', ['/dev/rivet/inner'])(_raw()), throwsA(isA<ConfigValidationException>()));
      expect(() => createOrg('sup', ['/dev'])(_raw()), throwsA(isA<ConfigValidationException>()));
      expect(createOrg('sib', ['/dev/rivetx'])(_raw())['lastOrg'], 'sib');
    });

    test('saveOrgs with a rename rewrites projects[].org and lastOrg', () {
      final out = saveOrgs(
        const [
          OrgConfig(name: 'rivetscore', roots: ['/dev/rivet']),
          OrgConfig(name: 'abm', roots: ['/dev/abm']),
        ],
        renames: {'rivet': 'rivetscore'},
      )(_raw());
      expect((out['orgs'] as List).first, {
        'name': 'rivetscore',
        'roots': ['/dev/rivet'],
        'color': 'red',
      });
      expect((out['projects'] as List).map((p) => (p as Map)['org']), ['rivetscore', 'abm']);
      expect(out['lastOrg'], 'rivetscore');
      expect(keys(out), keys(_raw()));
    });

    test('removing an org drops the explicit org of its projects and clears lastOrg', () {
      final out = removeOrg('rivet')(_raw());
      expect((out['orgs'] as List).map((o) => (o as Map)['name']), ['abm']);
      final score = (out['projects'] as List).first as Map;
      expect(score.containsKey('org'), isFalse);
      expect(score['path'], '/dev/rivet/score');
      expect((out['projects'] as List).last, {'name': 'site', 'path': '/elsewhere/site', 'org': 'abm'});
      expect(out.containsKey('lastOrg'), isFalse);
      final re = annotateProjects(const [], DashboardConfig.fromMap(out), canonical: _identity);
      expect(re.map((p) => (p.name, p.org)), [('score', kNoOrg), ('site', 'abm')]);
    });

    test('saveOrgs validates the new list', () {
      expect(
        () => saveOrgs(const [
          OrgConfig(name: 'a', roots: ['/x']),
          OrgConfig(name: 'a', roots: ['/y']),
        ])(_raw()),
        throwsA(isA<ConfigValidationException>()),
      );
    });

    test('setLastOrg accepts orgs and Sem org only', () {
      expect(setLastOrg('abm')(_raw())['lastOrg'], 'abm');
      expect(setLastOrg(kNoOrg)(_raw())['lastOrg'], kNoOrg);
      expect(() => setLastOrg('nope')(_raw()), throwsA(isA<ConfigValidationException>()));
    });

    test('addProject appends, clears hidden and rejects duplicates by name or path', () {
      final out = addProject(name: 'old', path: '/dev/abm/old', org: 'abm')(_raw());
      expect((out['projects'] as List).last, {'name': 'old', 'path': '/dev/abm/old', 'org': 'abm'});
      expect(out['hidden'], isEmpty);
      expect(() => addProject(name: 'score', path: '/x')(_raw()), throwsA(isA<ConfigValidationException>()));
      expect(
        () => addProject(name: 'other', path: '/dev/rivet/score/')(_raw()),
        throwsA(isA<ConfigValidationException>()),
      );
      expect(() => addProject(name: 'n', path: '/p', org: 'nope')(_raw()), throwsA(isA<ConfigValidationException>()));
      final noOrg = addProject(name: 'n', path: '/p')({});
      expect(noOrg, {
        'projects': [
          {'name': 'n', 'path': '/p'},
        ],
      });
    });

    test('addProject over an entry left by setProjectOrg without path merges path and keeps org', () {
      final pinned = setProjectOrg('loose', 'abm')(_raw());
      final out = addProject(name: 'loose', path: '/dev/rivet/loose')(pinned);

      final entries = [
        for (final p in out['projects'] as List)
          if ((p as Map)['name'] == 'loose') p,
      ];
      expect(entries, [
        {'name': 'loose', 'org': 'abm', 'path': '/dev/rivet/loose'},
      ]);
      expect(
        () => addProject(name: 'loose', path: '/elsewhere/loose')(out),
        throwsA(isA<ConfigValidationException>().having((e) => e.message, 'message', 'projeto já adicionado: "loose"')),
      );
    });

    test('setProjectOrg updates, removes or creates the entry', () {
      expect(((setProjectOrg('score', 'abm')(_raw())['projects'] as List).first as Map)['org'], 'abm');
      expect(((setProjectOrg('score', null)(_raw())['projects'] as List).first as Map).containsKey('org'), isFalse);
      final created = setProjectOrg('loose', 'rivet', path: '/dev/abm/loose')(_raw());
      expect((created['projects'] as List).last, {'name': 'loose', 'path': '/dev/abm/loose', 'org': 'rivet'});
      expect((created['projects'] as List).length, 3);
      expect(() => setProjectOrg('score', 'nope')(_raw()), throwsA(isA<ConfigValidationException>()));
    });

    test('hide and unhide keep a single entry per name', () {
      final hidden = hideProject('score')(hideProject('score')(_raw()));
      expect(hidden['hidden'], ['old', 'score']);
      expect(unhideProject('old')(hidden)['hidden'], ['score']);
      expect(unhideProject('x')({}).containsKey('hidden'), isFalse);
      expect(hideProject('x')({})['hidden'], ['x']);
    });
  });

  group('org tracker', () {
    Map<String, dynamic> first(Map<String, dynamic> out) => (out['orgs'] as List).first as Map<String, dynamic>;

    test('parse: unknown kind is no tracker; blank fields are null and missing names them', () {
      expect(OrgTracker.fromRaw('x'), isNull);
      expect(OrgTracker.fromRaw({'kind': 'trello'}), isNull);
      final jira = OrgTracker.fromRaw({
        'kind': 'jira',
        'site': ' x.atlassian.net ',
        'project': 'LC',
        'base': 'release',
      });
      expect(jira, const OrgTracker(kind: TrackerKind.jira, site: 'x.atlassian.net', project: 'LC', releaseBase: true));
      expect(jira!.missing, 'informe o site, a chave do projeto e o email do Jira');
      expect(const OrgTracker(kind: TrackerKind.ado, org: 'o', project: 'P 1').missing, isNull);
      expect(const OrgTracker(kind: TrackerKind.linear).missing, isNull);
      expect(
        const OrgTracker(kind: TrackerKind.jira, site: 's', project: 'l c', email: 'e').missing,
        'chave do projeto Jira inválida (ex.: LC)',
      );
    });

    test('updateOrg writes tracker only when it changes, drops the old kind fields and keeps unknown keys', () {
      final raw = _raw();
      first(raw)['tracker'] = {'kind': 'ado', 'org': 'o', 'project': 'p', 'note': 'keep'};
      final untouched = applyConfigMutation(
        raw,
        updateOrg(
          'rivet',
          OrgConfig(name: 'rivet', roots: const ['/dev/rivet'], tracker: OrgTracker.fromRaw(first(raw)['tracker'])),
        ),
      );
      expect(untouched, isNull);

      final jira = applyConfigMutation(
        raw,
        updateOrg(
          'rivet',
          const OrgConfig(
            name: 'rivet',
            roots: ['/dev/rivet'],
            tracker: OrgTracker(kind: TrackerKind.jira, site: 's', project: 'LC', email: 'e', releaseBase: true),
          ),
        ),
      )!;
      expect(first(jira)['tracker'], {
        'note': 'keep',
        'kind': 'jira',
        'project': 'LC',
        'site': 's',
        'email': 'e',
        'base': 'release',
      });

      final none = applyConfigMutation(jira, updateOrg('rivet', const OrgConfig(name: 'rivet', roots: ['/dev/rivet'])))!;
      expect(first(none).containsKey('tracker'), isFalse);
    });

    test('an invalid raw tracker survives a save without tracker', () {
      final raw = _raw();
      first(raw)['tracker'] = {'kind': 'trello'};
      expect(applyConfigMutation(raw, updateOrg('rivet', const OrgConfig(name: 'rivet', roots: ['/dev/rivet']))), isNull);
    });

    test('createOrg writes tracker when given', () {
      final out = applyConfigMutation(
        _raw(),
        createOrg('novo', const ['/dev/novo'], tracker: const OrgTracker(kind: TrackerKind.linear, team: 'LC')),
      )!;
      expect(((out['orgs'] as List).last as Map)['tracker'], {'kind': 'linear', 'team': 'LC'});
    });
  });

  group('org agent', () {
    test('parse: unknown provider is Anthropic, an invalid account and a blank model are dropped', () {
      expect(OrgAgent.fromRaw('x'), isNull);
      expect(
        OrgAgent.fromRaw({'provider': 'antigravity', 'account': 'lumen.io', 'model': ' gemini-x '}),
        const OrgAgent(provider: AgentProvider.antigravity, account: 'lumen.io', model: 'gemini-x'),
      );
      expect(OrgAgent.fromRaw({'provider': 'openai', 'account': '../x', 'model': ' '}), OrgAgent.anthropic);
    });

    test('updateOrg writes agent only when it changes, keeps unknown keys and drops a cleared account', () {
      final raw = _raw();
      ((raw['orgs'] as List).first as Map)['agent'] = {'provider': 'antigravity', 'account': 'old', 'note': 'keep'};
      final untouched = applyConfigMutation(
        raw,
        updateOrg(
          'rivet',
          OrgConfig(
            name: 'rivet',
            roots: const ['/dev/rivet'],
            agent: OrgAgent.fromRaw(((raw['orgs'] as List).first as Map)['agent']),
          ),
        ),
      );
      expect(untouched, isNull);

      final out = applyConfigMutation(
        raw,
        updateOrg(
          'rivet',
          const OrgConfig(
            name: 'rivet',
            roots: ['/dev/rivet'],
            agent: OrgAgent(provider: AgentProvider.antigravity, model: 'gemini-x'),
          ),
        ),
      )!;
      expect(((out['orgs'] as List).first as Map)['agent'], {
        'provider': 'antigravity',
        'note': 'keep',
        'model': 'gemini-x',
      });
      expect(((raw['orgs'] as List).first as Map)['agent'], {
        'provider': 'antigravity',
        'account': 'old',
        'note': 'keep',
      });
    });

    test('createOrg writes agent when given', () {
      final out = applyConfigMutation(
        _raw(),
        createOrg('novo', const ['/dev/novo'], agent: const OrgAgent(provider: AgentProvider.antigravity)),
      )!;
      expect(((out['orgs'] as List).last as Map)['agent'], {'provider': 'antigravity'});
    });

    test('agentFor: org agent for a prompt, Anthropic for a /skill, an unknown org and no agent', () {
      final config = DashboardConfig.parse(
        jsonEncode({
          'orgs': [
            {
              'name': 'lumen',
              'roots': ['/dev/l'],
              'agent': {'provider': 'antigravity', 'account': 'lumen.io'},
            },
            {
              'name': 'rvt',
              'roots': ['/dev/o'],
            },
          ],
        }),
      );
      const agy = OrgAgent(provider: AgentProvider.antigravity, account: 'lumen.io');
      expect(agentFor('lumen', config, 'liste as pastas'), agy);
      expect(agentFor('lumen', config, '  /review 12'), OrgAgent.anthropic);
      expect(agentFor('lumen', config, '/kickoff ABC-1'), OrgAgent.anthropic);
      expect(agentFor('rvt', config, 'oi'), OrgAgent.anthropic);
      expect(agentFor('nope', config, 'oi'), OrgAgent.anthropic);
      expect(agentFor(null, config, 'oi'), OrgAgent.anthropic);
    });
  });

  group('org github', () {
    Map<String, dynamic> withGithub() {
      final raw = _raw();
      ((raw['orgs'] as List).first as Map)['github'] = {
        'account': 'acct-a',
        'owners': ['org-x', 'bad owner'],
        'note': 'keep',
      };
      return raw;
    }

    test('updateOrg with a new name and github writes once, keeping unknown keys', () {
      const draft = OrgConfig(
        name: 'rivetscore',
        roots: ['/dev/rivet'],
        github: OrgGithub(account: 'acct-b', owners: ['org-y', 'Org-Z']),
      );
      final raw = withGithub();
      final out = applyConfigMutation(raw, updateOrg('rivet', draft))!;
      expect((out['orgs'] as List).first, {
        'name': 'rivetscore',
        'roots': ['/dev/rivet'],
        'color': 'red',
        'github': {
          'account': 'acct-b',
          'owners': ['org-y', 'Org-Z'],
          'note': 'keep',
        },
      });
      expect((out['orgs'] as List).last, {
        'name': 'abm',
        'roots': ['/dev/abm'],
      });
      expect(out['lastOrg'], 'rivetscore');
      expect(out['unknown'], {'keep': true});
      expect(DashboardConfig.fromMap(out).orgs.first.github, draft.github);
    });

    test('a null draft github keeps the raw entry, invalid owners included', () {
      final out = updateOrg('rivet', const OrgConfig(name: 'rivet', roots: ['/dev/rivet', '/vol/rivet']))(withGithub());
      expect(((out['orgs'] as List).first as Map)['github'], withGithub()['orgs'][0]['github']);
    });

    test('saving another org leaves an untouched github raw', () {
      final out = updateOrg('abm', const OrgConfig(name: 'abm', roots: ['/dev/abm2']))(withGithub());
      expect(((out['orgs'] as List).first as Map)['github'], {
        'account': 'acct-a',
        'owners': ['org-x', 'bad owner'],
        'note': 'keep',
      });
    });

    test('an equal github is not rewritten, so nothing changes', () {
      const same = OrgConfig(
        name: 'rivet',
        roots: ['/dev/rivet'],
        github: OrgGithub(account: 'acct-a', owners: ['org-x']),
      );
      expect(applyConfigMutation(withGithub(), updateOrg('rivet', same)), isNull);
    });

    test('an account that is not a login parses as null', () {
      expect(
        OrgGithub.fromRaw({
          'account': '@foo',
          'owners': ['org-x'],
        })?.account,
        isNull,
      );
      expect(OrgGithub.fromRaw({'account': 'foo', 'owners': []})?.account, 'foo');
    });

    test('validateOrgs rejects an account that is not a login', () {
      const orgs = [
        OrgConfig(
          name: 'a',
          github: OrgGithub(account: '@foo'),
        ),
      ];
      expect(validateOrgs(orgs), contains('@foo'));
    });

    test('a null account is written as null', () {
      const draft = OrgConfig(
        name: 'abm',
        roots: ['/dev/abm'],
        github: OrgGithub(owners: ['org-x']),
      );
      final out = updateOrg('abm', draft)(_raw());
      expect(((out['orgs'] as List).last as Map)['github'], {
        'account': null,
        'owners': ['org-x'],
      });
    });

    test('an invalid or case-insensitively repeated owner is a ConfigWriteException', () {
      for (final owners in [
        ['a b'],
        ['org-x', 'ORG-X'],
        ['-lead'],
      ]) {
        expect(
          () => applyConfigMutation(
            _raw(),
            updateOrg(
              'rivet',
              OrgConfig(
                name: 'rivet',
                github: OrgGithub(owners: owners),
              ),
            ),
          ),
          throwsA(isA<ConfigWriteException>().having((e) => e.message, 'message', contains('"rivet"'))),
          reason: '$owners',
        );
      }
    });

    test('createOrg writes github only when given and validates its owners', () {
      final out = createOrg('p', ['/dev/p'], github: const OrgGithub(account: 'acct-a', owners: ['org-x']))(_raw());
      expect((out['orgs'] as List).last, {
        'name': 'p',
        'roots': ['/dev/p'],
        'github': {
          'account': 'acct-a',
          'owners': ['org-x'],
        },
      });
      expect(((createOrg('q', ['/dev/q'])(_raw())['orgs'] as List).last as Map).containsKey('github'), isFalse);
      expect(
        () => createOrg('p', ['/dev/p'], github: const OrgGithub(owners: ['x y']))(_raw()),
        throwsA(isA<ConfigValidationException>()),
      );
    });

    test('githubFor reads the org scope; Sem org, unknown and unconfigured orgs are the active account', () {
      final config = DashboardConfig.fromMap(withGithub());
      expect(githubFor('rivet', config), const GithubScope(account: 'acct-a', owners: ['org-x']));
      expect(githubFor('abm', config), GithubScope.none);
      expect(githubFor(kNoOrg, config), const GithubScope());
      expect(githubFor('ghost', config), GithubScope.none);
      expect(githubFor(null, config), GithubScope.none);
      expect(githubFor('rivet', null), GithubScope.none);
      expect(GithubScope.none.account, isNull);
      expect(GithubScope.none.owners, isEmpty);
    });

    test('GithubScope equality follows account and owners in order', () {
      expect(const GithubScope(account: 'a', owners: ['x', 'y']), const GithubScope(account: 'a', owners: ['x', 'y']));
      expect(
        const GithubScope(account: 'a', owners: ['x', 'y']),
        isNot(const GithubScope(account: 'a', owners: ['y', 'x'])),
      );
      expect(const GithubScope(account: 'a'), isNot(const GithubScope(account: 'b')));
    });
  });

  group('diffConfig', () {
    final base = DashboardConfig.fromMap(_raw());

    test('lastOrg, hidden and org names only re-emit', () {
      expect(diffConfig(base, DashboardConfig.fromMap(setLastOrg('abm')(_raw()))), ConfigChange.reemit);
      expect(diffConfig(base, DashboardConfig.fromMap(hideProject('score')(_raw()))), ConfigChange.reemit);
      final renamed = _raw();
      (renamed['orgs'] as List)[0] = {
        'name': 'rivetscore',
        'roots': ['/dev/rivet'],
      };
      expect(diffConfig(base, DashboardConfig.fromMap(renamed)), ConfigChange.reemit);
      expect(diffConfig(base, DashboardConfig.fromMap(_raw())), ConfigChange.reemit);
    });

    test('renaming an org pinned by a project or re-pinning it only re-emits', () {
      final renamed = saveOrgs(
        const [
          OrgConfig(name: 'rivetscore', roots: ['/dev/rivet']),
          OrgConfig(name: 'abm', roots: ['/dev/abm']),
        ],
        renames: {'rivet': 'rivetscore'},
      )(_raw());
      expect((renamed['projects'] as List).first['org'], 'rivetscore');
      expect(diffConfig(base, DashboardConfig.fromMap(renamed)), ConfigChange.reemit);
      expect(diffConfig(base, DashboardConfig.fromMap(setProjectOrg('score', null)(_raw()))), ConfigChange.reemit);
      expect(diffConfig(base, DashboardConfig.fromMap(setProjectOrg('site', 'rivet')(_raw()))), ConfigChange.reemit);
    });

    test('a different set of roots rescans; the same roots on another org do not', () {
      expect(diffConfig(base, DashboardConfig.fromMap(createOrg('p', ['/dev/p'])(_raw()))), ConfigChange.rescan);
      final moved = _raw();
      (moved['orgs'] as List)[0] = {'name': 'rivet', 'roots': []};
      (moved['orgs'] as List)[1] = {
        'name': 'abm',
        'roots': ['/dev/abm/', '/dev/rivet'],
      };
      expect(diffConfig(base, DashboardConfig.fromMap(moved)), ConfigChange.reemit);
    });

    test('project name/path or cwds changes reload', () {
      expect(diffConfig(base, DashboardConfig.fromMap(addProject(name: 'n', path: '/n')(_raw()))), ConfigChange.reload);
      final cwds = _raw();
      (cwds['cwds'] as Map)['beta'] = '/src/beta';
      expect(diffConfig(base, DashboardConfig.fromMap(cwds)), ConfigChange.reload);
    });
  });

  group('validateOrgs', () {
    test('accepts distinct names and disjoint roots', () {
      expect(validateOrgs(_orgs), isNull);
      expect(validateOrgs(const []), isNull);
    });

    test('rejects reserved name, duplicates, empty root and overlap in either direction', () {
      expect(validateOrgs(const [OrgConfig(name: kNoOrg)]), isNotNull);
      expect(validateOrgs(const [OrgConfig(name: 'a'), OrgConfig(name: 'a')]), isNotNull);
      expect(
        validateOrgs(const [
          OrgConfig(name: 'a', roots: ['']),
        ]),
        isNotNull,
      );
      expect(
        validateOrgs(const [
          OrgConfig(name: 'a', roots: ['/d/a']),
          OrgConfig(name: 'b', roots: ['/d/a/x']),
        ]),
        contains('sobrepõe'),
      );
      expect(
        validateOrgs(const [
          OrgConfig(name: 'a', roots: ['/d/a/x']),
          OrgConfig(name: 'b', roots: ['/d/a/']),
        ]),
        isNotNull,
      );
      expect(
        validateOrgs(const [
          OrgConfig(name: 'a', roots: ['/d/a']),
          OrgConfig(name: 'b', roots: ['/d/ab']),
        ]),
        isNull,
      );
    });

    test('rejects a slash in the name, which would break the /o/<org> route', () {
      expect(validateOrgs(const [OrgConfig(name: 'rivet/app')]), 'o nome da org não pode ter "/"');
      expect(validateOrgs(const [OrgConfig(name: 'ABM Soluções')]), isNull);
    });

    test('validates github owners by login format and case-insensitive duplicates', () {
      expect(
        validateOrgs(const [
          OrgConfig(
            name: 'a',
            github: OrgGithub(owners: ['org-x', 'Org-Y']),
          ),
        ]),
        isNull,
      );
      expect(
        validateOrgs(const [
          OrgConfig(
            name: 'a',
            github: OrgGithub(owners: ['a b']),
          ),
        ]),
        'org do GitHub inválida: "a b" em "a"',
      );
      expect(
        validateOrgs(const [
          OrgConfig(
            name: 'a',
            github: OrgGithub(owners: ['org-x', 'ORG-x']),
          ),
        ]),
        'org do GitHub repetida: "ORG-x" em "a"',
      );
      expect(validateOwners(['a' * 39]), isNull);
      expect(validateOwners(['a' * 40]), isNotNull);
    });
  });

  group('org sessions', () {
    const rvt = OrgConfig(name: 'RVT', roots: ['/dev/rvt', '/vol/rvt']);
    const projects = [Project(name: 'a', org: 'RVT')];
    final activity = _session('', 1, org: 'RVT', cwd: '/dev/rvt', extra: ['/vol/rvt']);

    test('a pending org session counts in its org and never in Sem org', () {
      const config = DashboardConfig(orgs: [rvt]);
      final sessions = [_session('a', 1), activity];
      expect(sessionOrg(activity, projects, config), 'RVT');
      expect(pendingInOrg(sessions, projects, config, 'RVT'), 2);
      expect(pendingInOrg(sessions, projects, config, kNoOrg), 0);
      expect(switchableOrgs(config, projects, sessions), ['RVT']);
    });

    test('a renamed org keeps the session through its cwd; a removed org leaves it in Sem org', () {
      const renamed = DashboardConfig(
        orgs: [
          OrgConfig(name: 'Rivet', roots: ['/dev/rvt', '/vol/rvt']),
        ],
      );
      const renamedProjects = [Project(name: 'a', org: 'Rivet')];
      expect(sessionOrg(activity, renamedProjects, renamed), 'Rivet');
      expect(pendingInOrg([activity], renamedProjects, renamed, 'Rivet'), 1);

      const removed = DashboardConfig(
        orgs: [
          OrgConfig(name: 'abm', roots: ['/dev/abm']),
        ],
      );
      const loose = [Project(name: 'a')];
      expect(sessionOrg(activity, loose, removed), kNoOrg);
      expect(pendingInOrg([activity], loose, removed, kNoOrg), 1);
      expect(switchableOrgs(removed, const [], [activity]), ['abm', kNoOrg]);
    });

    test('project sessions keep their rule: unknown project in Sem org, hidden project in none', () {
      const config = DashboardConfig(orgs: [rvt]);
      const withHidden = [...projects, Project(name: 'h', org: 'RVT', hidden: true)];
      expect(sessionOrg(_session('a', 0), withHidden, config), 'RVT');
      expect(sessionOrg(_session('ghost', 0), withHidden, config), kNoOrg);
      expect(sessionOrg(_session('h', 0), withHidden, config), isNull);
    });

    test('routeOrg reads the project org under /p/ and the name under /o/', () {
      expect(routeOrg('/p/a/flow', projects), 'RVT');
      expect(routeOrg('/p/a', projects), 'RVT');
      expect(routeOrg('/p/ghost/flow', projects), isNull);
      expect(routeOrg('/o/x/sessions', projects), 'x');
      expect(routeOrg('/o/x', projects), 'x');
      expect(routeOrg('/o/ABM%20Solu%C3%A7%C3%B5es/sessions/s1', projects), 'ABM Soluções');
      expect(routeOrg('/', projects), isNull);
      expect(routeOrg('/settings', projects), isNull);
    });

    test('orgSessionDirs is the first root plus the others in config order', () {
      final (cwd, additional) = orgSessionDirs(rvt)!;
      expect(cwd, '/dev/rvt');
      expect(additional, ['/vol/rvt']);
      final (single, none) = orgSessionDirs(const OrgConfig(name: 'one', roots: ['/dev/one']))!;
      expect(single, '/dev/one');
      expect(none, isEmpty);
      expect(orgSessionDirs(const OrgConfig(name: 'none')), isNull);
    });
  });

  group('shell helpers', () {
    const projects = [Project(name: 'a', org: 'rivet'), Project(name: 'z')];
    const config = DashboardConfig(orgs: _orgs, lastOrg: 'abm');

    test('isShellLocation accepts only /p/<x> and /o/<x> routes', () {
      expect(isShellLocation('/p/a/flow'), isTrue);
      expect(isShellLocation('/p/a'), isTrue);
      expect(isShellLocation('/o/Sem%20org/sessions'), isTrue);
      expect(isShellLocation('/'), isFalse);
      expect(isShellLocation('/p'), isFalse);
      expect(isShellLocation('/settings'), isFalse);
      expect(isShellLocation('/about'), isFalse);
    });

    test('isShellLocation gate: the gate screen lives outside the shell', () {
      expect(isShellLocation('/p/x/gate/plan'), isFalse);
      expect(isShellLocation('/p/x/gate/pr'), isFalse);
      expect(isShellLocation('/p/x/runs'), isTrue);
      expect(isShellLocation('/p/gate'), isTrue);
    });

    test('orgConfigOf finds a configured org only', () {
      expect(orgConfigOf(config, 'abm')?.roots, hasLength(2));
      expect(orgConfigOf(config, kNoOrg), isNull);
      expect(orgConfigOf(config, 'gone'), isNull);
      expect(orgConfigOf(null, 'abm'), isNull);
    });

    test('paletteOrg: route org in the shell, unknown project keeps lastOrg, landing org on /', () {
      expect(paletteOrg('/p/a/flow', config, projects), 'rivet');
      expect(paletteOrg('/p/ghost/flow', config, projects), 'abm');
      expect(paletteOrg('/o/rivet/sessions', config, projects), 'rivet');
      expect(paletteOrg('/o/Sem%20org/sessions', config, projects), kNoOrg);
      expect(paletteOrg('/', config, projects), 'abm');
      expect(paletteOrg('/?org=rivet', config, projects), 'abm');
      expect(paletteOrg('/', const DashboardConfig(orgs: _orgs), projects), isNull);
      expect(paletteOrg('/settings', config, projects), isNull);
      expect(paletteOrg('/about', config, projects), isNull);
    });

    test('firstPendingInOrg points at the project or at the org activities', () {
      final sessions = [
        _session('a', 0),
        _session('a', 2),
        _session('', 1, org: 'abm', cwd: '/dev/abm'),
        _session('', 3, org: 'removed', cwd: '/nowhere'),
        _session('ghost', 1),
      ];
      expect(firstPendingInOrg(sessions, projects, config, 'rivet'), (name: 'a', location: '/p/a/sessions'));
      expect(firstPendingInOrg(sessions, projects, config, 'abm'), (name: 'abm', location: '/o/abm/sessions'));
      expect(firstPendingInOrg(sessions, projects, config, kNoOrg), (name: kNoOrg, location: '/o/Sem%20org/sessions'));
      expect(firstPendingInOrg([_session('ghost', 1)], projects, config, kNoOrg)?.name, 'ghost');
      expect(firstPendingInOrg(sessions, projects, config, 'gone'), isNull);
    });
  });

  group('landingFor', () {
    const projects = [Project(name: 'a', org: 'rivet'), Project(name: 'z')];

    test('no orgs → create org, regardless of lastOrg', () {
      expect(landingFor(const DashboardConfig(lastOrg: 'rivet'), projects, const []), isA<CreateOrgLanding>());
    });

    test('valid lastOrg opens directly', () {
      expect(
        landingFor(const DashboardConfig(orgs: _orgs, lastOrg: 'abm'), projects, const []),
        isA<OpenOrgLanding>().having((l) => l.org, 'org', 'abm'),
      );
      expect(
        landingFor(const DashboardConfig(orgs: _orgs, lastOrg: kNoOrg), projects, const []),
        isA<OpenOrgLanding>().having((l) => l.org, 'org', kNoOrg),
      );
    });

    test('missing or invalid lastOrg offers the orgs, plus Sem org only when it has visible projects', () {
      expect(
        landingFor(const DashboardConfig(orgs: _orgs), projects, const []),
        isA<ChooseOrgLanding>().having((l) => l.options, 'options', ['rivet', 'abm', kNoOrg]),
      );
      expect(
        landingFor(const DashboardConfig(orgs: _orgs, lastOrg: 'gone'), const [
          Project(name: 'z', hidden: true),
        ], const []),
        isA<ChooseOrgLanding>().having((l) => l.options, 'options', ['rivet', 'abm']),
      );
      expect(
        landingFor(const DashboardConfig(orgs: _orgs, lastOrg: kNoOrg), const [], const []),
        isA<ChooseOrgLanding>(),
      );
    });

    test('a pending session of an unknown project offers Sem org exactly like switchableOrgs', () {
      const visible = [Project(name: 'a', org: 'rivet'), Project(name: 'h', hidden: true)];
      const config = DashboardConfig(orgs: _orgs, lastOrg: kNoOrg);

      for (final pending in [
        const <SessionSummary>[],
        _pending({'h': 2}),
        _pending({'a': 3}),
      ]) {
        expect(
          landingFor(config, visible, pending),
          isA<ChooseOrgLanding>().having((l) => l.options, 'options', switchableOrgs(config, visible, pending)),
          reason: pending.map((s) => s.project).join(','),
        );
      }
      expect(switchableOrgs(config, visible, _pending({'ghost': 1})), contains(kNoOrg));
      expect(
        landingFor(config, visible, _pending({'ghost': 1})),
        isA<OpenOrgLanding>().having((l) => l.org, 'org', kNoOrg),
      );
    });
  });

  group('DashboardConfig.parse with orgs', () {
    OrgGithub? githubOf(Object? github) => DashboardConfig.fromMap({
      'orgs': [
        {'name': 'o', 'github': github},
      ],
    }).orgs.single.github;

    test('github absent, partial and invalid', () {
      expect(githubOf(null), isNull);
      expect(githubOf('acct-a'), isNull);
      expect(githubOf(['acct-a']), isNull);
      final partial = githubOf({'account': 'acct-a'})!;
      expect(partial, const OrgGithub(account: 'acct-a'));
      expect(
        githubOf({
          'owners': ['org-x'],
        }),
        const OrgGithub(owners: ['org-x']),
      );
      expect(githubOf({'account': '', 'owners': 'org-x'}), const OrgGithub());
      expect(githubOf({'account': 3, 'owners': null}), const OrgGithub());
      expect(
        githubOf({
          'account': 'acct-b',
          'owners': ['org-x', 'a b', 7, '', 'ORG-X', '-x', 'org-y'],
        }),
        const OrgGithub(account: 'acct-b', owners: ['org-x', 'org-y']),
      );
    });

    test('reads orgs, projects, hidden and lastOrg, skipping invalid entries', () {
      final config = DashboardConfig.parse(
        jsonEncode({
          'orgs': [
            {
              'name': 'rivet',
              'roots': ['/dev/rivet', 3],
            },
            {
              'roots': ['/x'],
            },
            'junk',
          ],
          'projects': [
            {'name': 'score', 'path': '/dev/rivet/score', 'org': 'rivet'},
            {'name': 'bare'},
            {'path': '/no/name'},
          ],
          'hidden': ['old', 1, ''],
          'lastOrg': kNoOrg,
        }),
      );
      expect(config.orgs.single.name, 'rivet');
      expect(config.orgs.single.roots, ['/dev/rivet']);
      expect(config.projects.map((p) => (p.name, p.path, p.org)), [
        ('score', '/dev/rivet/score', 'rivet'),
        ('bare', null, null),
      ]);
      expect(config.hidden, ['old']);
      expect(config.lastOrg, kNoOrg);
      expect(config.orgs.single.github, isNull);
      final empty = DashboardConfig.parse('{}');
      expect(empty.orgs, isEmpty);
      expect(empty.projects, isEmpty);
      expect(empty.hidden, isEmpty);
      expect(empty.lastOrg, isNull);
    });
  });

  group('projectNameFor', () {
    bool none(String _) => false;

    test('remote name without .git, underscores to dashes', () {
      expect(
        projectNameFor(rootBasename: 'my_repo', remoteUrl: 'git@host:org/My_Repo.git', workflowExists: none).name,
        'My-Repo',
      );
      expect(
        projectNameFor(rootBasename: 'x', remoteUrl: 'https://host/org/repo.git', workflowExists: none).name,
        'repo',
      );
      expect(projectNameFor(rootBasename: 'x', remoteUrl: 'https://host/org/repo', workflowExists: none).name, 'repo');
    });

    test('no remote uses the root basename', () {
      expect(projectNameFor(rootBasename: 'my_repo', workflowExists: none).name, 'my-repo');
      expect(projectNameFor(rootBasename: 'my_repo', remoteUrl: '', workflowExists: none).name, 'my-repo');
    });

    test('divergence: existing workflow dir under the raw basename wins and is reported', () {
      final r = projectNameFor(
        rootBasename: 'local_name',
        remoteUrl: 'git@host:org/remote-name.git',
        workflowExists: (n) => n == 'local_name',
      );
      expect(r.name, 'local_name');
      expect(r.divergence, 'workflow existente em local_name; usando local_name (remote: remote-name)');
      final both = projectNameFor(
        rootBasename: 'local_name',
        remoteUrl: 'git@host:org/remote-name.git',
        workflowExists: (n) => n == 'local_name' || n == 'remote-name',
      );
      expect((both.name, both.divergence), ('remote-name', null));
    });
  });

  group('permission mode', () {
    Map<String, dynamic> withModes({Object? global, Object? rivet}) {
      final raw = _raw();
      if (global != null) raw['permissionMode'] = global;
      if (rivet != null) ((raw['orgs'] as List).first as Map)['permissionMode'] = rivet;
      return raw;
    }

    Map<String, dynamic> orgEntry(Map<String, dynamic> out, int i) => (out['orgs'] as List)[i] as Map<String, dynamic>;

    test('global and org modes parse; absent or invalid global is acceptEdits, absent or invalid org inherits', () {
      final config = DashboardConfig.fromMap(withModes(global: 'acceptEdits', rivet: 'auto'));
      expect(config.permissionMode, PermissionMode.acceptEdits);
      expect(config.orgs.first.permissionMode, PermissionMode.auto);
      expect(config.orgs.last.permissionMode, isNull);

      expect(DashboardConfig.fromMap(_raw()).permissionMode, PermissionMode.acceptEdits);
      final invalid = DashboardConfig.fromMap(withModes(global: 'plan', rivet: 'dontAsk'));
      expect(invalid.permissionMode, PermissionMode.acceptEdits);
      expect(invalid.orgs.first.permissionMode, isNull);
      expect(DashboardConfig.fromMap(withModes(rivet: 7)).orgs.first.permissionMode, isNull);
      expect(PermissionMode.parse('default'), PermissionMode.defaultMode);
      expect(PermissionMode.values.map((m) => m.wire), ['default', 'acceptEdits', 'auto', 'bypassPermissions', 'plan']);
      expect(kConfigPermissionModes.map((m) => m.wire), ['default', 'acceptEdits', 'auto', 'bypassPermissions']);
    });

    test('setAdvanced trims, strips the slash of skills and removes blank keys', () {
      final raw = <String, dynamic>{
        'engineDir': '/old',
        'nodePath': '/n',
        'paletteSkills': ['a'],
        'orgs': [],
      };
      final out = setAdvanced(engineDir: ' /e ', nodePath: '', paletteSkills: [' /fix ', '', 'status'])(raw);
      expect(out['engineDir'], '/e');
      expect(out.containsKey('nodePath'), isFalse);
      expect(out['paletteSkills'], ['fix', 'status']);
      expect(out['orgs'], isEmpty);
      expect(setAdvanced(paletteSkills: const [])(raw).containsKey('paletteSkills'), isFalse);
      expect(raw['engineDir'], '/old', reason: 'the input map is not touched');
    });

    test('setGlobalPermissionMode writes the key at the end and keeps the rest', () {
      final raw = _raw();
      final out = setGlobalPermissionMode(PermissionMode.defaultMode)(raw);
      expect(out.keys.last, 'permissionMode');
      expect(out['permissionMode'], 'default');
      expect(out['unknown'], {'keep': true});
      expect(raw.containsKey('permissionMode'), isFalse);
      expect(applyConfigMutation(withModes(global: 'auto'), setGlobalPermissionMode(PermissionMode.auto)), isNull);
      expect(setGlobalPermissionMode(PermissionMode.auto)(withModes(global: 'plan'))['permissionMode'], 'auto');
    });

    test('updateOrg writes the org mode and inheriting removes the key, never writing null', () {
      final set = updateOrg(
        'rivet',
        const OrgConfig(name: 'rivet', roots: ['/dev/rivet'], permissionMode: PermissionMode.acceptEdits),
      )(_raw());
      expect(orgEntry(set, 0), {
        'name': 'rivet',
        'roots': ['/dev/rivet'],
        'color': 'red',
        'permissionMode': 'acceptEdits',
      });

      final inherit = updateOrg('rivet', const OrgConfig(name: 'rivet', roots: ['/dev/rivet']))(set);
      expect(orgEntry(inherit, 0).containsKey('permissionMode'), isFalse);
      expect(orgEntry(inherit, 0)['color'], 'red');
    });

    test('an invalid raw org mode survives other saves until the org gets a mode', () {
      final raw = withModes(rivet: 'plan');
      final other = updateOrg('abm', const OrgConfig(name: 'abm', roots: ['/dev/abm2']))(raw);
      expect(orgEntry(other, 0)['permissionMode'], 'plan');
      final same = updateOrg('rivet', const OrgConfig(name: 'rivet', roots: ['/dev/rivet', '/vol/rivet']))(raw);
      expect(orgEntry(same, 0)['permissionMode'], 'plan');

      final fixed = updateOrg(
        'rivet',
        const OrgConfig(name: 'rivet', roots: ['/dev/rivet'], permissionMode: PermissionMode.defaultMode),
      )(raw);
      expect(orgEntry(fixed, 0)['permissionMode'], 'default');
    });

    test('an equal org mode is not rewritten, so nothing changes', () {
      const same = OrgConfig(name: 'rivet', roots: ['/dev/rivet'], permissionMode: PermissionMode.auto);
      expect(applyConfigMutation(withModes(rivet: 'auto'), updateOrg('rivet', same)), isNull);
    });

    test('createOrg writes permissionMode only when given', () {
      final out = createOrg('p', ['/dev/p'], permissionMode: PermissionMode.defaultMode)(_raw());
      expect((out['orgs'] as List).last, {
        'name': 'p',
        'roots': ['/dev/p'],
        'permissionMode': 'default',
      });
      expect(((createOrg('q', ['/dev/q'])(_raw())['orgs'] as List).last as Map).containsKey('permissionMode'), isFalse);
    });

    test('a mode change is presentation only', () {
      final before = DashboardConfig.fromMap(_raw());
      final after = DashboardConfig.fromMap(withModes(global: 'default', rivet: 'auto'));
      expect(diffConfig(before, after), ConfigChange.reemit);
    });

    test('launchDefaults bundles the org GitHub account and its effective permission mode', () {
      final raw = withModes(rivet: 'auto');
      ((raw['orgs'] as List).first as Map)['github'] = {'account': 'acct-a'};
      final config = DashboardConfig.fromMap(raw);
      expect(launchDefaults('rivet', config), (githubAccount: 'acct-a', permissionMode: PermissionMode.auto));
      expect(launchDefaults('abm', config), (githubAccount: null, permissionMode: PermissionMode.acceptEdits));
      expect(launchDefaults(null, null), (githubAccount: null, permissionMode: PermissionMode.acceptEdits));
    });

    test('effectivePermissionMode: session choice > org > global', () {
      final config = DashboardConfig.fromMap(withModes(global: 'acceptEdits', rivet: 'auto'));
      expect(effectivePermissionMode(PermissionMode.defaultMode, 'rivet', config), PermissionMode.defaultMode);
      expect(effectivePermissionMode(null, 'rivet', config), PermissionMode.auto);
      expect(effectivePermissionMode(null, 'abm', config), PermissionMode.acceptEdits);
      expect(effectivePermissionMode(null, kNoOrg, config), PermissionMode.acceptEdits);
      expect(effectivePermissionMode(null, 'ghost', config), PermissionMode.acceptEdits);
      expect(effectivePermissionMode(null, null, config), PermissionMode.acceptEdits);
      expect(effectivePermissionMode(null, 'rivet', DashboardConfig.fromMap(_raw())), PermissionMode.acceptEdits);
      expect(effectivePermissionMode(null, 'rivet', null), PermissionMode.acceptEdits);
      expect(effectivePermissionMode(PermissionMode.auto, null, null), PermissionMode.auto);
    });

    test('launchOrg: org and mode for launching from a cwd', () {
      const projects = [
        Project(name: 'score', path: '/dev/rivet/score', org: 'rivet'),
        Project(name: 'site', path: '/elsewhere/site', org: 'abm'),
      ];
      final config = DashboardConfig.fromMap(withModes(global: 'acceptEdits', rivet: 'auto'));

      // Project at exact path: use its org and mode.
      var result = launchOrg('/dev/rivet/score', projects, config);
      expect(result.org, 'rivet');
      expect(result.mode, PermissionMode.auto);

      // CWD under a root: use that org's mode.
      result = launchOrg('/dev/rivet/score/src', projects, config);
      expect(result.org, 'rivet');
      expect(result.mode, PermissionMode.auto);

      // CWD not in any org: use global mode.
      result = launchOrg('/unrelated/path', projects, config);
      expect(result.org, kNoOrg);
      expect(result.mode, PermissionMode.acceptEdits);

      // No config: global mode defaults to acceptEdits.
      result = launchOrg('/dev/rivet/score', projects, null);
      expect(result.org, 'rivet');
      expect(result.mode, PermissionMode.acceptEdits);

      // Exact path match takes precedence over root containment.
      const singleProject = [
        Project(name: 'app', path: '/src/app', org: 'p1'),
        Project(name: 'p2', path: '/src/app/sub', org: 'p2'),
      ];
      result = launchOrg('/src/app', singleProject, DashboardConfig.fromMap(_raw()));
      expect(result.org, 'p1');
    });
  });

  group('alert sound', () {
    test('only false turns it off; absent or another type is on', () {
      expect(DashboardConfig.parse('{}').alertSound, isTrue);
      expect(DashboardConfig.parse('{"alertSound":"sim"}').alertSound, isTrue);
      expect(DashboardConfig.parse('{"alertSound":null}').alertSound, isTrue);
      expect(DashboardConfig.parse('{"alertSound":true}').alertSound, isTrue);
      expect(DashboardConfig.parse('{"alertSound":false}').alertSound, isFalse);
      expect(DashboardConfig.empty.alertSound, isTrue);
    });

    test('setAlertSound writes the key either way and keeps the rest', () {
      final raw = _raw()..['cwds'] = {'a': '/b'};
      raw['unknown'] = {'keep': true};
      for (final on in [false, true]) {
        final out = setAlertSound(on)(raw);
        expect(out['alertSound'], on);
        expect(out['orgs'], raw['orgs']);
        expect(out['cwds'], {'a': '/b'});
        expect(out['unknown'], {'keep': true});
        expect(out.keys.last, 'alertSound');
      }
      expect(raw.containsKey('alertSound'), isFalse, reason: 'the input map is not touched');
      expect(applyConfigMutation({...raw, 'alertSound': true}, setAlertSound(true)), isNull);
    });
  });

  group('skillBlockedReason', () {
    SessionSummary s({AgentProvider provider = AgentProvider.anthropic, String? org}) => SessionSummary(
      id: 's',
      project: org == null ? 'p' : '',
      command: 'oi',
      title: 'oi',
      status: SessionStatus.idle,
      createdAt: '',
      provider: provider,
      org: org,
    );

    test('Antigravity barra qualquer skill; texto livre passa', () {
      final agy = s(provider: AgentProvider.antigravity);
      expect(skillBlockedReason(agy, '/review 12'), contains('Antigravity'));
      expect(skillBlockedReason(agy, '  /kickoff ABC-1'), contains('/kickoff'));
      expect(skillBlockedReason(agy, 'o que é /tmp?'), isNull);
      expect(skillBlockedReason(agy, '/'), isNull);
    });

    test('sessão de org barra só o pipeline; sessão de projeto passa', () {
      final org = s(org: 'RVT');
      expect(skillBlockedReason(org, '/kickoff 8031'), contains('projeto'));
      expect(skillBlockedReason(org, '/ado-get 8031'), isNull);
      expect(skillBlockedReason(s(), '/kickoff 8031'), isNull);
    });
  });

  test('projectOfCwd: the nearest project containing the cwd, never a sibling with the same prefix', () {
    const projects = [
      Project(name: 'mono', path: '/dev/mono'),
      Project(name: 'pkg', path: '/dev/mono/packages/pkg/'),
      Project(name: 'mono-web', path: '/dev/mono-web'),
      Project(name: 'sem-path'),
    ];
    expect(projectOfCwd('/dev/mono', projects)?.name, 'mono');
    expect(projectOfCwd('/dev/mono/app', projects)?.name, 'mono');
    expect(projectOfCwd('/dev/mono/packages/pkg/lib', projects)?.name, 'pkg');
    expect(projectOfCwd('/dev/mono-web/src', projects)?.name, 'mono-web');
    expect(projectOfCwd('/dev/other', projects), isNull);
  });

  test('plan is a per-session mode: the config never holds it, globally or per org', () {
    final config = DashboardConfig.fromMap({
      ..._raw(),
      'permissionMode': 'plan',
      'orgs': [
        {
          'name': 'rivet',
          'roots': ['/dev/rivet'],
          'permissionMode': 'plan',
        },
      ],
    });
    expect(config.permissionMode, kDefaultPermissionMode);
    expect(config.orgs.single.permissionMode, isNull);
    expect(PermissionMode.parse('plan'), PermissionMode.plan);
    expect(kConfigPermissionModes, isNot(contains(PermissionMode.plan)));
  });

  test('sessionLocation: org sessions open in the org activities, the rest in their project', () {
    SessionSummary s({String? org}) => SessionSummary(
      id: 'a b',
      project: org == null ? 'demo' : '',
      command: 'x',
      title: 'x',
      status: SessionStatus.idle,
      createdAt: '',
      org: org,
    );
    expect(sessionLocation(s()), '/p/demo/sessions/a%20b');
    expect(sessionLocation(s(org: 'RVT')), orgSessionsLocation('RVT', session: 'a b'));
  });

  test('reviewLocation points at the review of a PR', () {
    expect(reviewLocation('demo-app', 157), '/p/demo-app/reviews?pr=157');
    expect(reviewLocation('a b', 1), '/p/a%20b/reviews?pr=1');
  });

  test('artifactsLocation opens a document of the project', () {
    expect(artifactsLocation('demo-app', 'plan.md'), '/p/demo-app/artifacts?doc=plan.md');
    expect(artifactsLocation('demo-app', 'details/a b.md'), '/p/demo-app/artifacts?doc=details%2Fa+b.md');
    expect(artifactsLocation('a b', 'spec.md'), '/p/a%20b/artifacts?doc=spec.md');
  });

  group('orgSummaryLine', () {
    test('anthropic inheriting the global mode with a GitHub account', () {
      const org = OrgConfig(
        name: 'rivet',
        github: OrgGithub(account: 'gh-demo'),
      );
      const config = DashboardConfig(orgs: [org]);
      expect(orgSummaryLine(org, config), 'Claude · aceitar edições · GitHub gh-demo');
    });

    test('antigravity without an account, with its own mode', () {
      const org = OrgConfig(
        name: 'abm',
        permissionMode: PermissionMode.bypassPermissions,
        agent: OrgAgent(provider: AgentProvider.antigravity),
      );
      const config = DashboardConfig(orgs: [org]);
      expect(orgSummaryLine(org, config), 'Antigravity nas conversas livres · bypass · GitHub da conta ativa');
    });
  });

  group('orgRootsLabel', () {
    test('swaps home for ~ and counts the other roots', () {
      expect(orgRootsLabel(['/Users/x/dev', '/Users/x/work'], '/Users/x'), '~/dev +1');
    });

    test('null home keeps the path', () {
      expect(orgRootsLabel(['/Users/x/dev', '/Users/x/work'], null), '/Users/x/dev +1');
    });

    test('empty home counts as no home', () {
      expect(orgRootsLabel(['/Users/x/dev'], ''), '/Users/x/dev');
    });

    test('no roots', () {
      expect(orgRootsLabel([], '/Users/x'), 'sem pasta');
    });

    test('segment boundary: a sibling of home is not swapped', () {
      expect(orgRootsLabel(['/Users/xy/dev'], '/Users/x'), '/Users/xy/dev');
    });

    test('home itself is ~', () {
      expect(orgRootsLabel(['/Users/x'], '/Users/x'), '~');
    });
  });
}
