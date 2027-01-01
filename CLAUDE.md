# CLAUDE.md

This file provides guidance to Claude Code when working in this repository.

This repository is a place to build applications. Each application lives in its own
directory and may add its own `CLAUDE.md` with project-specific conventions
(e.g. `todo-app/CLAUDE.md`). Those apply in addition to what is written here.

## One directory per application

Every application gets a single directory at the repository root, named after the
application itself. Applications do not share a build system, a dependency tree or a
lockfile: each directory is self-contained and can be built, run and thrown away on its
own. Nothing but shared repository-level configuration belongs at the root.

## Some applications have a worktree of their own

On the owner's Mac, two applications are developed in long-lived git worktrees beside the
main checkout, so that each can be built and tried on its own branch while the other is
in progress:

| Application | Worktree |
| --- | --- |
| `tenabuku-app` | `/Users/y-saeki/Documents/github/y-saeki/vibe-applications-tenabuku` |
| `mailcrew` | `/Users/y-saeki/Documents/github/y-saeki/vibe-applications-mailcrew` |

- Work on these applications happens in their worktree, whichever folder the session
  started in. Each task starts a branch there from the latest main:
  `git fetch origin && git switch -c <branch> origin/main`.
- Do not create another worktree for them, and do not change the branch of the main
  checkout for their work. The main checkout stays on `main`, so `main` cannot be checked
  out in these worktrees either.
- If the worktree has uncommitted changes from another task, stop and ask rather than
  switching branches over them.
- The worktrees are permanent. When their branch is merged, switch them to a new branch
  from `origin/main` and delete only the old branch; never remove the worktree.
- Files the build needs but git does not track (`Secrets.xcconfig`, generated Xcode
  projects, build output) already live in each worktree and stay between tasks.
  Regenerate the Xcode project with `xcodegen generate` after switching branches.

Cloud sessions have no such folders and work in their own checkout as usual. The owner
still tries the change on the Mac, so a cloud session that can reach it (through Remote
Control, say) leaves the application's worktree ready without being asked, after opening a
pull request for one of these applications and after each later push to it:

1. Check the worktree first. If it has uncommitted changes or unpushed commits, or is in
   use for trying another open pull request, leave it alone and ask.
2. Fetch, switch it to the pull request's branch and bring it up to the latest push with
   `git pull --ff-only`.
3. Run `xcodegen generate`, and check that the application builds.
4. Tell the owner which project to open, and what was not tried.

When the Mac cannot be reached, say so and give the commands for steps 2 and 3 instead.

## Confirm the stack before starting a new application

Which language, framework and package manager an application uses is a decision to make
with the user, not to infer from what other directories here happen to use. Ask before
scaffolding when the request does not say.

## Check the official documentation

Anything that depends on how an external framework, library or API actually behaves —
configuration fields, what a call returns, which APIs exist — is settled by reading the
current official documentation, not by recalling it. Versions move, and a habit that was
correct a few releases ago may no longer be. When a specific version is pinned, check that
version's documentation.

When the documentation cannot be read because the session's network policy blocks its host,
do not fall back on recollection or guesswork. Stop the part of the work that depends on it,
tell the user which domains to allow, and carry on with the rest. Give the domains as a code
block with one host per line and nothing else in it, so that the user can copy it straight
into the environment's allowed domains:

```
developers.google.com
```

## macOS builds are for Apple silicon only

An application that ships for macOS builds for Apple silicon (`arm64`) and nothing else: no
Intel (`x86_64`) build, no universal binary, and no reliance on Rosetta. Apple is ending
support for Intel Macs and Rosetta, so the effort is not spent. Say so where the platforms
are stated, such as the README's requirements.

## One certificate signs every macOS app

A macOS app that needs a permission such as Accessibility is signed with the repository's
self-signed certificate, so that the permission survives updates. Every app uses the same one:
the secrets `WINWIN_MACOS_CERTIFICATE_P12` and `WINWIN_MACOS_CERTIFICATE_PASSWORD`, named after
the first app that used them. The designated requirement names the bundle identifier as well as
the certificate, so sharing it does not let one app take another's permission.

