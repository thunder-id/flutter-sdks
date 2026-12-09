#!/usr/bin/env node
// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

// Releases the SDK through a release pull request set by pull request labels. Used by the workflows in
// .github/workflows (release.yml, release-pr-check.yml, create-maintenance-branch.yml, sync-next.yml). The
// version files, tag form and paths that are not part of the SDK are set in .github/release.json.
//
// Each merged pull request's label sets the bump: `breaking change` is a major, `Type/New Feature` a minor,
// `Type/Bug` and `Type/Improvement` a patch, and `skip-changelog` alone releases nothing. A pull request with none
// of these counts as a patch, so an unlabelled change is never left out. Only commits that change the SDK count:
// a pull request that touches only the paths in `ignore` (CI, agent files, the playground) releases nothing.
// The bot's own release pull requests (`release/<branch>`) and the `sync/main-to-next` pull requests that bring
// main into next are ignored: a commit counts under the pull request it was made in.
//
// Branches:
//   main        Any bump, stable versions. When next is merged in for a major, main releases the stable version
//               (2.0.0-next.4 to 2.0.0), marked as a major.
//   next        Main plus the work for the next major, kept in step with main by sync-next.yml. Any bump, and every
//               version is a `next` prerelease (2.0.0-next.0, then -next.1). A fix from main that reaches next
//               through the sync is released on next too.
//   <major>.x   Patches and minors on that major (1.x).
//   <maj>.<min>.x
//               Patches on that minor (1.20.x).
// A bump the branch does not take fails the plan and names the pull requests, rather than being capped silently.
// Two branches can reach the same version (1.x and 1.20.x both after 1.20.0): a version another branch has already
// tagged is skipped, so each tag names one release.
//
// Modes:
//   plan                  The next release from the current branch, or null.
//   pr [--dry-run]        Opens or updates the `release/<branch>` pull request from the bot's fork: sets the
//                         version, adds the CHANGELOG entry, commits as the bot (signed off) and force-pushes. With nothing to release it
//                         closes the open one. --dry-run commits locally and prints the pull request; it checks
//                         out `release/<branch>`, so use a clean clone. Planned from the branch tip, so an
//                         old run that is re-run cannot close a newer release pull request.
//   pending               The version in the version files if it has no tag yet, or (with GITHUB_REPOSITORY set)
//                         a tag but no GitHub release, so re-running a release that failed after tagging finishes
//                         it, with the commit to tag: the one that set the version, not the branch tip. It exists
//                         only once a release pull request is merged (release-pr-check.yml stops any other pull
//                         request changing the version). A prerelease branch publishes only its own prereleases. A
//                         version another branch has already tagged is not published: the release pull request
//                         moves this branch on to the next free version.
//   latest <version>      Whether the version becomes the repository's latest release, from the tags as they are now.
//   notes <version>       The CHANGELOG entry of a version, for its GitHub release.
//   check <base-sha>      Fails if the version or CHANGELOG.md changed since <base-sha> outside a release pull
//                         request (HEAD_REF, BASE_REF, SAME_REPO, HEAD_OWNER set by release-pr-check.yml).
//   majors <base-sha>     Whether the version moved to a new major since <base-sha>, for the two-approval check.
//   branch <line>         The maintenance branch for a line (`1` or `1.20`) and the commit it is cut from.
//   merge <O> <A> <B> <P> A git merge driver for the version files, used by sync-next.yml: merges the file and keeps
//                         the higher version.
//   tidy                  Puts one blank line before each CHANGELOG entry, after sync-next.yml unions two.
//
// Needs the tags in the clone and, for `plan` and `pr`, `gh` authenticated. Versions are semver inside this
// script; with `"versionFormat": "pep440"` a prerelease is written as `2.0.0a0` in the files and tags.

import {execFileSync} from 'node:child_process';
import {appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const config = JSON.parse(readFileSync(join(root, '.github', 'release.json'), 'utf8'));
// sync-next.yml runs main's copy of this script from outside the clone; RELEASE_ROOT points it at the clone.
const CHANGELOG = join(process.env.RELEASE_ROOT ?? root, 'CHANGELOG.md');

const BUMPS = ['none', 'patch', 'minor', 'major'];
const BUMP_BY_LABEL = {
  'Type/Bug': 'patch',
  'Type/Improvement': 'patch',
  'Type/New Feature': 'minor',
  'breaking change': 'major',
};
const NO_RELEASE_LABEL = 'skip-changelog';
const NEXT_BRANCH = 'next';
const SYNC_BRANCH = 'sync/main-to-next';
// The automation bot. Its branches live in its fork, because the organization's rules stop anyone updating or
// deleting a branch in this repository once it is pushed.
const BOT_LOGIN = 'thunder-automation-bot';
const BOT_NAME = process.env.RELEASE_GIT_USER_NAME ?? BOT_LOGIN;
const BOT_EMAIL = process.env.RELEASE_GIT_USER_EMAIL ?? `272109929+${BOT_LOGIN}@users.noreply.github.com`;

class ReleaseError extends Error {}

const run = (cmd, args, options = {}) =>
  execFileSync(cmd, args, {cwd: root, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, ...options}).trim();
const git = (...args) => run('git', args);
const gh = (...args) => run('gh', args);

// ---------------------------------------------------------------------------------------------------------------
// Versions

const maxBump = (...bumps) => bumps.reduce((a, b) => (BUMPS.indexOf(b) > BUMPS.indexOf(a) ? b : a), 'none');

export function parseVersion(version) {
  const match = /^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z-]+)\.(\d+))?$/.exec(version ?? '');
  if (!match) throw new ReleaseError(`"${version}" is not a version this tooling can release from.`);
  const [, major, minor, patch, preid, n] = match;
  return {
    core: [Number(major), Number(minor), Number(patch)],
    pre: preid === undefined ? null : {id: preid, n: Number(n)},
  };
}

