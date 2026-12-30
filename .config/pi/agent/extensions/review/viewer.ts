import { execFile, type SpawnSyncReturns, spawnSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import type { ExtensionCommandContext } from '@earendil-works/pi-coding-agent';

const run = promisify(execFile);

export const MODES = ['inline', 'split', 'float', 'tab'] as const;
type ReviewMode = (typeof MODES)[number];

async function runInline(ctx: ExtensionCommandContext, root: string, [program, ...args]: string[]) {
  const result = await ctx.ui.custom<SpawnSyncReturns<Buffer>>((tui, _theme, _keys, done) => {
    tui.stop();
    try {
      done(spawnSync(program, args, { cwd: root, stdio: 'inherit' }));
    } finally {
      tui.start();
      tui.requestRender(true);
    }
    return { render: () => [], invalidate: () => {} };
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`Review exited with ${result.signal ?? result.status}.`);
}

async function runInRex(
  mode: Exclude<ReviewMode, 'inline'>,
  root: string,
  command: string[],
  signal: AbortSignal
) {
  const { stdout: location } = await run('rex', ['whoami', '--json']);
  const { session_id, window_id, block_id } = JSON.parse(location);
  if (!block_id || block_id !== process.env.REX_BLOCK || !session_id || !window_id)
    throw new Error('No originating Rex pane found. Run inline or open Pi in Rex.');
  signal.throwIfAborted();

  const label = 'Plannotator Review';
  const { method, ...placement } = {
    split: {
      method: 'session.new_split',
      anchor_id: block_id,
      direction: 'horizontal',
      side: 'after',
    },
    float: { method: 'session.new_layer', window_id, bounds: [0.1, 0.1, 0.8, 0.8] },
    tab: { method: 'session.new_window', window_label: label },
  }[mode];
  const layout = {
    block: {
      flavor: 'com.superlogical.terminal.shell',
      label,
      options: { cwd: root, command, exit: { on_completion: false } },
    },
  };
  const { stdout } = await run('rex', [
    'api',
    'call',
    '-s',
    session_id,
    method,
    JSON.stringify({ ...placement, focus: true, layout }),
  ]);
  const id: string = JSON.parse(stdout).block_ids[0];

  // Keep the pane until wait can read its exit status, even on a fast failure
  try {
    await run('rex', ['wait', '-s', session_id, id], { signal });
  } finally {
    await run('rex', ['block', 'close', '-s', session_id, id]).catch(() => {});
  }
}

export async function openReview(
  ctx: ExtensionCommandContext,
  mode: ReviewMode,
  root: string,
  scopeArgs: string[],
  signal: AbortSignal
) {
  const dir = await mkdtemp(join(tmpdir(), 'pi-review-'));
  const feedback = join(dir, 'feedback.md');
  const stderr = join(dir, 'stderr');
  try {
    await writeFile(feedback, '', { mode: 0o600 });
    signal.throwIfAborted();
    const command = [
      '/bin/sh',
      '-c',
      'stderr=$1; shift; exec "$@" 2>"$stderr"',
      'sh',
      stderr,
      '/usr/bin/env',
      `PI_REVIEW_FEEDBACK=${feedback}`,
      'PLANNOTATOR_TUI_DELIVER_CMD=tee -a "$PI_REVIEW_FEEDBACK" >/dev/null',
      process.env.PLANNOTATOR_TUI_BIN?.trim() || 'plannotator-tui',
      'review',
      ...scopeArgs,
    ];
    if (mode === 'inline') await runInline(ctx, root, command);
    else await runInRex(mode, root, command, signal);

    const review = (await readFile(feedback, 'utf8')).trim();
    if (signal.aborted) return;
    if (!review) return ctx.ui.notify('Review closed with no comments.', 'info');

    const draft = ctx.ui.getEditorText();
    ctx.ui.setEditorText(draft ? `${draft}\n\n${review}` : review);
    ctx.ui.notify('Review comments added to the editor.', 'info');
  } catch (error) {
    if (signal.aborted) return;
    const detail = (await readFile(stderr, 'utf8').catch(() => '')).trim();
    if (detail) throw new Error(detail, { cause: error });
    throw error;
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}
