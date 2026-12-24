import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const POSTINSTALL = path.join(__dirname, '..', 'postinstall.mjs');
const DEP = { 'react-native-enriched-markdown': '^1.0.0' };

let root: string;

function write(file: string, content: unknown) {
  const target = path.join(root, file);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(
    target,
    typeof content === 'string' ? content : JSON.stringify(content)
  );
}

/** Runs the real postinstall in lookup-only mode, as a package manager would. */
function resolve(initCwd: string | undefined): {
  workspaceDirs: string[];
  config: Record<string, boolean>;
} {
  const env = { ...process.env };
  delete env.INIT_CWD;
  if (initCwd) env.INIT_CWD = initCwd;
  const result = spawnSync(
    process.execPath,
    [POSTINSTALL, '--resolve-config'],
    { env, encoding: 'utf8' }
  );
  expect(result.status).toBe(0);
  return JSON.parse(result.stdout);
}

beforeEach(() => {
  root = fs.mkdtempSync(path.join(os.tmpdir(), 'enriched-consumer-'));
});

afterEach(() => {
  fs.rmSync(root, { recursive: true, force: true });
});

describe('postinstall consumer config', () => {
  it('downloads everything without INIT_CWD', () => {
    expect(resolve(undefined).config).toEqual({});
  });

  it('reads the block of the directory the install ran from', () => {
    write('package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('lets a root block win over workspace members', () => {
    write('package.json', {
      'workspaces': ['apps/*'],
      'enriched-markdown': { enableCodeHighlight: false },
    });
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    expect(resolve(root).config).toEqual({ enableCodeHighlight: false });
  });

  it('falls back to a pnpm workspace member that opts out', () => {
    write('package.json', { name: 'monorepo', private: true });
    write(
      'pnpm-workspace.yaml',
      'packages:\n  - apps/*\n  - "packages/*"\n\ncatalog:\n  react: 19.0.0\n'
    );
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    write('packages/ui/package.json', { name: 'ui' });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('keeps a download that any consuming app still needs', () => {
    write('package.json', { workspaces: { packages: ['apps/*'] } });
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false, enableCodeHighlight: false },
    });
    write('apps/tablet/package.json', {
      'devDependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('ignores members that do not depend on the package', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', {
      'enriched-markdown': { enableMath: false },
    });
    write('apps/mobile/package.json', { dependencies: DEP });
    expect(resolve(root).config).toEqual({});
  });

  it('downloads everything when no member depends on the package', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', { name: 'web' });
    expect(resolve(root).config).toEqual({});
  });

  it('survives a malformed package.json', () => {
    write('package.json', '{ not json');
    expect(resolve(root).config).toEqual({});
  });

  it('subtracts negated workspace patterns', () => {
    write('package.json', {
      workspaces: ['apps/*', 'libs/**', '!apps/legacy', 'tools'],
    });
    for (const dir of [
      'apps/mobile',
      'apps/legacy',
      'libs/core',
      'libs/core/native',
      'tools',
      'node_modules/dep',
      'libs/.hidden',
    ]) {
      fs.mkdirSync(path.join(root, dir), { recursive: true });
    }
    const dirs = resolve(root).workspaceDirs.map((d) => path.relative(root, d));
    expect(dirs.sort()).toEqual([
      'apps/mobile',
      'libs',
      'libs/core',
      'libs/core/native',
      'tools',
    ]);
  });

  it('does not let an excluded package veto the opt-out', () => {
    write('package.json', { workspaces: ['apps/*', '!apps/legacy'] });
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    write('apps/legacy/package.json', { dependencies: DEP });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('reads pnpm patterns with comments, quotes and flow style', () => {
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    write('package.json', { name: 'monorepo' });

    write(
      'pnpm-workspace.yaml',
      '# members\npackages:\n  # apps\n  - apps/*  # the mobile apps\n\n  - "!apps/legacy"\n'
    );
    expect(resolve(root).config).toEqual({ enableMath: false });

    write(
      'pnpm-workspace.yaml',
      'packages: [\'apps/*\', "!apps/legacy"] # flow\n'
    );
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('counts peer dependencies as consumers', () => {
    write('package.json', { workspaces: ['packages/*'] });
    write('packages/ui/package.json', {
      'peerDependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('merges every flag the consumers agree on and skips non-boolean keys', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': {
        enableMath: false,
        enableVideo: false,
        codeHighlightLanguages: ['swift'],
      },
    });
    write('apps/tablet/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false, enableVideo: false },
    });
    expect(resolve(root).config).toEqual({
      enableMath: false,
      enableVideo: false,
    });
  });
  it('reads a member opt-out from a pnpm block list without indentation', () => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', 'packages:\n- apps/*\n');
    write('apps/mobile/package.json', {
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false },
    });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });

  it('ignores member opt-outs when it cannot list every member', () => {
    write('package.json', {
      name: 'root',
      private: true,
      workspaces: ['apps/web', 'apps/{mobile,shared}'],
    });
    write('apps/web/package.json', {
      'name': 'web',
      'dependencies': DEP,
      'enriched-markdown': { enableMath: false, enableCodeHighlight: false },
    });
    write('apps/mobile/package.json', {
      name: 'mobile',
      dependencies: { 'react-native': '0.88.0', ...DEP },
    });
    write('apps/shared/package.json', { name: 'shared' });
    expect(resolve(root).config).toEqual({});

    // A root block still wins.
    write('package.json', {
      'name': 'root',
      'private': true,
      'workspaces': ['apps/web', 'apps/{mobile,shared}'],
      'enriched-markdown': { enableMath: false },
    });
    expect(resolve(root).config).toEqual({ enableMath: false });
  });
});

describe('postinstall web-only detection', () => {
  /** Runs a copy installed at root/node_modules/<pkg>, as an app install would. */
  function webOnly(
    initCwd: string | undefined,
    extraEnv: Record<string, string> = {},
    extraArgs: string[] = []
  ): boolean {
    const pkgDir = path.join(
      root,
      'node_modules',
      'react-native-enriched-markdown'
    );
    fs.mkdirSync(pkgDir, { recursive: true });
    fs.copyFileSync(POSTINSTALL, path.join(pkgDir, 'postinstall.mjs'));
    // The real manifest names react-native as a peer; that must not count.
    fs.writeFileSync(
      path.join(pkgDir, 'package.json'),
      JSON.stringify({
        name: 'react-native-enriched-markdown',
        peerDependencies: { 'react-native': '*' },
      })
    );
    const env: Record<string, string | undefined> = {
      ...process.env,
      ...extraEnv,
    };
    delete env.INIT_CWD;
    if (!extraEnv.ENRICHED_MARKDOWN_FORCE_NATIVE_ASSETS) {
      delete env.ENRICHED_MARKDOWN_FORCE_NATIVE_ASSETS;
    }
    if (initCwd) env.INIT_CWD = initCwd;
    const result = spawnSync(
      process.execPath,
      [path.join(pkgDir, 'postinstall.mjs'), '--resolve-config', ...extraArgs],
      { env, cwd: pkgDir, encoding: 'utf8' }
    );
    expect(result.status).toBe(0);
    return JSON.parse(result.stdout).webOnly;
  }

  it('treats an app without react-native as web-only', () => {
    write('package.json', { dependencies: DEP });
    expect(webOnly(root)).toBe(true);
  });

  it('downloads when react-native is installed next to the package', () => {
    write('package.json', { dependencies: DEP });
    write('node_modules/react-native/package.json', { name: 'react-native' });
    expect(webOnly(root)).toBe(false);
  });

  it('downloads when the app declares react-native, installed or not', () => {
    write('package.json', {
      dependencies: { ...DEP, 'react-native': '0.83.0' },
    });
    expect(webOnly(root)).toBe(false);
  });

  it('finds react-native in a consuming workspace that does not hoist it', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', { dependencies: DEP });
    write('apps/mobile/node_modules/react-native/package.json', {
      name: 'react-native',
    });
    expect(webOnly(root)).toBe(false);
  });

  it('counts react-native in any workspace member', () => {
    write('package.json', { workspaces: ['apps/*', 'packages/*'] });
    // The package is used by a shared UI package; the app using that declares RN.
    write('packages/ui/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { 'ui': '*', 'react-native': '0.83.0' },
    });
    expect(webOnly(root)).toBe(false);
  });

  it('sees sibling apps when the install runs inside a member', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { ...DEP, 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('finds the workspace root of a pnpm member', () => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', 'packages:\n  - apps/*\n');
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('still treats a web-only monorepo as web-only', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/docs/package.json', { dependencies: { react: '19.0.0' } });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(true);
  });

  it('downloads when the install directory is unknown', () => {
    write('package.json', { dependencies: DEP });
    expect(webOnly(undefined)).toBe(false);
  });

  it('downloads when the install directory has no package.json', () => {
    expect(webOnly(path.join(root, 'missing'))).toBe(false);
  });

  it('reads a pnpm flow sequence spread over several lines', () => {
    write('package.json', { name: 'monorepo', private: true });
    write(
      'pnpm-workspace.yaml',
      'packages: [\n  "apps/*", # apps\n  "packages/*",\n]\n'
    );
    write('apps/web/package.json', { dependencies: DEP });
    write('packages/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('uses the outermost workspace root above a nested one', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', {
      dependencies: DEP,
      workspaces: ['plugins/*'],
    });
    write('apps/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('downloads when the workspace members cannot be listed', () => {
    write('package.json', { workspaces: { nohoist: ['**'] } });
    write('apps/web/package.json', { dependencies: DEP });
    expect(webOnly(root)).toBe(false);
  });

  it('ignores plain folders matched by a broad pattern', () => {
    write('package.json', { workspaces: ['packages/**'] });
    write('packages/web/package.json', { dependencies: DEP });
    write('packages/web/src/index.ts', 'export {};');
    expect(webOnly(path.join(root, 'packages/web'))).toBe(true);
  });

  it('downloads when a pattern uses glob syntax it cannot expand', () => {
    write('package.json', { workspaces: ['apps/web', 'apps/{mobile,shared}'] });
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('downloads when a ** walk stops at its depth limit', () => {
    write('package.json', { workspaces: ['packages/**'] });
    write('packages/web/package.json', { dependencies: DEP });
    write('packages/a/b/c/d/e/f/g/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'packages/web'))).toBe(false);
  });

  it('treats a settings-only pnpm-workspace.yaml as no workspace', () => {
    write('package.json', { dependencies: DEP });
    write(
      'pnpm-workspace.yaml',
      'onlyBuiltDependencies:\n  - react-native-enriched-markdown\n'
    );
    expect(webOnly(root)).toBe(true);
  });

  it('skips a comment line inside a multi-line pnpm flow sequence', () => {
    write('package.json', { name: 'monorepo', private: true });
    write(
      'pnpm-workspace.yaml',
      'packages: [\n# mobile\n"apps/mobile",\n"apps/web"\n]\n'
    );
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('can be forced with --force', () => {
    write('package.json', { dependencies: DEP });
    expect(webOnly(root, {}, ['--force'])).toBe(false);
  });

  it('downloads when a member has an unreadable package.json', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', '{ "dependencies": { "react-native": ');
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('follows symlinked workspace members', () => {
    write('package.json', { workspaces: ['apps/*'] });
    write('apps/web/package.json', { dependencies: DEP });
    write('elsewhere/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    fs.symlinkSync(
      path.join(root, 'elsewhere/mobile'),
      path.join(root, 'apps/mobile'),
      'dir'
    );
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('reads a pnpm block list without indentation', () => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', 'packages:\n- apps/*\n');
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/docs/package.json', { dependencies: { react: '19.0.0' } });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(true);
  });

  it('expands @scope directories instead of giving up', () => {
    write('package.json', { workspaces: ['packages/@acme/*'] });
    write('packages/@acme/web/package.json', { dependencies: DEP });
    expect(webOnly(path.join(root, 'packages/@acme/web'))).toBe(true);
  });

  it('recognizes a quoted packages key in pnpm-workspace.yaml', () => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', '"packages": ["apps/*"]\n');
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(root)).toBe(false);
  });

  it('keeps a comma inside a quoted pnpm flow item', () => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', 'packages: ["apps/web", "apps/mobile,ios"]\n');
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile,ios/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('downloads when a pnpm flow list cannot be read', () => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', 'packages: ["apps/web"\n');
    write('apps/web/package.json', { dependencies: DEP });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it.each([
    ['an anchor', 'packages:\n  - apps/web\n  - &mobile apps/mobile\n'],
    ['an alias', 'packages:\n  - apps/web\n  - *mobile\n'],
    ['a block scalar', 'packages:\n  - apps/web\n  - >-\n    apps/mobile\n'],
    [
      'a value on the next line',
      'packages:\n  - apps/web\n  -\n    apps/mobile\n',
    ],
    ['a flow-mapping document', '{packages: [apps/web, apps/mobile]}\n'],
  ])('downloads when pnpm-workspace.yaml uses %s', (_, yaml) => {
    write('package.json', { name: 'monorepo', private: true });
    write('pnpm-workspace.yaml', yaml);
    write('apps/web/package.json', { dependencies: DEP });
    write('apps/mobile/package.json', {
      dependencies: { 'react-native': '0.83.0' },
    });
    expect(webOnly(path.join(root, 'apps/web'))).toBe(false);
  });

  it('can be forced to download', () => {
    write('package.json', { dependencies: DEP });
    expect(webOnly(root, { ENRICHED_MARKDOWN_FORCE_NATIVE_ASSETS: '1' })).toBe(
      false
    );
  });
});