const isVersion = (version) => {
  try {
    parseVersion(version);
    return true;
  } catch {
    return false;
  }
};

// The version as the files and tags write it. PEP 440 has no `-next.N`; a `next` prerelease is an alpha there.
export function toFileVersion(version) {
  if (config.versionFormat !== 'pep440') return version;
  const {core, pre} = parseVersion(version);
  if (!pre) return core.join('.');
  if (pre.id !== NEXT_BRANCH) throw new ReleaseError(`${version} has no PEP 440 form.`);
  return `${core.join('.')}a${pre.n}`;
}

export function fromFileVersion(text) {
  if (config.versionFormat !== 'pep440') return isVersion(text) ? text : null;
  const match = /^(\d+\.\d+\.\d+)(?:a(\d+))?$/.exec(text ?? '');
  if (!match) return null;
  return match[2] === undefined ? match[1] : `${match[1]}-${NEXT_BRANCH}.${match[2]}`;
}

export function compareVersions(a, b) {
  const x = parseVersion(a);
  const y = parseVersion(b);
  for (let i = 0; i < 3; i += 1) if (x.core[i] !== y.core[i]) return x.core[i] - y.core[i];
  if (!x.pre !== !y.pre) return x.pre ? -1 : 1;
  if (!x.pre) return 0;
  return x.pre.id === y.pre.id ? x.pre.n - y.pre.n : x.pre.id < y.pre.id ? -1 : 1;
}

export function bumpForLabels(labels) {
  const fromLabels = maxBump(...labels.map((label) => BUMP_BY_LABEL[label] ?? 'none'));
  if (fromLabels !== 'none') return fromLabels;
  return labels.includes(NO_RELEASE_LABEL) ? 'none' : 'patch';
}

export function branchPolicy(branch) {
  const minorLine = /^(\d+)\.(\d+)\.x$/.exec(branch);
  if (minorLine) return {highest: 'patch', line: [Number(minorLine[1]), Number(minorLine[2])]};
  const majorLine = /^(\d+)\.x$/.exec(branch);
  if (majorLine) return {highest: 'minor', line: [], maxMajor: Number(majorLine[1])};
  if (branch === NEXT_BRANCH) return {highest: 'major', line: [], preid: NEXT_BRANCH};
  return {highest: 'major', line: []};
}

const coreString = (core) => core.join('.');

function bumpCore([major, minor, patch], bump) {
  if (bump === 'major') return [major + 1, 0, 0];
  if (bump === 'minor') return [major, minor + 1, 0];
  return [major, minor, patch + 1];
}

function coreAfterPrerelease([major, minor, patch], bump) {
  if (bump === 'major') return minor === 0 && patch === 0 ? [major, minor, patch] : [major + 1, 0, 0];
  if (bump === 'minor') return patch === 0 ? [major, minor, patch] : [major, minor + 1, 0];
  return [major, minor, patch];
}

export function nextVersion(current, bump, preid) {
  const {core, pre} = parseVersion(current);
  const target = pre ? coreAfterPrerelease(core, bump) : bumpCore(core, bump);
  if (!preid) return coreString(target);
  const continues = pre && pre.id === preid && coreString(target) === coreString(core);
  return `${coreString(target)}-${preid}.${continues ? pre.n + 1 : 0}`;
}

// A new major: the major goes up, or a prerelease of a new major (2.0.0-next.4) becomes 2.0.0.
export function isNewMajor(before, after) {
  const x = parseVersion(before);
  const y = parseVersion(after);
  return y.core[0] > x.core[0] || (x.pre !== null && y.pre === null && y.core[0] > 0 && y.core[1] === 0 && y.core[2] === 0);
}

// ---------------------------------------------------------------------------------------------------------------
// Version files

const patternOf = (file) => new RegExp(file.pattern, 'gm');

function versionsIn(text, file) {
  return [...text.matchAll(patternOf(file))].map((match) => match[2]);
}