Each such app's `DEVELOPMENT.md` explains the signing in full, without pointing at another app's
documentation: why the certificate is needed, how to create it step by step, how to register it
as the secrets, how to sign a local build with it, and what replacing it costs the users.

## Each application carries a README

Every application directory has a `README.md` for the person who runs the application and a
`DEVELOPMENT.md` for the person who builds or changes it; the README links to it in one line
at the end. How to write each is in `.claude/rules/readme.md`, which loads when either file is
touched.

## Design UI changes with a design skill

Any change to what an application's user interface looks like or how it behaves — layout,
spacing, controls, bars, sheets, motion — goes through a UI design skill before it is
implemented, not only when a review asks for one. Load one that fits the change (in the
owner's setup, `design-skills:design-critique`, `design-skills:interaction-design` and the
like) and settle the design with it first. Where no such skill is available, as in cloud
sessions, say so and follow the platform's own design guidelines instead.

This holds for every change, however small. A follow-up tweak later in the same session,
a spacing nudge, or "just move this" from the owner is a design decision of its own and
goes through the skill again: having loaded one for an earlier change does not cover the
next. A quick fix made without it tends to move a problem somewhere else rather than
solve it.

When the owner hands over a mockup, take its structure from it, but settle margins and
type sizes from the values the implementation already uses and from the platform's
guidelines rather than by measuring the mockup.

Whatever the skill suggests, keep to two things:

- Keep lists easy to scan without packing them so tightly that they look cramped or cheap.
  Lay spacing out on a consistent grid.
- Prefer the platform's native components. When a custom one cannot be avoided, finish it
  until it looks and feels as good as the native ones around it.

Check the result on the device or simulator with screenshots before calling it done.

## Tests move with the feature

An application's tests are part of the change that touches its behaviour, not a follow-up.
Behaviour that arrives comes with the cases that cover it; behaviour that is removed takes its
cases with it, in the same commit. A suite that still describes the previous version is worse
than no suite, because the next person trusts it.

This is not a demand for coverage of everything. Each application's `DEVELOPMENT.md` says what
its tests are for and what they cannot reach. That is the scope — and what it lists as out of
reach stays out of reach rather than being faked with a case that asserts nothing.

## Keep Dependabot in step with the dependencies

Changing an application's dependencies changes `.github/dependabot.yml` in the same commit.
The details are in `.claude/rules/dependabot.md`, which loads when a manifest is touched.

## Dependency updates ride along with the next release

A dependency update is not a release of its own. Dependabot's pull requests go like this:

1. Dependabot raises the library's version, and the application's CI runs its build and
   tests on the pull request (for draftpad, the Playwright suite included).
2. When every check passes, `.github/workflows/dependabot-merge.yml` merges it. The
   `no-release` label that `dependabot.yml` puts on it lets the version check through, so
   the application's own version stays where it is.
3. What CI cannot check — the checks by hand that the application's `DEVELOPMENT.md`
   lists — happens in the next pull request that changes the application. Before raising
   its version, look for dependency updates merged since the last release
   (`git log <app>-v<version>..HEAD --oneline -- <app>/`) and name them in that pull
   request's body as covered by its checks.

A Dependabot pull request whose checks fail stays open and is fixed by hand, in that pull
request, still without raising the version.

## An issue labelled `patch` raises the patch version

When the issue a pull request works on carries the `patch` label, the pull request raises
the application's patch version, even if the change is one the application's
`DEVELOPMENT.md` would otherwise count as a minor one. The label is the issue author's call
on how small the change is.

## Name the session after the issue

A session that starts from a GitHub issue is renamed to `<issue title> #<issue number>` —
`[draftpad] 定期リファクタリング #117`, say — before any other work, so that the list of
sessions reads as the list of issues being worked on.

## Talk to the owner in Japanese

Replies in the chat — answers, questions and progress reports alike — are written in
Japanese, whatever language the request or the surrounding context happens to be in.

`.claude/settings.json` sets `language` to Japanese, and a Stop hook
(`.claude/hooks/require-japanese.py`) sends a final reply with too little Japanese in it
back to be rewritten. Code, paths and URLs do not count against a reply.

