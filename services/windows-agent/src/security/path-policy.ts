import { realpathSync, statSync } from 'node:fs';
import { isAbsolute, relative, resolve, sep } from 'node:path';

const ENV_ALLOWLIST = [
  'PATH',
  'SYSTEMROOT',
  'WINDIR',
  'TEMP',
  'TMP',
  'USERPROFILE',
  'HOMEDRIVE',
  'HOMEPATH',
  'APPDATA',
  'LOCALAPPDATA',
  'COMSPEC', 'PATHEXT', 'PROGRAMFILES', 'PROGRAMDATA', 'USERNAME', 'COMPUTERNAME'
] as const;

export class PathPolicy {
  readonly root: string;

  constructor(configuredRoot: string) {
    if (!configuredRoot || !isAbsolute(configuredRoot)) {
      throw new Error('AGENT_ROOT_MUST_BE_ABSOLUTE');
    }
    this.root = realpathSync(resolve(configuredRoot));
    if (!statSync(this.root).isDirectory()) {
      throw new Error('AGENT_ROOT_NOT_DIRECTORY');
    }
  }

  resolveWorkingDirectory(relativePath?: string): string {
    if (!relativePath || relativePath.trim() === '') return this.root;
    if (isAbsolute(relativePath)) throw new Error('ABSOLUTE_CWD_NOT_ALLOWED');
    if (relativePath.includes('\0')) throw new Error('INVALID_CWD');

    const candidate = resolve(this.root, relativePath);
    const lexicalRelative = relative(this.root, candidate);
    if (lexicalRelative === '..' || lexicalRelative.startsWith(`..${sep}`) || isAbsolute(lexicalRelative)) {
      throw new Error('CWD_OUTSIDE_AGENT_ROOT');
    }

    let actual: string;
    try {
      actual = realpathSync(candidate);
    } catch {
      throw new Error('CWD_NOT_FOUND');
    }

    const actualRelative = relative(this.root, actual);
    if (actualRelative === '..' || actualRelative.startsWith(`..${sep}`) || isAbsolute(actualRelative)) {
      throw new Error('CWD_OUTSIDE_AGENT_ROOT');
    }

    if (!statSync(actual).isDirectory()) throw new Error('CWD_NOT_DIRECTORY');
    return actual;
  }

  buildEnvironment(): Record<string, string> {
    const environment: Record<string, string> = {};
    for (const key of ENV_ALLOWLIST) {
      const value = process.env[key];
      if (value !== undefined && !value.includes('\0')) environment[key] = value;
    }
    environment.SYSTEMROOT ??= process.env.SystemRoot ?? 'C:\\Windows';
    environment.WINDIR ??= environment.SYSTEMROOT;
    environment.TEMP ??= 'C:\\Windows\\Temp';
    environment.TMP ??= environment.TEMP;
    environment.COMSPEC ??= `${environment.SYSTEMROOT}\\System32\\cmd.exe`;
    for (const [key,pattern] of Object.entries({
      LANG:/^[a-z]{2,3}_[A-Z]{2}\.UTF-8$/, TERM:/^(xterm|xterm-256color|vt100)$/, COLORTERM:/^(truecolor|24bit)$/
    })) {
      const override = process.env['POCKETPILOT_' + key];
      if (override && !pattern.test(override)) throw new Error('INVALID_TERMINAL_ENV');
      if (override) environment[key]=override;
    }
    return environment;
  }
}