// The version in the version files, at a commit or in the working tree. Every occurrence has to agree.
export function readVersion(rev = null) {
  const found = [];
  for (const file of config.versionFiles) {
    let text;
    try {
      text = rev ? git('show', `${rev}:${file.path}`) : readFileSync(join(root, file.path), 'utf8');
    } catch {
      throw new ReleaseError(`${file.path} is missing${rev ? ` at ${rev}` : ''}.`);
    }
    const versions = versionsIn(text, file);
    if (versions.length === 0) throw new ReleaseError(`No version found in ${file.path}.`);
    found.push(...versions.map((version) => ({path: file.path, version})));
  }
  const distinct = [...new Set(found.map(({version}) => version))];
  if (distinct.length > 1) {
    throw new ReleaseError(
      `The version files disagree: ${found.map(({path, version}) => `${path} has ${version}`).join(', ')}.`,
    );
  }
  const version = fromFileVersion(distinct[0]);
  if (!version) throw new ReleaseError(`"${distinct[0]}" is not a version this tooling can release from.`);
  return version;
}

function writeVersion(version) {
  const text = toFileVersion(version);
  for (const file of config.versionFiles) {
    const path = join(root, file.path);
    const before = readFileSync(path, 'utf8');
    const after = before.replace(patternOf(file), (_, head, _old, tail) => `${head}${text}${tail}`);
    if (after === before) throw new ReleaseError(`Could not set the version in ${file.path}.`);
    writeFileSync(path, after);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Tags

const prefix = config.tagPrefix ?? '';
export const tagOf = (version) => `${prefix}${toFileVersion(version)}`;

export function tagsOf({merged = false} = {}) {
  const args = ['tag', '--list', ...(prefix ? [`${prefix}*`] : []), ...(merged ? ['--merged', 'HEAD'] : [])];
  return git(...args)
    .split('\n')
    .filter((tag) => tag.startsWith(prefix))
    .map((tag) => ({tag, version: fromFileVersion(tag.slice(prefix.length))}))
    .filter(({version}) => version)
    .sort((a, b) => compareVersions(b.version, a.version));
}

const tagExists = (tag) => {
  try {
    git('rev-parse', '-q', '--verify', `refs/tags/${tag}`);
    return true;
  } catch {
    return false;
  }
};

// Whether a tag's commit is in the current branch's history. A tag that is not was made by another branch.
function tagInHistory(tag) {
  try {
    git('merge-base', '--is-ancestor', `${tag}^{commit}`, 'HEAD');
    return true;
  } catch {
    return false;
  }
}

// The commits on the current branch's own line. A branch that merges another in (next merging main) reaches the
// other branch's commits only through a second parent.
let ownLine = null;
function onOwnLine(tag) {
  ownLine ??= new Set(git('rev-list', '--first-parent', 'HEAD').split('\n'));
  return ownLine.has(git('rev-list', '-n', '1', tag));
}

// The tag the next release is worked out from. On a prerelease branch it is the last release on that branch's own
// line, not a stable version the branch took from main: `next` has not had the changes up to that version yet. When
// a prerelease becomes stable, it is the previous stable release. Otherwise it is the tag of the current version, or
// the newest tag in the branch's history.
export function baselineTag(version, preid = null) {
  const merged = tagsOf({merged: true});
  if (preid) {
    const own = merged.find((entry) => parseVersion(entry.version).pre?.id === preid && onOwnLine(entry.tag));
    if (own) return own.tag;
    // Before its first prerelease: the release the branch holds. A stable release the sync brought from main is
    // already out, so it does not count again; changes made only on the branch are not in that tag and still count.
    const held = tagOf(version);
    if (tagExists(held) && tagInHistory(held)) return held;
    // Otherwise the release the branch started from, so a fix the sync brings from main counts.
    const start = merged.find((entry) => onOwnLine(entry.tag));
    if (start) return start.tag;
  }
  // Leaving a prerelease (next merged into main for a major): the previous stable release, so the stable version's
  // notes list everything since it, including what the prereleases already shipped.
  if (!preid && parseVersion(version).pre !== null) {
    const stable = merged.find(
      (entry) => parseVersion(entry.version).pre === null && compareVersions(entry.version, version) < 0,
    );
    if (stable) return stable.tag;
  }
  const tag = tagOf(version);
  return tagExists(tag) && tagInHistory(tag) ? tag : tagsOf({merged: true})[0]?.tag;
}

// ---------------------------------------------------------------------------------------------------------------
// Plan

const sdkPathspec = () => ['.', ...(config.ignore ?? []).map((path) => `:(exclude)${path}`)];

function commitsSince(since) {
  return git('log', '--format=%H', since ? `${since}..HEAD` : 'HEAD', '--', ...sdkPathspec())
    .split('\n')
    .filter(Boolean);
}

// The bot's release and sync pull requests, from its fork, the same rule the release check uses. An ordinary pull
// request from a branch that happens to be called `release/...` still counts.
function isAutomationPr(pr) {
  if (pr.headRepositoryOwner?.login !== BOT_LOGIN) return false;
  return (
    pr.headRefName === `release/${pr.baseRefName}` ||
    (pr.headRefName === SYNC_BRANCH && pr.baseRefName === NEXT_BRANCH)
  );
}

function pullRequestsFor(shas, repo, branch) {
  const [owner, name] = repo.split('/');
  const byCommit = new Map();
  for (let i = 0; i < shas.length; i += 50) {
    const batch = shas.slice(i, i + 50);
    const fields = batch
      .map(
        (sha, j) =>
          `c${j}: object(oid: "${sha}") { ... on Commit { associatedPullRequests(first: 10) { nodes {` +
          ' number title url merged baseRefName headRefName headRepositoryOwner { login } author { login }' +
          ' labels(first: 50) { nodes { name } } } } } }',
      )
      .join('\n');
    const query = `{ repository(owner: "${owner}", name: "${name}") { ${fields} } }`;
    const data = JSON.parse(gh('api', 'graphql', '-f', `query=${query}`)).data.repository;
    batch.forEach((sha, j) => {
      const nodes = data[`c${j}`]?.associatedPullRequests.nodes ?? [];
      const merged = nodes.filter((pr) => pr.merged && !isAutomationPr(pr));
      // A commit can belong to several pull requests: a feature merged into next, then the pull request that
      // brought next into main. The one that sets a bump is the change; a promotion labelled skip-changelog only
      // carries it.
      const bumps = (pr) => bumpForLabels(pr.labels.nodes.map((label) => label.name)) !== 'none';
      byCommit.set(
        sha,
        merged.find((pr) => pr.baseRefName === branch && bumps(pr)) ??
          merged.find(bumps) ??
          merged.find((pr) => pr.baseRefName === branch) ??
          merged[0] ??
          null,
      );
    });
  }
  return byCommit;
}

export function planRelease({branch, repo}) {
  const policy = branchPolicy(branch);
  const preid = policy.preid ?? null;
  const current = readVersion();
  const since = baselineTag(current, preid);
  const shas = commitsSince(since);
  const prBySha = shas.length > 0 ? pullRequestsFor(shas, repo, branch) : new Map();

  const pulls = new Map();
  for (const sha of shas) {
    const pr = prBySha.get(sha);
    if (pr) pulls.set(pr.number, pr);
  }
  const prs = [...pulls.values()]
    .map((pr) => ({
      author: pr.author?.login ?? null,
      bump: bumpForLabels(pr.labels.nodes.map((label) => label.name)),
      number: pr.number,
      title: pr.title,
      url: pr.url,
    }))
    .filter((pr) => pr.bump !== 'none')
    .sort((a, b) => a.number - b.number);

  const ownBump = maxBump(...prs.map((pr) => pr.bump));
  if (BUMPS.indexOf(ownBump) > BUMPS.indexOf(policy.highest)) {
    const offending = prs.filter((pr) => BUMPS.indexOf(pr.bump) > BUMPS.indexOf(policy.highest));
    throw new ReleaseError(
      `This release has a ${ownBump} change, but ${branch} only takes up to ${policy.highest}: ` +
        offending.map((pr) => `#${pr.number}`).join(', '),
    );
  }

  const {core, pre} = parseVersion(current);
  const graduates = !preid && pre !== null;
  if (ownBump === 'none' && !graduates) return null;

  // Leaving a prerelease of a new major (2.0.0-next.4 to 2.0.0) is the major release itself.
  const newMajor = graduates && core[0] > 0 && core[1] === 0 && core[2] === 0;
  const bump = newMajor ? 'major' : maxBump(ownBump, 'patch');
  let version = nextVersion(current, bump, preid);
  // Another branch has released this version: take the next free one on the same line.
  while (tagExists(tagOf(version))) version = nextVersion(version, 'patch', preid);
  const next = parseVersion(version).core;
  if (policy.line.some((part, i) => next[i] !== part) || next[0] > (policy.maxMajor ?? Infinity)) {
    throw new ReleaseError(`The SDK would move to ${version}, which is outside the ${branch} line.`);
  }
  return {
    bump,
    current: toFileVersion(current),
    major: isNewMajor(current, version),
    prs,
    reason: ownBump !== 'none' ? `${prs.length} pull request(s)` : 'leaves prerelease',
    since: since ?? null,
    tag: tagOf(version),
    version: toFileVersion(version),
  };
}

// ---------------------------------------------------------------------------------------------------------------
// Publish

function hasGitHubRelease(tag, repo) {
  try {
    run('gh', ['release', 'view', tag, '--repo', repo, '--json', 'tagName'], {stdio: ['ignore', 'pipe', 'pipe']});
    return true;
  } catch (error) {
    if (/release not found/i.test(String(error.stderr))) return false;
    throw error;
  }
}

export function pendingPublish(branch, repo) {
  const {preid} = branchPolicy(branch);
  const version = readVersion();
  const {pre} = parseVersion(version);
  // A prerelease branch publishes only its own prereleases. A stable version there came from main and is
  // published by main.
  if (preid && pre === null) return [];
  const tag = tagOf(version);
  if (tagExists(tag)) {
    if (!tagInHistory(tag)) {
      // Both branches merged a release pull request for the same version before either published. This branch's
      // changes are released under the next free version instead, by the release pull request this run updates.
      console.error(
        `::warning::${tag} was released from another branch, so this branch's ${toFileVersion(version)} is not ` +
          'published. The release pull request moves it to the next free version.',
      );
      return [];
    }
    if (!(repo && !hasGitHubRelease(tag, repo))) return [];
    return [{prerelease: pre !== null, sha: git('rev-parse', `${tag}^{commit}`), tag, title: config.title, version: toFileVersion(version)}];
  }
  return [{prerelease: pre !== null, sha: versionCommit(version), tag, title: config.title, version: toFileVersion(version)}];
}

// The commit on the branch's own line that set the version: the merged release pull request. Later commits on the
// branch are not part of this release.
function versionCommit(version) {
  const paths = config.versionFiles.map((file) => file.path);
  for (const sha of git('log', '--first-parent', '--format=%H', 'HEAD', '--', ...paths).split('\n').filter(Boolean)) {
    let before = null;
    try {
      before = readVersion(`${sha}^1`);
    } catch {
      // The first commit, or one before the version files existed.
    }
    if (before !== version) return sha;
  }
  return git('rev-parse', 'HEAD');
}

// An older line's release, and a prerelease, never becomes the repository's latest release. Run inside the publish
// job, after fetching the tags, so a release another branch published meanwhile is counted.
export function isLatest(version) {
  const parsed = fromFileVersion(version);
  if (!parsed || parseVersion(parsed).pre !== null) return false;
  return !tagsOf().some(
    (entry) => parseVersion(entry.version).pre === null && compareVersions(entry.version, parsed) > 0,
  );
}

// ---------------------------------------------------------------------------------------------------------------
// Release notes and CHANGELOG

export function changelogSection(version) {
  if (!existsSync(CHANGELOG)) return '';
  const lines = readFileSync(CHANGELOG, 'utf8').split('\n');
  const start = lines.findIndex((line) => line.trim() === `## ${version}`);
  if (start === -1) return '';
  const end = lines.findIndex((line, i) => i > start && /^## /.test(line));
  return lines
    .slice(start + 1, end === -1 ? undefined : end)
    .join('\n')
    .trim();
}

const tidy = (text) => text.replace(/\n{3,}/g, '\n\n').trim();

// GitHub's generated notes for the new tag, grouped by label as configured in .github/release.yml, keeping only
// the pull requests this release counts (GitHub lists every pull request merged since the previous tag).
function releaseNotes(plan, repo) {
  // The same range the plan counted, so the notes list what the version bump is for.
  const previous = plan.since;
  // The commit being released, which the branch may have moved past by the time this runs.
  const target = process.env.RELEASE_TARGET ?? git('rev-parse', 'HEAD');
  const args = ['api', `repos/${repo}/releases/generate-notes`, '-f', `tag_name=${plan.tag}`, '-f', `target_commitish=${target}`];
  if (previous) args.push('-f', `previous_tag_name=${previous}`);
  const counted = new Set(plan.prs.map((pr) => String(pr.number)));
  const kept = gh(...args, '--jq', '.body')
    .split('\n')
    .filter((line) => !line.startsWith('<!--'))
    .filter((line) => {
      const pr = line.startsWith('* ') && /\/pull\/(\d+)\s*$/.exec(line);
      return !pr || counted.has(pr[1]);
    });
  // A heading stays only if a list item follows it before the next heading of the same or a higher level.
  const out = kept.filter((line, i) => {
    const heading = /^(#{2,3}) /.exec(line);
    if (!heading) return true;
    for (let j = i + 1; j < kept.length; j += 1) {
      const next = /^(#+) /.exec(kept[j]);
      if (next && next[1].length <= heading[1].length) return false;
      if (kept[j].startsWith('* ')) return true;
    }
    return false;
  });
  let notes = tidy(out.join('\n'));
  if (!previous) notes = tidy(notes.replace(/^\*\*Full Changelog\*\*.*$/m, ''));
  if (!notes.includes('* ')) notes = tidy(`No changes since ${previous ?? 'the first release'}.\n\n${notes}`);
  return notes;
}

// The CHANGELOG entry is the release notes under the version's heading, without the "What's Changed" heading and
// the "New Contributors" section.
function changelogEntry(version, notes) {
  const lines = [];
  let skip = false;
  for (const line of notes.split('\n')) {
    if (/^## What.s Changed/.test(line)) continue;
    if (/^## New Contributors/.test(line)) {
      skip = true;
      continue;
    }
    if (line.startsWith('**Full Changelog**')) skip = false;
    if (!skip) lines.push(line);
  }
  return `## ${version}\n\n${tidy(lines.join('\n'))}\n`;
}

// One blank line before each entry, and none piled up. `merge=union` can join two entries without one.
function tidyChangelog() {
  if (!existsSync(CHANGELOG)) return;
  const text = readFileSync(CHANGELOG, 'utf8');
  const tidied = `${text.replace(/\n*^(## )/gm, '\n\n$1').replace(/\n{3,}/g, '\n\n').trim()}\n`;
  if (tidied !== text) writeFileSync(CHANGELOG, tidied);
}

// The CHANGELOG without the entry for a version that another branch released first (pendingPublish). This branch
// never shipped it, so its changes move to the new version's entry instead of staying listed under that tag.
function withoutUnshipped(text, current) {
  const version = fromFileVersion(current);
  const tag = version && tagOf(version);
  if (!tag || !tagExists(tag) || tagInHistory(tag)) return text;
  const lines = text.split('\n');
  const start = lines.findIndex((line) => line.trim() === `## ${current}`);
  if (start === -1) return text;
  const end = lines.findIndex((line, i) => i > start && /^## /.test(line));
  console.log(`Dropping the ${current} entry: ${tag} was released from another branch.`);
  return tidy([...lines.slice(0, start), ...(end === -1 ? [] : lines.slice(end))].join('\n'));
}

// ---------------------------------------------------------------------------------------------------------------
// Release pull request

function ensureLabel(repo, name, color, description) {
  const labels = JSON.parse(gh('label', 'list', '--repo', repo, '--limit', '500', '--json', 'name'));
  if (!labels.some((label) => label.name === name)) {
    gh('label', 'create', name, '--repo', repo, '--color', color, '--description', description);
  }
}

export const prTitle = (branch, major) =>
  `[Release] [GitHub Action] [${branch}] Release ${config.releaseName}${major ? ' ⚠️ major' : ''}`;

// The release pull request comes from `release/<branch>` in the bot's fork (RELEASE_FORK, `owner/name`), found or
// created by .github/actions/bot-fork, and is force-pushed and edited on every run. Without RELEASE_FORK (a local
// run) the branch is pushed to origin.
function releasePr({branch, repo, dryRun}) {
  const releaseBranch = `release/${branch}`;
  const workDir = process.env.RUNNER_TEMP ?? join(root, '.git', 'release');
  const fork = process.env.RELEASE_FORK ?? null;
  const headOwner = fork ? fork.split('/')[0] : repo.split('/')[0];
  const pushTo = fork ? `https://github.com/${fork}.git` : 'origin';
  const openPr = () =>
    JSON.parse(
      gh('pr', 'list', '--repo', repo, '--head', releaseBranch, '--base', branch, '--state', 'open', '--json', 'number,headRepositoryOwner'),
    ).find((pr) => pr.headRepositoryOwner?.login === headOwner)?.number ?? null;

  // The branch tip this job checked out may have a release pull request merged since the publish job looked. Its
  // version is published by the next run; planning now would count its changes a second time.
  const unpublished = pendingPublish(branch, process.env.GITHUB_REPOSITORY);
  if (unpublished.length > 0) {
    return console.log(`${unpublished[0].tag} is merged but not published yet. The run that publishes it updates the release pull request.`);
  }

  const plan = planRelease({branch, repo});
  if (!plan) {
    const number = dryRun ? null : openPr();
    if (number === null) return console.log('Nothing to release, and no release pull request is open.');
    console.log(`Nothing to release. Closing #${number}.`);
    gh('pr', 'close', String(number), '--repo', repo, '--comment', 'Nothing left to release.');
    if (fork) git('push', pushTo, '--delete', releaseBranch);
    return;
  }

  const notes = releaseNotes(plan, repo);
  git('checkout', '-B', releaseBranch);
  writeVersion(fromFileVersion(plan.version));
  const existing = withoutUnshipped(existsSync(CHANGELOG) ? readFileSync(CHANGELOG, 'utf8') : '', plan.current);
  writeFileSync(CHANGELOG, `${changelogEntry(plan.version, notes)}${existing ? `\n${existing}` : ''}`);

  const major = plan.major;
  const title = prTitle(branch, major);
  git('add', 'CHANGELOG.md', ...config.versionFiles.map((file) => file.path));
  run('git', [
    '-c', `user.name=${BOT_NAME}`,
    '-c', `user.email=${BOT_EMAIL}`,
    'commit',
    '-m', prTitle(branch, false),
    '-m', `${plan.tag}: ${plan.current} → ${plan.version} (${plan.bump}, ${plan.reason}).`,
    '-m', `Signed-off-by: ${BOT_NAME} <${BOT_EMAIL}>`,
  ]);

  const body = [
    `Merging this pull request releases \`${plan.tag}\` of the ${config.title} from \`${branch}\`: it tags the version and creates its GitHub release${config.publishes ? `, and publishes it to ${config.publishes}` : ''}.`,
    "It is updated on every merge to the branch. Edit a pull request's labels and re-run the 🚀 Release workflow to change the bump.",
    '',
    ...(major
      ? ['> [!WARNING]', '> This is a major release. It needs a second approval before it can be merged.', '']
      : []),
    '| Current | Next | Bump | Why |',
    '|---|---|---|---|',
    `| ${plan.current} | **${plan.version}** | ${plan.bump} | ${plan.reason} |`,
    '',
    '## Release notes',
    '',
    notes,
    '',
  ].join('\n');
  mkdirSync(workDir, {recursive: true});
  const bodyFile = join(workDir, 'release-pr.md');
  writeFileSync(bodyFile, body);

  if (dryRun) {
    console.log(`\n--dry-run: committed to ${releaseBranch} locally. Pull request "${title}":\n\n${body}`);
    return;
  }
  const number = openPr();
  // A run that changes nothing keeps the pull request's commit, and so its approvals: the check counts only
  // approvals of the current head.
  let unchanged = false;
  if (number !== null) {
    try {
      git('fetch', '-q', pushTo, `refs/heads/${releaseBranch}`);
      const same = (rev) => git('rev-parse', `FETCH_HEAD${rev}`) === git('rev-parse', `HEAD${rev}`);
      unchanged = same('^{tree}') && same('^');
    } catch {
      // No branch to compare with: push it.
    }
  }
  if (unchanged) console.log(`#${number} already has these changes on the same base. Keeping its commit.`);
  else git('push', '--force', pushTo, `HEAD:refs/heads/${releaseBranch}`);
  if (number === null) {
    ensureLabel(repo, NO_RELEASE_LABEL, 'ededed', 'Leave this pull request out of the release notes');
    gh('pr', 'create', '--repo', repo, '--base', branch, '--head', `${headOwner}:${releaseBranch}`, '--title', title, '--body-file', bodyFile, '--label', NO_RELEASE_LABEL);
    console.log(`Opened the release pull request for ${branch}.`);
  } else {
    gh('pr', 'edit', String(number), '--repo', repo, '--title', title, '--body-file', bodyFile);
    console.log(`Updated #${number}.`);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Checks

// Only a release pull request may change the version or CHANGELOG.md. Merges between released branches
// (`sync/main-to-next` into next, next into main for a major) may carry versions that are already tagged. The
// release and sync pull requests come from the bot's fork (HEAD_OWNER), which only the bot can push to; a
// `release/*` branch in this repository or anyone else's fork gets no exception.
function check(baseSha) {
  const headRef = process.env.HEAD_REF ?? '';
  const baseRef = process.env.BASE_REF ?? '';
  const sameRepo = process.env.SAME_REPO === 'true';
  const fromBot = process.env.HEAD_OWNER === BOT_LOGIN;
  if (fromBot && headRef === `release/${baseRef}`) {
    const version = readVersion();
    if (version !== readVersion(baseSha) && tagExists(tagOf(version))) {
      throw new ReleaseError(`${tagOf(version)} is already released. Re-run the 🚀 Release workflow to move this pull request to the next free version.`);
    }
    return console.log('Release pull request: the version may change.');
  }
  const carrying =
    (sameRepo && `${headRef}:${baseRef}` === `${NEXT_BRANCH}:main`) ||
    (fromBot && `${headRef}:${baseRef}` === `${SYNC_BRANCH}:${NEXT_BRANCH}`);

  const problems = [];
  const before = readVersion(baseSha);
  const after = readVersion();
  if (before !== after) {
    if (!carrying) problems.push(`The version (${toFileVersion(before)} → ${toFileVersion(after)}).`);
    else if (!tagExists(tagOf(after))) {
      problems.push(`The version moves to ${toFileVersion(after)}, which is not released yet: merge this once ${tagOf(after)} is tagged.`);
    }
  }
  if (!carrying && git('diff', '--name-only', baseSha, 'HEAD', '--', 'CHANGELOG.md')) problems.push('CHANGELOG.md.');
  if (problems.length > 0) {
    throw new ReleaseError(
      ['The version and CHANGELOG.md are changed only by the release pull request:', ...problems.map((p) => `  - ${p}`),
        'Label this pull request instead (Type/Bug, Type/Improvement, Type/New Feature, breaking change); the release pull request picks the version.'].join('\n'),
    );
  }
  console.log('The version and CHANGELOG.md are unchanged.');
}

function majors(baseSha) {
  const before = readVersion(baseSha);
  const after = readVersion();
  return before !== after && isNewMajor(before, after) ? [`${toFileVersion(before)} → ${toFileVersion(after)}`] : [];
}

// ---------------------------------------------------------------------------------------------------------------
// Maintenance branches

// `1.20` is cut from the newest 1.20 release. `1` is cut from main while main is still on 1.x, and otherwise from
// the newest 1.x release.
export function maintenanceBranch(line, mainRef = 'origin/main') {
  const stable = tagsOf().filter(({version}) => parseVersion(version).pre === null);
  const minor = /^(\d+)\.(\d+)$/.exec(line);
  if (minor) {
    const newest = stable.find(({version}) => version.startsWith(`${line}.`));
    if (!newest) throw new ReleaseError(`There is no ${line}.x release to branch from.`);
    return {base: git('rev-parse', `${newest.tag}^{commit}`), branch: `${line}.x`, from: newest.tag};
  }
  if (!/^\d+$/.test(line)) throw new ReleaseError(`"${line}" is not a line. Use a major such as 1, or a minor such as 1.20.`);
  const major = Number(line);
  const {core, pre} = parseVersion(readVersion(mainRef));
  if (core[0] === major && pre === null) {
    return {base: git('rev-parse', `${mainRef}^{commit}`), branch: `${major}.x`, from: mainRef};
  }
  const newest = stable.find(({version}) => parseVersion(version).core[0] === major);
  if (!newest) throw new ReleaseError(`There is no ${major}.x release to branch from.`);
  return {base: git('rev-parse', `${newest.tag}^{commit}`), branch: `${major}.x`, from: newest.tag};
}

// ---------------------------------------------------------------------------------------------------------------
// Merge driver

// Merges a version file as git would and keeps the higher version, so next never goes back below a version it has
// released, and takes main's when main has moved past it. Exits non-zero, leaving markers, on any other conflict.
function mergeDriver(base, ours, theirs, path) {
  const file = config.versionFiles.find((entry) => entry.path === path);
  const read = (name) => readFileSync(name, 'utf8');
  const versionOf = (text) => (file ? versionsIn(text, file)[0] ?? null : null);
  const withVersion = (text, version) => text.replace(patternOf(file), (_, head, _old, tail) => `${head}${version}${tail}`);
  const ourVersion = versionOf(read(ours));
  const theirVersion = versionOf(read(theirs));
  const both = ourVersion && theirVersion;
  if (both) {
    writeFileSync(base, withVersion(read(base), ourVersion));
    writeFileSync(theirs, withVersion(read(theirs), ourVersion));
  }
  let status = 0;
  try {
    execFileSync('git', ['merge-file', '-L', 'next', '-L', 'base', '-L', 'main', ours, base, theirs], {stdio: 'inherit'});
  } catch (error) {
    status = typeof error.status === 'number' && error.status > 0 ? 1 : 2;
  }
  if (both) {
    const [a, b] = [fromFileVersion(ourVersion), fromFileVersion(theirVersion)];
    const higher = a && b && compareVersions(a, b) < 0 ? theirVersion : ourVersion;
    writeFileSync(ours, withVersion(read(ours), higher));
  }
  return status;
}

// ---------------------------------------------------------------------------------------------------------------

function output(key, value) {
  console.log(typeof value === 'string' ? value : JSON.stringify(value, null, 2));
  if (process.env.GITHUB_OUTPUT) {
    appendFileSync(process.env.GITHUB_OUTPUT, `${key}=${typeof value === 'string' ? value : JSON.stringify(value)}\n`);
  }
}

function summary(lines) {
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${lines.join('\n')}\n`);
}

function main() {
  const [mode = 'plan', ...args] = process.argv.slice(2);
  // Looked up only by the modes that need it: the merge driver runs outside the clone.
  const currentBranch = () => process.env.RELEASE_BRANCH ?? process.env.GITHUB_REF_NAME ?? git('branch', '--show-current');
  const repo = process.env.GITHUB_REPOSITORY ?? config.repository;

  if (mode === 'plan') {
    const branch = currentBranch();
    const plan = planRelease({branch, repo});
    output('plan', plan);
    summary([`## 📋 Next release from ${branch}`, '', plan ? `${plan.current} → **${plan.version}** (${plan.bump}, ${plan.reason})` : 'Nothing to release.']);
  } else if (mode === 'pr') releasePr({branch: currentBranch(), repo, dryRun: args.includes('--dry-run')});
  else if (mode === 'pending') {
    const pending = pendingPublish(currentBranch(), process.env.GITHUB_REPOSITORY);
    output('pending', pending);
    summary(['## 📦 To publish', '', pending.length > 0 ? `\`${pending[0].tag}\`` : 'Nothing to publish.']);
  } else if (mode === 'latest') output('latest', String(isLatest(args[0])));
  else if (mode === 'notes') process.stdout.write(changelogSection(args[0]) || 'See CHANGELOG.md.');
  else if (mode === 'check') check(args[0]);
  else if (mode === 'majors') output('majors', majors(args[0]));
  else if (mode === 'branch') {
    const result = maintenanceBranch(args[0] ?? '', process.env.MAIN_REF ?? 'origin/main');
    console.log(JSON.stringify(result, null, 2));
    if (process.env.GITHUB_OUTPUT) {
      appendFileSync(process.env.GITHUB_OUTPUT, Object.entries(result).map(([k, v]) => `${k}=${v}\n`).join(''));
    }
  } else if (mode === 'merge') process.exit(mergeDriver(...args));
  else if (mode === 'tidy') tidyChangelog();
  else throw new ReleaseError('Usage: node .github/scripts/release.mjs <plan|pr|pending|latest|notes|check|majors|branch|merge|tidy> [...]');
}

try {
  main();
} catch (error) {
  if (!(error instanceof ReleaseError)) throw error;
  console.error(`❌ ${error.message}`);
  process.exit(1);
}