## Write issues and pull requests in Japanese

GitHub issues and pull requests — titles and bodies alike — are written in Japanese.
This applies to issues you file, pull requests you open, and edits to existing ones.

Inside the codebase: code, identifiers, code comments and commit messages are English,
while user-facing documentation (`README.md`, `docs/`) and strings shown to the user are
Japanese.

## Run Japanese prose through yomiyasu before it leaves the chat

Japanese text written for somewhere other than the chat reply — issue and pull request
titles, bodies and comments, review replies, artifacts, `README.md`, `DEVELOPMENT.md`,
`docs/` and other documentation — goes through the `yomiyasu` skill before it is posted or
committed. Ordinary chat replies are exempt, and so is text that is not Japanese (code,
commit messages, English documentation such as this file).

The skill is vendored in `.claude/skills/yomiyasu/` so that cloud sessions, which do not
install plugins, have it too; when the `yomiyasu:yomiyasu` plugin is also loaded, either one
satisfies this rule. Never edit the directory by hand: `.github/workflows/yomiyasu-update.yml`
updates it by pull request, which the owner merges after reading what
`.github/workflows/yomiyasu-guard.yml` lists on it.

## Link pull requests to the issue they close

A pull request that comes from an issue opens its body with a closing reference to that
issue, on its own line, before anything else:

```
Closes #11
```

Prefer `Closes`; `Fixes` and `Resolves` behave the same way. Write the keyword in English
even though the rest of the body is Japanese — GitHub only recognises the English form, so
this is the one exception to the rule above.

The keyword only works for issues in the same repository, and it closes the issue when the
pull request is merged. Reference an issue that should stay open — or one in another
repository — without a keyword instead (`Refs #12`). A pull request with no originating
issue gets no such line.

## Opening a pull request needs no separate go-ahead

Branching, committing, pushing and opening the pull request are part of carrying out the
work here, not a further request to put to the user. What stays theirs is everything past
that point: merging, closing a pull request, and deleting branches. (Dependabot's pull
requests are the exception: a workflow merges them, as described above.)

## A pull request you opened stays yours

Subscribe to its activity as soon as it exists, without being asked to, and keep at it until
it merges or closes: push the fix when CI turns red, and answer the review comments it
collects. Ask before anything that widens the change beyond what the pull request set out
to do.

## Keep the pull request body in step with the branch

A pull request body describes the branch as it stands, not as it stood when the pull
request was opened. After pushing further commits to a branch that already has one, re-read
the body and update it — the title too, when the scope of the change moved. Renames,
reversed decisions and work added on review feedback all belong there; a typo fix or a
formatting-only commit usually changes nothing worth writing down.

This holds however the pull request was created, including ones opened from the Claude Code
UI rather than by you.

## Show UI changes in the pull request

A pull request that changes what an application looks like or how it behaves on screen
carries screenshots of the result in its body, without being asked. They go in a section of
their own, `## スクリーンショット`, before the one on what was checked:

- Lay them out in tables with a heading per screen or state, one for each layout the change
  touches (an iPhone and each iPhone Duo layout, light and dark, each platform), so that the
  reader can tell what they are looking at without opening the files.
- Where the change is in what an action does, put the screens before and after it side by
  side. Give every image alt text.
- This repository is public, and so is every image attached to it. Look at each one first,
  and leave out any that shows an account name, mail, a notification or anything else personal.
- When a later push changes what the screenshots show, replace them.

Attach the images with the GitHub CLI rather than committing them. Refer to each file by its
relative path in the body, and `--attach` (`gh` 2.99.0 or later) uploads it and puts its URL in
place of the path:

```
gh pr edit <number> --body-file body.md --attach ./iphone.png --attach ./duo-outer.png
```

Cloud sessions cannot do this themselves: `gh pr` is refused there. One that can reach the
owner's Mac (through Remote Control, say) takes and attaches the screenshots from there.
Otherwise, say in the pull request that the screenshots are missing and why.

## Do not commit secrets

API keys, tokens and credentials never enter the repository. Read them from environment
variables, and commit an `.env.example` listing the required names with empty or dummy
values instead of the real `.env`.
