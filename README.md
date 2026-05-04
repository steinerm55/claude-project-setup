# claude-project-setup

Auto-detect tech stack and generate a pre-filled `CLAUDE.md` + `.claude/` directory for any project.

## Quick Start

### Via `clinit` (recommended)

Add to your `~/.bashrc`:

```bash
clinit() {
    local mode="${1:-detect}"
    local dir="${2:-.}"
    local repo="$HOME/.claude-project-setup"

    if [ ! -d "$repo" ]; then
        git clone https://github.com/steinerm55/claude-project-setup.git "$repo" --quiet
    else
        git -C "$repo" pull --quiet 2>/dev/null
    fi

    bash "$repo/setup.sh" --mode "$mode" "$dir"
}
```

Then:

```bash
cd your-project
clinit              # Auto-detect mode
clinit pilot        # Force Pilot mode
clinit bare         # Force bare Claude mode
clinit pilot /path  # Specify target directory
```

### Direct usage

```bash
git clone https://github.com/steinerm55/claude-project-setup.git
./claude-project-setup/setup.sh --mode pilot /path/to/project
```

## What It Does

1. Creates `.claude/rules/`, `.claude/skills/`, `.claude/settings.json`
2. Detects tech stack by scanning for config files (`package.json`, `pyproject.toml`, `Cargo.toml`, etc.)
3. Generates `CLAUDE.md` with:
   - Project name (from package config, git remote, or directory name)
   - Tech stack (languages, frameworks, package managers, databases, testing tools)
   - Project structure (top-level directories with descriptions)
   - Development commands (extracted from `package.json` scripts, `Makefile`, `pyproject.toml`)
4. Updates `.gitignore` with Claude-specific entries
5. Prints next steps based on mode

## Detected Tech Stacks

| Config File | Detection |
|------------|-----------|
| `package.json` | Node.js, framework (Next/React/Vue/Angular/Express/etc.), testing (Jest/Vitest), ORM (Prisma/Drizzle) |
| `tsconfig.json` | TypeScript |
| `pyproject.toml` / `requirements.txt` | Python, framework (Django/Flask/FastAPI/Frappe), pytest, SQLAlchemy |
| `Cargo.toml` | Rust |
| `go.mod` | Go |
| `*.sln` / `*.csproj` | .NET / C# |
| `docker-compose.yml` | Docker |
| `Makefile` | Make targets |
| `.github/workflows/` | GitHub Actions |
| `frappe-bench.conf` / `sites/` | Frappe / ERPNext |

## Options

```
./setup.sh [--mode pilot|bare] [target-dir]

--mode pilot    Assumes Pilot is installed, suggests /setup-rules
--mode bare     Suggests manual CLAUDE.md editing
(default)       Auto-detects based on 'pilot' command availability

target-dir      Directory to initialize (default: current directory)
```

## Idempotency

- `CLAUDE.md`: skipped if it already exists (delete to regenerate)
- `.claude/settings.json`: skipped if it already exists
- `.gitignore` entries: only appended if not already present
- Directories: `mkdir -p` is inherently idempotent
